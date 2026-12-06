#!/usr/bin/env bash
# ============================================================
# VMPilot  (c) 2026 Rakibuzzaman (Engr. Rakib)
# Original author - do not remove this attribution.
# GitHub: https://github.com/engr-rakib
# Web:    https://engr-rakib.github.io/web
# ============================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

usage() {
  printf '%s\n' \
    'Usage:' \
    '  scripts/proxmox-inventory.sh <target> list <key> [--json]' \
    '  scripts/proxmox-inventory.sh <target> options [--json]' \
    '  scripts/proxmox-inventory.sh <target> live vms|hosts|datastores|alarms [--json]' \
    '' \
    'Keys: dc|cluster|template|datastore|network|resource_pool|host|vm'
  exit "${1:-0}"
}

[ $# -ge 2 ] || usage 1
TARGET="$1"
MODE="$2"
shift 2
LIST_KEY=""
LIVE_WHAT=""
JSON_OUT=false
POS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --json) JSON_OUT=true ;;
    -h|--help) usage 0 ;;
    *) POS+=("$1") ;;
  esac
  shift
done

vdir_for() {
  local root="$1" target="$2"
  if [ -d "${ROOT_DIR}/${root}/${target##*_}/${target}" ]; then
    printf '%s/%s/%s' "$root" "${target##*_}" "$target"
  else
    printf '%s/%s' "$root" "$target"
  fi
}

SEC_REL="$(vdir_for secure "$TARGET")"
INV_FILE="${ROOT_DIR}/${SEC_REL}/vcenter.tfvars"
CRED_FILE="${ROOT_DIR}/${SEC_REL}/credentials.tfvars"
[ -f "$CRED_FILE" ] || CRED_FILE="${ROOT_DIR}/secure/${TARGET##*_}/credentials.tfvars"

[ -f "$INV_FILE" ] || { echo "Error: inventory not found for ${TARGET}" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo 'Error: jq is required' >&2; exit 1; }
command -v curl >/dev/null 2>&1 || { echo 'Error: curl is required' >&2; exit 1; }

read_scalar() {
  local key="$1"
  grep -E "^${key}[[:space:]]*=" "$INV_FILE" 2>/dev/null | head -1 \
    | sed -E 's/^[^\"]*"([^\"]*)".*/\1/' || true
}
read_list() {
  local key="$1"
  grep -E "^${key}[[:space:]]*=" "$INV_FILE" 2>/dev/null | head -1 \
    | grep -oE '"[^"]+"' | tr -d '"' || true
}

DC="$(read_scalar datacenter)"
DOMAIN="$(read_scalar domain)"
GATEWAY="$(read_scalar gateway)"
NETMASK="$(grep -E '^netmask[[:space:]]*=' "$INV_FILE" | head -1 | grep -oE '[0-9]+' || true)"
NETMASK="${NETMASK:-24}"
BASE_IP="$(read_scalar ipam_base_ip)"
mapfile -t CACHED_CLUSTERS < <(read_list clusters)
mapfile -t CACHED_TEMPLATES < <(read_list templates)
mapfile -t CACHED_DATASTORES < <(read_list datastores)
mapfile -t CACHED_NETWORKS < <(read_list networks)
mapfile -t CACHED_POOLS < <(read_list resource_pools)

CRED_CONTENT=""
if command -v sops >/dev/null 2>&1 && [ -f "$CRED_FILE" ]; then
  CRED_CONTENT=$(sops -d "$CRED_FILE" 2>/dev/null || true)
