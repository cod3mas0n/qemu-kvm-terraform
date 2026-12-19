locals {
  raw_vms = length(var.vms) > 0 ? var.vms : var.os_images

  effective_network_name = (
    var.create_network ? libvirt_network.vm_network[0].name : var.network_name
  )

  network_prefix  = tonumber(split("/", var.network_cidr)[1])
  network_gateway = cidrhost(var.network_cidr, 1)

  default_network_dhcp_start = (
    local.network_prefix <= 24
    ? cidrhost(var.network_cidr, 128)
    : cidrhost(var.network_cidr, 2)
  )
  default_network_dhcp_end = cidrhost(var.network_cidr, -2)

  network_dhcp_start = coalesce(var.network_dhcp_start, local.default_network_dhcp_start)
  network_dhcp_end   = coalesce(var.network_dhcp_end, local.default_network_dhcp_end)

  vault_pw_path = (
    startswith(var.vault_password_file, "/")
    ? var.vault_password_file
    : "${path.module}/${var.vault_password_file}"
  )

  # Expand each VM definition according to its `count`:
  #   count = 0 -> skipped (nothing provisioned, base volume not uploaded)
  #   count = 1 -> single VM named "<name>" (backward-compatible)
  #   count > 1 -> "<name>-1" .. "<name>-<count>"
  expanded_vms = flatten([
    for name, vm in local.raw_vms : [
      for idx in range(vm.count) : {
        key            = vm.count == 1 ? name : "${name}-${idx + 1}"
        base_name      = name
        instance_index = idx + 1
        vm             = vm
      }
    ]
  ])

  vms = {
    for item in local.expanded_vms : item.key => merge(item.vm, {
      effective_pool = coalesce(item.vm.pool, var.storage_pool)
      effective_network = (
        item.vm.network_name == null || (var.create_network && item.vm.network_name == var.network_name)
        ? local.effective_network_name
        : item.vm.network_name
      )
      effective_host = (
        item.vm.count == 1
        ? coalesce(item.vm.hostname, item.base_name)
        : "${coalesce(item.vm.hostname, item.base_name)}-${item.instance_index}"
      )
      disk_bytes = (
        item.vm.disk_size != null
        ? item.vm.disk_size
        : coalesce(item.vm.disk_size_gb, 10) * 1073741824
      )
      base_key = "${coalesce(item.vm.pool, var.storage_pool)}:${item.vm.image_path}"
      cloud_init_file = (
        item.vm.cloud_init != null
        ? (
          endswith(item.vm.cloud_init, ".yaml") || endswith(item.vm.cloud_init, ".yml") || endswith(item.vm.cloud_init, ".cfg")
          ? "${path.module}/cloud-inits/${item.vm.cloud_init}"
          : "${path.module}/cloud-inits/${item.vm.cloud_init}.yaml"
        )
        : "${path.module}/cloud-inits/${item.base_name}.yaml"
      )
    })
  }

  # Deduplicate base OS images per (pool, image_path) so multiple VMs sharing
  # the same cloud image reuse a single read-only base volume.
  base_images = {
    for item in distinct([
      for vm in values(local.vms) : {
        key        = vm.base_key
        pool       = vm.effective_pool
        image_path = vm.image_path
      }
      ]) : item.key => {
      pool        = item.pool
      source_url  = item.image_path
      volume_name = "base-${replace(basename(item.image_path), "/\\.(qcow2|img|raw)$/", "")}.qcow2"
    }
  }

  running_vms = {
    for name, vm in local.vms : name => vm
    if vm.running
  }

  vm_ips = {
    for key, iface_data in data.libvirt_domain_interface_addresses.vm_ip :
    key => distinct(flatten([
      for iface in coalesce(iface_data.interfaces, []) : [
        for addr in coalesce(iface.addrs, []) : addr.addr
        if addr.type == "ipv4" && addr.addr != "127.0.0.1"
      ]
    ]))
  }
}

# Managed NAT virtual network (created on apply and destroyed on destroy when create_network = true)
resource "libvirt_network" "vm_network" {
  count     = var.create_network ? 1 : 0
  name      = var.network_name
  autostart = var.network_autostart

  forward = {
    mode = "nat"
  }

  bridge = {
    stp   = "on"
    delay = "0"
  }

  domain = {
    name       = coalesce(var.network_domain, var.network_name)
    local_only = "yes"
  }

  ips = [
    {
      address = local.network_gateway
      netmask = cidrnetmask(var.network_cidr)
      dhcp = var.network_dhcp_enabled ? {
        ranges = [
          {
            start = local.network_dhcp_start
            end   = local.network_dhcp_end
          }
        ]
      } : null
    }
  ]
}

# Shared read-only base volumes uploaded once per unique OS cloud image
resource "libvirt_volume" "base_volumes" {
  for_each = local.base_images
  name     = each.value.volume_name
  pool     = each.value.pool

  target = {
    format = {
      type = "qcow2"
    }
  }

  create = {
    content = {
      url = each.value.source_url
    }
  }
}

