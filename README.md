# NATS Kubernetes Deployment

Standard deployment manifests and Helm values for running a 3-node **NATS JetStream** cluster on Kubernetes with static `nats.conf` **3-tier Role-Based AuthN/AuthZ** (`System Operator`, `Platform User`, and `Application User`), Kubernetes Secret password injection, and declarative JetStream management via **NACK** (`Account`, `Stream`, `Consumer` CRDs).

- Target audience: **SRE and Platform Teams** deploying to Managed Kubernetes clusters (EKS, GKE, AKS, OpenShift).

---

## Repository Structure

```text
.
|-- README.md
`-- deploy/
    `-- k8s/
        |-- nats/
        |   |-- nats-values.yaml                  # 3-node NATS JetStream + static nats.conf accounts
        |   `-- nats-lb-values.yaml               # Optional L4 LoadBalancer overlay (TCP 4222)
        |-- nack/
        |   |-- nack-values.yaml                  # NACK controller (-crd-connect, --control-loop)
        |   `-- defaults/                         # Default reference & initial smoke-test resources
        |       |-- 01-account.yaml               # Default Account CRD (DEFAULT -> default-platform-auth)
        |       |-- 02-user-secret.yaml.example   # Example Secret manifests (3-tier auth secrets)
        |       |-- 03-stream.yaml                # DEFAULT_STREAM JetStream stream (replicas: 3)
        |       `-- 04-consumer.yaml              # default-consumer durable pull consumer
        `-- nats-surveyor/
            |-- nats-surveyor-values.yaml         # NATS Surveyor Prometheus exporter ($SYS metrics)
            `-- nats-surveyor-ingress.yaml        # Optional L7 v1 Ingress (HTTP 7777 /metrics)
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

`deploy/k8s/nats/nats-values.yaml` keeps passwords out of Helm values and the rendered `nats-config` ConfigMap. NATS broker pods inject passwords via `container.env` (`secretKeyRef` to `nats-auth-secret`), and NACK reads `default-platform-auth` via `deploy/k8s/nack/defaults/01-account.yaml`.

Create the `nats` namespace and auth Secrets (in shared/production clusters, provision these via External Secrets Operator, Vault, or Sealed Secrets):

```bash
kubectl create namespace nats

export NATS_SYS_PASSWORD="<set-strong-sys-password>"
export NATS_DEFAULT_PLATFORM_PASSWORD="<set-strong-platform-password>"
export NATS_DEFAULT_APP_PASSWORD="<set-strong-app-password>"

kubectl create secret generic nats-auth-secret \
  -n nats \
  --from-literal=sys-password="${NATS_SYS_PASSWORD}" \
  --from-literal=platform-password="${NATS_DEFAULT_PLATFORM_PASSWORD}" \
  --from-literal=app-password="${NATS_DEFAULT_APP_PASSWORD}"

kubectl create secret generic default-platform-auth \
  -n nats \
  --from-literal=user="default-platform-user" \
  --from-literal=password="${NATS_DEFAULT_PLATFORM_PASSWORD}"

kubectl create secret generic default-app-auth \
  -n nats \
  --from-literal=user="default-app-user" \
  --from-literal=password="${NATS_DEFAULT_APP_PASSWORD}"
```

Alternatively, copy `deploy/k8s/nack/defaults/02-user-secret.yaml.example` to `deploy/k8s/nack/defaults/02-user-secret.yaml` (gitignored), replace the placeholder passwords, and apply it with `kubectl apply -n nats -f deploy/k8s/nack/defaults/02-user-secret.yaml`.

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
- `system_account: $SYS` with System Operator user `sys-user` (cluster telemetry and `$SYS` queries).
- `accounts.DEFAULT` with bounded JetStream quotas (`max_file: << 180GB >>` cluster-wide = `60GB` per node at `R=3` inside `140Gi` `fileStore.maxSize`, `max_streams: 10`, `max_consumers: 50`) and two scoped roles:
  - `default-platform-user`: JetStream admin control plane (`$JS.API.STREAM.>`, `$JS.API.CONSUMER.>`, `$JS.API.ACCOUNT.>`, `$JS.API.INFO`), explicitly denying `$JS.API.ACCOUNT.PURGE`, `$JS.API.STREAM.MSG.DELETE.>`, `$JS.API.META.>`, `$JS.API.SERVER.>`, and `$SYS.>`.
  - `default-app-user`: Least-privilege data plane scoped to `default.>`, `DEFAULT_STREAM` / `default-consumer` pull/ACK subjects, and `_INBOX.>`, denying all stream/consumer/account admin mutations and `$SYS.>`.

