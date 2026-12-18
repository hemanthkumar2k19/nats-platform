# Day-0 Installation & Smoke Verification Guide

Step-by-step Day-0 setup guide for SRE Teams to bootstrap the 3-node **NATS JetStream (`R=3`)** cluster, deploy **NACK** + **NATS Surveyor**, apply default JetStream resources, deploy the in-cluster `nats-util` validation Pod, and run end-to-end **Smoke + RBAC** verification via [scripts](../scripts).

Every command is separated into its own single-line copy block, with **inline Rollback** steps placed directly at each stage. For ongoing Day-2 lifecycle tasks (`Upgrade`, `Scaling`, `Server Drain/Replace`, `Accounts`, `Users`, `Streams`, `Consumers`), see [Operations Overview](operations/overview.md).

---

## Day-0 Flow

```text
[Step 0] Clone / pull repo & verify cluster capacity
   |
   v
[Step 1] Create namespace nats & Kubernetes auth Secrets
   |
   v
[Step 2] Deploy NATS (2.15.3), NACK (0.36.0), and NATS Surveyor (0.20.12)
   |
   v
[Step 3] Apply default NACK CRDs (default-account Account -> default-stream Stream -> default-consumer Consumer)
   |
   v
[Step 4] Deploy on-demand nats-util validation Pod (nats://nats-svc:4222)
   |
   v
[Step 5] Run Smoke + RBAC scripts inside nats-util
   |
   v
[Step 6] Stop and remove nats-util Pod
```

---

## Step 0: Start From Repo & Verify Prerequisites

All local chart paths (`./deploy/k8s/charts/*.tgz`), Helm values (`deploy/k8s/`), default CRDs (`deploy/k8s/nack/defaults/`), and the validation Pod manifest ([deploy/k8s/manifests/nats-util-pod.yaml](../deploy/k8s/manifests/nats-util-pod.yaml)) must run from the root of this repository on the execution host (`kubectl`, `helm v3+`, `git`, `curl` installed; `nats` CLI runs inside `nats-util` with no workstation CLI needed).

```bash
git clone <this-repository-url>
```

```bash
cd nats-deploy
```

*(If already cloned, pull latest manifests first:)*

```bash
git pull
```

Verify worker nodes (`>= 3` `Ready` nodes, `>= 2 vCPU / 8 GB RAM`) and SSD block `StorageClass` (`gp3` on EKS or `premium-rwo` on GKE):

```bash
kubectl get nodes -o wide
```

```bash
kubectl get storageclass
```

Optional client dry-run check of the vendored offline Helm charts:

```bash
helm template nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml | kubectl apply -n nats --dry-run=client -f -
```

```bash
helm template nack ./deploy/k8s/charts/nack-0.36.0.tgz -n nats -f deploy/k8s/nack/dev-values/nack-values.yaml | kubectl apply -n nats --dry-run=client -f -
```

```bash
helm template nats-surveyor ./deploy/k8s/charts/surveyor-0.20.12.tgz -n nats -f deploy/k8s/nats-surveyor/dev-values/nats-surveyor-values.yaml | kubectl apply -n nats --dry-run=client -f -
```

---

## Step 1: Create Namespace & Auth Secrets

Create namespace `nats` and populate `nats-auth-secret` (broker + Surveyor passwords), `default-platform-auth` (NACK `Account` CRD), and `default-app-auth` (workload sample secret). See [02-auth-secrets.yaml.example](../deploy/k8s/nack/defaults/02-auth-secrets.yaml.example) for declarative reference.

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

#### Verify
```bash
kubectl get secrets -n nats
```
Expected: `nats-auth-secret`, `default-platform-auth`, and `default-app-auth` listed.

#### Rollback (Step 1)
If secret creation fails before installing Helm charts, remove Secrets/namespace cleanly (**irreversible** once Secrets are deleted -- generate new passwords when retrying):
```bash
kubectl delete secret nats-auth-secret default-platform-auth default-app-auth -n nats --ignore-not-found
```

