#!/usr/bin/env bash
# Create the NKP project and place it on the labelled workload cluster. Starts
# on the controller, runs on the bootstrap VM. Idempotent.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config
run_on_vm "$0" "$@"

require_cmds nkp kubectl yq
require_vars PROJECT_NAME WORKSPACE_NAME WORKSPACE_NAMESPACE CLUSTER_LABEL CLUSTER_LABEL_VALUE
use_mgmt

WORKLOAD_CLUSTER_NAME="nkp-${WORKSPACE_NAMESPACE}-cluster"

if kubectl get project "${PROJECT_NAME}" -n "${WORKSPACE_NAMESPACE}" >/dev/null 2>&1; then
  ok "Project ${PROJECT_NAME} already exists"
else
  manifest="${WORK_DIR}/${PROJECT_NAME}.yaml"
  nkp create project "${PROJECT_NAME}" --workspace "${WORKSPACE_NAME}" --dry-run -o yaml > "${manifest}"
  [[ -s "${manifest}" ]] || die "nkp did not generate a project manifest"
  LABEL_KEY="${CLUSTER_LABEL}" LABEL_VALUE="${CLUSTER_LABEL_VALUE}" \
    yq -i 'select(.kind == "Project").spec.placement.clusterSelector.matchLabels[strenv(LABEL_KEY)] = strenv(LABEL_VALUE)' "${manifest}"
  LABEL_KEY="${CLUSTER_LABEL}" LABEL_VALUE="${CLUSTER_LABEL_VALUE}" \
    yq -e 'select(.kind == "Project") | .spec.placement.clusterSelector.matchLabels[strenv(LABEL_KEY)] == strenv(LABEL_VALUE)' "${manifest}" >/dev/null \
    || die "Placement selector was not added to ${manifest}"
  if [[ "${DRY_RUN:-0}" == "1" ]]; then
    ok "DRY_RUN: manifest written to ${manifest}"
    exit 0
  fi
  kubectl apply -f "${manifest}"
fi

kubectl get project "${PROJECT_NAME}" -n "${WORKSPACE_NAMESPACE}"
kubectl get cluster "${WORKLOAD_CLUSTER_NAME}" -n "${WORKSPACE_NAMESPACE}" --show-labels

ok "Project ${PROJECT_NAME} is placed on clusters labelled ${CLUSTER_LABEL}=${CLUSTER_LABEL_VALUE}"
