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

**Cluster Capacity Rule**: Sum of `(account max_file / 3)` across all accounts in `nats-values.yaml` must stay `<= 178Gi` (`85%` of `210Gi` `config.jetstream.fileStore.maxSize`).

---

## 2. Account Operations

### 2.1 Create

Onboards a new tenant account `<ACCOUNT>` (lowercase slug `<account>`) across `nats-values.yaml` quotas, tenant users ([User Management](user.md#21-create)), and the NACK `Account` CRD.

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
Add the bounded JetStream quota shell under `config.merge.accounts` (leave `users:` to Step 2):

```yaml
      <ACCOUNT>:
        jetstream:
          max_memory: 0
          max_file: << <CLUSTER_GB>GB >>
          max_streams: <MAX_STREAMS>
          max_consumers: <MAX_CONSUMERS>
        users: []
```

#### Step 2: Provision Tenant Users, Secrets & AuthZ via User Management
Before deploying the account or applying NACK CRDs, create `<account>-platform-user` (required by the NACK `Account` CRD) and `<account>-app-user` with their Kubernetes Secrets, `container.env` variables, and SBAC `allow`/`deny` ACLs by following [User Create](user.md#21-create).

Validate rendered manifests and deploy the Helm update (only needed here if not already deployed at the end of `User Create`):

```bash
helm template nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml | kubectl apply -n nats --dry-run=server -f -
```

```bash
helm upgrade nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml --wait
```

#### Step 3: Create & Apply NACK `Account` CRD
Copy [deploy/k8s/nack/defaults/01-default.account.yaml](../../deploy/k8s/nack/defaults/01-default.account.yaml) to `deploy/k8s/nack/tenants/<account>/account.yaml` (`metadata.name: <account>`, `spec.name: <ACCOUNT>`, `spec.user.secret.name: <account>-platform-auth`), then apply and wait for readiness:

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
Expected: JetStream enabled with exact `Max File`, `Max Streams`, and `Max Consumers` matching `nats-values.yaml`.

#### Rollback
Remove the newly created tenant resources in reverse order (`Account` CRD -> User Secrets/contexts via [User Delete](user.md#23-delete) -> `nats-values.yaml` Helm rollback):
```bash
kubectl delete -n nats -f deploy/k8s/nack/tenants/<account>/account.yaml --ignore-not-found
```

```bash
helm rollback nats <PREV_REVISION> -n nats --wait
```

---

### 2.2 Update

Modifies an existing tenant account's JetStream quotas (`max_file`, `max_streams`, `max_consumers`, `max_memory`) in `nats-values.yaml` or updates its NACK `Account` CRD connection/TLS fields. For AuthZ permission changes or password rotation, use [User Update](user.md#22-update).

#### Pre-Check
```bash
nats --context nats-<account>-platform-user-ctx account info
```
Expected: Current stream/storage usage is below the target new quota ceiling (`Max File` / `Max Streams` / `Max Consumers` cannot undercut existing usage).

```bash
nats --context nats-sys-user-ctx server report jetstream
```
Expected: Sufficient cluster `fileStore` capacity remains if increasing `max_file`.

#### Update `nats-values.yaml` & Reload Live
Edit `config.merge.accounts.<ACCOUNT>.jetstream` in `deploy/k8s/nats/dev-values/nats-values.yaml`, validate, commit, and upgrade:

```bash
helm template nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml | kubectl apply -n nats --dry-run=server -f -
```

```bash
helm upgrade nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml --wait
```
*(Changing only `config.merge` updates `ConfigMap/nats-config`, triggering `reloader` to send `SIGHUP` for zero-downtime live reload without restarting pods.)*

If you also changed NACK `Account` CRD settings (`servers` or `tls`), apply the updated manifest:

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
Expected: Updated JetStream quotas reflected immediately.

#### Rollback
Revert `nats-values.yaml` (or roll back the Helm revision) and restore the previous `Account` CRD if modified (purge/trim streams before lowering `max_file` back if usage already exceeded the older ceiling):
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
```bash
nats --context nats-<account>-platform-user-ctx stream ls
```
Expected: Confirmed all listed streams are approved for permanent deletion (Backup & Restore are deferred in Phase 1 per [Scope](../scope.md); deleted data cannot be recovered).

```bash
kubectl get consumers,streams,accounts -n nats
```
Expected: Inventory of all CRDs bound to `<account>`.

#### Step 1: Delete NACK CRDs (Order: Consumer -> Stream -> Account)
Delete all tenant `Consumer` and `Stream` CRDs first so NACK removes the underlying JetStream objects while `<account>-platform-user` still has access, then delete `account/<account>`:

```bash
kubectl delete -n nats -f deploy/k8s/nack/tenants/<account>/consumers/ -f deploy/k8s/nack/tenants/<account>/streams/
```

```bash
nats --context nats-<account>-platform-user-ctx stream ls
```
Expected: `No Streams defined`.

```bash
kubectl delete -n nats -f deploy/k8s/nack/tenants/<account>/account.yaml
```

#### Step 2: Clean Up Users, Secrets & Account Block
1. Clean up `<account>-platform-user` and `<account>-app-user` Secrets, `container.env` keys, and CLI contexts per [User Delete](user.md#23-delete).
2. Remove `config.merge.accounts.<ACCOUNT>` from `deploy/k8s/nats/dev-values/nats-values.yaml`, validate, commit, and apply:

```bash
helm template nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml | kubectl apply -n nats --dry-run=server -f -
```

```bash
helm upgrade nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml --wait
```

#### Verify
```bash
nats --context nats-sys-user-ctx server report accounts
```
Expected: `<ACCOUNT>` no longer appears in the active account report.

```bash
kubectl get pods,accounts -n nats
```
Expected: `3` `nats` pods (`2/2`) and `nack` (`1/1`) healthy with `account/<account>` removed.

#### Rollback
**Data and deleted Secrets cannot be rolled back** once `Stream` CRDs, user Secrets, and `nats-values.yaml` entries are removed (Backup & Restore are deferred in Phase 1 per [Scope](../scope.md)). To re-create an empty tenant schema later, follow [2.1 Create](#21-create) with newly issued credentials.
