#!/usr/bin/env bash
# Run every stage in order, stopping at the first failure. Each stage is
# idempotent, so after fixing a failure just run this script again.
#   scripts/run-all.sh            # all stages (99-destroy is never run)
#   scripts/run-all.sh 03a        # from stage 03a onwards
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

stages=(
  00-import-images.sh
  01-bootstrap-vm.sh
  02-prepare-host.sh
  03-mgmt-cluster.sh
  03a-license.sh
  04-workspace.sh
  05-workload-cluster.sh
  06-project.sh
  07-cleanup.sh
)

start="${1:-00}"
started=0
for script in "${stages[@]}"; do
  [[ "${script%%-*}" == "${start}" ]] && started=1
  ((started)) || continue
  echo ">>> ${script}" >&2
  "./${script}"
done
((started)) || { echo "Unknown start stage: ${start}" >&2; exit 1; }
echo ">>> all stages completed" >&2
