# Tenant

## 1. Tenant YAML - Application Team
```yaml
apiVersion: platform.internal/v1alpha1
kind: NatsTenant
metadata:
  name: ecommerce
  namespace: ecommerce            # Target K8s namespace for Secrets and CRDs

account:
  name: ECOMMERCE
  quotas:
    conns: 100
    subscriptions: 1000
    payloadBytes: 1048576
    jsDisk: 1g
    jsMemory: 256m
    jsStreams: 10
    jsConsumers: 50
  # exports: []                   # Optional cross-account subject contracts
  # imports: []

auth:
  roles:
    - name: orders-service
      allowPub: ["orders.>"]
      allowSub: ["orders.>", "_INBOX.>"]
      denyPub: ["$SYS.>"]
  users:
    - name: orders-client
      role: orders-service
      expiry: 30d
      k8sSecret: orders-client-creds

jetstream:
  streams:
    - name: ORDERS
      subjects: ["orders.*"]
      storage: file
      replicas: 3
      retention: limits
      maxAge: 72h
      maxMsgs: 10000
      discard: old
  consumers:
    - name: order-processor
      stream: ORDERS
      deliverPolicy: all
      ackPolicy: explicit
      ackWait: 30s
      maxDeliver: 5
      filterSubject: "orders.created"
```

## 2. Validate and Parse

```text
Create/Update: 1. Tenant YAML (PR) -> [2.1 Policy Gate] -> Merge -> [2.2 NSC Track] -> [2.3 NACK Track] -> 3. Live Systems
Tenant Delete: 1. Remove YAML (PR) -> [2.1 Policy Gate] -> Merge -> [2.3 Prune CRDs] -> [2.2 Prune Account/Secrets]
```

### 2.1 Validation using Policy Engine

| Aspect | Details |
|---|---|
| **Responsibility** | - Pre-merge PR gate (offline)<br>- Schema + units (`1g`, `72h`) + `consumer.stream` ref check<br>- Subject isolation (`orders.*` only; block `>`, `$SYS.>`)<br>- Quota math (`sum(maxBytes * replicas) <= jsDisk`, stream/consumer counts)<br>- Enforce max `expiry` + `git diff` guard (Platform approval on `quotas`/`exports`/`imports`/`Account`/`Stream` delete; block `Role` delete while referenced by active `auth.users`) |
| **Tools Needed** | - Schema: `cue` / `kubeconform` / `yq`<br>- Policy: `OPA` / `conftest`<br>- CI Runner: GitHub Actions / GitLab CI |
| **NATS Connection?** | **No** (static validation against `tenant.yaml`, `git diff`, and policies) |
| **Permissions** | None (Git PR / CI check only) |

### 2.2 NSC Track - YAML to NSC Scripts

| Aspect | Details |
|---|---|
| **Responsibility** | - Post-merge job; loads persisted encrypted `nsc` keystore<br>- Idempotent diff on `account`, `auth.roles`, `auth.users` + `nack-provisioner`<br>- Create/edit + prune (`--rm-sk` on removed roles, `revocations add-user` + delete Secret on removed users, `nsc delete account` + `nsc push -P` via `allow_delete: true` on removed tenant)<br>- Runs `nsc validate` + `nsc push -A` (or `-P`)<br>- Writes `.creds` directly to K8s `Secret` / Secrets Manager (never Git) |
| **Tools Needed** | - CLIs: `nsc`, `kubectl` (or Secrets Manager / `ExternalSecrets`)<br>- Parser/Diff: `bash` + `yq`/`jq` (or `python`/`go`)<br>- Keystore: Vault / KMS-encrypted bucket / `SOPS` |
| **NATS Connection?** | **Yes** - `nsc push -A` / `-P` only (Live Resolver `/data/resolver`)<br>*(Signing and `.creds` generation run offline in CI)* |
| **Permissions** | - **NATS:** `SYS` (`sys.creds`) on `$SYS.REQ.CLAIMS.UPDATE` / `CLAIMS.DELETE` + `_INBOX.>` *(no `$JS.API.>`, no `orders.>`)*<br>- **Keys:** `SO...` / `SA...` seeds fetched in CI from Vault/KMS<br>- **K8s RBAC:** `secrets` (`create`, `get`, `patch`, `update`, `delete`) in `metadata.namespace` |

### 2.3 NACK Track - Tenant YAML to NACK CRDs

