# Stream Management

Standard NACK and NATS-guided procedures for JetStream stream lifecycle operations (`Create`, `Update`, `Delete`). Ensure [Overview](overview.md) prerequisites, target NACK `Account` CRD ([Account Management](account.md)), and `nats-<account>-platform-user-ctx` CLI context are ready first.

> **Governance Rule**: Streams are managed declaratively by SRE via NACK `Stream` CRDs (`jetstream.nats.io/v1beta2`) using [deploy/k8s/nack/defaults/03-stream.yaml](../../deploy/k8s/nack/defaults/03-stream.yaml) as the baseline template. Because NACK runs with `--control-loop` (`--sync-interval=15s`), never create or edit permanent stream settings via `nats stream add/edit` (NACK reconciles out-of-band drift). Application Users have zero stream admin permissions.

---

## 1. Naming & Baseline Defaults

| Parameter / Artifact | Convention / Standard | Default Example |
| --- | --- | --- |
| Kubernetes CR (`metadata.name`) | Lowercase kebab-case in `namespace: nats` | `default-stream` |
| JetStream Name (`spec.name`) | `UPPERCASE_SNAKE_CASE` | `DEFAULT_STREAM` |
| Account Binding (`spec.account`) | Target NACK `Account` CR name | `default-account` |
| Storage & Replication | `storage: file`, `replicas: 3` | `file`, `replicas: 3` |
| Retention & Limits | Bounded `maxBytes`, `maxMsgs`, `maxAge` (`retention: limits`, `discard: old`) | `256MiB` (`268435456`), `10000`, `72h` |

---

## 2. Stream Operations

### 2.1 Create

Provisions a replicated (`R=3`) JetStream stream via a NACK `Stream` CRD inside an existing tenant account.

#### Pre-Check
```bash
git pull
```
Expected: Local repository clean and synced with target branch.

```bash
kubectl get accounts -n nats
```
Expected: Target NACK `Account` CR (e.g., `default-account`) shows `Ready=True`.

```bash
nats --context nats-<account>-platform-user-ctx account info
```
Expected: Current `Streams` count is below `Max Streams` (e.g., `10` in `DEFAULT`) and remaining `Max File` quota accommodates `maxBytes * 3` (`R=3`).

```bash
nats --context nats-<account>-platform-user-ctx stream ls
```
Expected: Confirm proposed `spec.subjects` do not overlap with any existing stream in the same account.

#### Step 1: Create Stream Manifest
Copy [deploy/k8s/nack/defaults/03-stream.yaml](../../deploy/k8s/nack/defaults/03-stream.yaml) and configure `metadata.name`, `metadata.namespace: nats`, `spec.name`, `spec.subjects`, `spec.account`, `storage: file`, `replicas: 3`, and bounded retention (`maxAge`, `maxMsgs`, `maxBytes`).

#### Step 2: Dry-Run, Apply & Wait for NACK Reconciliation
```bash
kubectl apply -n nats --dry-run=server -f <stream-manifest>.yaml
```

```bash
kubectl apply -n nats -f <stream-manifest>.yaml
```

```bash
kubectl wait --for=condition=Ready stream/<cr-name> -n nats --timeout=60s
```

#### Verify
```bash
kubectl get stream/<cr-name> -n nats
```
Expected: `READY` status is `True`.

```bash
nats --context nats-<account>-platform-user-ctx stream info <STREAM_NAME>
```
Expected: `Storage: File`, `Replicas: 3`, all `3` broker replicas online with an elected leader, and subjects/limits matching the manifest.

```bash
kubectl logs -n nats deploy/nack --tail=20
```
Expected: Clean reconciliation log with zero errors.

#### Rollback
Remove the newly created Stream CRD (note: deletes any test messages already published to `<STREAM_NAME>`):
```bash
kubectl delete -n nats -f <stream-manifest>.yaml --ignore-not-found
```

```bash
kubectl get streams -n nats
```

---

### 2.2 Update

Modifies mutable stream configuration in the NACK `Stream` CRD manifest and reconciles via `kubectl apply`.

