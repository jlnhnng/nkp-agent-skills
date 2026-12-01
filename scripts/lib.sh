#!/usr/bin/env bash
# Shared helpers for the NKP automation scripts. Source this file; do not run it.
#
# Scripts 00 and 01 run on the controller (OpenTofu + Prism Central API).
# Scripts 02-07 start on the controller, copy config and scripts to the
# bootstrap VM, and re-run themselves there over SSH (see run_on_vm).

set -euo pipefail

LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${LIB_DIR}/.." && pwd)"
STATE_DIR="${ROOT_DIR}/.state"
LOG_DIR="${STATE_DIR}/logs"
KUBE_DIR="${STATE_DIR}/kube"
WORK_DIR="${STATE_DIR}/work"
mkdir -p "${LOG_DIR}" "${KUBE_DIR}" "${WORK_DIR}"

log()  { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*" >&2; }
ok()   { log "OK: $*"; }
warn() { log "WARN: $*"; }
die()  { log "FAIL: $*"; exit 1; }

on_vm() { [[ "${NKP_ON_VM:-0}" == "1" ]]; }

# --- configuration -----------------------------------------------------------

load_config() {
  [[ -f "${ROOT_DIR}/config.env" ]] || die "config.env not found. Copy config.env.example to config.env and fill it in."
  set -a
  # shellcheck disable=SC1091
  source "${ROOT_DIR}/config.env"
  if [[ -f "${ROOT_DIR}/.env.secrets" ]]; then
    # shellcheck disable=SC1091
    source "${ROOT_DIR}/.env.secrets"
  fi
  set +a

  : "${NUTANIX_PORT:=9440}"
  : "${NUTANIX_USER:=admin}"
  : "${NUTANIX_INSECURE:=false}"
  : "${IMAGE_URL_ALLOW_INSECURE:=false}"
  : "${BOOTSTRAP_VM_NAME:=nkp-bootstrap}"
  : "${BOOTSTRAP_VCPUS:=4}"
  : "${BOOTSTRAP_MEMORY_GB:=8}"
  : "${BOOTSTRAP_DISK_GB:=100}"
  : "${SSH_PRIVATE_KEY_FILENAME:=nutanix_ssh_key}"
  : "${NKP_VERSION:=v2.19.0}"
  : "${REGISTRY_MIRROR_URL:=}"
  : "${CONTROL_PLANE_REPLICAS:=1}"
  : "${CONTROL_PLANE_VCPUS:=4}"
  : "${CONTROL_PLANE_MEMORY_GB:=16}"
  : "${WORKER_REPLICAS:=4}"
  : "${WORKER_VCPUS:=8}"
  : "${WORKER_MEMORY_GB:=32}"
  export NUTANIX_PORT NUTANIX_USER NUTANIX_INSECURE
}

require_vars() {
  local missing=() v
  for v in "$@"; do
    [[ -n "${!v:-}" ]] || missing+=("$v")
  done
  if ((${#missing[@]})); then
    die "Missing required setting(s): ${missing[*]} (config.env / .env.secrets)"
  fi
}

require_cmds() {
  local missing=() c
  for c in "$@"; do
    command -v "$c" >/dev/null 2>&1 || missing+=("$c")
  done
  if ((${#missing[@]})); then
    die "Missing required command(s): ${missing[*]}"
  fi
}

# Wait until "$@" succeeds. Usage: wait_for "description" timeout_s interval_s cmd...
wait_for() {
  local desc="$1" timeout="$2" interval="$3"
  shift 3
  local start now
  start="$(date +%s)"
  log "Waiting for ${desc} (timeout ${timeout}s)..."
  until "$@" >/dev/null 2>&1; do
    now="$(date +%s)"
    if ((now - start >= timeout)); then
      die "Timed out waiting for ${desc}"
    fi
    sleep "$interval"
  done
  ok "${desc}"
}

# --- controller: OpenTofu variables ------------------------------------------

export_tf_vars() {
  export TF_IN_AUTOMATION=1
  export TF_VAR_nutanix_user="${NUTANIX_USER}"
  export TF_VAR_nutanix_password="${NUTANIX_PASSWORD}"
  export TF_VAR_nutanix_endpoint="${NUTANIX_ENDPOINT}"
  export TF_VAR_nutanix_port="${NUTANIX_PORT}"
  export TF_VAR_nutanix_insecure="${NUTANIX_INSECURE}"
  export TF_VAR_prism_element_cluster_name="${NUTANIX_PRISM_ELEMENT_CLUSTER_NAME}"
  export TF_VAR_subnet_name="${NUTANIX_SUBNET_NAME:-}"
  export TF_VAR_image_name="${UBUNTU_IMAGE_NAME:-}"
  export TF_VAR_vm_name="${BOOTSTRAP_VM_NAME}"
  export TF_VAR_num_vcpus="${BOOTSTRAP_VCPUS}"
  export TF_VAR_memory_gb="${BOOTSTRAP_MEMORY_GB}"
  export TF_VAR_disk_size_gb="${BOOTSTRAP_DISK_GB}"
  export TF_VAR_ssh_private_key_filename="${SSH_PRIVATE_KEY_FILENAME}"
  export TF_VAR_allow_insecure_url="${IMAGE_URL_ALLOW_INSECURE}"
}

# --- controller: Prism Central REST API --------------------------------------

# GET a Prism Central URL; credentials are passed through a curl config on a
# file descriptor so they never appear in the process list.
pc_get() {
  local url="$1"; shift
  local user="${NUTANIX_USER}" pass="${NUTANIX_PASSWORD}"
  pass="${pass//\\/\\\\}"
  pass="${pass//\"/\\\"}"
  local opts=(-sS --max-time 60 -H 'Accept: application/json')
  [[ "${NUTANIX_INSECURE}" == "true" ]] && opts+=(-k)
  curl "${opts[@]}" -K <(printf 'user = "%s:%s"\n' "$user" "$pass") "$@" "$url"
}

# Print the ext_id of the image with the given name (empty if it does not
# exist). Returns non-zero if the image API cannot be queried.
pc_image_ext_id() {
  local name="$1" v out
  for v in v4.2 v4.1 v4.0; do
    out="$(pc_get "https://${NUTANIX_ENDPOINT}:${NUTANIX_PORT}/api/vmm/${v}/content/images" \
      -G --data-urlencode "\$filter=name eq '${name}'" 2>/dev/null)" || continue
    if jq -e '(.data|type=="array") or (.data==null and .metadata!=null)' <<<"$out" >/dev/null 2>&1; then
      jq -r 'if (.data|type)=="array" then (.data[0].extId // "") else "" end' <<<"$out"
      return 0
    fi
  done
  return 1
}

# --- controller: bootstrap VM access -----------------------------------------

ssh_key_path() { printf '%s/bootstrap-node/%s' "${ROOT_DIR}" "${SSH_PRIVATE_KEY_FILENAME:-nutanix_ssh_key}"; }

bootstrap_ip() {
  [[ -s "${STATE_DIR}/bootstrap_ip" ]] || die "No bootstrap VM address recorded. Run scripts/01-bootstrap-vm.sh first."
  cat "${STATE_DIR}/bootstrap_ip"
}

# The VM is recreated often in a POC, so host keys are not pinned.
ssh_opts() {
  SSH_OPTS=(-i "$(ssh_key_path)" -o BatchMode=yes -o IdentitiesOnly=yes
    -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR
    -o ConnectTimeout=10 -o ServerAliveInterval=30 -o ServerAliveCountMax=20)
}

vm_ssh() {
  ssh_opts
  ssh "${SSH_OPTS[@]}" "nutanix@$(bootstrap_ip)" "$@"
}

sync_to_vm() {
  ssh_opts
  local ip; ip="$(bootstrap_ip)"
  local files=(scripts config.env)
  [[ -f "${ROOT_DIR}/.env.secrets" ]] && files+=(.env.secrets)
  tar -C "${ROOT_DIR}" -czf - "${files[@]}" \
    | ssh "${SSH_OPTS[@]}" "nutanix@${ip}" \
      'mkdir -p "$HOME/nkp-automation" && tar -xzf - -C "$HOME/nkp-automation" && chmod 600 "$HOME/nkp-automation/.env.secrets" 2>/dev/null; chmod +x "$HOME/nkp-automation/scripts/"*.sh'
}

# Re-run the calling script on the bootstrap VM. No-op when already there.
# Usage (right after load_config): run_on_vm "$0" "$@"
run_on_vm() {
  on_vm && return 0
  local script_name; script_name="$(basename "$1")"; shift
  local logfile="${LOG_DIR}/${script_name%.sh}.log"
  local rc=0 args=""
  ((${#} > 0)) && args="$(printf '%q ' "$@")"
  sync_to_vm
  log "Running ${script_name} on the bootstrap VM $(bootstrap_ip) (log: ${logfile})"
  vm_ssh "NKP_ON_VM=1 DRY_RUN=${DRY_RUN:-0} bash \"\$HOME/nkp-automation/scripts/${script_name}\" ${args}" 2>&1 \
    | tee -a "${logfile}" || rc="${PIPESTATUS[0]}"
  exit "${rc}"
}

# --- bootstrap VM: NKP helpers ----------------------------------------------

use_mgmt() {
  [[ -s "${KUBE_DIR}/mgmt.conf" ]] || die "Management cluster kubeconfig missing. Run scripts/03-mgmt-cluster.sh first."
  export KUBECONFIG="${KUBE_DIR}/mgmt.conf"
}

# Build the common 'nkp create cluster nutanix' arguments in NKP_ARGS.
# Usage: nkp_cluster_args <cluster-name> <control-plane-ip> <lb-ip-range>
nkp_cluster_args() {
  NKP_ARGS=(create cluster nutanix -c "$1"
    --endpoint "https://${NUTANIX_ENDPOINT}:${NUTANIX_PORT}"
    --control-plane-endpoint-ip "$2"
    --kubernetes-service-load-balancer-ip-range "$3"
    --control-plane-vm-image "${NKP_NODE_IMAGE_NAME}"
    --control-plane-prism-element-cluster "${NUTANIX_PRISM_ELEMENT_CLUSTER_NAME}"
    --control-plane-subnets "${NUTANIX_SUBNET_NAME}"
    --worker-vm-image "${NKP_NODE_IMAGE_NAME}"
    --worker-prism-element-cluster "${NUTANIX_PRISM_ELEMENT_CLUSTER_NAME}"
    --worker-subnets "${NUTANIX_SUBNET_NAME}"
    --csi-storage-container "${NUTANIX_STORAGE_CONTAINER_NAME}"
    --control-plane-replicas "${CONTROL_PLANE_REPLICAS}"
    --control-plane-vcpus "${CONTROL_PLANE_VCPUS}"
    --control-plane-memory "${CONTROL_PLANE_MEMORY_GB}"
    --worker-replicas "${WORKER_REPLICAS}"
    --worker-vcpus "${WORKER_VCPUS}"
    --worker-memory "${WORKER_MEMORY_GB}")
  if [[ "${NUTANIX_INSECURE}" == "true" ]]; then
    NKP_ARGS+=(--insecure)
  fi
  if [[ -n "${REGISTRY_MIRROR_URL}" ]]; then
    NKP_ARGS+=(--registry-mirror-url "https://${REGISTRY_MIRROR_URL}" --skip-preflight-checks=Registry)
  fi
}
