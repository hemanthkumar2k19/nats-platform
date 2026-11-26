# Tenant Onboarding

## 1. Declarative Inputs

### 1.1 Platform YAML (`platform.yaml` - Platform Team Owned)

Single source of truth for cluster bootstrap, NACK control-plane defaults, Secret rotation behavior, and hard policy ceilings. App Teams never edit or understand this file.

```yaml
apiVersion: platform.internal/v1alpha1
kind: NatsPlatform
metadata:
  name: local-poc

cluster:
  operatorName: LOCAL_POC
  externalUrl: nats://127.0.0.1:4222                      # Used by nsc push -A / -P
  internalUrl: nats://nats.default.svc.cluster.local:4222  # Injected into NACK Account CRDs
  systemAccount:
    name: SYS
    adminUsers:
      - name: platform-admin
        expiry: 90d

nackProvisioning:
  roleName: nack-provisioner
  allowPub: ["$JS.API.>"]
  allowSub: ["_INBOX.>"]
  denyPub: ["$SYS.>"]
  userPrefix: nack-                                        # -> nack-ecommerce
  secretSuffix: -creds                                     # -> nack-ecommerce-creds
  accountSuffix: -account                                  # -> ecommerce-account
  expiry: 90d
  consumerPreventDelete: false
  secretReloader: true                                     # Restarts pods/NACK when .creds Secrets rotate

policyGuardrails:                                          # Consumed by Validation & Governance
  maxUserExpiry: 90d
  rotateBeforeDays: 10
  requireExplicitMaxBytes: true
  forbiddenSubjects: [">", "$SYS.>"]
  immutableFields: ["metadata.name", "metadata.namespace", "account.name"]
  maxTenantQuotas:
    conns: 500
    jsDisk: 10g
    jsMemory: 2g
    jsStreams: 50
    jsConsumers: 200
```

### 1.2 Tenant YAML (`tenant.yaml` - Application Team Requests)

Single, minimal contract for the App Team. Contains zero K8s Deployment names, zero NATS URLs, and zero Operator/`SYS` concepts.

```yaml
metadata:
  name: ecommerce
  namespace: ecommerce            # Target app environment / namespace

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
      maxBytes: 268435456          # 256Mi x 3 replicas = 768Mi (<= 1Gi jsDisk)
      discard: old
      preventDelete: true
  consumers:
    - name: order-processor
      stream: ORDERS
      deliverPolicy: all
      ackPolicy: explicit
      ackWait: 30s
      maxDeliver: 5
      filterSubject: "orders.created"
```

---

## 2. Pipelines

### 2.1 Platform Pipeline (`platform.yaml` - Cluster-Wide)

```mermaid
flowchart LR
    PlatIn["Platform PR edits platform.yaml"] --> PlatGate["Validate Config & Diff"] --> PlatMerge{"PR Merged"}
    PlatMerge -->|"Day-0 Bootstrap"| BootExec["nsc Operator + SYS + nats-jwt-values.yaml -> Helm NATS & NACK"]
    PlatMerge -->|"Day-2 Guardrails Only"| PolicyUpd["Publish Policy Ceilings & Track Defaults"]
    PlatMerge -->|"Day-2 NACK / URL / SYS"| ReSync["Push SYS Claims or Re-Render Tenant Bindings"]
```

### 2.2 Tenant Pipeline (`tenant.yaml` Only)

#### Flow 1: New Tenant (`Tenancy & Auth -> JetStream Provisioning`)
```mermaid
flowchart LR
    In1["New tenant.yaml PR"] --> Gate1["Validation Gate (Full Check vs Platform Ceilings)"] --> Rev1["Platform Review"] --> M1{"Merged"}
    M1 --> Nsc1["Tenancy & Auth (Account JWT + .creds Secrets)"]
    Nsc1 -->|"Account & Secrets Ready"| Nack1["JetStream Provisioning (Account -> Stream -> Consumer CRDs)"]
    Nack1 --> Live1["Live NATS + App Pods"]
```

