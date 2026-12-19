<!-- markdownlint-disable-file MD024 -->
# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and release tags follow the `libvirt-<provider_version>-v<project_version>` convention used in this repository.

## [Unreleased]

## [libvirt-0.9.9-v0.2.0] - 2026-12-19

### Added

- Added Jinja2-templated local SSH config generation (`templates/ssh-config.conf.j2`, `scripts/render-ssh-config.py`, and isolated `ssh_config.tf` using `hashicorp/local`, controlled by `generate_ssh_config`, `ssh_config_path`, `ssh_config_template`, `ssh_user`, per-VM `ssh_user`, `ssh_identity_file`, and `ssh_strict_host_key_checking`) with compact per-VM `Host`/`HostName` entries and a single shared options block, plus `ssh_config_path` output.
- Added optional `network_dhcp_start` and `network_dhcp_end` variables (with IPv4, subnet-membership, reserved-address, and range-ordering validations) plus a `network` Terraform output to inspect the managed CIDR, gateway, and DHCP range.
- Added optional per-VM `count` attribute (default `1`) in `var.vms` and `var.os_images` to scale VMs to `0` (disabled, skipping base volume creation), `1` (`<name>`), or `>1` (`<name>-1`..`<name>-<count>` with unique hostnames and shared base volume/cloud-init template), along with input validations for non-negative integers, static `mac` exclusivity, and expanded name uniqueness.
- Added `cloud-inits/cloud-init.yaml.example` and documented plaintext + Ansible Vault cloud-init workflows in `README.md`.
- Added `.github/CODEOWNERS` defining repository code ownership (`@cod3mas0n`).
- Added `scripts/changelog.py` CLI helper to manage `CHANGELOG.md` entries (`add`), release promotion and compare links (`release` with `--bump`, `--date`, `--commit`, `--tag`, `--dry-run`), release dates (`set-date`), Git tagging (`tag`), and release status (`status`).

### Changed

- Changed `create_network` default from `false` to `true` so `terraform apply` creates the libvirt NAT network and `terraform destroy` tears it down automatically, and generalized default DHCP range calculation to support any valid IPv4 CIDR from `/30` upward.
- Consolidated linter and secret-scanner configuration files into `.config/` (`yamllint.yaml`, `yamlfmt.yaml`, `ruff.toml`, `tflint.hcl`, `trufflehog.yaml`, `trufflehog-exclude`, `mdlrc`, `mdl_style.rb`) to keep the repository root clean.

### Fixed

- Fixed `dynamic-inventory.py` failing with `operation forbidden: read only access prevents virDomainInterfaceAddresses` by preferring a read-write libvirt connection (`libvirt.open`) with a clean read-only DHCP-lease fallback and suppressing libvirt C-library stderr chatter; also added default `ansible_ssh_common_args` (`StrictHostKeyChecking=no`, `UserKnownHostsFile=/dev/null`, opt-out via `--strict-host-key-checking` / `LIBVIRT_INVENTORY_STRICT_HOST_KEY_CHECKING=1`) to `terraform-hosts` group vars.
- Fixed `Provider produced inconsistent result after apply` on `libvirt_volume.cloudinit` by setting `target.format.type = "iso"` to match libvirt's post-upload ISO9660 format detection.

## [libvirt-0.9.9-v0.1.0] - 2026-12-09

### Added

- In-memory Ansible Vault cloud-init renderer (`scripts/render-cloudinit.py` via `hashicorp/external` data source) that transparently decrypts `$ANSIBLE_VAULT` files in `cloud-inits/*.yaml` using `vault-pass.txt`, masks `user_data` as sensitive in Terraform plans, and supports plaintext `#cloud-config` templates.
- Optional NAT/DHCP libvirt network resource (`libvirt_network.vm_network`) controlled via `create_network`, `network_name`, `network_cidr`, `network_domain`, `network_dhcp_enabled`, and `network_autostart`.
- Deduplicated base OS volumes (`libvirt_volume.base_volumes`) keyed per `(pool, image_path)` so multiple VMs sharing a cloud image upload a single base volume.
- Pool-uploaded cloud-init ISO volumes (`libvirt_volume.cloudinit`) for SELinux (`svirt_t` / `virt_image_t`) compatibility with `qemu:///system`.
- Explicit `org.qemu.guest_agent.0` Virtio serial channel, `/dev/urandom` Virtio-RNG device, Virtio-GPU display adapter, ACPI/APIC domain features, graceful domain destroy handling, and Virtio disk `discard = "unmap"` support.
- Rich `vm_details` Terraform output alongside `vm_ips`, plus `terraform.tfvars.example`.
- Ansible Vault-encrypted cloud-init templates for `debian-13`, `fedora-45`, `rocky-10`, and `ubuntu-26-04`.
- Project-tailored pre-commit and linter suite:
  - Terraform (`terraform fmt`, `terraform validate`, `.tflint.hcl`)
  - Python (`ruff-check` with Bandit security rules and `ruff-format` via `.ruff.toml`)
  - YAML (`yamlfmt` via `.yamlfmt` and `yamllint` via `.yamllint`, excluding Vault-encrypted `cloud-inits/`)
  - Markdown (`markdownlint` via `.mdlrc` and `.mdl_style.rb`) and Shell (`shellcheck`)
  - Dual-layer secret scanning (`gitleaks` for staged commits and `trufflehog` full-repository scan via `.trufflehog.yaml` and `.trufflehog-exclude`)

