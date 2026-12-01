#!/usr/bin/env bash
# Apply the NKP license key (NKP_LICENSE_KEY in .env.secrets) to the management
# cluster. Starts on the controller, runs on the bootstrap VM. Idempotent: it
# changes nothing if the cluster already holds the same key and reports a
# level above Starter. The key is never printed.
#
# Needed before creating clusters with images that require a Pro/Ultimate
# license (for example the CIS node image).
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config
run_on_vm "$0" "$@"

require_cmds kubectl yq
use_mgmt

LICENSE_NS=kommander
LICENSE_NAME=nutanix-license

license_level() {
  kubectl get license.kommander.mesosphere.io "${LICENSE_NAME}" -n "${LICENSE_NS}" \
    -o jsonpath='{.status.dkpLevel}/{.status.valid}' 2>/dev/null || true
}

if [[ -z "${NKP_LICENSE_KEY:-}" ]]; then
  warn "NKP_LICENSE_KEY is not set in .env.secrets; leaving the license unchanged (level/valid: $(license_level))"
  exit 0
fi

# Compare with the key already stored in the cluster, ignoring surrounding whitespace.
trim() { local s="$1"; s="${s#"${s%%[![:space:]]*}"}"; printf '%s' "${s%"${s##*[![:space:]]}"}"; }
current="$(kubectl get secret "${LICENSE_NAME}" -n "${LICENSE_NS}" -o jsonpath='{.data.nutanix-license-key}' 2>/dev/null | base64 -d 2>/dev/null || true)"
level="$(license_level)"

if [[ -n "${current}" && "$(trim "${current}")" == "$(trim "${NKP_LICENSE_KEY}")" && "${level}" == */true && "${level}" != Starter/* ]]; then
  ok "License already applied (level/valid: ${level})"
  exit 0
fi

log "Applying the license key to ${LICENSE_NS}/${LICENSE_NAME}"
# The key is piped through stdin so it never appears in a process list.
printf '%s' "$(trim "${NKP_LICENSE_KEY}")" \
  | kubectl create secret generic "${LICENSE_NAME}" -n "${LICENSE_NS}" \
      --from-file=nutanix-license-key=/dev/stdin --dry-run=client -o yaml \
  | yq '.metadata.labels.kommanderType = "license"' \
  | kubectl apply -f - >/dev/null

kubectl apply -f - >/dev/null <<EOF
apiVersion: kommander.mesosphere.io/v1beta1
kind: License
metadata:
  name: ${LICENSE_NAME}
  namespace: ${LICENSE_NS}
spec:
  nutanixLicenseRef:
    name: ${LICENSE_NAME}
EOF

license_ok() {
  local l; l="$(license_level)"
  [[ "${l}" == */true && "${l}" != Starter/* && "${l}" != /* ]]
}
wait_for "license to become valid above Starter" 300 5 license_ok
ok "License applied (level/valid: $(license_level))"
