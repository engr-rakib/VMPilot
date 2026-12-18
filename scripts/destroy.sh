#!/usr/bin/env bash
# ============================================================
# VMPilot  (c) 2026 Rakibuzzaman (Engr. Rakib)
# Original author - do not remove this attribution.
# GitHub: https://github.com/engr-rakib
# Web:    https://engr-rakib.github.io/web
# ============================================================
set -euo pipefail

# ===========================================================================
# Script   : destroy.sh
# Path     : scripts/destroy.sh   (relative to project root)
# ---------------------------------------------------------------------------
# Purpose  : SAFE, explicit destroy of ONE VM. Nothing disappears by accident.
#
#            README §9 — safe destroy = remove from Terraform state, then
#            remove the VM in vCenter (govc). Both steps are done here, guarded:
#
#              W4  Terraform state rm      → the VM is orphaned (no plan/destroy)
#              W5  govc vm.destroy         → the VM is deleted in vCenter
#
#            Before any change the state file is backed up, and every
#            destructive action requires typing DESTROY (interactive) or
#            passing --yes (the web console shows its own typed confirm first).
#
# Usage
# ───────────────────────────────────────────────────────────────────────────
#   ./scripts/destroy.sh <vcenter> <env> <vm-name>            # interactive
#   ./scripts/destroy.sh <vcenter> <env> <vm-name> --yes      # non-interactive
#   ./scripts/destroy.sh <vcenter> <env> <vm-name> --plan     # dry-run preview
#   ./scripts/destroy.sh <vcenter> <env> <vm-name> --delete-config  # ALSO delete tfvars
#   ./scripts/destroy.sh <vcenter> <env> <vm-name> --no-clean      # keep creds
#
#   DEFAULT: only the VM is removed (vCenter + terraform state). The per-VM
#   config file is KEPT so the same VM can be redeployed from it; pass
#   --delete-config (or tick the box in the WebUI) to delete it too.
#
#   Example:
#     ./scripts/destroy.sh dc_pilot_192.0.2.10 dev web-02 --yes
# ===========================================================================

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
source "${SCRIPT_DIR}/lib/common.sh"
vmpilot_banner

VCENTER="${1:-}"
ENV="${2:-}"
VM_NAME="${3:-}"
MODE="apply"
ASSUME_YES=false
KEEP_CONFIG=true   # DEFAULT: keep the tfvars so the VM can be redeployed
KEEP_CREDS=false

if [ -z "$VCENTER" ] || [ -z "$ENV" ] || [ -z "$VM_NAME" ]; then
  echo "Usage: $0 <vcenter> <env> <vm-name> [--plan|--yes|--delete-config|--no-clean]"
  echo "  $0 dc_pilot_192.0.2.10 dev web-02 --yes"
  exit 1
fi
shift 3
for arg in "$@"; do
  case "$arg" in
    --plan)          MODE="plan" ;;
    --yes)           ASSUME_YES=true ;;
    --delete-config) KEEP_CONFIG=false ;;
    --no-clean)      KEEP_CREDS=true ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

TF_DIR="${ROOT_DIR}/terraform"
# Nested layout: secure/<srv>/<vc>/ + deploy/<srv>/<vc>/ (tolerant reads).
vdir_for() {
  local _r="${ROOT_DIR:-.}"; if [ -d "${_r}/$1/${2##*_}/$2" ]; then echo "$1/${2##*_}/$2"; else echo "$1/$2"; fi
}
# Platform routing: Proxmox/OpenShift destroy through their own Terraform roots.
source "${SCRIPT_DIR}/lib/platform.sh"
PLATFORM="$(platform_detect "$VCENTER")"
PLATFORM_ROOT="$(platform_root "$PLATFORM")"
TF_DIR="${ROOT_DIR}/${PLATFORM_ROOT}"
STATE_FILE="${TF_DIR}/terraform.${VCENTER}.${ENV}.tfstate"
case "$PLATFORM" in
  proxmox) PLATFORM_TARGETS=("proxmox_virtual_environment_vm[\"${VM_NAME}\"]") ;;
  openshift) PLATFORM_TARGETS=("module.vm[\"${VM_NAME}\"]") ;;
  *) PLATFORM_TARGETS=("module.vm[\"${VM_NAME}\"]") ;;
