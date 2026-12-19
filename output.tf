output "network" {
  description = "Libvirt virtual network summary (CIDR, gateway, and DHCP range when managed by Terraform)"
  value = {
    name         = local.effective_network_name
    managed      = var.create_network
    cidr         = var.create_network ? var.network_cidr : null
    gateway      = var.create_network ? local.network_gateway : null
    dhcp_enabled = var.create_network ? var.network_dhcp_enabled : null
    dhcp_range = var.create_network && var.network_dhcp_enabled ? {
      start = local.network_dhcp_start
      end   = local.network_dhcp_end
    } : null
  }
}

output "ssh_config_path" {
  description = "Path to the generated local SSH config snippet (null when disabled or no running VMs)"
  value       = length(local_file.ssh_config) > 0 ? local_file.ssh_config[0].filename : null
}

output "vm_ips" {
  description = "IPv4 addresses assigned to each running VM"
  value       = local.vm_ips
}

output "vm_details" {
  description = "Detailed runtime and hardware summary for each provisioned VM"
  value = {
    for key, vm in libvirt_domain.vm : key => {
      id            = vm.id
      uuid          = vm.uuid
      vcpu          = vm.vcpu
      memory_mib    = vm.memory
      running       = vm.running
      network       = local.vms[key].effective_network
      root_volume   = libvirt_volume.vm_volumes[key].path
      interfaces    = try(data.libvirt_domain_interface_addresses.vm_ip[key].interfaces, [])
      virsh_console = "virsh --connect ${var.libvirt_uri} console ${vm.name}"
    }
  }
}