```bash
kubectl delete namespace nats --ignore-not-found
```

---

## Step 2: Deploy NATS, NACK & Surveyor

Install the three vendored `.tgz` Helm charts in order (no external Helm repo access required).

1. Deploy the 3-node NATS JetStream cluster (add `--set config.jetstream.fileStore.pvc.storageClassName=gp3` or `premium-rwo` if default StorageClass is not fast SSD; add `-f deploy/k8s/nats/dev-values/nats-lb-values.yaml` if exposing external L4 `TCP:4222`):

```bash
helm upgrade --install nats ./deploy/k8s/charts/nats-2.15.3.tgz -n nats -f deploy/k8s/nats/dev-values/nats-values.yaml --wait
```

2. Deploy the NACK JetStream CRD controller (`--control-loop`, `--sync-interval=15s`):

```bash
helm upgrade --install nack ./deploy/k8s/charts/nack-0.36.0.tgz -n nats -f deploy/k8s/nack/dev-values/nack-values.yaml --wait
```

3. Deploy NATS Surveyor Prometheus exporter (`HTTP:7777 /metrics`; apply `deploy/k8s/manifests/nats-surveyor-ingress.yaml` later if external scraping is required):

```bash
helm upgrade --install nats-surveyor ./deploy/k8s/charts/surveyor-0.20.12.tgz -n nats -f deploy/k8s/nats-surveyor/dev-values/nats-surveyor-values.yaml --wait
```

#### Verify
```bash
kubectl get pods,pvc -n nats -o wide
```
Expected: `3` `nats` pods (`2/2`), `1` `nack` pod (`1/1`), `1` `nats-surveyor` pod (`1/1`), and `3` `Bound` `300Gi` PVCs across distinct worker nodes.

#### Rollback (Step 2)
If initial deployment fails mid-way, uninstall partial Helm releases and remove PVCs/namespace cleanly before retrying (**irreversible** for any data on deleted PVCs/PVs and deleted Secrets):
```bash
helm uninstall nats-surveyor nack nats -n nats --ignore-not-found
```

```bash
kubectl delete pvc -n nats --all --ignore-not-found
```

```bash
kubectl delete namespace nats --ignore-not-found
```

---

## Step 3: Provision Default Account, Stream & Consumer

Apply the baseline NACK CRDs in dependency order (`Account` -> wait `Ready` -> `Stream` -> `Consumer`) so NACK creates `DEFAULT_STREAM` (`replicas: 3`, `default.*`) and durable pull worker `default-consumer` (`default.events`).

```bash
kubectl apply -n nats -f deploy/k8s/nack/defaults/01-default.account.yaml
```

```bash
kubectl wait --for=condition=Ready account/default-account -n nats --timeout=60s
```

```bash
kubectl apply -n nats -f deploy/k8s/nack/defaults/03-default-events.stream.yaml
```

```bash
kubectl wait --for=condition=Ready stream/default-stream -n nats --timeout=60s
```

```bash
kubectl apply -n nats -f deploy/k8s/nack/defaults/04-default-worker.consumer.yaml
```

```bash
kubectl wait --for=condition=Ready consumer/default-consumer -n nats --timeout=60s
```

*(Note: For local/standalone testing without NACK CRDs, `./scripts/enable-app-access.sh provision` creates equivalent `DEFAULT_STREAM` and `default-consumer` resources via `nats` CLI. Never mix both when NACK `--control-loop` is active.)*

#### Verify
```bash
kubectl get accounts,streams,consumers -n nats
```
Expected: `account/default-account`, `stream/default-stream`, and `consumer/default-consumer` all report `READY=True`.

#### Rollback (Step 3)
Delete default CRDs in reverse dependency order (`Consumer -> Stream -> Account`):
```bash
kubectl delete -n nats -f deploy/k8s/nack/defaults/04-default-worker.consumer.yaml --ignore-not-found
```

