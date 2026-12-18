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
  if [ -n "${VMPILOT_BANNER_PRINTED:-}" ]; then
    return 0
  fi
  export VMPILOT_BANNER_PRINTED=1
  local B='\033[1m' C='\033[0;36m' G='\033[0;32m' NC='\033[0m'
  echo -e "${C}================================================================================${NC}"
  echo -e "${C}${B}  VMPilot${NC}  -  Multi-platform VM Automation${NC}"
  echo -e "${G}${B}  (c) 2026 Rakibuzzaman (Engr. Rakib)${NC}  -  Original author"
  echo -e "  GitHub: https://github.com/engr-rakib   |   Web: https://engr-rakib.github.io/web"
  echo -e "${C}================================================================================${NC}"
}
vmpilot_banner

set -euo pipefail
cd "$(dirname "$0")/.."
ROOT_DIR="$(pwd)"
# shellcheck source=scripts/lib/platform.sh
source "${ROOT_DIR}/scripts/lib/platform.sh"

# Usage: bash scripts/sops-decrypt.sh <target> <env> [--clean|--apply ...]
#   Decrypts the platform's credential store into that platform's Terraform root:
#     vsphere   -> terraform/credentials.auto.tfvars + terraform/vcenter.auto.tfvars
#     proxmox   -> terraform/proxmox/proxmox.auto.tfvars
#     openshift -> terraform/openshift/openshift.auto.tfvars
#   Per-env inventory overrides stay in secure/<server>/<target>/<env>/.
#
# Examples:
#   bash scripts/sops-decrypt.sh pve_prox prod
#   bash scripts/sops-decrypt.sh pve_prox prod --clean
#   bash scripts/sops-decrypt.sh pve_prox prod --apply -- -input=false
#
# The target name is enough: platform detection reads the inventory's
# platform key (or the prox/openshift path). No vSphere credential is ever
# loaded for a Proxmox/OpenShift target.

VCENTER="${1:-}"
ENV="${2:-dev}"
[ -n "$VCENTER" ] || { echo "Usage: $0 <target> <env> [--clean|--apply ...]"; exit 1; }
shift 2 || true

FLAG="${1:-}"
TF_ARGS=()
case "$FLAG" in
  --apply|-a) shift; TF_ARGS=("$@") ;;
  --clean|-c) shift ;;
  *) : ;;
esac

PLATFORM="$(platform_detect "$VCENTER")"
TF_ROOT="$(platform_root "$PLATFORM")"
TF_DIR="${ROOT_DIR}/${TF_ROOT}"
STATE_FILE="${TF_DIR}/terraform.${VCENTER}.${ENV}.tfstate"
AUTO_TF="$(platform_auto_tfvars "$VCENTER" "$ENV" "$PLATFORM")"
INV_FILE="$(platform_inventory_file "$VCENTER" 2>/dev/null || true)"
[ -n "$INV_FILE" ] || INV_FILE="${ROOT_DIR}/secure/${VCENTER##*_}/${VCENTER}/vcenter.tfvars"
[ -f "$INV_FILE" ] || INV_FILE="${ROOT_DIR}/secure/${VCENTER}/vcenter.tfvars"
SECURE_DIR="$(dirname "$INV_FILE")"

# Disconnected entries (flagged removal): refuse every decrypt — connectivity
# destroyed, files stay. Reconnect (UI Platforms / remove the flag) to resume.
if [ -f "${SECURE_DIR}/.disabled" ]; then
  echo "✗ '${VCENTER}' is disconnected (flagged removal) — reconnect it first; files untouched." >&2
  exit 1
fi

cleanup() {
  echo "Cleaning up decrypted ${PLATFORM} auto tfvars..."
  platform_clean_auto_tfvars "$VCENTER" "$ENV" "$PLATFORM"
  echo "Done."
}

# Read an encrypted or plaintext credentials file. SOPS files start with a
# JSON metadata object; plaintext HCL is passed through unchanged.
read_secret() {
  local f="$1"
  if grep -qE '"(data|sops)"[[:space:]]*:' "$f" 2>/dev/null; then
    sops --decrypt "$f"
  else
    cat "$f"
  fi
}

# Print a scalar from decrypted HCL. Handles quoted/unquoted strings and
# numbers; deliberately conservative (no full HCL parser).
cred_scalar() {
  local key="$1" line
  line="$(grep -E "^[[:space:]]*${key}[[:space:]]*=" <<<"$CRED_CONTENT" | head -1 || true)"
  [ -n "$line" ] || { printf ''; return 0; }
  printf '%s\n' "$line" \
    | sed -E 's/^[^=]*=[[:space:]]*//' \
    | sed -E 's/[[:space:]]+$//' \
    | sed -E 's/^"(.*)"$/\1/; s/^'\''(.*)'\''$/\1/'
}

