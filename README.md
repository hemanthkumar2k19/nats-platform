# NATS Deployment

This repository provides manifests and runbooks to evaluate and demonstrate NATS platform capabilities, specifically running an enterprise-grade 3-node NATS cluster with JetStream, Decentralized Auth (`NKey + JWT` Operator Mode), and NACK CRDs locally on Kubernetes using **KIND with Podman** on macOS.

---

## Repository Structure

* `deploy/k8s/kind-config.yaml`: Multi-node KIND cluster configuration with port mappings (`4222 -> 30222`, `8222 -> 30822`).
* `deploy/k8s/nats-values.yaml`: Helm values for NATS cluster with JetStream, Anti-Affinity, Lame Duck Mode, and `FULL` Account Resolver.
* `deploy/k8s/nats-jwt-values.yaml`: Local gitignored Helm override containing public Operator JWT, `SYS` ID, and `resolver_preload` generated via `nsc`.
* `deploy/k8s/creds/`: Local gitignored directory holding exported `.creds` files (`platform-admin.creds`, `orders-client.creds`).
* `deploy/k8s/nack/nack-values.yaml`: Helm values for NACK JetStream controller using `.creds` Secret auth and control-loop reconciliation.
* `deploy/k8s/samples/`: Declarative CRD manifests (`01-account.yaml`, `02-user-secret.yaml.example`, `03-stream.yaml`, `04-consumer.yaml`).

---

## Prerequisites

### A. Required CLI Tools
* `podman` (Mac VM with >= 4 CPUs, 6 GiB RAM)
* `kind` (`brew install kind`)
* `kubectl` (`brew install kubectl`)
* `helm` (`brew install helm`)
* `nats` CLI (`brew install nats-io/nats-tools/nats`)
* `nsc` CLI (`brew install nats-io/nats-tools/nsc`)

### B. Configure Shell for Podman + KIND
```bash
export KIND_EXPERIMENTAL_PROVIDER=podman
```
```bash
export DOCKER_HOST="unix://$(podman machine inspect --format '{{.ConnectionInfo.PodmanSocket.Path}}')"
```

---

## 1. Generate Decentralized Trust Chain

Private NKey seeds (`SO...`, `SA...`, `SU...`) stay strictly in your local `nsc` keystore (`~/.local/share/nats/nsc`) and gitignored `.creds` files - never committed to Git.

1. Create the Operator (`LOCAL_POC`) with an embedded `SYS` account. This creates the root Operator keypair (`O...`/`SO...`), the `SYS` Master Identity key (`A...`), a `SYS` Signing Key (`*`), and a default `sys` user (`sys.creds`) used later by `nsc push`:
```bash
nsc add operator --name LOCAL_POC --sys
```

2. Record the NATS cluster endpoint inside the Operator JWT so `nsc push -A` knows where to send live Account updates:
```bash
nsc edit operator --account-jwt-server-url nats://127.0.0.1:4222
```

