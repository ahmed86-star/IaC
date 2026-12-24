# --- Proxmox connection ---

variable "proxmox_endpoint" {
  description = "URL of the Proxmox API. Any node works, because they are all in one cluster."
  type        = string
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
  description = "Size of the home network. 24 means addresses that differ only in the last number."
  type        = number
  default     = 24
}

variable "gateway" {
  description = "Router address."
  type        = string
}

variable "dns_servers" {
  description = "DNS servers for the VMs."
  type        = list(string)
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

  validation {
    condition     = alltrue([for vm in var.vms : contains(["control-plane", "worker"], vm.role)])
    error_message = "Each VM's role must be control-plane or worker."
  }

  validation {
    condition     = alltrue([for vm in var.vms : can(cidrhost("${vm.ip}/32", 0))])
    error_message = "Each VM's ip must be a plain IPv4 address, such as 192.0.2.21."
  }

  validation {
    condition     = length(distinct([for vm in var.vms : vm.ip])) == length(var.vms) && length(distinct([for vm in var.vms : vm.vm_id])) == length(var.vms)
    error_message = "Two VMs share an IP address or a VM ID."
  }

  validation {
    condition     = length(setintersection([for vm in var.vms : vm.vm_id], var.reserved_vm_ids)) == 0
    error_message = "A VM uses an ID from reserved_vm_ids."
  }

  validation {
    condition     = length(setintersection([for vm in var.vms : vm.node], var.excluded_nodes)) == 0
    error_message = "A VM is on a machine from excluded_nodes."
  }
}

variable "reserved_vm_ids" {
  description = "VM IDs that something else in Proxmox uses, or whose old disks still exist."
  type        = set(number)
  default     = []
}

variable "excluded_nodes" {
  description = "Machines that must stay out of the cluster."
  type        = set(string)
  default     = []
}
