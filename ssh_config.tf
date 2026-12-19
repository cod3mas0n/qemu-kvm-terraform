# Render and manage the local OpenSSH config snippet via Python + Jinja2
# (updated on terraform apply, deleted automatically on terraform destroy).

locals {
  ssh_config_template_path = (
    startswith(var.ssh_config_template, "/") || startswith(var.ssh_config_template, "~")
    ? pathexpand(var.ssh_config_template)
    : "${path.module}/${var.ssh_config_template}"
  )
}

data "external" "ssh_config" {
  count   = var.generate_ssh_config && length(local.running_vms) > 0 ? 1 : 0
  program = ["python3", "${path.module}/scripts/render-ssh-config.py"]

  query = {
    template = local.ssh_config_template_path
    hosts_json = jsonencode([
      for key in sort(keys(local.vm_ips)) : {
        aliases = distinct(concat([key, local.vms[key].effective_host], local.vm_ips[key]))
        ip      = local.vm_ips[key][0]
        user    = local.vms[key].ssh_user != null ? local.vms[key].ssh_user : ""
      }
      if length(local.vm_ips[key]) > 0
    ])
    default_user             = var.ssh_user != null ? var.ssh_user : ""
    identity_file            = var.ssh_identity_file != null && var.ssh_identity_file != "" ? pathexpand(var.ssh_identity_file) : ""
    strict_host_key_checking = var.ssh_strict_host_key_checking
  }
}

resource "local_file" "ssh_config" {
  count                = var.generate_ssh_config && length(local.running_vms) > 0 ? 1 : 0
  filename             = pathexpand(var.ssh_config_path)
  content              = data.external.ssh_config[0].result.content
  file_permission      = "0600"
  directory_permission = "0700"
}
