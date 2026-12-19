<!-- markdownlint-disable-file MD033 -->
# QEMU/KVM Terraform (libvirt v0.9.9)

Provision local QEMU/KVM virtual machines using Terraform and the redesigned `dmacvicar/libvirt` **v0.9.9** provider (1:1 libvirt XML schema).

## Key Features

- **Provider v0.9.9 Migration**: Full Plugin Framework / `libvirtxml` schema support (`q35` machine type, ACPI/APIC, Virtio disk with `discard = "unmap"`, Virtio NIC with `wait_for_ip`, Virtio-GPU, serial console, Virtio-RNG `/dev/urandom`, and `org.qemu.guest_agent.0` guest-agent channel).
- **Per-VM Instance Counts (`count`)**: Scale any VM definition up or down (`count = 0` to skip a VM and its base image, `count = 1` for a single `<name>` instance, or `count > 1` for `<name>-1`..`<name>-<count>` sharing a single base volume and cloud-init template).
- **Deduplicated Base Volumes**: Shared cloud images are uploaded once per `(pool, image_path)` and reused across multiple copy-on-write VM disks.
- **Transparent Ansible Vault Cloud-Init**: `scripts/render-cloudinit.py` decrypts `$ANSIBLE_VAULT` files in `cloud-inits/*.yaml` in memory during `terraform plan`/`apply` (using `vault-pass.txt`) while also supporting plaintext `#cloud-config` files.
- **Managed Virtual Network & Configurable Range**: By default (`create_network = true`), `terraform apply` creates the libvirt NAT/DHCP network and `terraform destroy` removes it cleanly, with configurable subnet CIDR (`network_cidr`) and optional DHCP range bounds (`network_dhcp_start`, `network_dhcp_end`). Set `create_network = false` to attach to a pre-existing network instead.
- **Generated Local SSH Config & Ephemeral Host-Key Handling**: Renders `~/.ssh/config.d/terraform-kvm.conf` via `scripts/render-ssh-config.py` and the customizable Jinja2 template `templates/ssh-config.conf.j2` (compact per-VM `Host`/`HostName` entries + one shared block at the bottom), updated on `apply` and deleted on `destroy`. `dynamic-inventory.py` also sets matching `ansible_ssh_common_args` so recreating VMs on reused IPs never triggers `REMOTE HOST IDENTIFICATION HAS CHANGED` errors.
- **SELinux-Safe Cloud-Init ISOs**: Seed ISOs are uploaded into the libvirt storage pool so `qemu:///system` works seamlessly under SELinux (`svirt_t` / `virt_image_t`).
- **Clean Root Layout**: All linter and security scanner configs live under `.config/`.

## Requirements

