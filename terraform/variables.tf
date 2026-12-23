# --- Proxmox connection ---

variable "proxmox_endpoint" {
  description = "URL of the Proxmox API. Any node works, because they are all in one cluster."
  type        = string
  default     = "https://192.168.0.12:8006/"
}

variable "proxmox_insecure" {
  description = "Accept the self-signed certificate that Proxmox installs by default."
  type        = bool
  default     = true
}

variable "pool_id" {
  description = "Existing Proxmox pool that holds the VMs. The API token only has VM rights inside it."
  type        = string
  default     = "k3s"
}

# --- Access to the VMs ---

variable "ssh_public_keys" {
  description = "Public SSH keys that may log in to the VMs. Password login is not set up."
  type        = list(string)

  validation {
    condition     = length(var.ssh_public_keys) > 0 && alltrue([for key in var.ssh_public_keys : can(regex("^(ssh-|ecdsa-|sk-)", key))])
    error_message = "Give at least one public key, starting with ssh-, ecdsa- or sk-. Never put a private key here."
  }
}

variable "vm_username" {
  description = "Login user that cloud-init creates on each VM. It has passwordless sudo."
  type        = string
  default     = "ubuntu"
}

# --- Network ---

variable "network_bridge" {
  description = "Proxmox bridge that connects the VMs to the home network."
  type        = string
  default     = "vmbr0"
}

variable "network_prefix_length" {
  description = "Size of the home network. 24 means 192.168.0.0 to 192.168.0.255."
  type        = number
  default     = 24
}

variable "gateway" {
  description = "Router address."
  type        = string
  default     = "192.168.0.1"
}

variable "dns_servers" {
  description = "DNS servers for the VMs."
  type        = list(string)
  default     = ["192.168.0.1", "1.1.1.1"]
}

# --- Storage and image ---

variable "vm_datastore" {
  description = "Storage for VM disks. local-lvm is a separate SSD on each node."
  type        = string
  default     = "local-lvm"
}

variable "image_datastore" {
  description = "Storage for the downloaded Ubuntu image. Needs the Import content type."
  type        = string
  default     = "local"
}

variable "ubuntu_image" {
  description = "Ubuntu 24.04 cloud image, pinned to one dated release and its checksum."
  type = object({
    release = string
    sha256  = string
  })
  default = {
    release = "20261213"
    sha256  = "ce8aacfc51dca2628edf87901336f21d0443bb9961d8523e727f33d76c2c77e2"
  }
}

variable "qemu_agent_enabled" {
  description = "Turn on only after qemu-guest-agent is installed in the VMs. The Ubuntu image does not include it."
  type        = bool
  default     = false
}

# --- The VMs ---

variable "vms" {
  description = "The cluster VMs, keyed by hostname. Memory is in MiB and disks are in GiB."
  type = map(object({
    role             = string
    node             = string
    vm_id            = number
    ip               = string
    cores            = number
    memory           = number
    os_disk_size     = number
    longhorn_disk_gb = optional(number)
  }))

  default = {
    k3s-cp-1 = {
      role  = "control-plane", node = "pve-04", vm_id = 221, ip = "192.168.0.21"
      cores = 2, memory = 4096, os_disk_size = 40
    }
    k3s-cp-2 = {
      role  = "control-plane", node = "pve-05", vm_id = 222, ip = "192.168.0.22"
      cores = 2, memory = 4096, os_disk_size = 40
    }
    k3s-cp-3 = {
      role  = "control-plane", node = "pve-02", vm_id = 223, ip = "192.168.0.23"
      cores = 2, memory = 4096, os_disk_size = 40
    }
    k3s-worker-1 = {
      role  = "worker", node = "pve-02", vm_id = 224, ip = "192.168.0.24"
      cores = 2, memory = 6144, os_disk_size = 50, longhorn_disk_gb = 150
    }
    k3s-worker-2 = {
      role  = "worker", node = "pve-03", vm_id = 225, ip = "192.168.0.25"
      cores = 4, memory = 10240, os_disk_size = 50, longhorn_disk_gb = 150
    }
    k3s-worker-3 = {
      role  = "worker", node = "pve-06", vm_id = 226, ip = "192.168.0.26"
      cores = 8, memory = 10240, os_disk_size = 50, longhorn_disk_gb = 150
    }
  }

  validation {
    condition     = alltrue([for vm in var.vms : contains(["control-plane", "worker"], vm.role)])
    error_message = "Each VM's role must be control-plane or worker."
  }

  validation {
    condition     = alltrue([for vm in var.vms : can(cidrhost("${vm.ip}/32", 0))])
    error_message = "Each VM's ip must be a plain IPv4 address, such as 192.168.0.21."
  }

  validation {
    condition     = length(distinct([for vm in var.vms : vm.ip])) == length(var.vms) && length(distinct([for vm in var.vms : vm.vm_id])) == length(var.vms)
    error_message = "Two VMs share an IP address or a VM ID."
  }

  validation {
    # 100 is the cloudflared container. 105 to 108 still have old disk images on the NAS.
    condition     = length(setintersection([for vm in var.vms : vm.vm_id], [100, 105, 106, 107, 108])) == 0
    error_message = "VM IDs 100 and 105 to 108 are reserved."
  }

  validation {
    condition     = alltrue([for vm in var.vms : vm.node != "pve1"])
    error_message = "pve1 stays out of the cluster. It runs the cloudflared container."
  }
}
