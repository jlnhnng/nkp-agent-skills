# NKP agent skills

Agent Skills for operating [Nutanix Kubernetes Platform (NKP)](https://www.nutanix.com/products/kubernetes-management-platform)
2.19 on Nutanix AHV, backed by a set of small, idempotent scripts that an AI
coding agent can run safely.

The scripts work on their own. For agents, the repository includes
[Agent Skills](skills/) with the step-by-step procedures and an
[AGENTS.md](AGENTS.md) with the rules that always apply. Nothing in it is
specific to one tool: any agent that reads `AGENTS.md` and can run shell
commands can use it. Tool-specific setups, such as a permission policy, live in
[examples/](examples/).

## Skills

| Skill | What it does |
| --- | --- |
| [`nkp-deploy`](skills/nkp-deploy/SKILL.md) | Deploys NKP end to end (stages 00-07): finds the current stage, runs the next one, verifies it and recovers from failures |

Future skills go in `skills/<name>/` and share the scripts, `config.env`,
`.env.secrets` and state of this repository.

> This is a community project, not an official Nutanix product. It does not
> include NKP: you need your own NKP entitlement, license key and download
> links.

## Where things run

Four places are involved. You only work on the first one; the scripts reach
the others.

```mermaid
flowchart LR
  subgraph ctrl [Controller]
    scripts["Starts every stage, runs 00, 01 and 99, hosts your AI agent"]
  end
  subgraph ahv [Nutanix AHV]
    pc[Prism Central]
    vm[Bootstrap VM]
    mgmt[Management cluster]
    workload[Workload cluster]
  end
  scripts -->|"00, 01: API and OpenTofu"| pc
  pc -->|"01: creates"| vm
  scripts -->|"02-07: SSH"| vm
  vm -->|"03: creates"| mgmt
  vm -->|"03a, 04, 06: configure"| mgmt
  mgmt -->|"05: creates"| workload
```

| Place | What runs there | Provided by |
| --- | --- | --- |
| Controller | You start every stage here. Stages 00, 01 and 99 run here (OpenTofu and the Prism Central API). Your AI agent runs here too | You: any machine with a checkout of this repository (see [Choosing a controller](#choosing-a-controller)) |
| Prism Central | Downloads the node images and creates the VMs | Your Nutanix environment |
| Bootstrap VM | Stages 02-07 run here, started from the controller over SSH. All NKP work happens here: the `nkp` CLI, Docker, the temporary bootstrap cluster, `kubectl` | Stage 01 creates it on AHV |
| Management and workload clusters | NKP itself | Stages 03 and 05 |

You never log in to the bootstrap VM to run anything. You start every stage on
the controller. Stages 00, 01 and 99 do their work there. For stages 02-07 the
script first copies `scripts/`, `config.env` and `.env.secrets` to the VM, then
runs itself there over SSH; the work happens on the VM and the output is shown
on the controller. After stage 03 the
management cluster is self-managed, so the clusters do not depend on the
bootstrap VM or the controller.

## Stages

| Stage | Script | Runs on | Result |
| --- | --- | --- | --- |
| 00 | `scripts/00-import-images.sh` | Controller | Ubuntu 24.04 and NKP node images in Prism Central |
| 01 | `scripts/01-bootstrap-vm.sh` | Controller | Ubuntu bootstrap VM with Docker, kubectl, helm, yq (cloud-init) |
| 02 | `scripts/02-prepare-host.sh` | Bootstrap VM | NKP bundle downloaded, `nkp` CLI installed, bootstrap image loaded |
| 03 | `scripts/03-mgmt-cluster.sh` | Bootstrap VM | Self-managed management cluster |
| 03a | `scripts/03a-license.sh` | Bootstrap VM | License applied (needed for Pro or Ultimate images such as CIS) |
| 04 | `scripts/04-workspace.sh` | Bootstrap VM | Workspace |
| 05 | `scripts/05-workload-cluster.sh` | Bootstrap VM | Labelled workload cluster and its kubeconfig |
| 06 | `scripts/06-project.sh` | Bootstrap VM | Project placed on the labelled cluster |
| 07 | `scripts/07-cleanup.sh` | Bootstrap VM | Bundle tarball removed from the bootstrap VM |
| 99 | `scripts/99-destroy.sh` | Controller | Bootstrap VM (and optionally the imported images) removed; clusters are kept |

Every script is non-interactive and idempotent, and ends with a line starting
with `OK:` or `FAIL:`. After a failure, fix the cause and run the same stage
again.

## Prerequisites

- Nutanix AHV with Prism Central, a subnet with free IP addresses for the
  cluster control plane endpoints and load balancer ranges, and a storage
  container.
- An NKP 2.19 entitlement: the NKP bundle URL, the NKP node image URL and,
  for Pro or Ultimate images, a license key.
- An Ubuntu 24.04 cloud image URL (or the image already in Prism Central).
  Prism Central downloads the images itself, so both image URLs must be
  reachable from Prism Central. The bootstrap VM downloads the bundle.
- On the controller: bash, [OpenTofu](https://opentofu.org) 1.8 or later
  (`tofu`), `ssh`, `curl` and `jq`. The bootstrap VM gets everything else from
  cloud-init.
- The bootstrap VM is amd64 (x86_64).

## Quick start

```bash
cp config.env.example config.env               # environment settings, no secrets
cp .env.secrets.example .env.secrets           # Prism Central password, license key
chmod 600 .env.secrets
$EDITOR config.env .env.secrets

scripts/run-all.sh                             # all stages, stops at the first failure
scripts/run-all.sh 05                          # resume from a stage
```

Stages 04-06 support a preview that only generates the manifest on the VM:
`DRY_RUN=1 scripts/05-workload-cluster.sh`.

Connect to the bootstrap VM with
`ssh -i bootstrap-node/nutanix_ssh_key nutanix@$(cat .state/bootstrap_ip)`.
The cluster kubeconfigs are on the VM in `~/nkp-automation/.state/kube/`;
copy them into `kubeconfigs/` (gitignored) if you want them locally.

To remove the bootstrap VM (and optionally the imported images):
`scripts/99-destroy.sh --yes [--with-images]`. It never deletes NKP clusters.

## Using it with an AI agent

Open the repository in your agent tool and ask, for example, "deploy NKP",
"what stage is the deployment at?" or "stage 05 failed, fix it".

- [AGENTS.md](AGENTS.md): rules that always apply. Which files are secret,
  which actions are read-only, mutating or destructive (destructive ones always
  need your approval), the observe, act, verify loop, and how to report.
- [skills/nkp-deploy/SKILL.md](skills/nkp-deploy/SKILL.md): the procedure.
  Read-only checks to find the current stage, a card for each stage, recovery
  playbooks for common failures, and when to stop and ask.

Most tools load `AGENTS.md` automatically, and `AGENTS.md` tells the agent to
read the skill. `skills/nkp-deploy/` follows the Agent Skills folder format,
so if your tool discovers skills from its own folder (for example
`.cursor/skills/`), you can also symlink or copy it there.

Agents must never see secret values. Keep `.env.secrets`, kubeconfigs, the SSH
key and the OpenTofu state out of the agent's context. If your tool supports
ignore files or permission rules, block those paths (see the read and bash
rules in [examples/opencode/opencode.json](examples/opencode/opencode.json) for an example).

### Examples

Tool-specific setups live in [examples/](examples/). They are optional, and
more are welcome.

- [examples/opencode/](examples/opencode/): a permission policy and a launcher
  for [OpenCode](https://opencode.ai) with any OpenAI-compatible model endpoint
  and optional NKP and Prism Central MCP servers. Experimental.

### Not implemented yet

- GitOps delivery (pull requests instead of direct apply for stages 04-06) is
  planned but not implemented.

## Choosing a controller

The controller starts every stage, runs the light ones (00, 01 and 99) and
holds their state; the heavy work happens on Prism Central and the bootstrap
VM. Any Linux or macOS environment
with the prerequisites works, for example a laptop, a jump host inside the
Nutanix network, a CI job, or a container with an agent tool inside. Whichever
you pick, check these points.

**Network.** The controller must reach Prism Central on port 9440
(`NUTANIX_ENDPOINT`) and the bootstrap VM on port 22 (it gets an address on
`NUTANIX_SUBNET_NAME`). With an agent, it must also reach the model endpoint
and any MCP servers. It does not need to reach the image or bundle URLs:
stage 00 only sends a quick request to the image URLs and warns if they do not
answer.

**State.** A deployment leaves state on the controller. Keep it for as long as
the bootstrap VM exists:

| Path | Why it matters |
| --- | --- |
| `bootstrap-node/terraform.tfstate*` | OpenTofu state of the bootstrap VM; also contains the SSH private key |
| `bootstrap-node/nutanix_ssh_key` | The only way into the bootstrap VM |
| `images/terraform.tfstate*` | Which images this repository imported (for `99-destroy.sh --with-images`) |
| `.state/` | VM address and stage logs |
| `kubeconfigs/` | Your local kubeconfig copies, if you made any |

If this state is lost, the scripts can no longer reach or remove the bootstrap
VM, and running stage 01 again would create a second VM (Prism Central allows
duplicate names). On a controller that does not keep its disk, such as a CI job
or a container started per task, put these paths on a persistent volume or copy
them to safe storage between runs. Use one controller per deployment: there is
no locking.

**Secrets.** Keep them in `.env.secrets` as a file with mode 600. Stages 02-07
copy it to the bootstrap VM, which needs the Prism Central password, so
environment variables alone only work for stages 00, 01 and 99. On automated
controllers, mount the file from your secret store (a CI secret file or a
Kubernetes Secret). Prefer a dedicated Prism Central account over `admin` where
your environment allows it.

**Long-running stages.** Stages 03 and 05 run for up to an hour inside one SSH
session. If the controller stops, sleeps or loses the connection, the stage on
the VM stops too. Re-running it is safe; for stage 03 a leftover bootstrap
cluster may have to be removed first (see the recovery playbooks in
[skills/nkp-deploy/SKILL.md](skills/nkp-deploy/SKILL.md)). Avoid controllers
with short job or idle timeouts for these stages.

**Agent access.** An agent on the controller can run any command the
controller can. `AGENTS.md` splits actions into read-only, mutating and
destructive; make your tool's permission settings enforce the same split.
Running the agent in a container or sandbox that can reach only Prism Central,
the bootstrap VM subnet and the model endpoint limits what a mistake can
affect.

## Repository layout

| Path | Contents |
| --- | --- |
| `scripts/` | Stage scripts; `lib.sh` holds the shared helpers |
| `images/` | OpenTofu module that imports the node images into Prism Central |
| `bootstrap-node/` | OpenTofu module and cloud-init for the bootstrap VM |
| [`docs/`](docs/) | Manual runbooks in deployment order, from the [bootstrap node](docs/00-bootstrap-node.md) to the [project](docs/04-project.md) |
| [`skills/`](skills/) | Agent Skills; today `nkp-deploy` with the deployment procedure (`SKILL.md`) |
| [`examples/`](examples/) | Optional, tool-specific setups, such as OpenCode |
| `.github/` | Contributing guide, security policy, pull request template, CI |
| `config.env.example`, `.env.secrets.example` | Templates for your settings and secrets |
| `.state/`, `kubeconfigs/` | Local runtime state and kubeconfig copies (gitignored) |

## Security

The bootstrap VM's SSH host key is not pinned, because the VM is short-lived
and recreated often. Use these scripts on networks you trust. See
[SECURITY.md](.github/SECURITY.md) to report a vulnerability.

## Contributing

See [CONTRIBUTING.md](.github/CONTRIBUTING.md).

## License

[Apache License 2.0](LICENSE).
