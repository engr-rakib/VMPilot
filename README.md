# VMPilot

**Open-core VMware vSphere lifecycle & automation platform** — declare a VM
in a version-controlled config file, and VMPilot provisions it end-to-end:
template clone, static networking, LVM layout, SSH keys, hardening checks.

> Version baseline: **v3.1.6**

## Licensing posture (please read first)

VMPilot is **source-available, not OSI open-source**. The automation core in
this public repository is available under the custom root [`LICENSE`](LICENSE)
terms (all rights reserved): you may view, study, fork and run it for
**personal, non-commercial reference**. Commercial use, redistribution, and
the commercial **Enterprise WebUI** require the author's explicit written
permission / a commercial license. We do not claim unrestricted commercial
rights for this codebase — if you want to use VMPilot commercially, talk to
the maintainer (see `LICENSE` for contact terms) before doing so.

## Architecture

```
Operator
  │
  ├─► CLI scripts (this repo) ──► Terraform (terraform/modules/vm) ──► vSphere
  │      create-vm-config · deploy · sync · destroy                      ▲
  │                                                                      │ guestinfo
  └─► (Optional) Commercial WebUI control plane ──► same CLI/Terraform ──┘
        browser console, RBAC, monitoring, BDR                           cloud-init
State of truth: deploy/ configs + secure/ (SOPS-Age encrypted) + terraform state
```

Guest customization flows through VMware guestinfo (`guestinfo.metadata`,
`guestinfo.userdata`, base64) into cloud-init via the `DataSourceVMware`
datasource. The filesystem is the source of truth — if the optional WebUI
is stopped, the CLI keeps working untouched.

## Quick start (CLI)

Prerequisites: Terraform ≥ 1.6, `govc`, `ssh`, and (for encrypted
credentials) `sops` + `age`. Ubuntu 24.04 is the supported guest OS.

```bash
# 1. Bootstrap tooling + SOPS Age key pairing (or curl the raw installer)
bash install.sh

# 2. Onboard a vCenter (writes SOPS-encrypted inventory under secure/)
bash scripts/vcenter-setup.sh

# 3. Author a VM config interactively (IPAM picks a free address)
bash scripts/create-vm-config.sh

# 4. Preview, then deploy exactly one VM
bash scripts/deploy-vm.sh <vcenter> <env> <vm-name> --plan
bash scripts/deploy-vm.sh <vcenter> <env> <vm-name>

# Day-2: reconcile drift / guarded teardown / free-IP lookup
bash scripts/deploy-sync.sh <vcenter> <env> [<vm-name>]
bash scripts/destroy.sh <vcenter> <env> <vm-name>     # typed confirmation
bash scripts/next_free_ip.sh <ipam-base>
```

Golden templates are built with `scripts/provision-template.sh` inside the
build VM (idempotent; ends with a verification checklist).

## Golden template summary (Ubuntu 24.04 Minimal)

- Manual install with LVM: `vg_os` volume group, `lv_root` for `/`, and
  **free extents left unallocated** for deploy-time `lvcreate`/`lvextend`.
- Remove Ubuntu Subiquity installer overrides that break guestinfo
  networking, then install one authoritative datasource config:

  ```bash
  rm -f /etc/cloud/cloud.cfg.d/99-installer.cfg \
        /etc/cloud/cloud.cfg.d/subiquity-disable-cloudinit-networking.cfg \
        /etc/cloud/cloud.cfg.d/50-curtin-networking.cfg \
        /etc/cloud/cloud.cfg.d/10_vmware_ds.cfg \
        /etc/cloud/cloud.cfg.d/99-vmware-guestinfo.cfg

  cat > /etc/cloud/cloud.cfg.d/99-vmware-datasource.cfg <<'EOF'
  datasource_list: [ VMware, None ]
  datasource:
    VMware:
      vmware_customization: false
      allow_raw_data: true
  network:
    config: enabled
  EOF
  ```

- Seal with `cloud-init clean --logs --seed --machine-id`, no SSH host
  keys, empty machine-id; on first clone boot, cloud-init generates
  `/etc/netplan/50-cloud-init.yaml` with the static IP from guestinfo.

## CLI (source-available) vs Commercial Enterprise WebUI

| | CLI (this repo) | Commercial WebUI |
|---|---|---|
| VM create/deploy/sync/destroy | ✅ scripts + Terraform | Guided UI over the same engine |
| Monitoring & trends | inventory scripts | ✅ live multi-vCenter dashboard |
| Identity & access | OS accounts | ✅ 121 granular permissions, custom roles, LDAP, instant revocation |
| Backup / disaster recovery | script-level | ✅ scheduled BDR + remote replication + hot restore |
| Alerts & notifications | logs | ✅ events ledger, bell push, SMTP delivery |
| Browser terminal & VM consoles | OS terminals | ✅ in-browser PTY + floating consoles |
| Licensing | none | Offline signed license, 15-day evaluation trial |

Commercial inquiries: see the contact terms in [`LICENSE`](LICENSE).
The WebUI is a separate commercial appliance and is **not** part of this
public repository.

## Platform support honesty

- **VMware vSphere 7.x/8.x — production-ready** (the primary platform).
- **ProxmoxVE — evolving/experimental:** inventory/setup scripts are
  present in `scripts/` for lab and evaluation use; treat support as
  best-effort until a production maturity announcement.

## Repository layout

```
install.sh                 host bootstrap
scripts/                   CLI automation (create/deploy/sync/destroy, inventory, setup)
terraform/                 root module + modules/vm (vSphere VM + cloud-init guestinfo)
deploy/                    example VM configs (per platform/env)
secure/                    SOPS-Age encrypted inventory (no plaintext secrets)
guides/                    operator guides
```

See also: [`REQUIREMENTS.md`](REQUIREMENTS.md) ·
[`AUTHORS.md`](AUTHORS.md) · [`LICENSE`](LICENSE) · [`SECURITY.md`](SECURITY.md)

## Security

Please see [`SECURITY.md`](SECURITY.md) for the reporting policy. Never
commit plaintext secrets, decrypted tfvars, or private keys — credentials
belong in SOPS-Age encrypted files under `secure/`.
