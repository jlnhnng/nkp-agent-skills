---
name: nkp-deploy
description: Deploy, check, resume or recover NKP 2.19 on Nutanix AHV with the stage scripts in this repository. Use when asked to install NKP, create the bootstrap VM, management cluster, workspace, workload cluster or project, check deployment status, continue a deployment, or fix a failed stage.
---

# NKP deployment procedure

Follow the rules in [AGENTS.md](../../AGENTS.md) at all times. Run every command from
the repository root on the controller.

## 0. Setup

Shortcut for the read-only checks on the bootstrap VM:

```bash
vm() { ssh -i bootstrap-node/nutanix_ssh_key -o BatchMode=yes -o StrictHostKeyChecking=no \
  -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=10 \
  "nutanix@$(cat .state/bootstrap_ip)" "$@"; }
K='kubectl --kubeconfig ~/nkp-automation/.state/kube/mgmt.conf'
```

Names come from `config.env`, which holds no secrets. The workload cluster is
always named `nkp-<WORKSPACE_NAMESPACE>-cluster`.

Run long stages (00, 02, 03, 05) in the background and poll the output:

```bash
scripts/05-workload-cluster.sh > .state/logs/05-workload-cluster.console.log 2>&1 &
tail -n 5 .state/logs/05-workload-cluster.console.log
```

The stage is finished when the last line starts with `OK:` or `FAIL:`. If your
tool has its own background execution, use that instead of `&`, but still keep
the output in `.state/logs/`.

## 1. Find the current stage

Run the checks in order. The first check that fails tells you the next stage.
Every check is read-only. Replace `<...>` with the values from `config.env`;
`<ns>` is `WORKSPACE_NAMESPACE`.

1. **Configuration.** `config.env` and `.env.secrets` exist, and the key names in `.env.secrets` include `NUTANIX_PASSWORD`. If not, copy the `.example` files and ask the user for the values.

   ```bash
   grep -oE '^[A-Z_]+=' .env.secrets
   ```

2. **URLs.** `UBUNTU_IMAGE_URL`, `NKP_NODE_IMAGE_URL` and `NKP_BUNDLE_URL` are set in `config.env`. If not, ask the user. An image URL may stay empty only if that image already exists in Prism Central (check 3).

3. **Images.** Both image names print an ID. An empty ID means the image is missing: next is stage 00.

   ```bash
   bash -c 'source scripts/lib.sh; load_config
     for n in "$UBUNTU_IMAGE_NAME" "$NKP_NODE_IMAGE_NAME"; do
       echo "$n: $(pc_image_ext_id "$n" || echo query-failed)"
     done'
   ```

4. **Bootstrap VM.** `.state/bootstrap_ip` exists and `vm true` succeeds. If not: stage 01.

5. **Bootstrap host.** `nkp` reports `NKP_VERSION` and the bootstrap image is loaded. If not: stage 02.

   ```bash
   vm 'nkp version; docker image ls --format "{{.Repository}}:{{.Tag}}" | grep konvoy-bootstrap'
   ```

6. **Management cluster.** All nodes are `Ready`. If not: stage 03 (see playbook 3.1 if a bootstrap cluster is left over).

   ```bash
   vm "$K get nodes"
   ```

7. **License** (only if `NKP_LICENSE_KEY` is listed in `.env.secrets`). The output is a level above `Starter` followed by `/true`. If not: stage 03a.

   ```bash
   vm "$K get license.kommander.mesosphere.io nutanix-license -n kommander -o jsonpath='{.status.dkpLevel}/{.status.valid}'"
   ```

8. **Workspace.** The workspace exists and its `WORKSPACE NAMESPACE` column equals `<ns>`. If it is missing: stage 04. If the namespace differs: playbook 3.5.

   ```bash
   vm "$K get workspace <WORKSPACE_NAME>"
   ```

9. **Workload cluster.** The cluster is `Available`. If not: stage 05.

   ```bash
   vm "$K wait --for=condition=Available cluster/nkp-<ns>-cluster -n <ns> --timeout=5s"
   ```

