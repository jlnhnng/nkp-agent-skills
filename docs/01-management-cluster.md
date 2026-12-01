# Create a management cluster

> [!TIP]
> **Automated**
>
> `scripts/02-prepare-host.sh` (CLI install, bundle download) and
> `scripts/03-mgmt-cluster.sh` (cluster creation) run these steps from
> `config.env`. The commands below are the manual reference.

## Install the NKP CLI

```bash
wget -c --show-progress -O nkp-bundle_v2.19.0_linux_amd64.tar.gz --content-disposition --trust-server-names ''
tar -xzvf nkp-bundle_v2.19.0_linux_amd64.tar.gz
sudo install -m 0755 ./nkp-v2.19.0/cli/nkp /usr/local/bin/nkp
nkp version
```

## Load the bootstrap image:

```bash
docker load --input nkp-v2.19.0/konvoy-bootstrap-image-v2.19.0.tar
```

## Configure the environment

```bash
export MGMT_CLUSTER_NAME=nkp-mgmt-cluster
export MANAGEMENT_KUBECONFIG="${MGMT_CLUSTER_NAME}.conf"

export NUTANIX_USER=admin
export NUTANIX_ENDPOINT=10.0.0.10
export NUTANIX_PORT=9440
export NUTANIX_PRISM_ELEMENT_CLUSTER_NAME=PE-CLUSTER
export NUTANIX_SUBNET_NAME=primary-subnet
export NUTANIX_STORAGE_CONTAINER_NAME=nkp
export NUTANIX_MACHINE_TEMPLATE_IMAGE_NAME=nkp-ubuntu-24.04-release-cis-1.36.2-20261014170313.qcow2

export CONTROL_PLANE_ENDPOINT_IP=10.0.0.15
export LB_IP_RANGE=10.0.0.16-10.0.0.18
export REGISTRY_MIRROR_URL=registry.example.com/docker.io
export NUTANIX_PASSWORD='<prism-central-password>'
```

## Create the management cluster

```bash
nkp create cluster nutanix -c "${MGMT_CLUSTER_NAME}" \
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
  --self-managed

export KUBECONFIG="${MGMT_CLUSTER_NAME}.conf"
```

## Monitor provisioning

```bash
kubectl --kubeconfig "$MGMT_CLUSTER_NAME-bootstrap.conf" get clusters,machines -A
kubectl --kubeconfig "$MGMT_CLUSTER_NAME-bootstrap.conf" get nutanixmachines -A
```

## Verify the management cluster

```bash
kubectl get nodes
nkp get dashboard
```