#### Flow 2: Auth & Account Change (`Tenancy & Auth` Only)
```mermaid
flowchart LR
    In2["PR edits account / auth"] --> Gate2["Validation Gate (Quotas vs Streams, Role Refs)"] --> Rev2["Platform Review"] --> M2{"Merged"}
    M2 --> Diff2["Load Keystore + Idempotent Diff"]
    Diff2 -->|"push -A ($SYS)"| Res2["NATS Account Resolver"]
    Diff2 -->|"Mint .creds + Label tenant"| Sec2["K8s Secrets + Reloader"]
    Sec2 -->|"Rollout Ready"| Revoke2["Revoke Old / Removed User"]
```

#### Flow 3: JetStream Change (`JetStream Provisioning` Only - Keystore Untouched)
```mermaid
flowchart LR
    In3["PR edits jetstream"] --> Gate3["Validation Gate (maxBytes, Prefix, ACL Cover, Immutables)"] --> Rev3["Platform Review"] --> M3{"Merged"}
    M3 --> Render3["Render CRDs (Stream -> Consumer)"]
    Render3 -->|"Argo CD (prune: true)"| Sync3["Apply & Prune in Namespace"]
    Sync3 -->|"Wait Stream Ready"| Nack3["NACK Controller ($JS.API.>)"]
    Nack3 --> JS3["NATS JetStream"]
```

*Note on Combined Edits & Offboarding:* If a single PR modifies **both** `auth` and `jetstream`, it runs **Flow 2 (`Tenancy & Auth`) -> Flow 3 (`JetStream Provisioning`)**. When deleting an entire `tenant.yaml` (**Tenant Offboarding**), execution reverses to **JetStream Prune (`JetStream Provisioning`) -> Account & Secret Prune (`Tenancy & Auth`, `nsc push -P`)**.

### 2.3 Pipeline Actions

| Step | Operation | Capability Needed | Recommended Tool | NATS Connection? | Stage (CI / CD) |
|---|---|---|---|---|---|
| **PR Raised** | App Team (tenant config) or Platform Team (platform config) opens a PR. | Versioned Git PR workflow & diff history | GitHub | No | CI (Trigger) |
| **Schema & Units Check** | Validate tenant YAML syntax, types, units, and consumer-to-stream references. | Offline PR runner (no secrets, no cluster access) | Bash + yq | No | CI |
| **Policy & Diff Guard** | Enforce platform ceilings, quota math, role subject coverage, immutables, and delete checks. | Offline PR runner with git diff (PR vs main) | OPA (Conftest) | No | CI |
| **Human Review & Merge** | Mandatory Platform Team approval before merging PR to main. | Protected branches & CODEOWNERS enforcement | GitHub (CODEOWNERS) | No | CI (Merge Gate) |
| **Post-Merge Diff Routing** | Route by change type: New Tenant (Auth then JetStream), Auth-only, JetStream-only, or Delete (JetStream then Auth). | Post-merge CI orchestrator with diff routing | GitHub Actions | No | CD (Router) |
| **Load Encrypted Store** | Unlock and load persisted nsc keystore into transient runner memory. | Encrypted secrets backend, OIDC auth, mutex lock | Vault | No | CD |
| **Diff Auth & ACL State** | Compare tenant config against nsc JSON and git diff to build idempotent add/edit/--rm/revoke plan. | Offline YAML/JSON diffing | Bash + yq/jq | No | CD |
| **Sign, Mint & Push Claims** | Apply nsc edits, mint .creds, and push signed Account JWTs and revocations live to NATS. | Offline NKey signing & VPC reachability to NATS :4222 (SYS claims) | nsc CLI | Yes (SYS claims) | CD |
| **Sync / Prune Secrets** | Create or update credential Secrets, wait for pod rollout before revoking old user, or delete removed Secrets. | K8s API access (Secrets CRUD, Pod status in tenant ns) | kubectl | No | CD |
| **Render JetStream CRDs** | Render ordered Account, Stream, and Consumer CRDs from tenant config (no keystore access). | Stateless YAML templating with list iteration | Helm | No | CD |
| **Apply / Prune CRDs** | Sync CRDs in dependency order and prune removed resources (protecting Streams with preventDelete). | In-cluster GitOps RBAC (JetStream CRD CRUD) | Argo CD | No | CD |
| **Reconcile JetStream** | Reconcile Streams and Consumers on NATS continuously via control-loop. | K8s CRD watch + NATS :4222 (tenant $JS.API.> only) | NACK | Yes (Tenant JS API) | CD / Runtime |
| **Runtime Pub/Sub & Reload** | Mount credential Secrets, auto-roll pods on rotation, and pub/sub within quotas and ACLs. | Secret-watch pod trigger + K8s NetworkPolicy (:4222 only) | App Pods + Reloader | Yes (App subjects) | Runtime |

