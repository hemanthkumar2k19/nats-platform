# Cluster Management (Day-2 Operations)

Day-2 Helm and NATS-guided procedures strictly for the **NATS Server Cluster (`StatefulSet/nats`)**: upgrading NATS, updating cluster config/storage, scaling broker count, and decommissioning the NATS release.

- **Day-0 Initial Setup**: For first-time cluster install, Secrets, CLI context setup, and Smoke tests, see [Day-0 Installation Guide](../installation.md).
- **Helper Components**: NACK and NATS Surveyor are managed separately in [NACK Management](nack.md) and [Surveyor Management](surveyor.md).
- **Prerequisites**: Ensure [Overview](overview.md) prerequisites, selected operator connectivity, and `nats-sys-user-ctx` ([Optional Workstation CLI Setup](../installation.md#optional-external-nlb--workstation-cli-contexts)) are active.

---

## 1. Cluster Operations

### 1.1 Upgrade

Upgrades the vendored `nats/nats` Helm chart (`2.15.3` -> `<NEW_VERSION>`) from the official upstream repo (`https://nats-io.github.io/k8s/helm/charts/` -> `deploy/k8s/charts/` -> internal Git push). Kubernetes rolls `nats` pods in reverse ordinal order (`2 -> 1 -> 0`), using staged ordinal health gates and `preStop` Lame Duck Mode (`10s + 30s`).

#### Pre-Check
```bash
helm list -n nats
```
Expected: `nats` release in `deployed` status.

```bash
nats --context nats-sys-user-ctx server ls
```
Expected: All `3` brokers (`nats-0`, `nats-1`, `nats-2`) online with an active JetStream meta leader and synchronized replicas.

Check the target chart version, rendered server/reloader images (explicit image tags in values override chart defaults), NACK and Surveyor compatibility, release notes, Kubernetes support and on-disk rollback compatibility. Validate in the local testbed before approval; keep the previous chart and configuration available.

#### Step 1: Pull Latest `.tgz` from Public Repo & Push to Internal Git Repo
Add and refresh the official NATS Helm repo, download `nats-<NEW_VERSION>.tgz` into `deploy/k8s/charts/`, retain the previous archive through the validation/rollback window, and push to the internal Git repository:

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
git add deploy/k8s/charts/
```

```bash
git commit -m "chore: vendor nats <NEW_VERSION> chart"
```

```bash
git push
```

#### Step 2: Dry-Run, Step Down Meta Leader & Upgrade NATS Release

Update approved image tags if required. Set `NATS_ROLLOUT_ARGS` as described in [staged broker rollout](overview.md#staged-broker-rollout) for template-changing upgrades. After the upgrade, complete the ordinal gates and restore the normal strategy before waiting for overall rollout completion.
```bash
helm template nats ./deploy/k8s/charts/nats-<NEW_VERSION>.tgz -n nats "${NATS_VALUES_ARGS[@]}" "${NATS_ROLLOUT_ARGS[@]}" | kubectl apply -n nats --dry-run=server -f -
```

```bash
nats --context nats-sys-user-ctx server cluster step-down
```

```bash
helm upgrade nats ./deploy/k8s/charts/nats-<NEW_VERSION>.tgz -n nats "${NATS_VALUES_ARGS[@]}" "${NATS_ROLLOUT_ARGS[@]}" --wait
```


#### Verify
```bash
kubectl rollout status sts/nats -n nats
```
Expected: `statefulset rolling update complete 3 pods at revision ...`.

```bash
nats --context nats-sys-user-ctx server ls
```
Expected: All `3` brokers online at the approved server image version with healthy Raft quorum and all Stream/Consumer replicas synchronized. Validate NACK and Surveyor plus non-disruptive role-specific checks in the live environment. Run destructive smoke/RBAC probes only in the approved disposable testbed.

#### Rollback
If upgraded pods fail health or quorum checks, stop the staged rollout, list prior Helm revisions and restore the recorded prior chart and values using the staged rollout (verify JetStream release notes before rolling back across major on-disk format changes):
```bash
helm history nats -n nats
```

```bash
helm upgrade nats ./deploy/k8s/charts/nats-<PRE_CHANGE_CHART_VERSION>.tgz -n nats "${NATS_VALUES_ARGS[@]}" --set statefulSet.merge.spec.updateStrategy.rollingUpdate.partition=3
```

Use the recorded prior values in `NATS_VALUES_ARGS`. If an updated Pod is stuck NotReady, follow the failed-pod rollback procedure in [Overview](overview.md#staged-broker-rollout). Then complete the staged rollout and restore normal strategy.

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
Expected: Local repository clean and synced with target Git branch. For PVC expansion, use the dedicated pre-checks below before applying the new claim template.

```bash
helm template nats "$NATS_CHART" -n nats "${NATS_VALUES_ARGS[@]}" "${NATS_ROLLOUT_ARGS[@]}" | kubectl apply -n nats --dry-run=server -f -
```
Expected: Zero YAML syntax or API validation errors on ConfigMap, Service, or PDB. For pod-template updates set the temporary partition before this dry-run; for PVC expansion use the dedicated validation procedure below.

#### Apply Config / Resource Update
For PVC expansion skip the generic pre-check render/apply if the immutable claim template differs. Follow the dedicated procedure below. For pod-template changes set `NATS_ROLLOUT_ARGS` before rendering and deploying as described in Overview.
```bash
helm upgrade nats "$NATS_CHART" -n nats "${NATS_VALUES_ARGS[@]}" "${NATS_ROLLOUT_ARGS[@]}" --wait
```
For pod-template changes use the staged broker rollout. For storage expansion use the dedicated procedure below; a direct update of an existing claim template will fail validation.

#### PVC expansion

1. Confirm StorageClass `allowVolumeExpansion`, CSI support for filesystem expansion, larger PV quota and available capacity. Confirm all replicas synchronized and record current PVC/PV identities, claim sizes and original Helm configuration. Choose a larger approved size and store limit (at most 70% of the new PVC capacity). Do not change the store limit until every PVC/filesystem is expanded.
2. Expand each existing PVC individually. Repeat for ordinals 0, 1 and 2 only after the preceding volume is healthy:

```bash
kubectl patch pvc nats-js-nats-<ordinal> -n nats --type=merge -p '{"spec":{"resources":{"requests":{"storage":"<NEW_SIZE>"}}}}'
```

```bash
kubectl get pvc nats-js-nats-<ordinal> -n nats -o yaml
```

Confirm requested and status capacity match and filesystem resize is complete. If the CSI driver requires a remount, use [Server Restart](server.md#21-restart) one broker at a time. Verify usable filesystem size and Raft health before advancing.
3. Update `config.jetstream.fileStore.pvc.size` and approved `maxSize` in the environment values file. Recalculate the allocation ceiling (`floor(0.85 * maxSize)`) and record it before increasing account quotas. Render and inspect the target StatefulSet (server dry-run of the changed immutable template against the existing StatefulSet is expected to fail). Ensure the existing PVC retention and surviving Pods are preserved, then orphan the StatefulSet:

```bash
kubectl delete sts nats -n nats --cascade=orphan --wait=true
```

4. Verify the three broker Pods remain healthy. Run the Helm template server dry-run and upgrade using the approved active values. Confirm StatefulSet adoption, all PVC sizes and store limit on each broker, and synchronized replicas. If recreation fails, recreate the recorded compatible StatefulSet without deleting any PVC; retain the enlarged claims and recover forward. PVC size cannot be reduced through Helm rollback.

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
For config-only changes, roll back to the recorded previous Helm revision; for Pod-spec changes use the staged rollout with recorded prior chart/values (`reloader` applies the prior `nats.conf` via `SIGHUP`, or rolls pods back). Block PVCs cannot shrink online after expansion:
```bash
helm history nats -n nats
```

```bash
helm upgrade nats ./deploy/k8s/charts/nats-<PRE_CHANGE_CHART_VERSION>.tgz -n nats "${NATS_VALUES_ARGS[@]}" --set statefulSet.merge.spec.updateStrategy.rollingUpdate.partition=3
```

Use the recorded prior values in `NATS_VALUES_ARGS`. If a Pod is stuck NotReady, follow the [failed-pod recovery procedure](overview.md#staged-broker-rollout), then complete the staged rollout and restore normal strategy.

```bash
nats --context nats-sys-user-ctx server ls
```

---

### 1.3 Add Node

**Phase 2 reference only:** Phase 1 remains at three brokers. Execute this procedure only after scale-out has been approved under the later phase and tested against the target versions.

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
helm upgrade nats "$NATS_CHART" -n nats "${NATS_VALUES_ARGS[@]}" "${NATS_ROLLOUT_ARGS[@]}" --wait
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

**Phase 2 reference only:** Applies to an approved expanded cluster.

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

Verify evacuation has completed for both leaving brokers: inspect all affected Stream and Consumer replica groups and meta health; confirm surviving brokers hold healthy replicas and sufficient capacity. Stop if any assets remain dependent on the leaving peers or synchronization is incomplete.

#### Step 2: Shrink StatefulSet (`5 -> 3`) & Wait for Pod Termination
Update `config.cluster.replicas: 3` in `deploy/k8s/nats/dev-values/nats-values.yaml`, commit/push to Git, apply, and wait for termination:

```bash
helm upgrade nats "$NATS_CHART" -n nats "${NATS_VALUES_ARGS[@]}" "${NATS_ROLLOUT_ARGS[@]}" --wait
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
Scale-in is **irreversible** once `peer-remove` and orphaned PVC deletions execute. To restore capacity later, follow [1.3 Add Node](#13-add-node). Before peer removal or PVC deletion, aborting requires reverting `replicas: 5` and running `helm upgrade` (plus `expectedServers: 5` in [Surveyor Update](surveyor.md#12-update)).

---

### 1.5 Delete

Decommissions the NATS cluster release and persisted JetStream data (`PVCs`, `Secrets`, `Namespace`). Deleting PVCs permanently destroys all JetStream streams.

#### Pre-Check
```bash
nats --context nats-sys-user-ctx server report jetstream
```
Expected: Confirm all listed streams are approved for permanent deletion (Backup & Restore are deferred in Phase 1 per [Scope](../scope.md); deleting PVCs destroys all messages permanently).

#### Step 1: Delete CRDs & Helper Releases
1. Inventory all tenants and default resources, stop application workloads and obtain data-loss approval. Follow [Account Delete](account.md#23-delete) for each tenant. For DEFAULT, retire Application User access, delete `default-consumer` and verify its absence, then delete `default-stream` and verify its absence, then delete `default-account`. Keep NACK and Platform User credentials until reconciliation finishes. Verify no Account, Stream or Consumer CR remains.
2. Uninstall Surveyor ([Surveyor Delete](surveyor.md#14-delete)) and NACK ([NACK Delete](nack.md#14-delete)).

#### Step 2: Uninstall NATS Release & Clean Up PVCs, Secrets & Namespace
Verify only approved NATS-owned objects remain. Delete exact PVCs and verify PV disposition according to StorageClass reclaim policy. Remove only recorded Secrets; delete the namespace only after confirming no unrelated resources remain. Remove the on-demand utility Pod before uninstalling.
```bash
helm uninstall nats -n nats
```

```bash
kubectl delete pvc nats-js-nats-0 nats-js-nats-1 nats-js-nats-2 -n nats
```

```bash
kubectl delete secret nats-auth-secret default-platform-auth default-app-auth -n nats --ignore-not-found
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