10. **Project.** The project exists. If not: stage 06.

    ```bash
    vm "$K get project <PROJECT_NAME> -n <ns>"
    ```

11. **Cleanup** (optional). No bundle tarball is left. If one is: stage 07.

    ```bash
    vm 'ls ~/nkp-bundle/*.tar.gz ~/nkp-bundle_*.tar.gz 2>/dev/null'
    ```

If all checks pass, the deployment is complete. Report that and stop.

## 2. Stages

Every stage is idempotent: re-running it after success changes nothing.

### 00 Import images (controller, long)

- Needs: checks 1-2. Prism Central must be able to reach the image URLs itself.
- Run: `scripts/00-import-images.sh` in the background. It can take a long time for large images.
- Success: `OK: Images are available in Prism Central` (or `OK: No images to import`).
- Common failures: `Cannot query the Prism Central image API` means a wrong endpoint, credentials or network. `... is missing in Prism Central and ..._URL is empty` means ask the user for the URL. A timeout waiting for the image usually means Prism Central cannot download the URL; with a self-signed certificate on the URL, the user may set `IMAGE_URL_ALLOW_INSECURE=true`.

### 01 Bootstrap VM (controller, about 10 min)

- Needs: the Ubuntu image exists.
- Run: `scripts/01-bootstrap-vm.sh`.
- Success: `OK: Bootstrap VM ready: ...`; `.state/bootstrap_ip` is written.
- Common failures: no IPv4 address within 10 minutes (check `NUTANIX_SUBNET_NAME` has DHCP or IPAM); cloud-init error (read `/var/log/cloud-init-output.log` on the VM); a `WARN` about the root filesystem size (run the printed `growpart` and `resize2fs` commands after asking).

### 02 Prepare host (VM, long)

- Needs: stage 01; `NKP_BUNDLE_URL` reachable from the VM.
- Run: `scripts/02-prepare-host.sh` in the background.
- Success: `OK: Bootstrap host prepared: ...`.
- Common failures: `Bundle download failed` (URL or VM network); `Expected .../cli/nkp after extraction` (`NKP_VERSION` does not match the bundle); disk full (`vm 'df -h /'`, see playbook 3.4).

### 03 Management cluster (VM, 20-40 min)

- Needs: stage 02; `CONTROL_PLANE_ENDPOINT_IP` and `LB_IP_RANGE` are free addresses on the subnet.
- Run: `scripts/03-mgmt-cluster.sh` in the background.
- Success: `OK: Management cluster ... is ready`. Dashboard credentials are written to `~/nkp-automation/.state/dashboard.txt` on the VM. Tell the user where they are; never print them.
- Common failures: `nkp create cluster failed`, see playbook 3.1. Progress while it runs: `vm 'kubectl --kubeconfig ~/nkp-automation/.state/work/<MGMT_CLUSTER_NAME>-bootstrap.conf get clusters,machines,nutanixmachines -A'`.

### 03a License (VM, minutes)

- Needs: stage 03. Skips with a `WARN` if `NKP_LICENSE_KEY` is empty.
- Run: `scripts/03a-license.sh`.
- Success: `OK: License applied (level/valid: ...)` or `OK: License already applied`.
- Required before stage 05 when the node image needs Pro or Ultimate (for example the CIS image).

### 04 Workspace (VM, minutes)

- Needs: stage 03.
- Preview: `DRY_RUN=1 scripts/04-workspace.sh` writes the manifest to `~/nkp-automation/.state/work/` on the VM.
- Run: `scripts/04-workspace.sh`.
- Success: `OK: Workspace ... (namespace ...) is ready`. Then run check 8, because the script only checks the workspace name.

### 05 Workload cluster (VM, up to 60 min)

