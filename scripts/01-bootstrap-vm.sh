#!/usr/bin/env bash
# Create the bootstrap VM with OpenTofu, wait until it is reachable over SSH and
# fully provisioned by cloud-init, and record its address in .state/bootstrap_ip.
# Runs on the controller. Idempotent.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config
require_cmds tofu ssh curl jq
require_vars NUTANIX_ENDPOINT NUTANIX_PASSWORD NUTANIX_PRISM_ELEMENT_CLUSTER_NAME \
  NUTANIX_SUBNET_NAME UBUNTU_IMAGE_NAME
export_tf_vars

BN_DIR="${ROOT_DIR}/bootstrap-node"
tf() { tofu -chdir="${BN_DIR}" "$@"; }

id="$(pc_image_ext_id "${UBUNTU_IMAGE_NAME}")" || die "Cannot query the Prism Central image API"
[[ -n "${id}" ]] || die "Image '${UBUNTU_IMAGE_NAME}' not found in Prism Central. Run scripts/00-import-images.sh first."

log "Initializing OpenTofu (bootstrap-node)"
tf init -input=false -no-color >/dev/null || { tf init -input=false -no-color; die "tofu init failed"; }
tf apply -auto-approve -input=false -no-color

# The VM address is only known after the guest has booted and reported its IP.
ip=""
for _ in $(seq 1 60); do
  tf apply -refresh-only -auto-approve -input=false -no-color >/dev/null 2>&1 || true
  ip="$(tf output -raw vm_ip_address 2>/dev/null || true)"
  [[ "${ip}" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] && break
  ip=""
  sleep 10
done
[[ -n "${ip}" ]] || die "The VM did not report an IPv4 address within 10 minutes"
printf '%s\n' "${ip}" > "${STATE_DIR}/bootstrap_ip"
ok "Bootstrap VM address: ${ip}"

[[ -s "$(ssh_key_path)" ]] || die "SSH private key $(ssh_key_path) not found"
wait_for "SSH on ${ip}" 600 10 vm_ssh true

log "Waiting for cloud-init to finish (installs Docker, kubectl, helm, yq)"
vm_ssh 'sudo cloud-init status --wait' || true
status="$(vm_ssh 'cloud-init status' 2>/dev/null || true)"
log "cloud-init: ${status//$'\n'/ }"
if grep -q 'status: error' <<<"${status}"; then
  die "cloud-init failed. Inspect /var/log/cloud-init-output.log on ${ip}"
fi

log "Verifying the VM"
vm_ssh 'set -e
  docker version --format "docker {{.Server.Version}}" >/dev/null
  kubectl version --client >/dev/null
  yq --version >/dev/null
  jq --version >/dev/null
  git --version >/dev/null' \
  || die "Tool check failed on the VM (docker, kubectl, yq, jq, git). Inspect /var/log/cloud-init-output.log"

root_gb="$(vm_ssh "df -BG --output=size / | tail -1 | tr -dc '0-9'")"
min_gb=$((BOOTSTRAP_DISK_GB * 9 / 10))
if ((root_gb < min_gb)); then
  warn "Root filesystem is ${root_gb}G but the disk is ${BOOTSTRAP_DISK_GB}G. Expand it: sudo growpart /dev/sda 1 && sudo resize2fs /dev/sda1"
else
  ok "Root filesystem: ${root_gb}G"
fi

ok "Bootstrap VM ready: ssh -i $(ssh_key_path) nutanix@${ip}"
