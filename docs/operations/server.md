# Server Management

Standard NATS-guided procedures for single-broker lifecycle operations (`nats-<ordinal>`). Ensure [Overview](overview.md) prerequisites and `nats-sys-user-ctx` CLI context ([Installation Step 4](../installation.md#step-4-set-up-nlb-endpoint--cli-contexts)) are active first.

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

Restarts a single NATS broker cleanly without dropping client messages or Raft quorum. Never restart `>= 2` brokers simultaneously on a 3-node cluster (`R=3` requires `2/3` quorum). Kubernetes `preStop` automatically triggers Lame Duck Mode (`LDM`) on pod termination.

#### Pre-Check
```bash
kubectl get pods -n nats
```

```bash
nats --context nats-sys-user-ctx server ls
```
Expected: All `3` brokers online with healthy quorum before restarting any pod.

#### Steps
Step down JetStream meta-leader first if targeting the current meta-leader pod:
```bash
nats --context nats-sys-user-ctx server cluster step-down
```

Delete the single broker pod (triggers `preStop` LDM -> StatefulSet recreate):
```bash
kubectl delete pod -n nats nats-<ordinal>
```

Wait until the restarted pod is Ready:
```bash
kubectl wait --for=condition=Ready pod/nats-<ordinal> -n nats --timeout=120s
```

*(Alternative to roll all 3 brokers sequentially one pod at a time:)*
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

#### Rollback
Restart is a transient pod operation with no state rollback. If the restarted pod fails to return `Ready` after a recent Helm/config edit, roll back the Helm revision in [Cluster Update](cluster.md#12-update):
```bash
kubectl describe pod -n nats nats-<ordinal>
```

---

### 2.2 Drain

Gracefully evicts client connections and Raft leadership from a broker before underlying Kubernetes worker node maintenance (`kubectl drain`) or controlled shutdown. `PDB maxUnavailable: 1` enforces one-node-at-a-time safety.

#### Pre-Check
```bash
kubectl get pdb,pods -n nats -o wide
```

```bash
nats --context nats-sys-user-ctx server ls
```

#### Steps
1. Transfer JetStream meta leadership off the node cleanly:
```bash
nats --context nats-sys-user-ctx server cluster step-down
```

*(Only if retiring the host permanently, also evacuate stream replicas off `nats-<ordinal>`:)*
```bash
nats --context nats-sys-user-ctx server cluster evacuate nats-<ordinal>
```

2. Cordon and drain the worker node (`kubectl drain` triggers the pod `preStop` LDM hook automatically):
```bash
kubectl cordon <worker-node>
```

```bash
kubectl drain <worker-node> --ignore-daemonsets --delete-emptydir-data
```

*(Optional manual LDM signal inside a running pod if draining without deleting the pod via Kubernetes:)*
```bash
kubectl exec -n nats nats-<ordinal> -c nats -- nats-server -sl=ldm=/var/run/nats/nats.pid
```

#### Complete Maintenance & Re-Enable Node
Once maintenance finishes, uncordon the worker node so `nats-<ordinal>` can reschedule onto it (`podAntiAffinity` keeps `nats-<ordinal>` `Pending` while its dedicated node stays cordoned):
```bash
kubectl uncordon <worker-node>
```

```bash
kubectl wait --for=condition=Ready pod/nats-<ordinal> -n nats --timeout=120s
```

```bash
nats --context nats-sys-user-ctx server ls
```

#### Rollback (Abort Maintenance)
If maintenance is aborted after cordoning or draining, uncordon the node immediately and wait for pod recovery:
```bash
kubectl uncordon <worker-node>
```

```bash
kubectl wait --for=condition=Ready pod/nats-<ordinal> -n nats --timeout=120s
```

---

### 2.3 Replace

Recovers from a corrupted/lost JetStream PVC (`nats-js-nats-<ordinal>`) or permanent worker node loss while the other `2` brokers remain healthy (`R=3` quorum intact). **Official NATS rule:** ensure the failed broker is stopped/deleted **before** calling `peer-remove`, then let the StatefulSet provision a fresh PVC and resync `R=3` streams over Raft.

#### Pre-Check
```bash
kubectl get pods,pvc -n nats -o wide
```

```bash
nats --context nats-sys-user-ctx server ls
```
Expected: At least `2` surviving brokers are healthy and JetStream has active quorum before replacing the failed broker.

#### Steps
1. If hardware failed on the underlying node, cordon the failed node first:
```bash
kubectl cordon <failed-worker-node>
```

2. Delete the failed pod (append `--force --grace-period=0` only if stuck `Terminating` on an unreachable node):
```bash
kubectl delete pod -n nats nats-<ordinal>
```

3. Delete its corrupted/lost PVC:
```bash
kubectl delete pvc -n nats nats-js-nats-<ordinal>
```

4. After the old pod is terminated, remove the defunct peer from the JetStream meta group so Raft accepts the fresh replacement cleanly:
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
*(If `DEFAULT_STREAM` is deployed, verify all `3` replicas are synchronized:)*
```bash
nats --context nats-default-platform-user-ctx stream info DEFAULT_STREAM
```

#### Rollback
- **Before deleting the PVC (`Step 3`)**: Abort safely by running `kubectl uncordon <failed-worker-node>` (if cordoned) and letting the existing pod/PVC restart.
- **After deleting the PVC (`Step 3`)**: Irreversible on that node's copy; the fresh pod automatically rebuilds its local files from the remaining `2/3` Raft quorum once `Ready`.
