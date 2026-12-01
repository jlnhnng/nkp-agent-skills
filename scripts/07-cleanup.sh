#!/usr/bin/env bash
# Free disk space on the bootstrap VM after the clusters are up. Starts on the
# controller, runs on the bootstrap VM.
#
#   scripts/07-cleanup.sh              # delete the downloaded NKP bundle tarball(s)
#   scripts/07-cleanup.sh --extracted  # also delete the extracted bundle directories
#
# Safe to re-run. It refuses to run unless the management cluster is healthy:
# keep the bundle until the management cluster has been created and verified.
# The nkp CLI in /usr/local/bin and the loaded Docker images are never touched.
# Only delete the extracted bundle if you no longer need its contents (image
# bundles for air-gapped installs, upgrades, or re-loading the bootstrap image).
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config
run_on_vm "$0" "$@"

extracted=0
for arg in "$@"; do
  case "${arg}" in
    --extracted) extracted=1 ;;
    *) die "Unknown argument: ${arg}" ;;
  esac
done

require_cmds kubectl
use_mgmt
kubectl get nodes >/dev/null 2>&1 || die "Management cluster is not reachable; not cleaning up"
if kubectl get nodes --no-headers | grep -qv ' Ready '; then
  die "Not all management cluster nodes are Ready; not cleaning up"
fi

avail() { df -BG --output=avail / | tail -1 | tr -dc '0-9'; }
before="$(avail)"

shopt -s nullglob
targets=("${HOME}"/nkp-bundle_*.tar.gz "${HOME}"/nkp-bundle/*.tar.gz)
if ((extracted)); then
  targets+=("${HOME}/nkp-bundle" "${HOME}/nkp-${NKP_VERSION}")
fi

if ((${#targets[@]} == 0)); then
  ok "Nothing to clean up (${before}G free)"
  exit 0
fi

for t in "${targets[@]}"; do
  [[ -e "${t}" ]] || continue
  log "Removing ${t} ($(du -sh "${t}" 2>/dev/null | cut -f1))"
  rm -rf -- "${t}"
done

ok "Cleanup done: ${before}G -> $(avail)G free on /"
