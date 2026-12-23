# Local KIND Setup & End-to-End YAML Validation

Complete local testing guide using a 4-node **KIND** (Kubernetes in Docker) cluster and [nats-local-values.yaml](nats-local-values.yaml) (`2Gi` `"standard"` PVCs, scaled-down CPU/RAM, `NodePort` `30222`/`30822`) to validate all manifests in `deploy/k8s/`.

---

## Prerequisites

- Running container runtime (**Docker** or **Podman**)
- `kind`
- `kubectl`
- `helm` (`v3+`)
- `nats` CLI (tested with `0.5.1`)
- `jq` (for verification scripts)

Example install on macOS:

```bash
brew install kind kubectl helm jq nats-io/nats-tools/nats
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
kubectl config current-context # Must be kind-nats-local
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

### 4.4 Effective DEFAULT Configuration (KIND and Shared Dev)

KIND uses the same base NATS values and NACK manifests as shared Dev. The local overlay changes infrastructure sizing and exposure. The rendered `nats.conf` differs only in the DEFAULT account `max_file` and the server `max_file_store`; all three users, their complete ACLs and the DEFAULT resource definitions are inherited.

| Setting | KIND | Shared Dev |
| --- | --- | --- |
| NATS / NACK | 2.15.3 / 0.25.0 | Same |
| Brokers / Stream replicas | 3 / 3 | Same |
| Client endpoint (from host) | `nats://127.0.0.1:4222` | SRE-provided internal NLB, if enabled |
| Client endpoint (from pods) | `nats://nats-svc.nats.svc.cluster.local:4222` | Same (actual cluster DNS domain) |
| Auth / TLS | Static username/password / disabled | Same |
| PVC / JetStream file store per broker | 2Gi / 1Gi | 300Gi / 210Gi |
| DEFAULT account `max_file` | 1536MB | 180GB |
| DEFAULT account remaining limits | `max_memory: 0`, 10 Streams, 50 Consumers per Stream | Same |
| DEFAULT Stream / Consumer settings | Below | Same |

| NACK resource | CR name | Effective baseline |
| --- | --- | --- |
| Account | `default-account` | `DEFAULT`; connects as `default-platform-user` using `default-platform-auth` (`user`, `password`) at `nats://nats-svc:4222` |
| Stream | `default-stream` | `DEFAULT_STREAM`; `default.*`; file, R=3, limits retention, discard old, 72h, 10,000 messages, 256MiB; direct reads disabled |
| Consumer | `default-consumer` | `default-consumer` on `DEFAULT_STREAM`; filter `default.events`, durable pull, deliver all, explicit ACK, 30s ACK wait, 5 total delivery attempts |

All CRs reside in `nats`. NACK reconciles Stream and Consumer resources through the Account CR. Application code uses the NATS names and the application credential from `default-app-auth` (`user`, `password`).

#### Three-tier authentication and ACLs

| User | Account | Role |
| --- | --- | --- |
| `sys-user` | `$SYS` | System operations and monitoring; no explicit subject restrictions within `$SYS` |
| `default-platform-user` | `DEFAULT` | NACK reconciliation and tenant resource administration |
| `default-app-user` | `DEFAULT` | Application data plane and approved named resource APIs |

Inspect the complete effective configuration (including every allow and deny pattern) from the deployed ConfigMap:

```bash
kubectl --context kind-nats-local -n nats get configmap nats-config \
  -o jsonpath='{.data.nats\.conf}'
```

| Application capability | Exact allowed subject / API |
| --- | --- |
| Publish and subscribe | `default.>` |
| Publish and subscribe to reply inboxes | `_INBOX.>` (DEFAULT sandbox only) |
| Stream info | `$JS.API.STREAM.INFO.DEFAULT_STREAM` |
| Stored message get | `$JS.API.STREAM.MSG.GET.DEFAULT_STREAM` |
| Consumer info | `$JS.API.CONSUMER.INFO.DEFAULT_STREAM.default-consumer` |
| Pull | `$JS.API.CONSUMER.MSG.NEXT.DEFAULT_STREAM.default-consumer` |
| ACK / NAK / progress / termination | `$JS.ACK.DEFAULT_STREAM.default-consumer.>` |

All unlisted application subjects are denied by the allow lists. Explicit deny rules also cover Stream/Consumer management and discovery, purge/delete, snapshot/restore, leader/peer operations, account and server APIs, and `$SYS.>`. Platform User grants permit tenant management, with explicit denies for account purge, individual message deletion, meta/server APIs and `$SYS.>`. The ConfigMap above is the complete reference for exact patterns and password environment references.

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

Run the existing repository verification scripts on an isolated disposable KIND cluster from the repository root. Confirm context `kind-nats-local`, use the local passwords exported in Section 3, and stop other test workloads. The default Consumer must have no pending messages, active pulls or outstanding ACKs before the application verification.

```bash
export NATS_SERVER=nats://127.0.0.1:4222
export NATS_REPLICAS=3
export NATS_STREAM_NAME=DEFAULT_STREAM
export NATS_CONSUMER_NAME=default-consumer
export NATS_EVENT_SUBJECT=default.events
sh scripts/verify-sys-access.sh
NATS_VERIFY_DISPOSABLE=1 sh scripts/verify-platform-access.sh
NATS_VERIFY_DISPOSABLE=1 sh scripts/verify-app-access.sh
```

These verify system isolation, temporary platform resource lifecycle, application request/reply, PubAck/deduplication, stored/pulled payload, ACK progress and representative denied APIs. Require all checks to pass. The application test advances the default durable cursor and retains its synthetic message under limits retention.

Also verify a connection with incorrect credentials fails with an authorization error:

```bash
nats --server nats://127.0.0.1:4222 --user invalid-test-user --password invalid-test-password rtt 1 --timeout 3s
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
