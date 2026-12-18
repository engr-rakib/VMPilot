# ============================================================
# VMPilot  (c) 2026 Rakibuzzaman (Engr. Rakib)
# Original author - do not remove this attribution.
# GitHub: https://github.com/engr-rakib
# Web:    https://engr-rakib.github.io/web
# ============================================================
# terraform/proxmox/main.tf — dedicated Proxmox VE root.
#
#   clone/template -> bpg/proxmox proxmox_virtual_environment_vm
#   cloud-init     -> proxmox_virtual_environment_file (snippet) + initialization
#   IPAM           -> scripts/next_free_ip.sh via hashicorp/external
#
# State is isolated by the CLI: terraform/proxmox/terraform.<target>.<env>.tfstate.
# No provider "vsphere" and no vsphere_password exists in this tree.

locals {
  # Deploy/destroy scope: when target_vms is set, only those VM instances are
  # managed by this run. This avoids Terraform -target quoting bugs for
  # for_each resources and keeps other env VMs untouched in state.
  selected_vms = (
    length(var.target_vms) == 0
    ? keys(var.vm_configs)
    : setintersection(keys(var.vm_configs), toset(var.target_vms))
  )

  # Effective IP: pinned address wins; otherwise scan from ipam_base_ip.
  effective_ip = {
    for k, v in var.vm_configs : k => (
      v.ip_address != "" && v.ip_address != "0.0.0.0"
      ? v.ip_address
      : try(data.external.ipam[k].result.free_ip, var.ipam_base_ip)
    )
  }

  # Cloud-init user list: default/ubuntu plus operator extra_users.
  cloud_users = {
    for k, v in var.vm_configs : k => concat(
      [{
        name                = "ubuntu"
        groups              = ["sudo"]
        shell               = "/bin/bash"
        sudo                = "ALL=(ALL) NOPASSWD:ALL"
        lock_passwd         = false
        ssh_authorized_keys = compact([var.ssh_public_key])
      }],
      [for u in v.extra_users : {
        name                = u.username
        groups              = u.groups
        shell               = "/bin/bash"
        sudo                = "ALL=(ALL) NOPASSWD:ALL"
        lock_passwd         = false
        password            = u.password != "" ? u.password : null
        ssh_authorized_keys = compact([var.ssh_public_key])
      }]
    )
  }
}

data "external" "ipam" {
  for_each = { for k, v in var.vm_configs : k => k if contains(local.selected_vms, k) && (v.ip_address == "" || v.ip_address == "0.0.0.0") }

  program = ["bash", "${path.module}/../../scripts/next_free_ip.sh"]
  query = {
    base_ip   = var.ipam_base_ip
    range_end = var.ipam_range_end != "" ? var.ipam_range_end : ""
  }
}

resource "proxmox_virtual_environment_file" "cloudinit" {
  for_each = { for k, v in var.vm_configs : k => v if contains(local.selected_vms, k) }

  node_name    = var.node_name
  datastore_id = var.datastore
  content_type = "snippets"

  source_raw {
    data = templatefile("${path.module}/templates/cloud-init.yaml.tftpl", {
      hostname         = each.value.hostname != "" ? each.value.hostname : each.key
      domain           = each.value.domain
      ssh_public_key   = var.ssh_public_key
      users            = local.cloud_users[each.key]
      hardening_script = var.hardening_script
    })
    file_name = "${each.key}.cloud-init.yaml"
  }
}

resource "proxmox_virtual_environment_vm" "vm" {
  for_each = { for k, v in var.vm_configs : k => v if contains(local.selected_vms, k) }

  name        = each.value.hostname != "" ? each.value.hostname : each.key
  node_name   = var.node_name
  description = each.value.annotation != "" ? each.value.annotation : "Managed by Terraform"
  tags        = ["vmpilot", "proxmox"]

  vm_id = coalesce(each.value.vm_id, var.vm_id_base + index(keys(var.vm_configs), each.key))

  clone {
    vm_id        = var.template_vm_id
    full         = true
    datastore_id = var.datastore
  }

  cpu {
    cores = each.value.cpu
  }

  memory {
    dedicated = each.value.memory
  }

  disk {
    datastore_id = var.datastore
    interface    = "scsi0"
    size         = each.value.disk_size
  }

  network_device {
    bridge = var.network
  }

  initialization {
    datastore_id = var.datastore

    ip_config {
      ipv4 {
        address = "${local.effective_ip[each.key]}/${each.value.netmask}"
        gateway = each.value.gateway
      }
    }

    dns {
      servers = each.value.dns_servers
    }

    user_data_file_id = proxmox_virtual_environment_file.cloudinit[each.key].id
  }

  agent {
    enabled = true
  }

  operating_system {
    type = "l26"
  }

  bios = each.value.firmware == "efi" ? "ovmf" : "seabios"

  dynamic "efi_disk" {
    for_each = each.value.firmware == "efi" ? [1] : []
    content {
      datastore_id = var.datastore
      type         = "4m"
    }
  }

  started = true
}