# Per-VM copy-on-write qcow2 root disk backed by its OS base volume
resource "libvirt_volume" "vm_volumes" {
  for_each = local.vms
  name     = "${each.key}-volume.qcow2"
  pool     = each.value.effective_pool
  capacity = each.value.disk_bytes

  target = {
    format = {
      type = "qcow2"
    }
  }

  backing_store = {
    path = libvirt_volume.base_volumes[each.value.base_key].path
    format = {
      type = "qcow2"
    }
  }
}

# Render cloud-init user-data (transparently decrypts Ansible Vault YAML in memory)
data "external" "cloudinit" {
  for_each = local.vms
  program  = ["python3", "${path.module}/scripts/render-cloudinit.py"]

  query = {
    file                = each.value.cloud_init_file
    vault_password_file = local.vault_pw_path
    hostname            = each.value.effective_host
  }
}

# Build local NoCloud seed ISO (cidata)
resource "libvirt_cloudinit_disk" "cloudinit" {
  for_each  = local.vms
  name      = "${each.key}-cloudinit"
  user_data = sensitive(data.external.cloudinit[each.key].result.user_data)

  meta_data = yamlencode({
    instance-id    = each.key
    local-hostname = each.value.effective_host
  })

  network_config = each.value.network_config
}

# Upload cloud-init ISO into the libvirt storage pool (required for SELinux / qemu:///system)
resource "libvirt_volume" "cloudinit" {
  for_each = local.vms
  name     = "${each.key}-cloudinit.iso"
  pool     = each.value.effective_pool

  target = {
    format = {
      type = "iso"
    }
  }

  create = {
    content = {
      url = libvirt_cloudinit_disk.cloudinit[each.key].path
    }
  }
}

# Provision QEMU/KVM virtual machines
resource "libvirt_domain" "vm" {
  for_each    = local.vms
  name        = each.key
  type        = "kvm"
  memory      = each.value.memory
  memory_unit = "MiB"
  vcpu        = each.value.vcpu
  running     = each.value.running
  autostart   = each.value.autostart

  os = {
    type         = "hvm"
    type_arch    = each.value.arch
    type_machine = each.value.machine
    boot_devices = [
      {
        dev = "hd"
      }
    ]
  }

  features = {
    acpi = true
    apic = {}
  }

  cpu = try(each.value.cpu.mode, null) != null && try(each.value.cpu.mode, "") != "" ? {
    mode  = each.value.cpu.mode
    model = try(each.value.cpu.model, null)
    match = try(each.value.cpu.match, null)
  } : null

  destroy = {
    graceful = true
  }

  devices = {
    disks = [
      {
        device = "disk"
        driver = {
          name    = "qemu"
          type    = "qcow2"
          discard = "unmap"
        }
        source = {
          volume = {
            pool   = libvirt_volume.vm_volumes[each.key].pool
            volume = libvirt_volume.vm_volumes[each.key].name
          }
        }
        target = {
          dev = "vda"
          bus = "virtio"
        }
      },
      {
        device   = "cdrom"
        readonly = true
        driver = {
          name = "qemu"
          type = "raw"
        }
        source = {
          volume = {
            pool   = libvirt_volume.cloudinit[each.key].pool
            volume = libvirt_volume.cloudinit[each.key].name
          }
        }
        target = {
          dev = "sda"
          bus = "sata"
        }
      }
    ]

    interfaces = [
      {
        model = {
          type = "virtio"
        }
        mac = each.value.mac != null ? {
          address = each.value.mac
        } : null
        source = {
          network = {
            network = each.value.effective_network
          }
        }
        wait_for_ip = each.value.running && each.value.wait_for_ip ? {
          source  = each.value.wait_for_ip_source
          timeout = each.value.wait_for_ip_timeout
          network = var.wait_for_ip_cidr
        } : null
      }
    ]

    # Virtio serial channel for qemu-guest-agent (replaces v0.8.x qemu_agent = true)
    channels = [
      {
        source = {
          unix = {
            mode = "bind"
          }
        }
        target = {
          virt_io = {
            name = "org.qemu.guest_agent.0"
          }
        }
      }
    ]

    consoles = [
      {
        target = {
          type = "serial"
          port = 0
        }
      }
    ]

    graphics = each.value.graphics_type != "none" ? [
      {
        spice = each.value.graphics_type == "spice" ? {
          auto_port = true
        } : null
        vnc = each.value.graphics_type == "vnc" ? {
          auto_port = true
          listen    = "127.0.0.1"
        } : null
      }
    ] : null

    videos = each.value.graphics_type != "none" ? [
      {
        model = {
          type = "virtio"
        }
      }
    ] : null

    rngs = [
      {
        model = "virtio"
        backend = {
          random = "/dev/urandom"
        }
      }
    ]
  }
}

# Query VM interface addresses (v0.9.9 reliably iterates methods when source = "any")
data "libvirt_domain_interface_addresses" "vm_ip" {
  for_each = local.running_vms
  domain   = libvirt_domain.vm[each.key].name
  source   = each.value.wait_for_ip_source
}
