# User Management

Standard Helm, Kubernetes Secret, and NATS-guided procedures for user lifecycle operations (`Create`, `Update`, `Delete`) inside existing accounts. Ensure [Overview](overview.md) prerequisites and `nats-sys-user-ctx` CLI context ([Optional Workstation CLI Setup](../installation.md#optional-external-nlb--workstation-cli-contexts)) are active first, and follow [User & Permissions Guide](../platform-guides/user.md) for naming, roles, and SBAC rules.

> **Scope Boundary (`User` vs `Account`)**:
> - **This SOP (`User Management`)** is the single source of truth for **Authentication** (`Secret`, `container.env`, CLI contexts) and **Authorization / SBAC Permissions** (`users:` `allow`/`deny` profiles). Account JetStream quotas and NACK `Account` CRDs live in [Account Management](account.md).
> - **Mode Note**: Users are defined statically in `deploy/k8s/nats/dev-values/nats-values.yaml` (`config.merge.accounts.<ACCOUNT>.users`) with passwords injected from `nats-auth-secret` via `container.env`. `sys-user` (`$SYS`) is managed during [Day-0 Installation](../installation.md) and must never be removed.

---

## 1. Naming & Role Rules

| Role Type | Naming Convention | Auth Secret(s) | CLI Context |
| --- | --- | --- | --- |
| **System User (`$SYS`)** | `sys-user` | `nats-auth-secret` (`sys-password`) | `nats-sys-user-ctx` |
| **Platform User** | `<account>-platform-user` | `nats-auth-secret` + `<account>-platform-auth` | `nats-<account>-platform-user-ctx` |
| **Application User** | `<account>-app-user` or `<service>-app-user` | `nats-auth-secret` + `<service>-app-auth` | `nats-<username>-ctx` |

**Policy Guardrails** (from [User & Permissions Standards](../platform-guides/user.md#21-pre-approval-guardrails)):
- **Management APIs + approved business topics only**: Never grant `>` wildcard publish/subscribe across all subjects.
- **Durable NACK consumers only**: Deny `$JS.API.CONSUMER.CREATE.>` for all Application Users (no ephemeral or `OrderedConsumer` patterns).
- **Mandatory `deny` blocks**: Explicit `deny` overrides are required on both Platform Users and Application Users.

---

## 2. User Operations

### 2.1 Create

Adds a new user `<username>` (e.g., `<service>-app-user`, env var `NATS_<USER_UPPER>_PASSWORD`) into an existing tenant account `<ACCOUNT>`.

#### Pre-Check
```bash
git pull
```
Expected: Local repository clean and synced with target branch.

```bash
nats --context nats-sys-user-ctx server report accounts
```
Expected: Target account `<ACCOUNT>` exists and is active.

```bash
kubectl get streams,consumers -n nats
```
Expected: For an Application User, the target NACK `Stream` and durable `Consumer` are already provisioned (`Ready=True`).

#### Step 1: Provision Password Secrets
Generate a strong password, add `<username>-password` to `nats-auth-secret`, and create the standalone app/platform Secret:

```bash
export NATS_NEW_USER_PASSWORD="<set-strong-user-password>"
```

```bash
kubectl patch secret nats-auth-secret -n nats -p '{"stringData":{"<username>-password":"'"${NATS_NEW_USER_PASSWORD}"'"}}'
```

```bash
kubectl create secret generic <role-auth-secret> -n nats --from-literal=user="<username>" --from-literal=password="${NATS_NEW_USER_PASSWORD}"
```
*(Use `<account>-platform-auth` for a Platform User, or `<account>-app-auth` / `<service>-app-auth` for an Application User per naming convention. For Application Users running outside namespace `nats`, also create `<service>-app-auth` in the target workload namespace from `USR-01` F4:)*
```bash
kubectl create secret generic <service>-app-auth -n <workload-namespace> --from-literal=user="<username>" --from-literal=password="${NATS_NEW_USER_PASSWORD}"
```

#### Step 2: Update `deploy/k8s/nats/dev-values/nats-values.yaml` & Deploy
Add the password environment variable under `container.env`:

```yaml
    NATS_<USER_UPPER>_PASSWORD:
      valueFrom:
        secretKeyRef:
          name: nats-auth-secret
          key: <username>-password
```

Add the user definition under `config.merge.accounts.<ACCOUNT>.users` using the matching profile from [User & Permissions Standards](../platform-guides/user.md#4-permission-profiles-reference):

- **Option 1 -- Platform User (`<account>-platform-user`, for NACK `Account` CRD & SRE tenant ops)**:

```yaml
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
```

- **Option 2 -- Application User (`<account>-app-user` or `<service>-app-user`, least-privilege workload access)**:

```yaml
          - user: <username>
            password: << $NATS_<USER_UPPER>_PASSWORD >>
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
*(Adding `container.env` rolls `nats` pods `2 -> 1 -> 0` with `PDB maxUnavailable: 1` and LDM so every pod injects `$NATS_<USER_UPPER>_PASSWORD`. To avoid transient `reloader` `SIGHUP` warnings on un-restarted pods during rollout, deploy `container.env` first and `config.merge` second.)*

#### Step 3: Save CLI Context & Verify SBAC Permissions
Ensure `NATS_SERVER` (`"nats://${NATS_CLIENT_NLB}:4222"` per [Optional Workstation CLI Setup](../installation.md#optional-external-nlb--workstation-cli-contexts)) is exported, then save `nats-<username>-ctx` and test both allowed and denied subjects:

```bash
nats context save nats-<username>-ctx --server="${NATS_SERVER}" --user="<username>" --password="${NATS_NEW_USER_PASSWORD}"
```

```bash
nats --context nats-<username>-ctx pub <approved-event-subject> '{"status":"ok"}'
```
Expected: `Published <N> bytes to "<approved-event-subject>"`.

```bash
nats --context nats-<username>-ctx consumer next <STREAM> <CONSUMER> --count 1
```
Expected: Message received and acknowledged cleanly (or run `stream info` if testing a Platform User).

```bash
nats --context nats-<username>-ctx stream ls
```
Expected (Application User): `nats: error: Permissions Violation` (confirms JetStream admin APIs remain blocked).

#### Rollback
Remove the newly added user from `nats-values.yaml`, delete its Secrets, and clear the CLI context (Secret deletion is **irreversible** for that password value):
```bash
helm rollback nats <PREV_REVISION> -n nats --wait
```

```bash
kubectl delete secret <role-auth-secret> -n nats --ignore-not-found
```

```bash
kubectl patch secret nats-auth-secret -n nats --type=json -p='[{"op":"remove","path":"/data/<username>-password"}]'
```

```bash
nats context rm nats-<username>-ctx -f
```

---

### 2.2 Update

Covers two separate procedures depending on whether you are updating **SBAC subject permissions** or **rotating the user password**.

#### Option A: Update Permissions (`allow` / `deny` ACLs -- Zero-Downtime `SIGHUP`)
Use when adding approved business topics, binding a new SRE-provisioned `<STREAM>` / `<CONSUMER>`, or tightening `deny` rules.

1. Edit `permissions` under `config.merge.accounts.<ACCOUNT>.users` in `deploy/k8s/nats/dev-values/nats-values.yaml`.
2. Validate and deploy:
   ```bash
   helm template nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml | kubectl apply -n nats --dry-run=server -f -
   ```
   ```bash
   helm upgrade nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml --wait
   ```
   *(Because `container.env` did not change, `reloader` sends `SIGHUP` to reload `nats.conf` with zero pod restarts.)*
3. Verify reload logs and ACLs:
   ```bash
   kubectl logs -n nats nats-0 -c reloader --tail=20
   ```
   ```bash
   nats --context nats-<username>-ctx pub <new-allowed-subject> '{"test":"ok"}'
   ```

   **Rollback (Permissions)**: Roll back `nats-values.yaml` via Helm (`reloader` applies previous ACLs via zero-downtime `SIGHUP`):
   ```bash
   helm rollback nats <PREV_REVISION> -n nats --wait
   ```

#### Option B: Rotate Password (Secret Update + Rolling Pod Restart)
> **Critical Kubernetes Behavior**: Updating `nats-auth-secret` alone (even with `SIGHUP`) does **not** refresh `NATS_*_PASSWORD` environment variables inside already-running containers. A rolling restart of `sts/nats` (and dependent platform components if rotating `sys-user` or `<account>-platform-user`) is mandatory.

1. Export the rotated password and patch `nats-auth-secret` + the matching role Secret:
   ```bash
   export NATS_ROTATED_PASSWORD="<set-new-strong-password>"
   ```
   ```bash
   kubectl patch secret nats-auth-secret -n nats -p '{"stringData":{"<secret-key>":"'"${NATS_ROTATED_PASSWORD}"'"}}'
   ```
   ```bash
   kubectl patch secret <role-auth-secret> -n nats -p '{"stringData":{"password":"'"${NATS_ROTATED_PASSWORD}"'"}}'
   ```
   *(Skip `<role-auth-secret>` if rotating `sys-user`, which only uses `nats-auth-secret/sys-password`. If rotating an Application User deployed outside namespace `nats`, also patch `<service>-app-auth` in `<workload-namespace>`:)*
   ```bash
   kubectl patch secret <service>-app-auth -n <workload-namespace> -p '{"stringData":{"password":"'"${NATS_ROTATED_PASSWORD}"'"}}'
   ```

2. Step down JetStream meta-leader and roll the NATS StatefulSet sequentially (`PDB maxUnavailable: 1` + LDM `10s+30s`):
   ```bash
   nats --context nats-sys-user-ctx server cluster step-down
   ```
   ```bash
   kubectl rollout restart sts/nats -n nats
   ```
   ```bash
   kubectl rollout status sts/nats -n nats
   ```

3. Restart dependent platform consumers if you rotated their credentials:
   - If rotating `<account>-platform-user`: run [NACK Restart](nack.md#13-restart).
   - If rotating `sys-user`: run [Surveyor Restart](surveyor.md#13-restart).
   - If rotating an Application User: roll/refresh application deployments consuming `<role-auth-secret>`.

4. Update your local `nats` CLI context and verify both old-password rejection and new-password login:
   ```bash
   nats --server="${NATS_SERVER}" --user="<username>" --password="<old-password>" pub _ping "blocked"
   ```
   Expected: Fails with `Authorization Violation` (old password rejected).
   ```bash
   nats context save nats-<username>-ctx --server="${NATS_SERVER}" --user="<username>" --password="${NATS_ROTATED_PASSWORD}"
   ```
   ```bash
   nats --context nats-<username>-ctx rtt
   ```
   Expected: Clean round-trip latency response with zero `Authorization Violation` (also verify `pub` / `stream info` or `nats-sys-user-ctx server ping` as appropriate for the role).

   **Rollback (Password Rotation)**: Patch `nats-auth-secret` and `<role-auth-secret>` back to `<old-password>`, then repeat steps `2` and `3` (`rollout restart sts/nats` and dependent controllers/apps) and restore the CLI context:
   ```bash
   kubectl patch secret nats-auth-secret -n nats -p '{"stringData":{"<secret-key>":"<old-password>"}}'
   ```
   ```bash
   kubectl patch secret <role-auth-secret> -n nats -p '{"stringData":{"password":"<old-password>"}}'
   ```
   ```bash
   kubectl patch secret <service>-app-auth -n <workload-namespace> -p '{"stringData":{"password":"<old-password>"}}'
   ```
   *(Skip `<workload-namespace>` if not an Application User running outside namespace `nats`.)*
   ```bash
   kubectl rollout restart sts/nats -n nats
   ```

---

### 2.3 Delete

Revokes a user `<username>` from `deploy/k8s/nats/dev-values/nats-values.yaml`, Kubernetes Secrets, and operator CLI contexts. Never delete `sys-user` (used by Surveyor and SRE cluster ops) or an active `<account>-platform-user` still bound to a NACK `Account` CRD.

#### Pre-Check
```bash
nats --context nats-sys-user-ctx server report connections
```
Expected: Confirm no active application pods or NACK controllers still hold open connections as `<username>`.

#### Step 1: Remove User & Env Var from `deploy/k8s/nats/dev-values/nats-values.yaml`
Remove the `<username>` block under `config.merge.accounts.<ACCOUNT>.users` and its `NATS_<USER_UPPER>_PASSWORD` entry under `container.env`, validate, commit, and deploy:

```bash
helm template nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml | kubectl apply -n nats --dry-run=server -f -
```

```bash
helm upgrade nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml --wait
```

#### Step 2: Clean Up Secrets & CLI Context
Delete the standalone role Secret, remove the key from `nats-auth-secret`, and remove the local CLI context:

```bash
kubectl delete secret <role-auth-secret> -n nats
```
*(For Application Users deployed outside namespace `nats`, also delete the workload Secret:)*
```bash
kubectl delete secret <service>-app-auth -n <workload-namespace> --ignore-not-found
```

```bash
kubectl patch secret nats-auth-secret -n nats --type=json -p='[{"op":"remove","path":"/data/<username>-password"}]'
```

```bash
nats context rm nats-<username>-ctx -f
```

#### Verify
```bash
nats --server="${NATS_SERVER}" --user="<username>" --password="${NATS_ROTATED_PASSWORD:-invalid}" pub default.events "blocked"
```
Expected: `Authorization Violation` (deleted credentials are rejected across all `3` brokers).

```bash
kubectl get pods -n nats
```
Expected: All `3` `nats` pods (`2/2`), `nack` (`1/1`), and `nats-surveyor` (`1/1`) remain `Running`.

#### Rollback
Once Kubernetes Secrets (`<role-auth-secret>` and `nats-auth-secret[<username>-password]`) are deleted, **the previous credentials are permanently gone and cannot be rolled back**. To re-enable access, issue a **new** password via [2.1 Create](#21-create) (rolling `sts/nats` and updating any affected apps/controllers):
```bash
helm rollback nats <PREV_REVISION> -n nats --wait
```