---

## 3. Generated Outputs (Current Systems)

### 3.1 Platform Bootstrap Outputs (`platform.yaml` -> `nsc` + Helm)

Executed once by Platform Pipeline on Day-0 (not part of Tenant runs):
```bash
# Driven by platform.yaml -> cluster.*
nsc add operator --name LOCAL_POC --sys
nsc edit operator --account-jwt-server-url nats://127.0.0.1:4222

nsc add user --account SYS --name platform-admin --expiry 90d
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

### 3.2 Tenancy & Auth Outputs (`platform.yaml` + `tenant.yaml` -> `nsc` + Secrets)

#### 1. Tenant Onboarding (`Account` + Scoped Roles)
```bash
# Account & quotas from tenant.yaml -> account.*
nsc add account --name ECOMMERCE
nsc edit account ECOMMERCE \
  --conns 100 --subscriptions 1000 --payload 1048576 \
  --js-disk-storage 1g --js-mem-storage 256m --js-streams 10 --js-consumer 50

# App role from tenant.yaml -> auth.roles[]
nsc edit account ECOMMERCE --sk generate
export ECOM_APP_SK="<GENERATED_APP_A_PUBKEY>"
nsc edit signing-key --account ECOMMERCE --sk "$ECOM_APP_SK" --role orders-service \
  --allow-pub "orders.>" --allow-sub "orders.>" --allow-sub "_INBOX.>" --deny-pub '$SYS.>'

# NACK control role from platform.yaml -> nackProvisioning.*
nsc edit account ECOMMERCE --sk generate
export ECOM_NACK_SK="<GENERATED_NACK_A_PUBKEY>"
nsc edit signing-key --account ECOMMERCE --sk "$ECOM_NACK_SK" --role nack-provisioner \
  --allow-pub '$JS.API.>' --allow-sub "_INBOX.>" --deny-pub '$SYS.>'

nsc validate --all-accounts
nsc push -A
```

#### 2. Client Onboarding (`auth.users[]` + Platform NACK User -> K8s Secrets)
```bash
# App workload user (tenant.yaml -> auth.users[])
nsc add user --account ECOMMERCE --name orders-client -K "$ECOM_APP_SK" --expiry 30d
nsc generate creds -a ECOMMERCE -n orders-client > orders-client.creds
kubectl create secret generic orders-client-creds -n ecommerce \
  --from-file=orders-client.creds=orders-client.creds --dry-run=client -o yaml \
  | kubectl label --local -f - tenant=ecommerce -o yaml | kubectl apply -f -

