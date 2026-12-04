# NATS Kubernetes Deployment

Standard deployment manifests and Helm values for running a 3-node **NATS JetStream** cluster on Kubernetes with static `nats.conf` **Username/Password authentication and authorization**, Kubernetes Secret password injection, and declarative JetStream management via **NACK** (`Account`, `Stream`, `Consumer` CRDs).

- Target audience: **SRE and Platform Teams** deploying to Managed Kubernetes clusters (EKS, GKE, AKS, OpenShift).

---

## Repository Structure

```text
.
|-- README.md
`-- deploy/
    `-- k8s/
        |-- nats/
        |   |-- nats-values.yaml              # 3-node NATS JetStream + static nats.conf accounts
        |   `-- nats-lb-values.yaml           # Optional L4 LoadBalancer overlay (TCP 4222)
        |-- nack/
        |   |-- nack-values.yaml              # NACK controller (-crd-connect, --control-loop)
        |   |-- nack-account.yaml             # Account CRD referencing orders-client-auth Secret
        |   |-- 02-user-secret.yaml.example   # Example Secret manifests (nats-auth-secret, orders-client-auth)
        |   |-- 03-stream.yaml                # ORDERS JetStream stream (replicas: 3)
        |   `-- 04-consumer.yaml              # order-processor durable pull consumer
        `-- nats-surveyor/
            |-- nats-surveyor-values.yaml     # NATS Surveyor Prometheus exporter ($SYS metrics)
            `-- nats-surveyor-ingress.yaml    # Optional L7 v1 Ingress (HTTP 7777 /metrics)
```

---

## Prerequisites

- Target Kubernetes cluster with **at least 3 worker nodes** (4 vCPU, 16 GB RAM, and separate `200Gi` PV capacity per node; required by `podAntiAffinity` in `deploy/k8s/nats/nats-values.yaml` for 1 NATS pod per node).
- `kubectl` configured for the target cluster context.
- `helm` (v3+).
- `nats` CLI (for post-deploy verification; tested with `0.5.1`).

### Platform Pre-Flight Checks

Review these two environment-specific settings in [deploy/k8s/nats/nats-values.yaml](deploy/k8s/nats/nats-values.yaml) before deploying:

1. **StorageClass (`config.jetstream.fileStore.pvc.storageClassName`)**: Left empty (`""`) by default so Managed Kubernetes uses the cluster default StorageClass, or pass `--set config.jetstream.fileStore.pvc.storageClassName=gp3` (EKS) / `premium-rwo` (GKE).
2. **Service Type (`service.merge.spec`)**: Defaults to `ClusterIP` for in-cluster access. Layer [deploy/k8s/nats/nats-lb-values.yaml](deploy/k8s/nats/nats-lb-values.yaml) when exposing client `TCP:4222` externally via an internal cloud `LoadBalancer`.

---

## 1. Create Namespace & Auth Secrets

`deploy/k8s/nats/nats-values.yaml` keeps passwords out of Helm values and the rendered `nats-config` ConfigMap. NATS broker pods inject passwords via `container.env` (`secretKeyRef` to `nats-auth-secret`), and NACK reads `orders-client-auth` via `nack-account.yaml`.

Create the `nats` namespace and both Secrets (in shared/production clusters, provision these via External Secrets Operator, Vault, or Sealed Secrets):

```bash
kubectl create namespace nats

export NATS_SYS_PASSWORD="<set-strong-sys-password>"
export NATS_ORDERS_PASSWORD="<set-strong-orders-password>"

kubectl create secret generic nats-auth-secret \
  -n nats \
  --from-literal=sys-password="${NATS_SYS_PASSWORD}" \
  --from-literal=orders-password="${NATS_ORDERS_PASSWORD}"

kubectl create secret generic orders-client-auth \
  -n nats \
  --from-literal=user="orders-client" \
  --from-literal=password="${NATS_ORDERS_PASSWORD}"
```

Alternatively, copy `deploy/k8s/nack/02-user-secret.yaml.example` to `deploy/k8s/nack/02-user-secret.yaml` (gitignored), replace the placeholder passwords, and apply it with `kubectl apply -n nats -f deploy/k8s/nack/02-user-secret.yaml`.

---

## 2. Deploy the 3-Node NATS Cluster

Add the official NATS Helm repository and install the cluster (to expose client `TCP:4222` externally via an internal cloud LoadBalancer, also pass `-f deploy/k8s/nats/nats-lb-values.yaml`; override `storageClassName` if not using the cluster default):

```bash
helm repo add nats https://nats-io.github.io/k8s/helm/charts/
helm repo update

helm upgrade --install nats nats/nats \
  -n nats \
  --version 2.15.3 \
  -f deploy/k8s/nats/nats-values.yaml \
  --wait
```

Verify that all 3 NATS pods are running on distinct worker nodes and JetStream PVCs are bound:

```bash
kubectl get pods -n nats -o wide
kubectl get pvc -n nats
```

Static `nats.conf` configuration summary:
- `system_account: $SYS` with user `platform-admin` (cluster telemetry and `$SYS` queries).
- `accounts.ECOMMERCE` with bounded JetStream quotas (`max_file: << 180GB >>` cluster-wide = `60GB` per node at `R=3` inside `140Gi` `fileStore.maxSize`, `max_streams: 10`, `max_consumers: 50`) and user `orders-client`, scoped to `orders.>`, `$JS.API.>`, `$JS.ACK.>`, and `_INBOX.>`.

