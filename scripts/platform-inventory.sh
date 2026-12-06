#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

[ "$#" -ge 1 ] || {
  printf 'Usage: scripts/platform-inventory.sh <target> <mode> [args...]\n' >&2
  exit 2
}

TARGET="$1"
INV_FILE="${ROOT_DIR}/secure/${TARGET##*_}/${TARGET}/vcenter.tfvars"
[ -f "$INV_FILE" ] || INV_FILE="${ROOT_DIR}/secure/${TARGET}/vcenter.tfvars"

PLATFORM_VALUE="vsphere"
if [ -f "$INV_FILE" ]; then
  PLATFORM_VALUE="$(sed -nE 's/^[[:space:]]*platform[[:space:]]*=[[:space:]]*"([^"]+)"[[:space:]]*$/\1/p' "$INV_FILE" | head -1)"
  PLATFORM_VALUE="${PLATFORM_VALUE:-vsphere}"
fi

case "$PLATFORM_VALUE" in
  proxmox) exec bash "${SCRIPT_DIR}/proxmox-inventory.sh" "$@" ;;
  vsphere|*) exec bash "${SCRIPT_DIR}/vcenter-inventory.sh" "$@" ;;
esac
