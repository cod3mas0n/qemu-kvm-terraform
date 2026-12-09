# Query VM interface addresses (v0.9.9 reliably iterates methods when source = "any")
data "libvirt_domain_interface_addresses" "vm_ip" {
  for_each = {
    for name, vm in local.vms : name => vm
    if vm.running
  }
  domain = libvirt_domain.vm[each.key].name
  source = each.value.wait_for_ip_source
}

output "vm_ips" {
  description = "IPv4 addresses assigned to each running VM"
  value = {
    for key, iface_data in data.libvirt_domain_interface_addresses.vm_ip :
    key => distinct(flatten([
      for iface in coalesce(iface_data.interfaces, []) : [
        for addr in coalesce(iface.addrs, []) : addr.addr
        if addr.type == "ipv4" && addr.addr != "127.0.0.1"
      ]
    ]))
  }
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
