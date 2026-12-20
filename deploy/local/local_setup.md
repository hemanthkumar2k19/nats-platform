# Local KIND Setup & End-to-End YAML Validation

Complete local testing guide using a 4-node **KIND** (Kubernetes in Docker) cluster and [nats-local-values.yaml](nats-local-values.yaml) (`2Gi` `"standard"` PVCs, scaled-down CPU/RAM, `NodePort` `30222`/`30822`) to validate all manifests in `deploy/k8s/`.

---

## Prerequisites

- Running container runtime (**Docker** or **Podman**)
- `kind`
- `kubectl`
- `helm` (`v3+`)
- `nats` CLI (tested with `0.5.1`)

Example install on macOS:

```bash
brew install kind kubectl helm nats-io/nats-tools/nats
```

---

## 1. Create the 4-Node KIND Cluster

[kind-config.yaml](kind-config.yaml) defines cluster `nats-local` with:
- **1 control-plane node** exposing host ports `127.0.0.1:4222 -> NodePort 30222` and `127.0.0.1:8222 -> NodePort 30822`.
- **3 worker nodes** (`standard` local-path StorageClass) to test `podAntiAffinity` and `R=3` Raft quorum.

Create the cluster and verify nodes and StorageClass:

```bash
kind create cluster --config deploy/local/kind-config.yaml
kubectl get nodes -o wide
kubectl get storageclass
```

---

## 2. Validate Helm Templates (Dry-Run)

Render and client-validate all three local charts with the local KIND overlay before installing (no external Helm repo access required):

```bash
helm template nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml -f deploy/local/nats-local-values.yaml | kubectl apply -n nats --dry-run=client -f -
helm template nack ./deploy/k8s/charts/nack-0.36.0.tgz -n nats -f deploy/k8s/nack/dev-values/nack-values.yaml | kubectl apply -n nats --dry-run=client -f -
helm template nats-surveyor ./deploy/k8s/charts/surveyor-0.20.12.tgz -n nats -f deploy/k8s/nats-surveyor/dev-values/nats-surveyor-values.yaml | kubectl apply -n nats --dry-run=client -f -
```

---

## 3. Create Namespace & Auth Secrets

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

*(Alternatively, copy `deploy/k8s/nack/defaults/02-auth-secrets.yaml.example` to `deploy/k8s/nack/defaults/02-auth-secrets.yaml` (gitignored), set passwords, and run `kubectl apply -n nats -f deploy/k8s/nack/defaults/02-auth-secrets.yaml`.)*

---

## 4. Deploy NATS, NACK Defaults & Surveyor

### 4.1 Deploy 3-Node NATS Cluster (`nats-local-values.yaml`)
```bash
helm upgrade --install nats ./deploy/k8s/charts/nats-2.15.3.tgz \
  -n nats \
  -f deploy/k8s/nats/dev-values/nats-values.yaml \
  -f deploy/local/nats-local-values.yaml \
  --wait

kubectl get pods,pvc -n nats -o wide
```
Expected: `3` `nats` pods (`2/2`) scheduled on `3` distinct worker nodes with `3` `Bound` `2Gi` PVCs.

### 4.2 Deploy NACK Controller & Default CRDs
```bash
helm upgrade --install nack ./deploy/k8s/charts/nack-0.36.0.tgz \
  -n nats \
  -f deploy/k8s/nack/dev-values/nack-values.yaml \
  --wait

kubectl apply -n nats -f deploy/k8s/nack/defaults/01-default.account.yaml
kubectl wait --for=condition=Ready account/default-account -n nats --timeout=60s

kubectl apply -n nats -f deploy/k8s/nack/defaults/03-default-events.stream.yaml
kubectl wait --for=condition=Ready stream/default-stream -n nats --timeout=60s
kubectl apply -n nats -f deploy/k8s/nack/defaults/04-default-worker.consumer.yaml
kubectl wait --for=condition=Ready consumer/default-consumer -n nats --timeout=60s

kubectl get accounts,streams,consumers -n nats
```

### 4.3 Deploy NATS Surveyor (Optional)
```bash
helm upgrade --install nats-surveyor ./deploy/k8s/charts/surveyor-0.20.12.tgz \
  -n nats \
  -f deploy/k8s/nats-surveyor/dev-values/nats-surveyor-values.yaml \
  --wait
```

