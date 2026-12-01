# Create a workspace

> [!TIP]
> **Automated**
>
> `scripts/04-workspace.sh` runs these steps from `config.env`. The commands
> below are the manual reference.

## Configure the workspace

```bash
export WORKSPACE_DISPLAYNAME=dev-ws
export WORKSPACE_NAMESPACE=dev
export WORKSPACE_NAME=dev-ws
```

## Create the workspace

```bash
nkp create workspace "${WORKSPACE_DISPLAYNAME}" --namespace "${WORKSPACE_NAMESPACE}" --dry-run -o yaml > "${WORKSPACE_NAME}-workspace.yaml"
kubectl apply -f "${WORKSPACE_NAME}"-workspace.yaml
```

## Verify the workspace

```bash
kubectl get workspace "${WORKSPACE_NAME}"
kubectl get namespace "${WORKSPACE_NAMESPACE}"
```
