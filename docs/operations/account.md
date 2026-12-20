# Account Management

Standard Helm, NACK, and NATS-guided procedures for tenant account lifecycle operations (`Create`, `Update`, `Delete`). Ensure [Overview](overview.md) prerequisites and `nats-sys-user-ctx` CLI context ([Optional Workstation CLI Setup](../installation.md#optional-external-nlb--workstation-cli-contexts)) are active first, and follow [Account Standards](../platform-guides/account.md) for quota math.

> **Scope Boundary (Account vs User)**:
> - **This SOP (`Account Management`)** owns account isolation (`<ACCOUNT>`), JetStream resource quotas (`max_memory`, `max_file`, `max_streams`, `max_consumers`), and NACK `Account` CRDs.
> - **[User Management](user.md)** (backed by [User Standards](../platform-guides/user.md)) is the single source of truth for all **AuthN** (`Secret`, `container.env`, CLI contexts) and **AuthZ** (`users:` `allow`/`deny` SBAC permissions). Do not duplicate user ACL blocks here.
> - **Mode Note**: This deployment uses static `nats.conf` accounts managed in `deploy/k8s/nats/dev-values/nats-values.yaml` paired with NACK `Account` CRDs (`--control-loop`). Do **not** run `nats account add`.

---

## 1. Naming & Resource Budget

| Resource / Parameter | Convention / Rule | Default Example |
| --- | --- | --- |
| NATS Account Name (`spec.name`) | `<ACCOUNT>` (`UPPERCASE_SNAKE_CASE`; `$SYS` reserved) | `DEFAULT` |
| NACK Account CRD (`metadata.name`) | `<account>` (lowercase domain slug, no `-account` suffix for tenants) | `default-account` |
| Tenant CRD File Path | `deploy/k8s/nack/tenants/<account>/account.yaml` | `deploy/k8s/nack/defaults/01-default.account.yaml` |
| JetStream File Quota | `max_file: << <CLUSTER_GB>GB >>` (`R=3` cluster-wide = `3x` per-node) | `180GB` (`60GB`/node inside `210Gi` `fileStore.maxSize`) |

**Cluster Capacity Rule**: Sum of `(account max_file / 3)` across all accounts in `nats-values.yaml` must stay `<= 178Gi` (`85%` of `210Gi` `config.jetstream.fileStore.maxSize`, rounded down). Recalculate after approved storage expansion.

---

## 2. Account Operations

### 2.1 Create

Onboards a new tenant account `<ACCOUNT>` (lowercase slug `<account>`) across `nats-values.yaml` quotas, Platform User ([User Management](user.md#21-create)), and the NACK `Account` CRD.

#### Pre-Check
```bash
git pull
```
Expected: Local repository clean and synced with target branch.

```bash
kubectl get nodes,pods -n nats
```
Expected: `3` `nats` pods (`2/2`), `1` `nack` pod (`1/1`), and `1` `nats-surveyor` pod (`1/1`) in `Running` state.

```bash
nats --context nats-sys-user-ctx server report jetstream
```
Expected: Healthy JetStream cluster quorum and sufficient unused `fileStore` headroom (`<= 178Gi` total allocated).

#### Step 1: Define Account Quota Block in `deploy/k8s/nats/dev-values/nats-values.yaml`
Prepare the bounded JetStream quota shell under `config.merge.accounts` (leave `users:` to Step 2). Deploy it only after the Platform User env-only rollout has completed:

```yaml
      <ACCOUNT>:
        jetstream:
          max_memory: 0
          max_file: << <CLUSTER_GB>GB >>
          max_streams: <MAX_STREAMS>
          max_consumers: <MAX_CONSUMERS>
        users: []
```

#### Step 2: Bootstrap Platform User and Deploy Account

Follow [User Create](user.md#21-create) Option 1 in Account bootstrap mode. Prepare only `<account>-platform-user`, its broker and role Secrets, environment variable and permission profile; stage the environment variable before deploying the account quota and user configuration together. Confirm the static account exists and Platform User authenticates before applying the Account CR. Application Users are provisioned later, after applicable Streams and Consumers are ready (see [Resource Lifecycle](../platform-guides/resource.md)).

#### Step 3: Create & Apply NACK `Account` CRD
Check the Account CR name is unused. Copy [deploy/k8s/nack/defaults/01-default.account.yaml](../../deploy/k8s/nack/defaults/01-default.account.yaml) to `deploy/k8s/nack/tenants/<account>/account.yaml` (`metadata.name: <account>`, `spec.name: <ACCOUNT>`, `spec.user.secret.name: <account>-platform-auth`), then dry-run, apply and wait for readiness:

```bash
kubectl apply -n nats --dry-run=server -f deploy/k8s/nack/tenants/<account>/account.yaml
```

```bash
kubectl apply -n nats -f deploy/k8s/nack/tenants/<account>/account.yaml
```

```bash
kubectl wait --for=condition=Ready account/<account> -n nats --timeout=60s
```

#### Verify
```bash
nats --context nats-sys-user-ctx server report accounts
```
Expected: `<ACCOUNT>` listed alongside `$SYS` and `DEFAULT`.

```bash
nats --context nats-<account>-platform-user-ctx account info
```
Expected: JetStream enabled with the exact `Max File`, `Max Streams`, and effective Consumer limit matching `nats-values.yaml`. Record the aggregate admitted Consumer commitment separately.

#### Rollback
If no dependent resources have been created, delete the new Account CR, restore the recorded pre-bootstrap Helm revision and Git configuration, confirm the account is absent, and remove the new Platform User Secrets/key and context following User Create rollback cleanup. If dependencies exist, follow the retirement workflow first:
```bash
kubectl delete -n nats -f deploy/k8s/nack/tenants/<account>/account.yaml --ignore-not-found
```

Restore the recorded pre-bootstrap chart and values using [staged broker rollout](overview.md#staged-broker-rollout). Verify account absence before removing Secret references.

---

### 2.2 Update

Modifies an existing tenant account's JetStream quotas (`max_file`, `max_streams`, `max_consumers` (`max_memory` remains 0)) in `nats-values.yaml` or updates its approved NACK `Account` CR connection settings within the Phase 1 plaintext scope. For AuthZ permission changes or password rotation, use [User Update](user.md#22-update).

#### Pre-Check
```bash
nats --context nats-<account>-platform-user-ctx account info
```
Expected: Current stream/storage usage and each Stream's Consumer count fit the proposed broker limits. The revised aggregate Consumer commitment must also fit existing usage and registered child commitments.

```bash
nats --context nats-sys-user-ctx server report jetstream
```
Expected: Sufficient cluster `fileStore` capacity remains if increasing `max_file`. Check both committed child limits (including replicas) and live usage; follow parent/child quota change order in [Resource Lifecycle](../platform-guides/resource.md#4-resource-change-flow).

#### Update `nats-values.yaml` & Reload Live
Edit `config.merge.accounts.<ACCOUNT>.jetstream` in `deploy/k8s/nats/dev-values/nats-values.yaml`, validate, commit, and upgrade:

```bash
helm template nats "$NATS_CHART" -n nats "${NATS_VALUES_ARGS[@]}" "${NATS_ROLLOUT_ARGS[@]}" | kubectl apply -n nats --dry-run=server -f -
```

```bash
helm upgrade nats "$NATS_CHART" -n nats "${NATS_VALUES_ARGS[@]}" "${NATS_ROLLOUT_ARGS[@]}" --wait
```
*(Changing only `config.merge` updates `ConfigMap/nats-config`, triggering `reloader` to send `SIGHUP` for zero-downtime live reload without restarting pods.)*

If you also changed approved NACK `Account` CR connection settings (`servers`), apply the updated manifest:

```bash
kubectl apply -n nats -f deploy/k8s/nack/tenants/<account>/account.yaml
```

#### Verify
```bash
kubectl logs -n nats nats-0 -c reloader --tail=20
```
Expected: Clean `SIGHUP` config reload log with zero errors.

```bash
nats --context nats-<account>-platform-user-ctx account info
```
Expected: Updated JetStream quotas reflected on every broker after reload. If the Account CR changed, verify [current-generation readiness](overview.md#nack-current-generation-readiness).

#### Rollback
Revert `nats-values.yaml` (or roll back the Helm revision) and restore the previous `Account` CRD if modified (if usage exceeds the previous ceiling, stop and obtain a separately approved capacity or data-retirement plan before lowering it):
```bash
helm rollback nats <PREV_REVISION> -n nats --wait
```

```bash
kubectl apply -n nats -f deploy/k8s/nack/tenants/<account>/account.yaml
```

---

### 2.3 Delete

Decommissions a tenant account `<ACCOUNT>` safely. **Rules**:
- Never delete `$SYS`.
- Keep `DEFAULT` (`default-account`) for reference/smoke-testing.
- Always delete NACK `Consumer`, `Stream`, and `Account` CRDs **before** removing the account from `nats-values.yaml` so JetStream streams are cleaned up and NACK does not crash-loop on invalid credentials.

#### Pre-Check

Follow [Resource Decommissioning](../platform-guides/resource.md#5-resource-decommissioning). Inventory all users in the account's Helm values, their workload namespaces, Secrets and contexts, plus live connections and all Streams/Consumers. Match the NACK `spec.account` to the Account CR name. Obtain approval from every affected owner, stop their workloads and record irreversible data-loss acceptance. Keep NACK and the Platform User available until all dependent CRs are removed.

```bash
nats --context nats-<account>-platform-user-ctx stream ls
```

```bash
kubectl get consumers,streams,accounts -n nats -o yaml
```

#### Step 1: Revoke Application Access and Retire Consumers

Revoke obsolete Application User access according to [User Delete](user.md#23-delete) or the ACL update procedure. Delete each approved Consumer using [Consumer Delete](consumer.md#23-delete). Verify all tenant Consumers are absent from Kubernetes and JetStream before continuing.

#### Step 2: Retire Streams and Account CR

Delete each Stream using [Stream Delete](stream.md#23-delete). Verify no tenant Streams remain in Kubernetes or JetStream:

```bash
nats --context nats-<account>-platform-user-ctx stream ls
```

```bash
kubectl delete -n nats -f deploy/k8s/nack/tenants/<account>/account.yaml --wait=true
```

#### Step 3: Remove Static Account and Platform User

First remove the complete account block from `nats-values.yaml`, validate, commit and apply with active overlays (see [Overview](overview.md)). Verify actual Platform User rejection. Then remove its remaining environment variable, set `NATS_ROLLOUT_ARGS` and repeat validation/deployment using the staged rollout. Wait for broker convergence before removing the Platform User Secret/key and context using the Secret cleanup in [User Delete](user.md#23-delete). Verify the actual retiring credentials are rejected on all brokers before cleaning up Secrets. Remove tenant manifests from Git after successful deletion.

```bash
helm template nats "$NATS_CHART" -n nats "${NATS_VALUES_ARGS[@]}" "${NATS_ROLLOUT_ARGS[@]}" | kubectl apply -n nats --dry-run=server -f -
```

```bash
helm upgrade nats "$NATS_CHART" -n nats "${NATS_VALUES_ARGS[@]}" "${NATS_ROLLOUT_ARGS[@]}" --wait
```

#### Verify

```bash
nats --context nats-sys-user-ctx server report accounts
```

```bash
kubectl get pods,accounts,streams,consumers -n nats
```

Expected: Account and dependent resources absent; all remaining tenants, brokers and helpers healthy; every retired user credential rejected and associated Secret removed.

#### Rollback

Before destructive deletion, recover using recorded revisions and approved credentials. After deleting Streams or Consumers, restoring manifests creates resources without their former data or cursor state. Issue fresh credentials if deleted; follow [2.1 Create](#21-create) for an approved new tenant.
