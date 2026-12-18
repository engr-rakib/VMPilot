# ============================================================
# VMPilot  (c) 2026 Rakibuzzaman (Engr. Rakib)
# Original author - do not remove this attribution.
# GitHub: https://github.com/engr-rakib
# Web:    https://engr-rakib.github.io/web
# ============================================================
# terraform/openshift/variables.tf — schema shared by CLI/WebUI/docs.

variable "openshift_host" {
  description = "OpenShift API URL (e.g. https://api.cluster.example.com:6443)"
  type        = string
}

variable "openshift_token" {
  description = "ServiceAccount token"
  type        = string
  sensitive   = true
}

variable "openshift_insecure" {
  description = "Skip TLS verification (lab/self-signed only)"
  type        = bool
  default     = true
}

variable "openshift_ca_cert" {
  description = "Base64-encoded cluster CA certificate (empty = use system/insecure)"
  type        = string
  default     = ""
}

variable "openshift_namespace" {
  description = "OpenShift project/namespace for the KubeVirt resources"
  type        = string
  default     = "openshift"
}

variable "vm_name" {
  description = "Legacy single-VM name (prefer vm_configs map)"
  type        = string
  default     = ""
}

variable "cpu" {
  description = "Legacy CPU cores (prefer vm_configs map)"
  type        = number
  default     = 2
}

variable "memory" {
  description = "Legacy memory in GiB (prefer vm_configs map)"
  type        = number
  default     = 4
}

variable "disk_size" {
  description = "Legacy data disk size in GiB (prefer vm_configs map)"
  type        = number
  default     = 40
}

variable "template_source_url" {
  description = "HTTP(S) URL of the template image/ISO for the DataVolume (empty = use template_pvc)"
  type        = string
  default     = ""
}

variable "template_pvc" {
  description = "Existing PVC name to use as the template/data source (empty = use template_source_url)"
  type        = string
  default     = ""
}

variable "storage_class" {
  description = "StorageClass for the DataVolume"
  type        = string
  default     = "standard"
}

variable "network_name" {
  description = "Multus NetworkAttachmentDefinition name (empty = KubeVirt default network)"
  type        = string
  default     = ""
}

variable "network_attachment_definition" {
  description = "Optional NAD manifest JSON to create when network_name is set"
  type        = string
  default     = ""
}

variable "ssh_public_key" {
  description = "SSH public key injected into the cloud-init user"
  type        = string
  default     = ""
}

variable "hardening_script" {
  description = "Operator hardening script delivered via cloud-init"
  type        = string
  default     = ""
}

variable "user_groups" {
  description = "OS group policy (applied by cloud-init/hardening to extra_users)"
  type = map(object({
    os_groups   = list(string)
    sudo        = string
    shell       = string
    description = optional(string, "")
  }))
  default = {}
}

variable "target_vms" {
  description = "VM names targeted by this run"
  type        = list(string)
  default     = []
}

variable "vm_configs" {
  description = "Map of KubeVirt VM configs. Key = VM name."
  type = map(object({
    hostname    = string
    domain      = optional(string, "cluster.local")
    cpu         = number
    memory      = number
    disk_size   = number
    ip_address  = string
    netmask     = optional(number, 24)
    gateway     = optional(string, "")
    dns_servers = optional(list(string), [])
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