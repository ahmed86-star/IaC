output "vms" {
  description = "Where each VM runs and how to log in to it."
  value = {
    for name, vm in var.vms : name => {
      role  = vm.role
      node  = proxmox_virtual_environment_vm.k3s[name].node_name
      vm_id = proxmox_virtual_environment_vm.k3s[name].vm_id
      ip    = vm.ip
      ssh   = "ssh ${var.vm_username}@${vm.ip}"
    }
  }
}
