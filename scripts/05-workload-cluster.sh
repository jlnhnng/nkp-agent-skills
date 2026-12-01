#!/usr/bin/env bash
# Create a workload cluster in the workspace and fetch its kubeconfig. Starts on
# the controller, runs on the bootstrap VM. Idempotent.
#
# DRY_RUN=1 stops after generating (and labelling) the manifest so it can be
# reviewed: DRY_RUN=1 scripts/05-workload-cluster.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config
run_on_vm "$0" "$@"

require_cmds nkp kubectl yq
require_vars WORKSPACE_NAMESPACE NUTANIX_ENDPOINT NUTANIX_USER NUTANIX_PASSWORD \
  NUTANIX_PRISM_ELEMENT_CLUSTER_NAME NUTANIX_SUBNET_NAME NUTANIX_STORAGE_CONTAINER_NAME \
  NKP_NODE_IMAGE_NAME WORKLOAD_CONTROL_PLANE_ENDPOINT_IP WORKLOAD_LB_IP_RANGE \
  CLUSTER_LABEL CLUSTER_LABEL_VALUE
use_mgmt

WORKLOAD_CLUSTER_NAME="nkp-${WORKSPACE_NAMESPACE}-cluster"
WORKLOAD_CONF="${KUBE_DIR}/${WORKLOAD_CLUSTER_NAME}.conf"
manifest="${WORK_DIR}/${WORKLOAD_CLUSTER_NAME}.yaml"

kubectl get namespace "${WORKSPACE_NAMESPACE}" >/dev/null 2>&1 || die "Namespace ${WORKSPACE_NAMESPACE} not found. Run scripts/04-workspace.sh first."

if kubectl get cluster "${WORKLOAD_CLUSTER_NAME}" -n "${WORKSPACE_NAMESPACE}" >/dev/null 2>&1; then
  ok "Cluster ${WORKLOAD_CLUSTER_NAME} already exists"
else
  nkp_cluster_args "${WORKLOAD_CLUSTER_NAME}" "${WORKLOAD_CONTROL_PLANE_ENDPOINT_IP}" "${WORKLOAD_LB_IP_RANGE}"
  NKP_ARGS+=(--namespace "${WORKSPACE_NAMESPACE}" --dry-run -o yaml)

  log "Generating the manifest for ${WORKLOAD_CLUSTER_NAME}"
  nkp "${NKP_ARGS[@]}" > "${manifest}.raw"
  [[ -s "${manifest}.raw" ]] || die "nkp did not generate a manifest"
  LABEL_KEY="${CLUSTER_LABEL}" LABEL_VALUE="${CLUSTER_LABEL_VALUE}" \
    yq 'select(.kind == "NKPCluster").metadata.labels[strenv(LABEL_KEY)] = strenv(LABEL_VALUE)' "${manifest}.raw" > "${manifest}"
  [[ -s "${manifest}" ]] || die "Labelling the manifest failed"
  LABEL_KEY="${CLUSTER_LABEL}" LABEL_VALUE="${CLUSTER_LABEL_VALUE}" \
    yq -e 'select(.kind == "NKPCluster") | .metadata.labels[strenv(LABEL_KEY)] == strenv(LABEL_VALUE)' "${manifest}" >/dev/null \
    || die "Label ${CLUSTER_LABEL}=${CLUSTER_LABEL_VALUE} was not applied to the NKPCluster in ${manifest}"

  if [[ "${DRY_RUN:-0}" == "1" ]]; then
    ok "DRY_RUN: manifest written to ${manifest}"
    exit 0
  fi
  kubectl apply -f "${manifest}"
fi

wait_for "cluster ${WORKLOAD_CLUSTER_NAME} to exist" 120 5 kubectl get cluster "${WORKLOAD_CLUSTER_NAME}" -n "${WORKSPACE_NAMESPACE}"
log "Waiting for the cluster to become ready (up to 60 minutes)"
# Current Cluster API reports Available (there is no Ready condition any more).
kubectl wait --for=condition=Available "cluster/${WORKLOAD_CLUSTER_NAME}" -n "${WORKSPACE_NAMESPACE}" --timeout=60m
kubectl get nkpcluster,nutanixmachines -n "${WORKSPACE_NAMESPACE}" -o wide || true

nkp get kubeconfig -c "${WORKLOAD_CLUSTER_NAME}" -n "${WORKSPACE_NAMESPACE}" > "${WORKLOAD_CONF}"
chmod 600 "${WORKLOAD_CONF}"
kubectl --kubeconfig "${WORKLOAD_CONF}" wait --for=condition=Ready node --all --timeout=15m
kubectl --kubeconfig "${WORKLOAD_CONF}" get nodes

ok "Workload cluster ${WORKLOAD_CLUSTER_NAME} is ready (kubeconfig: ${WORKLOAD_CONF})"
