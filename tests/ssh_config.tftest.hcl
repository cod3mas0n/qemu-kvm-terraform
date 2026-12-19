mock_provider "libvirt" {}

mock_provider "local" {}

mock_provider "external" {
  mock_data "external" {
    defaults = {
      result = {
        user_data = "#cloud-config\nhostname: mock\n"
        content   = "# Managed by Terraform (qemu-kvm-terraform) - do not edit manually.\n"
      }
    }
  }
}

# Isolate tests from any local terraform.tfvars overrides
variables {
  generate_ssh_config          = true
  ssh_config_path              = "~/.ssh/config.d/terraform-kvm.conf"
  ssh_config_template          = "templates/ssh-config.conf.j2"
  ssh_user                     = null
  ssh_identity_file            = null
  ssh_strict_host_key_checking = "no"
}

run "default_ssh_config_generated" {
  command = apply

  variables {
    vms = {
      debian-13 = {
        count      = 1
        image_path = "/var/lib/libvirt/images/debian-13-generic-amd64.qcow2"
        hostname   = "deb-node"
      }
    }
  }

  assert {
    condition     = length(data.external.ssh_config) == 1 && length(local_file.ssh_config) == 1
    error_message = "Expected external renderer and local_file.ssh_config to be created by default"
  }

  assert {
    condition     = endswith(data.external.ssh_config[0].query.template, "/templates/ssh-config.conf.j2")
    error_message = "Expected default Jinja2 template templates/ssh-config.conf.j2"
  }

  assert {
    condition     = endswith(local_file.ssh_config[0].filename, "/.ssh/config.d/terraform-kvm.conf") && !startswith(local_file.ssh_config[0].filename, "~")
    error_message = "Expected default ssh_config_path to expand ~ to home directory"
  }

  assert {
    condition     = local_file.ssh_config[0].file_permission == "0600" && local_file.ssh_config[0].directory_permission == "0700"
    error_message = "Expected restrictive SSH file (0600) and directory (0700) permissions"
  }

  assert {
    condition     = output.ssh_config_path == local_file.ssh_config[0].filename
    error_message = "Expected ssh_config_path output to match generated file path"
  }
}

run "custom_ssh_config_options" {
  command = plan

  variables {
    ssh_config_path              = "/tmp/test-terraform-kvm.conf"
    ssh_config_template          = "/tmp/custom-ssh-config.conf.j2"
    ssh_user                     = "rick"
    ssh_identity_file            = "~/.ssh/id_ed25519"
    ssh_strict_host_key_checking = "accept-new"
    vms = {
      debian-13 = {
        count      = 1
        image_path = "/var/lib/libvirt/images/debian-13-generic-amd64.qcow2"
        ssh_user   = "debian"
      }
    }
  }

  assert {
    condition     = length(local_file.ssh_config) == 1 && local_file.ssh_config[0].filename == "/tmp/test-terraform-kvm.conf"
    error_message = "Expected custom ssh_config_path and options to plan cleanly"
  }

  assert {
    condition     = data.external.ssh_config[0].query.template == "/tmp/custom-ssh-config.conf.j2"
    error_message = "Expected custom ssh_config_template to be passed to renderer"
  }

  assert {
    condition     = data.external.ssh_config[0].query.default_user == "rick"
    error_message = "Expected ssh_user to be passed as default_user"
  }

  assert {
    condition     = data.external.ssh_config[0].query.strict_host_key_checking == "accept-new"
    error_message = "Expected strict_host_key_checking to be passed to renderer"
  }
}

run "ssh_config_disabled" {
  command = plan

  variables {
    generate_ssh_config = false
    vms = {
      debian-13 = {
        count      = 1
        image_path = "/var/lib/libvirt/images/debian-13-generic-amd64.qcow2"
      }
    }
  }

  assert {
    condition     = length(data.external.ssh_config) == 0 && length(local_file.ssh_config) == 0
    error_message = "Expected no SSH config resources when generate_ssh_config = false"
  }

  assert {
    condition     = output.ssh_config_path == null
    error_message = "Expected ssh_config_path output to be null when disabled"
  }
}

run "ssh_config_skipped_when_no_running_vms" {
  command = plan

  variables {
    generate_ssh_config = true
    vms = {
      debian-13 = {
        count      = 1
        running    = false
        image_path = "/var/lib/libvirt/images/debian-13-generic-amd64.qcow2"
      }
    }
  }

  assert {
    condition     = length(data.external.ssh_config) == 0 && length(local_file.ssh_config) == 0
    error_message = "Expected no SSH config resources when no VMs are running"
  }
}

run "reject_invalid_strict_host_key_checking" {
  command = plan

  variables {
    ssh_strict_host_key_checking = "invalid"
    vms                          = {}
  }

  expect_failures = [var.ssh_strict_host_key_checking]
}
