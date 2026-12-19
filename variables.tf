variable "libvirt_uri" {
  description = "Libvirt connection URI for local or remote QEMU/KVM hypervisor"
  type        = string
  default     = "qemu:///system"
}

variable "storage_pool" {
  description = "Default libvirt storage pool name for VM volumes and cloud-init ISOs"
  type        = string
  default     = "default"
}

variable "network_name" {
  description = "Libvirt virtual network name to attach VMs to"
  type        = string
  default     = "terraform-network"
}

variable "create_network" {
  description = "Whether Terraform should create the libvirt virtual network on apply and destroy it on destroy (set false to attach to an existing network)"
  type        = bool
  default     = true
}

variable "network_cidr" {
  description = "IPv4 CIDR subnet range used when create_network is true (for example, 192.168.125.0/24 or 10.20.0.0/28)"
  type        = string
  default     = "192.168.125.0/24"

  validation {
    condition     = can(cidrnetmask(var.network_cidr)) && can(cidrhost(var.network_cidr, 2))
    error_message = "network_cidr must be a valid IPv4 CIDR block with prefix /30 or larger (for example, 192.168.125.0/24 or 10.20.0.0/28)."
  }
}

variable "network_dhcp_start" {
  description = "Optional start IPv4 address of the DHCP range within network_cidr (defaults to host .128 for /24 or larger, or .2 for smaller subnets)"
  type        = string
  default     = null

  validation {
    condition = (
      var.network_dhcp_start == null ||
      can(regex("^((25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])\\.){3}(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])$", var.network_dhcp_start))
    )
    error_message = "network_dhcp_start must be a valid IPv4 address (for example, 192.168.125.50)."
  }

  validation {
    condition = (
      var.network_dhcp_start == null ||
      !can(cidrnetmask(var.network_cidr)) ||
      !can(cidrhost(var.network_cidr, 2)) ||
      !can(regex("^((25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])\\.){3}(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])$", var.network_dhcp_start))
      ? true
      : (
        cidrhost("${var.network_dhcp_start}/${split("/", var.network_cidr)[1]}", 0) == cidrhost(var.network_cidr, 0) &&
        var.network_dhcp_start != cidrhost(var.network_cidr, 0) &&
        var.network_dhcp_start != cidrhost(var.network_cidr, 1) &&
        var.network_dhcp_start != cidrhost(var.network_cidr, -1)
      )
    )
    error_message = "network_dhcp_start must be a usable host IPv4 address within network_cidr (excluding the network, gateway .1, and broadcast addresses)."
  }
}

variable "network_dhcp_end" {
  description = "Optional end IPv4 address of the DHCP range within network_cidr (defaults to the last usable host IP in network_cidr)"
  type        = string
  default     = null

  validation {
    condition = (
      var.network_dhcp_end == null ||
      can(regex("^((25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])\\.){3}(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])$", var.network_dhcp_end))
    )
    error_message = "network_dhcp_end must be a valid IPv4 address (for example, 192.168.125.200)."
  }

  validation {
    condition = (
      var.network_dhcp_end == null ||
      !can(cidrnetmask(var.network_cidr)) ||
      !can(cidrhost(var.network_cidr, 2)) ||
      !can(regex("^((25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])\\.){3}(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])$", var.network_dhcp_end))
      ? true
      : (
        cidrhost("${var.network_dhcp_end}/${split("/", var.network_cidr)[1]}", 0) == cidrhost(var.network_cidr, 0) &&
        var.network_dhcp_end != cidrhost(var.network_cidr, 0) &&
        var.network_dhcp_end != cidrhost(var.network_cidr, 1) &&
        var.network_dhcp_end != cidrhost(var.network_cidr, -1)
      )
    )
    error_message = "network_dhcp_end must be a usable host IPv4 address within network_cidr (excluding the network, gateway .1, and broadcast addresses)."
  }

  validation {
    condition = (
      var.network_dhcp_end == null ||
      !can(cidrnetmask(var.network_cidr)) ||
      !can(cidrhost(var.network_cidr, 2)) ||
      !can(regex("^((25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])\\.){3}(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])$", var.network_dhcp_end)) ||
      (var.network_dhcp_start != null && !can(regex("^((25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])\\.){3}(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])$", var.network_dhcp_start)))
      ? true
      : (
        (
          tonumber(split(".", coalesce(var.network_dhcp_start, tonumber(split("/", var.network_cidr)[1]) <= 24 ? cidrhost(var.network_cidr, 128) : cidrhost(var.network_cidr, 2)))[0]) * 16777216 +
          tonumber(split(".", coalesce(var.network_dhcp_start, tonumber(split("/", var.network_cidr)[1]) <= 24 ? cidrhost(var.network_cidr, 128) : cidrhost(var.network_cidr, 2)))[1]) * 65536 +
          tonumber(split(".", coalesce(var.network_dhcp_start, tonumber(split("/", var.network_cidr)[1]) <= 24 ? cidrhost(var.network_cidr, 128) : cidrhost(var.network_cidr, 2)))[2]) * 256 +
          tonumber(split(".", coalesce(var.network_dhcp_start, tonumber(split("/", var.network_cidr)[1]) <= 24 ? cidrhost(var.network_cidr, 128) : cidrhost(var.network_cidr, 2)))[3])
          ) <= (
          tonumber(split(".", var.network_dhcp_end)[0]) * 16777216 +
          tonumber(split(".", var.network_dhcp_end)[1]) * 65536 +
          tonumber(split(".", var.network_dhcp_end)[2]) * 256 +
          tonumber(split(".", var.network_dhcp_end)[3])
        )
      )
    )
    error_message = "network_dhcp_end must be greater than or equal to the effective DHCP start IP (set network_dhcp_start explicitly if using an end IP below the default range start)."
  }
}