- Needs: stage 04, and stage 03a if the image needs a license. `WORKLOAD_CONTROL_PLANE_ENDPOINT_IP` and `WORKLOAD_LB_IP_RANGE` must be free and must not overlap the management cluster addresses.
- Preview: `DRY_RUN=1 scripts/05-workload-cluster.sh`, then summarise the manifest (cluster name, namespace, label, IPs, sizing) for the user.
- Run: `scripts/05-workload-cluster.sh` in the background.
- Success: `OK: Workload cluster ... is ready (kubeconfig: ...)`.
- Common failures: timeouts, see playbook 3.2.

### 06 Project (VM, minutes)

- Needs: stage 05 (the project is placed on clusters labelled `CLUSTER_LABEL=CLUSTER_LABEL_VALUE`).
- Preview: `DRY_RUN=1 scripts/06-project.sh`.
- Run: `scripts/06-project.sh`.
- Success: `OK: Project ... is placed on clusters labelled ...`.

### 07 Cleanup (VM, minutes, optional)

- Needs: a healthy management cluster (the script refuses otherwise).
- Run: `scripts/07-cleanup.sh`. Only add `--extracted` if the user asked for it: it removes the extracted bundle, which is needed again for air-gapped installs, upgrades or reloading the bootstrap image.
- Success: `OK: Cleanup done: ...` or `OK: Nothing to clean up`.

### Kubeconfig copies for the user

If the user wants local kubeconfigs, copy them without printing them:

```bash
scp -i bootstrap-node/nutanix_ssh_key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
  "nutanix@$(cat .state/bootstrap_ip):nkp-automation/.state/kube/*.conf" kubeconfigs/
chmod 600 kubeconfigs/*
```

## 3. Recovery playbooks

### 3.1 Stage 03 failed part way

1. Inspect the bootstrap cluster with the command printed in the `FAIL:` line and report what you see (machines stuck in provisioning, image or subnet errors, IP conflicts).
2. Fix the cause (usually `config.env` values or Prism Central resources).
3. A leftover bootstrap cluster blocks a retry. Ask the user before running `vm 'nkp delete bootstrap'`; it is destructive.
4. Re-run stage 03.

### 3.2 Stage 05 timed out

1. `vm "$K get nkpcluster,cluster,machines,nutanixmachines -n <ns> -o wide"` and `vm "$K describe cluster nkp-<ns>-cluster -n <ns>"`.
2. Look for VMs that never got an IP, image or license errors, or a control plane endpoint IP already in use.
3. If machines are still progressing, re-run stage 05: it does not create a second cluster, it waits again.

### 3.3 SSH connection dropped during a VM stage

The script on the VM stops with the connection. Run the checks in section 1,
then re-run the stage. For stage 03, use playbook 3.1 if a bootstrap cluster is
left over.

### 3.4 Disk space on the bootstrap VM

Check `vm 'df -h /'`. After stage 03 succeeds, stage 07 frees the bundle
tarball. Before that, ask the user before deleting anything.

### 3.5 Workspace namespace drift

`scripts/04-workspace.sh` treats an existing workspace name as success, even if
that workspace uses another namespace. If check 8 shows a different
`WORKSPACE NAMESPACE`, stop and report both values. Let the user choose:

- change `WORKSPACE_NAMESPACE` in `config.env` to match the existing workspace, or
- delete the workspace (destructive, only with approval) and re-run stage 04.

Also report other workspaces from `vm "$K get workspaces"` that look like
leftovers of earlier attempts. Never delete them on your own.

## 4. Change requests

Existing clusters are never changed by re-running a stage: the scripts skip
anything that already exists. For a new workspace, cluster or project:

1. Edit `config.env` (show the user which keys you change).
2. Run the stage with `DRY_RUN=1` and summarise the generated manifest.
3. Apply only after the user confirms.

Resizing or relabelling an existing cluster is outside these scripts. Explain
that and ask the user how to proceed.

## 5. Stop and ask the user when

- a required URL or setting is missing;
- the same `FAIL:` line appears twice after a fix;
- the next step is destructive (see the action classes in [AGENTS.md](../../AGENTS.md));
- a fix would mean editing a script;
- completing the task would require showing a secret.
