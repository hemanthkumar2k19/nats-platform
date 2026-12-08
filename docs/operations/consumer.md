# Consumer Management

Standard NACK and NATS-guided procedures for durable JetStream consumer lifecycle operations (`Create`, `Update`, `Delete`). Ensure [Overview](overview.md) prerequisites, target NACK `Account` and `Stream` CRDs ([Stream Management](stream.md)), and `nats-<account>-platform-user-ctx` CLI context are active first.

> **Policy Rules**:
> - **Durable NACK Pull Consumers Only**: Ephemeral and SDK `OrderedConsumer` patterns are blocked by Application User SBAC (`$JS.API.CONSUMER.CREATE.>` denied in [User & Permissions Guide](../platform-guides/user.md)). Always provision durable pull consumers via `Consumer` CRDs (`jetstream.nats.io/v1beta2`) using [deploy/k8s/nack/defaults/04-consumer.yaml](../../deploy/k8s/nack/defaults/04-consumer.yaml) as the baseline template.
> - **NACK Control Loop**: Because NACK runs with `--control-loop` (`--sync-interval=15s`), never create/edit permanent consumers with `nats consumer add/edit`.
> - **Application ACL Sync**: Creating a new consumer requires matching pull/ACK permissions (`$JS.API.CONSUMER.MSG.NEXT.<STREAM>.<CONSUMER>`, `$JS.ACK.<STREAM>.<CONSUMER>.>`, `$JS.API.CONSUMER.INFO.<STREAM>.<CONSUMER>`) in `deploy/k8s/nats/dev-values/nats-values.yaml` for the consuming `<app-user>` ([User Update](user.md#option-a-update-permissions-allow--deny-acls----zero-downtime-sighup)).

---

## 1. Naming & Baseline Defaults

| Parameter / Artifact | Convention / Standard | Default Example |
| --- | --- | --- |
| Kubernetes CR (`metadata.name`) | Lowercase kebab-case in `namespace: nats` | `default-consumer` |
| JetStream Durable (`spec.durableName`) | Lowercase kebab-case (matches `metadata.name`) | `default-consumer` |
| Stream & Account Binding | `spec.streamName` (`UPPERCASE`), `spec.account` | `DEFAULT_STREAM`, `default-account` |
| Delivery & Ack Policy | Pull consumer (`deliverSubject: ""`), `ackPolicy: explicit` | `deliverPolicy: all`, `ackWait: 30s`, `maxDeliver: 5` |

---

## 2. Consumer Operations

### 2.1 Create

Provisions a durable pull consumer via NACK `Consumer` CRD on an existing `Stream`.

#### Pre-Check
```bash
git pull
```
Expected: Local repository clean and synced with target branch.

```bash
kubectl get accounts,streams -n nats
```
Expected: Target `Account` CR and parent `Stream` CR are `Ready=True`.

```bash
nats --context nats-<account>-platform-user-ctx account info
```
Expected: Current `Consumers` count is below `Max Consumers` (e.g., `50` in `DEFAULT`).

Verify that `<app-user>` SBAC permissions in `deploy/k8s/nats/dev-values/nats-values.yaml` include `$JS.API.CONSUMER.MSG.NEXT.<STREAM_NAME>.<CONSUMER_NAME>`, `$JS.ACK.<STREAM_NAME>.<CONSUMER_NAME>.>`, and `$JS.API.CONSUMER.INFO.<STREAM_NAME>.<CONSUMER_NAME>` (update ACLs via [User Update](user.md#option-a-update-permissions-allow--deny-acls----zero-downtime-sighup) if adding a new consumer).

#### Step 1: Create Consumer Manifest
Copy [deploy/k8s/nack/defaults/04-consumer.yaml](../../deploy/k8s/nack/defaults/04-consumer.yaml) and configure `metadata.name`, `metadata.namespace: nats`, `spec.streamName`, `spec.durableName`, `spec.account`, `deliverPolicy`, `filterSubject` (or `filterSubjects`), `ackPolicy: explicit`, `ackWait`, and `maxDeliver`.

#### Step 2: Dry-Run, Apply & Wait for NACK Reconciliation
```bash
kubectl apply -n nats --dry-run=server -f <consumer-manifest>.yaml
```

```bash
kubectl apply -n nats -f <consumer-manifest>.yaml
```

```bash
kubectl wait --for=condition=Ready consumer/<cr-name> -n nats --timeout=60s
```

#### Verify
```bash
kubectl get consumer/<cr-name> -n nats
```
Expected: `READY` status is `True`.

```bash
nats --context nats-<account>-platform-user-ctx consumer info <STREAM_NAME> <CONSUMER_NAME>
```
Expected: Durable pull consumer active with matching `Filter Subject`, `Ack Policy: Explicit`, `Ack Wait`, and `Max Deliver`.

```bash
nats --context nats-<app-username>-ctx consumer info <STREAM_NAME> <CONSUMER_NAME>
```
Expected: Application User can read consumer info without `Permissions Violation` (confirming SBAC ACL alignment).

#### Rollback
Delete the newly created Consumer CRD (and revert `<app-user>` ACLs via [User Update](user.md#option-a-update-permissions-allow--deny-acls----zero-downtime-sighup) if added for this consumer):
```bash
kubectl delete -n nats -f <consumer-manifest>.yaml --ignore-not-found
```

```bash
kubectl get consumers -n nats
```

---

### 2.2 Update

Modifies mutable durable consumer thresholds in the NACK `Consumer` CRD manifest.

#### Mutability Rules (Critical in JetStream)
- **Mutable in-place**: `ackWait`, `maxDeliver`, `maxAckPending`, `maxWaiting`, `maxRequestBatch`, `maxRequestExpires`, `maxRequestMaxBytes`, `backoff`, `pauseUntil`, `inactiveThreshold`, `metadata`, `description`.
- **Immutable in NATS JetStream**: `streamName`, `durableName`, `deliverPolicy`, `ackPolicy`, `filterSubject`, `optStartSeq`, `optStartTime`, `replayPolicy`, `deliverSubject`. Updating any immutable field fails NACK reconciliation -- you must **Delete** the Consumer CR first and recreate it with the new YAML (which resets the consumer cursor according to `deliverPolicy`).
- Ensure `spec.preventUpdate` is `false` (default) before applying updates.

#### Pre-Check
```bash
nats --context nats-<account>-platform-user-ctx consumer info <STREAM_NAME> <CONSUMER_NAME>
```
Expected: Inspect current `Unacknowledged`, `Ack Floor`, and `Num Pending` counts, and confirm only mutable fields are changing (otherwise plan a Delete + Recreate window).

#### Apply Update
Edit `<consumer-manifest>.yaml`, commit to Git, validate, and apply:

```bash
kubectl apply -n nats --dry-run=server -f <consumer-manifest>.yaml
```

```bash
kubectl apply -n nats -f <consumer-manifest>.yaml
```

```bash
kubectl wait --for=condition=Ready consumer/<cr-name> -n nats --timeout=60s
```

#### Verify & Optional Runtime Actions
```bash
nats --context nats-<account>-platform-user-ctx consumer info <STREAM_NAME> <CONSUMER_NAME>
```
Expected: Updated `Ack Wait`, `Max Deliver`, `Max Ack Pending`, or `Pause Until` settings active.

```bash
kubectl logs -n nats deploy/nack --tail=20
```
Expected: Zero NACK reconciliation errors.

Optional runtime consumer maintenance (`Platform User`; to pause persistently, set `spec.pauseUntil` in the `Consumer` CRD):
```bash
nats --context nats-<account>-platform-user-ctx consumer cluster step-down <STREAM_NAME> <CONSUMER_NAME>
```

#### Rollback
Restore `<consumer-manifest>.yaml` from the previous Git revision and re-apply:
```bash
git checkout HEAD~1 -- <consumer-manifest>.yaml
```

```bash
kubectl apply -n nats -f <consumer-manifest>.yaml
```

```bash
kubectl wait --for=condition=Ready consumer/<cr-name> -n nats --timeout=60s
```

---

### 2.3 Delete

Removes a durable consumer cleanly via NACK CRD deletion. Deleting a consumer discards its acknowledgment/cursor state; messages remain in the stream unless the stream uses `interest` or `workqueue` retention where removing consumer interest allows message cleanup.

#### Pre-Check
```bash
nats --context nats-<account>-platform-user-ctx consumer info <STREAM_NAME> <CONSUMER_NAME>
```
Expected: Confirm consuming application pods are scaled down or no longer pulling `<CONSUMER_NAME>` (`Waiting Pulls: 0`, `Unacknowledged: 0` if draining cleanly), and check `spec.preventDelete` is `false` (default).

#### Delete Consumer CRD
```bash
kubectl delete -n nats -f <consumer-manifest>.yaml
```

#### Verify
```bash
kubectl get consumers -n nats
```
Expected: `<cr-name>` no longer listed.

```bash
nats --context nats-<account>-platform-user-ctx consumer ls <STREAM_NAME>
```
Expected: `<CONSUMER_NAME>` no longer present on `<STREAM_NAME>`.

#### Rollback
Re-apply `<consumer-manifest>.yaml` from Git (previous ack cursor state is discarded; delivery restarts per `spec.deliverPolicy` unless stream messages were removed by `workqueue`/`interest` retention):
```bash
kubectl apply -n nats -f <consumer-manifest>.yaml
```

```bash
kubectl wait --for=condition=Ready consumer/<cr-name> -n nats --timeout=60s
```