variable "network_domain" {
  description = "Optional DNS domain name for the created libvirt network (defaults to network_name)"
  type        = string
  default     = null
}

variable "network_dhcp_enabled" {
  description = "Enable DHCP range on the created libvirt network when create_network is true"
  type        = bool
  default     = true
}

variable "network_autostart" {
  description = "Autostart the created libvirt network on host boot when create_network is true"
  type        = bool
  default     = true
}

variable "wait_for_ip_cidr" {
  description = "Optional CIDR filter passed to wait_for_ip.network (v0.9.9 feature) to wait for an IP in a specific subnet"
  type        = string
  default     = null
}

variable "vault_password_file" {
  description = "Path to Ansible Vault password file used to decrypt encrypted cloud-inits/*.yaml files"
  type        = string
  default     = "vault-pass.txt"
}

variable "generate_ssh_config" {
  description = "Whether Terraform should render a local SSH config snippet for running VMs (removed automatically on terraform destroy)"
  type        = bool
  default     = true
}

variable "ssh_config_path" {
  description = "Destination path for the generated SSH config snippet when generate_ssh_config is true"
  type        = string
  default     = "~/.ssh/config.d/terraform-kvm.conf"
}

variable "ssh_config_template" {
  description = "Path to the Jinja2 template used by scripts/render-ssh-config.py to render the SSH config snippet"
  type        = string
  default     = "templates/ssh-config.conf.j2"
}

variable "ssh_user" {
  description = "Optional default SSH username written as User in the generated SSH config (can be overridden per VM via ssh_user)"
  type        = string
  default     = null
}

variable "ssh_identity_file" {
  description = "Optional SSH private key path written as IdentityFile in the generated SSH config"
  type        = string
  default     = null
}

variable "ssh_strict_host_key_checking" {
  description = "StrictHostKeyChecking value for generated SSH config entries: \"no\" (default, disables known_hosts for recreated VMs), \"accept-new\", or \"yes\""
  type        = string
  default     = "no"

  validation {
    condition     = contains(["no", "accept-new", "yes"], var.ssh_strict_host_key_checking)
    error_message = "ssh_strict_host_key_checking must be one of: \"no\", \"accept-new\", or \"yes\"."
  }
}

