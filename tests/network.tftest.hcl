mock_provider "libvirt" {}

mock_provider "local" {}

mock_provider "external" {
  mock_data "external" {
    defaults = {
      result = {
        user_data = "#cloud-config\nhostname: mock\n"
        content   = "# mock ssh config\n"
      }
    }
  }
}

# Isolate tests from any local terraform.tfvars overrides
variables {
  create_network       = true
  network_name         = "terraform-network"
  network_cidr         = "192.168.125.0/24"
  network_dhcp_start   = null
  network_dhcp_end     = null
  network_dhcp_enabled = true
}

run "default_managed_network" {
  command = plan

  variables {
    vms = {
      debian-13 = {
        count      = 1
        image_path = "/var/lib/libvirt/images/debian-13-generic-amd64.qcow2"
      }
    }
  }

  assert {
    condition     = length(libvirt_network.vm_network) == 1
    error_message = "Expected libvirt_network.vm_network to be created by default"
  }

  assert {
    condition     = libvirt_network.vm_network[0].name == "terraform-network"
    error_message = "Expected default network name terraform-network"
  }

  assert {
    condition     = libvirt_network.vm_network[0].ips[0].address == "192.168.125.1"
    error_message = "Expected default gateway 192.168.125.1"
  }

  assert {
    condition     = libvirt_network.vm_network[0].ips[0].netmask == "255.255.255.0"
    error_message = "Expected default netmask 255.255.255.0"
  }

  assert {
    condition     = libvirt_network.vm_network[0].ips[0].dhcp.ranges[0].start == "192.168.125.128"
    error_message = "Expected default DHCP start 192.168.125.128"
  }

  assert {
    condition     = libvirt_network.vm_network[0].ips[0].dhcp.ranges[0].end == "192.168.125.254"
    error_message = "Expected default DHCP end 192.168.125.254"
  }

  assert {
    condition     = output.network.managed == true && output.network.gateway == "192.168.125.1"
    error_message = "Expected network output to report managed network details"
  }
}

run "custom_cidr_and_dhcp_range" {
  command = plan

  variables {
    network_name       = "lab-net"
    network_cidr       = "10.20.30.0/24"
    network_dhcp_start = "10.20.30.50"
    network_dhcp_end   = "10.20.30.150"
    vms = {
      debian-13 = {
        count      = 1
        image_path = "/var/lib/libvirt/images/debian-13-generic-amd64.qcow2"
      }
    }
  }

  assert {
    condition     = libvirt_network.vm_network[0].name == "lab-net"
    error_message = "Expected custom network name lab-net"
  }

  assert {
    condition     = libvirt_network.vm_network[0].ips[0].address == "10.20.30.1"
    error_message = "Expected gateway 10.20.30.1"
  }

  assert {
    condition     = libvirt_network.vm_network[0].ips[0].dhcp.ranges[0].start == "10.20.30.50"
    error_message = "Expected custom DHCP start 10.20.30.50"
  }

  assert {
    condition     = libvirt_network.vm_network[0].ips[0].dhcp.ranges[0].end == "10.20.30.150"
    error_message = "Expected custom DHCP end 10.20.30.150"
  }
}

run "small_subnet_auto_dhcp_range" {
  command = plan

  variables {
    network_cidr = "10.50.0.0/28"
    vms          = {}
  }

  assert {
    condition     = libvirt_network.vm_network[0].ips[0].address == "10.50.0.1"
    error_message = "Expected /28 gateway 10.50.0.1"
  }

  assert {
    condition     = libvirt_network.vm_network[0].ips[0].netmask == "255.255.255.240"
    error_message = "Expected /28 netmask 255.255.255.240"
  }

  assert {
    condition     = libvirt_network.vm_network[0].ips[0].dhcp.ranges[0].start == "10.50.0.2"
    error_message = "Expected /28 auto DHCP start 10.50.0.2"
  }

  assert {
    condition     = libvirt_network.vm_network[0].ips[0].dhcp.ranges[0].end == "10.50.0.14"
    error_message = "Expected /28 auto DHCP end 10.50.0.14"
  }
}

run "large_subnet_auto_dhcp_range" {
  command = plan

  variables {
    network_cidr = "172.16.0.0/16"
    vms          = {}
  }

  assert {
    condition     = libvirt_network.vm_network[0].ips[0].address == "172.16.0.1"
    error_message = "Expected /16 gateway 172.16.0.1"
  }

  assert {
    condition     = libvirt_network.vm_network[0].ips[0].netmask == "255.255.0.0"
    error_message = "Expected /16 netmask 255.255.0.0"
  }

  assert {
    condition     = libvirt_network.vm_network[0].ips[0].dhcp.ranges[0].start == "172.16.0.128"
    error_message = "Expected /16 auto DHCP start 172.16.0.128"
  }

  assert {
    condition     = libvirt_network.vm_network[0].ips[0].dhcp.ranges[0].end == "172.16.255.254"
    error_message = "Expected /16 auto DHCP end 172.16.255.254"
  }
}

run "existing_unmanaged_network" {
  command = plan

  variables {
    create_network = false
    network_name   = "default"
    vms            = {}
  }

  assert {
    condition     = length(libvirt_network.vm_network) == 0
    error_message = "Expected no managed network when create_network = false"
  }

  assert {
    condition     = output.network.managed == false && output.network.name == "default" && output.network.cidr == null
    error_message = "Expected network output to reflect unmanaged existing network"
  }
}

run "dhcp_disabled" {
  command = plan

  variables {
    network_dhcp_enabled = false
    vms                  = {}
  }

  assert {
    condition     = libvirt_network.vm_network[0].ips[0].dhcp == null
    error_message = "Expected DHCP block to be null when network_dhcp_enabled = false"
  }

  assert {
    condition     = output.network.dhcp_range == null
    error_message = "Expected network output dhcp_range to be null when DHCP is disabled"
  }
}

run "reject_too_small_cidr" {
  command = plan

  variables {
    network_cidr = "192.168.125.0/31"
    vms          = {}
  }

  expect_failures = [var.network_cidr]
}

run "reject_ipv6_cidr" {
  command = plan

  variables {
    network_cidr = "fd00::/64"
    vms          = {}
  }

  expect_failures = [var.network_cidr]
}

run "reject_dhcp_start_outside_cidr" {
  command = plan

  variables {
    network_cidr       = "192.168.125.0/24"
    network_dhcp_start = "192.168.126.10"
    vms                = {}
  }

  expect_failures = [var.network_dhcp_start]
}

run "reject_dhcp_start_gateway_ip" {
  command = plan

  variables {
    network_cidr       = "192.168.125.0/24"
    network_dhcp_start = "192.168.125.1"
    vms                = {}
  }

  expect_failures = [var.network_dhcp_start]
}

run "reject_dhcp_end_broadcast_ip" {
  command = plan

  variables {
    network_cidr     = "192.168.125.0/24"
    network_dhcp_end = "192.168.125.255"
    vms              = {}
  }

  expect_failures = [var.network_dhcp_end]
}

run "reject_inverted_dhcp_range" {
  command = plan

  variables {
    network_cidr       = "192.168.125.0/24"
    network_dhcp_start = "192.168.125.200"
    network_dhcp_end   = "192.168.125.100"
    vms                = {}
  }

  expect_failures = [var.network_dhcp_end]
}

run "reject_dhcp_end_below_default_start" {
  command = plan

  variables {
    network_cidr     = "192.168.125.0/24"
    network_dhcp_end = "192.168.125.50"
    vms              = {}
  }

  expect_failures = [var.network_dhcp_end]
}
