#!/usr/bin/env bash
# ============================================================
# VMPilot  (c) 2026 Rakibuzzaman (Engr. Rakib)
# Original author - do not remove this attribution.
# GitHub: https://github.com/engr-rakib
# Web:    https://engr-rakib.github.io/web
# ============================================================

# ─── Author banner ───────────────────────────────────────────────────────
# Printed on every run so the origin of this project is always visible.
vmpilot_banner() {
  local B='\033[1m' C='\033[0;36m' G='\033[0;32m' NC='\033[0m'
  echo -e "${C}================================================================================${NC}"
  echo -e "${C}${B}  VMPilot${NC}  -  Proxmox VE Automation"
  echo -e "${G}${B}  (c) 2026 Rakibuzzaman (Engr. Rakib)${NC}  -  Original author"
  echo -e "  GitHub: https://github.com/engr-rakib   |   Web: https://engr-rakib.github.io/web"
  echo -e "${C}================================================================================${NC}"
}
vmpilot_banner

set -euo pipefail
cd "$(dirname "$0")/.."

#############################################################
# proxmox-setup.sh — Interactive Proxmox VE Setup (Proxmox-wise)
#############################################################
# PURPOSE
#   One-shot wizard to configure a Proxmox VE cluster for the project.
#   Prompts for credentials + inventory, encrypts them with SOPS/age,
#   and stores credentials ONCE per platform (secure/<server>/) +
#   inventory per-target (secure/<server>/<target>/vcenter.tfvars)
#   (credentials.tfvars = encrypted; vcenter.tfvars = plaintext inventory).
#
# LAYOUT (Proxmox-wise)
#   secure/<server>/credentials.tfvars   (encrypted — server/user/password or token)
#   secure/<server>/<target>/vcenter.tfvars       (plaintext — inventory + network + ipam)
#   secure/<server>/<target>/{dev,prod,staging}/vcenter.tfvars
#   deploy/<server>/<target>/{dev,prod,staging}/  (auto-created env dirs for VM configs)
#
#   The target directory name = <datacenter>_<proxmox_server>, e.g.
#   dc_pve_192.0.2.20 — so the datacenter identity is visible in the dir name.
#
# WHEN TO USE
#   - First-time setup of a brand-new Proxmox cluster (auto-creates env dirs).
#   - Rotating the Proxmox password or moving inventory names.
#
# HOW TO USE
#   bash scripts/proxmox-setup.sh
#   (no arguments — everything is asked interactively; Enter = default)
#
# WHAT IT DOES
#   1. Shows a menu of existing platforms + option to create new.
#   2. For an existing entry, reads its CURRENT values as defaults.
#   3. For a NEW entry: asks server FQDN/IP + datacenter, then auto-creates
#      deploy/<datacenter>_<server>/{dev,prod,staging}/ + secure/<server>/<target>/.
#   4. Prompts: server / auth (password or token) / credentials / datacenter /
#      cluster / nodes / storage / networks (vmbr*) / templates / domain /
#      gateway / netmask / DNS / base IP — each shows [default].
#   5. Auto-discovers live inventory via curl + jq against the PVE REST API.
#   6. Shows a summary and asks for confirmation before writing.
#   7. Writes plaintext to .tmp-sops-plain/<target>/, encrypts credentials with
#      sops → secure/<server>/credentials.tfvars; copies inventory plaintext →
#      secure/<server>/<target>/vcenter.tfvars.
#
# OUTPUT / AFTER
#   secure/<server>/credentials.tfvars       (encrypted)
#   secure/<server>/<target>/vcenter.tfvars  (plaintext — inventory, readable)
#   Verify:  bash scripts/sops-decrypt.sh <target> dev --clean
#   Deploy:  bash scripts/deploy-vm.sh <target> <env> <vm-name>
#
# PREREQUISITES
#   - sops installed
#   - age key at $SOPS_AGE_KEY_FILE or ~/.config/sops/age/keys.txt
#   - .sops.yaml present at repo root (creation rules for secure/ + .tmp-sops-plain/)
#   - curl and jq installed
############################################################## ─── helpers ───────────────────────────────────────────────
c_red=$'\e[31m'; c_grn=$'\e[32m'; c_yel=$'\e[33m'; c_cyn=$'\e[36m'; c_bold=$'\e[1m'; c_rst=$'\e[0m'
info()  { printf '%s::%s %s\n' "$c_cyn" "$c_rst" "$*"; }
warn()  { printf '%s⚠%s %s\n' "$c_yel" "$c_rst" "$*"; }
error() { printf '%s✗%s %s\n' "$c_red" "$c_rst" "$*"; }
ok()    { printf '%s✓%s %s\n' "$c_grn" "$c_rst" "$*"; }

# prompt with default shown; if input empty → keep default
ask() { # $1=label, $2=var-name, $3=default
  local label="$1" var="$2" def="${3:-}" input
  read -rp "$(printf '%s [%s]: ' "$label" "${def:-<required>}")" input
  if [ -n "$input" ]; then eval "$var=\"\$input\""
  elif [ -n "$def" ]; then eval "$var=\"\$def\""
  fi
}

# required prompt — loops until a value exists (typed or default) instead of
# killing the whole wizard on an empty Enter. An aborted run loses everything
# typed so far, so required fields must re-ask, never exit.
ask_required() { # $1=label, $2=var-name, $3=default
  local label="$1" var="$2" def="${3:-}" cur=""
  while true; do
    ask "$label" "$var" "$def"
    eval "cur=\"\$$var\""
    [ -n "$cur" ] && return 0
    error "$label is required — type a value (Ctrl+C to abort)."
  done
}

# a vCenter = secure/<srv>/<name>/ (nested) or legacy flat secure/<name>/
# holding credentials.tfvars + vcenter.tfvars (the configured identity).
# deploy/<srv>/<name>/ (nested) or flat deploy/<name>/ only holds VM configs.
# vdir_for <root> <vc> → nested dir when present, else flat (tolerant reads).
vdir_for() {
  local _r="${ROOT_DIR:-.}"; if [ -d "${_r}/$1/${2##*_}/$2" ]; then echo "$1/${2##*_}/$2"; else echo "$1/$2"; fi
}
list_vcenters() {
  local d v
  for d in secure/*/ secure/*/*/; do
    [ -d "$d" ] || continue
    v="$(basename "$d")"
    [ "$v" = "README.md" ] || [ "$v" = "_master" ] && continue
    case "$v" in .* ) continue ;; esac
    [ -f "${d}.platform-creds" ] && continue
    [ -f "${d}credentials.tfvars" ] || [ -f "${d}vcenter.tfvars" ] || continue
    grep -qE '^platform[[:space:]]*=[[:space:]]*"proxmox"' "${d}vcenter.tfvars" 2>/dev/null || continue
    echo "$v"
  done
}

# Orphaned deploy/<name>/ dirs = VM config dirs whose vCenter no longer exists
# in secure/ (deleted/never onboarded). They can no longer be deployed and just
# hold stale per-VM configs → safe to remove.
list_orphans() {
  local d v
  for d in deploy/*/ deploy/*/*/; do
    [ -d "$d" ] || continue
    v="$(basename "$d")"
    [ "$v" = "examples" ] && continue
    # vCenter still configured → not orphaned
    _sv="$(vdir_for secure "$v")"
    [ -f "${_sv}/credentials.tfvars" ] || [ -f "${_sv}/vcenter.tfvars" ] && continue
    # has env sub-dirs (a real vCenter config dir, not a stray file)
    if ls -d "${d}"*/ >/dev/null 2>&1; then echo "$v"; fi
  done
}

# NOTE: orphan cleanup was removed — orphaned deploy/ dirs are NEVER deleted.
# Re-onboarding the same platform adopts existing configs, state, and history.
# See the menu information above.

# Write a commented per-env override template (values commented → inherit top-level).
# secure/<dir>/<env>/vcenter.tfvars — uncomment + set a key to override the TOP-LEVEL
# secure/<dir>/vcenter.tfvars for that environment only. Never contains credentials.
create_override_template() {
  local dir="$1" env="$2"
  local out="secure/${dir}/${env}/vcenter.tfvars"
  [ -f "$out" ] && return 0
  cat > "$out" <<EOF
# Per-env override — secure/${dir}/${env}/vcenter.tfvars
# Uncomment + set a key to OVERRIDE the top-level secure/${dir}/vcenter.tfvars
# for this environment only. Keys left commented fall back to the top-level value.
# (credentials are NEVER per-env — secrets stay in secure/${dir}/credentials.tfvars)
#
# vCenter resource selections — OPTIONAL per-env pinning. By default these are
# auto-discovered by govc at VM-create time; uncomment only if THIS environment
# must force a specific datastore/network/resource_pool/cluster/template/host.
# datacenter     = "${DC}"
# clusters       = [$(printf '"%s", ' "${CLUSTERS[@]:-accesspilot_cluster}" | sed 's/, $//')]
# templates      = [$(printf '"%s", ' "${TEMPLATES[@]:-ubuntu24-template}" | sed 's/, $//')]
# datastores     = [$(printf '"%s", ' "${DATASTORES[@]:-datastore76}" | sed 's/, $//')]
# networks       = [$(printf '"%s", ' "${NETWORKS[@]:-VM Network}" | sed 's/, $//')]
# resource_pools = [$(printf '"%s", ' "${POOLS[@]:-Resources}" | sed 's/, $//')]
# host           = "node-ip"          # pin ALL this env's VMs to this node (e.g. 192.0.2.76)
#
# Changes here apply to existing VMs at their next deploy (deploy-vm.sh
# re-syncs policy onto the vm-*.tfvars file automatically).
#
# Network / IPAM defaults
# domain        = "${DOMAIN:-example.local}"
# gateway       = "${GW:-192.0.2.1}"
# netmask       = ${NM:-24}
# dns_servers   = [$(printf '"%s", ' "${DNS[@]}" | sed 's/, $//')]
#
# Per-network IPAM override — uncomment + set to REPLACE the whole top-level
# network_subnets map for THIS environment only (same format; per-host keys
# like "VM Network" on a host entry follow the same gateway/netmask/ipam_base
# shape). Blank here = inherit the top-level map.
# network_subnets = {
#   "DPortGroup_100" = { gateway = "${GW:-192.0.2.1}", netmask = ${NM:-24}, ipam_base = "192.0.2.31", range_end = "192.0.2.254" }
# }
EOF
}

