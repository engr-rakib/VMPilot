# ============================================================
# VMPilot  (c) 2026 Rakibuzzaman (Engr. Rakib)
# Original author - do not remove this attribution.
# GitHub: https://github.com/engr-rakib
# Web:    https://engr-rakib.github.io/web
# ============================================================
# terraform/openshift/providers.tf — OpenShift/KubeVirt API client.
#
# Credentials come from scripts/sops-decrypt.sh into
# terraform/openshift/openshift.auto.tfvars. No vSphere provider/password.

provider "kubernetes" {
  host                   = var.openshift_host
  token                  = var.openshift_token
  insecure               = var.openshift_insecure
  cluster_ca_certificate = var.openshift_ca_cert != "" ? base64decode(var.openshift_ca_cert) : null
}