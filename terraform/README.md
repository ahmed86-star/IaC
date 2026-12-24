# Cluster VMs

This Terraform creates the six Ubuntu 24.04 VMs that k3s will run on. It stops there: installing k3s is a separate step.

Words in capitals, such as `ROUTER_IP` are placeholders. Replace them with your own values.

| VM | Runs on | vCPU | RAM | Disks |
|---|---|---|---|---|
| k3s-cp-1 | Machine 1 | 2 | 4 GB | 40 GB |
| k3s-cp-2 | Machine 2 | 2 | 4 GB | 40 GB |
| k3s-cp-3 | Machine 3 | 2 | 4 GB | 40 GB |
| k3s-worker-1 | Machine 3 | 2 | 6 GB | 50 + 150 GB |
| k3s-worker-2 | Machine 4 | 4 | 10 GB | 50 + 150 GB |
| k3s-worker-3 | Machine 5 | 8 | 10 GB | 50 + 150 GB |

Each VM has a fixed address. One more address is kept for the cluster itself, and a small range for apps.

## Why it is built this way

**Why Terraform?** You describe the VMs you want, and Terraform works out what to create or change. If a VM breaks, you can rebuild it from this folder instead of remembering what you clicked.

**Why three control planes on three machines?** The control plane keeps the cluster's state in a database called etcd. etcd only accepts changes while more than half of its members are up. With three members, two can carry on when one is lost. Two members would be no better than one, because losing either leaves only half. That protection only works if no two control planes share a physical machine.

**Why is one machine left out?** etcd writes to disk constantly and becomes unstable when writes are slow. The sixth machine has a hard disk instead of an SSD, so it only runs the Cloudflare tunnel.

**Why `local-lvm` for VM disks?** It is the SSD inside each node, so it is fast and does not depend on the NAS. The cost is that a VM cannot move to another node by itself. That is fine here, because Kubernetes handles a lost node by restarting its pods elsewhere.

**Why does each node download the Ubuntu image?** `local` and `local-lvm` have the same name everywhere, but they are separate disks on each node. A shared copy on the NAS would also work, but Terraform would then need permission to delete files there, and the NAS still holds old VM disks. Five downloads of about 600 MB are a small price for keeping Terraform away from it.

**Why a cloud image?** It is Ubuntu already installed. On first boot, a tool in it called cloud-init sets the hostname, IP address and your SSH key, so you never click through an installer. The image is pinned to one release and checksum, so all VMs start identical.

**Why a second disk on the workers?** Longhorn will store app data on it. If app data fills that disk, the operating system still has its own space.

**Why no memory ballooning?** Ballooning lets Proxmox take memory back from a running VM. Kubernetes places apps based on the memory it saw at startup, so taking some away can get apps killed.

## Before you start

1. **Check the DHCP range.** On your router (`http://ROUTER_IP`), make sure it does not hand out the addresses you picked for the VMs, the cluster and the apps. If it does, it can give a VM's address to a phone, and both will drop off the network at random. Shrink the range, or change the IPs in `variables.tf`. IPs are easy to change now, and hard once k3s is installed.

2. **Check the addresses are still free.** On any Proxmox node:

   ```bash
   for ip in CLUSTER_IP VM_1_IP VM_2_IP; do ping -c1 -W1 $ip >/dev/null && echo "$ip IN USE"; done; echo done
   ```

3. **Install Terraform on your Mac:**

   ```bash
   brew install hashicorp/tap/terraform
   ```

4. **Check your Mac can reach Proxmox.** This should print some HTML:

   ```bash
   curl -sk https://PROXMOX_IP:8006/ | head -5
   ```

5. **Have an SSH key.** If `cat ~/.ssh/id_ed25519.pub` finds nothing, run `ssh-keygen -t ed25519`.

## Create the Terraform user in Proxmox

Terraform gets its own user instead of `root`, so a mistake or a leaked token can do less damage. Run this once, on any node. Permissions are shared across the whole cluster.

```bash
# A pool is a folder for VMs. Terraform only gets VM rights inside this one.
pveum pool add k3s

pveum role add TerraformVM --privs "VM.Allocate VM.Audit VM.PowerMgmt VM.GuestAgent.Audit VM.Config.CDROM VM.Config.CPU VM.Config.Cloudinit VM.Config.Disk VM.Config.HWType VM.Config.Memory VM.Config.Network VM.Config.Options Pool.Audit"
pveum role add TerraformDisk --privs "Datastore.AllocateSpace Datastore.Audit"
pveum role add TerraformImage --privs "Datastore.Allocate Datastore.AllocateTemplate Datastore.Audit"
pveum role add TerraformNode --privs "Sys.Audit Sys.AccessNetwork"

pveum user add terraform@pve
pveum acl modify /pool/k3s --users terraform@pve --roles TerraformVM
pveum acl modify /storage/local-lvm --users terraform@pve --roles TerraformDisk
pveum acl modify /storage/local --users terraform@pve --roles TerraformImage
pveum acl modify /nodes --users terraform@pve --roles TerraformNode
pveum acl modify /sdn/zones/localnetwork --users terraform@pve --roles PVESDNUser

# Prints the token secret once. Save it in your password manager.
pveum user token add terraform@pve terraform --privsep 0
```

This user has no rights on anything outside the `k3s` pool, or on the NAS.

## Create the VMs

On your Mac, in this folder:

```bash
cp terraform.tfvars.example terraform.tfvars   # then paste in your public SSH key

# Paste the secret when asked. This keeps it out of your shell history.
read -rs TOKEN_SECRET
export PROXMOX_VE_API_TOKEN="terraform@pve!terraform=$TOKEN_SECRET"

terraform init    # downloads the Proxmox provider
terraform plan    # shows what would change, and changes nothing
terraform apply   # shows it again, then asks before doing it
```

The first plan should say **11 to add, 0 to change, 0 to destroy**: five images and six VMs. If it says anything else, stop and find out why.

Give the VMs a few minutes to install updates on first boot, then check one:

```bash
ssh ubuntu@WORKER_1_IP
cloud-init status --wait          # should end with: done
lsblk -o NAME,SIZE,SERIAL         # workers show a 150G disk with serial "longhorn"
```

## Good to know

- **Read every plan before you type yes.** "Must be replaced" means the VM and its disks are deleted and rebuilt. Changing a VM's `node` or `vm_id` does that.
- **Keep `terraform.tfstate`.** It is how Terraform remembers which VMs it owns. It stays on your Mac and is not in git, so back it up. Without it, Terraform tries to create everything again.
- **Never commit the token.** This repository is public. `.gitignore` covers state files and `terraform.tfvars`.
- **Updating Ubuntu:** a new `ubuntu_image` only affects VMs created after the change. Existing VMs get updates through `apt`.
- **Guest agent:** the Ubuntu image does not include `qemu-guest-agent`, which lets Proxmox shut a VM down cleanly and see its IP. Once it is installed in all six VMs, set `qemu_agent_enabled = true`.
- **"Can't lock file" errors:** the node was too busy. Run `terraform apply -parallelism=1`.