| Name | Version |
| ------ | --------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.9.0 |
| <a name="requirement_libvirt"></a> [libvirt](#requirement\_libvirt) | 0.9.9 |
| <a name="requirement_external"></a> [external](#requirement\_external) | ~> 2.3 |
| <a name="requirement_local"></a> [local](#requirement\_local) | ~> 2.5 |

## Providers

| Name | Version |
| ------ | --------- |
| <a name="provider_libvirt"></a> [libvirt](#provider\_libvirt) | 0.9.9 |
| <a name="provider_external"></a> [external](#provider\_external) | ~> 2.3 |
| <a name="provider_local"></a> [local](#provider\_local) | ~> 2.5 |

## Resources & Data Sources

| Name | Type |
| ------ | ------ |
| [libvirt_network.vm_network](https://registry.terraform.io/providers/dmacvicar/libvirt/0.9.9/docs/resources/network) | resource (optional) |
| [libvirt_volume.base_volumes](https://registry.terraform.io/providers/dmacvicar/libvirt/0.9.9/docs/resources/volume) | resource |
| [libvirt_volume.vm_volumes](https://registry.terraform.io/providers/dmacvicar/libvirt/0.9.9/docs/resources/volume) | resource |
| [libvirt_cloudinit_disk.cloudinit](https://registry.terraform.io/providers/dmacvicar/libvirt/0.9.9/docs/resources/cloudinit_disk) | resource |
| [libvirt_volume.cloudinit](https://registry.terraform.io/providers/dmacvicar/libvirt/0.9.9/docs/resources/volume) | resource |
| [libvirt_domain.vm](https://registry.terraform.io/providers/dmacvicar/libvirt/0.9.9/docs/resources/domain) | resource |
| [libvirt_domain_interface_addresses.vm_ip](https://registry.terraform.io/providers/dmacvicar/libvirt/0.9.9/docs/data-sources/domain_interface_addresses) | data source |
| [local_file.ssh_config](https://registry.terraform.io/providers/hashicorp/local/latest/docs/resources/file) | resource (optional) |

## Inputs

| Name | Description | Type | Default |
| ------ | ------------- | ------ | --------- |
| `libvirt_uri` | Libvirt connection URI | `string` | `"qemu:///system"` |
| `storage_pool` | Default libvirt storage pool name | `string` | `"default"` |
| `network_name` | Libvirt virtual network name | `string` | `"terraform-network"` |
| `create_network` | Create the libvirt NAT network on `apply` and destroy it on `destroy` | `bool` | `true` |
| `network_cidr` | IPv4 CIDR subnet range when `create_network = true` (`/30` or larger) | `string` | `"192.168.125.0/24"` |
| `network_dhcp_start` | Optional DHCP range start IP within `network_cidr` (defaults to `.128` for `/24` or larger, `.2` for smaller subnets) | `string` | `null` |
| `network_dhcp_end` | Optional DHCP range end IP within `network_cidr` (defaults to last usable host IP) | `string` | `null` |
| `network_domain` | Optional DNS domain name for the created network (defaults to `network_name`) | `string` | `null` |
| `network_dhcp_enabled` | Enable DHCP range on the created network | `bool` | `true` |
| `network_autostart` | Autostart the created network on host boot | `bool` | `true` |
| `wait_for_ip_cidr` | Optional CIDR filter for `wait_for_ip.network` (v0.9.9) | `string` | `null` |
| `vault_password_file` | Ansible Vault password file for encrypted cloud-init templates | `string` | `"vault-pass.txt"` |
| `generate_ssh_config` | Render a local SSH config snippet on `apply` and remove it on `destroy` | `bool` | `true` |
| `ssh_config_path` | Path for the generated local SSH config snippet | `string` | `"~/.ssh/config.d/terraform-kvm.conf"` |
| `ssh_config_template` | Jinja2 template path rendered by `scripts/render-ssh-config.py` | `string` | `"templates/ssh-config.conf.j2"` |
| `ssh_user` | Optional default SSH username for generated SSH config entries | `string` | `null` |
| `ssh_identity_file` | Optional private key path (`IdentityFile`) for generated SSH config entries | `string` | `null` |
| `ssh_strict_host_key_checking` | `StrictHostKeyChecking` mode (`"no"`, `"accept-new"`, or `"yes"`) | `string` | `"no"` |
| `vms` | Map of VM definitions (`image_path`, `count`, `memory`, `vcpu`, `disk_size_gb`, `cloud_init`, `ssh_user`, `cpu`, etc.) | `map(object(...))` | `{}` |
| `os_images` | Deprecated backward-compatible alias for `vms` | `map(object(...))` | `{}` |

## Outputs

| Name | Description |
| ------ | ------------- |
| `network` | Virtual network summary (`name`, `managed`, `cidr`, `gateway`, `dhcp_enabled`, `dhcp_range`) |
| `ssh_config_path` | Path to the generated local SSH config snippet (`null` when disabled or no running VMs) |
| `vm_ips` | Map of VM names to their assigned non-loopback IPv4 addresses |
| `vm_details` | Detailed hardware, volume path, interface, and `virsh console` command summary per VM |

## Virtual Network Configuration

By default (`create_network = true`), Terraform manages the libvirt virtual network lifecycle automatically — creating it during `terraform apply` (before any VMs) and removing it during `terraform destroy` (after all VMs are destroyed).

You can customize the subnet CIDR and (optionally) the DHCP IP range in `terraform.tfvars`:

```hcl
create_network     = true
network_name       = "terraform-network"
network_cidr       = "10.20.30.0/24"
network_dhcp_start = "10.20.30.50"
network_dhcp_end   = "10.20.30.150"
```

- When `network_dhcp_start` and `network_dhcp_end` are omitted, the DHCP range is automatically calculated from `network_cidr` (`.128`–`.254` for `/24`, `.128`–last usable host for larger subnets, or `.2`–last usable host for `/25`–`/30`).
- If you already created `terraform-network` manually on the host, either remove it first (`virsh net-destroy terraform-network && virsh net-undefine terraform-network`), choose a different `network_name`, or set `create_network = false` to reuse it.

## SSH Config & Ansible Dynamic Inventory

Because recreated VMs generate new SSH host keys on reused DHCP IPs:

- **Terraform SSH config snippet**: By default (`generate_ssh_config = true`), `ssh_config.tf` delegates rendering to `scripts/render-ssh-config.py` using the Jinja2 template `templates/ssh-config.conf.j2`, writing `~/.ssh/config.d/terraform-kvm.conf` on `apply` and removing it on `destroy`. Each VM gets a minimal `Host` / `HostName` stanza and all shared options (`StrictHostKeyChecking`, `UserKnownHostsFile`, `LogLevel`, `User`, `Port`, etc.) live in a single shared `Host` block at the bottom that you can freely customize in `templates/ssh-config.conf.j2`. Add `Include config.d/*.conf` at the top of `~/.ssh/config` to connect directly via `ssh debian-13-1` or `ssh <ip>`.
- **Ansible dynamic inventory**: `dynamic-inventory.py` sets `ansible_ssh_common_args="-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"` on the `terraform-hosts` group (pass `--strict-host-key-checking` or set `LIBVIRT_INVENTORY_STRICT_HOST_KEY_CHECKING=1` to opt out). It also opens libvirt read-write for `virDomainInterfaceAddresses` guest-agent queries and falls back cleanly to read-only DHCP lease lookup without stderr errors.

## Per-VM Instance Counts

Each entry in `var.vms` (and `var.os_images`) accepts an optional `count` (defaults to `1`):

- `count = 0`: Disables the VM completely (neither the VM nor its base volume is provisioned).
- `count = 1`: Provisions a single VM named `<key>` (default, backward-compatible).
- `count > 1`: Provisions `<key>-1`, `<key>-2`, ..., `<key>-<count>` with unique hostnames (`<hostname>-1`..`<hostname>-<count>`), sharing the same deduplicated base OS volume and cloud-init template (`cloud-inits/<cloud_init>.yaml` or `cloud-inits/<key>.yaml`).

For example, to provision **3 Debian VMs and nothing else** while keeping your other VM definitions in `terraform.tfvars`:

```hcl
vms = {
  debian-13 = {
    count        = 3
    image_path   = "/var/lib/libvirt/images/debian-13-generic-amd64.qcow2"
    memory       = 2048
    vcpu         = 2
    disk_size_gb = 10
    cloud_init   = "debian-13"
  }

  rocky-10 = {
    count      = 0
    image_path = "/var/lib/libvirt/images/Rocky-10-GenericCloud-Base.latest.x86_64.qcow2"
    cloud_init = "rocky-10"
  }
}
```

> **Note:** Setting a static `mac` is not permitted when `count > 1` so libvirt assigns a unique MAC address to each instance.

## Cloud-Init Configuration

Each VM loads its cloud-init template from `cloud-inits/<cloud_init>.yaml` (or `cloud-inits/<vm-name>.yaml` when `cloud_init` is omitted). Both **Ansible Vault-encrypted** files and **plaintext** `#cloud-config` files are supported automatically by `scripts/render-cloudinit.py`.

1. Copy the example cloud-init template for your target OS or VM:

   ```bash
   cp cloud-inits/cloud-init.yaml.example cloud-inits/my-vm.yaml
   ```

2. Customize `cloud-inits/my-vm.yaml`:
   - Set your username and group (`sudo` for Debian/Ubuntu, `wheel` for Rocky/RHEL/Fedora/CentOS).
   - Generate a SHA-512 password hash and paste it into `passwd:`:

     ```bash
     openssl passwd -6
     # Or
     mkpasswd --method=SHA-512
     ```

   - Replace the placeholder entry under `ssh_authorized_keys:` with your public key (for example, `cat ~/.ssh/id_ed25519.pub`).
   - Keep `hostname: ${hostname}` so Terraform injects each VM's hostname automatically.

3. **(Recommended) Encrypt the template with Ansible Vault** before committing to Git (so TruffleHog and Gitleaks keep credentials protected):

   ```bash
   # Create a local Vault password file (already ignored by .gitignore)
   printf '%s\n' 'your-strong-vault-passphrase' > vault-pass.txt
   chmod 600 vault-pass.txt

   # Encrypt the cloud-init template in place
   ansible-vault encrypt --vault-password-file vault-pass.txt cloud-inits/my-vm.yaml
   ```

   To view or edit an encrypted template later without leaving plaintext on disk:

   ```bash
   ansible-vault view --vault-password-file vault-pass.txt cloud-inits/my-vm.yaml
   ansible-vault edit --vault-password-file vault-pass.txt cloud-inits/my-vm.yaml
   ```

## Quick Start

1. Copy the example variables file and point `image_path` and `cloud_init` to your local cloud images and templates:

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
   ansible -m ping -i dynamic-inventory.py all -u <user-name>
   ```

## Changelog & Releases

Use `scripts/changelog.py` to manage `CHANGELOG.md` entries, release dates, compare links, and annotated Git tags (`libvirt-<provider_version>-v<project_version>`, auto-detecting the provider version from `provider.tf`):

```bash
# Inspect current provider version, latest release, and next suggested bump tags
./scripts/changelog.py status

# Add an entry under ## [Unreleased]
./scripts/changelog.py add added "Add my new feature"

# Preview promoting ## [Unreleased] to a dated release
./scripts/changelog.py release --bump minor --dry-run

# Cut a release (updates CHANGELOG.md, commits, and creates an annotated Git tag)
./scripts/changelog.py release --bump minor --commit --signoff --tag

# Update the date of an existing release heading
./scripts/changelog.py set-date libvirt-0.9.9-v0.2.0 --date 2026-12-20

# Create a Git tag for the latest release already in CHANGELOG.md
./scripts/changelog.py tag
```

## Linting & Security Checks

All linter and secret-scanner configs are stored in `.config/`. To install and run all configured pre-commit linters invoke:

```bash
pre-commit install
pre-commit run --all-files
```
