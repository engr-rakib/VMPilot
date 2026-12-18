#!/usr/bin/env bash
# ============================================================
# VMPilot  (c) 2026 Rakibuzzaman (Engr. Rakib)
# Original author - do not remove this attribution.
# GitHub: https://github.com/engr-rakib
# Web:    https://engr-rakib.github.io/web
# ============================================================
set -euo pipefail

# ===========================================================================
# Script   : deploy-vm.sh
# Path     : scripts/deploy-vm.sh   (relative to project root)
# ---------------------------------------------------------------------------
# Purpose  : Deploy / redeploy ONE VM, leaving all other VMs in the same
#            state completely untouched.
#
# Usage
# ───────────────────────────────────────────────────────────────────────────
#   ./scripts/deploy-vm.sh <vcenter> <env> <vm-name>          # apply (auto-approve)
#   ./scripts/deploy-vm.sh <vcenter> <env> <vm-name> --plan   # plan only
#   ./scripts/deploy-vm.sh <vcenter> <env> <vm-name> --no-sync  # skip policy re-sync
#   ./scripts/deploy-vm.sh <vcenter> <env> <vm-name> --no-lan   # leave NICs disconnected
#   ./scripts/deploy-vm.sh <vcenter> <env> <vm-name> --lan-up   # connect NICs + wait IP only
#   ./scripts/deploy-vm.sh <vcenter> <env> <vm-name> --no-clean  # keep decrypted .auto.tfvars
#   ./scripts/deploy-vm.sh <vcenter> <env> <vm-name> --pipeline # show this VM's pipeline history
#
# Exit codes: 0 = deployed + LAN + hardening OK · 1 = error · 3 = VM deployed
# but HARDENING FAILED (marker .cache/state/<vc>/<env>/.hardening-<vm>.failed;
# retry with --lan-up; deploy-sync R2 never skips marked VMs).
# 124 = terraform apply timed out (30 min, hung vSphere task).
#   Example:
#     ./scripts/deploy-vm.sh dc_pilot_192.0.2.10 dev web-02
#
#   Policy re-sync (default ON): before deploying, the target config is compared
#   against secure/<server>/<vcenter>/vcenter.tfvars + secure/<server>/<vcenter>/<env>/vcenter.tfvars.
#   If a key set in those files differs from the per-VM file, the policy value
#   is applied (VM-owned keys — hostname/ip/cpu/ram/disks/partitions/ssh — are
#   never touched). --plan previews the drift; --no-sync deploys the file as-is.
#
#   How it works:
#     1. Finds deploy/<server>/<vcenter>/<env>/vm-<name>_<ip>.tfvars for the requested VM.
#        (filename shows hostname + IP at a glance)
#     2. Assembles a temporary combined config (top-level vars from this
#        VM's file + the vm_configs entry of EVERY per-VM file in THIS env).
#        Each vCenter+env combo has its OWN state
#        (terraform/terraform.<vcenter>.<env>.tfstate), so other envs —
#        possibly on a different vCenter — are never merged in and a VM is
#        never seen as "missing from config".
#     3. Decrypts credentials → terraform/*.auto.tfvars
#     4. Runs: terraform apply -var-file=<combined> -target='module.vm["<name>"]'
#     5. Cleans up decrypted files + the temp combined config (unless --no-clean)
#
#   The -target flag limits the operation to exactly one VM. Because every
#   VM is still present in the combined config, no other VM is destroyed.
#
#   IPAM: the per-VM file is the source of truth for the IP. No separate
#   .<vm>_ip persist file is used — next_free_ip.sh reads the per-VM files
#   directly to know which IPs are already in use.
# ===========================================================================

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
source "${SCRIPT_DIR}/lib/common.sh"
vmpilot_banner

VCENTER="${1:-}"
ENV="${2:-}"
VM_NAME="${3:-}"
MODE="apply"
KEEP_CREDS=false

if [ -z "$VCENTER" ] || [ -z "$ENV" ] || [ -z "$VM_NAME" ]; then
  echo "Usage: $0 <vcenter> <env> <vm-name> [--plan|--no-clean|--no-sync|--no-lan|--lan-up]"
  echo "  $0 dc_pilot_192.0.2.10 dev web-02"
  exit 1
fi
shift 3
RESYNC="auto"   # auto (apply policy on drift) | plan (preview) | off
LANUP_ONLY=false  # --lan-up: skip terraform, just connect NICs + wait IP
NO_LAN=false      # --no-lan: deploy but leave NICs disconnected (LAN up later)
SHOW_PIPE=false   # --pipeline: print this VM's pipeline log and exit
for arg in "$@"; do
  case "$arg" in
    --plan)       MODE="plan"; RESYNC="plan" ;;
    --no-clean)   KEEP_CREDS=true ;;
    --no-sync)    RESYNC="off" ;;
    --lan-up)     LANUP_ONLY=true ;;
    --no-lan)     NO_LAN=true ;;
    --pipeline)   SHOW_PIPE=true ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

TF_DIR="${ROOT_DIR}/terraform"
# Nested layout: secure/<srv>/<vc>/ + deploy/<srv>/<vc>/ (tolerant reads).
vdir_for() {
  local _r="${ROOT_DIR:-.}"; if [ -d "${_r}/$1/${2##*_}/$2" ]; then echo "$1/${2##*_}/$2"; else echo "$1/$2"; fi
}
# Platform routing: Proxmox/OpenShift use their own isolated Terraform roots
# and state files. vSphere keeps the existing terraform/ root + state names.
# shellcheck source=scripts/lib/platform.sh
source "${SCRIPT_DIR}/lib/platform.sh"
PLATFORM="$(platform_detect "$VCENTER")"
PLATFORM_ROOT="$(platform_root "$PLATFORM")"
TF_DIR="${ROOT_DIR}/${PLATFORM_ROOT}"
PLATFORM_AUTO_TF="$(platform_auto_tfvars "$VCENTER" "$ENV" "$PLATFORM")"
STATE_FILE="${TF_DIR}/terraform.${VCENTER}.${ENV}.tfstate"
info "Platform: ${PLATFORM} — root: ${PLATFORM_ROOT} — state: ${STATE_FILE#${ROOT_DIR}/}"
ENV_DIR="${ROOT_DIR}/$(vdir_for deploy "$VCENTER")/${ENV}"
# Per-VM pipeline log: EVERY STEP marker of EVERY run appends here (host-side
# lifecycle history, under .cache/pipelines — not next to the tfvars).
# CLI: --pipeline prints it; UI parses the same lines.
pipeline_log_for "$VCENTER" "$ENV" "$VM_NAME" "$ENV_DIR"
# Runtime per-env state (markers, IP memory — under .cache/state, not tfvars).
state_dir_for "$VCENTER" "$ENV" "$ENV_DIR"
if [ "$SHOW_PIPE" = true ]; then
  if [ -f "$PIPELINE_LOG" ]; then
    grep -a ":: STEP" "$PIPELINE_LOG" | tail -60
  elif [ -f "${ENV_DIR}/.pipeline-${VM_NAME}.log" ]; then
    grep -a ":: STEP" "${ENV_DIR}/.pipeline-${VM_NAME}.log" | tail -60
  else
    echo "no pipeline history yet for ${VM_NAME} (runs here after the first deploy)"
  fi
  exit 0
fi
CONFIG_FILE=""
for f in "${ENV_DIR}"/vm-${VM_NAME}_*.tfvars; do
  [ -f "$f" ] && CONFIG_FILE="$f"
done

if [ -z "$CONFIG_FILE" ]; then
  error "No config file found for '${VM_NAME}' in $(vdir_for deploy "$VCENTER")/${ENV}/"
  echo "  Expected: $(vdir_for deploy "$VCENTER")/${ENV}/vm-${VM_NAME}_<ip>.tfvars"
  echo "  Generate one with: ./scripts/create-vm-config.sh ${VCENTER} ${ENV} ${VM_NAME}"
  exit 1
fi
pipeline_log_header "deploy-vm $VCENTER $ENV $VM_NAME"
# Full run output into the shared log (WebUI imports this slice for CLI runs).
pipeline_tee_on

info "VM config: ${CONFIG_FILE}"

# ─── Auto-normalize vm_configs key to match the VM name ──────────────────
# The for_each map KEY inside vm_configs must equal the VM name, because the
# -target flag uses module.vm["<name>"]. When a config is copied and only the
# hostname changed, the key still points at the old VM → Terraform reports
# "No changes". Detect the mismatch and fix key + annotation + hostname here.
CONFIG_KEY="$(grep -E '^[[:space:]]+[a-zA-Z0-9_-]+[[:space:]]*=[[:space:]]*\{' "$CONFIG_FILE" | head -n1 | sed -E 's/^[[:space:]]*([a-zA-Z0-9_-]+).*/\1/')"

if [ -n "$CONFIG_KEY" ] && [ "$CONFIG_KEY" != "$VM_NAME" ]; then
  warn "Config key is '${CONFIG_KEY}' but VM name is '${VM_NAME}' — auto-fixing key + annotation + hostname"
  sed -i \
    -e "s/^\([[:space:]]*\)${CONFIG_KEY}\([[:space:]]*=[[:space:]]*{\)/\1${VM_NAME}\2/" \
    -e "s/^\([[:space:]]*\)annotation[[:space:]]*=[[:space:]]*\"[^\"]*\"/\1annotation = \"${VM_NAME} Server\"/" \
    -e "s/^\([[:space:]]*hostname[[:space:]]*=[[:space:]]*\"\)[^\"]*/\1${VM_NAME}/" \
    "$CONFIG_FILE"
  info "Auto-fixed: vm_configs key '${CONFIG_KEY}' → '${VM_NAME}' in $(basename "$CONFIG_FILE")"
fi

