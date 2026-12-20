# User Management

Standard Helm, Kubernetes Secret, and NATS-guided procedures for user lifecycle operations (`Create`, `Update`, `Delete`) inside existing accounts and during Platform User bootstrap. Ensure [Overview](overview.md) prerequisites and `nats-sys-user-ctx` CLI context ([Optional Workstation CLI Setup](../installation.md#optional-external-nlb--workstation-cli-contexts)) are active first, and follow [User & Permissions Guide](../platform-guides/user.md) for naming, roles, and SBAC rules.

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

Adds a new Application User to an existing tenant, or creates the Platform User during [Account Create](account.md#21-create). Follow [Resource Lifecycle](../platform-guides/resource.md) for dependency order.

#### Pre-Check
```bash
git pull
```
Expected: Local repository clean and synced with target branch.

```bash
nats --context nats-sys-user-ctx server report accounts
```
Expected: Existing tenant is active. For Account bootstrap, confirm the new account and Platform User names are unused; the account is deployed in Step 2.

```bash
kubectl get accounts,streams,consumers -n nats
```
Expected: For Application Users, Account CR is Ready=True; applicable Streams are ready for JetStream publishers and Consumers are ready for consuming services. Core NATS requires only Account readiness. Platform User bootstrap skips the Account/Stream/Consumer readiness check. Confirm username, Secret and environment key uniqueness.

#### Step 1: Provision Password Secrets
Generate a strong password using the approved secure channel. The `jq` Secret patch examples JSON-escape arbitrary password characters; use approved credential handling and avoid shell history/log output. For new tenant users, add `<username>-password` to `nats-auth-secret` and create the standalone app/platform Secret. Existing DEFAULT and System User keys are `platform-password`, `app-password` and `sys-password` per the default Secret example; retain these keys for existing users. If resuming a partial create, verify matching existing Secret values before proceeding. For non-Kubernetes clients agree the approved external Secret delivery and rotation path before provisioning.

```bash
export NATS_NEW_USER_PASSWORD="<set-strong-user-password>"
```

```bash
kubectl patch secret nats-auth-secret -n nats -p "$(jq -cn --arg key '<username>-password' --arg password "$NATS_NEW_USER_PASSWORD" '{stringData:{($key):$password}}')"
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

For a new user, first deploy only the environment variable change (keep the existing broker accounts and users unchanged). Set `NATS_ROLLOUT_ARGS` for the env-only template update, use the two Helm commands below and the staged broker rollout in [Overview](overview.md#operator-connectivity-and-change-preparation); verify every broker has restarted successfully. After completing the staged rollout reset `NATS_ROLLOUT_ARGS=()`. Then add the user definition under `config.merge.accounts.<ACCOUNT>.users` (for Account bootstrap, add the quota block and Platform User together) using the matching profile from [User & Permissions Standards](../platform-guides/user.md#4-permission-profiles-reference):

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
                  # Add approved business test subjects only when required.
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
                  # Optional point reads: choose the exact approved API/scope.
                  - "$JS.API.DIRECT.GET.<STREAM>.<approved-subject>"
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

For Application Users, substitute separate approved publish and subscribe lists (one YAML entry per subject). Include JetStream API entries only for the requested capability, exact resource identifiers and approved point reads; grant the approved requester inbox publish patterns only for request/reply responders. Replace `_INBOX.>` subscribe with an approved narrower inbox prefix where supported and configured on the client. DEFAULT's broad inbox permissions are reserved for the disposable sandbox. Review Stream-wide reads separately from Consumer bindings. Preserve mandatory denies. For an unused publish or subscribe direction set `deny: [">"]`; do not leave an empty allow list with only the ordinary denies. Validate rendered manifests, commit changes, and deploy (first env-only, then account/user configuration):

```bash
helm template nats "$NATS_CHART" -n nats "${NATS_VALUES_ARGS[@]}" "${NATS_ROLLOUT_ARGS[@]}" | kubectl apply -n nats --dry-run=server -f -
```

```bash
helm upgrade nats "$NATS_CHART" -n nats "${NATS_VALUES_ARGS[@]}" "${NATS_ROLLOUT_ARGS[@]}" --wait
```
Verify the env-only rollout fully converges before publishing the user config; check reloader and server logs on every broker after the second deployment. The account bootstrap uses the same sequence, adding the static account only in the second deployment.

#### Step 3: Save CLI Context & Verify SBAC Permissions
Use the selected CLI environment and `NATS_SERVER` from [Overview](overview.md#operator-connectivity-and-change-preparation). Save the context and verify authentication:

```bash
nats context save nats-<username>-ctx --server="${NATS_SERVER}" --user="<username>" --password="${NATS_NEW_USER_PASSWORD}"
```

```bash
nats --context nats-<username>-ctx rtt
```

- Platform User: verify `account info` with expected quota and account identity. Proceed to Account CR creation during bootstrap; verify existing Stream/Consumer access where applicable.
- Application User: verify approved Core NATS publish/subscribe or request/reply as applicable, JetStream publish acknowledgement for publishers, exact Stream/Consumer INFO and controlled pull/ACK for consumers. Use approved test messages and a test window so live traffic is not consumed or modified unexpectedly.
- Verify denied business subjects, unapproved resources and management APIs (for example `nats --context nats-<username>-ctx stream ls` for Application Users). Confirm explicit permission errors using the real user context. Check each broker independently so mixed config cannot pass unnoticed. Deliver the workload Secret reference and obtain Application Team acceptance.

#### Rollback
Restore the recorded pre-change Helm revision and Git configuration (including both env and config changes) using the [staged broker rollout](overview.md#staged-broker-rollout). Confirm the new user is absent and no dependent Account CR exists before removing its role Secret, broker key, any workload namespace copy, and CLI context.
Use the recorded prior chart and values with partition staging, as described in the Overview.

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
   helm template nats "$NATS_CHART" -n nats "${NATS_VALUES_ARGS[@]}" "${NATS_ROLLOUT_ARGS[@]}" | kubectl apply -n nats --dry-run=server -f -
   ```
   ```bash
   helm upgrade nats "$NATS_CHART" -n nats "${NATS_VALUES_ARGS[@]}" "${NATS_ROLLOUT_ARGS[@]}" --wait
   ```
   *(Because `container.env` did not change, `reloader` sends `SIGHUP` to reload `nats.conf` with zero pod restarts.)*
3. Verify reload and server logs on all brokers, then test the actual approved grants and revoked permissions. For JetStream grants verify the exact Stream/Consumer bindings using controlled test traffic; for revoked grants verify permission errors. Use separate checks for each broker:
   ```bash
   kubectl logs -n nats nats-0 -c reloader --tail=20
   ```
   ```bash
   nats --context nats-<username>-ctx pub <new-allowed-subject> '{"test":"ok"}'
   ```

   Run only the tests appropriate to the role. For a revoked publish grant, repeat the publish test on the revoked subject and confirm the broker reports a permissions violation; for revoked subscribe or Consumer INFO/pull rights use the matching subscription or consumer API with the same user context. Use a bounded timeout and inspect explicit permission errors.

   **Rollback (Permissions)**: Roll back `nats-values.yaml` via Helm (`reloader` applies previous ACLs via zero-downtime `SIGHUP`):
   ```bash
   helm rollback nats <PREV_REVISION> -n nats --wait
   ```

#### Option B: Rotate Password (Secret Update + Rolling Pod Restart)
> **Critical Kubernetes Behavior**: Updating `nats-auth-secret` alone (even with `SIGHUP`) does **not** refresh `NATS_*_PASSWORD` environment variables inside already-running containers. A rolling restart of `sts/nats` (and dependent platform components if rotating `sys-user` or `<account>-platform-user`) is mandatory.

1. Record actual old credentials securely for rejection tests and potential recovery, identify all dependent workloads and Secret copies, agree outage/reconnect window and stop dependent applications when required. Static passwords can differ between brokers during rollout. Step down meta leadership with the current System User before changing its credential. Set the live partition to 3 before changing the Secret as described in Overview. Export the rotated password and patch `nats-auth-secret` + the matching role Secret:
   ```bash
   export NATS_ROTATED_PASSWORD="<set-new-strong-password>"
   ```
   ```bash
   kubectl patch secret nats-auth-secret -n nats -p "$(jq -cn --arg key '<secret-key>' --arg password "$NATS_ROTATED_PASSWORD" '{stringData:{($key):$password}}')"
   ```
   ```bash
   kubectl patch secret <role-auth-secret> -n nats -p "$(jq -cn --arg password "$NATS_ROTATED_PASSWORD" '{stringData:{password:$password}}')"
   ```
   *(Skip `<role-auth-secret>` if rotating `sys-user`, which only uses `nats-auth-secret/sys-password`. If rotating an Application User deployed outside namespace `nats`, also patch `<service>-app-auth` in `<workload-namespace>`:)*
   ```bash
   kubectl patch secret <service>-app-auth -n <workload-namespace> -p "$(jq -cn --arg password "$NATS_ROTATED_PASSWORD" '{stringData:{password:$password}}')"
   ```

2. Roll the NATS StatefulSet using the staged rollout procedure in [Overview](overview.md#operator-connectivity-and-change-preparation), with LDM and replica checks at each broker. For System User rotation, use the currently valid credential for each broker during the transition:
   ```bash
   kubectl rollout restart sts/nats -n nats
   ```
   Complete each partition step and replica health check from the staged rollout before waiting for overall completion.
   ```bash
   kubectl rollout status sts/nats -n nats
   ```

3. Restart dependent platform consumers if you rotated their credentials:
   - If rotating `<account>-platform-user`: run [NACK Restart](nack.md#13-restart).
   - If rotating `sys-user`: run [Surveyor Restart](surveyor.md#13-restart).
   - If rotating an Application User: roll/refresh application deployments consuming `<role-auth-secret>`.

4. Update your local `nats` CLI context and verify actual old-password rejection and new-password login on every broker. Verify NACK reconciliation, Surveyor scraping or application functionality as appropriate before closing the request:
   ```bash
   nats --server="${NATS_SERVER}" --user="<username>" --password="${NATS_OLD_PASSWORD}" rtt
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
   kubectl patch secret nats-auth-secret -n nats -p "$(jq -cn --arg key '<secret-key>' --arg password "$NATS_OLD_PASSWORD" '{stringData:{($key):$password}}')"
   ```
   ```bash
   kubectl patch secret <role-auth-secret> -n nats -p "$(jq -cn --arg password "$NATS_OLD_PASSWORD" '{stringData:{password:$password}}')"
   ```
   ```bash
   kubectl patch secret <service>-app-auth -n <workload-namespace> -p "$(jq -cn --arg password "$NATS_OLD_PASSWORD" '{stringData:{password:$password}}')"
   ```
   *(Apply only the Secret patches relevant to the role; sys-user has only its broker Secret key.)*
   Set the live partition to 3 before the rollback restart.
   ```bash
   kubectl rollout restart sts/nats -n nats
   ```
   Repeat staged health checks, dependent restarts and credential validation before accepting recovery.

---

### 2.3 Delete

Revokes a user `<username>` from `deploy/k8s/nats/dev-values/nats-values.yaml`, Kubernetes Secrets, and operator CLI contexts. Never delete `sys-user` (used by Surveyor and SRE cluster ops) or an active `<account>-platform-user` still bound to a NACK `Account` CRD.

#### Pre-Check
```bash
nats --context nats-sys-user-ctx server report connections
```
Expected: Confirm affected workloads are stopped and no active clients remain. Review shared dependencies, identify all workload Secret copies, and hold the actual retiring password securely until rejection verification. Retain active Platform Users until Account CR cleanup.

#### Step 1: Remove User and Then Env Var from `deploy/k8s/nats/dev-values/nats-values.yaml`
First remove the user block under `config.merge.accounts.<ACCOUNT>.users`, validate, commit and deploy. Confirm reload and old credential rejection on all brokers. Then remove the environment variable and repeat the deployment with `NATS_ROLLOUT_ARGS` set for staged rollout checks. Retain the broker Secret until both changes complete:

```bash
helm template nats "$NATS_CHART" -n nats "${NATS_VALUES_ARGS[@]}" "${NATS_ROLLOUT_ARGS[@]}" | kubectl apply -n nats --dry-run=server -f -
```

```bash
helm upgrade nats "$NATS_CHART" -n nats "${NATS_VALUES_ARGS[@]}" "${NATS_ROLLOUT_ARGS[@]}" --wait
```

#### Step 2: Clean Up Secrets & CLI Context
Delete the standalone role Secret, remove the actual `<secret-key>` from `nats-auth-secret` (for DEFAULT use its existing `app-password` or `platform-password` key), and remove the local CLI context. Repeat workload Secret deletion for every recorded namespace:

```bash
kubectl delete secret <role-auth-secret> -n nats
```
*(For Application Users deployed outside namespace `nats`, also delete the workload Secret:)*
```bash
kubectl delete secret <service>-app-auth -n <workload-namespace> --ignore-not-found
```

```bash
kubectl patch secret nats-auth-secret -n nats --type=json -p='[{"op":"remove","path":"/data/<secret-key>"}]'
```

```bash
nats context rm nats-<username>-ctx -f
```

#### Verify
```bash
nats --server="${NATS_SERVER}" --user="<username>" --password="${NATS_OLD_PASSWORD}" rtt
```
Expected: `Authorization Violation` using the actual retired credential against each broker. Confirm all Secret copies and contexts have been removed.

```bash
kubectl get pods -n nats
```
Expected: All `3` `nats` pods (`2/2`), `nack` (`1/1`), and `nats-surveyor` (`1/1`) remain `Running`.

#### Rollback
Before Secret cleanup, restore the recorded configuration only if access restoration is approved and dependencies remain ready. After Secret cleanup, issue a new password through [Create](#21-create) and restore only approved permissions. A Helm rollback alone may reference a missing Secret key; do not apply it until the referenced credentials exist.
