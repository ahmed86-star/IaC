#!/usr/bin/env bash
# Looks for passwords, keys and home addresses that anyone could read in this public repository.
# Needs gitleaks and yq.
#
#   ./.github/checks/secrets.sh
#
# The output is public too, so it says where something is and never what it is.
set -euo pipefail
cd "$(dirname "$0")/../.."
failed=0

echo "== Every Kubernetes Secret is encrypted with SOPS"
while IFS= read -r file; do
  readable=$(yq -N 'select(.kind == "Secret")
    | [((.data // {}) * (.stringData // {}))[] | select(test("^ENC\[") | not)] | length' "$file" |
    awk '{ n += $1 } END { print n + 0 }')
  if [ "$readable" -gt 0 ]; then
    echo "  FAILED: $file holds a readable password. Run: sops encrypt --in-place $file"
    failed=1
  fi
done < <(git grep -lE '^kind: Secret$' -- '*.yaml' '*.yml')

echo "== No private key for SOPS"
if git grep -lE 'AGE-SECRET-KEY-(PQ-)?1[0-9A-Z]{20}'; then
  echo "  FAILED: the files above hold the key that unlocks every password. Make a new key."
  failed=1
fi

echo "== No home network addresses"
# The private ranges, and 100.64 to 100.127, which Tailscale uses. Examples use 192.0.2.x instead.
private='(10\.[0-9]{1,3}|192\.168|172\.(1[6-9]|2[0-9]|3[01])|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7]))\.[0-9]{1,3}\.[0-9]{1,3}'
if git grep -nIE "(^|[^0-9.])$private([^0-9.]|\.?\$|\.[^0-9])" | cut -d: -f1,2 | sed 's/^/  /' | grep .; then
  echo "  FAILED: the lines above hold a real address. Use a setting such as \${APPS_IP}, or 192.0.2.x in an example."
  failed=1
fi

echo "== No other passwords or tokens, in the files or in earlier commits"
gitleaks git --redact --no-banner --verbose . || failed=1

echo
if [ "$failed" -ne 0 ]; then
  echo "Something here should not be public. Look for FAILED or Finding above."
  echo "If it was already pushed, people may have seen it, so also change that password."
  exit 1
fi
echo "All good."