---

## 3. Deploy NACK & Default Reference CRDs

Install the NACK JetStream controller (`-crd-connect`, `--control-loop`, namespace-scoped `Role`/`RoleBinding`):

```bash
helm upgrade --install nack nats/nack \
  -n nats \
  --version 0.36.0 \
  -f deploy/k8s/nack/nack-values.yaml \
  --wait
```

For initial smoke testing (or as a template when onboarding new tenants), apply the `Account` CRD first, wait for `Ready=True`, then apply the default `Stream` and `Consumer` CRDs:

```bash
kubectl apply -n nats -f deploy/k8s/nack/defaults/01-account.yaml
kubectl wait --for=condition=Ready account/default-account -n nats --timeout=60s

kubectl apply -n nats -f deploy/k8s/nack/defaults/03-stream.yaml
kubectl apply -n nats -f deploy/k8s/nack/defaults/04-consumer.yaml
```

Verify CRD reconciliation:

```bash
kubectl get accounts,streams,consumers -n nats
```

---

## 4. Deploy NATS Surveyor (Optional Observability)

Install `nats/surveyor` to export cluster, account, Raft, and JetStream Prometheus metrics on port `7777` (`/metrics`). It reuses `sys-user` and `nats-auth-secret` (`sys-password`) configured in Section 1:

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

In a second terminal, save CLI contexts for `$SYS` System Operator, Platform User, and Application User verification:

```bash
nats context save nats-sys-user-ctx \
  --server="nats://127.0.0.1:4222" \
  --user="sys-user" \
  --password="${NATS_SYS_PASSWORD}"

nats context save nats-default-platform-user-ctx \
  --server="nats://127.0.0.1:4222" \
  --user="default-platform-user" \
  --password="${NATS_DEFAULT_PLATFORM_PASSWORD}"

nats context save nats-default-app-user-ctx \
  --server="nats://127.0.0.1:4222" \
  --user="default-app-user" \
  --password="${NATS_DEFAULT_APP_PASSWORD}"
```

### 5.2 Cluster & JetStream Checks

```bash
# Confirm 3-node cluster topology via $SYS account
nats --context nats-sys-user-ctx server ls

# Check HTTP monitor endpoint (in another terminal: kubectl port-forward -n nats pod/nats-0 8222:8222)
curl -s http://127.0.0.1:8222/varz | head -n 20

# Confirm DEFAULT_STREAM (replicas: 3) and default-consumer via Platform User
nats --context nats-default-platform-user-ctx stream info DEFAULT_STREAM
nats --context nats-default-platform-user-ctx consumer info DEFAULT_STREAM default-consumer
```

### 5.3 AuthN / AuthZ Checks (3-Tier SBAC)

```bash
# 1. Application User allowed data plane: publish and pull from default-consumer
nats --context nats-default-app-user-ctx pub default.events '{"eventId":"evt-100","status":"ok"}'
nats --context nats-default-app-user-ctx consumer next DEFAULT_STREAM default-consumer --count 1

# 2. Application User denied admin/foreign subjects: must fail with Permissions Violation
nats --context nats-default-app-user-ctx stream ls
nats --context nats-default-app-user-ctx pub audit.restricted "blocked"

# 3. Platform User denied $SYS / cluster-meta subjects: must fail with Permissions Violation
nats --context nats-default-platform-user-ctx req '$SYS.REQ.SERVER.PING' ""

# 4. Unauthenticated publish: must fail with Authorization Violation
nats --server nats://127.0.0.1:4222 pub default.events "blocked"
```

### 5.4 Pod Failover Check (R3 Quorum)

Delete one NATS broker pod while verifying that the 3-replica Raft stream stays available across the remaining 2 brokers:

```bash
kubectl delete pod -n nats nats-0
kubectl wait --for=condition=Ready pod/nats-0 -n nats --timeout=120s
nats --context nats-default-platform-user-ctx stream info DEFAULT_STREAM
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
kubectl delete -n nats -f deploy/k8s/nack/defaults/04-consumer.yaml \
  -f deploy/k8s/nack/defaults/03-stream.yaml \
  -f deploy/k8s/nack/defaults/01-account.yaml

helm uninstall nats-surveyor -n nats
helm uninstall nack -n nats
helm uninstall nats -n nats
kubectl delete pvc,secret -n nats --all
kubectl delete namespace nats

nats context rm nats-sys-user-ctx -f
nats context rm nats-default-platform-user-ctx -f
nats context rm nats-default-app-user-ctx -f
```
