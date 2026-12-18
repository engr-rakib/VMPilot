# ============================================================
# VMPilot  (c) 2026 Rakibuzzaman (Engr. Rakib)
# Original author - do not remove this attribution.
# GitHub: https://github.com/engr-rakib
# Web:    https://engr-rakib.github.io/web
# ============================================================
# terraform/proxmox/variables.tf — schema shared by CLI, WebUI and docs.
#
# The per-VM map uses the same keys as deploy/prox/pve_prox/prod/vm-*.tfvars
# so the generated .tfvars can be fed to this root without translation.

variable "proxmox_api_url" {
  description = "Proxmox API base URL, e.g. https://192.0.2.111:8006"
  type        = string
}

variable "proxmox_api_port" {
  description = "Proxmox API port (retained for docs/older tfvars; api_url already includes it)"
  type        = string
  default     = "8006"
}

variable "proxmox_api_token" {
  description = "Proxmox API token in ID=SECRET form (preferred). Empty = username/password."
  type        = string
  sensitive   = true
  default     = ""
}

variable "proxmox_username" {
  description = "Proxmox PAM user (e.g. root@pam) when no API token is set"
  type        = string
  sensitive   = true
  default     = ""
}

variable "proxmox_password" {
  description = "Proxmox password when no API token is set"
  type        = string
  sensitive   = true
  default     = ""
}

variable "tls_insecure" {
  description = "Skip Proxmox TLS certificate verification (lab/self-signed only)"
  type        = bool
  default     = true
}

variable "datacenter" {
  description = "Proxmox datacenter/cluster name"
  type        = string
  default     = "pve"
}

variable "cluster" {
  description = "Proxmox cluster name (informational; bpg targets nodes directly)"
  type        = string
  default     = ""
}

variable "node_name" {
  description = "Proxmox node/cluster node to create the VM on (e.g. pv1)"
  type        = string
}

variable "datastore" {
  description = "Storage for the VM disk and cloud-init snippet (e.g. local-lvm)"
  type        = string
}

variable "network" {
  description = "Linux bridge for the primary NIC (e.g. vmbr0)"
  type        = string
}

variable "template_vm_id" {
  description = "Proxmox VMID of the template/cloud-image to clone"
  type        = number
}

variable "template" {
  description = "Template name (documentation/validation only; clone uses template_vm_id)"
  type        = string
  default     = ""
}

variable "resource_pool" {
  description = "Optional Proxmox resource pool"
  type        = string
  default     = ""
}

variable "ipam_base_ip" {
  description = "IPAM scan base when a VM has no pinned ip_address"
  type        = string
  default     = "198.51.100.10"
}

variable "ipam_range_end" {
  description = "Optional last IP for the IPAM scan (single IP or IPv4)"
  type        = string
  default     = ""
}

variable "vm_id_base" {
  description = "Base VMID for Terraform-generated IDs (each config may override with vm_id)"
  type        = number
  default     = 100
}

variable "ssh_public_key" {
  description = "SSH public key injected into the default/ubuntu user"
  type        = string
  default     = ""
}

variable "hardening_script" {
  description = "Operator hardening script delivered as /etc/vmpilot/hardening.sh via cloud-init"
  type        = string
  default     = ""
}

variable "user_groups" {
  description = "OS group policy (applied by the hardening script to extra_users)"
  type = map(object({
    os_groups   = list(string)
    sudo        = string
    shell       = string
    description = optional(string, "")
  }))
  default = {}
}

variable "target_vms" {
  description = "VM names targeted by this run (scopes the plan; all configs remain in the map)"
  type        = list(string)
  default     = []
}

variable "vm_configs" {
  description = "Map of VM configs. Key = VM name."
  type = map(object({
    hostname     = string
    domain       = optional(string, "local")
    annotation   = optional(string, "Managed by Terraform")
    cpu          = number
    memory       = number
    disk_size    = number
    firmware     = optional(string, "efi")
    ip_address   = string
    netmask      = optional(number, 24)
    gateway      = string
    dns_servers  = optional(list(string), [])
    ipam_enabled = optional(bool, true)
    host         = optional(string, "")
    os_partitions = optional(list(object({
      mount_point = string
      size        = string
      lv_name     = optional(string)
      filesystem  = optional(string, "ext4")
    })), [])
    data_disks = optional(list(object({
      label            = string
      size             = number
      unit_number      = optional(number)
      thin_provisioned = optional(bool, true)
      eagerly_scrub    = optional(bool, false)
    })), [])
    lvm_config = optional(list(object({
      vg_name     = string
      lv_name     = string
      lv_size     = optional(string, "100%FREE")
      mount_point = string
      filesystem  = optional(string, "ext4")
      devices     = list(string)
    })), [])
    mount_points = optional(list(object({
      device      = string
      mount_point = string
      filesystem  = optional(string, "ext4")
    })), [])
    extra_users = optional(list(object({
      username = string
      password = optional(string, "")
      groups   = optional(list(string), [])
    })), [])
    disable_auto_updates = optional(bool, false)
    enable_node_exporter = optional(bool, false)
    vm_id                = optional(number)
  }))
  default = {}
}