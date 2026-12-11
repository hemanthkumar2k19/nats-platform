# NATS Surveyor Management (Day-2 Operations)

Day-2 Helm and Kubernetes procedures for **NATS Surveyor (`Deployment/nats-surveyor`, Prometheus `/metrics` exporter on `:7777`)**. Ensure [Overview](overview.md) prerequisites are met first.

- **Day-0 Initial Setup**: For first-time Surveyor installation and initial verification, see [Installation Guide](../installation.md).
- **Helm Chart Policy**: Upstream chart `nats/surveyor` (`https://nats-io.github.io/k8s/helm/charts/`) is vendored as an immutable archive inside `deploy/k8s/charts/surveyor-<VERSION>.tgz`.

---

## 1. NATS Surveyor Operations

### 1.1 Upgrade

Upgrades the Surveyor Helm chart version (`0.20.12` -> `<NEW_VERSION>`) from the upstream public NATS repository (`https://nats-io.github.io/k8s/helm/charts/` -> `deploy/k8s/charts/` -> internal Git push).

#### Pre-Check
```bash
helm list -n nats
```
Expected: `nats-surveyor` release in `deployed` status.

```bash
kubectl get deployment nats-surveyor -n nats
```

#### Step 1: Pull Latest `.tgz` from Public Repo & Push to Internal Git Repo
Add and refresh the official NATS Helm repo, download `surveyor-<NEW_VERSION>.tgz` into `deploy/k8s/charts/`, remove the retired archive, and push to the internal Git repository:

```bash
helm repo add nats https://nats-io.github.io/k8s/helm/charts/
```

```bash
helm repo update
```

```bash
helm search repo nats/surveyor --versions
```

```bash
helm pull nats/surveyor --version <NEW_VERSION> -d deploy/k8s/charts/
```

```bash
rm deploy/k8s/charts/surveyor-<OLD_VERSION>.tgz
```

```bash
git add deploy/k8s/charts/
```

```bash
git commit -m "chore: vendor surveyor <NEW_VERSION> chart"
```

```bash
git push
```

#### Step 2: Dry-Run & Upgrade Surveyor Release
```bash
helm template nats-surveyor ./deploy/k8s/charts/surveyor-<NEW_VERSION>.tgz -n nats -f deploy/k8s/nats-surveyor/dev-values/nats-surveyor-values.yaml | kubectl apply -n nats --dry-run=server -f -
```

```bash
helm upgrade nats-surveyor ./deploy/k8s/charts/surveyor-<NEW_VERSION>.tgz -n nats -f deploy/k8s/nats-surveyor/dev-values/nats-surveyor-values.yaml --wait
```

#### Verify
```bash
kubectl rollout status deployment/nats-surveyor -n nats
```
Expected: `deployment "nats-surveyor" successfully rolled out`.

```bash
kubectl logs -n nats deploy/nats-surveyor --tail=20
```
Expected: Clean `$SYS` polling across all configured servers.

#### Rollback
```bash
helm history nats-surveyor -n nats
```

```bash
helm rollback nats-surveyor <PREV_REVISION> -n nats --wait
```

---

### 1.2 Update

Updates Surveyor configuration in `deploy/k8s/nats-surveyor/dev-values/nats-surveyor-values.yaml` (most importantly keeping `config.expectedServers` equal to `config.cluster.replicas` whenever NATS scales `3 <-> 5`, or adjusting resources/polling flags) or updates optional external L7 Ingress (`deploy/k8s/manifests/nats-surveyor-ingress.yaml`).

#### Pre-Check
```bash
git pull
```
Expected: Local repository synced with updated `nats-surveyor-values.yaml` (for example `config.expectedServers: 5`).

```bash
helm template nats-surveyor ./deploy/k8s/charts/surveyor-0.20.12.tgz -n nats -f deploy/k8s/nats-surveyor/dev-values/nats-surveyor-values.yaml | kubectl apply -n nats --dry-run=server -f -
```

#### Apply Update
```bash
helm upgrade nats-surveyor ./deploy/k8s/charts/surveyor-0.20.12.tgz -n nats -f deploy/k8s/nats-surveyor/dev-values/nats-surveyor-values.yaml --wait
```

*(Only if external HTTP scraping via Ingress is enabled and annotations were modified:)*
```bash
kubectl apply -n nats -f deploy/k8s/manifests/nats-surveyor-ingress.yaml
```

#### Verify
Forward port `7777` in a second terminal (`kubectl port-forward -n nats svc/nats-surveyor 7777:7777`) and confirm `nats_up == 1` and `nats_survey_expected_count` matches your broker count:
```bash
curl -s http://127.0.0.1:7777/metrics | grep -E "^(nats_up|nats_survey_expected_count|nats_survey_surveyed_count)"
```

#### Rollback
```bash
helm history nats-surveyor -n nats
```

```bash
helm rollback nats-surveyor <PREV_REVISION> -n nats --wait
```

---

### 1.3 Restart

Restarts the Surveyor pod cleanly (for example after rotating `sys-password` in `nats-auth-secret` and rolling `sts/nats`).

#### Pre-Check
```bash
kubectl get deployment nats-surveyor -n nats
```

#### Steps
```bash
kubectl rollout restart deployment/nats-surveyor -n nats
```

```bash
kubectl rollout status deployment/nats-surveyor -n nats
```

#### Verify
```bash
kubectl logs -n nats deploy/nats-surveyor --tail=20
```

#### Rollback
Restart is transient. If the pod fails readiness after password rotation, verify `nats-auth-secret[sys-password]` matches `sys-user` inside `sts/nats`:
```bash
kubectl describe deployment nats-surveyor -n nats
```

---

### 1.4 Delete

Removes NATS Surveyor and its optional Ingress (`deploy/k8s/manifests/nats-surveyor-ingress.yaml`). Deleting Surveyor stops Prometheus scraping only and has zero impact on NATS client traffic or JetStream data.

#### Pre-Check
```bash
helm list -n nats
```

#### Uninstall Surveyor
```bash
kubectl delete -n nats -f deploy/k8s/manifests/nats-surveyor-ingress.yaml --ignore-not-found
```

```bash
helm uninstall nats-surveyor -n nats
```

#### Verify
```bash
kubectl get pods -n nats
```
Expected: `nats-surveyor` removed while `nats-[0..2]` and `nack` stay unaffected.

#### Rollback
Reinstall Surveyor from the vendored chart archive in `deploy/k8s/charts/`:
```bash
helm upgrade --install nats-surveyor ./deploy/k8s/charts/surveyor-0.20.12.tgz -n nats -f deploy/k8s/nats-surveyor/dev-values/nats-surveyor-values.yaml --wait
```
