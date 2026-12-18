# Stream Management

Standard NACK and NATS-guided procedures for JetStream stream lifecycle operations (`Create`, `Update`, `Delete`). Ensure [Overview](overview.md) prerequisites, target NACK `Account` CRD ([Account Management](account.md)), and `nats-<account>-platform-user-ctx` CLI context are ready first.

> **Governance Rule**: Streams are managed declaratively by SRE via NACK `Stream` CRDs (`jetstream.nats.io/v1beta2`) using [deploy/k8s/nack/defaults/03-default-events.stream.yaml](../../deploy/k8s/nack/defaults/03-default-events.stream.yaml) as the baseline template and storing tenant streams in `deploy/k8s/nack/tenants/<account>/streams/<stream>.yaml`. Because NACK runs with `--control-loop` (`--sync-interval=15s`), never create or edit permanent stream settings via `nats stream add/edit`. Application Users have zero stream admin permissions.

---

## 1. Naming & Baseline Defaults

| Parameter / Artifact | Convention / Standard (Option A: Suffix-Free CR) | Default Example |
| --- | --- | --- |
| Kubernetes CR (`metadata.name`) | `<stream>` lowercase domain name in `namespace: nats` (no `-stream` suffix for tenant CRs) | `default-stream` |
| JetStream Name (`spec.name`) | `<STREAM>` (`UPPERCASE_SNAKE_CASE`, immutable) | `DEFAULT_STREAM` |
| Account Binding (`spec.account`) | Target NACK `Account` CR `metadata.name` (`<account>`) | `default-account` |
| Tenant CRD File Path | `deploy/k8s/nack/tenants/<account>/streams/<stream>.yaml` | `deploy/k8s/nack/defaults/03-default-events.stream.yaml` |
| Storage & Replication | `storage: file`, `replicas: 3` | `file`, `replicas: 3` |
| Retention & Limits | Bounded `maxBytes`, `maxMsgs`, `maxAge` (`retention: limits`, `discard: old`) | `256MiB` (`268435456`), `10000`, `72h` |

For `DEFAULT`, the account slug is `default` for paths and CLI contexts, while `spec.account` and Account CRD references use `default-account`.

---

## 2. Stream Operations

### 2.1 Create

Provisions a replicated (`R=3`) JetStream stream via a NACK `Stream` CRD inside an existing tenant account `<account>`.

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
Copy [deploy/k8s/nack/defaults/03-default-events.stream.yaml](../../deploy/k8s/nack/defaults/03-default-events.stream.yaml) to `deploy/k8s/nack/tenants/<account>/streams/<stream>.yaml` and set `metadata.name: <stream>`, `metadata.namespace: nats`, `spec.name: <STREAM>`, `spec.subjects`, `spec.account` (the target Account CRD name), `storage: file`, `replicas: 3`, and bounded retention (`maxAge`, `maxMsgs`, `maxBytes`).

#### Step 2: Dry-Run, Apply & Wait for NACK Reconciliation
```bash
kubectl apply -n nats --dry-run=server -f deploy/k8s/nack/tenants/<account>/streams/<stream>.yaml
```

```bash
kubectl apply -n nats -f deploy/k8s/nack/tenants/<account>/streams/<stream>.yaml
```

```bash
kubectl wait --for=condition=Ready stream/<stream> -n nats --timeout=60s
```

#### Verify
```bash
kubectl get stream/<stream> -n nats
```
Expected: `READY` status is `True`.

```bash
nats --context nats-<account>-platform-user-ctx stream info <STREAM>
```
Expected: `Storage: File`, `Replicas: 3`, all `3` broker replicas online with an elected leader, and subjects/limits matching the manifest.

```bash
kubectl logs -n nats deploy/nack --tail=20
```
Expected: Clean reconciliation log with zero errors.

#### Rollback
Remove the newly created Stream CRD (note: deletes any test messages already published to `<STREAM>`):
```bash
kubectl delete -n nats -f deploy/k8s/nack/tenants/<account>/streams/<stream>.yaml --ignore-not-found
```

```bash
kubectl get streams -n nats
```

---

### 2.2 Update

Modifies mutable stream configuration in `deploy/k8s/nack/tenants/<account>/streams/<stream>.yaml` and reconciles via `kubectl apply`.

