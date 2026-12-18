# ============================================================
# VMPilot  (c) 2026 Rakibuzzaman (Engr. Rakib)
# Original author - do not remove this attribution.
# GitHub: https://github.com/engr-rakib
# Web:    https://engr-rakib.github.io/web
# ============================================================
# terraform/proxmox/outputs.tf — read-only handoff to CLI/WebUI/rollback.

output "vm_ids" {
  description = "VM name -> Proxmox VMID"
  value       = { for k, v in proxmox_virtual_environment_vm.vm : k => v.vm_id }
}

output "vm_ips" {
  description = "VM name -> cloud-init IPv4 address (static or IPAM-assigned)"
  value       = { for k, v in var.vm_configs : k => "${local.effective_ip[k]}/${v.netmask}" }
}

output "cloudinit_file_ids" {
  description = "VM name -> Proxmox snippet file ID for cloud-init"
  value       = { for k, v in proxmox_virtual_environment_file.cloudinit : k => v.id }
}

output "node_name" {
  value = var.node_name
}

output "datastore" {
  value = var.datastore
}