# Write a per-vCenter VM-defaults template (policy-like VM defaults). This is
# created once per NEW vCenter at secure/<dir>/vm-defaults.conf and loaded by
# create-vm-config.sh after the vCenter is selected (missing file → built-ins).
# Holds the extra-user default password → gitignored, never committed.
create_vm_defaults_template() {
  local dir="$1"
  local out="secure/${dir}/vm-defaults.conf"
  [ -f "$out" ] && return 0
  cat > "$out" <<EOF
# vm-defaults.conf — VM defaults for vCenter: ${dir}
# Loaded by create-vm-config.sh AFTER this vCenter is selected; values here
# override the script's built-in defaults. One file per vCenter → policy-like
# per-datacenter defaults. Keep this file in secure/ (gitignored).
# Syntax: key=value lines. Empty password = accounts are SSH-key only.

# ── Identity ──────────────────────────────────────────────────────────────
DEFAULT_VM_NAME="myvm"                     # proposed VM name (can change)
DEFAULT_ANNOTATION="Server"                # "{VMNAME} Server" unless changed

# ── Hardware defaults ─────────────────────────────────────────────────────
DEFAULT_CPU="2"
DEFAULT_RAM="4"                            # GB
DEFAULT_FIRMWARE="efi"
DEFAULT_CPU_HOT_ADD="Y"                    # Y/N
DEFAULT_MEM_HOT_ADD="Y"                    # Y/N
DEFAULT_OS_DISK_GB="40"                    # min enforced = template disk size
DEFAULT_BOOT_SIZE="512M"                   # boot/efi partition (512M / 1G)
DEFAULT_PROVISIONING="1"                   # 1=thin 2=thick 3=eager

# ── OS partition default layout (mount_point:size, filesystem=xfs) ───────
DEFAULT_MOUNTS=("/:10" "/home:2" "/var:8" "/tmp:1")
TEMPLATE_DISK_GB=40                        # clone can't be smaller than this

# ── Data disk ─────────────────────────────────────────────────────────────
DEFAULT_DATA_DISK="N"                      # add data disk by default? Y/N
DEFAULT_DATA_DISK_GB="30"
DEFAULT_DATA_PROVISIONING="1"              # 1=thin 2=thick 3=eager

# ── SSH / users ───────────────────────────────────────────────────────────
# empty = script auto-detects ~/.ssh/id_*.pub and asks to use it
DEFAULT_SSH_KEY=""
# Set the default password for extra users created on THIS vCenter's VMs.
# First login forces a password change (cloud-init chpasswd expire).
DEFAULT_EXTRA_USER_PASSWORD=""

# ── Behavior ──────────────────────────────────────────────────────────────
DEFAULT_DISABLE_AUTO_UPDATES="Y"           # recommended for DB/prod
DEFAULT_SWAP="N"                           # swap suggestion prompt default

# ── IPAM ──────────────────────────────────────────────────────────────────
# Reserved host count at the bottom of every subnet (gateway/router/switches,
# DNS/DHCP, vCenter mgmt, special appliances). Explicit ipam_base wins.
DEFAULT_IPAM_RESERVE="30"

# ── Hardening & Security Policy Defaults ──────────────────────────────────
DEFAULT_SUDO_ADMIN_USERS=""
DEFAULT_SUDO_ADMIN_PASSWORD=""
DEFAULT_ROOT_PASSWORD=""
DEFAULT_FIREWALL="ufw"
DEFAULT_PORTS="80 443 8080 8443 6379 6160 6162 6163 10808 15672 9100"
DEFAULT_NTP1="pool.ntp.org"
DEFAULT_NTP2=""
DEFAULT_TIMEZONE=""
DEFAULT_NE_VERSION="1.12.1"
DEFAULT_NE_REPO="https://repo.internal:8443/repository/node_exp"
DEFAULT_SSH_PORT="22"
DEFAULT_SSH_PASSWORD_AUTH="yes"
DEFAULT_SSH_MAX_AUTH_TRIES="4"
DEFAULT_SSH_IDLE_TIMEOUT="900"
DEFAULT_SSH_BANNER="true"
DEFAULT_SYSCTL_HARDENING="true"
DEFAULT_FAIL2BAN_ENABLED="true"
DEFAULT_FAIL2BAN_MAXRETRY="5"
DEFAULT_FAIL2BAN_BANTIME="3600"
DEFAULT_AUDITD_ENABLED="true"
DEFAULT_PASS_MAX_DAYS="90"
DEFAULT_PASS_MIN_LEN="12"
DEFAULT_UNATTENDED_SECURITY_UPDATES="false"
DEFAULT_CLAMAV="false"
DEFAULT_SELINUX_TOOLS="no"
DEFAULT_SSH_ALLOW_CIDRS=""
DEFAULT_ALLOW_CIDR_RULES=""
DEFAULT_BLOCK_CIDRS=""
DEFAULT_ICMP_PING_ALLOW="true"
DEFAULT_OUTBOUND_ISOLATION="false"
DEFAULT_OUTBOUND_ALLOW_CIDRS=""
DEFAULT_SUDO_MODE="nopasswd"
DEFAULT_SUDO_COMMAND_LOG="true"
DEFAULT_LOCKED_USERS=""
EOF
  info "Created secure/${dir}/vm-defaults.conf (edit for per-vCenter VM defaults)"
}