#### Mutability Rules
- **Mutable in-place**: `subjects`, `maxBytes`, `maxMsgs`, `maxAge`, `maxMsgsPerSubject`, `maxMsgSize`, `retention`, `discard`, `replicas`, `duplicateWindow`, `allowDirect`, `denyDelete`, `denyPurge`, `sealed`.
- **Immutable in NATS JetStream**: `spec.name` and `spec.storage` (`file` vs `memory`). Changing an immutable field fails NACK reconciliation and requires creating a new stream (or backing up, deleting, and recreating).
- **Retention warning**: Tightening `maxBytes`/`maxAge`/`maxMsgs` or switching `retention` (`limits` -> `workqueue` or `interest`) immediately deletes older or already-acknowledged messages matching the new rule. Ensure `spec.preventUpdate` is `false` (default) before applying updates.

#### Pre-Check
```bash
nats --context nats-<account>-platform-user-ctx stream info <STREAM>
```
Expected: Review current messages, bytes, replicas, and leader before editing limits.

```bash
nats --context nats-<account>-platform-user-ctx account info
```
Expected: Confirm sufficient account `Max File` headroom if raising `maxBytes` or `replicas`.

#### Apply Update
Edit `deploy/k8s/nack/tenants/<account>/streams/<stream>.yaml`, commit to Git, validate, and apply:

```bash
kubectl apply -n nats --dry-run=server -f deploy/k8s/nack/tenants/<account>/streams/<stream>.yaml
```

```bash
kubectl apply -n nats -f deploy/k8s/nack/tenants/<account>/streams/<stream>.yaml
```

```bash
kubectl wait --for=condition=Ready stream/<stream> -n nats --timeout=60s
```

#### Verify & Optional Runtime Actions
```bash
nats --context nats-<account>-platform-user-ctx stream info <STREAM>
```
Expected: Updated limits, subjects, or retention reflected cleanly.

```bash
kubectl logs -n nats deploy/nack --tail=20
```
Expected: Zero NACK reconciliation errors.

Optional runtime stream maintenance (`Platform User`):
```bash
nats --context nats-<account>-platform-user-ctx stream cluster step-down <STREAM>
```

```bash
nats --context nats-<account>-platform-user-ctx stream purge <STREAM> -f
```

#### Rollback
Restore `deploy/k8s/nack/tenants/<account>/streams/<stream>.yaml` to the previous Git version and re-apply (messages already purged by a tighter retention limit cannot be recovered in Phase 1):
```bash
git checkout HEAD~1 -- deploy/k8s/nack/tenants/<account>/streams/<stream>.yaml
```

```bash
kubectl apply -n nats -f deploy/k8s/nack/tenants/<account>/streams/<stream>.yaml
```

```bash
kubectl wait --for=condition=Ready stream/<stream> -n nats --timeout=60s
```

---

### 2.3 Delete

Removes a stream cleanly via NACK CRD deletion. **Warning**: Deleting a `Stream` CRD permanently deletes all persisted messages across all `3` replicas unless `spec.preventDelete: true` is set.

#### Pre-Check
```bash
nats --context nats-<account>-platform-user-ctx consumer ls <STREAM>
```
Expected: Identify all durable consumers attached to `<STREAM>` so their `Consumer` CRDs are deleted first.

```bash
nats --context nats-<account>-platform-user-ctx stream info <STREAM>
```
Expected: Confirm persisted messages can be permanently deleted (Phase 1 has no Backup/Restore; set `spec.preventDelete: true` to block accidental deletion).

#### Step 1: Delete Dependent Consumer CRDs First
Delete all NACK `Consumer` CRDs bound to `<STREAM>` ([Consumer Management](consumer.md#23-delete)).

#### Step 2: Delete Stream CRD
```bash
kubectl delete -n nats -f deploy/k8s/nack/tenants/<account>/streams/<stream>.yaml
```

#### Verify
```bash
kubectl get streams -n nats
```
Expected: `stream/<stream>` no longer listed.

```bash
nats --context nats-<account>-platform-user-ctx stream ls
```
Expected: `<STREAM>` no longer present in the account.

#### Rollback
**Persisted messages cannot be rolled back once deleted** because Backup & Restore are deferred in Phase 1 ([Scope](../scope.md)). To re-create only an empty stream schema from Git, re-apply the YAML manifest (and re-create consumers via [Consumer Create](consumer.md#21-create)):
```bash
kubectl apply -n nats -f deploy/k8s/nack/tenants/<account>/streams/<stream>.yaml
```

```bash
kubectl wait --for=condition=Ready stream/<stream> -n nats --timeout=60s
```
