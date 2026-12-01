#!/usr/bin/env bash
# Create the self-managed NKP management cluster. Starts on the controller,
# runs on the bootstrap VM. Takes roughly 20-40 minutes. Idempotent: skips
# creation if the management cluster is already reachable.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config
run_on_vm "$0" "$@"

require_cmds nkp kubectl docker
require_vars MGMT_CLUSTER_NAME NUTANIX_ENDPOINT NUTANIX_USER NUTANIX_PASSWORD \
  NUTANIX_PRISM_ELEMENT_CLUSTER_NAME NUTANIX_SUBNET_NAME NUTANIX_STORAGE_CONTAINER_NAME \
  NKP_NODE_IMAGE_NAME CONTROL_PLANE_ENDPOINT_IP LB_IP_RANGE

MGMT_CONF="${KUBE_DIR}/mgmt.conf"

if [[ -s "${MGMT_CONF}" ]] && kubectl --kubeconfig "${MGMT_CONF}" get nodes >/dev/null 2>&1; then
  ok "Management cluster ${MGMT_CLUSTER_NAME} already exists and is reachable"
else
  nkp_cluster_args "${MGMT_CLUSTER_NAME}" "${CONTROL_PLANE_ENDPOINT_IP}" "${LB_IP_RANGE}"
  NKP_ARGS+=(--self-managed)

  # NUTANIX_USER and NUTANIX_PASSWORD are read from the environment by nkp.
  cd "${WORK_DIR}" || die "Cannot change to ${WORK_DIR}"
  log "Creating management cluster ${MGMT_CLUSTER_NAME} (this blocks until it is self-managed)"
  if ! nkp "${NKP_ARGS[@]}"; then
    die "nkp create cluster failed. Inspect with: kubectl --kubeconfig ${WORK_DIR}/${MGMT_CLUSTER_NAME}-bootstrap.conf get clusters,machines,nutanixmachines -A . Before retrying, remove the leftover bootstrap cluster: nkp delete bootstrap"
  fi
  [[ -s "${WORK_DIR}/${MGMT_CLUSTER_NAME}.conf" ]] || die "Expected kubeconfig ${WORK_DIR}/${MGMT_CLUSTER_NAME}.conf was not created"
  install -m 0600 "${WORK_DIR}/${MGMT_CLUSTER_NAME}.conf" "${MGMT_CONF}"
fi

export KUBECONFIG="${MGMT_CONF}"
kubectl wait --for=condition=Ready node --all --timeout=15m
kubectl get nodes -o wide

# The dashboard output contains credentials, so keep it out of the logs.
if nkp get dashboard >"${STATE_DIR}/dashboard.txt" 2>&1; then
  chmod 600 "${STATE_DIR}/dashboard.txt"
  ok "Dashboard details saved to ${STATE_DIR}/dashboard.txt (contains credentials)"
else
  warn "nkp get dashboard failed (the platform applications may still be deploying)"
fi

ok "Management cluster ${MGMT_CLUSTER_NAME} is ready (kubeconfig: ${MGMT_CONF})"
