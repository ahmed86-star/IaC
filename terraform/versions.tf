terraform {
  required_version = ">= 1.9"

  required_providers {
    proxmox = {
      source = "bpg/proxmox"
      # Still pre-1.0, so minor releases can contain breaking changes.
      version = "~> 0.127.0"
    }
  }
}

# The API token is read from the PROXMOX_VE_API_TOKEN environment variable, so
# that it never ends up in this repository.
provider "proxmox" {
  endpoint = var.proxmox_endpoint
  insecure = var.proxmox_insecure
}