| Aspect | Details |
|---|---|
| **Responsibility** | - Runs after `2.2` on create/update; runs **before** `2.2` on full tenant deletion<br>- Renders ordered `jetstream.nats.io/v1beta2` CRDs (`Account` -> `Stream` -> `Consumer`) with 1-to-1 `metadata.name` and `preventDelete: false` on Consumers<br>- Syncs and prunes manifests in `metadata.namespace` |
| **Tools Needed** | - Render: `Helm` / `Kustomize` / `yq` / `python`<br>- Sync + Prune: `Argo CD (prune: true)` / `Flux (prune: true)` / `kubectl apply --prune -l tenant=<name>`<br>- Runtime: In-cluster **NACK** (`nats/nack`, `--control-loop`) |
| **NATS Connection?** | - **Renderer / GitOps:** **No** (YAML gen + K8s API apply/prune)<br>- **NACK Runtime:** **Yes** (connects via `nack-ecommerce-creds` in `Account` CRD) |
| **Permissions** | - **NATS (NACK):** `ECOMMERCE` via `nack-provisioner` (`allow-pub: "$JS.API.>"`, `allow-sub: "_INBOX.>"`, `deny-pub: "$SYS.>"`) *(no `$SYS`, no app data)*<br>- **K8s RBAC:** Read/write/delete `accounts`, `streams`, `consumers` (`jetstream.nats.io`) in `metadata.namespace` |

## 3. Requirement for current systems

### 3.1 NSC

Generated from `account` + `auth` (`tenant.yaml`) across Bootstrap and Runtime lifecycles:

#### 1. Bootstrap (One-Time, Pre-Helm - Platform Team)
```bash
nsc add operator --name LOCAL_POC --sys
nsc edit operator --account-jwt-server-url nats://127.0.0.1:4222

nsc add user --account SYS --name platform-admin
nsc generate creds -a SYS -n platform-admin > platform-admin.creds

OP_JWT=$(nsc describe operator --raw)
SYS_ID=$(nsc describe account -n SYS --field sub | tr -d '"')
SYS_JWT=$(nsc describe account -n SYS --raw)
cat <<EOF > nats-jwt-values.yaml
config:
  merge:
    operator: "${OP_JWT}"
    system_account: "${SYS_ID}"
    resolver_preload:
      "${SYS_ID}": "${SYS_JWT}"
EOF
# Followed by: helm upgrade --install nats nats/nats -f nats-values.yaml -f nats-jwt-values.yaml
```

#### 2. Runtime - Tenant Onboarding (Per `tenant.yaml` Account + Roles)
```bash
# Create account & apply quotas (account.name + account.quotas)
nsc add account --name ECOMMERCE
nsc edit account ECOMMERCE \
  --conns 100 --subscriptions 1000 --payload 1048576 \
  --js-disk-storage 1g --js-mem-storage 256m --js-streams 10 --js-consumer 50

# Generate signing keys & scope roles (auth.roles + Platform-injected NACK control role)
nsc edit account ECOMMERCE --sk generate
export ECOM_APP_SK="<GENERATED_APP_A_PUBKEY>"
nsc edit signing-key --account ECOMMERCE --sk "$ECOM_APP_SK" --role orders-service \
  --allow-pub "orders.>" --allow-sub "orders.>" --allow-sub "_INBOX.>" --deny-pub '$SYS.>'

nsc edit account ECOMMERCE --sk generate
export ECOM_NACK_SK="<GENERATED_NACK_A_PUBKEY>"
nsc edit signing-key --account ECOMMERCE --sk "$ECOM_NACK_SK" --role nack-provisioner \
  --allow-pub '$JS.API.>' --allow-sub "_INBOX.>" --deny-pub '$SYS.>'

# Validate & push Account JWT to Live Resolver (/data/resolver)
nsc validate --all-accounts
nsc push -A
```

#### 3. Runtime - Client Onboarding (Per `auth.users` - No `nsc push` Needed)
```bash
# App workload user (uses orders-service role)
nsc add user --account ECOMMERCE --name orders-client -K "$ECOM_APP_SK" --expiry 30d
nsc generate creds -a ECOMMERCE -n orders-client > orders-client.creds
kubectl create secret generic orders-client-creds -n ecommerce \
  --from-file=orders-client.creds=orders-client.creds

# NACK provisioner user (uses nack-provisioner role for 3.2 CRDs)
nsc add user --account ECOMMERCE --name nack-ecommerce -K "$ECOM_NACK_SK" --expiry 90d
nsc generate creds -a ECOMMERCE -n nack-ecommerce > nack-ecommerce.creds
kubectl create secret generic nack-ecommerce-creds -n ecommerce \
  --from-file=nack-ecommerce.creds=nack-ecommerce.creds
```

Resulting Kubernetes `Secret` shape (for `orders-client-creds` and `nack-ecommerce-creds`):
```yaml
apiVersion: v1
kind: Secret
metadata:
  name: orders-client-creds
  namespace: ecommerce
type: Opaque
stringData:
  orders-client.creds: |
    -----BEGIN NATS USER JWT-----
    <USER_JWT>
    ------END NATS USER JWT------
    -----BEGIN USER NKEY SEED-----
    <SU_PRIVATE_SEED>
    ------END USER NKEY SEED------
```

