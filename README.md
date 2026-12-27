<div align="center">

<img src=".github/assets/banner.svg" alt="Homelab: six small computers, one Kubernetes cluster, all of it in code" width="100%">

<br><br>

<a href="https://www.proxmox.com"><img src=".github/assets/logos/proxmox.svg" alt="Proxmox" title="Proxmox" height="48"></a>&nbsp;&nbsp;&nbsp;
<a href="https://ubuntu.com"><img src=".github/assets/logos/ubuntu.svg" alt="Ubuntu" title="Ubuntu" height="48"></a>&nbsp;&nbsp;&nbsp;
<a href="https://k3s.io"><img src=".github/assets/logos/k3s.svg" alt="k3s" title="k3s" height="48"></a>&nbsp;&nbsp;&nbsp;
<a href="https://www.terraform.io"><img src=".github/assets/logos/terraform.svg" alt="Terraform" title="Terraform" height="48"></a>&nbsp;&nbsp;&nbsp;
<a href="https://docs.ansible.com"><img src=".github/assets/logos/ansible.svg" alt="Ansible" title="Ansible" height="48"></a>&nbsp;&nbsp;&nbsp;
<a href="https://fluxcd.io"><img src=".github/assets/logos/flux.svg" alt="Flux" title="Flux" height="48"></a>&nbsp;&nbsp;&nbsp;
<a href="https://longhorn.io"><img src=".github/assets/logos/longhorn.svg" alt="Longhorn" title="Longhorn" height="48"></a>&nbsp;&nbsp;&nbsp;
<a href="https://prometheus.io"><img src=".github/assets/logos/prometheus.svg" alt="Prometheus" title="Prometheus" height="48"></a>&nbsp;&nbsp;&nbsp;
<a href="https://grafana.com"><img src=".github/assets/logos/grafana.svg" alt="Grafana" title="Grafana" height="48"></a>

