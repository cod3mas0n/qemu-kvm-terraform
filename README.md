# QEMU/KVM Terraform (libvirt v0.9.9)

Provision local QEMU/KVM virtual machines using Terraform and the redesigned `dmacvicar/libvirt` **v0.9.9** provider (1:1 libvirt XML schema).

## Key Features

- **Provider v0.9.9 Migration**: Full Plugin Framework / `libvirtxml` schema support (`q35` machine type, ACPI/APIC, Virtio disk with `discard = "unmap"`, Virtio NIC with `wait_for_ip`, Virtio-GPU, serial console, Virtio-RNG `/dev/urandom`, and `org.qemu.guest_agent.0` guest-agent channel).
- **Deduplicated Base Volumes**: Shared cloud images are uploaded once per `(pool, image_path)` and reused across multiple copy-on-write VM disks.
- **Transparent Ansible Vault Cloud-Init**: `scripts/render-cloudinit.py` decrypts `$ANSIBLE_VAULT` files in `cloud-inits/*.yaml` in memory during `terraform plan`/`apply` (using `vault-pass.txt`) while also supporting plaintext `#cloud-config` files.
- **Optional Virtual Network Creation**: Reuse an existing `terraform-network` (`create_network = false`, default) or let Terraform create and autostart a NAT/DHCP network (`create_network = true`).
- **SELinux-Safe Cloud-Init ISOs**: Seed ISOs are uploaded into the libvirt storage pool so `qemu:///system` works seamlessly under SELinux (`svirt_t` / `virt_image_t`).

## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.9.0 |
| <a name="requirement_libvirt"></a> [libvirt](#requirement\_libvirt) | 0.9.9 |
| <a name="requirement_external"></a> [external](#requirement\_external) | ~> 2.3 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_libvirt"></a> [libvirt](#provider\_libvirt) | 0.9.9 |
| <a name="provider_external"></a> [external](#provider\_external) | ~> 2.3 |

## Resources & Data Sources

| Name | Type |
|------|------|
| [libvirt_network.vm_network](https://registry.terraform.io/providers/dmacvicar/libvirt/0.9.9/docs/resources/network) | resource (optional) |
| [libvirt_volume.base_volumes](https://registry.terraform.io/providers/dmacvicar/libvirt/0.9.9/docs/resources/volume) | resource |
| [libvirt_volume.vm_volumes](https://registry.terraform.io/providers/dmacvicar/libvirt/0.9.9/docs/resources/volume) | resource |
| [libvirt_cloudinit_disk.cloudinit](https://registry.terraform.io/providers/dmacvicar/libvirt/0.9.9/docs/resources/cloudinit_disk) | resource |
| [libvirt_volume.cloudinit](https://registry.terraform.io/providers/dmacvicar/libvirt/0.9.9/docs/resources/volume) | resource |
| [libvirt_domain.vm](https://registry.terraform.io/providers/dmacvicar/libvirt/0.9.9/docs/resources/domain) | resource |
| [libvirt_domain_interface_addresses.vm_ip](https://registry.terraform.io/providers/dmacvicar/libvirt/0.9.9/docs/data-sources/domain_interface_addresses) | data source |

## Inputs

| Name | Description | Type | Default |
|------|-------------|------|---------|
| `libvirt_uri` | Libvirt connection URI | `string` | `"qemu:///system"` |
| `storage_pool` | Default libvirt storage pool name | `string` | `"default"` |
| `network_name` | Libvirt virtual network name | `string` | `"terraform-network"` |
| `create_network` | Create the libvirt NAT network via Terraform | `bool` | `false` |
| `network_cidr` | IPv4 CIDR block when `create_network = true` | `string` | `"192.168.125.0/24"` |
| `wait_for_ip_cidr` | Optional CIDR filter for `wait_for_ip.network` (v0.9.9) | `string` | `null` |
| `vault_password_file` | Ansible Vault password file for encrypted cloud-init templates | `string` | `"vault-pass.txt"` |
| `vms` | Map of VM definitions (`image_path`, `memory`, `vcpu`, `disk_size_gb`, `cloud_init`, `cpu`, etc.) | `map(object(...))` | `{}` |
| `os_images` | Deprecated backward-compatible alias for `vms` | `map(object(...))` | `{}` |

## Outputs

| Name | Description |
|------|-------------|
| `vm_ips` | Map of VM names to their assigned non-loopback IPv4 addresses |
| `vm_details` | Detailed hardware, volume path, interface, and `virsh console` command summary per VM |

## Quick Start

1. Copy the example variables file (or customize your existing `terraform.tfvars`):

   ```bash
   cp terraform.tfvars.example terraform.tfvars
   ```

2. Initialize, validate, and apply:

   ```bash
   terraform init -upgrade
   terraform fmt -recursive
   terraform validate
   terraform plan
   terraform apply
   ```

3. Test connectivity with Ansible dynamic inventory:

   ```bash
   ansible -m ping -i dynamic-inventory.py all -u ali
   ```

## Linting & Security Checks

Install and run all configured pre-commit linters (`terraform fmt`, `terraform validate`, `ruff`, `yamllint`, `yamlfmt`, `markdownlint`, `shellcheck`) and secret scanners (`gitleaks`, `trufflehog`):

```bash
pre-commit install
pre-commit run --all-files
```
