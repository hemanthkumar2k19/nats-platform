# Phase 1 Incident Triage & Troubleshooting

Single-cluster Day-2 troubleshooting procedures for SRE within Phase 1 scope (`3-node cluster`, `R=3`, no Backup/Restore, no DR). Always check [Overview](overview.md) prerequisites and avoid deleting PVCs or PVs unless replacing a failed broker per [Server Replace](server.md#22-replace) or permanently decommissioning.

> **Irreversible Deletion Warning**: Because Backup & Restore are deferred in Phase 1 ([Scope](../scope.md)), deleting PVCs/PVs permanently destroys local stream data. Never delete more than `1` broker PVC at a time on an `R=3` cluster.

---

## 1. Broker Pod `Pending`, `CrashLoopBackOff`, or Not `Ready`

#### Inspect Pod Events & Logs
```bash
kubectl describe pod -n nats nats-<ordinal>
```

```bash
kubectl logs -n nats nats-<ordinal> -c nats --tail=50
```

```bash
kubectl logs -n nats nats-<ordinal> -c reloader --tail=30
```

#### Common Causes & Actions
- **`Pending` (`podAntiAffinity` / PVC bind)**: All `3` broker pods require `3` separate Ready worker nodes and `300Gi` PV binding. If a worker node is down, coordinate node replacement with Kubernetes infrastructure.
- **`OOMKill` (`Exit Code 137`)**: Check `kubectl describe pod` last state; verify `GOMEMLIMIT: "3200MiB"` inside `4Gi` limit and check for runaway consumer dedup/unacked leader memory via `nats --context nats-sys-user-ctx server report jetstream`.
- **`Authorization Violation` inside NACK/Surveyor after Secret edit**: Running pods cache `container.env` from boot; roll `sts/nats`, `deployment/nack`, or `deployment/nats-surveyor` so containers pick up updated Secret values.

---

## 2. JetStream Disk Saturation / Write Rejections (`ENOSPC`)

#### Inspect Cluster & Account Usage
```bash
nats --context nats-sys-user-ctx server report jetstream
```

```bash
nats --context nats-default-platform-user-ctx account info
```

#### Actions
- **Stream hit `maxBytes` / `maxMsgs` (`discard: new` or account quota reached)**: Increase bounded `maxBytes` / `max_file` only within cluster headroom (`sum(max_file / 3) <= 178Gi` across `210Gi` `fileStore.maxSize`).
- **Node PVC approaching `300Gi` physical ceiling (`> 85%`)**:
  - In non-production dev streams where data loss is acceptable, clear backlog explicitly (`nats --context nats-<account>-platform-user-ctx stream purge <STREAM> -f`).
  - To expand PVC capacity online on an expandable StorageClass, follow PVC expansion in [Cluster Update](cluster.md#12-update).

---

## 3. NACK `Account`, `Stream`, or `Consumer` Stuck `READY=False`

#### Inspect CRD Status & Controller Logs
```bash
kubectl get accounts,streams,consumers -n nats
```

```bash
kubectl describe <kind>/<name> -n nats
```

```bash
kubectl logs -n nats deploy/nack --tail=50
```

#### Common Causes & Actions
- **Auth failure (`Authorization Violation`)**: Verify `<account>-platform-auth` Secret matches `nats-values.yaml` and `Account` CRD `spec.user.secret.name`.
- **Immutable field edit rejected**: NACK cannot change `Stream` `spec.name` / `storage` or `Consumer` `streamName` / `durableName` / `deliverPolicy` / `ackPolicy` / `filterSubject` in-place; revert the YAML edit, or follow Delete + Recreate in [Stream](stream.md) / [Consumer](consumer.md) (noting permanent message/cursor loss in Phase 1).
- **Parent not ready / quota exceeded**: Confirm `Account` CR is `READY=True` before `Stream`, and `Stream` CR is `READY=True` before `Consumer`, and check account `Max Streams` / `Max Consumers` / `Max File`.

---

## 4. Multi-Broker Outage (`>= 2/3` Brokers Down -- Raft Quorum Lost)

When `2` or `3` brokers are down simultaneously on an `R=3` cluster, JetStream stops accepting metadata writes and `R=3` stream reads/writes to prevent split-brain corruption.

#### Assess Remaining State (Do NOT Delete PVCs)
```bash
kubectl get pods,pvc -n nats -o wide
```

#### Recovery Rules (Phase 1)
1. **If underlying PVCs (`nats-js-nats-0..2`) are still intact**: Do **not** run `peer-remove` or delete PVCs. Once Kubernetes infrastructure restores worker nodes and at least `2/3` broker pods mount their existing PVCs and start, JetStream Raft automatically re-elects quorum and resumes with intact data.
2. **If `>= 2` PVCs are permanently destroyed**: Because Backup, Restore, and DR are out of scope in Phase 1 ([Scope](../scope.md)), lost `R=3` stream data cannot be restored. Reprovision cleanly via [Day-0 Installation](../installation.md) and recreate tenant CRDs (empty streams).
