# NACK Management (Day-2 Operations)

Day-2 Helm and Kubernetes procedures for the **NACK JetStream Controller (`Deployment/nack`)**. Ensure [Overview](overview.md) prerequisites are met first.

- **Day-0 Initial Setup**: For first-time NACK installation and default CRDs (`01-default.account.yaml`, `03-default-events.stream.yaml`, `04-default-worker.consumer.yaml`), see [Installation Guide](../installation.md).
- **Helm Chart Policy**: Upstream chart `nats/nack` (`https://nats-io.github.io/k8s/helm/charts/`) is vendored as an immutable archive inside `deploy/k8s/charts/nack-<VERSION>.tgz`.

---

## 1. NACK Controller Operations

### 1.1 Upgrade

Upgrades the NACK chart version (`0.36.0` -> `<NEW_VERSION>`) from upstream (`https://nats-io.github.io/k8s/helm/charts/` -> `deploy/k8s/charts/` -> internal Git push). Because Helm v3 skips updating existing CustomResourceDefinitions during `helm upgrade`, you must apply the updated CRDs from the vendored `.tgz` **before** upgrading the release.

#### Pre-Check
```bash
helm list -n nats
```
Expected: `nack` release in `deployed` status.

```bash
kubectl get accounts,streams,consumers -n nats
```
Expected: Existing JetStream CRDs report `READY=True` before upgrading the controller.

#### Step 1: Pull Latest `.tgz` from Public Repo & Push to Internal Git Repo
Add and refresh the official NATS Helm repo, download `nack-<NEW_VERSION>.tgz` into `deploy/k8s/charts/`, remove the retired archive, and push to the internal Git repository:

```bash
helm repo add nats https://nats-io.github.io/k8s/helm/charts/
```

```bash
helm repo update
```

```bash
helm search repo nats/nack --versions
```

```bash
helm pull nats/nack --version <NEW_VERSION> -d deploy/k8s/charts/
```

```bash
rm deploy/k8s/charts/nack-<OLD_VERSION>.tgz
```

```bash
git add deploy/k8s/charts/
```

```bash
git commit -m "chore: vendor nack <NEW_VERSION> chart"
```

```bash
git push
```

#### Step 2: Dry-Run, Update CRDs & Upgrade NACK Release
```bash
helm template nack ./deploy/k8s/charts/nack-<NEW_VERSION>.tgz -n nats -f deploy/k8s/nack/dev-values/nack-values.yaml | kubectl apply -n nats --dry-run=server -f -
```

```bash
helm show crds ./deploy/k8s/charts/nack-<NEW_VERSION>.tgz | kubectl apply --server-side -f -
```

```bash
helm upgrade nack ./deploy/k8s/charts/nack-<NEW_VERSION>.tgz -n nats -f deploy/k8s/nack/dev-values/nack-values.yaml --wait
```

#### Verify
```bash
kubectl rollout status deployment/nack -n nats
```
Expected: `deployment "nack" successfully rolled out`.

```bash
kubectl logs -n nats deploy/nack --tail=30
```
Expected: Controller connected cleanly to NATS and reconciles `Account`/`Stream`/`Consumer` CRDs without errors.

#### Rollback
If the upgraded NACK pod fails startup or CRD reconciliation, roll back the Helm release cleanly:
```bash
helm history nack -n nats
```

```bash
helm rollback nack <PREV_REVISION> -n nats --wait
```

```bash
kubectl rollout status deployment/nack -n nats
```

---

### 1.2 Update

Updates controller settings in `deploy/k8s/nack/dev-values/nack-values.yaml` (such as `jetstream.additionalArgs` `--sync-interval`, `controlLoop`, `resources`, or placement).

#### Pre-Check
```bash
git pull
```
Expected: Local repository synced with target Git branch.

```bash
helm template nack ./deploy/k8s/charts/nack-0.36.0.tgz -n nats -f deploy/k8s/nack/dev-values/nack-values.yaml | kubectl apply -n nats --dry-run=server -f -
```
Expected: Zero YAML syntax or API validation errors.

#### Apply Config Update
```bash
helm upgrade nack ./deploy/k8s/charts/nack-0.36.0.tgz -n nats -f deploy/k8s/nack/dev-values/nack-values.yaml --wait
```

#### Verify
```bash
kubectl rollout status deployment/nack -n nats
```

```bash
kubectl logs -n nats deploy/nack --tail=20
```
Expected: Zero reconciliation or NATS authentication errors.

#### Rollback
```bash
helm history nack -n nats
```

```bash
helm rollback nack <PREV_REVISION> -n nats --wait
```

---

### 1.3 Restart

Restarts the NACK controller pod cleanly to reload credentials (for example after rotating `<account>-platform-auth` Secret passwords) or clear a stalled watch loop.

#### Pre-Check
```bash
kubectl get deployment nack -n nats
```

#### Steps
```bash
kubectl rollout restart deployment/nack -n nats
```

```bash
kubectl rollout status deployment/nack -n nats
```

#### Verify
```bash
kubectl logs -n nats deploy/nack --tail=20
```

#### Rollback
Restart is transient (`Kubernetes` rolls a new replica pod cleanly). If the new pod fails readiness, inspect controller logs and check Secret `default-platform-auth`:
```bash
kubectl describe deployment nack -n nats
```

---

### 1.4 Delete

Uninstalls the NACK controller (`Deployment/nack`, `ServiceAccount`, `Role`, `RoleBinding`). Note that removing NACK leaves existing JetStream streams inside NATS intact while stopping Kubernetes CRD reconciliation.

#### Pre-Check
```bash
kubectl get accounts,streams,consumers -n nats
```
Expected: Confirm whether tenant CRDs should be deleted first ([Account Delete](account.md#23-delete)) before removing the controller.

#### Uninstall NACK
```bash
helm uninstall nack -n nats
```

#### Verify
```bash
kubectl get pods -n nats
```
Expected: `nack` pod removed while `nats-[0..2]` brokers remain unaffected.

#### Rollback
Reinstall NACK from the vendored chart archive in `deploy/k8s/charts/`:
```bash
helm upgrade --install nack ./deploy/k8s/charts/nack-0.36.0.tgz -n nats -f deploy/k8s/nack/dev-values/nack-values.yaml --wait
```
