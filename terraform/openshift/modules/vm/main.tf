# ============================================================
# VMPilot  (c) 2026 Rakibuzzaman (Engr. Rakib)
# Original author - do not remove this attribution.
# GitHub: https://github.com/engr-rakib
# Web:    https://engr-rakib.github.io/web
# ============================================================
# terraform/openshift/modules/vm/main.tf — one KubeVirt VM.
#
# Resources: cloud-init Secret, DataVolume, VirtualMachine, optional NAD.
# kubernetes_manifest is used for CRDs (VirtualMachine/DataVolume/NAD) because
# the hashicorp/kubernetes provider does not model KubeVirt schemas.

locals {
  cloud_init_users = concat(
    [{
      name                = "ubuntu"
      groups              = ["sudo"]
      shell               = "/bin/bash"
      sudo                = "ALL=(ALL) NOPASSWD:ALL"
      lock_passwd         = false
      ssh_authorized_keys = compact([var.ssh_public_key])
    }],
    [for u in var.extra_users : {
      name                = u.username
      groups              = u.groups
      shell               = "/bin/bash"
      sudo                = "ALL=(ALL) NOPASSWD:ALL"
      lock_passwd         = false
      password            = u.password != "" ? u.password : null
      ssh_authorized_keys = compact([var.ssh_public_key])
    }]
  )

  network_data = var.ip_address == "" ? yamlencode({
    version = 2
    ethernets = {
      eth0 = { dhcp4 = true }
    }
    }) : yamlencode({
    version = 2
    ethernets = {
      eth0 = {
        addresses = ["${var.ip_address}/${var.netmask}"]
        routes    = var.gateway == "" ? [] : [{ to = "default", via = var.gateway }]
        nameservers = {
          addresses = var.dns_servers
        }
      }
    }
  })

  cloud_init = templatefile("${path.module}/templates/cloud-init.yaml.tftpl", {
    hostname         = var.hostname != "" ? var.hostname : var.vm_name
    domain           = var.domain
    users            = local.cloud_init_users
    hardening_script = var.hardening_script
  })

  vm_annotations = var.network_name == "" ? {} : {
    "k8s.v1.cni.cncf.io/networks" = jsonencode([{
      name      = var.network_name
      namespace = var.namespace
    }])
  }
}

resource "kubernetes_secret_v1" "cloud_init" {
  metadata {
    name      = "${var.vm_name}-cloud-init"
    namespace = var.namespace
  }
  data = {
    "user-data"    = base64encode(local.cloud_init)
    "network-data" = base64encode(local.network_data)
  }
}

resource "kubernetes_manifest" "data_volume" {
  manifest = {
    apiVersion = "kubevirt.io/v1"
    kind       = "DataVolume"
    metadata = {
      name      = "${var.vm_name}-data"
      namespace = var.namespace
    }
    spec = {
      storageClassName = var.storage_class
      source = var.template_source_url != "" ? {
        http = { url = var.template_source_url }
        } : {
        pvc = {
          namespace = var.namespace
          name      = var.template_pvc
        }
      }
    }
  }
}

resource "kubernetes_manifest" "vm" {
  manifest = {
    apiVersion = "kubevirt.io/v1"
    kind       = "VirtualMachine"
    metadata = {
      name        = var.vm_name
      namespace   = var.namespace
      annotations = local.vm_annotations
    }
    spec = {
      running = false
      template = {
        metadata = {
          labels = { app = var.vm_name }
        }
        spec = {
          domain = {
            resources = {
              requests = {
                cpu    = tostring(var.cpu)
                memory = "${var.memory}Gi"
              }
            }
            devices = {
              disks = [
                { name = "cloudinit", disk = { bus = "virtio" } },
                { name = "data", disk = { bus = "virtio" } },
              ]
            }
            firmware = {
              boot = { device = "disk" }
            }
          }
          volumes = [
            {
              name = "cloudinit"
              cloudinitNoCloud = {
                secretRef = { name = "${var.vm_name}-cloud-init" }
              }
            },
            {
              name       = "data"
              dataVolume = { name = "${var.vm_name}-data" }
            },
          ]
          networks = var.network_name == "" ? [] : [{
            name   = "multus"
            multus = { net = var.network_name }
          }]
        }
      }
    }
  }
}

resource "kubernetes_manifest" "network_attachment" {
  count = var.network_name == "" || var.network_attachment_definition == "" ? 0 : 1

  manifest = jsondecode(var.network_attachment_definition)
}