# ─── Deploy-time policy re-sync ───────────────────────────────────────────
# Single source of truth for placement decisions:
#   secure/<srv>/<vc>/vcenter.tfvars       (top-level policy)
#   secure/<srv>/<vc>/<env>/vcenter.tfvars (per-env override — WINS)
# At deploy time we re-apply current policy onto the per-VM file so a change
# to the common file propagates to existing VMs automatically (no per-VM edit).
# VM-owned keys (hostname/ip/cpu/ram/disks/partitions/ssh/annotation + the
# filename) are NEVER touched. Keys the policy files don't set are left alone.
POLICY_VAL=""; declare -A POLICY_DATA=()
# POLICY = ONLY the per-env file (secure/<srv>/<vc>/<env>/vcenter.tfvars). The
# top-level secure/<srv>/<vc>/vcenter.tfvars is INVENTORY (defaults + network_subnets
# the create-wizard reads); it is NOT policy and is never force-applied here.
# Per-env policy is applied to every VM config in deploy/<srv>/<vc>/<env>.
load_policy_files() {
  local _e="${ROOT_DIR}/$(vdir_for secure "$VCENTER")/${ENV}/vcenter.tfvars"
  [ -f "$_e" ] && read_policy_file "$_e"
}
read_policy_file() {
  local f="$1" _k _v _line
  set +e
  # scalar string/number keys
  while IFS= read -r _line; do
    _k="$(sed -E 's/^[[:space:]]*([a-z_]+)[[:space:]]*=.*/\1/' <<< "$_line")"
    _v="$(sed -E 's/^[[:space:]]*[a-z_]+[[:space:]]*=[[:space:]]*"?([^"]*)"?[[:space:]]*$/\1/' <<< "$_line")"
    [ -n "$_k" ] && [ -n "$_v" ] && POLICY_DATA["$_k"]="$_v"
  done < <(grep -E '^(datacenter|cluster|resource_pool|datastore|network|template|host|domain|gateway|netmask|ipam_base_ip)[[:space:]]*=' "$f")
  # list keys → only a SINGLE-element list is a force/pin (e.g. one network, one
  # datastore). Multiple values = interactive menu restriction → leave unset so
  # the VM snapshot keeps its value (no guessing which one to apply).
  for _k in clusters templates datastores networks resource_pools dns_servers; do
    _v="$(grep -E "^${_k}[[:space:]]*=" "$f" | head -1 | sed -E 's/.*\[(.*)\].*/\1/' | tr ',' '\n' | sed -E 's/^[[:space:]]*"//; s/"[[:space:]]*$//' | grep -v '^[[:space:]]*$')"
    _cnt=$(printf '%s\n' "$_v" | grep -c . || true)
    [ "$_cnt" -eq 1 ] && POLICY_DATA["$_k"]="$_v"
  done
  set -e -o pipefail
}

policy_get() {  # policy_get media_key → value or ""
  local media="$1" scalar
  case "$media" in
    cluster)       scalar="${POLICY_DATA[cluster]:-}" ; [ -n "$scalar" ] && { echo "$scalar"; return; }; echo "${POLICY_DATA[clusters]:-}" ;;
    template)      scalar="${POLICY_DATA[template]:-}"; [ -n "$scalar" ] && { echo "$scalar"; return; }; echo "${POLICY_DATA[templates]:-}" ;;
    datastore)     scalar="${POLICY_DATA[datastore]:-}"; [ -n "$scalar" ] && { echo "$scalar"; return; }; echo "${POLICY_DATA[datastores]:-}" ;;
    network)       scalar="${POLICY_DATA[network]:-}"  ; [ -n "$scalar" ] && { echo "$scalar"; return; }; echo "${POLICY_DATA[networks]:-}" ;;
    resource_pool) scalar="${POLICY_DATA[resource_pool]:-}"; [ -n "$scalar" ] && { echo "$scalar"; return; }; echo "${POLICY_DATA[resource_pools]:-}" ;;
    dns)           echo "${POLICY_DATA[dns_servers]:-}" ;;
    *)             echo "${POLICY_DATA[${media}]:-}" ;;
  esac
}

# Keys declared in the POLICY file's network_subnets map (port-group names AND
# host names). When a VM sits on such a network, its gateway/netmask/dns come
# from THAT per-network entry — the top-level vcenter.tfvars gateway is only a
# vCenter-wide DEFAULT and must NOT be force-applied onto it.
POLICY_SUBNET_KEYS=""
load_policy_subnet_keys() {
  local _e="${ROOT_DIR}/$(vdir_for secure "$VCENTER")/${ENV}/vcenter.tfvars"
  POLICY_SUBNET_KEYS=""
  [ -f "$_e" ] || return 0
  while IFS= read -r _line; do
    [[ "$_line" =~ ^[[:space:]]*# ]] && continue
    _k=$(grep -oE '^[[:space:]]*"[^"]+"[[:space:]]*=' <<< "$_line" | head -1 | sed -E 's/^[[:space:]]*"([^"]+)".*/\1/')
    [ -n "$_k" ] && POLICY_SUBNET_KEYS+=" $_k "
  done < <(sed -n '/^network_subnets[[:space:]]*=/,/^}/p' "$_e")
}

# True when the VM's chosen network OR pinned host is a network_subnets key.
cfg_on_policy_subnet() {
  local net host
  net="$(cfg_topval network)"
  host="$(cfg_innerval host)"
  { [ -n "$net" ] && case " $POLICY_SUBNET_KEYS " in *" $net "*) return 0 ;; esac; } 2>/dev/null
  { [ -n "$host" ] && case " $POLICY_SUBNET_KEYS " in *" $host "*) return 0 ;; esac; } 2>/dev/null
  return 1
}

# Read a top-level scalar from the config file (before vm_configs block).
cfg_topval() {
  local med="$1"
  sed -n '1,/^vm_configs[[:space:]]*=/{/^'"${med}"'[[:space:]]*=/p}' "$CONFIG_FILE" \
    | sed -E 's/^[[:space:]]*[a-z_]+[[:space:]]*=[[:space:]]*"?([^"#]*)"?.*/\1/' | tr -d ' '
}
# Read a key from inside the vm_configs.<name> block.
cfg_innerval() {
  local med="$1"
  awk -v med="$med" -v name="$VM_NAME" '
    $0 ~ "^[[:space:]]*" name "[[:space:]]*=[[:space:]]*\\{" { inblk=1 }
    inblk && $0 ~ "^[[:space:]]*" med "[[:space:]]*=" {
      sub(/^[[:space:]]*[a-z_]+[[:space:]]*=[[:space:]]*/, "");
      gsub(/"/, ""); gsub(/[[:space:]#].*/, "");
      print; exit
    }
    inblk && /^[[:space:]]*\}/ { exit }
  ' "$CONFIG_FILE"
}
# Does the key line exist inside the VM block at all (even if value is empty)?
cfg_innerval_key_exists() {
  local med="$1"
  awk -v med="$med" -v name="$VM_NAME" '
    $0 ~ "^[[:space:]]*" name "[[:space:]]*=[[:space:]]*\\{" { inblk=1 }
    inblk && $0 ~ "^[[:space:]]*" med "[[:space:]]*=" { found=1; exit }
    inblk && /^[[:space:]]*\}/ { exit }
    END { exit (found ? 0 : 1) }
  ' "$CONFIG_FILE"
}

apply_policy_resync() {
  load_policy_files
  [ "${#POLICY_DATA[@]}" -eq 0 ] && return 0

  local -a CHANGES=()
  local -A NEWVAL=()
  local med pol cur
  # top-level placement keys
  for med in datacenter cluster datastore network template resource_pool; do
    pol="$(policy_get "$med")"
    [ -n "$pol" ] || continue
    cur="$(cfg_topval "$med")"
    if [ -n "$cur" ] && [ "$cur" != "$pol" ]; then
      NEWVAL["top:$med"]="$pol"; CHANGES+=("$med: $cur → $pol")
    fi
  done
  # ipam_base_ip top-level
  pol="$(policy_get ipam_base_ip)"; [ -n "$pol" ] || pol="${POLICY_DATA[ipam_base_ip]:-}"
  if [ -n "$pol" ]; then
    cur="$(cfg_topval ipam_base_ip)"
    [ -n "$cur" ] && [ "$cur" != "$pol" ] \
      && { NEWVAL["top:ipam_base_ip"]="$pol"; CHANGES+=("ipam_base_ip: $cur → $pol"); }
  fi
  # VM-block policy keys
  # gateway/netmask/dns are per-network values — if the VM sits on a
  # network_subnets network (port-group or host key), its gateway/netmask/dns
  # are NOT overridden by the top-level vCenter-wide default.
  load_policy_subnet_keys
  if cfg_on_policy_subnet; then
    local _nonet=true
  else
    local _nonet=false
  fi
  for med in host domain; do
    pol="$(policy_get "$med")"; [ -n "$pol" ] || continue
    if cfg_innerval_key_exists "$med"; then
      cur="$(cfg_innerval "$med")"
      [ "$cur" != "$pol" ] && { NEWVAL["in:$med"]="$pol"; CHANGES+=("${med}: ${cur:-<empty>} → $pol"); }
    fi
  done
  if [ "$_nonet" = true ]; then
    for med in gateway netmask; do
      pol="$(policy_get "$med")"; [ -n "$pol" ] || continue
      if cfg_innerval_key_exists "$med"; then
        cur="$(cfg_innerval "$med")"
        [ "$cur" != "$pol" ] && { NEWVAL["in:$med"]="$pol"; CHANGES+=("${med}: ${cur:-<empty>} → $pol"); }
      fi
    done
  fi
  # dns_servers (list form inside the VM block)
  pol="$(policy_get dns)"; [ -n "$pol" ] || pol="${POLICY_DATA[dns_servers]:-}"
  if [ "$_nonet" = true ] && [ -n "$pol" ] && cfg_innerval_key_exists dns_servers; then
    cur="$(cfg_innerval dns_servers)"
    if [ "$cur" != "$pol" ]; then
      NEWVAL["in:dns_servers"]="$pol"; CHANGES+=("dns_servers: ${cur:-<empty>} → $pol")
    fi
  fi

  if [ "${#CHANGES[@]}" -eq 0 ]; then pstep deploy-vm resync skip "in-policy"; return 0; fi

  echo ""
  warn "vm-${VM_NAME} config is out of policy ($(vdir_for secure "$VCENTER")/${ENV}/vcenter.tfvars):"
  for c in "${CHANGES[@]}"; do echo "    $c"; done

  if [ "$RESYNC" = "plan" ]; then
    info "  [--plan] not applying — run without --plan to re-sync and deploy."
    echo ""
    pstep deploy-vm resync skip "plan-mode"
    return 0
  fi

  # Apply: rewrite only changed policy keys, preserving everything else.
  local tmp="${CONFIG_FILE}.rsync"
  awk -v name="$VM_NAME" \
      -v t_dc="${NEWVAL[top:datacenter]:-}" \
      -v t_cl="${NEWVAL[top:cluster]:-}" \
      -v t_ds="${NEWVAL[top:datastore]:-}" \
      -v t_nw="${NEWVAL[top:network]:-}" \
      -v t_tp="${NEWVAL[top:template]:-}" \
      -v t_rp="${NEWVAL[top:resource_pool]:-}" \
      -v t_ip="${NEWVAL[top:ipam_base_ip]:-}" \
      -v i_host="${NEWVAL[in:host]:-}" \
      -v i_domain="${NEWVAL[in:domain]:-}" \
      -v i_gw="${NEWVAL[in:gateway]:-}" \
      -v i_nm="${NEWVAL[in:netmask]:-}" \
      -v i_dns="${NEWVAL[in:dns_servers]:-}" \
    '
    BEGIN { incfg=0; inblk=0; }
    /^vm_configs[[:space:]]*=/ { incfg=1 }
    {
      if (!incfg) {
        if (t_dc != "" && $0 ~ /^datacenter[[:space:]]*=/)          sub(/=.*/, "= \"" t_dc "\"");
        else if (t_cl != "" && $0 ~ /^cluster[[:space:]]*=/)        sub(/=.*/, "= \"" t_cl "\"");
        else if (t_ds != "" && $0 ~ /^datastore[[:space:]]*=/)      sub(/=.*/, "= \"" t_ds "\"");
        else if (t_nw != "" && $0 ~ /^network[[:space:]]*=/)        sub(/=.*/, "= \"" t_nw "\"");
        else if (t_tp != "" && $0 ~ /^template[[:space:]]*=/)       sub(/=.*/, "= \"" t_tp "\"");
        else if (t_rp != "" && $0 ~ /^resource_pool[[:space:]]*=/)  sub(/=.*/, "= \"" t_rp "\"");
        else if (t_ip != "" && $0 ~ /^ipam_base_ip[[:space:]]*=/)   sub(/=.*/, "= \"" t_ip "\"");
        print
        next
      }
      if ($0 ~ "^[[:space:]]*" name "[[:space:]]*=[[:space:]]*\\{") inblk=1
      if (inblk) {
        if (i_host != "" && $0 ~ /^[[:space:]]*host[[:space:]]*=/)         sub(/=.*/, "= \"" i_host "\"");
        else if (i_domain != "" && $0 ~ /^[[:space:]]*domain[[:space:]]*=/){ sub(/=.*/, "= \"" i_domain "\""); }
        else if (i_gw != "" && $0 ~ /^[[:space:]]*gateway[[:space:]]*=/)   sub(/=.*/, "= \"" i_gw "\"");
        else if (i_nm != "" && $0 ~ /^[[:space:]]*netmask[[:space:]]*=/)   sub(/=.*/, "= " i_nm);
        else if (i_dns != "" && $0 ~ /^[[:space:]]*dns_servers[[:space:]]*=/) sub(/=.*/, "= [\"" i_dns "\"]");
      }
      if (inblk && /^[[:space:]]*\}/) inblk=0
      print
    }
  ' "$CONFIG_FILE" > "$tmp"

  # confirm awk exits clean and the block shape is preserved, then apply
  if [ -s "$tmp" ] && [ "$(grep -cE '^vm_configs[[:space:]]*=[[:space:]]*\{' "$tmp" || true)" = "1" ] \
     && [ "$(grep -cE '^\}$' "$tmp" || true)" = "1" ]; then
    mv "$tmp" "$CONFIG_FILE"
    ok "Policy applied → $(basename "$CONFIG_FILE") (VM-owned keys untouched)"
    pstep deploy-vm resync done
  else
    err "Re-sync produced an invalid file — NOT applied. Fix $(vdir_for secure "$VCENTER")/${ENV}/vcenter.tfvars."
    rm -f "$tmp"
    pstep deploy-vm resync fail "invalid-file"
  fi
  echo ""
}

