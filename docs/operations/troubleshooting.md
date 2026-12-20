# Phase 1 Incident Triage & Troubleshooting

Single-cluster Day-2 troubleshooting procedures for SRE within Phase 1 scope (`3-node cluster`, `R=3`, no Backup/Restore, no DR). Always check [Overview](overview.md) prerequisites and avoid deleting PVCs or PVs unless replacing a failed broker per [Server Replace](server.md#22-replace) or permanently decommissioning.

> **Irreversible Deletion Warning**: Because Backup & Restore are deferred in Phase 1 ([Scope](../scope.md)), deleting PVCs/PVs permanently destroys local stream data. Never delete more than `1` broker PVC at a time on an `R=3` cluster.

SRE owns incident triage and platform recovery. Notify affected Application Teams with impact and expected next update; involve Kubernetes infrastructure for node/storage failure and the observability owner for missing metrics. Record incident timeline, affected resources, decisions and verification in Jira. Close after quorum, replica health, helper reconciliation and affected application behavior recover, or record the accepted unrecoverable impact.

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
- **`Authorization Violation` inside NACK/Surveyor after Secret edit**: Broker and Surveyor env-injected passwords are read at startup; NACK obtains credentials from the Account Secret and may cache connections. Follow [User Rotation](user.md#option-b-rotate-password-secret-update--rolling-pod-restart) and the staged broker rollout, with role-specific helper restarts.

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
- **Stream hit `maxBytes` / `maxMsgs` (`discard: new` or account quota reached)**: Increase bounded `maxBytes` / `max_file` only within cluster headroom (`sum(max_file / 3) <= approved allocation ceiling` (178Gi at the current 210Gi store limit)).
- **Node PVC approaching approved physical ceiling (`> 85%`)**: Inspect actual filesystem/PVC usage, separately from JetStream-reported store usage.
  - Only after owner approval of irreversible data loss and affected workload coordination, clear backlog explicitly (`nats --context nats-<account>-platform-user-ctx stream purge <STREAM> -f`).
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
- **Immutable field edit rejected**: NACK cannot change `Stream` `spec.name` / `storage` in-place; Phase 1 also treats Consumer identity, delivery policy, ACK policy and filter edits as coordinated replacement fields; revert the YAML edit, or follow Delete + Recreate in [Stream](stream.md) / [Consumer](consumer.md) (noting permanent message/cursor loss in Phase 1).
- **Parent not ready / quota exceeded**: Confirm `Account` CR is `READY=True` before `Stream`, and `Stream` CR is `READY=True` before `Consumer`, and check account `Max Streams` / `Max Consumers` / `Max File`.

---

## 4. Configuration Reload, Authentication & Connectivity

- Check the selected Kubernetes/NATS contexts and target endpoint. Compare live Helm values and image versions to the approved environment record.
- Inspect NATS and reloader logs on every broker. A ConfigMap update and successful Helm command do not prove a valid reload. Check actual broker config/ACLs and the user's real credentials per [User Operations](user.md). Restore the last working config if reload fails; use the staged rollback procedure if a template change fails.
- For authentication failures, distinguish incorrect credentials/Secret copies, stale broker environment variables, and ACL denials. Confirm old/new password status broker-by-broker before restarting helpers or application workloads.
- For NLB/client connectivity, check DNS, listener and target health, Service endpoints, namespace policies and source subnet firewall. Compare a known-good in-cluster client with the authorized external client path. Verify internal-only monitoring access and approved client reconnect behavior.
- If Surveyor data is missing, check scrape `up`, `/healthz`, surveyed vs expected server counts, Surveyor logs and system credential connectivity. Notify the observability owner and use [Surveyor Operations](surveyor.md).

## 5. Consumer Backlog, Redelivery & Processing Failures

Inspect the exact Stream and durable from the Platform User context:

```bash
nats --context nats-<account>-platform-user-ctx consumer info <STREAM> <CONSUMER>
```

Check pending, ACK pending, waiting pulls, ACK floor progress, redelivery count, effective ACK timeout/backoff and Stream limits. Coordinate with the Application Team to check connection health, worker concurrency, processing latency and downstream dependencies. Do not add workers or increase ACK limits without checking memory and delivery behavior. Exhausted deliveries and terminated messages require the approved application failure record, investigation and replay decision. Phase 1 has no automated DLQ. Capture stream sequence and retention state before any approved replay or replacement; never ACK live messages simply to test or clear an incident. Use [Consumer Operations](consumer.md) and [Consumer Guide](../app-guides/consumer-guide.md).

## 6. Multi-Broker Outage (`>= 2/3` Brokers Down -- Raft Quorum Lost)

When `2` or `3` brokers are down simultaneously on an `R=3` cluster, JetStream metadata changes and R=3 Stream/Consumer operations that require quorum become unavailable. Core NATS connectivity may remain on surviving brokers. Verify each affected workload separately.

#### Assess Remaining State (Do NOT Delete PVCs)
```bash
kubectl get pods,pvc -n nats -o wide
```

#### Recovery Rules (Phase 1)
1. **If underlying PVCs (`nats-js-nats-0..2`) are still intact**: Do **not** run `peer-remove` or delete PVCs. Once Kubernetes infrastructure restores worker nodes and at least `2/3` broker pods mount their existing PVCs and start, JetStream Raft automatically re-elects quorum and resumes with intact data.
2. **If quorum cannot be restored because `>= 2` PVCs are permanently destroyed**: Because Backup, Restore, and DR are out of scope in Phase 1 ([Scope](../scope.md)), lost `R=3` stream data cannot be restored. Reprovision cleanly via [Day-0 Installation](../installation.md) and recreate tenant CRDs (empty streams).