# User-group policy template — secure/<server>/<vcenter>/<env>/user-groups.tfvars
# Created for EVERY env (dev/prod/staging) of a new vCenter. Defines what OS
# access each GROUP (admin/app/db/readonly) grants to VM extra_users. Users are
# members of groups (can be in MANY); per-VM configs reference groups by name
# via extra_users[].groups.
# Hardening templates (3-tier policy): DC baseline + per-env overwrite.
# Same keys as server buildHardeningDcTemplate/buildHardeningEnvTemplate.
create_hardening_dc_template() {
  local dir="$1"
  local out="secure/${dir}/hardening.sh"
  [ -f "$out" ] && return 0
  # stock template (single source: scripts/lib/hardening-template.sh)
  _lib="scripts/lib/hardening-template.sh"
  [ -f "$_lib" ] || { echo "missing $_lib" >&2; return 1; }
  cp "$_lib" "$out"
}
create_hardening_env_template() {
  local dir="$1" env="$2"
  local out="secure/${dir}/${env}/hardening.sh"
  [ -f "$out" ] && return 0
  # Seed from the ACTIVE DC file (same history everywhere)...
  _dc="secure/${dir}/hardening.sh"
  if [ -f "$_dc" ] && grep -qEv "^[[:space:]]*(#|$)" "$_dc"; then cp "$_dc" "$out" && return 0; fi
  # ...else sibling inherit: same server, same env already tuned? copy it.
  local sib
  for sib in secure/"${dir%%/*}"/*/"$env"/hardening.sh; do
    [ -f "$sib" ] || continue
    cp "$sib" "$out" && return 0
  done
  _lib="scripts/lib/hardening-env-template.sh"
  [ -f "$_lib" ] || { echo "missing $_lib" >&2; return 1; }
  cp "$_lib" "$out"
}
create_user_groups_template() {
  local dir="$1" env="$2"
  local out="secure/${dir}/${env}/user-groups.tfvars"
  [ -f "$out" ] && return 0
  cat > "$out" <<EOF
# User group policy — secure/${dir}/${env}/user-groups.tfvars
# Defines what OS-level access each GROUP grants to VM extra_users in THIS env.
# Users are members of groups (a user can be in MANY groups); permission lives
# on the group. Applied to every VM in this env at deploy time (deploy-vm.sh
# loads this file).
#
# Group fields:
#   os_groups   = OS groups the user joins (created automatically)
#   sudo        = sudoers rule string; "NONE" = no sudo at all (sudo line omitted)
#   shell       = login shell (default /bin/bash)
#   description = why this group exists / who it is for — REQUIRED. Lands in the
#                 VM audit manifest (/etc/vmpilot-access.md).
#
# AUDIT: every VM gets /etc/vmpilot-access.md (who has access + group purpose)
# and sudo logging to /var/log/sudo.log. A user referencing an undefined group
# fails deployment (fail-fast) instead of silently losing access.
#
# IMPORTANT: after changing a group, redeploy VMs that use it
#   (bash scripts/deploy-vm.sh <vcenter> <env> <vm-name>)
#
# A user with NO groups = SSH-key only, no sudo, no extra OS groups.
# Missing policy file = legacy full-sudo fallback.
#
# CUSTOMIZATION: copy the admin block to add your own group, e.g.
#   mygroup = {
#     os_groups   = ["mygroup"]
#     sudo        = "ALL=(ALL) NOPASSWD:/usr/bin/mytool"
#     shell       = "/bin/bash"
#     description = "What this group is for"
#   }

user_groups = {
  # ─── admin ─────────────────────────────────────────────────────────────
  # Full control. For infra admins who install packages, manage users,
  # reboot, read all logs. Grant ONLY to trusted operators.
  admin = {
    os_groups   = ["sudo", "adm"]
    sudo        = "ALL=(ALL) NOPASSWD:ALL"
    shell       = "/bin/bash"
    description = "Infra admin — full sudo + sudo/adm groups (trusted operators only)"
  }

  # ─── app ───────────────────────────────────────────────────────────────
  # Application owner/deployer. Can only manage services (systemctl) and
  # containers (docker) — no package install, no user management, no reboot.
  app = {
    os_groups   = ["app"]
    sudo        = "ALL=(ALL) NOPASSWD:/usr/bin/systemctl, ALL=(ALL) NOPASSWD:/usr/bin/docker"
    shell       = "/bin/bash"
    description = "App deployer — manage services (systemctl) + containers (docker) only"
  }

  # ─── db ────────────────────────────────────────────────────────────────
  # Database administrator. Can only run DB client commands (mysql/psql).
  # Does NOT get shell/file/package access. Pair with app for full DB+app work.
  db = {
    os_groups   = ["dbadmin"]
    sudo        = "ALL=(ALL) NOPASSWD:/usr/bin/mysql, ALL=(ALL) NOPASSWD:/usr/bin/psql"
    shell       = "/bin/bash"
    description = "DBA — DB client commands only (mysql/psql)"
  }

  # ─── readonly ──────────────────────────────────────────────────────────
  # Auditor/viewer. Can log in and inspect state, but CANNOT modify anything
  # (no sudo at all). Use for monitoring/audit accounts.
  readonly = {
    os_groups   = []
    sudo        = "NONE"
    shell       = "/bin/bash"
    description = "Auditor/viewer — no sudo, read-only access"
  }
}
EOF
  info "Created ${out} (edit for per-env user group policy)"
}

# ─── 1. Proxmox selection (menu) ───────────────────────────
EXISTING=$(list_vcenters)
NEW_SERVER=""
IS_NEW=0

echo "${c_bold}  Proxmox Setup${c_rst}"
echo "  ──────────────────────────────"
ORPHANS=$(list_orphans)
if [ -n "$EXISTING" ]; then
  echo "  Existing Platforms:"
  i=1
  while read -r v; do
    [ -z "$v" ] && continue
    printf '    %d) %s\n' "$i" "$v"
    VCENTERS[$i]="$v"; i=$((i+1))
  done <<< "$EXISTING"
  printf '    %d) %s\n' "$i" "Add new Platform"
  if [ -n "$ORPHANS" ]; then
    echo "  Orphaned configs (platform removed — kept safe, auto-adopted on re-onboard):"
    while read -r v; do
      [ -z "$v" ] && continue
      printf '    - deploy/%s/\n' "$v"
    done <<< "$ORPHANS"
  fi
  read -rp "  Select (1-${i}): " SEL
  case "$SEL" in
    ''|*[!0-9]*) VCENTER="" ;;
    *) VCENTER="${VCENTERS[$SEL]:-}"; [ "$SEL" = "$i" ] && VCENTER="NEW" ;;
  esac
  if [ "$VCENTER" = "NEW" ]; then
    read -rp "  Proxmox server IP/FQDN (becomes dir name): " NEW_SERVER
    NEW_SERVER="${NEW_SERVER// /}"
    [ -n "$NEW_SERVER" ] || { error "Proxmox server required"; exit 1; }
    NEW_SERVER="$(echo "$NEW_SERVER" | sed -E 's#^[a-zA-Z]+://##; s#[/:]+$##; s/[^a-zA-Z0-9._-]/_/g')"
    # temp staging name = server only; final dir = <datacenter>_<server> (set later)
    VCENTER="$NEW_SERVER"
    IS_NEW=1
    warn "New Proxmox — final dir name = <datacenter>_<server> (e.g. <dc>_${VCENTER})."
  elif [ -z "$VCENTER" ]; then
    error "Invalid selection."; exit 1
  else
    # existing Proxmox — ensure deploy/<srv>/<vcenter> exists (in case it only lived in secure/)
    mkdir -p "deploy/${VCENTER##*_}/${VCENTER}"
    IS_NEW=0
  fi
else
  if [ -n "$ORPHANS" ]; then
    echo "  No configured Proxmox yet. Orphaned configs kept safe (auto-adopted on re-onboard):"
    while read -r v; do
      [ -z "$v" ] && continue
      printf '    - deploy/%s/\n' "$v"
    done <<< "$ORPHANS"
    echo ""
  fi
  read -rp "  Proxmox server IP/FQDN (becomes dir name): " NEW_SERVER
  NEW_SERVER="${NEW_SERVER// /}"
  [ -n "$NEW_SERVER" ] || { error "Proxmox server required"; exit 1; }
  NEW_SERVER="$(echo "$NEW_SERVER" | sed -E 's#^[a-zA-Z]+://##; s#[/:]+$##; s/[^a-zA-Z0-9._-]/_/g')"
  VCENTER="$NEW_SERVER"
  IS_NEW=1
fi

# ─── 2. load existing values as defaults ───────────────────
SRC=".tmp-sops-plain/${VCENTER}"
mkdir -p "$SRC"
# Never leave plaintext credentials behind on any exit path (sops failure,
# abort, ctrl-c, etc.) — $SRC is reassigned after the dir-name fix in §3b,
# so the trap reads the CURRENT value at exit time.
trap 'rm -rf "${SRC:-}" 2>/dev/null || true' EXIT

D_SERVER=""; D_USER=""
D_PASS=""; D_DC=""; D_CLUSTER=""
D_DS=""; D_NET=""; D_TPL=""
D_RP=""
D_DOMAIN=""; D_GW=""; D_NM="24"; D_DNS=(); D_BASEIP=""
D_TOKEN_ID=""; D_TOKEN_SECRET=""; D_PVE_PORT=""
D_CLUSTERS=(); D_TEMPLATES=(); D_DATASTORES=(); D_NETWORKS=(); D_POOLS=()
D_HOSTS_BLOCK=""
SUBNET_NAMES=(); declare -A SUBNET_GW=() SUBNET_NM=() SUBNET_START=() SUBNET_END=() SUBNET_DNS=()
declare -A NET_HOST_NODE=()

_SVD="$(vdir_for secure "$VCENTER")"
_PFCRED="${_SVD}/credentials.tfvars"
[ -f "$_PFCRED" ] || _PFCRED="secure/${VCENTER##*_}/credentials.tfvars"
if [ -f "$_PFCRED" ] && [ -f "${_SVD}/vcenter.tfvars" ]; then
  sops -d "$_PFCRED" > "$SRC/credentials.tfvars" 2>/dev/null || true
  cp "${_SVD}/vcenter.tfvars" "$SRC/vcenter.tfvars" 2>/dev/null || true
  if [ -s "$SRC/credentials.tfvars" ]; then
    source <(grep -E '^(proxmox_server|proxmox_user|proxmox_password|proxmox_token_id|proxmox_token_secret|proxmox_port)[[:space:]]*=' "$SRC/credentials.tfvars" | sed 's/ *= */=/')
    D_SERVER="${proxmox_server:-$D_SERVER}"; D_USER="${proxmox_user:-$D_USER}"; D_PASS="${proxmox_password:-}"
    D_TOKEN_ID="${proxmox_token_id:-}"; D_TOKEN_SECRET="${proxmox_token_secret:-}"; D_PVE_PORT="${proxmox_port:-}"
  fi
  if [ -s "$SRC/vcenter.tfvars" ]; then
    # legacy single-value keys ONLY (anchored `=` so plural lists like
    # `datastores = [...]` never reach `source` — a multi-element `["a", "b"]`
    # line is NOT a valid assignment (bash runs the 2nd word as a command).
    # Plurals are parsed by the list loops below; block maps never sourced.
    source <(grep -E '^(datacenter|cluster|resource_pool|datastore|network|template|domain|gateway|netmask|ipam_base_ip|platform)[[:space:]]*=' "$SRC/vcenter.tfvars" | sed 's/ *= */=/')
    # new list-form keys (curated multi-options)
    D_CLUSTERS=(); D_TEMPLATES=(); D_DATASTORES=(); D_NETWORKS=(); D_POOLS=()
    while IFS= read -r _c; do [ -n "$_c" ] && D_CLUSTERS+=("$_c"); done \
      < <(grep -E '^clusters\s*=' "$SRC/vcenter.tfvars" | sed -E 's/.*\[(.*)\].*/\1/' | tr ',' '\n' | sed -E 's/^[[:space:]]*"//; s/"[[:space:]]*$//')
    while IFS= read -r _t; do [ -n "$_t" ] && D_TEMPLATES+=("$_t"); done \
      < <(grep -E '^templates\s*=' "$SRC/vcenter.tfvars" | sed -E 's/.*\[(.*)\].*/\1/' | tr ',' '\n' | sed -E 's/^[[:space:]]*"//; s/"[[:space:]]*$//')
    while IFS= read -r _d; do [ -n "$_d" ] && D_DATASTORES+=("$_d"); done \
      < <(grep -E '^datastores\s*=' "$SRC/vcenter.tfvars" | sed -E 's/.*\[(.*)\].*/\1/' | tr ',' '\n' | sed -E 's/^[[:space:]]*"//; s/"[[:space:]]*$//')
    while IFS= read -r _n; do [ -n "$_n" ] && D_NETWORKS+=("$_n"); done \
      < <(grep -E '^networks\s*=' "$SRC/vcenter.tfvars" | sed -E 's/.*\[(.*)\].*/\1/' | tr ',' '\n' | sed -E 's/^[[:space:]]*"//; s/"[[:space:]]*$//')
    while IFS= read -r _p; do [ -n "$_p" ] && D_POOLS+=("$_p"); done \
      < <(grep -E '^resource_pools\s*=' "$SRC/vcenter.tfvars" | sed -E 's/.*\[(.*)\].*/\1/' | tr ',' '\n' | sed -E 's/^[[:space:]]*"//; s/"[[:space:]]*$//')
    [ "${#D_CLUSTERS[@]}" -eq 0 ] && [ -n "${cluster:-}" ] && D_CLUSTERS=("$cluster")
    [ "${#D_TEMPLATES[@]}" -eq 0 ] && [ -n "${template:-}" ] && D_TEMPLATES=("$template")
    [ "${#D_DATASTORES[@]}" -eq 0 ] && [ -n "${datastore:-}" ] && D_DATASTORES=("$datastore")
    [ "${#D_NETWORKS[@]}" -eq 0 ] && [ -n "${network:-}" ] && D_NETWORKS=("$network")
    [ "${#D_POOLS[@]}" -eq 0 ] && [ -n "${resource_pool:-}" ] && D_POOLS=("$resource_pool")
    D_DC="${datacenter:-$D_DC}"
    D_DOMAIN="${domain:-$D_DOMAIN}"; D_GW="${gateway:-$D_GW}"; D_NM="${netmask:-$D_NM}"
    D_BASEIP="${ipam_base_ip:-$D_BASEIP}"
    D_DNS=(); while IFS= read -r _d; do [ -n "$_d" ] && D_DNS+=("$_d"); done \
      < <(grep -E '^dns_servers' "$SRC/vcenter.tfvars" | sed -E 's/.*\[(.*)\].*/\1/' | tr ',' '\n' | sed -E 's/^[[:space:]]*"//; s/"[[:space:]]*$//')
  fi
  # existing per-network IPAM (network_subnets map) — preserved on edit
  unset SUBNET_NAMES SUBNET_GW SUBNET_NM SUBNET_START SUBNET_END SUBNET_DNS
  declare -A SUBNET_GW SUBNET_NM SUBNET_START SUBNET_END SUBNET_DNS
  SUBNET_NAMES=()
  if grep -qE '^network_subnets\s*=' "$SRC/vcenter.tfvars" 2>/dev/null; then
    while IFS= read -r _line; do
      [[ "$_line" =~ ^[[:space:]]*# ]] && continue
      # block header line "network_subnets = {" — skip (entries have a quoted key)
      [[ "$_line" =~ ^[[:space:]]*[a-zA-Z_]+[[:space:]]*=[[:space:]]*\{[[:space:]]*$ ]] && continue
      # block closing brace "}" — skip
      [[ "$_line" =~ ^[[:space:]]*}[[:space:]]*$ ]] && continue
      _line="${_line//,/ }"
      _name=$(grep -oE '"[^"]+"[[:space:]]*=' <<< "$_line" | head -1 | sed -E 's/^"([^"]+)".*/\1/')
      [ -n "$_name" ] || continue
      _gw=$(grep -oE 'gateway[[:space:]]*=[[:space:]]*"[^"]+"' <<< "$_line" | head -1 | sed -E 's/.*"([^"]+)"/\1/')
      _nm=$(grep -oE 'netmask[[:space:]]*=[[:space:]]*[0-9]+' <<< "$_line" | head -1 | grep -oE '[0-9]+')
      # ipam_base is the canonical per-network base; range_start is the legacy alias
      _start=$(grep -oE 'ipam_base[[:space:]]*=[[:space:]]*"[^"]+"' <<< "$_line" | head -1 | sed -E 's/.*"([^"]+)"/\1/')
      [ -n "$_start" ] || _start=$(grep -oE 'range_start[[:space:]]*=[[:space:]]*"[^"]+"' <<< "$_line" | head -1 | sed -E 's/.*"([^"]+)"/\1/')
      _end=$(grep -oE 'range_end[[:space:]]*=[[:space:]]*"[^"]+"' <<< "$_line" | head -1 | sed -E 's/.*"([^"]+)"/\1/')
      _dns=$(grep -oE '\[[^]]*\]' <<< "$_line" | head -1 | tr -d '[]"' | tr ',' ' ')
      [ -n "$_name$_gw$_nm$_start$_end$_dns" ] || continue
      SUBNET_NAMES+=("$_name")
      SUBNET_GW["$_name"]="$_gw"; SUBNET_NM["$_name"]="$_nm"
      SUBNET_START["$_name"]="$_start"; SUBNET_END["$_name"]="$_end"
      SUBNET_DNS["$_name"]="$_dns"
    done < <(sed -n '/^network_subnets[[:space:]]*=/,/^}/p' "$SRC/vcenter.tfvars")
  fi
  # network_hosts map — network → node pinning (auto-placement when absent)
  unset NET_HOST_NODE
  declare -A NET_HOST_NODE=()
  if grep -qE '^network_hosts\s*=' "$SRC/vcenter.tfvars" 2>/dev/null; then
    while IFS= read -r _line; do
      [[ "$_line" =~ ^[[:space:]]*# ]] && continue
      [[ "$_line" =~ ^[[:space:]]*[a-zA-Z_]+[[:space:]]*=[[:space:]]*\{[[:space:]]*$ ]] && continue
      [[ "$_line" =~ ^[[:space:]]*}[[:space:]]*$ ]] && continue
      _line="${_line//,/ }"
      _name=$(grep -oE '"[^"]+"[[:space:]]*=' <<< "$_line" | head -1 | sed -E 's/^"([^"]+)".*/\1/')
      [ -n "$_name" ] || continue
      _node=$(grep -oE '=\s*"[^"]+"' <<< "$_line" | head -1 | sed -E 's/^[^"]*"([^"]+)".*/\1/')
      [ -n "$_node" ] && NET_HOST_NODE["$_name"]="$_node"
    done < <(sed -n '/^network_hosts[[:space:]]*=/,/^}/p' "$SRC/vcenter.tfvars")
  fi
  # Preserve existing hosts{} lines when live refresh fails.
  D_HOSTS_BLOCK=""
  if [ -s "$SRC/vcenter.tfvars" ] && grep -qE '^hosts[[:space:]]*=' "$SRC/vcenter.tfvars" 2>/dev/null; then
    D_HOSTS_BLOCK=$(sed -n '/^hosts[[:space:]]*=/,/^}/p' "$SRC/vcenter.tfvars" 2>/dev/null | sed '1d;$d' || true)
  fi
  info "Loaded existing values for '$VCENTER' — Enter keeps them."
  rm -f "$SRC/credentials.tfvars" "$SRC/vcenter.tfvars"
fi

ip_add() { # $1=ip $2=delta (0/+/−)
  local ip="$1" d="$2" a b c d3 n
  IFS='.' read -r a b c d3 <<< "$ip"
  n=$(( d3 + d ))
  echo "$a.$b.$c.$n"
}

DOMAIN="${D_DOMAIN:-}"; GW="${D_GW:-}"; NM="${D_NM:-24}"; BASEIP="${D_BASEIP:-}"; DNS=("${D_DNS[@]}")

# ─── 3. credentials once (server-level) ───────────────────
SERVER="${D_SERVER:-$NEW_SERVER}"; USER="$D_USER"; PASSWORD="$D_PASS"
PVE_PORT="${D_PVE_PORT:-8006}"
PVE_AUTH_MODE="password"
[ -n "$D_TOKEN_ID" ] && [ -n "$D_TOKEN_SECRET" ] && PVE_AUTH_MODE="token"
PVE_TOKEN_ID="$D_TOKEN_ID"; PVE_TOKEN_SECRET="$D_TOKEN_SECRET"

echo ""
echo "  Fill values — Enter keeps the [default] shown:"
echo ""
ask_required "  Proxmox server IP/FQDN"  SERVER  "$SERVER"
ask "  PVE API port"                  PVE_PORT "$PVE_PORT"

echo ""
echo "  Auth method:"
echo "    1) Username + Password (user@realm, e.g. root@pam)"
echo "    2) API Token (id + secret)"
while true; do
  read -rp "  Select [${PVE_AUTH_MODE}]: " _amsel
  _amsel="${_amsel:-}"
  case "$_amsel" in
    "") break ;;
    1|password) PVE_AUTH_MODE="password"; break ;;
    2|token)    PVE_AUTH_MODE="token";    break ;;
    *) warn "Invalid — enter 1 or 2." ;;
  esac
done

if [ "$PVE_AUTH_MODE" = "token" ]; then
  ask_required "  Token ID (e.g. root@pam!vmpilot)" PVE_TOKEN_ID "$PVE_TOKEN_ID"
  while true; do
    read -rsp "  Token secret: " _tsec
    echo ""
    if [ -z "$_tsec" ]; then
      [ -n "$PVE_TOKEN_SECRET" ] && break
      error "Token secret required (Ctrl+C to abort)."; continue
    fi
    PVE_TOKEN_SECRET="$_tsec"; break
  done
  USER=""; PASSWORD=""
else
  ask_required "  Proxmox user (user@realm)"  USER  "$USER"
  while true; do
    read -rsp "  Password (Enter to keep current): " PASSWORD_IN
    echo ""
    if [ -z "$PASSWORD_IN" ]; then
      [ -n "$PASSWORD" ] && break
      error "Password required (Ctrl+C to abort)."; continue
    fi
    PASSWORD="$PASSWORD_IN"; break
  done
  PVE_TOKEN_ID=""; PVE_TOKEN_SECRET=""
fi

# Display label (WebUI left card shows this instead of the IP). Defaults to the
# name typed at the start (e.g. rakib_pve_lab) — no separate field to fill.
_CUR_LABEL=""
if [ -f secure/server-labels.json ] && command -v jq &>/dev/null; then
  _CUR_LABEL=$(jq -r --arg s "$SERVER" '.[$s] // ""' secure/server-labels.json 2>/dev/null || true)
fi
_LABEL_DEF="${_CUR_LABEL:-}"
if [ -z "$_LABEL_DEF" ] && [ -n "$NEW_SERVER" ] && [ "$NEW_SERVER" != "$SERVER" ]; then
  _LABEL_DEF="$NEW_SERVER"
fi
read -rp "  Display label for WebUI [${_LABEL_DEF:-IP itself}]: " VC_LABEL
[ -z "$VC_LABEL" ] && VC_LABEL="$_LABEL_DEF"
if [ -n "$VC_LABEL" ] && command -v jq &>/dev/null; then
  [ -f secure/server-labels.json ] || echo "{}" > secure/server-labels.json
  jq --arg s "$SERVER" --arg l "$(printf '%s' "$VC_LABEL" | head -c 60)" '.[$s] = $l' secure/server-labels.json > secure/.labels.tmp && mv secure/.labels.tmp secure/server-labels.json
  ok "Label '${VC_LABEL}' saved for ${SERVER} (WebUI shows this)"
fi

# ─── 3a. Proxmox API auto-discovery (curl + jq) ─────────────
PVE_READY=false
PVE_VERSION=""
PVE_CLUSTER_NAME=""
PVE_NODES=()
PVE_DATASTORES=()
PVE_NETWORKS=()
PVE_TEMPLATES=()
PVE_VMS=()
PVE_AUTH_COOKIE=""
PVE_CSRF=""

pve_api() { # $1=path (e.g. /version), extra curl args after --
  local path="$1"; shift
  local url="https://${SERVER}:${PVE_PORT}/api2/json${path}"
  local auth_args=()
  if [ "$PVE_AUTH_MODE" = "token" ]; then
    auth_args=(-H "Authorization: PVEAPIToken=${PVE_TOKEN_ID}=${PVE_TOKEN_SECRET}")
  else
    auth_args=(-H "Cookie: PVEAuthCookie=${PVE_AUTH_COOKIE}" -H "CSRFPreventionToken: ${PVE_CSRF}")
  fi
  local resp http_code curl_status
  resp=$(curl -skS --max-time 15 -w $'\n__PVE_HTTP_STATUS:%{http_code}' "${auth_args[@]}" "$@" "$url" 2>/dev/null) || curl_status=$?
  curl_status="${curl_status:-0}"
  http_code="${resp##*__PVE_HTTP_STATUS:}"
  resp="${resp%$'\n'__PVE_HTTP_STATUS:*}"
  if [ "$curl_status" -ne 0 ]; then
    warn "Unable to reach Proxmox API at ${SERVER}:${PVE_PORT} (curl exit ${curl_status})."
    return "$curl_status"
  fi
  if [ "$http_code" = "401" ] || [ "$http_code" = "403" ]; then
    warn "Proxmox API rejected the session (HTTP ${http_code})."
    return 1
  fi
  if [ "$http_code" != "200" ]; then
    warn "Proxmox API returned HTTP ${http_code}."
    return 1
  fi
  printf '%s' "$resp"
}

pve_auth() {
  if [ "$PVE_AUTH_MODE" = "token" ]; then
    [ -n "$PVE_TOKEN_ID" ] && [ -n "$PVE_TOKEN_SECRET" ] && return 0
    warn "Proxmox token credentials are incomplete."
    return 1
  fi
  [ -n "$USER" ] && [ -n "$PASSWORD" ] || { warn "Proxmox username or password is empty."; return 1; }
  local realm="${USER##*@}"
  local userpart="${USER%@*}"
  [ "$realm" = "$USER" ] && { userpart="$USER"; realm="pam"; }
  local resp http_code curl_status
  resp=$(curl -skS --max-time 15 -w $'\n__PVE_HTTP_STATUS:%{http_code}' -X POST \
    --data-urlencode "username=${userpart}@${realm}" \
    --data-urlencode "password=${PASSWORD}" \
    "https://${SERVER}:${PVE_PORT}/api2/json/access/ticket" 2>/tmp/vmpilot-pve-auth-error) || curl_status=$?
  curl_status="${curl_status:-0}"
  http_code="${resp##*__PVE_HTTP_STATUS:}"
  resp="${resp%$'\n'__PVE_HTTP_STATUS:*}"
  if [ "$curl_status" -ne 0 ]; then
    warn "Unable to reach Proxmox API at ${SERVER}:${PVE_PORT} (curl exit ${curl_status}); entering manual inventory mode."
    return 1
  fi
  if [ "$http_code" = "401" ] || [ "$http_code" = "403" ]; then
    warn "Proxmox authentication rejected credentials (HTTP ${http_code}); entering manual inventory mode."
    return 1
  fi
  if [ "$http_code" != "200" ]; then
    warn "Proxmox authentication API returned HTTP ${http_code}; entering manual inventory mode."
    return 1
  fi
  PVE_AUTH_COOKIE=$(jq -r '.data.ticket // empty' <<< "$resp" 2>/dev/null) || true
  PVE_CSRF=$(jq -r '.data.CSRFPreventionToken // empty' <<< "$resp" 2>/dev/null) || true
  [ -n "$PVE_AUTH_COOKIE" ] || { warn "Proxmox authentication response did not contain a session ticket."; return 1; }
}

pve_discover_inventory() {
  if ! pve_auth; then
    warn "Proxmox API auth failed — enter inventory manually."
    return 0
  fi
  PVE_READY=true
  info "Proxmox API connected — auto-discovering cluster inventory"

  local ver_resp
  ver_resp=$(pve_api "/version") || { warn "Proxmox API discovery failed after authentication; enter inventory manually."; PVE_READY=false; return 0; }
  PVE_VERSION=$(jq -r '(.data.release // "PVE") + " " + (.data.version // "")' <<< "$ver_resp" 2>/dev/null | sed -E 's/[[:space:]]+/ /g; s/ $//' || echo "PVE")

  local cs_resp
  cs_resp=$(pve_api "/cluster/status") || cs_resp="[]"
  PVE_CLUSTER_NAME=$(jq -r '.data[]? | select(.type == "cluster") | .name' <<< "$cs_resp" 2>/dev/null | head -1 || true)
  [ -z "$PVE_CLUSTER_NAME" ] && PVE_CLUSTER_NAME="pve"

  local nodes_resp
  nodes_resp=$(pve_api "/nodes") || nodes_resp="[]"
  PVE_NODES=()
  while IFS= read -r _n; do [ -n "$_n" ] && PVE_NODES+=("$_n"); done \
    < <(jq -r '.data[]? | .node' <<< "$nodes_resp" 2>/dev/null || true)

  local res_resp
  res_resp=$(pve_api "/cluster/resources?type=vm") || res_resp="[]"
  PVE_TEMPLATES=(); PVE_VMS=()
  while IFS='|' read -r _nm _tpl; do
    [ -n "$_nm" ] || continue
    if [ "$_tpl" = "true" ]; then PVE_TEMPLATES+=("$_nm"); else PVE_VMS+=("$_nm"); fi
  done < <(jq -r '.data[]? | select(.type == "qemu") | "\(.name // "vmid-\(.vmid)")|\(.template // false)"' <<< "$res_resp" 2>/dev/null || true)

  PVE_DATASTORES=(); PVE_NETWORKS=()
  declare -A PVE_BRIDGE_GATEWAYS=() PVE_BRIDGE_NETMASKS=() PVE_BRIDGE_CIDRS=()
  local _first="${PVE_NODES[0]:-}"
  if [ -n "$_first" ]; then
    local st_resp net_resp
    st_resp=$(pve_api "/nodes/${_first}/storage") || st_resp="[]"
    while IFS= read -r _s; do
      [ -n "$_s" ] || continue
      local _ex=0 _e
      for _e in "${PVE_DATASTORES[@]:-}"; do [ "$_e" = "$_s" ] && _ex=1; done
      [ "$_ex" = "0" ] && PVE_DATASTORES+=("$_s")
    done < <(jq -r '.data[]? | select(.content != "backup") | .storage' <<< "$st_resp" 2>/dev/null || true)

    net_resp=$(pve_api "/nodes/${_first}/network") || net_resp="[]"
    while IFS='|' read -r _n _gw _cidr _nm; do
      [ -n "$_n" ] || continue
      local _ex=0 _e
      for _e in "${PVE_NETWORKS[@]:-}"; do [ "$_e" = "$_n" ] && _ex=1; done
      [ "$_ex" = "0" ] && PVE_NETWORKS+=("$_n")
      [ -n "$_gw" ] && PVE_BRIDGE_GATEWAYS["$_n"]="$_gw"
      [ -n "$_cidr" ] && PVE_BRIDGE_CIDRS["$_n"]="$_cidr"
      [ -n "$_nm" ] && PVE_BRIDGE_NETMASKS["$_n"]="$_nm"
      [ -z "${D_GW:-}" ] && [ -n "$_gw" ] && D_GW="$_gw"
      [ "${D_NM:-24}" = "24" ] && [ -n "$_nm" ] && D_NM="$_nm"
    done < <(jq -r '.data[]? | select(.type == "bridge" or .type == "OVSBridge" or (.iface // "" | startswith("vmbr"))) | [.iface, (.gateway // ""), (.cidr // ""), (.mask // "")] | @tsv' <<< "$net_resp" 2>/dev/null | while IFS=$'\t' read -r _n _gw _cidr _mask; do
      _nm="$_mask"
      if [ -z "$_nm" ] && [[ "$_cidr" == */* ]]; then _nm="${_cidr##*/}"; fi
      printf '%s|%s|%s|%s\n' "$_n" "$_gw" "$_cidr" "$_nm"
    done)
  fi
}

pve_discover_inventory

# ─── per-DC inventory (picks + recap) ──────────────────────
# NEW: auto-select from live discovery. EDIT: keep stored curation
# (curation changes happen in the files directly).
CLUSTER="$D_CLUSTER"; RP="$D_RP"; DS="$D_DS"; NET="$D_NET"; TPL="$D_TPL"
CLUSTERS=("${D_CLUSTERS[@]}"); TEMPLATES=("${D_TEMPLATES[@]}")
DATASTORES=("${D_DATASTORES[@]}"); NETWORKS=("${D_NETWORKS[@]}"); POOLS=("${D_POOLS[@]}")
[ "${#CLUSTERS[@]}" -eq 0 ] && [ -n "$CLUSTER" ] && CLUSTERS=("$CLUSTER")
[ "${#TEMPLATES[@]}" -eq 0 ] && [ -n "$TPL" ] && TEMPLATES=("$TPL")
[ "${#DATASTORES[@]}" -eq 0 ] && [ -n "$DS" ] && DATASTORES=("$DS")
[ "${#NETWORKS[@]}" -eq 0 ] && [ -n "$NET" ] && NETWORKS=("$NET")
[ "${#POOLS[@]}" -eq 0 ] && [ -n "$RP" ] && POOLS=("$RP")

# Datacenter: NEW uses the discovered cluster name; EDIT keeps the stored one.
DC="${D_DC:-}"
if [ "$IS_NEW" = "1" ] && [ -n "$PVE_CLUSTER_NAME" ]; then
  DC="$PVE_CLUSTER_NAME"
  info "Datacenter: ${DC} (auto — cluster identity)"
elif [ -z "${DC:-}" ]; then
  ask_required "  Datacenter" DC "${D_DC:-pve}"
fi

# Auto-fill from live discovery when lists are empty (NEW only).
if [ "$IS_NEW" = "1" ] && $PVE_READY; then
  [ "${#CLUSTERS[@]}" -eq 0 ] && [ -n "$PVE_CLUSTER_NAME" ] && CLUSTERS=("$PVE_CLUSTER_NAME")
  [ "${#TEMPLATES[@]}" -eq 0 ] && [ "${#PVE_TEMPLATES[@]}" -gt 0 ] && TEMPLATES=("${PVE_TEMPLATES[@]}")
  [ "${#DATASTORES[@]}" -eq 0 ] && [ "${#PVE_DATASTORES[@]}" -gt 0 ] && DATASTORES=("${PVE_DATASTORES[@]}")
  [ "${#NETWORKS[@]}" -eq 0 ] && [ "${#PVE_NETWORKS[@]}" -gt 0 ] && NETWORKS=("${PVE_NETWORKS[@]}")
fi

CLUSTER="${CLUSTERS[0]:-}"; TPL="${TEMPLATES[0]:-}"
DS="${DATASTORES[0]:-}"; NET="${NETWORKS[0]:-}"; RP="${POOLS[0]:-}"

# ─── Per-DC inventory recap (section-wise output with the DC name) ───
echo ""
echo "  ────────────────────────────────────────────"
echo "  DATACENTER: ${DC}"
echo "    Cluster   : ${CLUSTERS[*]:-—}"
echo "    Templates : ${TEMPLATES[*]:-—}"
echo "    Storage   : ${DATASTORES[*]:-—}"
echo "    Networks  : ${NETWORKS[*]:-—}"
echo "    Nodes     : ${PVE_NODES[*]:-—}"
echo "    Version   : ${PVE_VERSION:-—}"
echo "  ────────────────────────────────────────────"

# ─── 3a2. per-network IPAM blocks (optional) ────────────────
# Each bridge (vmbr*) can carry its OWN gateway/netmask/ip-range/DNS that WINS
# over the cluster-wide defaults when a VM is created on it. New bridges fall
# back to the defaults. Keys are bridge names exactly as discovered.
if [ "$IS_NEW" != "1" ]; then
echo ""
echo "  ─── Per-network IPAM (optional — auto-fills gateway/IP-range per VLAN) ───"
while true; do
  read -rp "  Add/update a per-network IPAM block? [y/N]: " add_sub
  case "$add_sub" in
    y|Y|yes|YES) ;;
    *) break ;;
  esac
  snet=""
  if [ "${#NETWORKS[@]}" -gt 0 ]; then
    echo "  Discovered bridges for ${DC}:"
    for i in "${!NETWORKS[@]}"; do
      printf '    %d) %s%s\n' "$((i+1))" "${NETWORKS[$i]}" "$([ -n "${SUBNET_GW[${NETWORKS[$i]}]:-}" ] && echo " (gw=${SUBNET_GW[${NETWORKS[$i]}]})")"
    done
    read -rp "  Select number, type custom name, or Enter=skip: " snet
    if [[ "$snet" =~ ^[0-9]+$ ]] && [ "$snet" -ge 1 ] 2>/dev/null && [ "$snet" -le "${#NETWORKS[@]}" ]; then
      snet="${NETWORKS[$((snet-1))]}"
    fi
  else
    read -rp "  Bridge name (e.g. vmbr0): " snet
  fi
  [ -n "$snet" ] || { warn "empty — skipped"; continue; }
  for _n in "${SUBNET_NAMES[@]}"; do [ "$_n" = "$snet" ] && exists=1; done
  [ "${exists:-0}" = "1" ] && info "Existing entry for '${snet}' (gw=${SUBNET_GW[$snet]:-none}) — Enter keeps"
  unset exists
  read -rp "  Gateway: " sgw; [ -n "$sgw" ] || sgw="${SUBNET_GW[$snet]:-}"
  [ -n "$sgw" ] || { warn "gateway required — skipped"; continue; }
  read -rp "  Netmask (CIDR) [${SUBNET_NM[$snet]:-24}]: " snm; [ -n "$snm" ] || snm="${SUBNET_NM[$snet]:-24}"
  read -rp "  ipam_base (first deployable IP of THIS network — gateway+reserve, default 30) [${SUBNET_START[$snet]:-$(ip_add "$sgw" "${DEFAULT_IPAM_RESERVE:-30}")}]: " ss; [ -n "$ss" ] || ss="${SUBNET_START[$snet]:-$(ip_add "$sgw" "${DEFAULT_IPAM_RESERVE:-30}")}"
  read -rp "  range_end (last deployable IP) [blank = single IP]: " se; [ -n "$se" ] || se="${SUBNET_END[$snet]:-}"
  read -rp "  DNS (comma-separated): " sdns; [ -n "$sdns" ] || sdns="${SUBNET_DNS[$snet]:-}"
  read -rp "  Host/node pin (blank = auto-placement) [${NET_HOST_NODE[$snet]:-}]: " shost
  if [ -n "${NET_HOST_NODE[$snet]:-}" ]; then
    [ -n "$shost" ] && [ "$shost" != "_none_" ] && NET_HOST_NODE["$snet"]="$shost"
    [ "$shost" = "_none_" ] && unset "NET_HOST_NODE[$snet]"
  else
    [ -n "$shost" ] && [ "$shost" != "_none_" ] && NET_HOST_NODE["$snet"]="$shost"
  fi
  add=1
  for _n in "${SUBNET_NAMES[@]}"; do [ "$_n" = "$snet" ] && add=0; done
  [ "$add" = "1" ] && SUBNET_NAMES+=("$snet")
  SUBNET_GW["$snet"]="$sgw"; SUBNET_NM["$snet"]="$snm"
  SUBNET_START["$snet"]="$ss"; SUBNET_END["$snet"]="$se"
  SUBNET_DNS["$snet"]="$sdns"
  ok "network_subnets['${snet}'] set (gw=${sgw} nm=${snm} start=${ss:-<base_ip>}${se:+ end=${se}})"