---

## 5. Verify Cluster, 3-Tier SBAC Auth & Failover

Because KIND maps host ports `127.0.0.1:4222` and `127.0.0.1:8222` directly to `NodePort` `30222` / `30822`, no `port-forward` is needed for NATS client or `/varz` checks.

### 5.1 Save CLI Contexts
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

### 5.2 Cluster, Monitor & JetStream Checks
```bash
# Confirm 3-node cluster topology via $SYS
nats --context nats-sys-user-ctx server ls
nats --context nats-sys-user-ctx server report jetstream

# Confirm HTTP monitoring on host 127.0.0.1:8222 -> NodePort 30822
curl -s http://127.0.0.1:8222/varz | head -n 20

# Confirm DEFAULT_STREAM (replicas: 3) and default-consumer via Platform User
nats --context nats-default-platform-user-ctx account info
nats --context nats-default-platform-user-ctx stream info DEFAULT_STREAM
nats --context nats-default-platform-user-ctx consumer info DEFAULT_STREAM default-consumer
```

### 5.3 AuthN / AuthZ Checks (3-Tier SBAC)
```bash
# 1. Application User allowed data plane: publish and pull from default-consumer
nats --context nats-default-app-user-ctx pub default.events '{"eventId":"evt-100","status":"ok"}' --jetstream
nats --context nats-default-app-user-ctx consumer next DEFAULT_STREAM default-consumer --count 1 --ack --wait 5s

# 2. Application User denied admin/foreign subjects: must fail with Permissions Violation
nats --context nats-default-app-user-ctx stream ls
nats --context nats-default-app-user-ctx pub audit.restricted "blocked"

# 3. Platform User denied $SYS / cluster-meta subjects: must fail with Permissions Violation
nats --context nats-default-platform-user-ctx req '$SYS.REQ.SERVER.PING' ""

# 4. Unauthenticated publish: must fail with Authorization Violation
nats --server nats://127.0.0.1:4222 pub default.events "blocked"
```

### 5.4 Pod Failover Check (R=3 Quorum)
```bash
kubectl get pod -n nats nats-0 -o jsonpath='{.metadata.uid}'
kubectl delete pod -n nats nats-0 --wait=true
```

Confirm the new Pod UID differs from the original before waiting for readiness:

```bash
kubectl get pod -n nats nats-0 -o jsonpath='{.metadata.uid}'
kubectl wait --for=condition=Ready pod/nats-0 -n nats --timeout=120s
nats --context nats-default-platform-user-ctx stream info DEFAULT_STREAM
nats --context nats-default-platform-user-ctx consumer info DEFAULT_STREAM default-consumer
```
Verify the new Pod is Ready and all Stream and Consumer replicas are current before another restart.

### 5.5 Surveyor Metrics Check (If Installed)
```bash
kubectl port-forward -n nats svc/nats-surveyor 7777:7777
# In a second terminal:
curl -s http://localhost:7777/metrics | grep -E "nats_(varz|jetstream|raftz|account)" | head -n 30
```

---

## 6. Teardown & Cleanup

Only for the disposable local KIND cluster. Confirm `kubectl config current-context` identifies `kind-nats-local`, stop all local producers and consumers, and retire only the local test resources. Verify each CR and corresponding JetStream resource is absent before deleting its parent; keep NACK and credentials available through cleanup.

```bash
kubectl delete -n nats -f deploy/k8s/nack/defaults/04-default-worker.consumer.yaml --wait=true
nats --context nats-default-platform-user-ctx consumer ls DEFAULT_STREAM
# Confirm consumer is absent before continuing.
kubectl delete -n nats -f deploy/k8s/nack/defaults/03-default-events.stream.yaml --wait=true
nats --context nats-default-platform-user-ctx stream ls
# Confirm Stream is absent before continuing.
kubectl delete -n nats -f deploy/k8s/nack/defaults/01-default.account.yaml --wait=true

helm uninstall nats-surveyor nack nats -n nats
nats context rm nats-sys-user-ctx -f
nats context rm nats-default-platform-user-ctx -f
nats context rm nats-default-app-user-ctx -f

kind delete cluster --name nats-local
```
