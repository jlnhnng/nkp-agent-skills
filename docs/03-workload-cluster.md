# Create a workload cluster

> [!TIP]
> **Automated**
>
> `scripts/05-workload-cluster.sh` runs these steps from `config.env`
> (`DRY_RUN=1` stops after generating the manifest). The commands below are
> the manual reference.

## Configure the environment

```bash
export WORKLOAD_CLUSTER_NAME="nkp-${WORKSPACE_NAMESPACE}-cluster"
export CONTROL_PLANE_ENDPOINT_IP=10.0.0.20
export LB_IP_RANGE=10.0.0.21-10.0.0.23
export CLUSTER_LABEL=environment
export CLUSTER_LABEL_VALUE=dev
```

## Create the cluster

```bash
nkp create cluster nutanix -c "${WORKLOAD_CLUSTER_NAME}" \
  --namespace "${WORKSPACE_NAMESPACE}" \
  --endpoint "https://${NUTANIX_ENDPOINT}:${NUTANIX_PORT}" \
  --insecure \
  --control-plane-endpoint-ip "${CONTROL_PLANE_ENDPOINT_IP}" \
  --kubernetes-service-load-balancer-ip-range "${LB_IP_RANGE}" \
  --control-plane-vm-image "${NUTANIX_MACHINE_TEMPLATE_IMAGE_NAME}" \
  --control-plane-prism-element-cluster "${NUTANIX_PRISM_ELEMENT_CLUSTER_NAME}" \
  --control-plane-subnets "${NUTANIX_SUBNET_NAME}" \
  --worker-vm-image "${NUTANIX_MACHINE_TEMPLATE_IMAGE_NAME}" \
  --worker-prism-element-cluster "${NUTANIX_PRISM_ELEMENT_CLUSTER_NAME}" \
  --worker-subnets "${NUTANIX_SUBNET_NAME}" \
  --csi-storage-container "${NUTANIX_STORAGE_CONTAINER_NAME}" \
  --registry-mirror-url "https://${REGISTRY_MIRROR_URL}" \
  --skip-preflight-checks=Registry \
  --control-plane-replicas 1 \
  --control-plane-vcpus 4 \
  --control-plane-memory 16 \
  --worker-replicas 4 \
  --worker-vcpus 8 \
  --worker-memory 32 \
  --dry-run \
  -o yaml | \
  yq 'select(.kind == "NKPCluster").metadata.labels["'${CLUSTER_LABEL}'"] = "'${CLUSTER_LABEL_VALUE}'"' > "${WORKLOAD_CLUSTER_NAME}.yaml"

# Verify the yaml

kubectl apply -f "${WORKLOAD_CLUSTER_NAME}.yaml"
```

## Verify the cluster

```bash
kubectl get nkpcluster,nutanixmachines -n "${WORKSPACE_NAMESPACE}" -o wide
kubectl --kubeconfig "${WORKLOAD_CLUSTER_NAME}.conf" get nodes
```