---

## 3. Deploy NACK & Sample JetStream CRDs

Install the NACK JetStream controller (`-crd-connect`, `--control-loop`, namespace-scoped `Role`/`RoleBinding`):

```bash
helm upgrade --install nack nats/nack \
  -n nats \
  --version 0.36.0 \
  -f deploy/k8s/nack/nack-values.yaml \
  --wait
```

Apply the `Account` CRD first, wait for `Ready=True`, then apply the `Stream` and `Consumer` sample CRDs:

```bash
kubectl apply -n nats -f deploy/k8s/nack/nack-account.yaml
kubectl wait --for=condition=Ready account/ecommerce-account -n nats --timeout=60s

kubectl apply -n nats -f deploy/k8s/nack/03-stream.yaml
kubectl apply -n nats -f deploy/k8s/nack/04-consumer.yaml
```

Verify CRD reconciliation:

```bash
kubectl get accounts,streams,consumers -n nats
```

---

## 4. Deploy NATS Surveyor (Optional Observability)

Install `nats/surveyor` to export cluster, account, Raft, and JetStream Prometheus metrics on port `7777` (`/metrics`). It reuses `platform-admin` and `nats-auth-secret` (`sys-password`) configured in Section 1:

```bash
helm upgrade --install nats-surveyor nats/surveyor \
  -n nats \
  --version 0.20.12 \
  -f deploy/k8s/nats-surveyor/nats-surveyor-values.yaml \
  --wait
```

> Enable `serviceMonitor.enabled: true` only on clusters with Prometheus Operator (`ServiceMonitor` CRD) installed. For external `HTTP:7777` `/metrics` scraping on Kubernetes `1.22+`, keep `ingress.enabled` disabled in `nats-surveyor-values.yaml` (chart `0.20.12` renders deprecated `v1beta1`) and apply [deploy/k8s/nats-surveyor/nats-surveyor-ingress.yaml](deploy/k8s/nats-surveyor/nats-surveyor-ingress.yaml) after filling in your Ingress controller class/annotations (`kubectl apply -f deploy/k8s/nats-surveyor/nats-surveyor-ingress.yaml`).

---

## 5. Verify Cluster, Auth & Failover

### 5.1 Connect to the NATS Service

From an operator workstation, port-forward the `nats-svc` Service (`ClusterIP`):

```bash
kubectl port-forward -n nats svc/nats-svc 4222:4222
```

In a second terminal, save CLI contexts for `$SYS` admin and `ECOMMERCE` client verification:

```bash
nats context save nats-admin \
  --server="nats://127.0.0.1:4222" \
  --user="platform-admin" \
  --password="${NATS_SYS_PASSWORD}"

nats context save nats-orders \
  --server="nats://127.0.0.1:4222" \
  --user="orders-client" \
  --password="${NATS_ORDERS_PASSWORD}"
```

### 5.2 Cluster & JetStream Checks

```bash
# Confirm 3-node cluster topology via $SYS account
nats --context nats-admin server ls

# Check HTTP monitor endpoint (in another terminal: kubectl port-forward -n nats pod/nats-0 8222:8222)
curl -s http://127.0.0.1:8222/varz | head -n 20

# Confirm ORDERS stream (replicas: 3) and order-processor consumer
nats --context nats-orders stream info ORDERS
nats --context nats-orders consumer info ORDERS order-processor
```

### 5.3 AuthN / AuthZ Checks

```bash
# 1. Allowed subject: publish and consume an order event
nats --context nats-orders pub orders.created '{"orderId":"ord-100","amount":49}'
nats --context nats-orders consumer next ORDERS order-processor --count 1

# 2. Denied subject: must fail with Permissions Violation
nats --context nats-orders pub finance.audit "blocked"

# 3. Unauthenticated publish: must fail with Authorization Violation
nats --server nats://127.0.0.1:4222 pub orders.created "blocked"
```

### 5.4 Pod Failover Check (R3 Quorum)

Delete one NATS broker pod while verifying that the 3-replica Raft stream stays available across the remaining 2 brokers:

```bash
kubectl delete pod -n nats nats-0
kubectl wait --for=condition=Ready pod/nats-0 -n nats --timeout=120s
nats --context nats-orders stream info ORDERS
```

### 5.5 Surveyor Metrics Check (If Installed)

```bash
kubectl port-forward -n nats svc/nats-surveyor 7777:7777
curl -s http://localhost:7777/metrics | grep -E "nats_(varz|jetstream|raftz|account)" | head -n 30
```

---

## 6. Teardown

Delete the JetStream CRDs, uninstall the Helm releases, and remove the namespace/PVCs if decommissioning completely:

```bash
kubectl delete -n nats -f deploy/k8s/nack/04-consumer.yaml \
  -f deploy/k8s/nack/03-stream.yaml \
  -f deploy/k8s/nack/nack-account.yaml

helm uninstall nats-surveyor -n nats
helm uninstall nack -n nats
helm uninstall nats -n nats
kubectl delete pvc,secret -n nats --all
kubectl delete namespace nats

nats context rm nats-admin -f
nats context rm nats-orders -f
```
