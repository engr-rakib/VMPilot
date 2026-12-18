# ============================================================
# VMPilot  (c) 2026 Rakibuzzaman (Engr. Rakib)
# Original author - do not remove this attribution.
# GitHub: https://github.com/engr-rakib
# Web:    https://engr-rakib.github.io/web
# ============================================================
# terraform/openshift/modules/vm/outputs.tf

output "vm_name" {
  value = var.vm_name
}

output "cloud_init_secret_name" {
  value = kubernetes_secret_v1.cloud_init.metadata[0].name
}

output "data_volume_name" {
  value = "${var.vm_name}-data"
}