if [ "$RESYNC" != "off" ] && [ -d "${ROOT_DIR}/$(vdir_for secure "$VCENTER")" ]; then
  apply_policy_resync
fi

# ─── Assemble combined config (all VMs of THIS env present) ─────────────
# Header + top-level vars come from the target VM's file (vCenter-shared).
# ─── Hardening profile (3-tier policy) ────────────────────────────────────
# Tier 1 template (binaries) + Tier 2 DC baseline
# (secure/<srv>/<vc>/hardening.tfvars) + Tier 3 env overwrite
# (secure/<srv>/<vc>/<env>/hardening.tfvars, per-KEY win). Unset keys fall
# back to module defaults. prod env guardrails are ENFORCED below.
# (operator hardening scripts concatenate below — no backend mapping.)

# Hardening script (operator-owned, verbatim): DC baseline
# (secure/<srv>/<vc>/hardening.sh) + env extras
# (secure/<srv>/<vc>/<env>/hardening.sh) appended in order. `${` escaped to
# `$${` so the terraform heredoc renders it back untouched.
build_hardening_script() {
  local _d="${ROOT_DIR}/$(vdir_for secure "$VCENTER")" _f _content=""
  local _defaults_conf="${_d}/vm-defaults.conf"
  local _defaults_env=""

  # Tier-1 Datacenter Policy Defaults from vm-defaults.conf (fallback vars)
  if [ -f "$_defaults_conf" ]; then
    _defaults_env+="# ── Hardening Fallbacks from vm-defaults.conf ──"$'\n'
    while IFS='=' read -r k v || [ -n "$k" ]; do
      [[ "$k" =~ ^[[:space:]]*# ]] && continue
      [[ -z "${k// }" ]] && continue
      k="$(echo "$k" | tr -d ' ')"
      # Trim leading whitespace
      v="$(echo "$v" | sed -e 's/^[[:space:]]*//')"
      # Quoted values: preserve '#' (and everything) inside the quotes;
      # only unquoted trailing content is treated as an inline comment.
      if [[ "$v" =~ ^\" ]]; then
        v="${v#\"}"
        v="${v%%\"*}"
      elif [[ "$v" =~ ^\' ]]; then
        v="${v#\'}"
        v="${v%%\'*}"
      else
        v="${v%%#*}"
        v="$(echo "$v" | sed -e 's/[[:space:]]*$//')"
      fi
      # Strip ALL leading and trailing quotes (both " and ') repeatedly,
      # so malformed double-quoted values like ""Temp@123" can never recur.
      while [[ "$v" =~ ^[\"\'] ]] || [[ "$v" =~ [\"\']$ ]]; do
        v="${v#\"}"; v="${v#'}"; v="${v%\"}"; v="${v%'}"
      done
      # Escape any inner double quotes so the generated DEFAULT_*="..." line
      # is always valid bash.
      v="${v//\"/\\\"}"
      case "$k" in
        DEFAULT_SUDO_ADMIN_USERS)    _defaults_env+="DEFAULT_SUDO_ADMIN_USERS=\"$v\""$'\n' ;;
        DEFAULT_SUDO_ADMIN_PASSWORD) _defaults_env+="DEFAULT_SUDO_ADMIN_PASSWORD=\"$v\""$'\n' ;;
        DEFAULT_ROOT_PASSWORD)       _defaults_env+="DEFAULT_ROOT_PASSWORD=\"$v\""$'\n' ;;
        DEFAULT_FIREWALL)            _defaults_env+="DEFAULT_FIREWALL=\"$v\""$'\n' ;;
        DEFAULT_PORTS)               _defaults_env+="DEFAULT_PORTS=\"$v\""$'\n' ;;
        DEFAULT_NTP1)                _defaults_env+="DEFAULT_NTP1=\"$v\""$'\n' ;;
        DEFAULT_NTP2)                _defaults_env+="DEFAULT_NTP2=\"$v\""$'\n' ;;
        DEFAULT_TIMEZONE)            _defaults_env+="DEFAULT_TIMEZONE=\"$v\""$'\n' ;;
        DEFAULT_NE_VERSION)          _defaults_env+="DEFAULT_NE_VERSION=\"$v\""$'\n' ;;
        DEFAULT_NE_REPO)             _defaults_env+="DEFAULT_NE_REPO=\"$v\""$'\n' ;;
        DEFAULT_SSH_PORT)            _defaults_env+="DEFAULT_SSH_PORT=\"$v\""$'\n' ;;
        DEFAULT_ROOT_LOGIN)          _defaults_env+="DEFAULT_ROOT_LOGIN=\"$v\""$'\n' ;;
        DEFAULT_SSH_PASSWORD_AUTH)   _defaults_env+="DEFAULT_SSH_PASSWORD_AUTH=\"$v\""$'\n' ;;
        DEFAULT_SSH_MAX_AUTH_TRIES)  _defaults_env+="DEFAULT_SSH_MAX_AUTH_TRIES=\"$v\""$'\n' ;;
        DEFAULT_SSH_IDLE_TIMEOUT)    _defaults_env+="DEFAULT_SSH_IDLE_TIMEOUT=\"$v\""$'\n' ;;
        DEFAULT_SSH_BANNER)          _defaults_env+="DEFAULT_SSH_BANNER=\"$v\""$'\n' ;;
        DEFAULT_SYSCTL_HARDENING)    _defaults_env+="DEFAULT_SYSCTL_HARDENING=\"$v\""$'\n' ;;
        DEFAULT_FAIL2BAN_ENABLED)    _defaults_env+="DEFAULT_FAIL2BAN_ENABLED=\"$v\""$'\n' ;;
        DEFAULT_FAIL2BAN_MAXRETRY)   _defaults_env+="DEFAULT_FAIL2BAN_MAXRETRY=\"$v\""$'\n' ;;
        DEFAULT_FAIL2BAN_BANTIME)    _defaults_env+="DEFAULT_FAIL2BAN_BANTIME=\"$v\""$'\n' ;;
        DEFAULT_AUDITD_ENABLED)      _defaults_env+="DEFAULT_AUDITD_ENABLED=\"$v\""$'\n' ;;
        DEFAULT_PASS_MAX_DAYS)       _defaults_env+="DEFAULT_PASS_MAX_DAYS=\"$v\""$'\n' ;;
        DEFAULT_PASS_MIN_LEN)        _defaults_env+="DEFAULT_PASS_MIN_LEN=\"$v\""$'\n' ;;
        DEFAULT_UNATTENDED_SECURITY_UPDATES) _defaults_env+="DEFAULT_UNATTENDED_SECURITY_UPDATES=\"$v\""$'\n' ;;
        DEFAULT_CLAMAV)              _defaults_env+="DEFAULT_CLAMAV=\"$v\""$'\n' ;;
        DEFAULT_SELINUX_TOOLS)       _defaults_env+="DEFAULT_SELINUX_TOOLS=\"$v\""$'\n' ;;
        DEFAULT_SSH_ALLOW_CIDRS)     _defaults_env+="DEFAULT_SSH_ALLOW_CIDRS=\"$v\""$'\n' ;;
        DEFAULT_ALLOW_CIDR_RULES)    _defaults_env+="DEFAULT_ALLOW_CIDR_RULES=\"$v\""$'\n' ;;
        DEFAULT_BLOCK_CIDRS)         _defaults_env+="DEFAULT_BLOCK_CIDRS=\"$v\""$'\n' ;;
        DEFAULT_ICMP_PING_ALLOW)     _defaults_env+="DEFAULT_ICMP_PING_ALLOW=\"$v\""$'\n' ;;
        DEFAULT_OUTBOUND_ISOLATION)  _defaults_env+="DEFAULT_OUTBOUND_ISOLATION=\"$v\""$'\n' ;;
        DEFAULT_OUTBOUND_ALLOW_CIDRS) _defaults_env+="DEFAULT_OUTBOUND_ALLOW_CIDRS=\"$v\""$'\n' ;;
        DEFAULT_SUDO_MODE)           _defaults_env+="DEFAULT_SUDO_MODE=\"$v\""$'\n' ;;
        DEFAULT_SUDO_COMMAND_LOG)    _defaults_env+="DEFAULT_SUDO_COMMAND_LOG=\"$v\""$'\n' ;;
        DEFAULT_LOCKED_USERS)        _defaults_env+="DEFAULT_LOCKED_USERS=\"$v\""$'\n' ;;
      esac
    done < "$_defaults_conf"
  fi

  if [ -n "$_defaults_env" ]; then
    _content+="$_defaults_env"$'\n'
  fi

  # DC file always applies when present; env file applies ONLY when it
  # differs (a fresh env seed is byte-identical to the DC file — running both
  # would duplicate every step).
  for _f in "${_d}/hardening.sh" "${_d}/${ENV}/hardening.sh"; do
    [ -f "$_f" ] || continue
    if [ "$_f" != "${_d}/hardening.sh" ] && cmp -s "$_f" "${_d}/hardening.sh"; then continue; fi
    # inactive policy (comments/blank only) contributes nothing — skip loudly.
    # NOTE: info goes to STDERR here: this builder runs inside the
    # `{ ... } > COMBINED` group, so stdout would corrupt the tfvars file.
    if ! grep -qEv "^[[:space:]]*(#|$)" "$_f"; then info "hardening ${_f#${ROOT_DIR}/}: inactive - skipped" >&2; continue; fi
    # per-file ON/OFF switch: ENABLED=false short-circuits the whole file —
    # evaluate per file (DC and env decide independently).
    if grep -qE "^ENABLED=" "$_f" && ! grep -qE "^ENABLED=\"true\"" "$_f"; then info "hardening ${_f#${ROOT_DIR}/}: DISABLED by switch - skipped" >&2; continue; fi
    _content+="$(cat "$_f")"$'\n'
  done
  printf 'hardening_script = <<EOT_HARDEN\n%s\nEOT_HARDEN\n' "$(printf '%s' "$_content" | sed 's/\${/$${/g')"
}

