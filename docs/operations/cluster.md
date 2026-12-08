# Cluster Management

Standard Helm and NATS-guided procedures for initial provisioning (`1.1 Create` -> `1.2 CLI Setup & Validation`) and Day-2 cluster operations (`2.1` to `2.5`). Ensure [Overview](overview.md) prerequisites are met first.

---

## 1. Initial Provisioning & CLI Setup

### 1.1 Create

Provisions namespace `nats`, auth Secrets, the 3-node `nats` cluster, `nack` controller, and `nats-surveyor` (without deploying sample `Stream` or `Consumer` resources).

#### Pre-Check
```bash
kubectl get nodes -o wide
```
Expected: At least `3` worker nodes in `Ready` state (`>= 2 vCPU / 8 GB RAM`).

```bash
kubectl get storageclass
```
Expected: Fast SSD `StorageClass` present (e.g., `gp3` on EKS or `premium-rwo` on GKE).

#### Create Namespace & Auth Secrets
```bash
kubectl create namespace nats
```

```bash
export NATS_SYS_PASSWORD="<set-strong-sys-password>"
```

```bash
export NATS_DEFAULT_PLATFORM_PASSWORD="<set-strong-platform-password>"
```

```bash
export NATS_DEFAULT_APP_PASSWORD="<set-strong-app-password>"
```

```bash
kubectl create secret generic nats-auth-secret -n nats --from-literal=sys-password="${NATS_SYS_PASSWORD}" --from-literal=platform-password="${NATS_DEFAULT_PLATFORM_PASSWORD}" --from-literal=app-password="${NATS_DEFAULT_APP_PASSWORD}"
```

```bash
kubectl create secret generic default-platform-auth -n nats --from-literal=user="default-platform-user" --from-literal=password="${NATS_DEFAULT_PLATFORM_PASSWORD}"
```

```bash
kubectl create secret generic default-app-auth -n nats --from-literal=user="default-app-user" --from-literal=password="${NATS_DEFAULT_APP_PASSWORD}"
```

#### Deploy NATS Cluster (`2.15.3` Local Chart)
```bash
helm upgrade --install nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml --wait
```
*(Release naming, cluster name `"nats"`, and namespace `"nats"` are pinned in the Helm values files. Pass `--set config.jetstream.fileStore.pvc.storageClassName=gp3` or `premium-rwo` if the cluster default StorageClass is not fast SSD. Add `-f deploy/k8s/nats/dev-values/nats-lb-values.yaml` if exposing external L4 client ingress.)*

#### Deploy NACK Controller (`0.36.0` Local Chart)
```bash
helm upgrade --install nack ./deploy/k8s/charts/nack-0.36.0.tgz -n nats -f deploy/k8s/nack/dev-values/nack-values.yaml --wait
```

#### Deploy NATS Surveyor (`0.20.12` Local Chart)
```bash
helm upgrade --install nats-surveyor ./deploy/k8s/charts/surveyor-0.20.12.tgz -n nats -f deploy/k8s/nats-surveyor/dev-values/nats-surveyor-values.yaml --wait
```
*(Apply `kubectl apply -n nats -f deploy/k8s/manifests/nats-surveyor-ingress.yaml` after filling platform annotations if external ALB metrics scraping is required.)*

