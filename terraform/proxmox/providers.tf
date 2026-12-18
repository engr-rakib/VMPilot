# ============================================================
# VMPilot  (c) 2026 Rakibuzzaman (Engr. Rakib)
# Original author - do not remove this attribution.
# GitHub: https://github.com/engr-rakib
# Web:    https://engr-rakib.github.io/web
# ============================================================
# terraform/proxmox/providers.tf — Proxmox VE API client.
#
# Credentials are decrypted by scripts/sops-decrypt.sh into
# terraform/proxmox/proxmox.auto.tfvars. The provider is configured either
# with an API token (preferred, least privilege) or a PAM user/password.

provider "proxmox" {
  endpoint = var.proxmox_api_url
  insecure = var.tls_insecure

  api_token = var.proxmox_api_token != "" ? var.proxmox_api_token : null
  username  = var.proxmox_username != "" ? var.proxmox_username : null
  password  = var.proxmox_password != "" ? var.proxmox_password : null
}