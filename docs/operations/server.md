# Server Management

Standard NATS-guided procedures for single-broker lifecycle operations (`nats-<ordinal>`). Ensure [Overview](overview.md) prerequisites and `nats-sys-user-ctx` CLI context ([Optional Workstation CLI Setup](../installation.md#optional-external-nlb--workstation-cli-contexts)) are active first.

> **Lame Duck Mode (LDM) Drain Design**: Client draining is built into every broker pod rather than executed as a separate Kubernetes node operation. Each `nats-<ordinal>` pod runs `preStop` LDM (`lameDuckGracePeriod: 10s` + `lameDuckDuration: 30s` inside `terminationGracePeriodSeconds: 60`) with SRE enforcing single-broker maintenance, and also supports an explicit in-pod `nats-server -sl=ldm` signal before pod termination.

## 1. Naming Convention

| Target / Artifact | Identifier | Notes |
| --- | --- | --- |
| Broker Pod | `nats-<ordinal>` (`nats-0`, `nats-1`, `nats-2`) | StatefulSet identity; tied 1:1 to `nats-js-nats-<ordinal>` PVC |
| Containers | `nats`, `reloader` | PID file at `/var/run/nats/nats.pid` |
| HTTP Monitor | `pod/nats-<ordinal>:8222` | Internal only (`/varz`, `/jsz`, `/raftz`) |
| LDM Lifecycle Hook | `preStop` (`lameDuckGracePeriod: 10s`, `lameDuckDuration: 30s`) | 60s termination grace; SRE checks quorum independently of PDB |

---

## 2. Per Operation Steps

### 2.1 Restart

Drains client connections gracefully via in-pod Lame Duck Mode (`LDM`) and restarts a single NATS broker cleanly while preserving Raft quorum when all replicas are healthy. Never restart `>= 2` brokers simultaneously on a 3-node cluster (`R=3` requires `2/3` quorum).

#### Pre-Check
```bash
kubectl get pdb,pods -n nats -o wide
```

```bash
nats --context nats-sys-user-ctx server ls
```
Expected: All `3` brokers online with healthy quorum and PDB/nats available. Check live Stream and Consumer replicas are current on all brokers before touching the target.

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

3. Confirm the old pod UID changed (for pod deletion), or the container restart count increased (for LDM signal). Only then wait for Ready:
```bash
kubectl wait --for=condition=Ready pod/nats-<ordinal> -n nats --timeout=120s
```

For a full three-broker restart, repeat the single-broker procedure only after the previous broker and all replicas are synchronized, or use the [staged broker rollout](overview.md#staged-broker-rollout).

#### Verify
```bash
nats --context nats-sys-user-ctx server ls
```

```bash
nats --context nats-sys-user-ctx server report jetstream
```
Expected: `3/3` brokers online and synchronized.

#### Rollback
Restart/LDM drain is a transient operation with no persistent state change. If the restarted pod fails to return `Ready` after a recent Helm/config edit, inspect events and use [staged rollback recovery](overview.md#staged-broker-rollout):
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

1. Freeze Helm changes and other broker maintenance. Confirm the surviving brokers have active meta quorum and all affected replicated streams and consumers retain quorum. If the target is reachable, step down its leadership when applicable. Evacuation is feasible only with eligible replacement capacity; in the three-broker Phase 1 cluster, R=3 cannot be fully placed on two survivors. Stop if the surviving replicas cannot safely support recovery.
2. Record StatefulSet, Pod and PVC identities and the exact active chart/values. Confirm PVC retention on StatefulSet deletion and ensure the failed broker is fenced or confirmed stopped before any force deletion. Orphan the StatefulSet to prevent the controller recreating the target before peer and PVC cleanup:

```bash
kubectl delete sts nats -n nats --cascade=orphan --wait=true
```

```bash
kubectl get pods,pvc -n nats -o wide
```

Verify both survivors remain running and the StatefulSet is absent. Pause any external automation that could recreate it.

3. Stop only the failed broker and wait for removal. If its node is unreachable, coordinate fencing and volume detachment with the infrastructure team before any forced deletion. Preserve survivor Pods and PVCs.

```bash
kubectl delete pod nats-<ordinal> -n nats --wait=true
```

4. Confirm the old process cannot reconnect, then remove the stopped peer from the meta group if still present. Check quorum before deleting only the failed PVC:

```bash
nats --context nats-sys-user-ctx server cluster peer-remove nats-<ordinal>
```

```bash
kubectl delete pvc nats-js-nats-<ordinal> -n nats --wait=true
```

5. Recreate the StatefulSet using the recorded chart and same active values; verify the rendered StatefulSet matches the surviving Pod template and PVC settings. Use [Overview](overview.md#operator-connectivity-and-change-preparation) chart/values arguments and keep `NATS_ROLLOUT_ARGS=()` for the identical surviving Pod template. No other broker should restart during replacement.

```bash
helm upgrade nats "$NATS_CHART" -n nats "${NATS_VALUES_ARGS[@]}" "${NATS_ROLLOUT_ARGS[@]}" --wait
```

```bash
kubectl wait --for=condition=Ready pod/nats-<ordinal> -n nats --timeout=180s
```

Confirm survivor adoption, new PVC identity and Raft catch-up. Stop and escalate if the replacement cannot rejoin or any surviving broker becomes unhealthy.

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
*(If `DEFAULT_STREAM` is deployed, verify all `3` replicas are synchronized:)*
```bash
nats --context nats-default-platform-user-ctx stream info DEFAULT_STREAM
```

#### Rollback
- Before peer/PVC removal, recreate the original StatefulSet with recorded chart and values and retain existing PVCs if safe. Verify adoption and replica health.
- After peer removal or PVC deletion, recover forward using the surviving replicas and a fresh PVC. Never remove another PVC or peer while recovery is incomplete. If quorum is lost, follow [Incident Triage](troubleshooting.md).

References: [Non-cascading StatefulSet deletion](https://kubernetes.io/docs/tutorials/stateful-application/basic-stateful-set/#non-cascading-delete) and [Kubernetes StatefulSet force deletion](https://kubernetes.io/docs/tasks/run-application/force-delete-stateful-set-pod/).