#### Verify
```bash
kubectl get pods,pvc -n nats -o wide
```
Expected: `3` `nats` pods (`2/2`), `1` `nack` pod (`1/1`), `1` `nats-surveyor` pod (`1/1`), and `3` `Bound` `300Gi` PVCs across distinct worker nodes. Proceed immediately to [1.2 Validation & CLI Context Setup](#12-validation--cli-context-setup).

#### Rollback
If initial provisioning fails mid-way, remove partial Helm releases and the namespace cleanly before retrying:
```bash
helm uninstall nats-surveyor nack nats -n nats --ignore-not-found
```

```bash
kubectl delete namespace nats --ignore-not-found
```

---

### 1.2 Validation & CLI Context Setup

Run from the repository root immediately after `Create` (or once per new operator terminal session) to create local NATS CLI contexts and verify `$SYS` / JetStream quorum before running Day-2 operations or tenant provisioning.

#### Start Port-Forward to `nats-svc`
```bash
kubectl port-forward -n nats svc/nats-svc 4222:4222 &
```

#### Extract Passwords from Kubernetes Secret
```bash
export NATS_SYS_PASSWORD=$(kubectl get secret nats-auth-secret -n nats -o jsonpath='{.data.sys-password}' | base64 -d)
```

```bash
export NATS_DEFAULT_PLATFORM_PASSWORD=$(kubectl get secret nats-auth-secret -n nats -o jsonpath='{.data.platform-password}' | base64 -d)
```

```bash
export NATS_DEFAULT_APP_PASSWORD=$(kubectl get secret nats-auth-secret -n nats -o jsonpath='{.data.app-password}' | base64 -d)
```

#### Save NATS CLI Contexts
```bash
nats context save nats-sys-user-ctx --server="nats://127.0.0.1:4222" --user="sys-user" --password="${NATS_SYS_PASSWORD}"
```

```bash
nats context save nats-default-platform-user-ctx --server="nats://127.0.0.1:4222" --user="default-platform-user" --password="${NATS_DEFAULT_PLATFORM_PASSWORD}"
```

```bash
nats context save nats-default-app-user-ctx --server="nats://127.0.0.1:4222" --user="default-app-user" --password="${NATS_DEFAULT_APP_PASSWORD}"
```

#### Validate Cluster Quorum & JetStream
```bash
nats --context nats-sys-user-ctx server ls
```
Expected: `3` servers (`nats-0`, `nats-1`, `nats-2`) online, version `2.15.x`, JetStream enabled with a healthy meta leader.

```bash
nats --context nats-sys-user-ctx server report jetstream
```
Expected: JetStream enabled on all `3` servers with healthy cluster metadata.

```bash
./scripts/verify-sys-access.sh
```
Expected: All `$SYS` connectivity, quorum, and isolation checks pass.

---

## 2. Day-2 Cluster Operations

*(Requires active port-forward and `nats-sys-user-ctx` saved in [1.2 Validation & CLI Context Setup](#12-validation--cli-context-setup).)*

### 2.1 Upgrade (Version Only)

Upgrades Helm chart or container image versions cleanly without changing configuration values. Kubernetes rolls `nats` pods in reverse ordinal order (`2 -> 1 -> 0`), protected by `PDB maxUnavailable: 1` and `preStop` Lame Duck Mode (`10s + 30s`).

#### Pre-Check
```bash
helm list -n nats
```
Expected: `nats`, `nack`, and `nats-surveyor` all in `deployed` status.

```bash
nats --context nats-sys-user-ctx server ls
```
Expected: All `3` brokers (`nats-0`, `nats-1`, `nats-2`) online with an active JetStream meta leader.

#### Sync Vendored Chart `.tgz` & Step Down Meta Leader
Ensure the updated `.tgz` chart archive (`nats-<NEW_VERSION>.tgz`, `nack-<NEW_VERSION>.tgz`, or `surveyor-<NEW_VERSION>.tgz`) is committed under `deploy/k8s/charts/` and synced via Git:

```bash
git pull
```

```bash
nats --context nats-sys-user-ctx server cluster step-down
```

#### Upgrade NATS Release
```bash
helm upgrade nats ./deploy/k8s/charts/nats-<NEW_VERSION>.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml --wait
```
*(Add `-f deploy/k8s/nats/dev-values/nats-lb-values.yaml` if the L4 LB overlay is active. Repeat with `./deploy/k8s/charts/nack-<NEW_VERSION>.tgz` or `./deploy/k8s/charts/surveyor-<NEW_VERSION>.tgz` and their `dev-values/*.yaml` files if upgrading them. Never use `--reuse-values`.)*

#### Verify
```bash
kubectl rollout status sts/nats -n nats
```
Expected: `statefulset rolling update complete 3 pods at revision ...`.

```bash
nats --context nats-sys-user-ctx server ls
```
Expected: All `3` brokers online at the updated server version.

#### Rollback
If upgraded pods fail health or quorum checks, list the previous Helm revision and roll back the affected release(s) (check JetStream release notes before rolling back across major storage format changes):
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

### 2.2 Update

Applies configuration updates from `deploy/k8s/`:
- **Config-only (`nats.conf` accounts, quotas, ACLs)**: `reloader` sidecar sends `SIGHUP` for zero-downtime live reload.
- **Pod spec (`resources`, `env`, `GOMEMLIMIT`, `terminationGracePeriodSeconds`)**: Triggers a rolling StatefulSet restart with Lame Duck Mode.
- **PVC size (`fileStore.pvc.size`)**: `volumeClaimTemplates` are immutable; requires manual PVC patch + `--cascade=orphan` StatefulSet recreation before `helm upgrade`.

#### Pre-Check
```bash
git pull
```
Expected: Local repository clean and synced with target Git branch.

```bash
helm template nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml | kubectl apply -n nats --dry-run=server -f -
```
Expected: No YAML syntax or API validation errors on ConfigMap, Service, or PDB.

#### Apply Config / Resource Update
```bash
helm upgrade nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml --wait
```
*(For PVC resize only, first run `kubectl patch pvc nats-js-nats-{0,1,2} -n nats -p '{"spec":{"resources":{"requests":{"storage":"<NEW_SIZE>"}}}}'` on an expandable StorageClass, then `kubectl delete sts nats -n nats --cascade=orphan`, then run the `helm upgrade` command above.)*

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
For config or Pod-spec changes, roll back to the previous Helm revision (`reloader` applies the prior `nats.conf` via `SIGHUP`, or rolls pods back). Note that Kubernetes block PVCs cannot shrink online after expansion:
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

### 2.3 Add Node

Scales the cluster up in **odd increments (`3 -> 5 -> 7`)** to preserve Raft quorum. Provision `>= 5` worker nodes (`2 vCPU / 8 GB`) **before** scaling so `podAntiAffinity` can schedule `nats-3` and `nats-4`.

#### Pre-Check
```bash
kubectl get nodes -o wide
```
Expected: At least `5` `Ready` worker nodes available with `300Gi` PV capacity each.

```bash
nats --context nats-sys-user-ctx server ls
```
Expected: Existing `3` brokers online and healthy.

#### Update Values & Scale Cluster (`3 -> 5`)
Update `config.cluster.replicas: 5` in `deploy/k8s/nats/dev-values/nats-values.yaml` and `config.expectedServers: 5` in `deploy/k8s/nats-surveyor/dev-values/nats-surveyor-values.yaml`, commit to GitHub, then apply:

```bash
helm upgrade nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml --wait
```

```bash
helm upgrade nats-surveyor ./deploy/k8s/charts/surveyor-0.20.12.tgz -n nats -f deploy/k8s/nats-surveyor/dev-values/nats-surveyor-values.yaml --wait
```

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
If scale-out fails to schedule or stabilize, **do not** run `helm rollback` blindly if new peers already joined JetStream Raft. Revert using [2.4 Remove Node](#24-remove-node) in sequence (`evacuate` if joined -> revert `replicas: 3` & `expectedServers: 3` + `helm upgrade` -> wait pod delete -> `peer-remove` -> delete `nats-js-nats-4`/`3` PVCs).

---

### 2.4 Remove Node

Scales the cluster down in **odd increments (`5 -> 3`, removing `nats-4` and `nats-3`)**. Per official NATS guidance: **evacuate assets while running, shrink the StatefulSet (`stop` servers) first, and only then run `peer-remove` one server at a time**. Never run `peer-remove` against an active server.

#### Pre-Check
```bash
nats --context nats-sys-user-ctx server ls
```
Expected: `5` servers online with healthy quorum.

```bash
nats --context nats-sys-user-ctx server report jetstream
```
Expected: All streams/replicas healthy across surviving brokers (`nats-0..2`) with no offline peers.

#### Evacuate Leaving Brokers
```bash
nats --context nats-sys-user-ctx server cluster evacuate nats-4
```

```bash
nats --context nats-sys-user-ctx server cluster evacuate nats-3
```

#### Shrink StatefulSet (`5 -> 3`) & Wait for Pod Termination
Update `config.cluster.replicas: 3` in `deploy/k8s/nats/dev-values/nats-values.yaml` and `config.expectedServers: 3` in `deploy/k8s/nats-surveyor/dev-values/nats-surveyor-values.yaml`, commit to GitHub, then apply:

```bash
helm upgrade nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml --wait
```

```bash
helm upgrade nats-surveyor ./deploy/k8s/charts/surveyor-0.20.12.tgz -n nats -f deploy/k8s/nats-surveyor/dev-values/nats-surveyor-values.yaml --wait
```

```bash
kubectl wait --for=delete pod/nats-4 pod/nats-3 -n nats --timeout=120s
```

#### Remove Stopped Peers (One at a Time)
```bash
nats --context nats-sys-user-ctx server cluster peer-remove nats-4
```

```bash
nats --context nats-sys-user-ctx server cluster peer-remove nats-3
```

#### Clean Up Orphaned PVCs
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
Scale-in is **irreversible** once `peer-remove` and orphaned PVC deletions execute. To restore capacity later, follow [2.3 Add Node](#23-add-node). Before deleting `nats-js-nats-4`/`3`, aborting simply requires reverting `replicas: 5` + `expectedServers: 5` and running `helm upgrade`.

---

### 2.5 Delete

Decommissions NATS, NACK, Surveyor, and persisted data. Deleting PVCs permanently destroys all JetStream streams.

#### Pre-Check
```bash
nats --context nats-sys-user-ctx server report jetstream
```
Expected: Confirm no unbacked-up streams remain before proceeding (back up required streams via `nats stream backup` first).

#### Delete JetStream CRs & Optional Ingress
```bash
kubectl delete accounts,streams,consumers -n nats --all --ignore-not-found
```

```bash
kubectl delete -n nats -f deploy/k8s/manifests/nats-surveyor-ingress.yaml --ignore-not-found
```

#### Uninstall Helm Releases
```bash
helm uninstall nats-surveyor nack nats -n nats
```

#### Delete PVCs, Secrets & Namespace
```bash
kubectl delete pvc,secret -n nats --all
```

```bash
kubectl delete namespace nats
```

#### Clean Up Local CLI Contexts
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
Decommissioning is **permanent** once PVCs and namespace `nats` are deleted. Recovery requires re-running [1.1 Create](#11-create), recreating NACK `Account`/`Stream`/`Consumer` CRDs, and restoring data via `nats stream restore` from pre-delete backups.