done
fi

# ─── Network defaults + base IP (LAST — fallback role; prefilled from the
# first VLAN entry when the top level is still empty).
if [ "${#SUBNET_NAMES[@]}" -gt 0 ]; then
  _f="${SUBNET_NAMES[0]}"
  [ -z "$D_GW" ] && [ -n "${SUBNET_GW[$_f]:-}" ] && D_GW="${SUBNET_GW[$_f]}"
  if [ "${#D_DNS[@]}" -eq 0 ] && [ -n "${SUBNET_DNS[$_f]:-}" ]; then D_DNS=(${SUBNET_DNS[$_f]}); fi
  if [ -z "$D_BASEIP" ]; then
    for _f in "${SUBNET_NAMES[@]}"; do
      if [ -n "${SUBNET_START[$_f]:-}" ]; then D_BASEIP="${SUBNET_START[$_f]}"; break; fi
    done
  fi
fi
if [ "$IS_NEW" = "1" ]; then
  for _pn in "${SUBNET_NAMES[@]}"; do
    if [ -n "${SUBNET_START[$_pn]:-}" ]; then
      [ -z "$GW" ] && GW="${SUBNET_GW[$_pn]:-}"
      [ -z "$NM" ] && NM="${SUBNET_NM[$_pn]:-24}"
      [ -z "$BASEIP" ] && BASEIP="${SUBNET_START[$_pn]}"
      break
    fi
  done
  [ -n "$GW" ] || GW="$D_GW"
  [ "$NM" = "24" ] && [ "${D_NM:-24}" != "24" ] && NM="$D_NM"
  [ "${#DNS[@]}" -gt 0 ] || DNS=("${D_DNS[@]}")
  [ -n "$BASEIP" ] || BASEIP="$D_BASEIP"
  [ -n "$DOMAIN" ] || DOMAIN="$D_DOMAIN"
  echo ""
  echo "  --- Network identity (operator input) ---"
  while [ -z "$DOMAIN" ]; do read -rp "  Domain: " DOMAIN; done
  while [ "${#DNS[@]}" -eq 0 ]; do
    read -rp "  DNS servers, comma: " _dnsin2
    DNS=()
    while IFS= read -r _d; do [ -n "$_d" ] && DNS+=("$_d"); done < <(echo "$_dnsin2" | tr ',' '\n' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
  done
  info "  network auto (gw=${GW:-?} nm=${NM} base=${BASEIP:-?}) — per-subnet at VM-create"
  while [ -z "$GW" ]; do read -rp "  Gateway (required — no pool defined): " GW; done
  while [ -z "$BASEIP" ]; do read -rp "  Base IP (required — no pool defined): " BASEIP; done
else
  echo ""
  echo "  ─── Network defaults (per Proxmox cluster VLAN) ───"
  ask_required "  Domain"      DOMAIN  "$D_DOMAIN"
  ask_required "  Gateway"     GW      "$D_GW"
  ask "  Netmask (CIDR, e.g. 24)" NM "$D_NM"
  while true; do
    read -rp "$(printf '  DNS servers [%s]: ' "${DNS[*]:-comma-separated, e.g. 8.8.8.8,1.1.1.1}")" DNS_IN
    if [ -n "$DNS_IN" ]; then
      DNS=()
      while IFS= read -r _d; do [ -n "$_d" ] && DNS+=("$_d"); done < <(echo "$DNS_IN" | tr ',' '\n' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
    fi
    [ "${#DNS[@]}" -gt 0 ] && break
    error "At least one DNS server is required (per-cluster) — type one (Ctrl+C to abort)."
  done

  echo ""
  echo "  ─── IPAM (new-VM free-IP scan start) ───"
  ask_required "  Base IP for free-IP scan" BASEIP "$D_BASEIP"
fi

# ─── 3b. finalize dir name (<datacenter>_<server>) ──────────
if [ "$IS_NEW" = "1" ]; then
  DC_SAN="$(echo "$DC" | sed -E 's/[^a-zA-Z0-9._-]/_/g')"
  [ -n "$DC_SAN" ] || DC_SAN="$DC"
  NEW_SERVER_SAFE="$(echo "$NEW_SERVER" | sed -E 's#^[a-zA-Z]+://##; s#[/:]+$##; s/[^a-zA-Z0-9._-]/_/g')"
  FINAL="${DC_SAN}_${NEW_SERVER_SAFE}"
  if [ "$FINAL" != "$VCENTER" ]; then
    [ -d "$SRC" ] && mv "$SRC" ".tmp-sops-plain/${FINAL}" 2>/dev/null || true
    VCENTER="$FINAL"
    SRC=".tmp-sops-plain/${VCENTER}"
    mkdir -p "$SRC"
  fi
fi

# ─── 4. summary + confirm ──────────────────────────────────
echo ""
echo "  ──────────────────────────────────────────────"
echo "  Summary for Proxmox entry: ${c_bold}${VCENTER}${c_rst}"
  echo "    server        = $SERVER:$PVE_PORT"
  echo "    auth mode     = $PVE_AUTH_MODE"
  if [ "$PVE_AUTH_MODE" = "token" ]; then
    echo "    token id      = $PVE_TOKEN_ID"
    echo "    token secret  = $([ -n "$PVE_TOKEN_SECRET" ] && echo '**** (set)' || echo '(missing)')"
  else
    echo "    user          = $USER"
    echo "    password      = $([ -n "$PASSWORD" ] && echo '**** (set)' || echo '(missing)')"
  fi
  echo "    datacenter    = $DC"
  echo "    clusters      = [${CLUSTERS[*]}]"
  echo "    templates     = [${TEMPLATES[*]}]"
  echo "    storage       = [${DATASTORES[*]}]  (auto-discovered at VM create)"
  echo "    networks      = [${NETWORKS[*]}]  (auto-discovered at VM create)"
  echo "    domain        = $DOMAIN"
  echo "    gateway       = $GW"
  echo "    netmask       = $NM"
  echo "    dns_servers   = [${DNS[*]}]"
  echo "    base_ip       = $BASEIP"
  if [ "${#SUBNET_NAMES[@]}" -gt 0 ]; then
    echo "    network_subnets (per-VLAN IPAM):"
    for _n in "${SUBNET_NAMES[@]}"; do
      echo "      ${_n} -> gw=${SUBNET_GW[$_n]} nm=${SUBNET_NM[$_n]:-24} start=${SUBNET_START[$_n]:-$BASEIP}${SUBNET_END[$_n]:+ end=${SUBNET_END[$_n]}}"
    done
  fi
echo "  ──────────────────────────────────────────────"
read -rp "  Save? (y=confirm / Enter or n=abort) [N]: " CONFIRM
case "$CONFIRM" in
  y|Y|yes|YES) ;;
  *) echo "  Aborted. Nothing saved."; rm -rf "$SRC"; exit 1;;