[Overview](#-overview) · [What I run](#-what-i-run) · [How it works](#-how-it-works) · [Security](#-security) · [Hardware](#-hardware) · [Guides](#-guides)

</div>

---

## 📖 Overview

This is my homelab: a Kubernetes cluster that runs on six small computers at home. The virtual machines, the cluster and the apps are all written as code in this repository, so I can rebuild it instead of remembering what I clicked.

I use it to learn Kubernetes by running real things on it. The guides in each folder explain **why** each part is there, not only how to install it.

- **Built to survive a failure.** Three control planes run on three different machines, so the cluster keeps working when one stops.
- **Git is in charge.** When I merge a change, Flux applies it to the cluster within a minute or so.
- **Mistakes are caught early.** GitHub [checks every change](clusters/README.md#checks-before-a-merge) before I merge it.
- **Data has copies.** Longhorn keeps every volume on two machines and backs it up to a NAS every day.

## 🧰 What I run

| Tool | What it does here |
|---|---|
| **Machines** | |
| <img src=".github/assets/logos/proxmox.svg" alt="" width="28" align="absmiddle">&nbsp; [Proxmox VE](https://www.proxmox.com) | Runs the virtual machines on all six computers |
| <img src=".github/assets/logos/ubuntu.svg" alt="" width="28" align="absmiddle">&nbsp; [Ubuntu 24.04](https://ubuntu.com) | The system inside every virtual machine |
| <img src=".github/assets/logos/nas.svg" alt="" width="28" align="absmiddle">&nbsp; [Synology NAS](https://www.synology.com) | Holds the backups |
| **Automation** | |
| <img src=".github/assets/logos/terraform.svg" alt="" width="28" align="absmiddle">&nbsp; [Terraform](https://www.terraform.io) | Creates the virtual machines |
| <img src=".github/assets/logos/ansible.svg" alt="" width="28" align="absmiddle">&nbsp; [Ansible](https://docs.ansible.com) | Sets them up and installs k3s |
| <img src=".github/assets/logos/flux.svg" alt="" width="28" align="absmiddle">&nbsp; [Flux](https://fluxcd.io) | Keeps the cluster the same as this repository |
| <img src=".github/assets/logos/helm.svg" alt="" width="28" align="absmiddle">&nbsp; [Helm](https://helm.sh) | Ready-made packages that Flux installs |
| <img src=".github/assets/logos/sops.svg" alt="" width="28" align="absmiddle">&nbsp; [SOPS](https://getsops.io) | Encrypts passwords before they go into git |
| **Cluster** | |
| <img src=".github/assets/logos/k3s.svg" alt="" width="28" align="absmiddle">&nbsp; [k3s](https://k3s.io) | A small version of Kubernetes |
| <img src=".github/assets/logos/longhorn.svg" alt="" width="28" align="absmiddle">&nbsp; [Longhorn](https://longhorn.io) | Storage with two copies of everything |
| <img src=".github/assets/logos/metallb.svg" alt="" width="28" align="absmiddle">&nbsp; [MetalLB](https://metallb.io) | Gives services an address on my home network |
| <img src=".github/assets/logos/traefik.svg" alt="" width="28" align="absmiddle">&nbsp; [Traefik](https://traefik.io/traefik) | Sends each web request to the right app |
| <img src=".github/assets/logos/cloudflare.svg" alt="" width="28" align="absmiddle">&nbsp; [Cloudflare Tunnel](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/) | Reaches my apps from outside without opening a port on my router |
| **Apps** | |
| <img src=".github/assets/logos/prometheus.svg" alt="" width="28" align="absmiddle">&nbsp; [Prometheus](https://prometheus.io) | Collects measurements from every VM and app |
| <img src=".github/assets/logos/grafana.svg" alt="" width="28" align="absmiddle">&nbsp; [Grafana](https://grafana.com) | Draws them as dashboards |
| <img src=".github/assets/logos/vaultwarden.svg" alt="" width="28" align="absmiddle">&nbsp; [Vaultwarden](https://github.com/dani-garcia/vaultwarden) | My own password manager, used with the Bitwarden apps |
| <img src=".github/assets/logos/open-webui.svg" alt="" width="28" align="absmiddle">&nbsp; [Open WebUI](https://github.com/open-webui/open-webui) | My own private AI chat. The AI runs on a Mac at home |

## 🔧 How it works

Three tools do the building, one after the other. After that, I only change files in git.

```mermaid
flowchart LR
    T["Terraform<br/>creates the VMs"] --> A["Ansible<br/>installs k3s"] --> F["Flux<br/>installs everything else"]
    G["This repository"] -- "every merge" --> F
```

This is how a visit to one of my apps gets there, and where its data goes:

```mermaid
flowchart LR
    U["Me, away from home"] --> C["Cloudflare Tunnel"] --> T["Traefik"]
    H["Me, at home"] --> T
    subgraph cluster["k3s cluster"]
        T --> P["Apps"] --> L["Longhorn<br/>2 copies"]
    end
    L -- "daily backup" --> N["NAS"]
```

## 🔒 Security

- **Passwords are encrypted.** SOPS locks them before they are committed. The key that unlocks them is never in git.
- **No open ports.** The Cloudflare tunnel connects outwards, so my apps need no open port on my router.
- **Admin pages ask for a login.** Where a tool has no login of its own, Traefik adds one.
- **Small permissions.** Terraform has its own Proxmox user that can only touch the cluster's virtual machines.

## 💻 Hardware

Nothing here is a big server. All of it is small computers.

| Machines | CPU | Memory | Disk | Runs |
|:---:|---|---|---|---|
| 1 | Ryzen 7 PRO 4750U, 8 cores | 16 GB | NVMe SSD | The largest worker |
| 2 | 4 cores | 16 GB | NVMe SSD | Workers and a control plane |
| 2 | 4 cores | 16 GB | SATA SSD | Control planes |
| 1 | 4 cores | 8 GB | Hard disk | The tunnel, outside the cluster |

<details>
<summary><strong>The six virtual machines</strong></summary>

<br>

| Virtual machines | Job | vCPU each | Memory each | Disk each |
|:---:|---|:---:|:---:|---|
| 3 | Control plane: the cluster's brain | 2 | 4 GB | 40 GB |
| 3 | Workers: run the apps | 2, 4 and 8 | 6, 10 and 10 GB | 50 GB, plus 150 GB for Longhorn |

</details>

## 📚 Guides

Each folder has its own guide. Read them in this order:

| Step | Folder | What you learn |
|:---:|---|---|
| 1 | [`terraform/`](terraform/) | Create the virtual machines on Proxmox |
| 2 | [`ansible/`](ansible/) | Turn them into one Kubernetes cluster |
| 3 | [`clusters/`](clusters/) | Let Flux run the cluster from git, add apps, make backups |

What Flux installs is in [`infrastructure/`](infrastructure/) (the parts the cluster needs) and [`apps/`](apps/) (the apps).

## 📌 Next

- [ ] Email alerts when something breaks
- [ ] Copies of the cluster's own database on the NAS

---

<div align="center">

The layout of this page was inspired by [Mafyuh/iac](https://github.com/Mafyuh/iac).
Logos belong to their owners. Most come from [Dashboard Icons](https://github.com/homarr-labs/dashboard-icons).

</div>