# Then merge the vm_configs entry of EVERY per-VM file in THIS env only.
# Each vCenter+env has its OWN Terraform state
# (terraform/terraform.<vcenter>.<env>.tfstate), so other envs' VMs
# (possibly on a different vCenter) are never merged in.
#
# Blending guard: before merging, every per-VM file is validated for a
# well-formed vm_configs block. A broken file fails fast with a clear
# message — it can never silently corrupt the combined config used to
# deploy another VM.
COMBINED="${ENV_DIR}/.deploy-combined.tfvars"
{
  # everything before "vm_configs = {" (header + top-level vars)
  sed -n '1,/^vm_configs = {$/p' "$CONFIG_FILE" | grep -v '^vm_configs'
  echo "vm_configs = {"
  for f in "${ENV_DIR}"/vm-*.tfvars; do
    [ -f "$f" ] || continue
    # validate: exactly one "vm_configs = {" opener AND one closing "}" at col 0
    _OPEN=$(grep -cE '^vm_configs[[:space:]]*=[[:space:]]*\{' "$f" || true)
    _CLOSE=$(grep -cE '^\}$' "$f" || true)
    if [ "$_OPEN" != "1" ] || [ "$_CLOSE" != "1" ]; then
      error "Broken VM config: ${f#${ROOT_DIR}/}"
      echo "  Expected exactly one 'vm_configs = {' and one closing '}'. Found: ${_OPEN} opener(s), ${_CLOSE} closer(s)."
      echo "  Fix this file first — it would corrupt the combined config used to deploy ${VM_NAME}."
      exit 1
    fi
    # extract the entry body between "vm_configs = {" and the closing "}"
    sed -n '/^vm_configs = {$/,/^}$/p' "$f" | tail -n +2 | head -n -1
  done
  echo "}"
  # operator hardening script (DC + env concatenated, terraform-escaped)
  build_hardening_script
} > "$COMBINED"
# Shared-runner writable (CLI root and uid-1000 server jobs both rewrite it).
chmod 666 "$COMBINED" 2>/dev/null || true

N=$(grep -cE '^[[:space:]]+[a-zA-Z0-9_-]+ = \{' "$COMBINED" || true)
info "Combined config: ${N} VM entry/ies (vcenter '${VCENTER}', env '${ENV}', own state)"
  pstep deploy-vm config done "${N}-entries"
info "VMs in combined config:"
VM_LIST=""
for f in "${ENV_DIR}"/vm-*.tfvars; do
  [ -f "$f" ] || continue
  k=$(grep -oE '^[[:space:]]{2}[a-zA-Z0-9_-]+' "$f" | head -n1 | tr -d ' \t')
  [ -n "$k" ] && VM_LIST+="${VM_LIST:+,}${k}"
done
echo "  ${VCENTER}/${ENV}: ${VM_LIST:-<none>}"
echo "  --> targeting ONLY: ${VM_NAME}"

