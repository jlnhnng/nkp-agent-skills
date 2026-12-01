#!/usr/bin/env bash
# Destroy the bootstrap VM (and optionally the imported images). Runs on the
# controller. Requires --yes. It does NOT delete NKP clusters.
#
#   scripts/99-destroy.sh --yes                 # bootstrap VM only
#   scripts/99-destroy.sh --yes --with-images   # also the images imported by 00-import-images.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config
require_cmds tofu

confirmed=0 with_images=0
for arg in "$@"; do
  case "${arg}" in
    --yes) confirmed=1 ;;
    --with-images) with_images=1 ;;
    *) die "Unknown argument: ${arg}" ;;
  esac
done

log "This will destroy the bootstrap VM '${BOOTSTRAP_VM_NAME}'$([[ ${with_images} == 1 ]] && echo " and the images imported by OpenTofu")."
log "NKP clusters are not touched. Keep the VM until the management cluster pivot has completed."
if [[ ${confirmed} != 1 ]]; then
  die "Re-run with --yes to confirm."
fi

require_vars NUTANIX_ENDPOINT NUTANIX_PASSWORD NUTANIX_PRISM_ELEMENT_CLUSTER_NAME
export_tf_vars
export TF_VAR_images='{}'

tofu -chdir="${ROOT_DIR}/bootstrap-node" init -input=false -no-color >/dev/null
tofu -chdir="${ROOT_DIR}/bootstrap-node" destroy -auto-approve -input=false -no-color
rm -f "${STATE_DIR}/bootstrap_ip"
ok "Bootstrap VM destroyed"

if [[ ${with_images} == 1 ]]; then
  # Destroy exactly what is in the images state; URLs are not needed for that.
  tofu -chdir="${ROOT_DIR}/images" init -input=false -no-color >/dev/null
  tofu -chdir="${ROOT_DIR}/images" destroy -auto-approve -input=false -no-color
  ok "Imported images destroyed"
fi