#### 4. Runtime - Change Request (Quotas, ACLs, Rotation, Revocation)
```bash
# A. Quota or role ACL update -> edit & push live (zero NATS restart)
nsc edit account ECOMMERCE --js-disk-storage 2g
nsc edit signing-key --account ECOMMERCE --sk "$ECOM_APP_SK" --role orders-service \
  --allow-pub "orders.>" --allow-pub "returns.>"
nsc validate --all-accounts && nsc push -A

# B. Credential rotation -> mint fresh creds & update K8s Secret in place
nsc add user --account ECOMMERCE --name orders-client-v2 -K "$ECOM_APP_SK" --expiry 30d
nsc generate creds -a ECOMMERCE -n orders-client-v2 > orders-client.creds
kubectl create secret generic orders-client-creds -n ecommerce \
  --from-file=orders-client.creds=orders-client.creds --dry-run=client -o yaml | kubectl apply -f -

# C. User removal / compromise -> revoke old user immediately in Resolver
nsc revocations add-user --account ECOMMERCE --name orders-client
nsc push -A
```

### 3.2 NACK

Generated from `metadata.namespace`, `account.name`, and `jetstream` (`tenant.yaml`) + the K8s `.creds` `Secret` from 3.1:

```yaml
# 1. Account CRD (binding to nack-ecommerce-creds Secret from 3.1)
apiVersion: jetstream.nats.io/v1beta2
kind: Account
metadata:
  name: ecommerce-account
  namespace: ecommerce
spec:
  name: ECOMMERCE
  servers:
    - nats://nats.default.svc.cluster.local:4222
  creds:
    secret:
      name: nack-ecommerce-creds
    file: nack-ecommerce.creds
---
# 2. Stream CRD (from jetstream.streams[0])
apiVersion: jetstream.nats.io/v1beta2
kind: Stream
metadata:
  name: orders-stream
  namespace: ecommerce
spec:
  name: ORDERS
  subjects:
    - "orders.*"
  storage: file
  replicas: 3
  retention: limits
  maxAge: 72h
  maxMsgs: 10000
  discard: old
  account: ecommerce-account
---
# 3. Consumer CRD (from jetstream.consumers[0])
apiVersion: jetstream.nats.io/v1beta2
kind: Consumer
metadata:
  name: order-processor
  namespace: ecommerce
spec:
  streamName: ORDERS
  durableName: order-processor
  deliverPolicy: all
  ackPolicy: explicit
  ackWait: 30s
  maxDeliver: 5
  filterSubject: "orders.created"
  account: ecommerce-account
```

Apply in dependency order (`Account -> Stream [Ready] -> Consumer`):
```bash
kubectl apply -f 01-account.yaml
kubectl apply -f 03-stream.yaml
kubectl wait --for=condition=Ready stream/orders-stream -n ecommerce --timeout=60s
kubectl apply -f 04-consumer.yaml
```

## 4. Known Failure Modes & Guardrails

| Failure Mode | Guardrail / Fix |
|---|---|
| **Concurrent `2.2` runs overwrite `nsc` keystore** | Enforce single-writer CI concurrency lock (`mutex` on keystore) or shard keystores per account. |
| **Non-idempotent `nsc` retry after partial failure** | Check state first (`create-if-missing`, `edit-if-exists`, lookup SK by `--role`). |
| **Deleting/renaming Signing Key breaks live clients** | Keep old + new SKs active during an overlap window until pods roll over to new `.creds`. |
| **Renaming `account.name` orphans JetStream `/data`** | Treat `account.name` as immutable in `2.1` Policy Engine (`A...` key maps on-disk JS dir). |
| **Missing namespace or NACK watching single namespace** | Pre-create `metadata.namespace`; run NACK cluster-wide (`namespaced: false`). |
| **Immutable Stream/Consumer edits fail silently in NACK** | Block immutable field changes in `2.1` Policy Engine; gate CD on `kubectl wait --for=condition=Ready`. |
| **Omitted `maxBytes` bypasses `2.1` disk quota math** | Require explicit `maxBytes` on all multi-tenant Streams in `2.1` Policy Engine. |
| **Accidental Stream block removal wipes live messages** | Set `preventDelete: true` on critical Streams; require Platform approval for Stream deletion. |
| **Expired `30d`/`90d` `.creds` cached in running pods/NACK** | Rotate `.creds` ahead of expiry (e.g., day 20/30) and trigger pod/NACK reload on Secret change. |
| **Ad-hoc `nsc` CLI edits drift from `tenant.yaml`** | Restrict `SO...`/`SA...` seeds to CI only, or schedule periodic `2.2` reconciliation. |
| **Plain `kubectl apply` or `durableName` edit leaks old Consumer** | Enforce GitOps `prune: true` (`--prune -l`), 1-to-1 `metadata.name`, and `preventDelete: false` on Consumers. |
| **Deleting Account before NACK finalizers leaves orphaned JS** | Run reverse order (`2.3 Prune CRDs -> 2.2 nsc delete account + nsc push -P + delete Secrets`) on full tenant removal. |