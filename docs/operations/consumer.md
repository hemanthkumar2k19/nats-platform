# Consumer Management

Standard NACK and NATS-guided procedures for durable JetStream consumer lifecycle operations (`Create`, `Update`, `Delete`). Ensure [Overview](overview.md) prerequisites, target NACK `Account` and `Stream` CRDs ([Stream Management](stream.md)), and `nats-<account>-platform-user-ctx` CLI context are active first.

> **Policy Rules**:
> - **Durable NACK Pull Consumers Only**: Ephemeral and SDK `OrderedConsumer` patterns are blocked by Application User SBAC (`$JS.API.CONSUMER.CREATE.>` denied in [User & Permissions Standards](../platform-guides/user.md)). Always provision durable pull consumers via `Consumer` CRDs (`jetstream.nats.io/v1beta2`) using [deploy/k8s/nack/defaults/04-default-worker.consumer.yaml](../../deploy/k8s/nack/defaults/04-default-worker.consumer.yaml) as the baseline template and storing tenant consumers in `deploy/k8s/nack/tenants/<account>/consumers/<consumer>.yaml`.
> - **NACK Control Loop**: Because NACK runs with `--control-loop` (`--sync-interval=15s`), never create/edit permanent consumers with `nats consumer add/edit`.
> - **Application ACL Sync**: Application handoff after Consumer creation requires matching pull/ACK permissions (`$JS.API.CONSUMER.MSG.NEXT.<STREAM>.<CONSUMER>`, `$JS.ACK.<STREAM>.<CONSUMER>.>`, `$JS.API.CONSUMER.INFO.<STREAM>.<CONSUMER>`) in `deploy/k8s/nats/dev-values/nats-values.yaml` for the consuming `<username>` ([User Update](user.md#option-a-update-permissions-allow--deny-acls----zero-downtime-sighup)).

---

## 1. Naming & Baseline Defaults

| Parameter / Artifact | Convention / Standard (Option A: Suffix-Free CR) | Default Example |
| --- | --- | --- |
| Kubernetes CR (`metadata.name`) | `<consumer>` (`<service>-<role>`) lowercase kebab-case in `namespace: nats` (no `-consumer` suffix for tenant CRs) | `default-consumer` |
| JetStream Durable (`spec.durableName`) | `<CONSUMER>` matching `metadata.name` (lowercase kebab-case, immutable) | `default-consumer` |
| Stream & Account Binding | `spec.streamName` (`<STREAM>`), `spec.account` (`<account>`) | `DEFAULT_STREAM`, `default-account` |
| Tenant CRD File Path | `deploy/k8s/nack/tenants/<account>/consumers/<consumer>.yaml` | `deploy/k8s/nack/defaults/04-default-worker.consumer.yaml` |
| Delivery & Ack Policy | Pull consumer (`deliverSubject: ""`), `ackPolicy: explicit` | `deliverPolicy: all`, `ackWait: 30s`, `maxDeliver: 5` |

For `DEFAULT`, use the `default` account slug for paths and CLI contexts, and `default-account` for `spec.account` and Account CRD references.

---

## 2. Consumer Operations

### 2.1 Create

Provisions a durable pull consumer `<consumer>` via NACK `Consumer` CRD on an existing `Stream`.

#### Pre-Check
```bash
git pull
```
Expected: Local repository clean and synced with target branch.

```bash
kubectl get accounts,streams -n nats
```
Expected: Target `Account` CR (`<account>`) and parent `Stream` CR (`<stream>`) are `Ready=True`.

```bash
nats --context nats-<account>-platform-user-ctx account info
```
Expected: Account aggregate Consumer usage fits the approved manual budget. Inspect Consumers on the specific Stream and verify the effective per-stream limit (DEFAULT Account `max_consumers: 50`).

Check the proposed CR name is unused across namespace `nats`, verify the approved filter against the Stream and review retention constraints in [Consumer Standards](../platform-guides/consumer.md). Record the intended Application User ACLs for later provisioning; the Platform User authenticates NACK during creation.

#### Step 1: Create Consumer Manifest
Copy [deploy/k8s/nack/defaults/04-default-worker.consumer.yaml](../../deploy/k8s/nack/defaults/04-default-worker.consumer.yaml) to `deploy/k8s/nack/tenants/<account>/consumers/<consumer>.yaml` and set `metadata.name: <consumer>`, `metadata.namespace: nats`, `spec.streamName: <STREAM>`, `spec.durableName: <consumer>`, `spec.account` (the target Account CRD name), `deliverPolicy`, `filterSubject` (or `filterSubjects`), `ackPolicy: explicit`, `ackWait`, and `maxDeliver`.

#### Step 2: Dry-Run, Apply & Wait for NACK Reconciliation
```bash
kubectl apply -n nats --dry-run=server -f deploy/k8s/nack/tenants/<account>/consumers/<consumer>.yaml
```

```bash
kubectl apply -n nats -f deploy/k8s/nack/tenants/<account>/consumers/<consumer>.yaml
```

```bash
kubectl wait --for=condition=Ready consumer/<consumer> -n nats --timeout=60s
```

#### Verify
```bash
kubectl get consumer/<consumer> -n nats
```
Expected: `READY` status is `True`.

```bash
nats --context nats-<account>-platform-user-ctx consumer info <STREAM> <CONSUMER>
```
Expected: Durable pull consumer active with matching `Filter Subject`, `Ack Policy: Explicit`, `Ack Wait`, and `Max Deliver`.

After successful verification with the Platform User, proceed to [User Create](user.md#21-create) or [User Update](user.md#22-update) to grant and verify exact pull/ACK/INFO permissions before application handoff.

#### Rollback
Delete the newly created Consumer CRD (and revert `<username>` ACLs via [User Update](user.md#option-a-update-permissions-allow--deny-acls----zero-downtime-sighup) if added for this consumer):
```bash
kubectl delete -n nats -f deploy/k8s/nack/tenants/<account>/consumers/<consumer>.yaml --ignore-not-found
```

```bash
kubectl get consumers -n nats
```

---

### 2.2 Update

Modifies mutable durable consumer thresholds in `deploy/k8s/nack/tenants/<account>/consumers/<consumer>.yaml`.

#### Mutability Rules (Critical in JetStream)
- **Mutable in-place**: `ackWait`, `maxDeliver`, `maxAckPending`, `maxRequestBatch`, `maxRequestExpires`, `maxRequestMaxBytes`, `backoff`, `pauseUntil`, `inactiveThreshold`, `metadata`, `description`.
- **Phase 1 replacement fields**: `streamName`, `durableName`, `deliverPolicy`, `ackPolicy`, `filterSubject` / `filterSubjects`, `optStartSeq`, `optStartTime`, `replayPolicy`, `deliverSubject`, `maxWaiting`. Treat changes to these fields as coordinated replacement under Phase 1 policy. Confirm the supported field mutability for the pinned server and NACK versions.
- Ensure `spec.preventUpdate` is `false` (default) before applying updates. Keep durable `inactiveThreshold` unset unless its automatic deletion and recreation lifecycle is explicitly approved.

#### Pre-Check
```bash
nats --context nats-<account>-platform-user-ctx consumer info <STREAM> <CONSUMER>
```
Expected: Inspect current `Unacknowledged`, `Ack Floor`, and `Num Pending` counts, and confirm only mutable fields are changing (otherwise plan a Delete + Recreate window).

#### Replacement procedure (when required)

1. Agree with the Application Team on the desired restart position (`deliverPolicy` and applicable `optStartSeq`/`optStartTime`), replay tolerance, duplicate handling and any loss due to retention. For interest retention, deleting the old consumer can remove its retained messages; for workqueue, overlapping consumers are prohibited. Stop if the agreed recovery requirement cannot be met.
2. Stop all workers on the durable, drain outstanding ACKs where possible, record consumer info including ACK floor, pending, in-flight and redelivery counts, and revoke obsolete pull/ACK grants if identity changes.
3. Delete the old CR, verify absence in JetStream, then follow [Create](#21-create) with the approved replacement manifest. Verify the new delivery policy, filter and starting state. The old cursor cannot be restored by reapplying its YAML.
4. Grant required ACLs, verify with the consuming user during the approved test window, restart workers and confirm delivery/ACK progress with the Application Team.

#### Apply Update
Edit `deploy/k8s/nack/tenants/<account>/consumers/<consumer>.yaml`, commit to Git, validate, and apply:

```bash
kubectl apply -n nats --dry-run=server -f deploy/k8s/nack/tenants/<account>/consumers/<consumer>.yaml
```

```bash
kubectl apply -n nats -f deploy/k8s/nack/tenants/<account>/consumers/<consumer>.yaml
```

```bash
kubectl wait --for=condition=Ready consumer/<consumer> -n nats --timeout=60s
```

#### Verify & Optional Runtime Actions
```bash
nats --context nats-<account>-platform-user-ctx consumer info <STREAM> <CONSUMER>
```
Expected: Updated `Ack Wait`, `Max Deliver`, `Max Ack Pending`, or `Pause Until` settings active. Confirm [current-generation readiness](overview.md#nack-current-generation-readiness) before acceptance.

```bash
kubectl logs -n nats deploy/nack --tail=20
```
Expected: Zero NACK reconciliation errors.

Optional runtime consumer maintenance (`Platform User`; to pause persistently, set `spec.pauseUntil` in the `Consumer` CRD):
```bash
nats --context nats-<account>-platform-user-ctx consumer cluster step-down <STREAM> <CONSUMER>
```

#### Rollback
Restore `deploy/k8s/nack/tenants/<account>/consumers/<consumer>.yaml` from the previous Git revision and re-apply:
```bash
git checkout <PRE_CHANGE_GIT_REVISION> -- deploy/k8s/nack/tenants/<account>/consumers/<consumer>.yaml
```

```bash
kubectl apply -n nats -f deploy/k8s/nack/tenants/<account>/consumers/<consumer>.yaml
```

```bash
kubectl wait --for=condition=Ready consumer/<consumer> -n nats --timeout=60s
```

---

### 2.3 Delete

Removes a durable consumer cleanly via NACK CRD deletion. Deleting a consumer discards its acknowledgment/cursor state; message retention depends on the Stream policy. Under interest retention, deleting a Consumer can remove messages that no remaining Consumer needs. Workqueue messages normally remain until acknowledged or removed by stream limits.

#### Pre-Check
```bash
nats --context nats-<account>-platform-user-ctx consumer info <STREAM> <CONSUMER>
```
Expected: Confirm consuming application pods are scaled down or no longer pulling `<CONSUMER>` (`Waiting Pulls: 0`, `Unacknowledged: 0` if draining cleanly), and check `spec.preventDelete` is `false` (default).

#### Delete Consumer CRD
Confirm the retirement approval, revoke obsolete pull/ACK/INFO permissions (keep shared bindings in use), check retention consequences, and remove the manifest from Git after verified deletion.
```bash
kubectl delete -n nats -f deploy/k8s/nack/tenants/<account>/consumers/<consumer>.yaml
```

#### Verify
```bash
kubectl get consumers -n nats
```
Expected: `consumer/<consumer>` no longer listed. Verify absence in JetStream before removing the obsolete manifest from Git; for replacement, retain the approved new manifest.

```bash
nats --context nats-<account>-platform-user-ctx consumer ls <STREAM>
```
Expected: `<CONSUMER>` no longer present on `<STREAM>`.

#### Rollback
Re-apply `deploy/k8s/nack/tenants/<account>/consumers/<consumer>.yaml` from Git (previous ack cursor state is discarded; delivery restarts per `spec.deliverPolicy` subject to retained messages and retention constraints, including messages already removed by ACKs or limits):
```bash
kubectl apply -n nats -f deploy/k8s/nack/tenants/<account>/consumers/<consumer>.yaml
```

```bash
kubectl wait --for=condition=Ready consumer/<consumer> -n nats --timeout=60s
```