variable "vms" {
  description = "Map of VM definitions to provision on QEMU/KVM"
  type = map(object({
    image_path          = string
    count               = optional(number, 1)
    memory              = optional(number, 2048)
    vcpu                = optional(number, 2)
    disk_size_gb        = optional(number)
    disk_size           = optional(number)
    pool                = optional(string)
    network_name        = optional(string)
    mac                 = optional(string)
    hostname            = optional(string)
    ssh_user            = optional(string)
    cloud_init          = optional(string)
    network_config      = optional(string)
    arch                = optional(string, "x86_64")
    machine             = optional(string, "q35")
    graphics_type       = optional(string, "spice")
    running             = optional(bool, true)
    autostart           = optional(bool, false)
    wait_for_ip         = optional(bool, true)
    wait_for_ip_source  = optional(string, "any")
    wait_for_ip_timeout = optional(number, 300)
    cpu = optional(object({
      mode  = optional(string, "host-passthrough")
      model = optional(string)
      match = optional(string)
    }), {})
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, vm in var.vms : vm.count >= 0 && floor(vm.count) == vm.count
    ])
    error_message = "count must be a non-negative integer (0 to disable a VM, 1 for a single instance, >1 for multiple instances)."
  }

  validation {
    condition = alltrue([
      for k, vm in var.vms : vm.count <= 1 || vm.mac == null
    ])
    error_message = "mac cannot be set when count is greater than 1 because each VM instance requires a unique MAC address."
  }

  validation {
    condition = length(flatten([
      for k, vm in var.vms : [
        for idx in range(vm.count > 0 && floor(vm.count) == vm.count ? vm.count : 0) :
        vm.count == 1 ? k : "${k}-${idx + 1}"
      ]
      ])) == length(distinct(flatten([
        for k, vm in var.vms : [
          for idx in range(vm.count > 0 && floor(vm.count) == vm.count ? vm.count : 0) :
          vm.count == 1 ? k : "${k}-${idx + 1}"
        ]
    ])))
    error_message = "Expanded VM names must be unique (check for collisions between a VM with count > 1 and another VM named '<name>-<index>')."
  }

  validation {
    condition = alltrue([
      for k, vm in var.vms : contains(["spice", "vnc", "none"], vm.graphics_type)
    ])
    error_message = "graphics_type must be one of: \"spice\", \"vnc\", or \"none\"."
  }

  validation {
    condition = alltrue([
      for k, vm in var.vms : contains(["any", "lease", "agent"], vm.wait_for_ip_source)
    ])
    error_message = "wait_for_ip_source must be one of: \"any\", \"lease\", or \"agent\"."
  }
}

variable "os_images" {
  description = "Deprecated alias for var.vms kept for backward compatibility with v0.8.1 tfvars"
  type = map(object({
    image_path          = string
    count               = optional(number, 1)
    memory              = optional(number, 2048)
    vcpu                = optional(number, 2)
    disk_size_gb        = optional(number)
    disk_size           = optional(number)
    pool                = optional(string)
    network_name        = optional(string)
    mac                 = optional(string)
    hostname            = optional(string)
    ssh_user            = optional(string)
    cloud_init          = optional(string)
    network_config      = optional(string)
    arch                = optional(string, "x86_64")
    machine             = optional(string, "q35")
    graphics_type       = optional(string, "spice")
    running             = optional(bool, true)
    autostart           = optional(bool, false)
    wait_for_ip         = optional(bool, true)
    wait_for_ip_source  = optional(string, "any")
    wait_for_ip_timeout = optional(number, 300)
    cpu = optional(object({
      mode  = optional(string, "host-passthrough")
      model = optional(string)
      match = optional(string)
    }), {})
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, vm in var.os_images : vm.count >= 0 && floor(vm.count) == vm.count
    ])
    error_message = "count must be a non-negative integer (0 to disable a VM, 1 for a single instance, >1 for multiple instances)."
  }

  validation {
    condition = alltrue([
      for k, vm in var.os_images : vm.count <= 1 || vm.mac == null
    ])
    error_message = "mac cannot be set when count is greater than 1 because each VM instance requires a unique MAC address."
  }

  validation {
    condition = length(flatten([
      for k, vm in var.os_images : [
        for idx in range(vm.count > 0 && floor(vm.count) == vm.count ? vm.count : 0) :
        vm.count == 1 ? k : "${k}-${idx + 1}"
      ]
      ])) == length(distinct(flatten([
        for k, vm in var.os_images : [
          for idx in range(vm.count > 0 && floor(vm.count) == vm.count ? vm.count : 0) :
          vm.count == 1 ? k : "${k}-${idx + 1}"
        ]
    ])))
    error_message = "Expanded VM names must be unique (check for collisions between a VM with count > 1 and another VM named '<name>-<index>')."
  }
}