esac

# ─── 4a. refresh hosts{} block from live (organized file) ────────
HOSTS_BLOCK=""
if $PVE_READY; then
  info "Refreshing node-wise hosts block from live PVE API…"
  for _node in "${PVE_NODES[@]:-}"; do
    [ -n "$_node" ] || continue
    _neth=$(pve_api "/nodes/${_node}/network") || _neth="[]"
    _nsts=$(pve_api "/nodes/${_node}/storage") || _nsts="[]"
    _hip=$(jq -r '.data[]? | select((.address // "") != "" and (.address | startswith("169.254.") | not) and (.address | startswith("fe80:") | not)) | .address' <<< "$_neth" 2>/dev/null | head -1 || true)
    _hds=$(jq -r '.data[]? | select(.content != "backup") | .storage' <<< "$_nsts" 2>/dev/null | while IFS= read -r _s; do [ -n "$_s" ] && printf '"%s", ' "$_s"; done | sed 's/, $//' || true)
    _hnet=$(jq -r '.data[]? | select(.type == "bridge" or .type == "OVSBridge" or (.iface // "" | startswith("vmbr"))) | .iface' <<< "$_neth" 2>/dev/null | while IFS= read -r _n; do [ -n "$_n" ] && printf '"%s", ' "$_n"; done | sed 's/, $//' || true)
    HOSTS_BLOCK+="$(printf '  "%s" = { ip = "%s", datastores = [%s], networks = [%s] }' "$_node" "${_hip:-}" "$_hds" "$_hnet")"$'\n'
  done
  [ -n "$HOSTS_BLOCK" ] && ok "hosts{} refreshed ($(printf '%s\n' "$HOSTS_BLOCK" | grep -c .) node(s))" \
    || info "hosts{}: live empty — preserved/commented"
