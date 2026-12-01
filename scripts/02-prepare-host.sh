#!/usr/bin/env bash
# Download the NKP bundle on the bootstrap VM, install the nkp CLI and load the
# bootstrap image into Docker. Starts on the controller, runs on the VM.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config
run_on_vm "$0" "$@"

require_vars NKP_VERSION
require_cmds docker tar wget

BUNDLE_DIR="${HOME}/nkp-bundle"
EXTRACTED="${BUNDLE_DIR}/nkp-${NKP_VERSION}"
TARBALL="${BUNDLE_DIR}/nkp-bundle_${NKP_VERSION}_linux_amd64.tar.gz"
mkdir -p "${BUNDLE_DIR}"

installed_version() { nkp version 2>/dev/null | grep -oE 'v[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true; }

# 1. Download and extract the bundle
if [[ -x "${EXTRACTED}/cli/nkp" ]]; then
  ok "Bundle already extracted in ${EXTRACTED}"
else
  require_vars NKP_BUNDLE_URL
  df_gb="$(df -BG --output=avail "${BUNDLE_DIR}" | tail -1 | tr -dc '0-9')"
  log "Available disk space: ${df_gb}G"
  log "Downloading the NKP bundle"
  wget -c -q --show-progress --progress=dot:giga -O "${TARBALL}" --content-disposition --trust-server-names "${NKP_BUNDLE_URL}" 2>&1 || true
  [[ -s "${TARBALL}" ]] || die "Bundle download failed (check NKP_BUNDLE_URL and VM network access)"
  log "Extracting the bundle"
  tar -xzf "${TARBALL}" -C "${BUNDLE_DIR}"
  [[ -x "${EXTRACTED}/cli/nkp" ]] || die "Expected ${EXTRACTED}/cli/nkp after extraction. Does NKP_VERSION (${NKP_VERSION}) match the bundle?"
  rm -f "${TARBALL}"
  ok "Bundle extracted"
fi

# 2. Install the CLI
if [[ "$(installed_version)" == "${NKP_VERSION}" ]]; then
  ok "nkp ${NKP_VERSION} already installed"
else
  sudo install -m 0755 "${EXTRACTED}/cli/nkp" /usr/local/bin/nkp
  [[ "$(installed_version)" == "${NKP_VERSION}" ]] || die "nkp version mismatch after install (expected ${NKP_VERSION})"
  ok "Installed nkp ${NKP_VERSION}"
fi

# 3. Load the bootstrap image
if docker image ls --format '{{.Repository}}:{{.Tag}}' | grep -q "konvoy-bootstrap:${NKP_VERSION}"; then
  ok "Bootstrap image already loaded"
else
  image_tar="${EXTRACTED}/konvoy-bootstrap-image-${NKP_VERSION}.tar"
  [[ -f "${image_tar}" ]] || die "Bootstrap image ${image_tar} not found"
  docker load --input "${image_tar}"
  docker image ls --format '{{.Repository}}:{{.Tag}}' | grep -q 'konvoy-bootstrap' || die "Bootstrap image not present after docker load"
  ok "Bootstrap image loaded"
fi

ok "Bootstrap host prepared: $(nkp version 2>/dev/null | head -1)"
