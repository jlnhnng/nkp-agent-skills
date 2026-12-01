#!/usr/bin/env bash
# Import the Ubuntu cloud image and the NKP node image into Prism Central from
# the URLs in config.env. Runs on the controller.
#
# - Images that already exist in Prism Central (and are not managed by this
#   module) are left alone and need no URL.
# - Images that are missing need a URL; Prism Central downloads them itself.
# - Idempotent: re-running changes nothing once the images exist.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config
require_cmds tofu curl jq
require_vars NUTANIX_ENDPOINT NUTANIX_PASSWORD NUTANIX_PRISM_ELEMENT_CLUSTER_NAME \
  UBUNTU_IMAGE_NAME NKP_NODE_IMAGE_NAME
export_tf_vars

IMG_DIR="${ROOT_DIR}/images"
tf() { tofu -chdir="${IMG_DIR}" "$@"; }

log "Initializing OpenTofu (images)"
tf init -input=false -no-color >/dev/null || { tf init -input=false -no-color; die "tofu init failed"; }

managed="$(tf state list 2>/dev/null || true)"
images_json='{}'

for key in ubuntu nkp; do
  case "${key}" in
    ubuntu) name="${UBUNTU_IMAGE_NAME}"; url="${UBUNTU_IMAGE_URL:-}"; url_var=UBUNTU_IMAGE_URL ;;
    nkp)    name="${NKP_NODE_IMAGE_NAME}"; url="${NKP_NODE_IMAGE_URL:-}"; url_var=NKP_NODE_IMAGE_URL ;;
  esac

  if grep -qF "nutanix_images_v2.image[\"${key}\"]" <<<"${managed}"; then
    log "Image '${name}' is already managed by OpenTofu"
  else
    id="$(pc_image_ext_id "${name}")" || die "Cannot query the Prism Central image API at ${NUTANIX_ENDPOINT}:${NUTANIX_PORT} (check endpoint, credentials and network)"
    if [[ -n "${id}" ]]; then
      ok "Image '${name}' already exists in Prism Central (${id}); not importing"
      continue
    fi
  fi

  [[ -n "${url}" ]] || die "Image '${name}' is missing in Prism Central and ${url_var} is empty. Ask the user for the URL and set it in config.env."
  [[ "${url}" =~ ^https?:// ]] || die "${url_var} must start with http:// or https://"
  if ! curl -sIL --max-time 20 -o /dev/null -f "${url}" 2>/dev/null; then
    warn "${url_var} is not reachable from this machine. That is fine if Prism Central can reach it; the import will fail otherwise."
  fi
  images_json="$(jq -c --arg k "${key}" --arg n "${name}" --arg u "${url}" '. + {($k): {name: $n, url: $u}}' <<<"${images_json}")"
done

if [[ "${images_json}" == "{}" ]]; then
  ok "No images to import"
  exit 0
fi

export TF_VAR_images="${images_json}"
log "Importing images (large files can take a long time): $(jq -r 'to_entries | map(.value.name) | join(", ")' <<<"${images_json}")"
tf apply -auto-approve -input=false -no-color

# Verify that every imported image is visible in Prism Central.
for name in $(jq -r 'to_entries[] | .value.name' <<<"${images_json}"); do
  wait_for "image '${name}' to appear in Prism Central" 1800 15 \
    bash -c 'source "$1"; load_config; [[ -n "$(pc_image_ext_id "$2")" ]]' _ "${LIB_DIR}/lib.sh" "${name}"
done

ok "Images are available in Prism Central"