fi

# ─── 4b. auto-create dirs ONLY after confirmation ─────────
if [ "$IS_NEW" = "1" ]; then
  _NDIR="${VCENTER##*_}/${VCENTER}"
  mkdir -p "deploy/${_NDIR}"/{dev,prod,staging} "secure/${_NDIR}"
  for _e in dev prod staging; do
    mkdir -p "secure/${_NDIR}/${_e}"
    create_override_template "$_NDIR" "$_e"
    create_user_groups_template "$_NDIR" "$_e"
    create_hardening_env_template "$_NDIR" "$_e"
  done
  create_vm_defaults_template "${VCENTER##*_}/${VCENTER}"
  create_hardening_dc_template "${VCENTER##*_}/${VCENTER}"
  ok "Created deploy/${VCENTER##*_}/${VCENTER}/{dev,prod,staging} and secure/... (override dirs)"
else
  _envs=()
  _NDIR="${VCENTER##*_}/${VCENTER}"
  for _d in "$(vdir_for deploy "$VCENTER")"/*/ "$(vdir_for secure "$VCENTER")"/*/; do
    [ -d "$_d" ] || continue
    _e="$(basename "$_d")"
    case " ${_envs[*]:-} " in *" $_e "*) ;; *) _envs+=("$_e");; esac
  done
  for _e in "${_envs[@]}"; do
    mkdir -p "secure/${_NDIR}/${_e}"
    create_override_template "$_NDIR" "$_e"
    create_user_groups_template "$_NDIR" "$_e"
    create_hardening_env_template "$_NDIR" "$_e"
  done