fi
[ -n "$CRED_CONTENT" ] || CRED_CONTENT="$(cat "$CRED_FILE" 2>/dev/null || true)"
PVE_SERVER="$(grep -oP 'proxmox_server\s*=\s*"\K[^"]+' <<<"$CRED_CONTENT" || true)"
PVE_PORT="$(grep -E '^proxmox_port[[:space:]]*=' <<<"$CRED_CONTENT" | grep -oE '[0-9]+' || true)"
PVE_PORT="${PVE_PORT:-8006}"
PVE_USER="$(grep -oP 'proxmox_user\s*=\s*"\K[^"]+' <<<"$CRED_CONTENT" || true)"
PVE_PASSWORD="$(grep -oP 'proxmox_password\s*=\s*"\K[^"]+' <<<"$CRED_CONTENT" || true)"
PVE_TOKEN_ID="$(grep -oP 'proxmox_token_id\s*=\s*"\K[^"]+' <<<"$CRED_CONTENT" || true)"
PVE_TOKEN_SECRET="$(grep -oP 'proxmox_token_secret\s*=\s*"\K[^"]+' <<<"$CRED_CONTENT" || true)"

COOKIE=""
CSRF=""
if [ -n "$PVE_TOKEN_ID" ] && [ -n "$PVE_TOKEN_SECRET" ]; then
  AUTH=(-H "Authorization: PVEAPIToken=${PVE_TOKEN_ID}=${PVE_TOKEN_SECRET}")
elif [ -n "$PVE_USER" ] && [ -n "$PVE_PASSWORD" ] && [ -n "$PVE_SERVER" ]; then
  _realm="${PVE_USER##*@}"; _user="${PVE_USER%@*}"
  [ "$_realm" = "$PVE_USER" ] && { _user="$PVE_USER"; _realm=pam; }
  _ticket=$(curl -sk --max-time 15 -X POST --data-urlencode "username=${_user}@${_realm}" --data-urlencode "password=${PVE_PASSWORD}" "https://${PVE_SERVER}:${PVE_PORT}/api2/json/access/ticket" 2>/dev/null || true)
  COOKIE=$(jq -r '.data.ticket // empty' <<<"$_ticket" 2>/dev/null || true)
  CSRF=$(jq -r '.data.CSRFPreventionToken // empty' <<<"$_ticket" 2>/dev/null || true)
  AUTH=(-H "Cookie: PVEAuthCookie=${COOKIE}" -H "CSRFPreventionToken: ${CSRF}")
else
  AUTH=()
fi

pve_api() {
  local path="$1"
  [ -n "$PVE_SERVER" ] || return 1
  curl -sk --max-time 20 "${AUTH[@]}" "https://${PVE_SERVER}:${PVE_PORT}/api2/json${path}" 2>/dev/null
}

api_data() {
  local path="$1" response
  response=$(pve_api "$path" || true)
  jq -c '.data // []' <<<"$response" 2>/dev/null || printf '[]\n'
}

nodes_json="$(api_data /nodes)"
cluster_json="$(api_data /cluster/status)"
resources_json="$(api_data '/cluster/resources?type=vm')"
version_json="$(api_data /version)"
CLUSTER_NAME="$(jq -r '.[]? | select(.type == "cluster") | .name' <<<"$cluster_json" | head -1 || true)"
CLUSTER_NAME="${CLUSTER_NAME:-${CACHED_CLUSTERS[0]:-${DC:-pve}}}"
VERSION="$(jq -r '((.release // "PVE") + " " + (.version // ""))' <<<"$version_json" 2>/dev/null | sed -E 's/[[:space:]]+/ /g; s/ $//' || true)"

mapfile -t NODES < <(jq -r '.[].node' <<<"$nodes_json" 2>/dev/null || true)
mapfile -t BRIDGES < <(for node in "${NODES[@]:-}"; do api_data "/nodes/${node}/network"; done | jq -r '.[]? | select(.type == "bridge" or .type == "OVSBridge" or (.iface // "" | startswith("vmbr"))) | .iface' | sort -u)
mapfile -t STORAGE < <(for node in "${NODES[@]:-}"; do api_data "/nodes/${node}/storage"; done | jq -r '.[]? | select(.content != "backup") | .storage' | sort -u)
[ "${#BRIDGES[@]}" -gt 0 ] || BRIDGES=("${CACHED_NETWORKS[@]:-vmbr0}")
[ "${#STORAGE[@]}" -gt 0 ] || STORAGE=("${CACHED_DATASTORES[@]:-}")

json_array() {
  printf '%s\n' "$@" | sed '/^$/d' | jq -R . | jq -s .
}

host_objects() {
  local node net st
  for node in "${NODES[@]:-}"; do
    net=$(api_data "/nodes/${node}/network")
    st=$(api_data "/nodes/${node}/storage")
    jq -cn --arg name "$node" \
      --arg ip "$(jq -r '.[]? | select(.address != null and (.address | startswith("169.254.") | not) and (.address | startswith("fe80:") | not)) | .address' <<<"$net" | head -1)" \
      --argjson networks "$(jq -c '[.[]? | select(.type == "bridge" or .type == "OVSBridge" or (.iface // "" | startswith("vmbr"))) | .iface] | unique' <<<"$net")" \
      --argjson datastores "$(jq -c '[.[]? | select(.content != "backup") | .storage] | unique' <<<"$st")" \
      '{name:$name,ip:$ip,networks:$networks,datastores:$datastores}'
  done
}

vm_objects() {
  jq -c '[.[]? | select(.type == "qemu") | {name:(.name // ("vmid-" + (.vmid|tostring))), vmid, node, status:(.status // "stopped"), template:(.template // false), maxmem:(.maxmem // 0), maxdisk:(.maxdisk // 0)}]' <<<"$resources_json"
}

storage_objects() {
  local node
  for node in "${NODES[@]:-}"; do
    api_data "/nodes/${node}/storage"
  done | jq -c '[.[]? | select(.content != "backup") | {name:.storage,type:(.type // ""),capacity:(.total // 0),free:(.avail // 0),used:(.used // 0)}] | unique_by(.name)'
}

case "$MODE" in
  list)
    case "${POS[0]:-}" in
      dc|datacenter) LIST_KEY=dc; printf '%s\n' "$DC" ;;
      cluster|clusters) LIST_KEY=cluster; mapfile -t a < <(jq -r '.[]?.name' <<<"$cluster_json"; printf '%s\n' "${CACHED_CLUSTERS[@]:-}"); ;;
      template|templates) LIST_KEY=template; jq -r '.[]? | select(.template == true) | .name' <<<"$resources_json" ;;
      datastore|datastores) LIST_KEY=datastore; printf '%s\n' "${STORAGE[@]}" ;;
      network|networks) LIST_KEY=network; printf '%s\n' "${BRIDGES[@]}" ;;
      resource_pool|resource_pools) LIST_KEY=resource_pool; printf '%s\n' "${CACHED_POOLS[@]:-}" ;;
      host|hosts) LIST_KEY=host; printf '%s\n' "${NODES[@]}" ;;
      vm|vms) LIST_KEY=vm; jq -r '.[]? | select(.template != true) | .name' <<<"$resources_json" ;;
      *) echo "Error: unknown list key '${POS[0]:-}'" >&2; exit 1 ;;
    esac | awk 'NF && !seen[$0]++' | if $JSON_OUT; then jq -R . | jq -s .; else cat; fi
    ;;
  options)
    hosts="$(host_objects | jq -s .)"
    vms="$(vm_objects)"
    storage="$(storage_objects)"
    jq -cn --arg datacenter "$DC" --arg version "$VERSION" \
      --argjson datacenters "$(json_array "$DC")" \
      --argjson clusters "$(json_array "${CACHED_CLUSTERS[@]:-$CLUSTER_NAME}")" \
      --argjson templates "$(jq -c '[.[]? | select(.template == true) | (.name // ("vmid-" + (.vmid|tostring)))]' <<<"$resources_json")" \
      --argjson datastores "$(json_array "${STORAGE[@]}")" \
      --argjson networks "$(json_array "${BRIDGES[@]}")" \
      --argjson hosts "$hosts" --argjson vms "$vms" --argjson storage "$storage" \
      --arg domain "$DOMAIN" --arg gateway "$GATEWAY" --argjson netmask "$NETMASK" --arg base "$BASE_IP" \
      '{datacenter:$datacenter,datacenters:$datacenters,version:$version,clusters:$clusters,templates:$templates,datastores:$datastores,networks:$networks,resource_pools:[],hosts:$hosts,vms:$vms,storage:$storage,domain:$domain,gateway:$gateway,netmask:$netmask,ipam_base_ip:$base,items:{clusters:$clusters,templates:$templates,datastores:$datastores,networks:$networks,hosts:($hosts|map(.name))}}'
    ;;
  live)
    LIVE_WHAT="${POS[0]:-vms}"
    case "$LIVE_WHAT" in
      vms) vm_objects ;;
      hosts) host_objects | jq -s '[.[] | . + {status:"connected",power:"poweredOn"}]' ;;
      datastores) storage_objects ;;
      alarms) printf '[]\n' ;;
      *) echo "{\"ok\":false,\"error\":\"unknown live type ${LIVE_WHAT}\"}" >&2; exit 1 ;;
    esac
    ;;
  *) echo "Error: unknown mode '${MODE}'" >&2; usage 1 ;;
esac