# ─── LAN up (last step) ───────────────────────────────────────────────────
# VMs boot with the NIC cable DISCONNECTED (fast boot: nothing waits on the
# network — needs the template's "Connect at power on" OFF, one-time vCenter
# step). LAN goes up ONLY when the guest is fully ready: power on + VMware
# Tools running (checked via govc, no network needed) → connect every
# ethernet NIC → wait guest IPv4 → confirm cloud-init done over SSH.
# Auto-runs after apply; --no-lan skips it; --lan-up runs ONLY this.
lan_up() {
  local _tf="${ROOT_DIR}/terraform/credentials.auto.tfvars"
  # SSH identity (BatchMode offers only default ~/.ssh keys): the server runs
  # uid-1000 with HOME redirected, so it HAS no default key — every
  # server-driven SSH died "Permission denied" while CLI-as-root worked.
  # Resolve once: explicit -i wins, default keys as fallback.
  _SSH_ARR=(ssh -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10)
  _VM_SSH_KEY=""
  for _k in "${VMPILOT_SSH_KEY_FILE:-}" "$HOME/.ssh/id_ed25519" /app/data/ssh/id_ed25519 /root/.ssh/id_ed25519; do
    [ -n "$_k" ] && [ -f "$_k" ] && { _VM_SSH_KEY="$_k"; break; }
  done
  [ -n "$_VM_SSH_KEY" ] && _SSH_ARR+=(-i "$_VM_SSH_KEY")
  if [ -n "$_VM_SSH_KEY" ]; then info "LAN: SSH identity: ${_VM_SSH_KEY}"; else warn "LAN: no explicit SSH key found — falling back to default identities"; fi
  # Exit contract: 0 = LAN + hardening OK; 3 = VM up but hardening FAILED
  # (marker .hardening-<vm>.failed). Callers must propagate, not swallow.
  _HARDEN_FAILED=0
  [ -f "$_tf" ] || { warn "no decrypted creds (${_tf}) — run sops-decrypt first"; return 1; }
  command -v govc >/dev/null || { warn "govc missing — connect NICs by hand in vCenter"; return 1; }
  command -v jq >/dev/null || { warn "jq missing — connect NICs by hand in vCenter"; return 1; }
  export GOVC_URL="$(grep -oP 'vsphere_server\s*=\s*"\K[^"]+' "$_tf" | head -1)"
  export GOVC_USERNAME="$(grep -oP 'vsphere_user\s*=\s*"\K[^"]+' "$_tf" | head -1)"
  export GOVC_PASSWORD="$(grep -oP 'vsphere_password\s*=\s*"\K[^"]+' "$_tf" | head -1)"
  export GOVC_INSECURE=true GOVC_PERSIST_SESSION=false TERM=dumb
  export GOVC_DATACENTER="$(cfg_topval datacenter)"
  # Phase 0: FORCE the first boot to be OFFLINE — BEFORE any guest wait.
  # terraform's network_interface adds each vNIC in a CONNECTED state, so a
  # fresh clone boots online and cloud-init's netplan stage hands the guest a
  # live address mid-provisioning. Disconnecting the cable right after the
  # Tools handshake makes the whole guest-side install (partitions, LVM, users,
  # tools) run without a network — deterministic and faster — and lets the
  # guest hand off with a clean poweroff. LAN is connected afterwards.
  # ORDER MATTERS: this runs BEFORE the Tools handshake, not after. The guest
  # hand-off is the LAST cloud-init runcmd step, so a disconnect that lands
  # after cloud-init has already run the network stage can never trigger a
  # poweroff — the job then waits the full window for a signal that can no
  # longer arrive. VMware Tools work through the host, not the guest network,
  # so the handshake below is unaffected by the cable being down.
  # Skipped when the operator passes --lan-up (connect NOW is the request) and
  # when a template already forces a powered-off hand-off.
  _ensure_offline=1
  # --lan-up is a retry on an already-provisioned VM ("connect the LAN NOW"), and
  # --no-lan opts out of LAN work entirely: in both, forcing an offline first
  # boot would fight the operator. Never disconnect during a retry.
  [ "${LANUP_ONLY:-false}" = true ] && _ensure_offline=0
  [ "${LANUP_SKIP_OFFLINE:-false}" = true ] && _ensure_offline=0
  pstep deploy-vm offline-boot start "disconnecting NICs for an offline first boot"
  if [ "$_ensure_offline" = 1 ]; then
    local _nics0 _n0 _disc=0
    _nics0=$(timeout 20 govc device.info -vm "$VM_NAME" -json 2>/dev/null \
      | jq -r '.devices[]? | select(.name // "" | startswith("ethernet-")) | .name' 2>/dev/null || true)
    [ -z "$_nics0" ] && _nics0=$(govc device.ls -vm "$VM_NAME" 2>/dev/null | grep -oE 'ethernet-[0-9]+' || true)
    for _n0 in $_nics0; do
      if govc device.disconnect -vm "$VM_NAME" "$_n0" >/dev/null 2>&1; then
        _disc=$(( _disc + 1 ))
        info "offline first boot: ${VM_NAME}/${_n0} disconnected"
      else
        warn "could not disconnect ${VM_NAME}/${_n0} — guest may boot online"
      fi
    done
    if [ "$_disc" -gt 0 ]; then
      pstep deploy-vm offline-boot done "${_disc}-nic"
      ok "Guest provisioning will run OFFLINE (LAN comes up afterwards)"
    else
      pstep deploy-vm offline-boot warn "no-nic-disconnected"
      warn "no NIC disconnected — proceeding with an online first boot"
    fi
  else
    pstep deploy-vm offline-boot skip "lan-up-requested"
  fi

  # Phase 1: guest fully ready = powered on + Tools running (no network needed
  # for this check — govc talks to the host, not the guest).
  info "LAN: waiting for ${VM_NAME} to be fully ready (power + Tools)…"
  pstep deploy-vm guest-ready start "waiting for power + VMware Tools"
  local _i=0 _st=""
  while [ "$_i" -lt 120 ]; do
    _st=$(timeout 20 govc vm.info -json "$VM_NAME" 2>/dev/null \
      | jq -r '[.virtualMachines[]? | "\(.runtime.powerState)/\(.guest.toolsStatus // "none")" ] | join(",")' 2>/dev/null || true)
    case "$_st" in
      *poweredOn/toolsOk*|*poweredOn/toolsOld*) break ;;
    esac
    sleep 5; _i=$((_i+1))
  done
  case "$_st" in
    *poweredOn/toolsOk*|*poweredOn/toolsOld*) ok "Guest ready: ${VM_NAME} (${_st})"; pstep deploy-vm guest-ready done "${_st}" ;;
    *) warn "guest not ready yet (${_st:-unknown}) — connecting LAN anyway (check VM console if IP never appears)"; pstep deploy-vm guest-ready warn "not-ready-${_st:-unknown}" ;;
  esac
  # Phase 1b: ALL offline OS work complete? An offline first boot ends with
  # a clean poweroff (last runcmd step — power state is the signal, no guest
  # writes needed). Online boots never power off: they get an IP instead.
  # Poll BOTH: poweredOff → connect + power on; IPv4 present → normal flow.
  # (--lan-up skips this gate: the operator explicitly asks for connect NOW.)
  pstep deploy-vm lan-connect start "checking OS installation and connecting NICs"
  if [ "${LANUP_SKIP_GATE:-false}" != true ]; then
  info "LAN: waiting for OS installation to complete…"
  # The offline hand-off is a FIRST-BOOT event: if cloud-init already ran its
  # runcmd (including the poweroff check) while the cable was still up, the
  # guest will NEVER power off. Waiting the full 15 min for a signal that can
  # no longer arrive is pure dead time, so this waits a bounded window and then
  # connects the LAN anyway. Override with LANUP_OFFLINE_WAIT (seconds/5).
  _offline_budget=$(( ${LANUP_OFFLINE_WAIT:-480} / 5 ))
  [ "$_offline_budget" -lt 6 ] && _offline_budget=6
  _i=0 _st="" _ip="" _mode=""
  while [ "$_i" -lt "$_offline_budget" ]; do
    # EVERY govc call inside a poll loop must be bounded. `govc vm.ip` BLOCKS
    # for minutes on a VM with no network (no IP to report, retries internally)
    # — an unbounded call froze the whole deploy for 12+ min with the marker
    # stuck on lan-connect start. timeout makes a slow call a skipped sample.
    _st=$(timeout 20 govc vm.info -json "$VM_NAME" 2>/dev/null \
      | jq -r '.virtualMachines[0].runtime.powerState // empty' 2>/dev/null || true)
    if [ "$_st" = "poweredOff" ]; then _mode="offline"; break; fi
    _ip=$(timeout 20 govc vm.ip -v4 "$VM_NAME" 2>/dev/null || true)
    if [ -n "$_ip" ]; then _mode="online"; break; fi
    sleep 5; _i=$((_i+1))
  done
  if [ "$_mode" = "offline" ]; then
    ok "OS installation complete (powered off clean) — bringing LAN up"
  elif [ "$_mode" = "online" ]; then
    info "guest already has IP ${_ip} (online boot) — ensuring LAN connected"
  elif [ "$_i" -ge "$_offline_budget" ] && [ "$_st" = "poweredOn" ]; then
    # Guest is up but no clean hand-off within the window: cloud-init already
    # ran its network stage, so this deploy provisioned online. Reconnect the
    # LAN now instead of stalling the job.
    warn "no offline hand-off within $(( _offline_budget * 5 ))s (power=${_st}) — the first boot provisioned online; connecting LAN now"
    _mode="online-late"
  else
    warn "no clean signal after 15 min (power=${_st:-unknown}, ip=${_ip:-none}) — connecting LAN anyway"
  fi
  fi
  local _nics _n
  _nics=$(timeout 20 govc device.info -vm "$VM_NAME" -json 2>/dev/null \
    | jq -r '.devices[]? | select(.name // "" | startswith("ethernet-")) | .name' 2>/dev/null || true)
  [ -z "$_nics" ] && _nics=$(govc device.ls -vm "$VM_NAME" 2>/dev/null | grep -oE 'ethernet-[0-9]+' || true)
  if [ -z "$_nics" ]; then
    warn "no NICs found on ${VM_NAME}"
    pstep deploy-vm lan-connect fail "no-nic"
    unset GOVC_PASSWORD
    return 1
  fi
  for _n in $_nics; do
    if govc device.connect -vm "$VM_NAME" "$_n" >/dev/null 2>&1; then
      ok "LAN up: ${VM_NAME}/${_n} connected"
      pstep deploy-vm lan-connect done "${_n}"
    else
      info "LAN: ${VM_NAME}/${_n} already connected (nothing to do)"
      pstep deploy-vm lan-connect done "${_n}-already-connected"
    fi
  done
  # Offline path left the VM powered off → boot it now (fast second boot:
  # provisioning is done, cloud-init only runs per-boot stages).
  if [ "${_mode:-}" = "offline" ]; then
    govc vm.power -on "$VM_NAME" >/dev/null 2>&1 \
      && ok "Powered on: ${VM_NAME} (second boot, LAN connected)" \
      || warn "power-on failed — start it from vCenter console"
  fi
  local _ip="" _i=0
  local _configured_ip=""
  if [ -n "${CONFIG_FILE:-}" ] && [ -f "$CONFIG_FILE" ]; then
    _configured_ip="$(grep -oE 'ip_address[[:space:]]*=[[:space:]]*"[0-9.]+"' "$CONFIG_FILE" | grep -oE '[0-9.]+' | head -n1 || true)"
  fi
  local _timeout_sec="${VMPILOT_GUEST_IP_TIMEOUT:-120}"
  # Wall-clock deadline (not iteration count): each probe iteration can take
  # ~12s (tcp 1s + ping 1s + govc wait 5s + sleep 5s), so counting iterations
  # overshot a nominal 120s budget to ~294s. Deadline bounds real elapsed time.
  local _deadline=$(( $(date +%s) + _timeout_sec ))
  local _attempt=0

  pstep deploy-vm guest-ip start "waiting for VMware guest IPv4 (timeout ${_timeout_sec}s)"
  while [ "$(date +%s)" -lt "$_deadline" ]; do
    # Progress line EVERY iteration (~every 10s): stdout keeps growing so the
    # WebUI CLI watcher (90s STALE_MS) can never falsely settle this live wait
    # as killed. Wall-clock deadline above bounds the total wait.
    _attempt=$(( _attempt + 1 ))
    echo ":: LAN: waiting for IPv4 (${VM_NAME}) attempt=${_attempt} elapsed=$(( $(date +%s) - (_deadline - _timeout_sec) ))s remaining=$(( _deadline - $(date +%s) ))s"
    # 1. Fast path: if configured static IP is already reachable on port 22 or responds to ping
    if [ -n "$_configured_ip" ]; then
      if timeout 1 bash -c "</dev/tcp/${_configured_ip}/22" 2>/dev/null || ping -c 1 -W 1 "$_configured_ip" >/dev/null 2>&1; then
        _ip="$_configured_ip"
        info "guest IP detected early via direct connectivity probe (${_ip})"
        break
      fi
    fi

    # 2. Query VMware tools via govc
    _ip=$(govc vm.ip -v4 -wait=5s "$VM_NAME" 2>/dev/null || timeout 5 govc vm.ip -v4 "$VM_NAME" 2>/dev/null || true)
    _ip="$(echo "$_ip" | grep -oE '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || true)"
    [ -n "$_ip" ] && break

    sleep 5; _i=$((_i+1))
  done

  if [ -n "$_ip" ]; then
    ok "Guest IPv4: ${_ip}"
    pstep deploy-vm guest-ip done "${_ip}"
  else
    error "no guest IP acquired after ${_timeout_sec}s — VMware Tools not reporting or network down; retry: govc vm.ip -v4 ${VM_NAME}"
    pstep deploy-vm guest-ip fail "timeout"
    _HARDEN_FAILED=1
  fi
  # SSH readiness: cloud-init finishes users/ssh AFTER the IP appears
  # (LVM/mkfs can take minutes first) — retry up to 10 min instead of
  # failing cloud-init confirm + hardening on first refusal.
  if [ -n "$_ip" ]; then
    # Fresh clone = new host keys: drop any stale known_hosts entry for this
    # IP, and never consult known_hosts (avoids MITM-fail on recycled IPs).
    ssh-keygen -R "$_ip" >/dev/null 2>&1 || true
    # Stale ARP for a recycled IP sends our SYNs to a dead/wrong MAC while
    # ping + Tools-IP look fine (proven 2026-10-13: 20 min of denies, guest
    # healthy). Drop this IP's neighbor entry so the next packet re-resolves.
    _arpdev="$(ip route get "$_ip" 2>/dev/null | grep -oP '(?<=dev )\S+' | head -1 || true)"
    if [ -n "$_arpdev" ]; then ip neigh del "$_ip" dev "$_arpdev" >/dev/null 2>&1 || true; fi
    _i=0; _t0=$(date +%s); _last_err=""; _out=""
    _denied=0; _neterr=0
    # Fresh clone: cloud-init's disk/LVM stages can take 3-5 min on slow
    # storage BEFORE users/ssh are ready. Default max attempts = 15 (300s / 5 min).
    # Overridable via VMPILOT_SSH_GATE_MAX_ATTEMPTS.
    # Heartbeat markers keep the pipeline UI live during the wait.
    _max_attempts="${VMPILOT_SSH_GATE_MAX_ATTEMPTS:-15}"
    pstep deploy-vm ssh-gate start
    while [ "$_i" -lt "$_max_attempts" ]; do
      if ! timeout 5 bash -c "</dev/tcp/${_ip}/22" 2>/dev/null; then
        _last_err="port 22 closed/unreachable (attempt $((_i+1))/${_max_attempts})"
        _neterr=$((_neterr+1)); _denied=0
      else
        _out="$("${_SSH_ARR[@]}" "ubuntu@${_ip}" "echo SSH-READY" 2>/tmp/lanup-ssherr || true)"
        _last_err="$(head -c 200 /tmp/lanup-ssherr 2>/dev/null || true)"
        case "$_out" in *SSH-READY*) break;; esac
        case "$_last_err" in
          *"Permission denied"*) _denied=$((_denied+1)); _neterr=0;;
          *) _neterr=$((_neterr+1)); _denied=0;;
        esac
        if [ "$_denied" -ge 5 ]; then
          info "LAN: SSH key rejected 5x in a row — key/user wrong, waiting won't help"
          pstep deploy-vm ssh-gate fail "key-denied"
          _gate_failed=1
          break
        fi
      fi
      sleep 20; _i=$((_i+1))
      if [ $((_i % 5)) -eq 0 ] || [ $((_i % 15)) -eq 0 ]; then
        _hbst=$(govc vm.info -json "$VM_NAME" 2>/dev/null | jq -r '[.virtualMachines[]? | "\(.runtime.powerState)/\(.guest.toolsStatus // "none")" ] | join(",")' 2>/dev/null || true)
        pstep deploy-vm ssh-gate start "waiting $(( $(date +%s) - _t0 ))s (attempt ${_i}/${_max_attempts}, neterr=${_neterr}${_hbst:+,${_hbst}})"
      fi
    done
    _elapsed=$(( $(date +%s) - _t0 ))
    info "LAN: SSH gate took ${_elapsed}s over $((_i+1)) attempt(s)${_last_err:+; last error: ${_last_err}}"
    if [ "$_i" -ge "$_max_attempts" ]; then
      pstep deploy-vm ssh-gate fail "timeout-${_elapsed}s"
      _gate_failed=1
    elif [ "$_denied" -ge 5 ]; then
      :
    else
      pstep deploy-vm ssh-gate done "$((_i+1))-attempts"
    fi

    # Fail-Fast: if SSH gate failed, diagnose immediately and abort without wasting 46+ min
    if [ "${_gate_failed:-0}" = "1" ]; then
      local _icmp_st="unreachable"
      if ping -c 1 -W 2 "$_ip" >/dev/null 2>&1; then _icmp_st="reachable"; fi
      warn "SSH/ICMP unreachable on ${_ip}:22 after ${_elapsed}s (ICMP=${_icmp_st})"
      echo "  Diagnostic: check vCenter portgroup/VLAN mismatch (e.g. VLAN-tagged dvPortgroup vs untagged VM Network), gateway routing, or guest firewall/sshd."
      pstep deploy-vm cloud-init skip "ssh-gate-failed"
      pstep deploy-vm hardening skip "ssh-gate-failed"
      pstep deploy-vm checks skip "ssh-gate-failed"
      pstep deploy-vm pipeline fail "ssh-unreachable"
      unset GOVC_PASSWORD GOVC_URL GOVC_USERNAME
      return 1
    fi
  fi
  # Phase 4 (best-effort): confirm cloud-init finished over SSH. Needs the
  # operator's key for ubuntu@IP (agent or ~/.ssh default) — failure here is
  # advisory only; the VM + LAN are already up.
  # Reboot-tolerant: cloud-init's package stage can reboot the guest AFTER
  # first SSH succeeds — a single check then hits a rebooting host. Poll
  # `cloud-init status` (no --wait) so each attempt is quick; SSH failures
  # mean "reboot in progress", retry. Track boot_id to log the reboot.
  if [ -n "$_ip" ]; then
    _SSH=("${_SSH_ARR[@]}" "ubuntu@${_ip}")
    _boot1="$("${_SSH[@]}" "cat /proc/sys/kernel/random/boot_id" 2>/dev/null || true)"
    _ci=""; _j=0; _t1=$(date +%s); _gate_failed="${_gate_failed:-0}"
    pstep deploy-vm cloud-init start
    while [ "$_j" -lt 60 ]; do
      _ci="$("${_SSH[@]}" "cloud-init status 2>/dev/null" 2>/dev/null || true)"
      # Self-heal: if the SSH gate failed earlier (transient net/ARP class)
      # but SSH answers now, close the gate as recovered so the pipeline
      # stage reflects reality instead of a stale failure.
      if [ -n "$_ci" ] && [ "${_gate_failed:-0}" = "1" ]; then
        pstep deploy-vm ssh-gate done "recovered-late"
        _gate_failed=0
      fi
      case "$_ci" in
        *done*) break;;
        *error*) break;;
      esac
      sleep 20; _j=$((_j+1))
      if [ $((_j % 15)) -eq 0 ]; then
        pstep deploy-vm cloud-init start "waiting $(( $(date +%s) - _t1 ))s (${_ci:-no-ssh-yet})"
      fi
    done
    _boot2="$("${_SSH[@]}" "cat /proc/sys/kernel/random/boot_id" 2>/dev/null || true)"
    case "$_ci" in
      *done*)
        if [ -n "$_boot1" ] && [ "$_boot1" != "$_boot2" ]; then
          ok "cloud-init done on ${VM_NAME} — fully ready (guest rebooted mid-deploy, took $(( $(date +%s) - _t1 ))s to settle)"
          pstep deploy-vm cloud-init done "rebooted-mid-deploy"
        else
          ok "cloud-init done on ${VM_NAME} — fully ready"
        pstep deploy-vm cloud-init done
        fi
        ;;
      *error*) warn "cloud-init errored on ${VM_NAME}: ${_ci} — check: ssh ubuntu@${_ip} 'cloud-init status --long'"; pstep deploy-vm cloud-init warn "guest-reported-error" ;;
      *) info "cloud-init status unconfirmed after $(( $(date +%s) - _t1 ))s (SSH key may differ) — check: ssh ubuntu@${_ip} 'cloud-init status'"; pstep deploy-vm cloud-init fail "unconfirmed";
        # Guest session forensics: the VM's own provisioning log tail shows
        # WHERE cloud-init stopped (deleted markers, runcmd errors, slow cp).
        echo "  --- guest session tail (${VM_NAME}: cloud-init-output) ---"
        "${_SSH[@]}" "tail -30 /var/log/cloud-init-output.log 2>/dev/null" 2>/dev/null | sed 's/^/  /' || true;;
    esac
    # Hardening (operator policy): runs HERE, after LAN+IP — never at first
    # boot (offline). Full network available, so apt-backed steps work.
    # VM key exported for the script's common-user provisioning.
    _VMKEY="$(grep -oP 'ssh_public_key\s*=\s*"\K[^"]+' "$CONFIG_FILE" | head -1)"
    # Pre-hardening SSH settle: cloud-init's package stage can reboot the
    # guest even AFTER reporting done — wait for one clean SSH (up to 3 min)
    # before the single 25-min hardening run.
    pstep deploy-vm hardening start "waiting for stable SSH and guest hardening"
    _h=0
    while [ "$_h" -lt 12 ]; do
      if "${_SSH_ARR[@]}" "ubuntu@${_ip}" "echo H-READY" 2>/dev/null | grep -q "H-READY"; then break; fi
      sleep 15; _h=$((_h+1))
    done
    if timeout 1500 "${_SSH_ARR[@]}" "ubuntu@${_ip}" "export VMPILOT_SSH_KEY='${_VMKEY}'; sudo bash -c 'bash /etc/vmpilot/hardening.sh >> /var/log/vmpilot-hardening.log 2>&1'; echo \"HARDEN_RC=\$?\"" 2>/dev/null | grep -q "HARDEN_RC=0"; then
      ok "hardening applied on ${VM_NAME} (see /var/log/vmpilot-hardening.log)"
      pstep deploy-vm hardening done
      rm -f "${STATE_DIR}/.hardening-${VM_NAME}.failed" 2>/dev/null || true
      # ONE batched guest fetch (was 3 SSH handshakes): manifest + CHECKs +
      # STEP markers + tool inventory. Tracking cost ≈ one round-trip.
      pstep deploy-vm checks start "collecting hardening validation checks"
      _GUEST_ALL="$("${_SSH_ARR[@]}" "ubuntu@${_ip}" 'printf "# VMPilot hardening manifest\n# Source: secure/<server>/<vcenter>/hardening.sh (+ <env>/hardening.sh)\ndate: %s\nscript_exit=0\nlog=/var/log/vmpilot-hardening.log\n" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" | sudo tee /etc/vmpilot-hardening.md >/dev/null; echo "@@CHECKS@@"; grep -h "^CHECK " /var/log/vmpilot-hardening.log 2>/dev/null | tail -20; echo "@@STEPS@@"; grep -ah ":: STEP" /var/log/cloud-init-output.log /var/log/vmpilot-hardening.log 2>/dev/null | tail -40; echo "@@TOOLS@@"; for t in lvextend growpart mkfs.xfs mkfs.ext4 pvcreate vgextend; do command -v $t >/dev/null || echo $t; done' 2>/dev/null || true)"
      _GUEST_CHECKS="$(echo "$_GUEST_ALL" | sed -n '/^@@CHECKS@@$/,/^@@STEPS@@$/p' | grep "^CHECK " || true)"
      _GUEST_STEPS="$(echo "$_GUEST_ALL" | sed -n '/^@@STEPS@@$/,/^@@TOOLS@@$/p' | grep ":: STEP" || true)"
      _missing="$(echo "$_GUEST_ALL" | sed -n '/^@@TOOLS@@$/,$p' | grep -v "^@@TOOLS@@$" | tr '\n' ' ' || true)"
      echo "  --- hardening pipeline checks (${VM_NAME}) ---"
      if [ -n "$_GUEST_CHECKS" ]; then echo "$_GUEST_CHECKS" | sed 's/^/  /'; else echo "  (no CHECK lines yet)"; fi
      if [ -n "$_GUEST_STEPS" ]; then
        echo "  --- guest pipeline steps (${VM_NAME}) ---"
        echo "$_GUEST_STEPS" | sed 's/^/  /'
        if [ -n "${PIPELINE_LOG:-}" ]; then
          echo "$_GUEST_STEPS" >> "$PIPELINE_LOG" 2>/dev/null || true
        fi
      fi
      pstep deploy-vm checks done
    else
      _hard_rc=$?
      _hard_err="$("${_SSH_ARR[@]}" "ubuntu@${_ip}" "tail -n 20 /var/log/vmpilot-hardening.log" 2>/dev/null || true)"
      warn "hardening failed (exit code: ${_hard_rc}) — run manually: sudo bash /etc/vmpilot/hardening.sh"
      echo "  --- remote stderr tail ---"
      echo "${_hard_err}" | sed 's/^/  /'
      # Host-side status marker: the VM exists but is UNHARDENED. deploy-sync
      # R2 must not treat it as done — clear with: hardening re-run (deploy
      # --lan-up) or manual run, which rm's this file on success.
      date -u +%Y-%m-%dT%H:%M:%SZ > "${STATE_DIR}/.hardening-${VM_NAME}.failed" 2>/dev/null || true
      _HARDEN_FAILED=3
      pstep deploy-vm hardening fail "see-log"
      pstep deploy-vm checks skip "hardening-failed"
    fi
    # Phase 5 (offline-boot safety): first boot without LAN means cloud-init's
    # apt installs never ran. If the template lacks lvm2/growpart, the LVM
    # expand failed too — detect here (repair = preinstall in template, or
    # apt install + cloud-init clean + reboot this VM).
    # Reuses the batched fetch above when present (no extra handshake).
    if [ -z "${_missing:-}" ]; then
      _missing="$("${_SSH_ARR[@]}" "ubuntu@${_ip}" "for t in lvextend growpart mkfs.xfs mkfs.ext4 pvcreate vgextend; do command -v \$t >/dev/null || echo \$t; done" 2>/dev/null || true)"
    fi
    if [ -n "$_missing" ]; then
      warn "guest tools missing on ${VM_NAME}: ${_missing} (first boot was offline)"
      echo "  Fix template (one-time): boot it WITH lan, apt install lvm2 cloud-guest-utils, reseal to template."
      echo "  Repair this VM: ssh ubuntu@${_ip} → sudo apt-get install -y lvm2 cloud-guest-utils && sudo cloud-init clean --logs && sudo reboot"
    fi
  else
    pstep deploy-vm ssh-gate skip "guest-ip-unavailable"
    pstep deploy-vm cloud-init skip "guest-ip-unavailable"
    pstep deploy-vm hardening skip "guest-ip-unavailable"
    pstep deploy-vm checks skip "guest-ip-unavailable"
  fi
  unset GOVC_PASSWORD GOVC_URL GOVC_USERNAME
  return "${_HARDEN_FAILED:-0}"
}