# NACK provisioner user (platform.yaml -> nackProvisioning.* + metadata.name)
nsc add user --account ECOMMERCE --name nack-ecommerce -K "$ECOM_NACK_SK" --expiry 90d
nsc generate creds -a ECOMMERCE -n nack-ecommerce > nack-ecommerce.creds
kubectl create secret generic nack-ecommerce-creds -n ecommerce \
  --from-file=nack-ecommerce.creds=nack-ecommerce.creds --dry-run=client -o yaml \
  | kubectl label --local -f - tenant=ecommerce -o yaml | kubectl apply -f -
```

Resulting Kubernetes `Secret` shape:
```yaml
apiVersion: v1
kind: Secret
metadata:
  name: orders-client-creds
  namespace: ecommerce
  labels:
    tenant: ecommerce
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

#### 3. Day-2 Change Requests (`Tenancy & Auth`)
```bash
# A. Quota or role ACL update -> edit & push live (--rm removes dropped subjects)
nsc edit account ECOMMERCE --js-disk-storage 2g
nsc edit signing-key --account ECOMMERCE --sk "$ECOM_APP_SK" --role orders-service \
  --allow-pub "returns.>"
# To drop a subject: nsc edit signing-key --account ECOMMERCE --sk "$ECOM_APP_SK" --role orders-service --rm "returns.>"
nsc validate --all-accounts && nsc push -A

# B. Credential rotation -> mint epoch user, update Secret (keep key orders-client.creds),
#    Reloader triggers pod restarts; wait pods Ready using Secret, THEN revoke old user
nsc add user --account ECOMMERCE --name orders-client-20261126 -K "$ECOM_APP_SK" --expiry 30d
nsc generate creds -a ECOMMERCE -n orders-client-20261126 > orders-client.creds
kubectl create secret generic orders-client-creds -n ecommerce \
  --from-file=orders-client.creds=orders-client.creds --dry-run=client -o yaml | kubectl apply -f -
# Wait for Secret-reloader rollout of affected pods -> then revoke previous active user:
# nsc revocations add-user --account ECOMMERCE --name orders-client && nsc push -A

# C. User removal / compromise -> revoke immediately in Resolver + delete K8s Secret
nsc revocations add-user --account ECOMMERCE --name orders-client
nsc push -A
kubectl delete secret orders-client-creds -n ecommerce --ignore-not-found
```

### 3.3 JetStream Provisioning Outputs (`platform.yaml` + `tenant.yaml` -> Helm / Argo CD / NACK)

```yaml
# 1. Account CRD (platform.yaml internalUrl + nackProvisioning; tenant.yaml metadata + account.name)
apiVersion: jetstream.nats.io/v1beta2
kind: Account
metadata:
  name: ecommerce-account
  namespace: ecommerce
  labels:
    tenant: ecommerce
spec:
  name: ECOMMERCE
  servers:
    - nats://nats.default.svc.cluster.local:4222
  creds:
    secret:
      name: nack-ecommerce-creds
    file: nack-ecommerce.creds
---
# 2. Stream CRD (tenant.yaml -> jetstream.streams[0])
apiVersion: jetstream.nats.io/v1beta2
kind: Stream
metadata:
  name: orders-stream
  namespace: ecommerce
  labels:
    tenant: ecommerce
spec:
  name: ORDERS
  subjects:
    - "orders.*"
  storage: file
  replicas: 3
  retention: limits
  maxAge: 72h
  maxMsgs: 10000
  maxBytes: 268435456
  discard: old
  preventDelete: true
  account: ecommerce-account
---
# 3. Consumer CRD (tenant.yaml -> jetstream.consumers[0] + platform.yaml consumerPreventDelete)
apiVersion: jetstream.nats.io/v1beta2
kind: Consumer
metadata:
  name: order-processor
  namespace: ecommerce
  labels:
    tenant: ecommerce
spec:
  streamName: ORDERS
  durableName: order-processor
  deliverPolicy: all
  ackPolicy: explicit
  ackWait: 30s
  maxDeliver: 5
  filterSubject: "orders.created"
  preventDelete: false
  account: ecommerce-account
```