```bash
kubectl delete -n nats -f deploy/k8s/nack/defaults/03-default-events.stream.yaml --ignore-not-found
```

```bash
kubectl delete -n nats -f deploy/k8s/nack/defaults/01-default.account.yaml --ignore-not-found
```

---

## Step 4: Deploy In-Cluster Validation Pod (`nats-util`)

Validation scripts execute inside [deploy/k8s/manifests/nats-util-pod.yaml](../deploy/k8s/manifests/nats-util-pod.yaml) against ClusterIP `nats://nats-svc:4222` (no external NLB, DNS, or workstation `nats` CLI required).

1. Build and push the utility image from [deploy/util/Dockerfile](../deploy/util/Dockerfile) (see architecture-specific `arm64` / `amd64` commands inside the Dockerfile comments), then set `<registry>/nats-util:0.5.1` (and uncomment `imagePullSecrets` for Quay/private registries) in `deploy/k8s/manifests/nats-util-pod.yaml`.
2. Control the target endpoint and script parameters via `spec.containers[0].env` in `deploy/k8s/manifests/nats-util-pod.yaml` (`NATS_SERVER`, `NATS_REPLICAS`, `NATS_NAMESPACE`, `NATS_AUTH_SECRET`; passwords are injected automatically from `Secret/nats-auth-secret`).

Apply the Pod and wait until it is `Ready`:

```bash
kubectl apply -n nats -f deploy/k8s/manifests/nats-util-pod.yaml
```

```bash
kubectl wait --for=condition=Ready pod/nats-util -n nats --timeout=60s
```

#### Verify
```bash
kubectl exec -n nats nats-util -- nats --version
```
Expected: NATS CLI version printed without error (with `NATS_SERVER=nats://nats-svc:4222` inside `nats-util`).

#### Rollback (Step 4)
Remove the validation Pod cleanly:
```bash
kubectl delete -n nats -f deploy/k8s/manifests/nats-util-pod.yaml --ignore-not-found
```

---

## Step 5: Run Day-0 Smoke + RBAC Verification Scripts (`nats-util`)

Execute the three ordered verification scripts inside `nats-util` (each script checks **Tooling/Credentials -> TCP Network (`nc`) -> AuthN (RTT) -> JetStream Readiness -> Smoke Test -> RBAC Guardrails** against `NATS_SERVER`):

1. **Cluster & `$SYS` verification (`sys-user`)**:

```bash
kubectl exec -n nats nats-util -- /scripts/verify-sys-access.sh
```
Expected: All `$SYS` server ping, cluster list, JetStream/account/connection reports, and `$SYS` tenant-stream isolation checks pass (`Failed=0`).

2. **Platform admin smoke + RBAC (`default-platform-user`)** using an isolated temporary stream (`PLATFORM_VERIFY_STREAM`, cleaned up automatically on exit):

```bash
kubectl exec -n nats nats-util -- /scripts/verify-platform-access.sh
```
Expected: Temp stream/consumer create, edit, message get, and denied guardrails (`ACCOUNT.PURGE`, `MSG.DELETE`, `META.>`, `SERVER.>`, `$SYS.>`, `orders.created`) pass (`Failed=0`).

3. **Application least-privilege smoke + RBAC (`default-app-user`)** against `DEFAULT_STREAM` and `default-consumer`:

```bash
kubectl exec -n nats nats-util -- /scripts/verify-app-access.sh
```
Expected: Core `default.verify.ping` req/reply, JetStream `default.events` publish, deduplicated publish, pull + ACK, and all `15` denied admin/meta/foreign-subject guardrails pass (`Failed=0`).

*(Interactive debugging or ad-hoc endpoint override: shell in via `kubectl exec -it -n nats nats-util -- sh`, or pass `env NATS_SERVER="nats://<override>:4222"` before `/scripts/...`. Optional Prometheus check: forward `svc/nats-surveyor 7777:7777` and confirm `curl -s http://localhost:7777/metrics | grep -E "nats_(up|survey_|stream_)"` returns `nats_up 1` and `nats_survey_surveyed_count 3`.)*

