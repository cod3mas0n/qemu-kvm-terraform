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
  description = "Whether Terraform should create the libvirt virtual network (set false if it already exists)"
  type        = bool
  default     = false
}

variable "network_cidr" {
  description = "IPv4 CIDR block used when create_network is true"
  type        = string
  default     = "192.168.125.0/24"

  validation {
    condition     = can(cidrhost(var.network_cidr, 1))
    error_message = "network_cidr must be a valid IPv4 CIDR block (for example, 192.168.125.0/24)."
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
