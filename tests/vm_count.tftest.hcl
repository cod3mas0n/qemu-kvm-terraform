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

run "three_debians_and_nothing_else" {
  command = plan

  variables {
    vms = {
      debian-13 = {
        count      = 3
        image_path = "/var/lib/libvirt/images/debian-13-generic-amd64.qcow2"
      }
      rocky-10 = {
        count      = 0
        image_path = "/var/lib/libvirt/images/Rocky-10-GenericCloud-Base.latest.x86_64.qcow2"
      }
      fedora-45 = {
        count      = 0
        image_path = "/var/lib/libvirt/images/Fedora-Cloud-Base-Generic-45-1.4.x86_64.qcow2"
      }
      ubuntu-26-04 = {
        count      = 0
        image_path = "/var/lib/libvirt/images/ubuntu-26.04-server-cloudimg-amd64.img"
      }
    }
  }

  assert {
    condition     = length(libvirt_domain.vm) == 3
    error_message = "Expected exactly 3 domains"
  }

  assert {
    condition     = sort(keys(libvirt_domain.vm)) == tolist(["debian-13-1", "debian-13-2", "debian-13-3"])
    error_message = "Expected domain keys debian-13-1..3"
  }

  assert {
    condition     = length(libvirt_volume.base_volumes) == 1
    error_message = "Expected only 1 shared base volume for debian-13 (disabled VMs must not create base volumes)"
  }

  assert {
    condition     = length(libvirt_volume.vm_volumes) == 3
    error_message = "Expected 3 VM volumes"
  }

  assert {
    condition     = endswith(data.external.cloudinit["debian-13-2"].query.file, "/cloud-inits/debian-13.yaml")
    error_message = "Expected omitted cloud_init to default to base VM name (debian-13.yaml)"
  }

  assert {
    condition     = data.external.cloudinit["debian-13-3"].query.hostname == "debian-13-3"
    error_message = "Expected unique suffixed hostname per instance"
  }
}

run "custom_hostname_with_count" {
  command = plan

  variables {
    vms = {
      debian-13 = {
        count      = 2
        image_path = "/var/lib/libvirt/images/debian-13-generic-amd64.qcow2"
        hostname   = "k8s-worker"
        cloud_init = "debian-13"
      }
    }
  }

  assert {
    condition     = data.external.cloudinit["debian-13-1"].query.hostname == "k8s-worker-1"
    error_message = "Expected hostname k8s-worker-1"
  }

  assert {
    condition     = data.external.cloudinit["debian-13-2"].query.hostname == "k8s-worker-2"
    error_message = "Expected hostname k8s-worker-2"
  }
}

run "default_count_backward_compatible" {
  command = plan

  variables {
    vms = {
      debian-13 = {
        image_path = "/var/lib/libvirt/images/debian-13-generic-amd64.qcow2"
        mac        = "52:54:00:11:22:33"
      }
    }
  }

  assert {
    condition     = keys(libvirt_domain.vm) == ["debian-13"]
    error_message = "Expected single VM with omitted count to keep exact name without suffix"
  }

  assert {
    condition     = data.external.cloudinit["debian-13"].query.hostname == "debian-13"
    error_message = "Expected hostname debian-13"
  }
}

run "all_zero_counts" {
  command = plan

  variables {
    vms = {
      debian-13 = {
        count      = 0
        image_path = "/var/lib/libvirt/images/debian-13-generic-amd64.qcow2"
      }
    }
  }

  assert {
    condition     = length(libvirt_domain.vm) == 0 && length(libvirt_volume.base_volumes) == 0
    error_message = "Expected zero domains and zero base volumes when all counts are 0"
  }
}

run "legacy_os_images_count" {
  command = plan

  variables {
    vms = {}
    os_images = {
      debian-13 = {
        count      = 2
        image_path = "/var/lib/libvirt/images/debian-13-generic-amd64.qcow2"
      }
      rocky-10 = {
        count      = 0
        image_path = "/var/lib/libvirt/images/Rocky-10-GenericCloud-Base.latest.x86_64.qcow2"
      }
    }
  }

  assert {
    condition     = sort(keys(libvirt_domain.vm)) == tolist(["debian-13-1", "debian-13-2"])
    error_message = "Expected legacy os_images alias to support count"
  }
}

run "reject_negative_count" {
  command = plan

  variables {
    vms = {
      debian-13 = {
        count      = -1
        image_path = "/var/lib/libvirt/images/debian-13-generic-amd64.qcow2"
      }
    }
  }

  expect_failures = [var.vms]
}

run "reject_fractional_count" {
  command = plan

  variables {
    vms = {
      debian-13 = {
        count      = 1.5
        image_path = "/var/lib/libvirt/images/debian-13-generic-amd64.qcow2"
      }
    }
  }

  expect_failures = [var.vms]
}

run "reject_static_mac_with_count_gt_1" {
  command = plan

  variables {
    vms = {
      debian-13 = {
        count      = 2
        image_path = "/var/lib/libvirt/images/debian-13-generic-amd64.qcow2"
        mac        = "52:54:00:11:22:33"
      }
    }
  }

  expect_failures = [var.vms]
}

run "reject_name_collision" {
  command = plan

  variables {
    vms = {
      debian-13 = {
        count      = 2
        image_path = "/var/lib/libvirt/images/debian-13-generic-amd64.qcow2"
      }
      debian-13-1 = {
        count      = 1
        image_path = "/var/lib/libvirt/images/debian-13-generic-amd64.qcow2"
      }
    }
  }

  expect_failures = [var.vms]
}
