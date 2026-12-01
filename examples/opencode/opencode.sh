#!/usr/bin/env bash
# Experimental. Start OpenCode for this repo with the model endpoint and MCP
# servers from config.env. Runs on the controller.
#
#   examples/opencode/opencode.sh                  # interactive session
#   examples/opencode/opencode.sh --print-config   # show the settings that would be used (no secrets)
#
# OpenCode gets a minimal environment: only the model endpoint settings and the
# MCP URLs. The Prism Central password and the license key stay out of the
# agent's environment; the scripts load them from .env.secrets themselves when
# they run.
source "$(dirname "${BASH_SOURCE[0]}")/../../scripts/lib.sh"
load_config
require_cmds opencode jq
require_vars LLM_BASE_URL LLM_MODEL LLM_API_KEY
: "${WORK_ROOT:=${ROOT_DIR}}"
OPENCODE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Build the OpenCode config from examples/opencode/opencode.json (permission
# policy, providers, MCP servers disabled) plus an overlay: the configured model,
# the MCP servers that have a URL, and the instruction files as absolute paths.
# It is passed as a whole through OPENCODE_CONFIG_CONTENT, so it does not matter
# where OpenCode looks for an opencode.json.
overlay="$(jq -cn \
  --arg model "${LLM_MODEL}" \
  --arg nkp "${NKP_MCP_URL:-}" \
  --arg prism "${PRISM_MCP_URL:-}" \
  --arg root "${ROOT_DIR}" '
  {model: ("llm/" + $model),
   instructions: [($root + "/AGENTS.md"), ($root + "/skills/nkp-deploy/SKILL.md")],
   provider: {llm: {models: {($model): {name: $model}}}},
   mcp: ((if $nkp != "" then {nkp: {enabled: true}} else {} end)
       + (if $prism != "" then {prism: {enabled: true}} else {} end))}')"
config="$(jq -c --argjson overlay "${overlay}" '. * $overlay' "${OPENCODE_DIR}/opencode.json")"

if [[ "${1:-}" == "--print-config" ]]; then
  jq -n --arg base "${LLM_BASE_URL}" --arg model "${LLM_MODEL}" \
    --arg nkp "${NKP_MCP_URL:-}" --arg prism "${PRISM_MCP_URL:-}" --arg work "${WORK_ROOT}" \
    '{llm_base_url: $base, llm_model: $model, nkp_mcp: ($nkp != ""), prism_mcp: ($prism != ""), work_dir: $work}'
  exit 0
fi

env_args=(
  "HOME=${HOME}" "PATH=${PATH}" "TERM=${TERM:-xterm-256color}" "LANG=${LANG:-en_US.UTF-8}"
  "SHELL=${SHELL:-/bin/bash}" "TMPDIR=${TMPDIR:-/tmp}"
  "LLM_BASE_URL=${LLM_BASE_URL}" "LLM_MODEL=${LLM_MODEL}" "LLM_API_KEY=${LLM_API_KEY}"
  "NKP_MCP_URL=${NKP_MCP_URL:-}" "PRISM_MCP_URL=${PRISM_MCP_URL:-}"
  "NKP_WORK_DIR=${WORK_ROOT}"
  "OPENCODE_CONFIG_CONTENT=${config}"
)
for v in SSH_AUTH_SOCK XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME; do
  [[ -n "${!v:-}" ]] && env_args+=("${v}=${!v}")
done

cd "${ROOT_DIR}" || die "Cannot change to ${ROOT_DIR}"
exec env -i "${env_args[@]}" opencode "$@"
