# Homelab infrastructure

Code for my k3s homelab: a small Kubernetes cluster running in VMs on Proxmox.

- [terraform/](terraform/) creates the six Ubuntu VMs that k3s runs on.
- [ansible/](ansible/) installs k3s on those VMs and joins them into one cluster.
- [clusters/](clusters/) tells Flux, which runs inside the cluster, what to install from [infrastructure/](infrastructure/) and [apps/](apps/).

Start with [terraform/](terraform/), then [ansible/](ansible/), then [clusters/](clusters/).