Apply in dependency order (`Account -> Stream [Ready] -> Consumer`):
```bash
kubectl apply -f 01-account.yaml
kubectl apply -f 03-stream.yaml
kubectl wait --for=condition=Ready stream/orders-stream -n ecommerce --timeout=60s
kubectl apply -f 04-consumer.yaml
```

---

## 4. Edge Cases & Guardrails

| Edge Case | Impact & Guardrail |
|---|---|
| **Concurrent `Tenancy & Auth` runs** | - *Impact:* Simultaneous tenant PRs overwrite each other's newly minted keys in the `nsc` keystore snapshot.<br>- *Guardrail:* Enforce a single-writer CI `mutex` lock on the keystore or shard keystores per account. |
| **Partial `Tenancy & Auth` failure or stale ACLs/Secrets** | - *Impact:* Retries hit imperative `nsc add` errors, `--allow-*` leaves removed subjects behind, and renamed `k8sSecret`s orphan old Secrets.<br>- *Guardrail:* Run idempotent state checks before add/edit, diff removals with `--rm`, and prune Secrets by `tenant=<name>` label. |
| **Mid-flight Signing Key or `.creds` rotation** | - *Impact:* Deleting an SK (`--rm-sk`) or revoking the old user before pods/NACK reload the new Secret causes immediate `Authorization Violation`.<br>- *Guardrail:* Keep overlapping SKs and enforce `mint epoch user -> update Secret -> wait Reloader rollout -> revoke old user`. |
| **Cross-section mismatch on single-section PR** | - *Impact:* Auth-only quota shrink (`jsDisk`) breaks existing Streams; JetStream-only new Stream subjects lack `auth.roles` permissions.<br>- *Guardrail:* Cross-validate the full `tenant.yaml` against `platform.yaml` ceilings on every PR and check live `nats account info` usage before shrinking quotas. |
| **Mutating immutable identity or JetStream fields** | - *Impact:* Renaming `metadata.name`/`namespace` or `account.name` orphans Secrets/CRDs or `/data/<AccountID>`; editing `Stream.storage` or `Consumer.filterSubject` stalls NACK in `Errored`.<br>- *Guardrail:* Block immutable edits (per `platform.yaml.policyGuardrails.immutableFields`) and gate CD on `kubectl wait --for=condition=Ready`. |
| **Deletion / rename leaks or wipes NATS state** | - *Impact:* Removing a Stream wipes data; plain `kubectl apply` or in-place `durableName` edits leak Consumers; deleting Account before CRDs traps finalizers.<br>- *Guardrail:* Set `preventDelete: true` on Streams + Platform review, GitOps `prune: true` (`tenant=<name>`) + 1-to-1 `metadata.name` + `preventDelete: false` on Consumers, and reverse order (`JetStream Prune -> Account & Secrets Prune`) on offboarding. |
| **Long-lived pod / NACK `.creds` expiry** | - *Impact:* Workloads cache `.creds` in memory past `expiry` (`30d`/`90d`) and fail unexpectedly on reconnect.<br>- *Guardrail:* Auto-rotate Secrets ahead of expiry (`platform.yaml.policyGuardrails.rotateBeforeDays`) with `secretReloader: true` restarting affected pods/NACK. |
| **`platform.yaml` NACK/URL change skews live tenants** | - *Impact:* Changing `internalUrl` or `nackProvisioning` in `platform.yaml` leaves existing tenants on old rendered bindings until re-synced.<br>- *Guardrail:* Platform pipeline fans out re-render/sync across all `tenants/*/tenant.yaml` when `nackProvisioning` or `internalUrl` changes. |
| **Out-of-band `nsc` or SDK drift outside Git** | - *Impact:* NACK does not heal manual `nsc` edits and never sweeps SDK-created Consumers.<br>- *Guardrail:* Restrict `SO...`/`SA...` seeds to CI, keep `$JS.API.>` off app roles, and run periodic drift audits. |