esac
info "Platform: ${PLATFORM} — root: ${PLATFORM_ROOT} — state: ${STATE_FILE#${ROOT_DIR}/}"
DECRYPT_SCRIPT="${SCRIPT_DIR}/sops-decrypt.sh"
PLATFORM_AUTO_TF="$(platform_auto_tfvars "$VCENTER" "$ENV" "$PLATFORM")"
cleanup() {
  if [ "${KEEP_CREDS:-false}" = false ] && [ -f "$DECRYPT_SCRIPT" ]; then
    bash "$DECRYPT_SCRIPT" "$VCENTER" "$ENV" --clean >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT
ENV_DIR="${ROOT_DIR}/$(vdir_for deploy "$VCENTER")/${ENV}"
# Runtime per-env state (markers — under .cache/state, not tfvars).
state_dir_for "$VCENTER" "$ENV" "$ENV_DIR"
# Per-VM pipeline log (same file deploy-vm.sh appends to — full history,
# under .cache/pipelines). Header is written after the existence check below
# (no litter for ghosts).
pipeline_log_for "$VCENTER" "$ENV" "$VM_NAME" "$ENV_DIR"
STATE_FILE="${TF_DIR}/terraform.${VCENTER}.${ENV}.tfstate"
CONFIG_FILE=""
for f in "${ENV_DIR}"/vm-${VM_NAME}_*.tfvars; do
  [ -f "$f" ] && CONFIG_FILE="$f"
done

if [ ! -f "$STATE_FILE" ]; then
  if [ "$MODE" = "plan" ]; then
    warn "No state file: ${STATE_FILE#${ROOT_DIR}/} — nothing to destroy."
    pstep destroy resolve skip "no-state"
    pstep destroy pipeline skip "no-state"
    exit 0
  fi
  die "State file not found: ${STATE_FILE#${ROOT_DIR}/}"
fi

# ─── Confirm the VM is actually tracked in state ──────────────────────────
if [ "$PLATFORM" = "vsphere" ]; then
  VM_RESOURCE='module.vm["'"${VM_NAME}"'"].vsphere_virtual_machine.this'
else
  if [ "$PLATFORM" = "proxmox" ]; then
    VM_RESOURCE="proxmox_virtual_environment_vm[\"${VM_NAME}\"]"
  else
    VM_RESOURCE="module.vm[\"${VM_NAME}\"]"
  fi
fi
TRACKED="$(terraform -chdir="$TF_DIR" state list -state="${STATE_FILE}" 2>/dev/null | grep -F "$VM_RESOURCE" || true)"
if [ -z "$TRACKED" ] && [ -z "$CONFIG_FILE" ]; then
  die "VM '${VM_NAME}' is not in state and has no config file — nothing to destroy."
fi
pipeline_log_header "destroy $VCENTER $ENV $VM_NAME"
# Full run output into the shared log (WebUI imports this slice for CLI runs).
pipeline_tee_on

echo ""
echo "=========================================================="
echo "  SAFE DESTROY — ${VM_NAME}"
echo "  vCenter : ${VCENTER}"
echo "  Env     : ${ENV}"
echo "  State   : terraform/$(basename "${STATE_FILE}")"
echo "  Config  : ${CONFIG_FILE:-<none>}"
echo "=========================================================="
if [ -n "$TRACKED" ]; then
  echo "  Tracked resources:"
  echo "$TRACKED" | sed 's/^/    /'
else
  echo "  (not in Terraform state — only vCenter removal applies)"
fi

# ─── Confirm / dry-run ────────────────────────────────────────────────────
if [ "$MODE" = "plan" ]; then
  echo ""
  if [ "$PLATFORM" != "vsphere" ]; then
    warn "DRY RUN — no changes made. Would destroy via ${PLATFORM_ROOT}:"
    echo "  - terraform apply -destroy with target_vms=[\"${VM_NAME}\"]"
    echo "  State: ${STATE_FILE#${ROOT_DIR}/}"
    [ -n "$CONFIG_FILE" ] && { [ "$KEEP_CONFIG" = false ] && echo "  Delete config: ${CONFIG_FILE#${ROOT_DIR}/}" || echo "  Keep config: ${CONFIG_FILE#${ROOT_DIR}/}"; }
    for _phase in resolve state-rm config-delete markers-clean; do pstep destroy "$_phase" skip "plan-mode"; done
    pstep destroy pipeline skip "plan-mode"
    exit 0
  fi
  warn "DRY RUN — no changes made. Would:"
  [ -n "$TRACKED" ] && { echo "  1. Backup state file"; echo "  2. Remove ${VM_RESOURCE#module.vm[\"]} from Terraform state"; }
  echo "  3. govc vm.destroy \"${VM_NAME}\" in vCenter"
  [ -n "$CONFIG_FILE" ] && [ "$KEEP_CONFIG" = false ] && echo "  4. Delete config file: ${CONFIG_FILE#${ROOT_DIR}/}"
  [ -n "$CONFIG_FILE" ] && [ "$KEEP_CONFIG" = true ] && echo "  4. Keep config file: ${CONFIG_FILE#${ROOT_DIR}/} (default — redeploy from it)"
  echo "  5. Clear stale hardening marker: .cache/state/.hardening-${VM_NAME}.failed"
  echo ""
  for _phase in state-backup resolve vcenter-destroy state-rm config-delete markers-clean; do
    pstep destroy "$_phase" skip "plan-mode"
  done
  pstep destroy pipeline skip "plan-mode"
  exit 0
fi

if [ "$ASSUME_YES" = false ]; then
  echo ""
  echo -e "${RED}${BOLD}  This is DESTRUCTIVE — the VM will be REMOVED from vCenter.${NC}"
  read -rp "$(echo -e "${YELLOW}Type DESTROY to confirm: ${NC}")" ack
  if [ "$ack" != "DESTROY" ]; then
    info "Cancelled."
    for _phase in state-backup resolve vcenter-destroy state-rm config-delete markers-clean; do
      pstep destroy "$_phase" skip "cancelled"
    done
    pstep destroy pipeline skip "cancelled"
    exit 0
  fi
  if [ -n "$CONFIG_FILE" ]; then
    # Default answer is NO: the config file survives so the same VM can be
    # redeployed from it. Type y to delete it as part of the destroy.
    if read -rp "$(echo -e "${YELLOW}Also delete the config file ${CONFIG_FILE##*/}? ${NC}(y/N): ")"; then
      if [[ "${delcfg:-}" =~ ^[Yy] ]]; then KEEP_CONFIG=false; fi
    fi
  fi
fi

# ─── Platform branch: Proxmox/OpenShift destroy through Terraform ────────
if [ "$PLATFORM" != "vsphere" ]; then
  if [ "$MODE" = "plan" ]; then
    echo ""
    warn "DRY RUN — no changes made. Would destroy via ${PLATFORM_ROOT}:"
    echo "  - terraform apply -destroy with target_vms=[\"${VM_NAME}\"]"
    echo "  State: ${STATE_FILE#${ROOT_DIR}/}"
    [ -n "$CONFIG_FILE" ] && { [ "$KEEP_CONFIG" = false ] && echo "  Delete config: ${CONFIG_FILE#${ROOT_DIR}/}" || echo "  Keep config: ${CONFIG_FILE#${ROOT_DIR}/}"; }
    for _phase in resolve state-rm config-delete markers-clean; do pstep destroy "$_phase" skip "plan-mode"; done
    pstep destroy pipeline skip "plan-mode"
    exit 0
  fi

  if [ -f "$DECRYPT_SCRIPT" ]; then
      bash "$DECRYPT_SCRIPT" "$VCENTER" "$ENV" >/dev/null || {
        error "Credential decryption failed — state + config KEPT."
        pstep destroy resolve fail "credential-decryption-failed"
        pstep destroy pipeline fail "credential-decryption-failed"
        exit 1
      }
    fi

    _tf_var_args=()
    if [ -n "${PLATFORM_AUTO_TF:-}" ] && [ -f "$PLATFORM_AUTO_TF" ]; then
      _auto_rel="$(realpath --relative-to="$TF_DIR" "$PLATFORM_AUTO_TF" 2>/dev/null || printf '%s' "${PLATFORM_AUTO_TF#${ROOT_DIR}/}")"
      _tf_var_args+=( -var-file="$_auto_rel" )
    fi
    # Scope to this VM through the root's target_vms filter (no -target).
    _tf_var_args+=( -var="target_vms=[\"${VM_NAME}\"]" )

    if [ -n "${PLATFORM_TARGETS:-}" ]; then
      pstep destroy state-backup done "terraform-destroy"
      ok "Destroying ${PLATFORM} VM via ${PLATFORM_ROOT}..."
      if terraform -chdir="$TF_DIR" apply -destroy -auto-approve -input=false \
        -state="$STATE_FILE" "${_tf_var_args[@]}" 2>&1 | tee "/tmp/vmpilot-destroy-${PLATFORM}.log"; then
      ok "Terraform destroy complete: ${VM_NAME}"
      pstep destroy vcenter-destroy done "terraform"
    else
      error "Terraform destroy failed — state + config KEPT. See /tmp/vmpilot-destroy-${PLATFORM}.log"
      pstep destroy vcenter-destroy fail "terraform-destroy-failed"
      pstep destroy pipeline fail "terraform-destroy-failed"
      exit 1
    fi
  else
    warn "No ${PLATFORM} resources found in ${STATE_FILE#${ROOT_DIR}/} — nothing to destroy."
    pstep destroy vcenter-destroy skip "not-in-state"
  fi

  if [ "$KEEP_CONFIG" = false ] && [ -n "$CONFIG_FILE" ]; then
    rm -f "$CONFIG_FILE"
    ok "Config file removed: ${CONFIG_FILE#${ROOT_DIR}/}"
  else
    [ -n "$CONFIG_FILE" ] && ok "Config kept: ${CONFIG_FILE#${ROOT_DIR}/}"
  fi
  rm -f "${STATE_DIR}/.hardening-${VM_NAME}.failed" "${ENV_DIR}/.hardening-${VM_NAME}.failed" 2>/dev/null || true
  pstep destroy state-rm done "terraform"
  pstep destroy config-delete skip "kept-or-deleted"
  pstep destroy markers-clean done
  pstep destroy pipeline done
  exit 0
fi

# ─── Step 0: backup the state file ────────────────────────────────────────
if [ -n "$TRACKED" ]; then
  pstep destroy state-backup start
  BACKUP_DIR="${ROOT_DIR}/backups"
  mkdir -p "$BACKUP_DIR"
  STAMP="$(date +%Y%m%d-%H%M%S)"
  STATE_BACKUP="${BACKUP_DIR}/pre-destroy-${VCENTER}-${ENV}-${VM_NAME}-${STAMP}.tfstate"
  cp "$STATE_FILE" "$STATE_BACKUP"
  ok "State backed up: $(basename "${STATE_BACKUP}")"
  pstep destroy state-backup done
else
  pstep destroy state-backup skip "not-in-state"
fi

# ─── Step 1: destroy the VM in vCenter via govc FIRST ─────────────────────
# State-rm comes AFTER verify-gone: if govc fails, the state entry (and the
# backup) still describe reality — no orphaned live VM. Never delete
# state-adjacent files while the VM may still exist.
DECRYPT_SCRIPT="${SCRIPT_DIR}/sops-decrypt.sh"
if [ ! -f "$DECRYPT_SCRIPT" ]; then
  error "Missing: ${DECRYPT_SCRIPT}"
  for _phase in resolve vcenter-destroy state-rm config-delete markers-clean; do
    pstep destroy "$_phase" skip "decrypt-script-missing"
  done
  pstep destroy pipeline fail "decrypt-script-missing"
  exit 1
fi

cleanup() {
  if [ "$KEEP_CREDS" = false ]; then
    bash "$DECRYPT_SCRIPT" "$VCENTER" "$ENV" --clean >/dev/null 2>&1 || true
  fi
}
trap 'cleanup' EXIT

if ! bash "$DECRYPT_SCRIPT" "$VCENTER" "$ENV" >/dev/null; then
  error "Credential decryption failed — state + config KEPT."
  pstep destroy resolve skip "credential-decryption-failed"
  pstep destroy vcenter-destroy skip "credential-decryption-failed"
  pstep destroy state-rm skip "credential-decryption-failed"
  pstep destroy config-delete skip "credential-decryption-failed"
  pstep destroy markers-clean skip "credential-decryption-failed"
  pstep destroy pipeline fail "credential-decryption-failed"
  exit 1
fi

CRED_FILE="${TF_DIR}/credentials.auto.tfvars"
if [ -f "$CRED_FILE" ]; then
  GOVC_URL="$(sed -n 's/^vsphere_server[[:space:]]*=[[:space:]]*"\(.*\)".*/\1/p' "$CRED_FILE" | head -n1)"
  GOVC_USERNAME="$(sed -n 's/^vsphere_user[[:space:]]*=[[:space:]]*"\(.*\)".*/\1/p' "$CRED_FILE" | head -n1)"
  GOVC_PASSWORD="$(sed -n 's/^vsphere_password[[:space:]]*=[[:space:]]*"\(.*\)".*/\1/p' "$CRED_FILE" | head -n1)"
else
  warn "No decrypted credentials — check secure/<server>/<vcenter>/credentials.tfvars (or the platform store)"
fi

if [ -n "${GOVC_URL:-}" ] && [ -n "${GOVC_USERNAME:-}" ] && [ -n "${GOVC_PASSWORD:-}" ]; then
  pstep destroy vcenter-destroy start
  info "Destroying VM in vCenter: ${VM_NAME}"
  export GOVC_URL GOVC_USERNAME GOVC_PASSWORD GOVC_INSECURE=1 TERM=dumb
  # Multi-DC vCenters need an explicit datacenter scope (else govc refuses
  # with "please specify a datacenter"). Read it from the VM config file.
  if [ -n "${CONFIG_FILE:-}" ] && [ -f "$CONFIG_FILE" ]; then
    export GOVC_DATACENTER="$(grep -oE '^datacenter[[:space:]]*=[[:space:]]*"[^"]+"' "$CONFIG_FILE" | head -1 | sed -E 's/.*"(.*)".*/\1/')"
  fi
  # Resolve the bare name to ONE inventory path — never act on an ambiguous
  # name (same-name VM in another folder/DC). 0 or 2+ matches = abort.
  pstep destroy resolve start "locating unique vCenter VM"
  _MATCHES="$(govc find / -type m -name "${VM_NAME}" 2>/dev/null || true)"
  _N="$(echo "$_MATCHES" | grep -c . || true)"
  if [ "$_N" -gt 1 ]; then
    error "Refusing destroy: name '${VM_NAME}' matches ${_N} VMs vCenter-wide (need 0 or 1). Matches:$(echo "$_MATCHES" | sed 's/^/\n  /')"
    pstep destroy resolve fail "ambiguous-name"
    pstep destroy vcenter-destroy fail "ambiguous-name"
    unset GOVC_PASSWORD GOVC_URL GOVC_USERNAME GOVC_DATACENTER
    exit 1
  fi
  if [ "$_N" = "0" ]; then
    # Already gone from vCenter (stale state or never deployed): nothing to
    # destroy — continue to state-rm + config handling below.
    warn "VM '${VM_NAME}' not found in vCenter — treating as already gone."
    pstep destroy resolve done "already-gone"
    pstep destroy vcenter-destroy skip "already-gone"
    unset GOVC_PASSWORD GOVC_URL GOVC_USERNAME GOVC_DATACENTER
  else
  _VMPATH="$(echo "$_MATCHES" | head -n1)"
  pstep destroy resolve done "${_VMPATH##*/vm/}"
  info "Target (fingerprint):"
  govc vm.info -e "$_VMPATH" 2>/dev/null | grep -E "(Name|Power state|IP address|Host|Memory|CPU):" | sed 's/^/    /' || true
  if govc vm.destroy "$_VMPATH" 2>/dev/null; then
    ok "VM destroyed: ${VM_NAME}"
  else
    warn "govc vm.destroy reported a problem — verifying whether ${VM_NAME} is really gone…"
  fi
  # Never delete state-adjacent files while the VM still exists: verify gone.
  if govc find / -type m -name "${VM_NAME}" 2>/dev/null | grep -q .; then
    error "VM '${VM_NAME}' STILL EXISTS in vCenter — destroy failed. State + config KEPT. Fix vCenter first, then re-run."
    pstep destroy vcenter-destroy fail "still-exists"
    unset GOVC_PASSWORD GOVC_URL GOVC_USERNAME GOVC_DATACENTER
    exit 1
  fi
  ok "Verified gone from vCenter: ${VM_NAME}"
  pstep destroy vcenter-destroy done
  unset GOVC_PASSWORD GOVC_URL GOVC_USERNAME GOVC_DATACENTER
  fi
else
  # No credentials = cannot verify anything: ABORT before touching state or
  # config (previously the script deleted the config while the VM still ran).
  error "Cannot destroy without credentials — state + config KEPT. Decrypt creds and re-run."
  pstep destroy resolve skip "no-creds"
  pstep destroy vcenter-destroy skip "no-creds"
  pstep destroy state-rm skip "no-creds"
  pstep destroy config-delete skip "no-creds"
  pstep destroy markers-clean skip "no-creds"
  pstep destroy pipeline fail "no-creds-abort"
  exit 1
fi

# ─── Step 2: remove from Terraform state (VM is verifiably gone) ───────────
if [ -n "$TRACKED" ]; then
  ok "Removing from Terraform state: module.vm[\"${VM_NAME}\"]"
  pstep destroy state-rm start
  terraform -chdir="$TF_DIR" state rm -state="${STATE_FILE}" \
    "${VM_RESOURCE}" ${IPAM_RESOURCE:-} >/dev/null 2>&1 || \
    terraform -chdir="$TF_DIR" state rm -state="${STATE_FILE}" "${VM_RESOURCE}" >/dev/null

  # Prune any stale destroyed VM entries from root outputs in state file
  if [ -f "${TF_DIR}/${STATE_FILE}" ] && command -v python3 >/dev/null 2>&1; then
    python3 -c "
import json, sys
sf = sys.argv[1]
try:
    with open(sf, 'r') as f:
        st = json.load(f)
    active = set(r['module'].split('\"')[1] for r in st.get('resources', []) if r.get('module', '').startswith('module.vm'))
    outs = st.get('outputs', {})
    mod = False
    for k in ['vms', 'vm_ip_addresses', 'cloud_init_status', 'disk_sizes']:
        if k in outs and isinstance(outs[k].get('value'), dict):
            for dead in list(outs[k]['value'].keys()):
                if dead not in active:
                    del outs[k]['value'][dead]
                    mod = True
    if 'vm_names' in outs and isinstance(outs['vm_names'].get('value'), list):
        orig = outs['vm_names']['value']
        filt = [n for n in orig if n in active]
        if len(filt) != len(orig):
            outs['vm_names']['value'] = filt
            # Keep tuple type length == value length. Pruning only the value
            # (old behavior) left a longer tuple type behind and corrupted
            # the state — next plan panicked in go-cty unmarshalTuple
            # (serial 717). List-typed outputs need no adjustment.
            _t = outs['vm_names'].get('type')
            if isinstance(_t, list) and _t and _t[0] == 'tuple':
                _elem = _t[1][0] if len(_t) > 1 and isinstance(_t[1], list) and _t[1] else "string"
                outs['vm_names']['type'] = ["tuple", [_elem] * len(filt)]
            mod = True
    if mod:
        with open(sf, 'w') as f:
            json.dump(st, f, indent=2)
except Exception:
    pass
" "${TF_DIR}/${STATE_FILE}" 2>/dev/null || true
  fi

  ok "Removed from state."
  pstep destroy state-rm done
else
  pstep destroy state-rm skip "not-in-state"
fi

# ─── Step 3: remove the per-VM config file (unless kept) ──────────────────
if [ -n "$CONFIG_FILE" ] && [ "$KEEP_CONFIG" = false ]; then
  pstep destroy config-delete start
  rm -f "$CONFIG_FILE"
  ok "Config file removed: ${CONFIG_FILE#${ROOT_DIR}/}"
  pstep destroy config-delete done
elif [ -n "$CONFIG_FILE" ]; then
  ok "Config kept: ${CONFIG_FILE#${ROOT_DIR}/} — redeploy this VM straight from it."
  pstep destroy config-delete skip "kept"
else
  pstep destroy config-delete skip "no-config"
fi

# ─── Step 3b: dependent marker files ─────────────────────────────────────
# Config KEPT (default): only the stale hardening-failure marker goes — it would
# flag the next deploy of a VM that no longer exists. `.last-ip-<vm>` (IP memory)
# and pipeline history survive on purpose so the VM can be
# redeployed from the kept config (both under .cache/, not tfvars).
# Config DELETED (--delete-config): everything per-VM goes with it.
# Other VMs' files are never touched; `rm -f` no-ops when already absent.
_dep_removed=0
pstep destroy markers-clean start
if [ "$KEEP_CONFIG" = false ]; then
  _dep_list="${STATE_DIR}/.last-ip-${VM_NAME} ${ENV_DIR}/.last-ip-${VM_NAME} ${STATE_DIR}/.hardening-${VM_NAME}.failed ${ENV_DIR}/.hardening-${VM_NAME}.failed ${PIPELINE_LOG}"
else
  _dep_list="${STATE_DIR}/.hardening-${VM_NAME}.failed ${ENV_DIR}/.hardening-${VM_NAME}.failed"
fi
for _dep in $_dep_list; do
  if [ -f "$_dep" ]; then
    rm -f "$_dep"
    ok "Marker removed: ${_dep#${ROOT_DIR}/}"
    _dep_removed=$((_dep_removed + 1))
  fi
done
pstep destroy markers-clean "$([ "$_dep_removed" -gt 0 ] && echo done || echo skip)" "${_dep_removed} marker file(s)"

echo ""
echo "=========================================================="
ok "Destroy complete: ${VM_NAME}"
pstep destroy pipeline done
echo "  (restore from a pre-destroy state file under backups/ if needed)"
echo "=========================================================="

if $KEEP_CREDS; then
  trap - EXIT
  warn "Decrypted credentials kept: ${TF_DIR}/*.auto.tfvars"
  echo "  Run cleanup: ./scripts/sops-decrypt.sh ${VCENTER} ${ENV} --clean"
fi