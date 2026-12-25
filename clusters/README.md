# Run the cluster from git with Flux

[Flux](https://fluxcd.io/) runs inside the cluster and reads this repository. When the `main` branch changes, Flux changes the cluster to match. It is the third step, after [../terraform/](../terraform/) made the VMs and [../ansible/](../ansible/) installed k3s on them.

**Once Flux is installed, merging to `main` changes the live cluster.** Before that, these files do nothing.

Words in capitals, such as `APPS_IP`, and the domain `example.com` are placeholders. Replace them with your own values.

## What you get

| Part | Job | Version |
|---|---|---|
| [Flux](https://fluxcd.io/) | Installs everything below from this repository | v2.10.2 |
| [MetalLB](https://metallb.io/) | Load balancer: gives services an address on the home network | 0.16.2 |
| [Traefik](https://doc.traefik.io/traefik/) | Web entrance: sends each request to the right app | v3.8.2 (chart 43.3.1) |
| [Longhorn](https://longhorn.io/) | Storage: keeps two copies of app data on different workers | 1.13.1 |
| [Prometheus and Grafana](https://github.com/prometheus-community/helm-charts/tree/main/charts/kube-prometheus-stack) | Monitoring: collects measurements and draws them as graphs | chart 96.9.5 |
| [Flux web page](https://fluxoperator.dev/web-ui/) | Shows what Flux installed and what failed. Read-only | 0.65.0 |
| [Vaultwarden](https://github.com/dani-garcia/vaultwarden) | Password manager. Works with the Bitwarden apps | 1.38.0 |
| [Open WebUI](https://docs.openwebui.com/) | Private AI chat page. The AI runs on a Mac | v0.14.3 |
| whoami | A tiny test page, to prove that it all works | v1.12.0 |

## Why it is built this way

**Why Flux?** If you type `kubectl` commands by hand, only the cluster knows what you did. If you lose the cluster, you lose that too. With Flux, git holds the full description, so a new cluster can install the same apps again. It also undoes manual changes to what it manages, so git stays true. It does not store the data inside your apps. That is what Longhorn's backups are for.

**Why a load balancer?** Apps run at addresses that only exist inside the cluster. A Kubernetes service of type `LoadBalancer` asks for an address on your home network, but something has to provide it. In the cloud the provider does. At home MetalLB does: one worker answers for the address, and another takes over if that worker fails.

**Why Traefik too?** Without it, every app would use up one of the ten addresses. Traefik takes one address and looks at the name or path in each request to pick the app. A rule for that is called an Ingress.

**Why Longhorn?** The storage that comes with k3s keeps data on one VM. If that VM dies, so does the app's data. Longhorn writes everything to two workers at once, so an app can restart on another one and find its data.

**Why two copies and backups?** Copies protect you from a broken machine. They don't protect you from deleting the wrong thing, because both copies delete it. Backups on the NAS do.

**Why Prometheus and Grafana?** Prometheus asks every VM and app for its numbers every 30 seconds and stores them. Grafana reads them and draws the graphs. You need both, because Grafana stores no measurements itself.

**Why is Flux not given a GitHub token?** The repository is public, so Flux can read it without one. That is one less secret in the cluster. See [If you make the repository private](#if-you-make-the-repository-private).

## How the files fit together

```
clusters/homelab/
  flux-system/         Flux itself, and which repository it follows
  infrastructure.yaml  the order to install the parts below
  apps.yaml            your apps, after Traefik and Longhorn
infrastructure/        one folder for each part
  settings/            the addresses of your home network, encrypted
apps/                  one folder for each app
```

The order matters. MetalLB must run before it accepts its address list, and Traefik only counts as healthy once it has an address. In the files, `dependsOn` says what waits for what.

A `HelmRelease` file is a request to install a Helm chart, which is a ready-made package of Kubernetes files. It pins the version and holds only the settings that differ from the defaults.

## Install

Do these in order. Each one is safe to repeat.

### 1. Let the workers use the NAS

On the NAS, edit the NFS permissions of the folder for backups and allow read and write for the three workers. NFS version 4 must be on.

Also reserve the NAS's address in your router, so no other device can get it.

Longhorn works without this step, but it can't make backups.

### 2. Get the VMs ready

First check that nothing uses the storage that came with k3s, because this step removes it. The answer should be `No resources found`:

```bash
kubectl get pvc -A
```

Then run the playbook. It installs Longhorn's packages, and formats and mounts the empty 150 GB disk on each worker. It also restarts k3s on the control planes, one at a time:

```bash
cd ~/IaC && git pull
cd ansible && ansible-playbook site.yml
```

### 3. Install Flux

```bash
brew install fluxcd/tap/flux
cd ~/IaC
flux check --pre

kubectl apply --server-side -f clusters/homelab/flux-system/gotk-components.yaml
kubectl -n flux-system wait --for=condition=Available deployment --all --timeout=5m
kubectl apply --server-side -f clusters/homelab/flux-system/gotk-sync.yaml
```

The first `apply` installs Flux and the last one points it at this repository. From here Flux does the rest, and also looks after itself.

### 4. Give the cluster the key to the encrypted passwords

Passwords in this repository are locked with a key that is kept on your Mac. Flux needs a copy to read them:

```bash
kubectl -n flux-system create secret generic sops-age \
  --from-file=age.agekey=$HOME/.config/sops/age/homelab.agekey
```

Flux needs it for the addresses of your home network too, so most parts stay `False` under `READY` until it has the key.

### 5. Watch it work

```bash
flux get kustomizations --watch
```

Everything should say `True` under `READY` after 10 to 15 minutes. Until then, `dependency ... is not ready` is normal: it is waiting its turn. Press Ctrl+C to stop watching.

## Check it

**Web entrance.** Open `http://APPS_IP/whoami`. Reload a few times and `Hostname` changes, because two copies take turns.

**Storage.** `longhorn (default)` should be the only default:

```bash
kubectl get storageclass
kubectl -n longhorn-system get nodes.longhorn.io    # three workers, all READY
kubectl -n longhorn-system get backuptargets        # AVAILABLE should be true
```

**Monitoring.** Open `http://APPS_IP/grafana` and sign in as `admin`. [Passwords](#passwords) shows how to look up the password. Good dashboards to start with:

- *Node Exporter / Nodes*: processor, memory and disk of each VM.
- *Kubernetes / Compute Resources / Cluster*: which apps use the most.

It watches the six VMs, not the Proxmox machines under them. Measurements are kept for 15 days, or less if they reach 8 GB.

**The Longhorn and Flux pages.** Open `https://longhorn.example.com` and `https://flux.example.com`. [Open an app from outside home](#open-an-app-from-outside-home) shows how to set up those names. Both ask for the same login, `admin`, and [Passwords](#passwords) shows how to look up the password.

The Flux page can't change anything. The Longhorn page can delete volumes, so be careful there.

If the tunnel is down, this opens the Longhorn page only for your Mac, at http://localhost:8080, until you press Ctrl+C:

```bash
kubectl -n longhorn-system port-forward svc/longhorn-frontend 8080:80
```

## Add an app

1. Copy `apps/whoami/` to `apps/<name>/`. Change the names, the image and the port.
2. In the Ingress, use either a different `path`, or a `host` name that your DNS points at `APPS_IP`.
3. Add `- <name>` to `apps/kustomization.yaml`.
4. Open a pull request, wait until [the checks](#checks-before-a-merge) are green, and merge it to `main`. Flux notices within a minute or so. To hurry it: `flux reconcile kustomization apps --with-source`.

To keep data, ask for storage with a PersistentVolumeClaim and mount it in the app. Longhorn creates the volume:

```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: data
  namespace: my-app
spec:
  accessModes: [ReadWriteOnce]
  resources:
    requests:
      storage: 5Gi
```

**Removing an app from git deletes it and its data from the cluster.** To protect a claim, add the annotation `kustomize.toolkit.fluxcd.io/prune: disabled` to it. Put the same annotation on the app's namespace, because deleting a namespace deletes everything in it.

## Checks before a merge

A merge reaches the cluster within a minute or so, so every pull request is checked first. This is the CI in CI/CD, and Flux is the CD:

| Check | What it catches |
|---|---|
| Kubernetes files | Misspelled settings, missing files, a `${NAME}` that doesn't exist, a Helm chart version that doesn't exist |
| Terraform | Mistakes in the code. It can't show what would change, so still run `terraform plan` |
| Ansible | Mistakes in the playbook |
| Shell scripts | Common mistakes in `.sh` files |
| Passwords and addresses | Readable passwords and keys, and addresses of the home network |
| **Ready to merge** | Green only when all of the above are green |

They run on GitHub's computers from [`.github/workflows/checks.yaml`](../.github/workflows/checks.yaml), without any password or way into the homelab. Because of that they can't tell whether an app really works once it is installed. After a merge, `flux get kustomizations` shows that.

**When one is red:** open it on the pull request, then look for the first `FAILED`. Fix the file and push again, and the checks start over.

**The password check is a safety net, not a lock.** The repository is public, so anything you push can be read right away, also on a branch. If the check finds a password, change that password too. It doesn't know your domain or your public address, so look out for those yourself.

## Open an app from outside home

A [Cloudflare tunnel](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/) runs next to the cluster, on a Proxmox machine of its own. It connects out to Cloudflare, so the router needs no open ports. A route in the Cloudflare dashboard maps a name to an address at home. The routes are not in this repository.

To add a route: in the Cloudflare dashboard under Networking, Tunnels, your tunnel, Routes, add a published application with the name and the service URL `http://APPS_IP`.

**A route puts the page on the public internet, so the page must ask for a password first.** Grafana has its own login. Longhorn and Flux have none, so Traefik asks for one in front of them. Check in a private window that you are asked.

For a second lock, [Cloudflare Access](https://developers.cloudflare.com/cloudflare-one/access-controls/applications/http-apps/self-hosted-public-app/) can ask who you are before anyone sees the page at all.

For another app, give its Ingress the `host` name and then add its route. If the app has no login, first copy the `router.middlewares` line from `infrastructure/dashboards/longhorn.yaml`. The service URL stays the same, because Traefik picks the app by name.

## Addresses

The domain and the addresses of the home network are encrypted too, in `infrastructure/settings/home-network.yaml`. The two for the AI chat are in `local-ai.yaml` next to it. To see or change them, with the key from [Passwords](#passwords):

```bash
sops edit infrastructure/settings/home-network.yaml
```

Flux fills them in where a file says `${DOMAIN}`, `${APPS_IP}`, `${APPS_IP_RANGE}` or `${NAS_BACKUPS}`. It does that for each entry in `clusters/homelab/` that has `substituteFrom`. If a file in one of those folders needs a literal `${NAME}`, for example in a script, write `$${NAME}`.

## Passwords

**Never put a readable password in this repository.** It is public. Encrypt it with [SOPS](https://getsops.io/) first, as `infrastructure/monitoring/grafana-login.yaml` does.

There are two keys. The public one, in `.sops.yaml`, can only lock, so anyone may see it. The private one unlocks. It exists on your Mac in `~/.config/sops/age/homelab.agekey` and in the cluster. **Keep a copy of that file somewhere outside this cluster, so not only in Vaultwarden.** You need the key to rebuild the cluster, and Vaultwarden is gone until the cluster is back. If you lose it, you have to make new passwords.

Tell SOPS where the key is. Add this line to `~/.zshrc` to make it permanent:

```bash
export SOPS_AGE_KEY_FILE=~/.config/sops/age/homelab.agekey
```

Look up the password for the Longhorn and Flux pages:

```bash
sops decrypt --extract '["stringData"]["password"]' infrastructure/dashboards/login.yaml
```

Look up the Grafana password:

```bash
sops decrypt --extract '["stringData"]["admin-password"]' infrastructure/monitoring/grafana-login.yaml
```

To add a password for another app, write a normal Kubernetes Secret and run `sops encrypt --in-place <file>` before you commit it. Files in `infrastructure/monitoring` and `infrastructure/dashboards` are unlocked already. For another folder, copy the `decryption` part of `monitoring` in `clusters/homelab/infrastructure.yaml` to the entry that installs it. Also copy the `patches` part of `infrastructure/monitoring/kustomization.yaml`, so that Flux leaves the password as it is.

Grafana reads its password only on the first start. After that, change it in Grafana itself.

## Vaultwarden, the password manager

It is a small server that speaks the same language as [Bitwarden](https://bitwarden.com/), so you use the normal Bitwarden apps and browser extensions with it. Your passwords are encrypted on your device before they are sent, with a key made from your master password. The server never sees that password, so nobody can recover it for you.

**Open it at `https://vault.example.com`, also at home.** It refuses to work over plain `http://`. The tunnel adds the HTTPS.

**Nobody can sign up.** The page is on the internet, so `SIGNUPS_ALLOWED` is `false`. To let one person make an account, invite their address from your Mac:

```bash
export KUBECONFIG=~/.kube/homelab.yaml
./apps/vaultwarden/invite.sh you@example.com
```

Then they open `https://vault.example.com/#/signup` and use exactly that address. No email is sent. Until they sign up, anyone who guesses the address could take the invitation, so do it right away.

**Turn on two-step login** in Settings, Security, Two-step login, with an authenticator app. Print the recovery code. Don't put Cloudflare Access in front of this page, because it can block the Bitwarden phone apps.

**In the apps:** on the login screen, set the server to self-hosted and enter `https://vault.example.com`.

**Backups:** at 07:30 UTC a job makes a clean copy of the database in the same volume. At 08:00 UTC Longhorn backs up that volume to the NAS. To go back to one of the copies, list them, then put one in place. The database it replaces is kept in a `replaced-...` folder:

```bash
kubectl -n vaultwarden exec deploy/vaultwarden -- sh -c 'ls -l /data/db_*'
kubectl -n vaultwarden exec deploy/vaultwarden -- sh -ec '
  copy=db_20270101_073000.sqlite3 # one from the list
  cd /data
  old=replaced-$(date +%Y%m%d-%H%M%S)
  cp $copy new.sqlite3
  mkdir $old
  mv db.sqlite3* $old/
  mv new.sqlite3 db.sqlite3
  kill 1'
```

The last line restarts Vaultwarden. Everything saved after that copy is missing.

**Keep these on paper or in another safe place:** the master password, the two-step recovery code, and the key from "Passwords" above.

**Updates:** new versions often fix security problems, so install them soon. Change the version in both `vaultwarden.yaml` and `database-copy.yaml`.

## Open WebUI, the private AI chat

Two parts work together. **Ollama** runs the AI models on a Mac, because a Mac's graphics chip can use all of its memory and the workers have no graphics card for this. **Open WebUI** is the chat page, and runs in the cluster like any other app. Nothing you type leaves your home.

**It only works at home.** The page has an address of its own, `CHAT_IP`, and doesn't go through Traefik. The Cloudflare tunnel ends at Traefik, so it can't reach this page.

### 1. Set up the Mac

Do this on the Mac that will run the models:

1. Install [Ollama](https://ollama.com/download) and open it.
2. In Ollama's settings, allow access from the network and set the context length to 32k. Ollama has no password, so every device on your home network can then use it. Never forward its port in your router.
3. In System Settings, Energy, turn on *Prevent automatic sleeping when the display is off*.
4. Reserve an address for the Mac in your router.
5. Download the chat model (about 14 GB) and the small one that searches in your documents:

```bash
ollama pull gpt-oss:20b
ollama pull nomic-embed-text
```

### 2. Tell the cluster where the Mac is

Change `AI_MAC_IP` to the Mac's address, then open a pull request and merge it. [Passwords](#passwords) shows how to set up the key this needs:

```bash
sops edit infrastructure/settings/local-ai.yaml
```

### 3. Make your account

Open `http://CHAT_IP` and sign up **right after the first install**. The first account becomes the administrator, and after that nobody else can sign up. The email address is only a login name.

**No models in the list?** The page can't reach the Mac. Check that the Mac is awake, then ask it from inside the cluster:

```bash
kubectl -n open-webui exec deploy/open-webui -- curl -s -m 5 http://ai-mac:11434/api/tags
```

**Settings:** most of the settings in `open-webui.yaml` only count on the first start. After that, change them on the page itself, under Admin Panel, Settings.

## Good to know

- **Backups:** Longhorn copies every volume to the NAS daily at 08:00 UTC and keeps seven. Test a restore before you rely on them.
- **When something is stuck:** `flux get all -A` shows what failed and why. Then `kubectl -n <namespace> get pods` and `kubectl -n <namespace> describe pod <name>`.
- **Pausing Flux:** `flux suspend kustomization apps` lets you try things by hand. `flux resume kustomization apps` puts git back in charge.
- **Upgrading a part:** change `version` in its `release.yaml` and merge. Read the release notes first. Take Longhorn up one minor version at a time, because it can't go back down.
- **Upgrading Flux:** `flux install --export > clusters/homelab/flux-system/gotk-components.yaml`, then merge. This uses the version of the `flux` program on your Mac.
- **Kubernetes version:** Longhorn 1.13 requires Kubernetes 1.34 or newer, but its makers tested it only up to 1.36. This cluster runs 1.37.

## If you make the repository private

Flux would lose access and stop updating. Give it a read-only key first:

```bash
flux create secret git flux-system --url=ssh://git@github.com/ahmed86-star/IaC
```

Add the public key it prints to the repository on GitHub under Settings, Deploy keys. Then in `gotk-sync.yaml`, change `url` to `ssh://git@github.com/ahmed86-star/IaC` and add this under `spec`, and merge that before you switch the repository to private:

```yaml
  secretRef:
    name: flux-system
```