3. Create a dedicated `platform-admin` user inside `SYS` (signed by `SYS`'s `*` Signing Key) for human/admin CLI diagnostics:
```bash
nsc add user --account SYS --name platform-admin
```

4. Create the `ECOMMERCE` application tenant account (signed by Operator `LOCAL_POC`'s `SO...` seed):
```bash
nsc add account --name ECOMMERCE
```

5. Set Account-level noisy-neighbor limits (`100` connections, `1000` subscriptions, `1 MiB` max payload) and JetStream quotas (`1Gi` disk, `256Mi` memory, `10` streams, `50` consumers) inside the `ECOMMERCE` Account JWT:
```bash
nsc edit account ECOMMERCE --conns 100 --subscriptions 1000 --payload 1048576 --js-disk-storage 1g --js-mem-storage 256m --js-streams 10 --js-consumer 50
```

6. Generate a secondary Account Signing Key (`A...` / `SA...`) under `ECOMMERCE` so we do not sign end users with the Account master key:
```bash
nsc edit account ECOMMERCE --sk generate
```

7. Copy the newly generated `A...` public key printed by the previous command into `ECOM_SK`:
```bash
export ECOM_SK="<PASTE_GENERATED_A_PUBKEY>"
```

8. Promote `ECOM_SK` into a **Scoped Signing Key** (`--role orders-service`). Permissions live inside the `ECOMMERCE` Account JWT on this role so any user signed by `ECOM_SK` inherits them automatically and cannot escalate:
```bash
nsc edit signing-key --account ECOMMERCE --sk "$ECOM_SK" --role orders-service --allow-pub "orders.>" --allow-pub '$JS.API.>' --allow-sub "orders.>" --allow-sub "_INBOX.>" --deny-pub '$SYS.>'
```

9. Create the `orders-client` user inside `ECOMMERCE`, signed by `ECOM_SK` (`-K "$ECOM_SK"`) with a 30-day JWT expiration (`--expiry 30d`):
```bash
nsc add user --account ECOMMERCE --name orders-client -K "$ECOM_SK" --expiry 30d
```

10. Inspect all generated keys (notice Master Identity Keys vs `*` Signing Keys) and validate the entire `Operator -> Account -> User` trust chain:
```bash
nsc list keys
```
```bash
nsc validate --all-accounts
```

11. Export `.creds` files (containing each User JWT + `SU...` private seed) into the gitignored `deploy/k8s/creds/` folder in this repo:
```bash
mkdir -p deploy/k8s/creds
```
```bash
nsc generate creds -a SYS -n platform-admin > deploy/k8s/creds/platform-admin.creds
```
```bash
nsc generate creds -a ECOMMERCE -n orders-client > deploy/k8s/creds/orders-client.creds
```

12. Extract the public Operator JWT, `SYS` Account ID, and `SYS` Account JWT (zero private seeds) and write the gitignored Helm override `deploy/k8s/nats-jwt-values.yaml`:
```bash
OP_JWT=$(nsc describe operator --raw)
```
```bash
SYS_ID=$(nsc describe account -n SYS --field sub | tr -d '"')
```
```bash
SYS_JWT=$(nsc describe account -n SYS --raw)
```
```bash
cat <<EOF > deploy/k8s/nats-jwt-values.yaml
config:
  merge:
    operator: "${OP_JWT}"
    system_account: "${SYS_ID}"
    resolver_preload:
      "${SYS_ID}": "${SYS_JWT}"
EOF
```

---

## 2. Setting up Cluster using HELM

### Step 1: Create the Multi-Node KIND Cluster (Skip if Already Created)
Create the 4-node KIND cluster (`1` control-plane + `3` workers):
```bash
kind create cluster --config deploy/k8s/kind-config.yaml
```
Verify all 4 nodes are `Ready`:
```bash
kubectl get nodes -o wide
```

### Step 2: Deploy NATS in Operator Mode via Helm
Add and update the official NATS Helm repository:
```bash
helm repo add nats https://nats-io.github.io/k8s/helm/charts/
```
```bash
helm repo update
```
Install or upgrade NATS using the base values and the generated public JWT override:
```bash
helm upgrade --install nats nats/nats -f deploy/k8s/nats-values.yaml -f deploy/k8s/nats-jwt-values.yaml
```
Wait for all 3 StatefulSet pods to roll out:
```bash
kubectl rollout status statefulset/nats
```

### Step 3: Push `ECOMMERCE` Account JWT to the Live Resolver
`SYS` was preloaded at boot via `resolver_preload`; now push the `ECOMMERCE` Account JWT (quotas + `orders-service` Scoped Signing Key) live over `$SYS.REQ.CLAIMS.UPDATE` across all 3 pods without restarting NATS:
```bash
nsc push -A
```

### Step 4: Verify Pod Placement and Storage
Verify 1 pod per worker node:
```bash
kubectl get pods -o wide -l app.kubernetes.io/name=nats
```
Verify 6 bound PVCs (3 x `2Gi` JetStream + 3 x `1Gi` Resolver):
```bash
kubectl get pvc -l app.kubernetes.io/name=nats
```

---

## 3. Declarative GitOps with NACK (`.creds` + CRDs)

NACK uses the `orders-client-creds` Kubernetes Secret containing `orders-client.creds` so no plaintext passwords or tokens exist in manifests.

### Step 1: Create the `.creds` Secret in Kubernetes
Create the Secret directly from the exported `orders-client.creds` file:
```bash
kubectl create secret generic orders-client-creds --from-file=orders-client.creds=deploy/k8s/creds/orders-client.creds
```

### Step 2: Install NACK via Helm
```bash
helm upgrade --install nack nats/nack -f deploy/k8s/nack/nack-values.yaml
```
Verify that the NACK controller pod is running:
```bash
kubectl get pods -l app.kubernetes.io/name=nack
```

### Step 3: Apply Declarative Sample Manifests
NACK reconciles `Account`, `Stream`, and `Consumer` independently, so apply them in dependency order (`Account` -> `Stream` -> `Consumer`) to avoid a `stream not found` race:
1. Apply the `Account` CRD binding:
```bash
kubectl apply -f deploy/k8s/samples/01-account.yaml
```
2. Apply the `Stream` CRD (`ORDERS`, `replicas: 3`, `file`) and wait for it to become `Ready`:
```bash
kubectl apply -f deploy/k8s/samples/03-stream.yaml
```
```bash
kubectl wait --for=condition=Ready stream/orders-stream --timeout=60s
```
3. Apply the `Consumer` CRD (`order-processor`):
```bash
kubectl apply -f deploy/k8s/samples/04-consumer.yaml
```
Verify custom resources in Kubernetes:
```bash
kubectl get accounts,streams,consumers
```
Inspect the stream CRD status and events:
```bash
kubectl describe stream orders-stream
```

---

## 4. Configure NATS CLI Contexts (`.creds`)

1. Platform Admin Context (`SYS` Account):
```bash
nats context add sys-admin \
  --server nats://127.0.0.1:4222 \
  --creds deploy/k8s/creds/platform-admin.creds \
  --description "Platform admin context for SYS account (JWT + NKey)"
```
2. Application Client Context (`ECOMMERCE` Account):
```bash
nats context add orders-app \
  --server nats://127.0.0.1:4222 \
  --creds deploy/k8s/creds/orders-client.creds \
  --description "Application client context for ECOMMERCE account (JWT + NKey)"
```
List all saved contexts (`*` indicates the active context):
```bash
nats context ls
```

---

## 5. Verify AuthN, Scoped AuthZ, and Live Revocation

### A. Verify Administrative Operations (`sys-admin`)
Select the admin context:
```bash
nats context select sys-admin
```
Check connection round-trip time:
```bash
nats rtt
```
Query cluster diagnostics via `$SYS.REQ.SERVER.>`:
```bash
nats server report
```
Ping all cluster nodes:
```bash
nats server ping
```

### B. Verify Application Operations (`orders-app`)
Select the application context:
```bash
nats context select orders-app
```
Inspect `ECOMMERCE` JetStream account limits (shows the quotas configured via `nsc edit account`; note `$SYS.REQ.USER.INFO` logs a non-fatal AuthZ denial while `$JS.API.INFO` succeeds):
```bash
nats account info
```
Publish to an allowed application subject (succeeds):
```bash
nats pub orders.created '{"order_id": 101, "item": "book"}'
```
Test Scoped Signing Key AuthZ boundary by publishing to an unauthorized subject (rejected by server):
```bash
nats pub inventory.updated '{"item_id": 1}'
```
*Observation: The server rejects `inventory.updated` with a Permissions Violation error because `orders-client` inherits the `orders-service` signing key restricted to `orders.>` and `$JS.API.>`.*

### C. Optional: Test Live Credential Revocation (Zero Restart)
Add `orders-client`'s public key + current timestamp to `ECOMMERCE`'s revocation list and push it live:
```bash
nsc revocations add-user --account ECOMMERCE --name orders-client
```
```bash
nsc push -A
```
Verify `orders-client.creds` is rejected immediately without restarting NATS pods:
```bash
nats pub orders.created '{"order_id": 999}'
```
Restore access by removing the revocation entry and pushing again:
```bash
nsc revocations delete-user --account ECOMMERCE --name orders-client
```
```bash
nsc push -A
```

---

## 6. JetStream R3 Quorum & Failover Validation

Ensure the `orders-app` context is selected:
```bash
nats context select orders-app
```

### A. Verify NACK-Provisioned R3 Stream & Consumer
Inspect the 3-way replicated `ORDERS` stream and `order-processor` durable consumer created by NACK in Section 3:
```bash
nats stream info ORDERS
```
```bash
nats consumer report ORDERS
```

### B. Publish Test Messages
```bash
nats pub orders.created '{"order_id": 101, "item": "book"}'
```
```bash
nats pub orders.created '{"order_id": 102, "item": "laptop"}'
```

### C. Simulate Node Failure (Chaos Test)
Kill `nats-0`:
```bash
kubectl delete pod nats-0
```
While `nats-0` is terminating and restarting, immediately publish another message to verify write availability:
```bash
nats pub orders.created '{"order_id": 103, "item": "phone"}'
```
*Observation: Publish succeeds immediately because nodes 1 and 2 maintain Raft quorum.*

### D. Verify Cluster Recovery
Watch Kubernetes recreate `nats-0`:
```bash
kubectl get pods -l app.kubernetes.io/name=nats
```
Verify stream replicas and messages:
```bash
nats stream info ORDERS
```

### E. Optional: Test NACK Automated Drift Reconciliation
Delete the stream manually via CLI:
```bash
nats stream rm ORDERS --force
```
Wait ~15-60 seconds (`controlLoop: true` with `--sync-interval=15s`), then check again:
```bash
nats stream info ORDERS
```
*Observation: NACK detects out-of-band removal and recreates `ORDERS` automatically to match the Kubernetes `Stream` CRD.*

---

## 7. Teardown & Cleanup

Execute cleanup by layer depending on how much you want to remove. To reset and re-run from scratch on the existing KIND cluster (for example, when re-initializing Operator keys or migrating from static auth), run the `kubectl`, `helm`, `nats`, and `nsc` steps and skip `kind`.

### Level 1: Kubernetes Manifests, Secrets & PVCs (`kubectl`)
Delete declarative NACK `Account`, `Stream`, and `Consumer` resources and the `.creds` Secret:
```bash
kubectl delete -f deploy/k8s/samples/ --ignore-not-found
```
```bash
kubectl delete secret orders-client-creds --ignore-not-found
```
Verify CRDs are removed:
```bash
kubectl get accounts,streams,consumers
```

### Level 2: Helm Releases & Persistent Storage (`helm` + `kubectl`)
Uninstall NACK and NATS Helm releases:
```bash
helm uninstall nack nats --ignore-not-found
```
Delete JetStream and Resolver PVCs (not removed by `helm uninstall` so data initializes cleanly on next install):
```bash
kubectl delete pvc -l app.kubernetes.io/name=nats
```
Verify pods, services, and PVCs are cleared:
```bash
kubectl get pods,svc,pvc
```
*(Optional) Delete NACK CRDs installed by the chart:*
```bash
kubectl delete crd accounts.jetstream.nats.io consumers.jetstream.nats.io keyvalues.jetstream.nats.io objectstores.jetstream.nats.io streams.jetstream.nats.io --ignore-not-found
```

### Level 3: NATS CLI Contexts (`nats`)
Remove saved CLI contexts (and any manually created `ORDERS` stream if NACK did not manage it):
```bash
nats context rm sys-admin --force
```
```bash
nats context rm orders-app --force
```

### Level 4: Decentralized Keys & Generated Files (`nsc`)
Remove gitignored Helm overrides, exported `.creds`, and local `nsc` Operator/Account/User keystore:
```bash
rm -rf deploy/k8s/nats-jwt-values.yaml deploy/k8s/creds
```
```bash
rm -rf ~/.local/share/nats/nsc ~/.config/nats/nsc
```

### Level 5: Local Kubernetes Cluster & VM (`kind` + `podman`)
Delete the KIND cluster entirely:
```bash
kind delete cluster --name nats-local
```
*(Optional) Stop the Podman VM to free Mac CPU and RAM:*
```bash
podman machine stop
```
