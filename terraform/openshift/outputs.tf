# ============================================================
# VMPilot  (c) 2026 Rakibuzzaman (Engr. Rakib)
# Original author - do not remove this attribution.
# GitHub: https://github.com/engr-rakib
# Web:    https://engr-rakib.github.io/web
# ============================================================
# terraform/openshift/outputs.tf

output "vm_names" {
  description = "KubeVirt VirtualMachine names"
  # tolist(): keep list typing explicit (keys() already returns a list);
  # guards against fixed-length tuple serialization under targeted applies.
  value = tolist(keys(module.vm))
}

output "cloud_init_secret_names" {
  description = "VM name -> cloud-init Secret name"
  value       = { for k, v in module.vm : k => v.cloud_init_secret_name }
}

output "data_volume_names" {
  description = "VM name -> DataVolume name"
  value       = { for k, v in module.vm : k => v.data_volume_name }
}

output "namespace" {
  value = var.openshift_namespace
}