fi

# ─── 5-6. write plaintext + encrypt ───────────────────────
AGE_KEY="${SOPS_AGE_KEY_FILE:-$HOME/.config/sops/age/keys.txt}"
[ -f "$AGE_KEY" ] || { error "age key not found at $AGE_KEY"; exit 1; }
PUB_KEY=$(grep -oP '(?<=public key: )age1[0-9a-z]+' "$AGE_KEY" | head -1)
[ -n "$PUB_KEY" ] || { error "could not read public key"; exit 1; }

DEST="secure/${VCENTER##*_}/${VCENTER}"
mkdir -p "$DEST"

# Pre-save backup (re-save overwrites): copy current entry to trash first.
if [ -d "$DEST" ] && { [ -f "${DEST}/credentials.tfvars" ] || [ -f "${DEST}/vcenter.tfvars" ]; }; then
  TRASH_PRE="secure/.trash/$(date -u +%Y-%m-%dT%H-%M-%SZ)_${VCENTER}-pre-save"
  mkdir -p "$TRASH_PRE/secure" "$TRASH_PRE/deploy"
  cp -r "${DEST}/." "$TRASH_PRE/secure/" 2>/dev/null || true
  PDEST="secure/${VCENTER##*_}"
  [ "$PDEST" != "$DEST" ] && [ -d "$PDEST" ] && mkdir -p "$TRASH_PRE/secure-platform" && cp -r "${PDEST}/." "$TRASH_PRE/secure-platform/" 2>/dev/null || true
  _DTRASH="$(vdir_for deploy "$VCENTER")"
  [ -d "$_DTRASH" ] && cp -r "${_DTRASH}/." "$TRASH_PRE/deploy/" 2>/dev/null || true
  ok "Pre-save backup -> ${TRASH_PRE}"
