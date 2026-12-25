#!/usr/bin/env bash
# Builds what Flux would install, without a cluster, and checks every piece of it.
# Needs flux, kubeconform, helm, kubectl, yq and jq.
#
#   ./.github/checks/kubernetes.sh
#
# The real addresses are encrypted, so this fills in made-up ones.
set -euo pipefail
cd "$(dirname "$0")/../.."

settings=infrastructure/settings/home-network.yaml
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/built" "$tmp/schemas"
failed=0

fail() {
  echo "  FAILED: $1"
  failed=1
}

# The same Kubernetes version as the cluster. Its descriptions are published as 1.37.0, 1.38.0 and so on.
kubernetes=$(yq '.k3s_version | sub("^v([0-9]+\.[0-9]+).*", "${1}")' ansible/group_vars/all.yml).0

# Made-up values for the names in the encrypted settings. The names themselves are readable.
for name in $(yq '.stringData | keys | .[]' "$settings"); do
  case $name in
    DOMAIN) value=example.com ;;
    APPS_IP) value=192.0.2.40 ;;
    APPS_IP_RANGE) value=192.0.2.40-192.0.2.49 ;;
    NAS_BACKUPS) value=nfs://192.0.2.50:/backups ;;
    *) value=example ;;
  esac
  echo "export $name='$value'" >>"$tmp/values"
done

# Downloads the Helm charts that a built file asks for, and builds them with our settings.
build_charts() {
  local file=$1 release chart version source namespace url
  for release in $(yq -N 'select(.kind == "HelmRelease") | .metadata.name' "$file"); do
    yq -N "select(.kind == \"HelmRelease\" and .metadata.name == \"$release\")" "$file" >"$tmp/release.yaml"
    chart=$(yq '.spec.chart.spec.chart' "$tmp/release.yaml")
    version=$(yq '.spec.chart.spec.version' "$tmp/release.yaml")
    source=$(yq '.spec.chart.spec.sourceRef.name' "$tmp/release.yaml")
    namespace=$(yq '.metadata.namespace' "$tmp/release.yaml")
    url=$(yq -N "select(.kind == \"HelmRepository\" and .metadata.name == \"$source\") | .spec.url" "$file")
    yq '.spec.values // {}' "$tmp/release.yaml" >"$tmp/helm-values.yaml"
    echo "-- Helm chart $chart $version"

    case $url in
      oci://*) set -- "$url/$chart" ;;
      https://*) set -- "$chart" --repo "$url" ;;
      *) fail "there is no HelmRepository called \"$source\""; continue ;;
    esac
    helm template "$release" "$@" --version "$version" --namespace "$namespace" --include-crds \
      --kube-version "$kubernetes" --values "$tmp/helm-values.yaml" >"$tmp/built/chart-$release.yaml" ||
      fail "the chart does not build with these settings"
  done
}

echo "=== Step 1: build everything"

echo "== clusters/homelab"
kubectl kustomize clusters/homelab/flux-system >"$tmp/built/flux-system.yaml" || fail "Flux itself does not build"
cp clusters/homelab/*.yaml "$tmp/built/"

# Every entry in clusters/homelab/*.yaml is one folder that Flux installs.
entries=$(yq -N 'select(.kind == "Kustomization") | .metadata.name' clusters/homelab/*.yaml)

for entry in $entries; do
  yq -N "select(.kind == \"Kustomization\" and .metadata.name == \"$entry\")" clusters/homelab/*.yaml >"$tmp/entry.yaml"
  path=$(yq '.spec.path' "$tmp/entry.yaml")
  echo "== $entry ($path)"

  for needed in $(yq '.spec.dependsOn[].name' "$tmp/entry.yaml"); do
    grep -qx "$needed" <<<"$entries" || fail "it waits for \"$needed\", which does not exist"
  done

  if ! kubectl kustomize "$path" >"$tmp/raw.yaml"; then
    fail "the folder does not build"
    continue
  fi

  if [ "$(yq '.spec.postBuild.substituteFrom | length' "$tmp/entry.yaml")" -gt 0 ]; then
    # Strict: a ${NAME} that is not in the settings is an error instead of an empty text.
    # shellcheck disable=SC1091 # The file is written above.
    if ! (. "$tmp/values" && flux envsubst --strict <"$tmp/raw.yaml" >"$tmp/filled.yaml"); then
      fail "a \${NAME} is not in $settings"
      continue
    fi
  else
    # shellcheck disable=SC2016 # Looks for the literal text ${NAME}.
    if grep -nE '\$\{[A-Z_]+\}' "$tmp/raw.yaml"; then
      fail "it uses \${NAME}, but its entry in clusters/homelab has no substituteFrom"
    fi
    cp "$tmp/raw.yaml" "$tmp/filled.yaml"
  fi

  # SOPS adds its own block to encrypted files. Flux removes it, so do the same.
  yq 'del(.sops)' "$tmp/filled.yaml" >"$tmp/built/entry-$entry.yaml"
  build_charts "$tmp/built/entry-$entry.yaml"
done

echo
echo "=== Step 2: ask whether Kubernetes would accept it"

# Flux and the charts add types of their own, such as HelmRelease, and bring a description
# of each one. Save those, so that the settings are compared with the exact version we install.
# Kubernetes ignores settings it doesn't know. additionalProperties makes them an error here.
yq -N -o=json -I=0 'select(.kind == "CustomResourceDefinition")' "$tmp"/built/*.yaml |
  jq -r '.spec as $s | .spec.versions[]
    | [($s.names.kind | ascii_downcase), $s.group, .name] as $file
    | .schema.openAPIV3Schema
    | walk(if type == "object" and .type == "object" and has("properties")
          and (has("additionalProperties") | not) and ."x-kubernetes-preserve-unknown-fields" != true
        then .additionalProperties = false else . end)
    | "\($file | join("-")) \(tojson)"' |
  while read -r name schema; do
    printf '%s\n' "$schema" >"$tmp/schemas/$name.json"
  done

kubeconform -strict -summary -verbose -skip CustomResourceDefinition -kubernetes-version "$kubernetes" \
  -schema-location default \
  -schema-location "$tmp/schemas/{{.ResourceKind}}-{{.Group}}-{{.ResourceAPIVersion}}.json" \
  "$tmp"/built/*.yaml >"$tmp/result" || fail "Kubernetes would refuse the parts below"
grep -vE ' is valid$| skipped$' "$tmp/result" | sed "s#$tmp/built/##"

echo
if [ "$failed" -ne 0 ]; then
  echo "Something would break in the cluster. Start with the first FAILED above: it can cause the others."
  exit 1
fi
echo "All good."