# ─── Platform LAN/hardening handoff ───────────────────────────────────────
# vSphere keeps the existing govc/Tools/offline-boot path. Proxmox/OpenShift
# have no VMware Tools; their cloud-init user-data carries the same hardening
# policy, so these helpers only wait for the guest and execute the delivered
# hardening script where SSH is available.
proxmox_lan_up() {
  local ip key ssharr i=0 st
  ip="$(grep -oE 'ip_address[[:space:]]*=[[:space:]]*"[0-9.]+"' "$CONFIG_FILE" | grep -oE '[0-9.]+' | head -1 || true)"
  [ -n "$ip" ] || { warn "Proxmox: no ip_address in ${CONFIG_FILE}; skipping LAN wait"; pstep deploy-vm lan-connect skip "no-ip"; return 0; }
  ssharr=(ssh -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10)
  for key in "${VMPILOT_SSH_KEY_FILE:-}" "$HOME/.ssh/id_ed25519" /app/data/ssh/id_ed25519 /root/.ssh/id_ed25519; do
    [ -n "$key" ] && [ -f "$key" ] && { ssharr+=(-i "$key"); break; }
  done
  pstep deploy-vm lan-connect start "waiting for Proxmox guest SSH (${ip})"
  while [ "$i" -lt 120 ]; do
    if "${ssharr[@]}" "ubuntu@${ip}" 'true' >/dev/null 2>&1; then break; fi
    sleep 5; i=$((i+1))
  done
  if [ "$i" -ge 120 ]; then
    error "Proxmox: guest SSH not reachable at ${ip} after 10 min"
    pstep deploy-vm lan-connect fail "ssh-timeout"
    return 1
  fi
  ok "Proxmox guest SSH reachable: ${ip}"
  pstep deploy-vm lan-connect done "${ip}"
  if "${ssharr[@]}" "ubuntu@${ip}" 'test -x /etc/vmpilot/hardening.sh' >/dev/null 2>&1; then
    pstep deploy-vm hardening start "running /etc/vmpilot/hardening.sh"
    if "${ssharr[@]}" "ubuntu@${ip}" 'sudo /etc/vmpilot/hardening.sh' >/tmp/vmpilot-prox-hardening.log 2>&1; then
      ok "Proxmox hardening complete"
      pstep deploy-vm hardening done ""
    else
      warn "Proxmox hardening failed — see /tmp/vmpilot-prox-hardening.log"
      pstep deploy-vm hardening fail "see-log"
      return 3
    fi
  else
    warn "Proxmox: /etc/vmpilot/hardening.sh not present; cloud-init policy was delivered/ignored"
    pstep deploy-vm hardening skip "not-delivered"
  fi
  pstep deploy-vm checks done "proxmox"
  return 0
}

