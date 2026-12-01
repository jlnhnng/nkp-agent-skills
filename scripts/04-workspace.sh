#!/usr/bin/env bash
# Create the NKP workspace. Starts on the controller, runs on the bootstrap VM.
# Idempotent.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config
run_on_vm "$0" "$@"

require_cmds nkp kubectl
require_vars WORKSPACE_NAME WORKSPACE_NAMESPACE
use_mgmt

if kubectl get workspace "${WORKSPACE_NAME}" >/dev/null 2>&1; then
  ok "Workspace ${WORKSPACE_NAME} already exists"
else
  manifest="${WORK_DIR}/${WORKSPACE_NAME}-workspace.yaml"
  nkp create workspace "${WORKSPACE_NAME}" --namespace "${WORKSPACE_NAMESPACE}" --dry-run -o yaml > "${manifest}"
  [[ -s "${manifest}" ]] || die "nkp did not generate a workspace manifest"
  if [[ "${DRY_RUN:-0}" == "1" ]]; then
    ok "DRY_RUN: manifest written to ${manifest}"
    exit 0
  fi
  kubectl apply -f "${manifest}"
fi

wait_for "namespace ${WORKSPACE_NAMESPACE}" 300 5 kubectl get namespace "${WORKSPACE_NAMESPACE}"
kubectl get workspace "${WORKSPACE_NAME}"
ok "Workspace ${WORKSPACE_NAME} (namespace ${WORKSPACE_NAMESPACE}) is ready"
