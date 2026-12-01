# OpenCode example

An example setup for [OpenCode](https://opencode.ai). It is optional and
experimental: the skills and `AGENTS.md` work with any agent tool without it.

## What it gives you

- `opencode.json`: a permission policy. It blocks reading secrets (`.env.secrets`,
  kubeconfigs, the SSH key, the OpenTofu state) and running destructive
  commands (`99-destroy.sh`, `nkp delete`, `tofu destroy`, pushes to `main`),
  and asks before running the stage scripts.
- `opencode.sh`: a launcher that starts OpenCode from the repository root with
  a minimal environment. Only the model endpoint settings and the MCP URLs
  reach the agent; the Prism Central password and the license key stay out,
  because the stage scripts read them from `.env.secrets` themselves.

## Settings it needs

Add these to `config.env`:

```bash
LLM_BASE_URL=https://llm.example.com/v1   # any OpenAI-compatible API with tool calling
LLM_MODEL=my-model                        # model name served by that endpoint
NKP_MCP_URL=                              # optional, streamable HTTP
PRISM_MCP_URL=                            # optional, streamable HTTP
```

Add this to `.env.secrets`:

```bash
LLM_API_KEY=''
```

The NKP and Prism Central MCP servers are optional and not part of this
repository; leave their URLs empty to skip them.

## Run it

From the repository root:

```bash
examples/opencode/opencode.sh                  # interactive session
examples/opencode/opencode.sh --print-config   # show the settings it would use (no secrets)
```

The launcher merges `opencode.json` with your settings and passes the result
to OpenCode, so you do not need to copy anything.

Running plain `opencode` from the repository root does not load this policy.
To use it that way, copy `opencode.json` to the repository root. Its paths and
rules are written for the repository root.
