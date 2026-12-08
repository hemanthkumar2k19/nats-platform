# Account Management

Standard Helm, NACK, and NATS-guided procedures for tenant account lifecycle operations (`Create`, `Update`, `Delete`). Ensure [Overview](overview.md) prerequisites and `nats-sys-user-ctx` CLI context ([Installation Step 4](../installation.md#step-4-set-up-nlb-endpoint--cli-contexts)) are active first, and follow [User & Permissions Guide](../platform-guides/user.md) for RBAC rules.

> **Mode Note**: This deployment uses static `nats.conf` accounts managed in `deploy/k8s/nats/dev-values/nats-values.yaml` paired with NACK `Account` CRDs (`--control-loop`). Do **not** run `nats account add` (decentralized JWT mode only).

---

## 1. Naming & Resource Budget

| Resource / Parameter | Convention / Rule | Default Example |
| --- | --- | --- |
| NATS Account Name | `<ACCOUNT>` (`UPPERCASE_SNAKE_CASE`; `$SYS` reserved) | `DEFAULT` |
| NACK Account CRD (`metadata.name`) | `<account>-account` (lowercase) | `default-account` |
| Broker Auth Secret | `nats-auth-secret` (all `container.env` keys) | `sys-password`, `platform-password`, `app-password` |
| NACK / Workload Secrets | `<account>-platform-auth`, `<account>-app-auth` | `default-platform-auth`, `default-app-auth` |
| JetStream File Quota | `max_file: << <CLUSTER_GB>GB >>` (`R=3` cluster-wide = `3x` per-node) | `180GB` (`60GB`/node inside `210Gi` `fileStore.maxSize`) |

**Cluster Capacity Rule**: Sum of `(account max_file / 3)` across all accounts in `nats-values.yaml` must stay `<= 178Gi` (`85%` of `210Gi` `config.jetstream.fileStore.maxSize`).

---

## 2. Account Operations

### 2.1 Create

Onboards a new tenant account `<ACCOUNT>` (lowercase slug `<account>`, env prefix `<ACCOUNT_UPPER>`) end-to-end across Kubernetes Secrets, `nats-values.yaml`, NACK `Account` CRD, and NATS CLI contexts.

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
Expected: Healthy JetStream cluster quorum and sufficient unused `fileStore` headroom for the new account quota.

#### Step 1: Provision Kubernetes Auth Secrets
Export strong passwords for the new account's `Platform User` and `Application User`, add their keys to `nats-auth-secret`, and create standalone NACK/app Secrets (keep declarative copies in Vault/ESO for shared environments):

```bash
export NATS_NEW_PLATFORM_PASSWORD="<set-strong-platform-password>"
```

```bash
export NATS_NEW_APP_PASSWORD="<set-strong-app-password>"
```

```bash
kubectl patch secret nats-auth-secret -n nats -p '{"stringData":{"<account>-platform-password":"'"${NATS_NEW_PLATFORM_PASSWORD}"'","<account>-app-password":"'"${NATS_NEW_APP_PASSWORD}"'"}}'
```

```bash
kubectl create secret generic <account>-platform-auth -n nats --from-literal=user="<account>-platform-user" --from-literal=password="${NATS_NEW_PLATFORM_PASSWORD}"
```

```bash
kubectl create secret generic <account>-app-auth -n nats --from-literal=user="<account>-app-user" --from-literal=password="${NATS_NEW_APP_PASSWORD}"
```

#### Step 2: Update `deploy/k8s/nats/dev-values/nats-values.yaml`
Add the two environment variables under `container.env`:

```yaml
    NATS_<ACCOUNT_UPPER>_PLATFORM_PASSWORD:
      valueFrom:
        secretKeyRef:
          name: nats-auth-secret
          key: <account>-platform-password
    NATS_<ACCOUNT_UPPER>_APP_PASSWORD:
      valueFrom:
        secretKeyRef:
          name: nats-auth-secret
          key: <account>-app-password
```

Add the new account block under `config.merge.accounts` following [User & Permissions Guide](../platform-guides/user.md#4-permission-profiles) (bounded JetStream limits + `<account>-platform-user` and `<account>-app-user` SBAC rules + approved business subjects):

```yaml
      <ACCOUNT>:
        jetstream:
          max_memory: 0
          max_file: << <CLUSTER_GB>GB >>
          max_streams: <MAX_STREAMS>
          max_consumers: <MAX_CONSUMERS>
        users:
          - user: <account>-platform-user
            password: << $NATS_<ACCOUNT_UPPER>_PLATFORM_PASSWORD >>
            permissions:
              publish:
                allow:
                  - "$JS.API.STREAM.>"
                  - "$JS.API.CONSUMER.>"
                  - "$JS.API.ACCOUNT.>"
                  - "$JS.API.INFO"
                  - "_INBOX.>"
                  - "<account>.>"
                deny:
                  - "$JS.API.ACCOUNT.PURGE"
                  - "$JS.API.STREAM.MSG.DELETE.>"
                  - "$JS.API.META.>"
                  - "$JS.API.SERVER.>"
                  - "$SYS.>"
              subscribe:
                allow:
                  - "_INBOX.>"
                deny:
                  - "$SYS.>"
          - user: <account>-app-user
            password: << $NATS_<ACCOUNT_UPPER>_APP_PASSWORD >>
            permissions:
              publish:
                allow:
                  - "<approved-business-subjects>"
                  - "$JS.API.CONSUMER.MSG.NEXT.<STREAM>.<CONSUMER>"
                  - "$JS.ACK.<STREAM>.<CONSUMER>.>"
                  - "$JS.API.CONSUMER.INFO.<STREAM>.<CONSUMER>"
                  - "$JS.API.STREAM.INFO.<STREAM>"
                  - "$JS.API.STREAM.MSG.GET.<STREAM>"
                  - "$JS.API.DIRECT.GET.<STREAM>.>"
                deny:
                  # Copy full JetStream admin deny list from DEFAULT/default-app-user
                  - "$JS.API.STREAM.CREATE.>"
                  - "$JS.API.STREAM.UPDATE.>"
                  - "$JS.API.STREAM.DELETE.>"
                  - "$JS.API.STREAM.PURGE.>"
                  - "$JS.API.STREAM.MSG.DELETE.>"
                  - "$JS.API.STREAM.SNAPSHOT.>"
                  - "$JS.API.STREAM.RESTORE.>"
                  - "$JS.API.STREAM.LIST"
                  - "$JS.API.STREAM.NAMES"
                  - "$JS.API.CONSUMER.CREATE.>"
                  - "$JS.API.CONSUMER.DELETE.>"
                  - "$JS.API.CONSUMER.PAUSE.>"
                  - "$JS.API.CONSUMER.LIST.>"
                  - "$JS.API.CONSUMER.NAMES.>"
                  - "$JS.API.*.LEADER.STEPDOWN.>"
                  - "$JS.API.*.PEER.>"
                  - "$JS.API.META.>"
                  - "$JS.API.SERVER.>"
                  - "$JS.API.ACCOUNT.>"
                  - "$SYS.>"
              subscribe:
                allow:
                  - "<approved-business-subjects>"
                  - "_INBOX.>"
                deny:
                  - "$SYS.>"
```

Validate rendered manifests, commit changes, and deploy:

```bash
helm template nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml | kubectl apply -n nats --dry-run=server -f -
```

```bash
helm upgrade nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml --wait
```
*(Because adding `container.env` modifies the StatefulSet Pod spec, Kubernetes performs a rolling restart (`2 -> 1 -> 0` with `PDB maxUnavailable: 1` and LDM) so every broker picks up the new environment variables. During rollout, un-restarted pods may log a transient `reloader` warning until they restart; to avoid transient warnings completely, deploy `container.env` first and `config.merge.accounts.<ACCOUNT>` second.)*

#### Step 3: Create & Apply NACK `Account` CRD
Copy [deploy/k8s/nack/defaults/01-account.yaml](../../deploy/k8s/nack/defaults/01-account.yaml) for the new tenant (`metadata.name: <account>-account`, `spec.name: <ACCOUNT>`, `spec.user.secret.name: <account>-platform-auth`), then apply and wait for NACK readiness:

```bash
kubectl apply -n nats -f <account>-account.yaml
```

```bash
kubectl wait --for=condition=Ready account/<account>-account -n nats --timeout=60s
```

#### Step 4: Verify End-to-End via `nats` CLI
Ensure port-forward (`kubectl port-forward -n nats svc/nats-svc 4222:4222 &`) is running, save the tenant platform CLI context, and confirm quotas:

```bash
nats context save nats-<account>-platform-user-ctx --server="nats://127.0.0.1:4222" --user="<account>-platform-user" --password="${NATS_NEW_PLATFORM_PASSWORD}"
```

```bash
nats --context nats-sys-user-ctx server report accounts
```
Expected: `<ACCOUNT>` listed alongside `$SYS` and `DEFAULT`.

```bash
nats --context nats-<account>-platform-user-ctx account info
```
Expected: JetStream enabled with exact `Max File`, `Max Streams`, and `Max Consumers` matching `nats-values.yaml`.

#### Rollback
Remove the newly created tenant resources in strict reverse order (`Account` CRD -> `nats-values.yaml` -> Secrets):
```bash
kubectl delete -n nats -f <account>-account.yaml --ignore-not-found
```

```bash
helm rollback nats <PREV_REVISION> -n nats --wait
```

```bash
kubectl delete secret <account>-platform-auth <account>-app-auth -n nats --ignore-not-found
```

```bash
kubectl patch secret nats-auth-secret -n nats --type=json -p='[{"op":"remove","path":"/data/<account>-platform-password"},{"op":"remove","path":"/data/<account>-app-password"}]'
```

```bash
nats context rm nats-<account>-platform-user-ctx -f
```

---

### 2.2 Update

Modifies an existing tenant account's JetStream quotas (`max_file`, `max_streams`, `max_consumers`, `max_memory`) in `nats-values.yaml` or updates its NACK `Account` CRD connection/TLS fields.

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
kubectl apply -n nats -f <account>-account.yaml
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
Revert `nats-values.yaml` (or roll back the Helm revision) and restore the previous `Account` CRD if modified (if streams already grew above the older `max_file`, trim/purge streams before lowering quotas back):
```bash
helm rollback nats <PREV_REVISION> -n nats --wait
```

```bash
kubectl apply -n nats -f <account>-account.yaml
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
Expected: Confirmed safe to permanently delete all listed streams (back up data first if required).

```bash
kubectl get consumers,streams,accounts -n nats
```
Expected: Inventory of all CRDs bound to `<account>-account`.

#### Step 1: Delete NACK CRDs (Order: Consumer -> Stream -> Account)
Delete all tenant `Consumer` and `Stream` CRDs first so NACK deletes the underlying JetStream objects while `<account>-platform-user` still has NATS access, then delete `<account>-account`:

```bash
kubectl delete -n nats -f <tenant-consumers>.yaml -f <tenant-streams>.yaml
```

```bash
nats --context nats-<account>-platform-user-ctx stream ls
```
Expected: `No Streams defined`.

```bash
kubectl delete -n nats -f <account>-account.yaml
```

#### Step 2: Remove Account & Env Vars from `nats-values.yaml`
Remove `config.merge.accounts.<ACCOUNT>` and its `NATS_<ACCOUNT_UPPER>_*_PASSWORD` entries from `container.env` in `deploy/k8s/nats/dev-values/nats-values.yaml`, validate, commit, and apply:

```bash
helm template nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml | kubectl apply -n nats --dry-run=server -f -
```

```bash
helm upgrade nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml --wait
```

#### Step 3: Clean Up Secrets & Local CLI Contexts
Delete the tenant Secrets and remove the obsolete keys from `nats-auth-secret` and local `nats` CLI contexts:

```bash
kubectl delete secret <account>-platform-auth <account>-app-auth -n nats
```

```bash
kubectl patch secret nats-auth-secret -n nats --type=json -p='[{"op":"remove","path":"/data/<account>-platform-password"},{"op":"remove","path":"/data/<account>-app-password"}]'
```

```bash
nats context rm nats-<account>-platform-user-ctx -f
```

```bash
nats context rm nats-<account>-app-user-ctx -f
```

#### Verify
```bash
nats --context nats-sys-user-ctx server report accounts
```
Expected: `<ACCOUNT>` no longer appears in the active account report.

```bash
kubectl get pods,accounts -n nats
```
Expected: `3` `nats` pods (`2/2`) and `nack` (`1/1`) healthy with `<account>-account` removed.

#### Rollback
Once `Stream` CRDs and `nats-values.yaml` entries are deleted, persisted account messages cannot be recovered without a prior `nats stream backup`. To rebuild the account schema from Git, roll back `nats-values.yaml` (`helm rollback nats <PREV_REVISION> -n nats --wait`), recreate Secrets from Vault/backup, and re-apply `<account>-account.yaml` and stream/consumer CRDs.