openshift_lan_up() {
  pstep deploy-vm lan-connect skip "openshift-cloud-init"
  pstep deploy-vm hardening skip "openshift-cloud-init"
  pstep deploy-vm checks done "openshift"
  warn "OpenShift: cloud-init/user-data runs inside the KubeVirt guest; no LAN step required."
  return 0
}

platform_lan_up() {
  case "$PLATFORM" in
    proxmox) proxmox_lan_up ;;
    openshift) openshift_lan_up ;;
    *) lan_up ;;
  esac
}

# ─── Credentials ──────────────────────────────────────────────────────────
# Trap BEFORE decrypt: no window where Ctrl-C leaves plaintext on disk.
# Same trap covers --lan-up (multi-minute SSH waits).
DECRYPT_SCRIPT="${SCRIPT_DIR}/sops-decrypt.sh"
[ -f "$DECRYPT_SCRIPT" ] || { error "Missing: ${DECRYPT_SCRIPT}"; exit 1; }
cleanup() {
  rm -f "${COMBINED:-}" 2>/dev/null || true
  if [ -n "${DECRYPT_SCRIPT:-}" ]; then
    bash "$DECRYPT_SCRIPT" "$VCENTER" "$ENV" --clean >/dev/null 2>&1 || true
  fi
}
trap 'cleanup' EXIT
if [ "$LANUP_ONLY" = true ]; then
  LANUP_SKIP_GATE=true
  bash "$DECRYPT_SCRIPT" "$VCENTER" "$ENV"
  platform_lan_up; _lan_rc=$?
  bash "$DECRYPT_SCRIPT" "$VCENTER" "$ENV" --clean
  if [ "$_lan_rc" = "3" ]; then
    error "LAN is up but hardening FAILED for ${VM_NAME} — marker: .cache/state/${VCENTER}/${ENV:-?}/.hardening-${VM_NAME}.failed. Re-run --lan-up after fixing SSH, or run hardening manually."
  fi
  exit "$_lan_rc"
fi
bash "$DECRYPT_SCRIPT" "$VCENTER" "$ENV"

# ─── Terraform ────────────────────────────────────────────────────────────
VAR_FILE="$(realpath --relative-to="$TF_DIR" "$COMBINED" 2>/dev/null || printf '%s' "${COMBINED#${ROOT_DIR}/}")"

# User-group policy (OS access per group). Loaded if present — an extra
# -var-file so terraform's `user_groups` map comes straight from the policy
# layer. Absent file → terraform falls back to empty map → module uses legacy
# full-sudo.
ROLES_FILE="${ROOT_DIR}/$(vdir_for secure "$VCENTER")/${ENV}/user-groups.tfvars"
ROLES_ARGS=()
if [ -f "$ROLES_FILE" ]; then
  ROLES_VAR="$(realpath --relative-to="$TF_DIR" "$ROLES_FILE" 2>/dev/null || printf '%s' "${ROLES_FILE#${ROOT_DIR}/}")"
  ROLES_ARGS+=( -var-file="${ROLES_VAR}" )
  info "User-group policy: ${ROLES_VAR}"
fi

# State path was resolved by platform detection above (isolated per platform).
info "State file: ${STATE_FILE#${ROOT_DIR}/}"

# Scope a single VM with the root's target_vms filter. This avoids
# Terraform -target quoting issues for for_each resources and keeps the
# other env VMs untouched.
case "$PLATFORM" in
  proxmox)
    TARGETS=(
      "proxmox_virtual_environment_vm[\"${VM_NAME}\"]"
    )
    ;;
  openshift)
    TARGETS=("module.vm[\"${VM_NAME}\"]")
    ;;
  *)
    TARGETS=(
      "module.vm[\"${VM_NAME}\"]"
    )
    ;;
esac

# Auto-generated platform credentials (proxmox.auto.tfvars / openshift.auto.tfvars)
# are additional var files; vSphere keeps its existing credentials.auto.tfvars
# contract via sops-decrypt.sh.
VAR_ARGS=()
if [ -n "${PLATFORM_AUTO_TF:-}" ] && [ -f "$PLATFORM_AUTO_TF" ]; then
  _auto_rel="$(realpath --relative-to="$TF_DIR" "$PLATFORM_AUTO_TF" 2>/dev/null || printf '%s' "${PLATFORM_AUTO_TF#${ROOT_DIR}/}")"
  VAR_ARGS+=( -var-file="${_auto_rel}" )
fi

TARGET_ARGS=()
case "$PLATFORM" in
  proxmox|openshift)
    # Roots filter with target_vms; no -target quoting issue.
    ;;
  *)
    for t in "${TARGETS[@]}"; do
      TARGET_ARGS+=( -target="$t" )
    done
    ;;
esac

# Scope the IPAM data source to the targeted VM only. `-target` prunes
# RESOURCES but never data-source reads, so without this every plan in the env
# also evaluates next_free_ip.sh for every OTHER config entry — a single
# unrelated VM (e.g. an imported, powered-off VM with no pinned IP) could then
# fail the plan for the VM actually being deployed.
TARGET_VM_ARGS=( -var="target_vms=[\"${VM_NAME}\"]" )

# Resolve Proxmox placement/template before Terraform. Terraform requires
# node_name and numeric template_vm_id; the config may only carry a template
# name/blank host. If they cannot be resolved from explicit values or live
# inventory, stop with an actionable error instead of letting Terraform print
# "No value for required variable".
PROXY_EXTRA_ARGS=()
if [ "$PLATFORM" = "proxmox" ]; then
  _node="${PVE_NODE:-$(cfg_topval node_name)}"
  _tid="${PVE_TEMPLATE_ID:-$(cfg_topval template_vm_id)}"
  _host="$(cfg_innerval host)"
  _template="$(cfg_topval template)"
  # cfg_innerval/cfg_topval can return separator artefacts for empty values.
  case "$_node" in
    ""|","|*[!A-Za-z0-9._-]*) _node="" ;;
  esac
  case "$_host" in
    ""|","|*[!A-Za-z0-9._-]*) _host="" ;;
  esac
  [ -n "$_host" ] && _node="$_host"
  case "$_tid" in
    ""|","|*[!0-9]*) _tid="" ;;
  esac

  _inventory=""
  if [ -z "$_node" ] || { [ -z "$_tid" ] && [ -n "$_template" ]; }; then
    _inventory="$(bash "$SCRIPT_DIR/proxmox-inventory.sh" "$VCENTER" options 2>/dev/null || true)"
  fi

  if [ -z "$_node" ]; then
    _host_count="$(jq -r '.hosts | length' <<<"${_inventory:-{}}" 2>/dev/null || printf '0')"
    if [ "$_host_count" = "1" ]; then
      _node="$(jq -r '.hosts[0].name // empty' <<<"${_inventory:-{}}" 2>/dev/null || true)"
    fi
  fi

  if [ -z "$_tid" ] && [ -n "$_template" ]; then
    _matches="$(jq -r --arg t "$_template" '[.templates[]? | select(.name == $t) | .vmid] | join(",")' <<<"${_inventory:-{}}" 2>/dev/null || true)"
    if [ -n "$_matches" ]; then
      if [[ "$_matches" == *,* ]]; then
        error "Ambiguous Proxmox template '${_template}': VMIDs ${_matches}. Set PVE_TEMPLATE_ID explicitly."
        exit 2
      fi
      _tid="$_matches"
    fi
  fi

  if [ -z "$_node" ] || ! [[ "$_tid" =~ ^[0-9]+$ ]]; then
    error "Proxmox deploy blocked: placement/template unresolved."
    error "  node_name='${_node:-}'  template_vm_id='${_tid:-}'  template='${_template:-}'  host='${_host:-}'"
    if [ -n "$_inventory" ]; then
      info "Inventory: hosts=$(jq -r '[.hosts[]?.name] | join(",")' <<<"${_inventory}" 2>/dev/null || echo '?') templates=$(jq -r '.templates | length' <<<"${_inventory}" 2>/dev/null || echo '?') vms=$(jq -r '.vms | length' <<<"${_inventory}" 2>/dev/null || echo '?')"
    fi
    error "Set node_name/template_vm_id in the config, or export PVE_NODE/PVE_TEMPLATE_ID, or create/select the template on ${_node:-the Proxmox node}."
    exit 2
  fi

  PROXY_EXTRA_ARGS+=( -var="node_name=${_node}" -var="template_vm_id=${_tid}" )
  info "Proxmox placement: node=${_node} template_vm_id=${_tid}"
