# Install Kubernetes with Ansible

This turns the six VMs from [../terraform/](../terraform/) into one Kubernetes cluster running [k3s](https://docs.k3s.io/), a small version of Kubernetes that comes as a single program.

Terraform creates machines. Ansible logs in to them over SSH and sets them up. It checks what is already done first, so you can run it again at any time and it only changes what is different.

Words in capitals, such as `CLUSTER_IP`, are placeholders. Replace them with your own values.

## What you get

| Part | Job |
|---|---|
| k3s-cp-1, k3s-cp-2, k3s-cp-3 | Control plane: the cluster's brain |
| k3s-worker-1, k3s-worker-2, k3s-worker-3 | Workers: run your apps |
| One shared address | How you and the workers reach the control plane |

## Why it is built this way

**Why three control planes?** The cluster remembers everything (which apps exist, where they run, their secrets) in a database called etcd. Each control plane has a full copy, and a change only counts once more than half of them agree. With three, two can still agree if one dies. With two, losing either one stops the cluster, so two is worse than one.

**Why a shared address?** If the workers and your Mac used the address of `k3s-cp-1`, losing that one VM would cut them off even though two control planes were fine. [kube-vip](https://kube-vip.io/) runs on all three, and one of them holds the shared address. If that one stops, another takes the address over in about 20 seconds. Your apps keep running in the meantime.

**Why keep apps off the control plane?** etcd needs quick answers from its disk and CPU, and these VMs only have 4 GB of memory. A "taint" tells Kubernetes not to put apps there. A few cluster services, such as DNS, are allowed anyway.

**Why turn off Traefik, ServiceLB and local storage?** k3s includes a web entrance (Traefik), a simple load balancer and basic storage. Flux installs our own versions, described in [../clusters/](../clusters/), and two of each would fight. Until Flux is installed, use `kubectl port-forward` to open an app.

**Why does it format a disk?** Each worker has an empty 150 GB disk for Longhorn, separate from the disk Ubuntu runs on, so app data can't fill up the VM. The playbook finds it by the serial `longhorn` that Terraform gave it, and mounts it at `/var/lib/longhorn`. It only formats an empty disk. If it finds another kind of filesystem there, it stops.

**Why one VM at a time?** If a setting is wrong, it breaks one VM and Ansible stops, while the other two control planes keep the cluster running.

**Where is the join token?** A new machine needs a secret token to join. k3s makes it up on the first control plane, and Ansible copies it straight to the others. It is never in this public repository.

## Before you start

On your Mac:

```bash
brew install ansible kubectl
cd ~/IaC/ansible
cp hosts.example.yml hosts.yml   # only the first time, then fill in your addresses
ansible k3s -m ping     # all six should answer "pong"
```

## Install

```bash
ansible-playbook site.yml
```

It takes several minutes. The last step lists six nodes, and every one should say `Ready`.

Then use the cluster from your Mac. The login file is saved outside this repository:

```bash
export KUBECONFIG=~/.kube/homelab.yaml   # add this line to ~/.zshrc to keep it
kubectl get nodes
kubectl get pods -A
```

**That file is the admin password to the whole cluster.** Never commit or share it.

## See it survive a failure

This is the best way to understand the design. Stop one control plane and watch the rest carry on:

```bash
ssh ubuntu@CONTROL_PLANE_1_IP sudo poweroff
kubectl get nodes     # may fail for about 20 seconds, then k3s-cp-1 becomes NotReady
```

Start the VM again in Proxmox and it rejoins by itself. Only ever do this with one control plane at a time.

## Good to know

- **Upgrading k3s:** change `k3s_version` in `group_vars/all.yml` and run the playbook again. Go up one minor version at a time (1.37 to 1.38, not to 1.39), and read the release notes first.
- **Rebuilding a VM:** run `kubectl delete node <name>` first, so the cluster forgets the old one. Then recreate the VM, remove its old SSH key with `ssh-keygen -R <ip>`, and run the playbook. This works for `k3s-cp-1` too: it joins the others instead of starting a new cluster.
- **Always run it for all VMs.** Do not use `--limit`. The playbook has to look at every control plane to know whether a cluster already exists.
- **Backups:** each control plane saves a copy of etcd twice a day in `/var/lib/rancher/k3s/server/db/snapshots`. Those are on the same VMs, so they don't help if you lose all three. Restoring also needs the token in `/var/lib/rancher/k3s/server/token`. Copying both to the NAS is a later step.
- **Proxmox guest agent:** the playbook installs it. To use it, set `qemu_agent_enabled = true` in Terraform and apply. Then shut each VM down and start it again, one at a time, because a normal reboot does not add the new virtual device.
