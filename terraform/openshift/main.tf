# ============================================================
# VMPilot  (c) 2026 Rakibuzzaman (Engr. Rakib)
# Original author - do not remove this attribution.
# GitHub: https://github.com/engr-rakib
# Web:    https://engr-rakib.github.io/web
# ============================================================
# terraform/openshift/main.tf — OpenShift/KubeVirt root.
#
# module.vm["<name>"] creates:
#   • Secret       cloud-init user-data + network-data
#   • DataVolume   template PVC/HTTP source -> data disk
#   • VirtualMachine  KubeVirt VM (cloudinit NoCloud + dataVolume)
# Optional NetworkAttachmentDefinition when network_name is configured.

module "vm" {
  source   = "./modules/vm"
  for_each = { for k, v in var.vm_configs : k => v if length(var.target_vms) == 0 || contains(var.target_vms, k) }

  vm_name                       = each.key
  namespace                     = var.openshift_namespace
  hostname                      = each.value.hostname
  domain                        = each.value.domain
  cpu                           = each.value.cpu
  memory                        = each.value.memory
  disk_size                     = each.value.disk_size
  ip_address                    = each.value.ip_address
  netmask                       = each.value.netmask
  gateway                       = each.value.gateway
  dns_servers                   = each.value.dns_servers
  extra_users                   = each.value.extra_users
  template_source_url           = var.template_source_url
  template_pvc                  = var.template_pvc
  storage_class                 = var.storage_class
  network_name                  = var.network_name
  network_attachment_definition = var.network_attachment_definition
  ssh_public_key                = var.ssh_public_key
  hardening_script              = var.hardening_script
  user_groups                   = var.user_groups
}