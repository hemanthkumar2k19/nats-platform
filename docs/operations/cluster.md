# Cluster Management (Day-2 Operations)

Day-2 Helm and NATS-guided procedures strictly for the **NATS Server Cluster (`StatefulSet/nats`)**: upgrading NATS, updating cluster config/storage, scaling broker count, and decommissioning the NATS release.

- **Day-0 Initial Setup**: For first-time cluster install, Secrets, CLI context setup, and Smoke tests, see [Day-0 Installation Guide](../installation.md).
- **Helper Components**: NACK and NATS Surveyor are managed separately in [NACK Management](nack.md) and [Surveyor Management](surveyor.md).
- **Prerequisites**: Ensure [Overview](overview.md) prerequisites, `NATS_CLIENT_NLB` / connectivity, and `nats-sys-user-ctx` ([Optional Workstation CLI Setup](../installation.md#optional-external-nlb--workstation-cli-contexts)) are active.

---

## 1. Cluster Operations

### 1.1 Upgrade

Upgrades the vendored `nats/nats` Helm chart (`2.15.3` -> `<NEW_VERSION>`) from the official upstream repo (`https://nats-io.github.io/k8s/helm/charts/` -> `deploy/k8s/charts/` -> internal Git push). Kubernetes rolls `nats` pods in reverse ordinal order (`2 -> 1 -> 0`), protected by `PDB maxUnavailable: 1` and `preStop` Lame Duck Mode (`10s + 30s`).

#### Pre-Check
```bash
helm list -n nats
```
Expected: `nats` release in `deployed` status.

```bash
nats --context nats-sys-user-ctx server ls
```
Expected: All `3` brokers (`nats-0`, `nats-1`, `nats-2`) online with an active JetStream meta leader.

#### Step 1: Pull Latest `.tgz` from Public Repo & Push to Internal Git Repo
Add and refresh the official NATS Helm repo, download `nats-<NEW_VERSION>.tgz` into `deploy/k8s/charts/`, retire the old archive, and push to the internal Git repository:

```bash
helm repo add nats https://nats-io.github.io/k8s/helm/charts/
```

```bash
helm repo update
```

```bash
helm search repo nats/nats --versions
```

```bash
helm pull nats/nats --version <NEW_VERSION> -d deploy/k8s/charts/
```

```bash
rm deploy/k8s/charts/nats-<OLD_VERSION>.tgz
```

```bash
git add deploy/k8s/charts/
```

```bash
git commit -m "chore: vendor nats <NEW_VERSION> chart"
```

```bash
git push
```

#### Step 2: Dry-Run, Step Down Meta Leader & Upgrade NATS Release
```bash
helm template nats ./deploy/k8s/charts/nats-<NEW_VERSION>.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml | kubectl apply -n nats --dry-run=server -f -
```

```bash
nats --context nats-sys-user-ctx server cluster step-down
```

```bash
helm upgrade nats ./deploy/k8s/charts/nats-<NEW_VERSION>.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml --wait
```
*(Add `-f deploy/k8s/nats/dev-values/nats-lb-values.yaml` if the L4 NLB overlay is active. Never use `--reuse-values`.)*

#### Verify
```bash
kubectl rollout status sts/nats -n nats
```
Expected: `statefulset rolling update complete 3 pods at revision ...`.

```bash
nats --context nats-sys-user-ctx server ls
```
Expected: All `3` brokers online at `<NEW_VERSION>` with healthy Raft quorum.

#### Rollback
If upgraded pods fail health or quorum checks, list prior Helm revisions and roll back cleanly (verify JetStream release notes before rolling back across major on-disk format changes):
```bash
helm history nats -n nats
```

```bash
helm rollback nats <PREV_REVISION> -n nats --wait
```

```bash
kubectl rollout status sts/nats -n nats
```

```bash
nats --context nats-sys-user-ctx server ls
```

---

### 1.2 Update

Applies configuration updates in `deploy/k8s/nats/dev-values/nats-values.yaml`:
- **Config-only (`nats.conf` accounts, quotas, ACLs)**: `reloader` sidecar sends `SIGHUP` for zero-downtime live reload.
- **Pod spec (`resources`, `env`, `GOMEMLIMIT`, `terminationGracePeriodSeconds`)**: Triggers a rolling StatefulSet restart with Lame Duck Mode (`preStop`).
- **PVC size (`fileStore.pvc.size`)**: `volumeClaimTemplates` are immutable; patch PVCs (`nats-js-nats-{0,1,2}`) and delete the StatefulSet with `--cascade=orphan` before running `helm upgrade`.

#### Pre-Check
```bash
git pull
```
Expected: Local repository clean and synced with target Git branch.

```bash
helm template nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml | kubectl apply -n nats --dry-run=server -f -
```
Expected: Zero YAML syntax or API validation errors on ConfigMap, Service, or PDB.

#### Apply Config / Resource Update
```bash
helm upgrade nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml --wait
```
*(For PVC resize only, first patch PVC sizes and orphan-delete `sts/nats` on an expandable StorageClass, then run the `helm upgrade` command above.)*

#### Verify
```bash
kubectl logs -n nats nats-0 -c reloader --tail=20
```
Expected: Clean config reload (`SIGHUP` sent) with no errors if `nats.conf` changed.

```bash
nats --context nats-sys-user-ctx server ls
```
Expected: All `3` brokers online with healthy cluster quorum.

#### Rollback
For config or Pod-spec changes, roll back to the previous Helm revision (`reloader` applies the prior `nats.conf` via `SIGHUP`, or rolls pods back). Block PVCs cannot shrink online after expansion:
```bash
helm history nats -n nats
```

```bash
helm rollback nats <PREV_REVISION> -n nats --wait
```

```bash
nats --context nats-sys-user-ctx server ls
```

---

### 1.3 Add Node

Scales the NATS StatefulSet up in **odd increments (`3 -> 5 -> 7`)** to preserve Raft quorum. Because `podAntiAffinity` requires one worker node per broker pod, verify with the Kubernetes infrastructure team that at least `5` `Ready` worker nodes (`>= 2 vCPU / 8 GB`, `300Gi` PV quota) already exist before scaling.

#### Pre-Check
```bash
kubectl get nodes -o wide
```
Expected: At least `5` `Ready` worker nodes visible (if fewer than `5`, stop and request worker node capacity from the Kubernetes infra team).

```bash
nats --context nats-sys-user-ctx server ls
```
Expected: Existing `3` brokers online and healthy.

#### Update Values & Scale NATS StatefulSet (`3 -> 5`)
Update `config.cluster.replicas: 5` in `deploy/k8s/nats/dev-values/nats-values.yaml`, commit/push to Git, then apply:

```bash
helm upgrade nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml --wait
```

After `nats-3` and `nats-4` join, update `config.expectedServers: 5` in `deploy/k8s/nats-surveyor/dev-values/nats-surveyor-values.yaml` per [Surveyor Update](surveyor.md#12-update).

#### Verify
```bash
kubectl get pods,pvc -n nats -o wide
```
Expected: `5` `nats` pods (`2/2`) on `5` distinct worker nodes with `5` `Bound` PVCs.

```bash
nats --context nats-sys-user-ctx server ls
```
Expected: All `5` servers active in the cluster and JetStream meta group.

#### Rollback
If scale-out fails to schedule or stabilize, **do not** run `helm rollback` blindly if new peers already joined JetStream Raft. Revert cleanly using [1.4 Remove Node](#14-remove-node) (`evacuate` if joined -> revert `replicas: 3` + `helm upgrade` -> wait pod termination -> `peer-remove` -> delete `nats-js-nats-4`/`3` PVCs -> revert `expectedServers: 3` via [Surveyor Update](surveyor.md#12-update)).

---

### 1.4 Remove Node

Scales the NATS StatefulSet down in **odd increments (`5 -> 3`, removing `nats-4` and `nats-3`)**. Per official NATS guidance: **evacuate assets while running, shrink the StatefulSet (`stop` servers) first, and only then run `peer-remove` one server at a time**. Never run `peer-remove` against an active server.

#### Pre-Check
```bash
nats --context nats-sys-user-ctx server ls
```
Expected: `5` servers online with healthy quorum.

```bash
nats --context nats-sys-user-ctx server report jetstream
```
Expected: All streams/replicas healthy across surviving brokers (`nats-0..2`) with no offline peers.

#### Step 1: Evacuate Leaving Brokers
```bash
nats --context nats-sys-user-ctx server cluster evacuate nats-4
```

```bash
nats --context nats-sys-user-ctx server cluster evacuate nats-3
```

#### Step 2: Shrink StatefulSet (`5 -> 3`) & Wait for Pod Termination
Update `config.cluster.replicas: 3` in `deploy/k8s/nats/dev-values/nats-values.yaml`, commit/push to Git, apply, and wait for termination:

```bash
helm upgrade nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml --wait
```

```bash
kubectl wait --for=delete pod/nats-4 pod/nats-3 -n nats --timeout=120s
```

Update `config.expectedServers: 3` via [Surveyor Update](surveyor.md#12-update).

#### Step 3: Remove Stopped Peers & Orphaned PVCs
```bash
nats --context nats-sys-user-ctx server cluster peer-remove nats-4
```

```bash
nats --context nats-sys-user-ctx server cluster peer-remove nats-3
```

```bash
kubectl delete pvc -n nats nats-js-nats-4 nats-js-nats-3
```

#### Verify
```bash
kubectl get pods,pvc -n nats
```
Expected: `3` `nats` pods (`nats-0..2`) and `3` PVCs (`nats-js-nats-0..2`).

```bash
nats --context nats-sys-user-ctx server ls
```
Expected: `3` active brokers with healthy JetStream quorum.

#### Rollback
Scale-in is **irreversible** once `peer-remove` and orphaned PVC deletions execute. To restore capacity later, follow [1.3 Add Node](#13-add-node). Before deleting `nats-js-nats-4`/`3`, aborting requires reverting `replicas: 5` and running `helm upgrade` (plus `expectedServers: 5` in [Surveyor Update](surveyor.md#12-update)).

---

### 1.5 Delete

Decommissions the NATS cluster release and persisted JetStream data (`PVCs`, `Secrets`, `Namespace`). Deleting PVCs permanently destroys all JetStream streams.

#### Pre-Check
```bash
nats --context nats-sys-user-ctx server report jetstream
```
Expected: Confirm all listed streams are approved for permanent deletion (Backup & Restore are deferred in Phase 1 per [Scope](../scope.md); deleting PVCs destroys all messages permanently).

#### Step 1: Delete CRDs & Helper Releases
1. Delete all JetStream CRDs cleanly (via [Account Delete](account.md#23-delete), or clear defaults):
```bash
kubectl delete accounts,streams,consumers -n nats --all --ignore-not-found
```
2. Uninstall Surveyor ([Surveyor Delete](surveyor.md#14-delete)) and NACK ([NACK Delete](nack.md#14-delete)).

#### Step 2: Uninstall NATS Release & Clean Up PVCs, Secrets & Namespace
```bash
helm uninstall nats -n nats
```

```bash
kubectl delete pvc,secret -n nats --all
```

```bash
kubectl delete namespace nats
```

#### Step 3: Clean Up Local CLI Contexts
```bash
nats context rm nats-sys-user-ctx -f
```

```bash
nats context rm nats-default-platform-user-ctx -f
```

```bash
nats context rm nats-default-app-user-ctx -f
```

#### Verify
```bash
kubectl get ns nats
```
Expected: `Error from server (NotFound): namespaces "nats" not found`.

#### Rollback
Decommissioning is **permanent and irreversible** once PVCs, PVs, Secrets, and namespace `nats` are deleted (no Phase 1 backup/restore exists). Recovery only creates a new empty cluster via [Day-0 Installation Guide](../installation.md) and fresh CRDs.
