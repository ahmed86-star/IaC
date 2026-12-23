locals {
  # Every node that will host at least one VM.
  nodes = toset([for vm in var.vms : vm.node])
}

# local-lvm and local are separate storage on each node, so each node downloads
# its own copy of the image.
resource "proxmox_download_file" "ubuntu" {
  for_each = local.nodes

  node_name    = each.key
  datastore_id = var.image_datastore
  content_type = "import"

  url                = "https://cloud-images.ubuntu.com/releases/noble/release-${var.ubuntu_image.release}/ubuntu-24.04-server-cloudimg-amd64.img"
  checksum           = var.ubuntu_image.sha256
  checksum_algorithm = "sha256"

  # Ubuntu names the file .img, but it is qcow2 and Proxmox checks the extension.
  file_name = "ubuntu-24.04-${var.ubuntu_image.release}.qcow2"

  # The release and checksum are pinned, so there is no newer file to look for.
  overwrite = false
}

resource "proxmox_virtual_environment_vm" "k3s" {
  for_each = var.vms

  name        = each.key
  description = "k3s ${each.value.role}. Managed by Terraform."
  tags        = sort(["k3s", "terraform", each.value.role])
  node_name   = each.value.node
  vm_id       = each.value.vm_id
  pool_id     = var.pool_id

  on_boot = true

  # When a node boots, start its control plane VM before its worker.
  startup {
    order    = each.value.role == "control-plane" ? 1 : 2
    up_delay = 30
  }

  operating_system {
    type = "l26"
  }

  cpu {
    cores = each.value.cores
    type  = "x86-64-v2-AES"
  }

  # No ballooning: Kubernetes schedules pods against the memory it sees at boot.
  memory {
    dedicated = each.value.memory
  }

  scsi_hardware = "virtio-scsi-single"
  boot_order    = ["scsi0"]

  disk {
    interface    = "scsi0"
    datastore_id = var.vm_datastore
    import_from  = proxmox_download_file.ubuntu[each.value.node].id
    size         = each.value.os_disk_size
    discard      = "on"
    iothread     = true
    ssd          = true
  }

  # Workers get a second, empty disk for Longhorn. The serial identifies it inside
  # the VM (lsblk -o NAME,SIZE,SERIAL), because names like sdb can change.
  dynamic "disk" {
    for_each = each.value.longhorn_disk_gb == null ? [] : [each.value.longhorn_disk_gb]

    content {
      interface    = "scsi1"
      datastore_id = var.vm_datastore
      size         = disk.value
      serial       = "longhorn"
      discard      = "on"
      iothread     = true
      ssd          = true
    }
  }

  network_device {
    bridge = var.network_bridge
  }

  # Ubuntu cloud images expect a serial console and can panic at boot without one.
  serial_device {}

  agent {
    enabled = var.qemu_agent_enabled
  }

  # Without the guest agent, a clean shutdown can hang, so destroy stops the VM.
  stop_on_destroy = true

  initialization {
    datastore_id = var.vm_datastore

    dns {
      servers = var.dns_servers
    }

    ip_config {
      ipv4 {
        address = "${each.value.ip}/${var.network_prefix_length}"
        gateway = var.gateway
      }
    }

    user_account {
      username = var.vm_username
      keys     = [for key in var.ssh_public_keys : trimspace(key)]
    }
  }
}
