# ============================================================
# VMPilot  (c) 2026 Rakibuzzaman (Engr. Rakib)
# Original author - do not remove this attribution.
# GitHub: https://github.com/engr-rakib
# Web:    https://engr-rakib.github.io/web
# ============================================================
# terraform/openshift/modules/vm/variables.tf

variable "vm_name" {
  type = string
}

variable "namespace" {
  type = string
}

variable "hostname" {
  type = string
}

variable "domain" {
  type    = string
  default = "cluster.local"
}

variable "cpu" {
  type = number
}

variable "memory" {
  type = number
}

variable "disk_size" {
  type = number
}

variable "ip_address" {
  type    = string
  default = ""
}

variable "netmask" {
  type    = number
  default = 24
}

variable "gateway" {
  type    = string
  default = ""
}

variable "dns_servers" {
  type    = list(string)
  default = []
}

variable "extra_users" {
  type = list(object({
    username = string
    password = optional(string, "")
    groups   = optional(list(string), [])
  }))
  default = []
}

variable "template_source_url" {
  type    = string
  default = ""
}

variable "template_pvc" {
  type    = string
  default = ""
}

variable "storage_class" {
  type    = string
  default = "standard"
}

variable "network_name" {
  type    = string
  default = ""
}

variable "network_attachment_definition" {
  type    = string
  default = ""
}

variable "ssh_public_key" {
  type    = string
  default = ""
}

variable "hardening_script" {
  type    = string
  default = ""
}

variable "user_groups" {
  type = map(object({
    os_groups   = list(string)
    sudo        = string
    shell       = string
    description = optional(string, "")
  }))
  default = {}
}