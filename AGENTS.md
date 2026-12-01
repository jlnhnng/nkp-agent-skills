# NKP 2.19 on Nutanix AHV: agent instructions

This repository holds agent skills for Nutanix Kubernetes Platform (NKP) on
Nutanix AHV, backed by scripts. You operate it by running those scripts and
checking their results. For a task covered by a skill in `skills/`, read and
follow that skill first. Today that is
[skills/nkp-deploy/SKILL.md](skills/nkp-deploy/SKILL.md) for any deployment,
status, resume or recovery task. This file holds the rules that always apply to
every skill.

## Hard rules

- Never print, log, copy or commit secrets:
  - `.env.secrets` and its values (`NUTANIX_PASSWORD`, `NKP_LICENSE_KEY`, `LLM_API_KEY`), and `TF_VAR_nutanix_password`;
  - kubeconfigs: `kubeconfigs/`, `*.kubeconfig`, `*.conf`, and `~/nkp-automation/.state/kube/` on the VM;
  - `.state/dashboard.txt` (dashboard credentials);
  - the SSH private key `bootstrap-node/nutanix_ssh_key`;
  - `*.tfstate*` (the state contains the private key).
- `config.env` holds no secrets and may be read. Never read, `cat`, `source` or `grep` the values of `.env.secrets`; to check it, list key names only: `grep -oE '^[A-Z_]+=' .env.secrets`. Never run `env` or `printenv`.
- Never put `NKP_LICENSE_KEY` or a password on a command line. The scripts read them from `.env.secrets`.
- Never guess `UBUNTU_IMAGE_URL`, `NKP_NODE_IMAGE_URL` or `NKP_BUNDLE_URL`. Ask the user.
- Do not edit a script to get past a failure without telling the user what you changed and why.
- Changes to this repository go through GitHub pull requests. Never push directly to `main` and never force-push.

## Action classes

| Class | Examples | Rule |
| --- | --- | --- |
| Read-only | Reading logs in `.state/logs/`, `kubectl get`, `nkp get`, `ssh ... true`, `DRY_RUN=1` runs of stages 04-06 | Run freely |
| Mutating | `scripts/00-*.sh` to `scripts/06-*.sh`, `scripts/03a-license.sh`, `scripts/07-cleanup.sh`, `scripts/run-all.sh` | Run when the task calls for it; say which stage you are running and why |
| Destructive | `scripts/07-cleanup.sh --extracted`, `scripts/99-destroy.sh`, `tofu destroy`, `nkp delete ...`, `kubectl delete ...`, deleting VMs or images | Always ask the user first. Never add `--yes` or `--extracted` on your own initiative |

## Working loop

1. Observe: find the current stage with the read-only checks in [SKILL.md](skills/nkp-deploy/SKILL.md).
2. Act: run one stage.
3. Verify: the stage's last line starts with `OK:` (success) or `FAIL:` (non-zero exit), then confirm with a live check.
4. Repeat. After a `FAIL:`, fix the cause and re-run the same stage; every stage is idempotent.

Run `scripts/run-all.sh [NN]` only when the user asks for a full or resumed run.

Stages 00, 02, 03 and 05 take a long time (up to 60 minutes). Run them in the
background with output redirected to `.state/logs/<script>.console.log`, and
poll that file for the final `OK:` or `FAIL:` line instead of blocking (see
[SKILL.md](skills/nkp-deploy/SKILL.md)). A log that is not growing does not mean failure: treat
the stage as running until its timeout.

## Sources of truth

When sources disagree, trust them in this order:

1. Live state: `kubectl` and `nkp` on the bootstrap VM, Prism Central.
2. `.state/` on the controller (`bootstrap_ip`, logs).
3. `config.env` (intended state).
4. The numbered `.md` runbooks: manual reference only. Run the scripts; do not retype the runbook commands.

## Reporting

After each stage, report: the stage, `OK` or `FAIL`, the last `OK:` or `FAIL:`
line, and the next step. On failure, add the cause and the fix you propose.
Never include secret values in a report.

## Layout

The controller is wherever this repository is checked out and the scripts
start: a laptop, a jump host, a CI runner or a container. Stages 00, 01 and 99
run there; the other stages run on the bootstrap VM over SSH.

- `config.env`: settings, no secrets (template `config.env.example`). `.env.secrets`: secrets (template `.env.secrets.example`). Both gitignored.
- `scripts/`: the stages; `scripts/lib.sh` holds the shared helpers.
- `images/`: OpenTofu module that imports the Ubuntu and NKP node images into Prism Central.
- `bootstrap-node/`: OpenTofu module for the bootstrap VM (user `nutanix`, generated key `bootstrap-node/nutanix_ssh_key`).
- `.state/`: runtime state (VM address, logs). Gitignored.
- `kubeconfigs/`: local copies of cluster kubeconfigs on the controller. Gitignored; never read or print them.
- `docs/`: manual runbooks, numbered in deployment order (reference only).
- `skills/nkp-deploy/SKILL.md`: the deployment procedure.
- `examples/`: optional, tool-specific setups (OpenCode).

Stages 02-07 copy `scripts/`, `config.env` and `.env.secrets` to
`~/nkp-automation` on the VM and re-run themselves there. Cluster kubeconfigs
are written on the VM to `~/nkp-automation/.state/kube/` (`mgmt.conf`,
`nkp-<namespace>-cluster.conf`).

## Stages

| Script | Runs on | What it does |
| --- | --- | --- |
| `scripts/00-import-images.sh` | controller | Imports the Ubuntu and NKP node images into Prism Central |
| `scripts/01-bootstrap-vm.sh` | controller | Creates the bootstrap VM, waits for SSH and cloud-init, writes `.state/bootstrap_ip` |
| `scripts/02-prepare-host.sh` | VM | Downloads the NKP bundle, installs `nkp`, loads the bootstrap image |
| `scripts/03-mgmt-cluster.sh` | VM | Creates the self-managed management cluster (20-40 min) |
| `scripts/03a-license.sh` | VM | Applies `NKP_LICENSE_KEY`; skips if it is empty or already applied |
| `scripts/04-workspace.sh` | VM | Creates the workspace |
| `scripts/05-workload-cluster.sh` | VM | Creates the labelled workload cluster and fetches its kubeconfig (up to 60 min) |
| `scripts/06-project.sh` | VM | Creates the project and its cluster placement |
| `scripts/07-cleanup.sh [--extracted]` | VM | Deletes the bundle tarball(s); `--extracted` also deletes the extracted bundle |
| `scripts/run-all.sh [NN]` | both | Runs every stage (00-07), or from stage `NN`, stopping at the first failure |
| `scripts/99-destroy.sh --yes [--with-images]` | controller | Destroys the bootstrap VM, optionally the imported images. Does not delete NKP clusters |

Connect to the VM: `ssh -i bootstrap-node/nutanix_ssh_key nutanix@$(cat .state/bootstrap_ip)`.