---

## Step 6: Stop & Remove the `nats-util` Pod

Once verification completes, stop and delete `pod/nats-util` so no idle pod remains running in namespace `nats` with `nats-auth-secret` environment variables:

```bash
kubectl delete -n nats -f deploy/k8s/manifests/nats-util-pod.yaml --ignore-not-found
```

#### Verify
```bash
kubectl get pod nats-util -n nats
```
Expected: `Error from server (NotFound): pods "nats-util" not found` (only `nats-[0..2]`, `nack`, and `nats-surveyor` remain running).

---

## Optional: External NLB & Workstation CLI Contexts

When an internal L4 LoadBalancer (`-f deploy/k8s/nats/dev-values/nats-lb-values.yaml`) is exposed for Day-2 operator workstations with `nats 0.5.1` installed locally, export `NATS_CLIENT_NLB` and save the three CLI contexts:

```bash
export NATS_CLIENT_NLB=$(kubectl get svc nats-svc -n nats -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
```

```bash
export NATS_SERVER="nats://${NATS_CLIENT_NLB}:4222"
```

```bash
export NATS_SYS_PASSWORD=$(kubectl get secret nats-auth-secret -n nats -o jsonpath='{.data.sys-password}' | base64 -d)
```

```bash
export NATS_DEFAULT_PLATFORM_PASSWORD=$(kubectl get secret nats-auth-secret -n nats -o jsonpath='{.data.platform-password}' | base64 -d)
```

```bash
export NATS_DEFAULT_APP_PASSWORD=$(kubectl get secret nats-auth-secret -n nats -o jsonpath='{.data.app-password}' | base64 -d)
```

```bash
nats context save nats-sys-user-ctx --server="${NATS_SERVER}" --user="sys-user" --password="${NATS_SYS_PASSWORD}"
```

```bash
nats context save nats-default-platform-user-ctx --server="${NATS_SERVER}" --user="default-platform-user" --password="${NATS_DEFAULT_PLATFORM_PASSWORD}"
```

```bash
nats context save nats-default-app-user-ctx --server="${NATS_SERVER}" --user="default-app-user" --password="${NATS_DEFAULT_APP_PASSWORD}"
```

```bash
nats --context nats-sys-user-ctx rtt 1
```

---

## Full Day-0 Teardown (Complete Rollback)

If aborting a Day-0 install completely, remove resources in strict reverse order (`nats-util -> Consumer/Stream/Account CRDs -> Ingress -> Helm Releases -> PVCs/Secrets/Namespace`). **Warning**: This action is **permanent and non-rollbackable** once PVCs, PVs, and Secrets are deleted (Phase 1 has no Backup/Restore):

```bash
kubectl delete -n nats -f deploy/k8s/manifests/nats-util-pod.yaml --ignore-not-found
```

```bash
kubectl delete -n nats -f deploy/k8s/nack/defaults/04-default-worker.consumer.yaml --ignore-not-found
```

```bash
kubectl delete -n nats -f deploy/k8s/nack/defaults/03-default-events.stream.yaml --ignore-not-found
```

```bash
kubectl delete -n nats -f deploy/k8s/nack/defaults/01-default.account.yaml --ignore-not-found
```

```bash
kubectl delete -n nats -f deploy/k8s/manifests/nats-surveyor-ingress.yaml --ignore-not-found
```

```bash
helm uninstall nats-surveyor nack nats -n nats --ignore-not-found
```

```bash
kubectl delete pvc,secret -n nats --all --ignore-not-found
```

```bash
kubectl delete namespace nats --ignore-not-found
```

```bash
nats context rm nats-sys-user-ctx -f
```

```bash
nats context rm nats-default-platform-user-ctx -f
```

```bash
nats context rm nats-default-app-user-ctx -f
```
