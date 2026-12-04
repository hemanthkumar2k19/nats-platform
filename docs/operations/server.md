# Server Management

Standard NATS-guided procedures for single-broker lifecycle operations (`nats-<ordinal>`). Ensure [Overview](overview.md) prerequisites and `nats-sys-user-ctx` CLI context ([Cluster Validation](cluster.md#2-cluster-validation--cli-context-setup)) are active first.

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

- **When / Rule**: Restarting a single NATS broker cleanly without dropping client messages or Raft quorum. Never restart `>= 2` brokers simultaneously on a 3-node cluster (`R=3` requires `2/3` quorum). Kubernetes `preStop` automatically triggers Lame Duck Mode (`LDM`) on pod termination.
- **Pre-Check**:
  ```bash
  kubectl get pods -n nats
  nats --context nats-sys-user-ctx server ls
  ```
- **Steps**:
  ```bash
  # Optional: step down JetStream meta-leader if targeting the current meta-leader pod
  nats --context nats-sys-user-ctx server cluster step-down

  # Single-broker graceful restart (triggers preStop LDM -> recreate)
  kubectl delete pod -n nats nats-<ordinal>
  kubectl wait --for=condition=Ready pod/nats-<ordinal> -n nats --timeout=120s
  ```
  *(To gracefully restart all 3 brokers sequentially one pod at a time, run `kubectl rollout restart sts/nats -n nats && kubectl rollout status sts/nats -n nats`.)*
- **Verify / Note**:
  ```bash
  nats --context nats-sys-user-ctx server ls
  nats --context nats-sys-user-ctx server report jetstream
  ```

---

### 2.2 Drain

- **When / Rule**: Gracefully evicting client connections and Raft leadership from a broker before underlying Kubernetes worker node maintenance (`kubectl drain`) or controlled server shutdown. `PDB maxUnavailable: 1` enforces one-node-at-a-time safety.
- **Pre-Check**:
  ```bash
  kubectl get pdb,pods -n nats -o wide
  nats --context nats-sys-user-ctx server ls
  ```
- **Steps**:
  1. Transfer JetStream leadership off the node cleanly:
     ```bash
     nats --context nats-sys-user-ctx server cluster step-down
     # Only if retiring the host long-term (moves stream replicas off nats-<ordinal>):
     # nats --context nats-sys-user-ctx server cluster evacuate nats-<ordinal>
     ```
  2. **For Kubernetes worker node maintenance** (recommended path -- `kubectl drain` triggers the pod `preStop` LDM hook automatically):
     ```bash
     kubectl cordon <worker-node>
     kubectl drain <worker-node> --ignore-daemonsets --delete-emptydir-data
     ```
  3. **To manually signal Lame Duck Mode inside a running pod** (drains clients over `10s + 30s` and exits cleanly):
     ```bash
     kubectl exec -n nats nats-<ordinal> -c nats -- nats-server -sl=ldm=/var/run/nats/nats.pid
     ```
- **Verify / Note**:
  ```bash
  nats --context nats-sys-user-ctx server ls
  # Re-enable scheduling once node maintenance finishes:
  kubectl uncordon <worker-node>
  ```
  *(Because `podAntiAffinity` requires 1 worker node per broker, a drained broker pod stays `Pending` until `<worker-node>` is uncordoned or a replacement worker node joins.)*

---

### 2.3 Replace

- **When / Rule**: Recovering from a corrupted/lost JetStream PVC (`nats-js-nats-<ordinal>`) or permanent worker node loss while the other `2` brokers remain healthy (`R=3` quorum intact). **Official NATS rule:** ensure the failed broker is stopped/deleted **before** calling `peer-remove`, then let the StatefulSet provision a fresh PVC and resync `R=3` streams over Raft.
- **Pre-Check**:
  ```bash
  kubectl get pods,pvc -n nats -o wide
  nats --context nats-sys-user-ctx server ls
  ```
  *(Confirm at least `2` surviving brokers are healthy and JetStream has active quorum before replacing the failed broker.)*
- **Steps**:
  1. Ensure no healthy worker node issue keeps the old pod stuck (`kubectl cordon <failed-worker-node>` if node hardware died), delete the failed pod, and delete its corrupted/lost PVC:
     ```bash
     kubectl delete pod -n nats nats-<ordinal>
     kubectl delete pvc -n nats nats-js-nats-<ordinal>
     ```
     *(Add `--force --grace-period=0` on `delete pod` only if the pod is stuck `Terminating` on an unreachable dead node.)*
  2. Wait until the old pod is terminated, then remove the defunct peer from the JetStream meta group so Raft accepts the fresh replacement cleanly:
     ```bash
     nats --context nats-sys-user-ctx server cluster peer-remove nats-<ordinal>
     ```
  3. Wait for the `StatefulSet` to recreate `nats-<ordinal>`, bind a fresh `200Gi` PVC, and catch up via Raft:
     ```bash
     kubectl wait --for=condition=Ready pod/nats-<ordinal> -n nats --timeout=180s
     ```
- **Verify / Note**:
  ```bash
  kubectl get pods,pvc -n nats -o wide
  nats --context nats-sys-user-ctx server ls
  nats --context nats-sys-user-ctx server report jetstream
  ```
  *(If `DEFAULT_STREAM` is deployed, verify `nats --context nats-default-platform-user-ctx stream info DEFAULT_STREAM` shows all `3` replicas online and synchronized.)*