#### Mutability Rules
- **Mutable in-place**: `subjects`, `maxBytes`, `maxMsgs`, `maxAge`, `maxMsgsPerSubject`, `maxMsgSize`, `retention`, `discard`, `replicas`, `duplicateWindow`, `allowDirect`, `denyDelete`, `denyPurge`, `sealed`.
- **Immutable in NATS JetStream**: `spec.name` and `spec.storage` (`file` vs `memory`). Changing an immutable field fails NACK reconciliation and requires creating a new stream (or backing up, deleting, and recreating).
- **Retention warning**: Tightening `maxBytes`/`maxAge`/`maxMsgs` or switching `retention` (`limits` -> `workqueue` or `interest`) immediately deletes older or already-acknowledged messages matching the new rule. Ensure `spec.preventUpdate` is `false` (default) before applying updates.

#### Pre-Check
```bash
nats --context nats-<account>-platform-user-ctx stream info <STREAM_NAME>
```
Expected: Review current messages, bytes, replicas, and leader before editing limits.

```bash
nats --context nats-<account>-platform-user-ctx account info
```
Expected: Confirm sufficient account `Max File` headroom if raising `maxBytes` or `replicas`.

#### Apply Update
Edit `<stream-manifest>.yaml`, commit to Git, validate, and apply:

```bash
kubectl apply -n nats --dry-run=server -f <stream-manifest>.yaml
```

```bash
kubectl apply -n nats -f <stream-manifest>.yaml
```

```bash
kubectl wait --for=condition=Ready stream/<cr-name> -n nats --timeout=60s
```

#### Verify & Optional Runtime Actions
```bash
nats --context nats-<account>-platform-user-ctx stream info <STREAM_NAME>
```
Expected: Updated limits, subjects, or retention reflected cleanly.

```bash
kubectl logs -n nats deploy/nack --tail=20
```
Expected: Zero NACK reconciliation errors.

Optional runtime stream maintenance (`Platform User`):
```bash
nats --context nats-<account>-platform-user-ctx stream cluster step-down <STREAM_NAME>
```

```bash
nats --context nats-<account>-platform-user-ctx stream purge <STREAM_NAME> -f
```

#### Rollback
Restore `<stream-manifest>.yaml` to the previous Git version and re-apply (messages already dropped by a tighter retention limit cannot be recovered without a prior backup):
```bash
git checkout HEAD~1 -- <stream-manifest>.yaml
```

```bash
kubectl apply -n nats -f <stream-manifest>.yaml
```

```bash
kubectl wait --for=condition=Ready stream/<cr-name> -n nats --timeout=60s
```

---

### 2.3 Delete

Removes a stream cleanly via NACK CRD deletion. **Warning**: Deleting a `Stream` CRD permanently deletes all persisted messages across all `3` replicas unless `spec.preventDelete: true` is set.

#### Pre-Check
```bash
nats --context nats-<account>-platform-user-ctx consumer ls <STREAM_NAME>
```
Expected: Identify all durable consumers attached to `<STREAM_NAME>` so their `Consumer` CRDs are deleted first.

```bash
nats --context nats-<account>-platform-user-ctx stream info <STREAM_NAME>
```
Expected: Confirm persisted messages can be deleted (or back up first):

```bash
nats --context nats-<account>-platform-user-ctx stream backup <STREAM_NAME> <backup-dir>
```

#### Step 1: Delete Dependent Consumer CRDs First
Delete all NACK `Consumer` CRDs bound to `<STREAM_NAME>` ([Consumer Management](consumer.md#23-delete)).

#### Step 2: Delete Stream CRD
```bash
kubectl delete -n nats -f <stream-manifest>.yaml
```

#### Verify
```bash
kubectl get streams -n nats
```
Expected: `<cr-name>` no longer listed.

```bash
nats --context nats-<account>-platform-user-ctx stream ls
```
Expected: `<STREAM_NAME>` no longer present in the account.

#### Rollback
If the stream was deleted unintentionally, recreate the Stream CRD from Git and restore persisted messages from the pre-delete backup (consumer cursors must also be recreated via [Consumer Create](consumer.md#21-create)):
```bash
kubectl apply -n nats -f <stream-manifest>.yaml
```

```bash
kubectl wait --for=condition=Ready stream/<cr-name> -n nats --timeout=60s
```

```bash
nats --context nats-<account>-platform-user-ctx stream restore <STREAM_NAME> <backup-dir>
```
