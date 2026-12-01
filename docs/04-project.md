# Create a project

> [!TIP]
> **Automated**
>
> `scripts/06-project.sh` runs these steps from `config.env`. The commands
> below are the manual reference.

## Configure the project

```bash
export PROJECT_NAME=demo-project
```

## Create the project

```bash
nkp create project "${PROJECT_NAME}" --workspace "${WORKSPACE_NAME}" --dry-run -o yaml > "${PROJECT_NAME}.yaml"

sed -i '/spec:/a\
  placement:\
    clusterSelector:\
      matchLabels:\
        environment: dev' "${PROJECT_NAME}.yaml"

kubectl apply -f "${PROJECT_NAME}.yaml"
```

## Verify the project

```bash
kubectl get project "${PROJECT_NAME}" -n "${WORKSPACE_NAMESPACE}"
kubectl get cluster "${WORKLOAD_CLUSTER_NAME}" -n "${WORKSPACE_NAMESPACE}" --show-labels
```