fi

cat > "${SRC}/credentials.tfvars" <<EOF
proxmox_server       = "${SERVER}"
proxmox_port         = ${PVE_PORT}
EOF

if [ "$PVE_AUTH_MODE" = "token" ]; then
  cat >> "${SRC}/credentials.tfvars" <<EOF
proxmox_token_id     = "${PVE_TOKEN_ID}"
proxmox_token_secret = "${PVE_TOKEN_SECRET}"
EOF
else
  cat >> "${SRC}/credentials.tfvars" <<EOF
proxmox_user         = "${USER}"
proxmox_password     = "${PASSWORD}"
EOF
fi

cat >> "${SRC}/credentials.tfvars" <<EOF
allow_unverified_ssl = true
EOF

# Picked inventory lists as HCL (curated priority at VM-create; empty = []).
H_CLUSTERS="";   [ "${#CLUSTERS[@]}" -gt 0 ]   && H_CLUSTERS=$(printf '"%s", ' "${CLUSTERS[@]}" | sed 's/, $//')
H_TEMPLATES="";  [ "${#TEMPLATES[@]}" -gt 0 ]  && H_TEMPLATES=$(printf '"%s", ' "${TEMPLATES[@]}" | sed 's/, $//')
H_DATASTORES=""; [ "${#DATASTORES[@]}" -gt 0 ] && H_DATASTORES=$(printf '"%s", ' "${DATASTORES[@]}" | sed 's/, $//')
H_NETWORKS="";   [ "${#NETWORKS[@]}" -gt 0 ]   && H_NETWORKS=$(printf '"%s", ' "${NETWORKS[@]}" | sed 's/, $//')
H_POOLS="";      [ "${#POOLS[@]}" -gt 0 ]      && H_POOLS=$(printf '"%s", ' "${POOLS[@]}" | sed 's/, $//')

# Build the network_subnets block — active per-network IPAM entries the
# operator added (or that existed already); a commented example otherwise.
SUBNET_BLOCK=""
if [ "${#SUBNET_NAMES[@]}" -gt 0 ]; then
  for _n in "${SUBNET_NAMES[@]}"; do
    [ -n "$_n" ] || continue
    SUBNET_BLOCK+="$(printf '  "%s" = { gateway = "%s", netmask = %s, ipam_base = "%s", range_end = "%s" }' \
      "$_n" "${SUBNET_GW[$_n]}" "${SUBNET_NM[$_n]:-24}" "${SUBNET_START[$_n]:-$(ip_add "${SUBNET_GW[$_n]}" "${DEFAULT_IPAM_RESERVE:-30}")}" "${SUBNET_END[$_n]:-}")"$'\n'
  done
else
  SUBNET_BLOCK="# \"${NETWORKS[0]:-vmbr0}\" = { gateway = \"${GW:-192.0.2.1}\", netmask = ${NM:-24}, ipam_base = \"$(ip_add "${GW:-192.0.2.1}" "${DEFAULT_IPAM_RESERVE:-30}")\", range_end = \"${BASEIP:-198.51.100.106}\" }"
fi

# network_hosts block — network → node pinning (auto-placement when absent)
NET_HOSTS_BLOCK=""
for _n in "${SUBNET_NAMES[@]}"; do
  _node="${NET_HOST_NODE[$_n]:-}"
  [ -n "$_node" ] || continue
  NET_HOSTS_BLOCK+="$(printf '  "%s" = "%s"' "$_n" "$_node")"$'\n'
done
[ -n "$NET_HOSTS_BLOCK" ] && NET_HOSTS_BLOCK="network_hosts = {
${NET_HOSTS_BLOCK}}
" || NET_HOSTS_BLOCK=$'# network_hosts = {\n#   "vmbr0" = "node-01"\n# }\n'

cat > "${SRC}/vcenter.tfvars" <<EOF
# ═══════════════════════════════════════════════════════════════════════════
# ✓ IDENTITY (operator-set at onboarding)
# ═══════════════════════════════════════════════════════════════════════════
platform   = "proxmox"
datacenter = "${DC}"

# ─────────────────────────────────────────────────────────────────────────────
# INVENTORY LISTS (picked at onboarding — curated priority at VM-create time;
# blank = auto-discover all via live PVE API). Per-env overrides can further
# restrict.
# ─────────────────────────────────────────────────────────────────────────────
clusters       = [${H_CLUSTERS}]
templates      = [${H_TEMPLATES}]
datastores     = [${H_DATASTORES}]
networks       = [${H_NETWORKS}]
resource_pools = [${H_POOLS}]

# Per-cluster network defaults (used by create-vm-config.sh + terraform)
domain      = "${DOMAIN}"
gateway     = "${GW}"
netmask     = ${NM}
dns_servers = [$(printf '"%s", ' "${DNS[@]}" | sed 's/, $//')]

# ─────────────────────────────────────────────────────────────────────────────
# NODE-WISE INVENTORY (refreshed from live PVE API at every save — §4a).
# Preserve the previous block when live discovery fails.
# ─────────────────────────────────────────────────────────────────────────────
hosts = {
${HOSTS_BLOCK:-${D_HOSTS_BLOCK:-  # "node-01" = { ip = "192.168.1.11", datastores = ["local-lvm"], networks = ["vmbr0"] }}
}

# ═══════════════════════════════════════════════════════════════════════════
# ✓ LAN NETWORK CONFIG — each entry carries gateway/netmask/IPAM for one bridge
#   (vmbr*). Keys are bridge names exactly as the PVE API reports them.
# ═══════════════════════════════════════════════════════════════════════════
network_subnets = {
${SUBNET_BLOCK}}

# per-network host/node pinning — selecting a mapped network auto-fills the
# Host (node) in CLI/UI; blank = auto-placement.
${NET_HOSTS_BLOCK}

# IPAM — legacy fallback base IP (per-network ipam_base WINS when the network
# has a network_subnets entry)
ipam_base_ip = "${BASEIP}"
EOF

# credentials.tfvars = SECRET -> encrypt to the PLATFORM store (ONE copy per
# server: secure/<srv>/ — every target of the platform shares it). The per-DC
# dupe is removed here (it held the same fresh creds just written to the
# platform store).
PLATDIR="secure/${VCENTER##*_}"
mkdir -p "$PLATDIR"
sops --encrypt --age "$PUB_KEY" "${SRC}/credentials.tfvars" > "${PLATDIR}/credentials.tfvars"
echo "platform credential store for ${VCENTER##*_}" > "${PLATDIR}/.platform-creds"
rm -f "${DEST}/credentials.tfvars"
ok "Encrypted: ${PLATDIR}/credentials.tfvars (shared by all targets of this platform)"

# vcenter.tfvars = inventory only (no secrets) -> copy plaintext (readable)
cp "${SRC}/vcenter.tfvars" "${DEST}/vcenter.tfvars"
ok "Copied plaintext (readable): ${DEST}/vcenter.tfvars"

rm -rf "$SRC"

echo ""
ok "Proxmox secrets saved for '${VCENTER}'."
echo "  Verify: bash scripts/sops-decrypt.sh ${VCENTER} dev --clean"
echo "  Deploy: bash scripts/deploy-vm.sh ${VCENTER} <env> <vm-name>"
echo "  Add VMs: bash scripts/create-vm-config.sh ${VCENTER} <env> <vm-name>"

