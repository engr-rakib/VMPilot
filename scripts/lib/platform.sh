#!/usr/bin/env bash
# ============================================================
# VMPilot  (c) 2026 Rakibuzzaman (Engr. Rakib)
# Original author - do not remove this attribution.
# GitHub: https://github.com/engr-rakib
# Web:    https://engr-rakib.github.io/web
# ============================================================
# lib/platform.sh — platform detection + isolated root/state paths.
#
# Platform sources, in priority order:
#   1. platform = "..." in secure/<server>/<target>/vcenter.tfvars
#   2. deploy/<server>/<target>/vcenter.tfvars (same inventory layout)
#   3. path hint: deploy/prox/... / secure/prox/... -> proxmox
#                deploy/openshift/... / secure/openshift/... -> openshift
#   4. default: vsphere
#
# Roots:
#   vsphere   -> terraform/              (existing vSphere root, untouched)
#   proxmox   -> terraform/proxmox/
#   openshift -> terraform/openshift/
#
# State:
#   terraform/<root>/terraform.<target>.<env>.tfstate
# The existing vSphere names stay terraform/terraform.<target>.<env>.tfstate.

platform_inventory_file() {
  local vc="${1:-}" root="${ROOT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
  local svc="${vc##*_}"
  local f
  for f in \
    "${root}/secure/${svc}/${vc}/vcenter.tfvars" \
    "${root}/secure/${vc}/vcenter.tfvars" \
    "${root}/deploy/${svc}/${vc}/vcenter.tfvars"; do
    if [ -f "$f" ]; then printf '%s\n' "$f"; return 0; fi
  done
  return 1
}

platform_detect() {
  local vc="${1:-}" inv p svc
  inv="$(platform_inventory_file "$vc" 2>/dev/null || true)"
  if [ -n "$inv" ]; then
    p="$(sed -nE 's/^[[:space:]]*platform[[:space:]]*=[[:space:]]*"?([^"#]+)"?.*/\1/p' "$inv" | head -1 | tr -d '[:space:]')"
    case "$p" in
      vsphere|proxmox|openshift) printf '%s\n' "$p"; return 0 ;;
    esac
  fi
  svc="${vc##*_}"
  # Direct platform/target names used by the CLI and WebUI.
  case "$vc" in
    pve_prox|prox_*|prox) printf 'proxmox\n'; return 0 ;;
    openshift|ocp_*|openshift_*) printf 'openshift\n'; return 0 ;;
  esac
  case "$vc" in
    prox/*|pve*/*) printf 'proxmox\n'; return 0 ;;
    openshift/*|ocp/*) printf 'openshift\n'; return 0 ;;
  esac
  # Path hints are intentionally conservative: only prox/openshift roots.
  case "/deploy/${svc}/${vc}/" in
    */prox/*) printf 'proxmox\n'; return 0 ;;
  esac
  printf 'vsphere\n'
}

platform_root() {
  case "${1:-vsphere}" in
    proxmox) printf 'terraform/proxmox\n' ;;
    openshift) printf 'terraform/openshift\n' ;;
    *) printf 'terraform\n' ;;
  esac
}

platform_state() {
  local vc="${1:-}" env="${2:-dev}" plat="${3:-}"
  [ -n "$plat" ] && plat="$(platform_detect "$vc")"
  printf '%s/terraform.%s.%s.tfstate\n' "$(platform_root "$plat")" "$vc" "$env"
}

platform_auto_tfvars() {
  local vc="${1:-}" env="${2:-dev}" plat="${3:-}" root
  [ -n "$plat" ] && plat="$(platform_detect "$vc")"
  root="$(platform_root "$plat")"
  case "$plat" in
    proxmox) printf '%s/proxmox.auto.tfvars\n' "$root" ;;
    openshift) printf '%s/openshift.auto.tfvars\n' "$root" ;;
    *) printf '%s/credentials.auto.tfvars\n' "$root" ;;
  esac
}

platform_inventory_tfvars() {
  local vc="${1:-}" plat="${2:-}" root
  [ -n "$plat" ] && plat="$(platform_detect "$vc")"
  root="$(platform_root "$plat")"
  case "$plat" in
    proxmox|openshift) printf '%s/vcenter.auto.tfvars\n' "$root" ;;
    *) printf '%s/vcenter.auto.tfvars\n' "$root" ;;
  esac
}

platform_credentials_candidates() {
  # Prints candidate credential files, most specific first.
  local vc="${1:-}" root="${ROOT_DIR:-.}" svc="${vc##*_}"
  printf '%s/secure/%s/%s/credentials.tfvars\n' "$root" "$svc" "$vc"
  printf '%s/secure/%s/credentials.tfvars\n' "$root" "$svc"
  printf '%s/secure/%s/%s/credentials.tfvars\n' "$root" "$svc" "${vc%_*}"
}

platform_clean_auto_tfvars() {
  # Removes only the current platform's generated auto tfvars; never touches
  # another platform's decrypted credentials.
  local vc="${1:-}" env="${2:-dev}" plat="${3:-}" root
  if [ -z "$plat" ]; then
    plat="$(platform_detect "$vc" 2>/dev/null || printf 'vsphere')"
  fi
  root="$(platform_root "$plat")"
  case "$plat" in
    proxmox) rm -f "${ROOT_DIR:-.}/terraform/proxmox/"*.auto.tfvars 2>/dev/null || true ;;
    openshift) rm -f "${ROOT_DIR:-.}/terraform/openshift/"*.auto.tfvars 2>/dev/null || true ;;
    *) rm -f "${ROOT_DIR:-.}/terraform/"*.auto.tfvars 2>/dev/null || true ;;
  esac
}

platform_target_address() {
  # Terraform target address used by deploy-vm.sh/destroy.sh.
  local plat="${1:-vsphere}" vm="${2:-}"
  case "$plat" in
    proxmox) printf 'proxmox_virtual_environment_vm["%s"]\n' "$vm" ;;
    openshift) printf 'module.vm["%s"]\n' "$vm" ;;
    *) printf 'module.vm["%s"]\n' "$vm" ;;
  esac
}