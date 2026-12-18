# ============================================================
# VMPilot  (c) 2026 Rakibuzzaman (Engr. Rakib)
# Original author - do not remove this attribution.
# GitHub: https://github.com/engr-rakib
# Web:    https://engr-rakib.github.io/web
# ============================================================
# terraform/proxmox/versions.tf — isolated Proxmox VE Terraform root.
#
# This root NEVER loads provider "vsphere" and never requires vsphere_password.
# It uses bpg/proxmox for QEMU clones and isolated state under
# terraform/proxmox/terraform.<target>.<env>.tfstate.

terraform {
  required_version = ">= 1.6, < 2.0"

  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "~> 0.61.0"
    }
    external = {
      source  = "hashicorp/external"
      version = "~> 2.3"
    }
  }
}