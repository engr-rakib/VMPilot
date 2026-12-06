#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLATFORM_VALUE="${PLATFORM:-}"
ARGS=()

while [ "$#" -gt 0 ]; do
  case "$1" in
    --platform)
      [ "$#" -ge 2 ] || { printf 'Error: --platform requires vsphere or proxmox\n' >&2; exit 2; }
      PLATFORM_VALUE="$2"
      shift 2
      ;;
    --platform=*)
      PLATFORM_VALUE="${1#*=}"
      shift
      ;;
    *)
      ARGS+=("$1")
      shift
      ;;
  esac
done

case "$PLATFORM_VALUE" in
  vsphere|proxmox) ;;
  "")
    if [ -t 0 ]; then
      printf 'Select platform setup:\n'
      printf '  1) VMware vSphere\n'
      printf '  2) Proxmox VE\n'
      while true; do
        read -rp 'Selection [1]: ' selection
        selection="${selection:-1}"
        case "$selection" in
          1) PLATFORM_VALUE=vsphere; break ;;
          2) PLATFORM_VALUE=proxmox; break ;;
          *) printf 'Enter 1 or 2.\n' >&2 ;;
        esac
      done
    else
      printf 'Error: choose a platform with --platform or PLATFORM.\n' >&2
      exit 2
    fi
    ;;
  *)
    printf 'Error: unsupported platform %q; use vsphere or proxmox.\n' "$PLATFORM_VALUE" >&2
    exit 2
    ;;
esac

case "$PLATFORM_VALUE" in
  vsphere) exec bash "${SCRIPT_DIR}/vcenter-setup.sh" "${ARGS[@]}" ;;
  proxmox) exec bash "${SCRIPT_DIR}/proxmox-setup.sh" "${ARGS[@]}" ;;
esac
