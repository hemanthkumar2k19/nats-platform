# Server Management

Standard NATS-guided procedures for single-broker lifecycle operations (`nats-<ordinal>`). Ensure [Overview](overview.md) prerequisites and `nats-sys-user-ctx` CLI context ([Optional Workstation CLI Setup](../installation.md#optional-external-nlb--workstation-cli-contexts)) are active first.

> **Lame Duck Mode (LDM) Drain Design**: Client draining is built into every broker pod rather than executed as a separate Kubernetes node operation. Each `nats-<ordinal>` pod runs `preStop` LDM (`lameDuckGracePeriod: 10s` + `lameDuckDuration: 30s` inside `terminationGracePeriodSeconds: 60`) protected by `PDB maxUnavailable: 1`, and also supports an explicit in-pod `nats-server -sl=ldm` signal before pod termination.

## 1. Naming Convention

| Target / Artifact | Identifier | Notes |
| --- | --- | --- |
| Broker Pod | `nats-<ordinal>` (`nats-0`, `nats-1`, `nats-2`) | StatefulSet identity; tied 1:1 to `nats-js-nats-<ordinal>` PVC |
| Containers | `nats`, `reloader` | PID file at `/var/run/nats/nats.pid` |
| HTTP Monitor | `pod/nats-<ordinal>:8222` | Internal only (`/varz`, `/jsz`, `/raftz`) |
| LDM Lifecycle Hook | `preStop` (`lameDuckGracePeriod: 10s`, `lameDuckDuration: 30s`) | Protected by `terminationGracePeriodSeconds: 60` and `PDB maxUnavailable: 1` |

---

## 2. Per Operation Steps

### 2.1 Restart

Drains client connections gracefully via in-pod Lame Duck Mode (`LDM`) and restarts a single NATS broker cleanly without dropping messages or Raft quorum. Never restart `>= 2` brokers simultaneously on a 3-node cluster (`R=3` requires `2/3` quorum).

#### Pre-Check
```bash
kubectl get pdb,pods -n nats -o wide
```

```bash
nats --context nats-sys-user-ctx server ls
```
Expected: All `3` brokers online with healthy quorum and `PDB/nats` allowing disruption (`1` max unavailable).

#### Steps
1. Transfer JetStream meta leadership off the target broker if it is the current meta leader:
```bash
nats --context nats-sys-user-ctx server cluster step-down
```

2. Signal LDM inside the running pod (`10s` grace + `30s` client migration drain -> broker exits cleanly -> Kubernetes restarts container) **or** trigger `kubectl delete pod` (whose `preStop` lifecycle hook runs LDM automatically):
```bash
kubectl exec -n nats nats-<ordinal> -c nats -- nats-server -sl=ldm=/var/run/nats/nats.pid
```

*(Alternative Kubernetes pod recreate trigger -- fires `preStop` LDM automatically:)*
```bash
kubectl delete pod -n nats nats-<ordinal>
```

3. Wait for the broker pod to drain and return `Ready`:
```bash
kubectl wait --for=condition=Ready pod/nats-<ordinal> -n nats --timeout=120s
```

*(Alternative to gracefully drain and restart all 3 brokers sequentially one pod at a time:)*
```bash
kubectl rollout restart sts/nats -n nats
```

```bash
kubectl rollout status sts/nats -n nats
```

#### Verify
```bash
nats --context nats-sys-user-ctx server ls
```

```bash
nats --context nats-sys-user-ctx server report jetstream
```
Expected: `3/3` brokers online and synchronized.

#### Rollback
Restart/LDM drain is a transient operation with no persistent state change. If the restarted pod fails to return `Ready` after a recent Helm/config edit, inspect events and roll back via [Cluster Update](cluster.md#12-update):
```bash
kubectl describe pod -n nats nats-<ordinal>
```

---

### 2.2 Replace

Recovers from a corrupted/lost JetStream PVC (`nats-js-nats-<ordinal>`) or dead broker instance while the other `2` brokers remain healthy (`R=3` quorum intact). **Official NATS rule:** drain/evacuate if reachable and stop/delete the failed broker **before** calling `peer-remove`, then let the StatefulSet provision a fresh PVC and resync `R=3` streams over Raft.

#### Pre-Check
```bash
kubectl get pods,pvc -n nats -o wide
```

```bash
nats --context nats-sys-user-ctx server ls
```
Expected: At least `2` surviving brokers are healthy and JetStream has active quorum before replacing `nats-<ordinal>`.

#### Steps
1. If `nats-<ordinal>` is still reachable on the network, drain/evacuate Raft leadership and stream replicas off it before terminating:
```bash
nats --context nats-sys-user-ctx server cluster step-down
```

```bash
nats --context nats-sys-user-ctx server cluster evacuate nats-<ordinal>
```

2. Delete the failed broker pod (triggers `preStop` LDM if running; append `--force --grace-period=0` only if stuck `Terminating` on an unreachable dead node):
```bash
kubectl delete pod -n nats nats-<ordinal>
```

3. Delete its corrupted/lost PVC:
```bash
kubectl delete pvc -n nats nats-js-nats-<ordinal>
```

4. Wait until the old pod is gone, then remove the defunct peer from the JetStream meta group so Raft accepts the fresh replacement cleanly:
```bash
nats --context nats-sys-user-ctx server cluster peer-remove nats-<ordinal>
```

5. Wait for the `StatefulSet` to recreate `nats-<ordinal>`, bind a fresh `300Gi` PVC, and catch up via Raft:
```bash
kubectl wait --for=condition=Ready pod/nats-<ordinal> -n nats --timeout=180s
```

#### Verify
```bash
kubectl get pods,pvc -n nats -o wide
```

```bash
nats --context nats-sys-user-ctx server ls
```

```bash
nats --context nats-sys-user-ctx server report jetstream
```
*(If `DEFAULT_EVENTS` is deployed, verify all `3` replicas are synchronized:)*
```bash
nats --context nats-default-platform-user-ctx stream info DEFAULT_EVENTS
```

#### Rollback
- **Before deleting the PVC (`Step 3`)**: Abort safely by leaving the existing PVC intact and allowing the recreated pod to rejoin on restart.
- **After deleting the PVC (`Step 3`)**: **Irreversible** (rollback is not possible once a PVC/PV is deleted, and Phase 1 has no Backup/Restore). On an `R=3` cluster with `2` healthy peers, the fresh pod rebuilds its local replica automatically from Raft quorum once `Ready` (never delete `>= 2` PVCs).