fi

if [ "$MODE" = "plan" ]; then
  info "Planning: ${VM_NAME}"
  pstep deploy-vm plan start
  _PLAN_LOG="$(mktemp "/tmp/vmpilot-plan-XXXXXX.log")"
  set +e
  terraform -chdir="$TF_DIR" plan -input=false -compact-warnings \
    -state="${STATE_FILE}" \
    -var-file="${VAR_FILE}" "${VAR_ARGS[@]}" "${ROLES_ARGS[@]}" "${TARGET_ARGS[@]}" "${TARGET_VM_ARGS[@]}" ${PROXY_EXTRA_ARGS[@]+"${PROXY_EXTRA_ARGS[@]}"} 2>&1 | tee "${_PLAN_LOG}"
  _TF_RC=${PIPESTATUS[0]}
  set -e
  if [ "${_TF_RC}" -ne 0 ]; then
    _PLAN_ERR="$( { grep -m1 -A2 '^Error:' "${_PLAN_LOG}" 2>/dev/null || true; } | tr '\n' ' ' | sed 's/[[:space:]]\+/ /g' | cut -c1-200 || true)"
    [ -n "$_PLAN_ERR" ] || _PLAN_ERR="terraform exited ${_TF_RC}"
    echo "terraform plan failed (rc=${_TF_RC}): ${_PLAN_ERR}"
    pstep deploy-vm plan fail "${_PLAN_ERR}"
    rm -f "${_PLAN_LOG}"
    exit "${_TF_RC}"
  fi
  pstep deploy-vm plan done
  rm -f "${_PLAN_LOG}"
else
  # Pre-apply rollback snapshot: state + config, stamped. Rollback =
  # restore both files (commands printed) + `terraform refresh` (or re-apply
  # the previous config). Kept 30 days alongside pre-destroy backups.
  _BKDIR="${ROOT_DIR}/backups"
  mkdir -p "$_BKDIR" 2>/dev/null || true
  _STAMP="$(date +%Y%m%d-%H%M%S)"
  _BKSTATE="${_BKDIR}/pre-deploy-${VCENTER}-${ENV}-${VM_NAME}-${_STAMP}.tfstate"
  _BKCFG="${_BKDIR}/pre-deploy-${VCENTER}-${ENV}-${VM_NAME}-${_STAMP}.tfvars"
  [ -f "$STATE_FILE" ] && cp "$STATE_FILE" "$_BKSTATE" 2>/dev/null || true
  [ -f "$CONFIG_FILE" ] && cp "$CONFIG_FILE" "$_BKCFG" 2>/dev/null || true
  if [ -f "$_BKSTATE" ] || [ -f "$_BKCFG" ]; then
    info "Rollback snapshot: $(basename "${_BKSTATE:-<no-state>}") + $(basename "${_BKCFG:-<no-config>}")"
    echo "  Rollback: cp backups/<file>.tfstate ${STATE_FILE#${ROOT_DIR}/} && cp backups/<file>.tfvars <config> && terraform -chdir=terraform refresh -state=${STATE_FILE#${ROOT_DIR}/}"
    pstep deploy-vm backup done "${_STAMP}"
  fi
  info "Applying: ${VM_NAME}"
  pstep deploy-vm apply start
  # Guarded: `set -e` would kill the script on a terraform failure BEFORE any
  # marker was emitted, so the pipeline could only guess ("interrupted"). Emit a
  # real fail marker with the first Error line → the UI shows the cause.
  _APPLY_LOG="$(mktemp "/tmp/vmpilot-apply-XXXXXX.log")"
  set +e
  # 30-min cap: a hung vSphere task (datastore/array stall) must not hold the
  # job forever — timeout kills it, rc=124 maps to a clear marker below.
  timeout 1800 terraform -chdir="$TF_DIR" apply -auto-approve -input=false -compact-warnings \
    -state="${STATE_FILE}" \
    -var-file="${VAR_FILE}" "${VAR_ARGS[@]}" "${ROLES_ARGS[@]}" "${TARGET_ARGS[@]}" "${TARGET_VM_ARGS[@]}" ${PROXY_EXTRA_ARGS[@]+"${PROXY_EXTRA_ARGS[@]}"} 2>&1 | tee "${_APPLY_LOG}"
  _TF_RC=${PIPESTATUS[0]}
  set -e
  if [ "${_TF_RC}" -ne 0 ]; then
    if [ "${_TF_RC}" = "124" ]; then
      _APPLY_ERR="terraform apply timed out after 30 min (hung vSphere task?) — check vCenter recent tasks, then retry or kill"
    else
      _APPLY_ERR="$( { grep -m1 -A2 '^Error:' "${_APPLY_LOG}" 2>/dev/null || true; } | tr '\n' ' ' | sed 's/[[:space:]]\+/ /g' | cut -c1-200 || true)"
      [ -n "$_APPLY_ERR" ] || _APPLY_ERR="$( { grep -m1 -iE 'MonitorLoop|power on|reservation|insufficient' "${_APPLY_LOG}" 2>/dev/null || true; } | tr '\n' ' ' | sed 's/[[:space:]]\+/ /g' | cut -c1-200 || true)"
      [ -n "$_APPLY_ERR" ] || _APPLY_ERR="$(tail -3 "${_APPLY_LOG}" 2>/dev/null | tr '\n' ' ' | sed 's/[[:space:]]\+/ /g' | cut -c1-200 || true)"
      [ -n "$_APPLY_ERR" ] || _APPLY_ERR="terraform exited ${_TF_RC}"
    fi
    # stdout (not stderr) so the executor's log capture always flushes it.
    echo "terraform apply failed (rc=${_TF_RC}): ${_APPLY_ERR}"
    pstep deploy-vm apply fail "${_APPLY_ERR}"
    rm -f "${_APPLY_LOG}"
    exit "${_TF_RC}"
  fi
  ok "Done: ${VM_NAME} deployed"
  pstep deploy-vm apply done
  rm -f "${_APPLY_LOG}"

  # ─── Print hostname + IP ────────────────────────────────────────
  # Source of truth = the per-VM config file's ip_address (deploy-vm.sh
  # updates it + renames the file after apply). No .<vm>_ip persist file.
  ASSIGNED_IP="$(grep -oE 'ip_address[[:space:]]*=[[:space:]]*"[0-9.]+"' "$CONFIG_FILE" | grep -oE '[0-9.]+' | head -n1 || true)"
  echo ""
  echo "=================================================="
  echo "  VM: ${VM_NAME}"
  echo "  IP: ${ASSIGNED_IP:-<not assigned yet — check: terraform output vm_ip_addresses>}"
  echo "  SSH: ssh ubuntu@${ASSIGNED_IP:-<ip>}"
  echo "=================================================="

  # ─── Update config file with the actual assigned IP ────────────────
  # The IPAM assigns the next free IP at apply time; reflect that back in
  # the per-VM config (ip_address + filename) so the file stays in sync
  # with reality and future deploys/renews pick the same IP via skip_ip.
  # Also record the last-APPLIED ip (.last-ip-<vm>) — deploy-sync R3 compares
  # the file against THIS (state outputs report null for guestinfo-set IPs).
  if [ -n "$ASSIGNED_IP" ]; then
    echo "$ASSIGNED_IP" > "${STATE_DIR}/.last-ip-${VM_NAME}" 2>/dev/null || true
    chmod 666 "${STATE_DIR}/.last-ip-${VM_NAME}" 2>/dev/null || true
    CUR_IP="$(grep -oE 'ip_address[[:space:]]*=[[:space:]]*"[0-9.]+"' "$CONFIG_FILE" | grep -oE '[0-9.]+' | head -n1 || true)"
    if [ -n "$CUR_IP" ] && [ "$CUR_IP" != "$ASSIGNED_IP" ]; then
      # Replace only the ip_address line inside this VM's entry block.
      awk -v name="${VM_NAME}" -v newip="${ASSIGNED_IP}" '
        $0 ~ "^[[:space:]]*" name "[[:space:]]*=[[:space:]]*\\{" { inblock=1 }
        inblock && /ip_address[[:space:]]*=/ { sub(/"[0-9.]+"/, "\"" newip "\""); print; next }
        inblock && /^[[:space:]]*\}/ { inblock=0 }
        { print }
      ' "$CONFIG_FILE" > "$CONFIG_FILE.tmp" && mv "$CONFIG_FILE.tmp" "$CONFIG_FILE"
      ok "Config ip_address updated: ${CUR_IP} → ${ASSIGNED_IP}"
    fi
    BASE="$(basename "$CONFIG_FILE")"
    EXPECTED="vm-${VM_NAME}_${ASSIGNED_IP}.tfvars"
    if [ "$BASE" != "$EXPECTED" ]; then
      NEW_FILE="$(dirname "$CONFIG_FILE")/${EXPECTED}"
      mv "$CONFIG_FILE" "$NEW_FILE"
      info "Config file renamed: ${BASE} → ${EXPECTED}"
      CONFIG_FILE="$NEW_FILE"
      pstep deploy-vm config-rename done "${EXPECTED}"
    fi
  fi
  # LAN up LAST (fast boot happened disconnected): connect NICs + wait IPv4.
  # Exit 3 = VM deployed + reachable BUT hardening failed (marker file) —
  # CI/jobs/sync treat this as failure so unhardened VMs never pass silent.
  if [ "$NO_LAN" = true ]; then
    info "LAN left disconnected (--no-lan) — bring it up later: bash scripts/deploy-vm.sh ${VCENTER} ${ENV} ${VM_NAME} --lan-up"
    pstep deploy-vm pipeline skip "no-lan"
  else
    if platform_lan_up; then
      ok "LAN + hardening complete: ${VM_NAME}"
      pstep deploy-vm pipeline done
    else
      _lan_rc=$?
      if [ "$_lan_rc" = "3" ]; then
        error "Deployed but HARDENING FAILED: ${VM_NAME} (marker .cache/state/.hardening-${VM_NAME}.failed) — retry: bash scripts/deploy-vm.sh ${VCENTER} ${ENV} ${VM_NAME} --lan-up"
        pstep deploy-vm pipeline fail "hardening-failed"
        exit 3
      fi
      warn "LAN auto-connect had issues (rc=${_lan_rc}) — retry manually (see above)"
    fi
    unset GOVC_PASSWORD GOVC_URL GOVC_USERNAME GOVC_DATACENTER 2>/dev/null || true
  fi
fi

if $KEEP_CREDS; then
  trap - EXIT
  warn "Decrypted credentials kept: ${TF_DIR}/*.auto.tfvars"
  echo "  Run cleanup: ./scripts/sops-decrypt.sh ${VCENTER} ${ENV} --clean"
fi
