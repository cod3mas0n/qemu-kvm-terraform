<!-- markdownlint-disable-file MD001 -->
# TODO

### VM & Storage Capabilities

- [ ] Extra data disks per VM: Add an optional `extra_disks` list in `var.vms` (`size_gb`, `format`, `bus`) for testing LVM, Ceph, Rook/Longhorn, or database storage alongside the root disk.

- [ ] UEFI (OVMF) & vTPM 2.0 support: Add optional firmware = "efi" (with NVRAM cleanup) and swtpm 2.0 (`devices.tpms`) toggles per VM for UEFI/Secure Boot testing on q35.

- [ ] Optional dedicated storage pool (`libvirt_pool`): Add `create_pool` and pool_path variables (similar to `create_network`) to isolate Terraform VM disks on a dedicated SSD/NVMe directory instead of default (`/var/lib/libvirt/images`).
- [ ] VirtioFS host directory sharing: Support optional `shared_folders` (`devices.filesystems` with `virtiofs`) to mount local project directories directly inside VMs.
- [x] Use `count` on each VM resource so can scale them independently (e.g., 3 Debian VMs).

### Networking

- [x] Terraform-managed virtual network lifecycle & configurable IP/DHCP range: Create the libvirt NAT network on `terraform apply` and destroy it on `terraform destroy` (`create_network = true` by default) with configurable subnet CIDR (`network_cidr`) and optional DHCP range bounds (`network_dhcp_start`, `network_dhcp_end`).
- [ ] Static IP & DHCP reservation support: Allow an optional `ip_address` per VM to automatically register static `<host mac=... ip=.../>` DHCP entries in libvirt_network. `vm_network` or generate cloud-init v2 `network_config`.
- [ ] Multi-NIC support: Allow attaching multiple network interfaces per VM (e.g., NAT management network + isolated internal/bridge cluster network).

### Ansible & SSH Integration

- [ ] Scope & group VMs in `dynamic-inventory.py` via `libvirt XML` metadata: Stamp Terraform-managed domains with custom `<metadata>`(project tag + Ansible groups like k8s_control, db, web) so `dynamic-inventory.py` ignores unrelated local VMs on `qemu:///system` and builds per-role Ansible groups automatically.
- [x] Generated local SSH config: Optionally render a local `~/.ssh/config.d/terraform-kvm.conf` snippet (`generate_ssh_config`, `ssh_config_path`, `ssh_strict_host_key_checking`) and set matching `ansible_ssh_common_args` in `dynamic-inventory.py` so recreated VMs do not cause `known_hosts` conflicts.

### Project Structure, CI

- [ ] Refactor into a reusable module (`modules/kvm-vm`): Split core VM/volume/cloud-init resources into a module with examples/ (e.g., `single-vm`, `multi-node-cluster`).
- [ ] Restructure the cloud-init files and have a Template, get OS family and render the cloud-init based on the `image.qcow2` or `image.img`
- [ ] GitHub Actions CI workflow
  - [ ] Run pre-commit (`terraform fmt`, `tflint --config=.config/tflint.hcl`, `ruff`, `yamllint`, `markdownlint`, `gitleaks`, `trufflehog`) automatically on pushes and PRs.
  - [ ] Tests, Deployment, Validation & Cleanup Test Infra like `ansible molecule`.
- [ ] Automated `terraform-docs` sync: Add `.config/terraform-docs.yml` to auto-update the Inputs/Outputs tables in `README.md`.
- [ ] **Makefile** / [**Justfile**][justfile] helpers: Add shortcuts for common workflows (`make apply`, `make destroy`, `make lint`, `make vault-edit FILE=rocky-10`, `make inventory`).

[justfile]: https://just.systems/man/en/