decrypt() {
  local cred_file=""
  for cand in \
    "${SECURE_DIR}/credentials.tfvars" \
    "${ROOT_DIR}/secure/${VCENTER##*_}/credentials.tfvars"; do
    if [ -f "$cand" ]; then cred_file="$cand"; break; fi
  done
  [ -n "$cred_file" ] || {
    echo "Error: no credentials.tfvars found for ${VCENTER} (looked in ${SECURE_DIR} and platform store)" >&2
    exit 1
  }
  [ -f "$INV_FILE" ] || {
    echo "Error: inventory vcenter.tfvars not found for ${VCENTER} at ${INV_FILE}" >&2
    exit 1
  }

  echo "Platform: ${PLATFORM} (${TF_ROOT})"
  echo "Decrypting ${cred_file} -> ${AUTO_TF#${ROOT_DIR}/}"

  mkdir -p "$TF_DIR"
  CRED_CONTENT="$(read_secret "$cred_file")"
  case "$PLATFORM" in
    proxmox)
      {
        local url port tid tsecret user pass tls
        url="$(cred_scalar proxmox_server)"
        port="$(cred_scalar proxmox_port)"
        case "$url" in
          http://|https://) ;;
          *) url="https://${url}" ;;
        esac
        if [ -n "$port" ]; then
          case "$url" in
            *:[0-9]*) ;;
            *) url="${url}:${port}" ;;
          esac
        fi
        echo "proxmox_api_url = \"${url}\""
        tid="$(cred_scalar proxmox_token_id)"
        tsecret="$(cred_scalar proxmox_token_secret)"
        user="$(cred_scalar proxmox_user)"
        pass="$(cred_scalar proxmox_password)"
        tls="$(cred_scalar allow_unverified_ssl)"
        case "$user" in
          *@*) ;;
          *) user="${user}@pam" ;;
        esac
        echo "proxmox_api_port = \"${port:-8006}\""
        if [ -n "$tid" ] && [ -n "$tsecret" ]; then
          echo "proxmox_api_token = \"${tid}=${tsecret}\""
        else
          echo "proxmox_username = \"${user}\""
          echo "proxmox_password = \"${pass}\""
        fi
        echo "tls_insecure = ${tls:-true}"
      } > "$AUTO_TF"
      ;;
    openshift)
      {
        echo "openshift_host = \"$(cred_scalar openshift_server)\""
        local ns token tls
        ns="$(cred_scalar openshift_namespaces)"
        token="$(cred_scalar openshift_token)"
        tls="$(cred_scalar openshift_tls_insecure)"
        echo "openshift_token = \"${token}\""
        echo "openshift_insecure = ${tls:-true}"
        echo "openshift_namespace = \"${ns:-openshift}\""
      } > "$AUTO_TF"
      ;;
    vsphere)
      # Existing vSphere contract, kept byte-compatible for backward compat.
      sops --decrypt "$cred_file" > "${ROOT_DIR}/terraform/credentials.auto.tfvars" 2>/dev/null || cp "$cred_file" "${ROOT_DIR}/terraform/credentials.auto.tfvars"
      if [ -f "${SECURE_DIR}/${ENV}/vcenter.tfvars" ]; then
        merge_vcenter "${SECURE_DIR}/vcenter.tfvars" "${SECURE_DIR}/${ENV}/vcenter.tfvars" "${ROOT_DIR}/terraform/vcenter.auto.tfvars"
        echo "Merged per-env override: ${SECURE_DIR}/${ENV}/vcenter.tfvars (keys there win)"
      else
        cp "$INV_FILE" "${ROOT_DIR}/terraform/vcenter.auto.tfvars"
      fi
      chmod 600 "${ROOT_DIR}/terraform/credentials.auto.tfvars" "${ROOT_DIR}/terraform/vcenter.auto.tfvars"
      ;;
  esac
  chmod 600 "$AUTO_TF" 2>/dev/null || true
  echo "Done."
}

# Merge per-env vCenter inventory override on top of the top-level file.
# Kept for the vSphere path; Proxmox/OpenShift get inventory from the combined
# VM config, so they do not use this helper.
merge_vcenter() {
  local top="$1" override="$2" out="$3"
  awk '
    /^[[:space:]]*(network_subnets|host_networks|network_hosts|hosts)[[:space:]]*=/ { inblock=1; next }
    inblock && /^[[:space:]]*}/ { inblock=0; next }
    !inblock { print }
  ' "$top" | grep -vE "^[[:space:]]*(clusters|templates|datastores|networks|resource_pools)[[:space:]]*=" > "$out"
  [ -f "$override" ] || return 0
  [ -n "$(tail -c 1 "$out")" ] && printf '\n' >> "$out"
  local key line
  while IFS= read -r line; do
    key="$(echo "$line" | sed -E 's/^[[:space:]]*([a-zA-Z_][a-zA-Z0-9_]*)[[:space:]]*=.*/\\1/')"
    [ -n "$key" ] || continue
    case "$key" in hosts|network_subnets|host_networks|network_hosts|clusters|templates|datastores|networks|resource_pools) continue ;; esac
    sed -i "/^[[:space:]]*${key}[[:space:]]*=/d" "$out" 2>/dev/null || true
    echo "$line" >> "$out"
  done < <(grep -E '^[[:space:]]*[a-zA-Z_][a-zA-Z0-9_]*[[:space:]]*=' "$override")
}

case "$FLAG" in
  --clean|-c)
    cleanup
    ;;
  --apply|-a)
    decrypt
    echo "Running: terraform -chdir=${TF_DIR} apply -auto-approve -input=false -state=${STATE_FILE} ${TF_ARGS[*]:-}"
    terraform -chdir="$TF_DIR" apply -auto-approve -input=false \
      -state="$STATE_FILE" ${TF_ARGS[@]+"${TF_ARGS[@]}"}
    cleanup
    ;;
  *)
    decrypt
    echo ""
    echo "WARNING: Decrypted ${PLATFORM} credentials on disk: ${AUTO_TF#${ROOT_DIR}/}"
    echo "Run cleanup after apply:  bash scripts/sops-decrypt.sh ${VCENTER} ${ENV} --clean"
    echo "Or auto-clean:            bash scripts/sops-decrypt.sh ${VCENTER} ${ENV} --apply -- [terraform flags]"
    ;;
esac