### Changed

- Migrated `dmacvicar/libvirt` provider from `0.8.1` to `0.9.9` (1:1 `libvirtxml` Terraform Plugin Framework schema) and set Terraform `required_version = ">= 1.9.0"`.
- Redesigned primary VM configuration variable from `os_images` to `vms` (keeping `os_images` as a backward-compatible alias), adding `disk_size_gb`, decoupled `cloud_init` template selection, `graphics_type` (`spice`, `vnc`, `none`), optional static `mac`, `q35` machine default, and v0.9.9 `wait_for_ip` (`source = "any"` and optional CIDR filter `wait_for_ip_cidr`).
- Migrated VM IP address discovery to `data.libvirt_domain_interface_addresses` (`source = "any"`).

### Fixed

- Fixed `dynamic-inventory.py` DHCP lease fallback to query all active libvirt networks (prioritizing `terraform-network` instead of hardcoding `default`), match leases by domain interface MAC address as well as hostname, and support `--list`, `--host`, and `--uri` CLI flags.
- Fixed cloud-init provisioning passing raw `$ANSIBLE_VAULT` ciphertext into seed ISOs when templates remained encrypted on disk.

### Removed

- Replaced legacy `cloud-inits/debian-12.yaml` and `cloud-inits/ubuntu-jammy.yaml` templates with `debian-13.yaml`, `fedora-45.yaml`, and `ubuntu-26-04.yaml`.

## [libvirt-0.8.1-v0.0.2] - 2025-12-16

### Security

- Encrypted cloud-init templates (`debian-12.yaml`, `rocky-10.yaml`, `ubuntu-jammy.yaml`) with Ansible Vault (`AES256`) and added `vault-pass.txt` to `.gitignore`.
- Removed `vm_username`, `vm_password`, and `ssh_public_key` from `variables.tf` so credentials stay inside Vault-encrypted cloud-init configs.

### Changed

- Enabled `qemu_agent = true` and network interface `hostname` on `libvirt_domain.vm` (`dmacvicar/libvirt` `0.8.1`).

### Removed

- Removed plaintext `cloud-inits/*.cfg` templates (`alma-linux-10.cfg`, `generic-centos-10.cfg`, `generic-debian-bookworm.cfg`, `generic-fedora-40.cfg`, `generic-fedora-41.cfg`, `generic-rocky-10.cfg`, `generic-ubuntu-jammy.cfg`).

## [libvirt-0.8.1-v0.0.1] - 2025-11-23

### Added

- Initial QEMU/KVM Terraform configuration for `dmacvicar/libvirt` `0.8.1` (`provider.tf`, `main.tf`, `variables.tf`, `output.tf`).
- Base image volumes, copy-on-write VM disks, and cloud-init seed ISO provisioning.
- Ansible dynamic inventory script (`dynamic-inventory.py`) with QEMU guest agent and DHCP lease discovery.
- Base project configuration files (`.editorconfig`, `.gitignore`, `.mdlrc`, `.mdl_style.rb`, `.pre-commit-config.yaml`, `README.md`, `TODO.md`).

[Unreleased]: https://github.com/cod3mas0n/qemu-kvm-terraform/compare/libvirt-0.9.9-v0.2.0...HEAD
[libvirt-0.9.9-v0.2.0]: https://github.com/cod3mas0n/qemu-kvm-terraform/compare/libvirt-0.9.9-v0.1.0...libvirt-0.9.9-v0.2.0
[libvirt-0.9.9-v0.1.0]: https://github.com/cod3mas0n/qemu-kvm-terraform/compare/libvirt-v0.8.1...libvirt-v0.9.9
[libvirt-0.8.1-v0.0.2]: https://github.com/cod3mas0n/qemu-kvm-terraform/compare/libvirt-0.8.1-v0.0.1...libvirt-v0.8.1
[libvirt-0.8.1-v0.0.1]: https://github.com/cod3mas0n/qemu-kvm-terraform/releases/tag/libvirt-0.8.1-v0.0.1
