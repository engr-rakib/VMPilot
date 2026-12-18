# ============================================================
# VMPilot  (c) 2026 Rakibuzzaman (Engr. Rakib)
# Original author - do not remove this attribution.
# GitHub: https://github.com/engr-rakib
# Web:    https://engr-rakib.github.io/web
# ============================================================
# terraform/openshift/versions.tf — isolated OpenShift/KubeVirt Terraform root.
#
# Uses hashicorp/kubernetes + kubernetes_manifest to create KubeVirt
# VirtualMachine/DataVolume/cloud-init Secret resources. State is isolated by
# the CLI: terraform/openshift/terraform.<target>.<env>.tfstate.

terraform {
  required_version = ">= 1.6, < 2.0"

  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = ">= 2.30.0, < 4.0.0"
    }
  }
}