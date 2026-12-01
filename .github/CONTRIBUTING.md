# Contributing

Contributions are welcome through GitHub pull requests. Do not push directly
to `main`.

## Before you open a pull request

```bash
shellcheck --severity=warning scripts/*.sh examples/*/*.sh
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

## Adding a skill

1. Create `skills/<name>/SKILL.md`. The frontmatter needs `name` (the same as
   the folder name) and a `description` that says when to use the skill.
2. Reuse `scripts/lib.sh` and the existing `config.env` and `.env.secrets`.
   Do not add new places for secrets or state.
3. Add a row to the skills table in [README.md](../README.md), and mention the
   skill in [AGENTS.md](../AGENTS.md) if it needs rules beyond the shared ones.
