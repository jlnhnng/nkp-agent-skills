## What and why

## How it was tested

- [ ] `shellcheck --severity=warning scripts/*.sh examples/*/*.sh` and `tofu fmt -check -recursive` pass
- [ ] Stage tables in README.md and AGENTS.md and the stage card in skills/nkp-deploy/SKILL.md are updated if a stage changed
- [ ] No secrets, kubeconfigs, state files or environment-specific values (IPs, cluster names, internal hostnames) are included
