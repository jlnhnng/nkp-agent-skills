# Contributing

Contributions are welcome through GitHub pull requests. Do not push directly
to `main`.

## Before you open a pull request

```bash
shellcheck --severity=warning scripts/*.sh
tofu fmt -check -recursive
```

Keep to the conventions the scripts and the agent instructions rely on:

- Every stage script is non-interactive and idempotent, and ends with
  `ok "..."` (an `OK:` line) or `die "..."` (a `FAIL:` line and a non-zero
  exit). Use the helpers in `scripts/lib.sh`.
- Secrets come only from `.env.secrets`. Never print them, pass them on a
  command line or write them to a log.
- When you add or change a stage, update the stage tables in
  [README.md](../README.md) and [AGENTS.md](../AGENTS.md) and the stage card in
  [SKILL.md](../skills/nkp-deploy/SKILL.md).
- Never commit `config.env`, `.env.secrets`, `.state/`, kubeconfigs, the SSH
  key or `*.tfstate`. Check `git status` before committing.
