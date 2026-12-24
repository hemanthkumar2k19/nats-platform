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
   |
   v
[Acceptance] Record verified deployment and recovery evidence before workload access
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

Verify the target Kubernetes context, approved internal network, worker capacity and SSD block StorageClass using [Managed Environment Acceptance](deployment.md#managed-environment-acceptance). This procedure is for a fresh installation. If namespace, releases, Secrets or PVCs already exist, inventory ownership and use the applicable Day-2 recovery/change SOP before proceeding. Record all objects created by this installation.

```bash
kubectl config current-context
```

```bash
kubectl get nodes -L topology.kubernetes.io/zone -o wide
```

```bash
kubectl get storageclass -o yaml
```

Use Bash and initialize the chart paths and ordered values arrays from [Operations Overview](operations/overview.md#operator-connectivity-and-change-preparation). Include approved environment overlays for registry, StorageClass, zone placement, node selectors/tolerations, and internal LB/Ingress configuration as applicable. Store these files and their order in the approved change record. Base Dev PVCs are 300Gi with a 178Gi per-broker allocation ceiling; see [Capacity Estimation](resources.md#13-storage-admission-budget) for the 72h workload sizing option.

Render the vendored offline Helm charts and inspect the effective settings before installation:

```bash
helm template nats "$NATS_CHART" -n nats "${NATS_VALUES_ARGS[@]}"
```

```bash
helm template nack "$NACK_CHART" -n nats "${NACK_VALUES_ARGS[@]}"
```

```bash
helm template nats-surveyor "$SURVEYOR_CHART" -n nats "${SURVEYOR_VALUES_ARGS[@]}"
```

---

## Step 1: Create Namespace & Auth Secrets

For a new dedicated namespace, verify `kubectl get namespace nats` reports NotFound before creating it. Create namespace `nats` and populate `nats-auth-secret` (broker + Surveyor passwords), `default-platform-auth` (NACK `Account` CRD), and `default-app-auth` (workload sample secret). See [02-auth-secrets.yaml.example](../deploy/k8s/nack/defaults/02-auth-secrets.yaml.example) for declarative reference.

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
If Secret creation fails before installation, remove only the Secrets created by this attempt and only delete the namespace if newly created, empty of unrelated resources, and approved for cleanup. Preserve existing credentials and issue fresh passwords if unavailable:
```bash
kubectl delete secret nats-auth-secret default-platform-auth default-app-auth -n nats --ignore-not-found
```

```bash
kubectl delete namespace nats --ignore-not-found
```

---

## Step 2: Deploy NATS, NACK & Surveyor

Install the three vendored `.tgz` Helm charts in order (no external Helm repo access required).

1. Deploy the 3-node NATS JetStream cluster using the approved overlays. Require the SSD StorageClass and managed AZ placement settings in the recorded values files. For external access include the approved internal NLB overlay with filled annotation values.

```bash
helm upgrade --install nats "$NATS_CHART" -n nats "${NATS_VALUES_ARGS[@]}" --wait
```

2. Deploy the NACK JetStream CRD controller (`--control-loop`, `--sync-interval=15s`):

```bash
helm upgrade --install nack "$NACK_CHART" -n nats "${NACK_VALUES_ARGS[@]}" --wait
```

3. Deploy NATS Surveyor Prometheus exporter (`HTTP:7777 /metrics`; apply `deploy/k8s/manifests/nats-surveyor-ingress.yaml` later if external scraping is required):

```bash
helm upgrade --install nats-surveyor "$SURVEYOR_CHART" -n nats "${SURVEYOR_VALUES_ARGS[@]}" --wait
```

#### Verify
```bash
kubectl get pods,pvc -n nats -o wide
```
Expected: `3` `nats` pods (`2/2`), `1` `nack` pod (`1/1`), `1` `nats-surveyor` pod (`1/1`), and `3` `Bound` PVCs of the approved size (300Gi baseline). Verify actual broker nodes and three distinct AZs in managed environments, PVC/PV zone affinity and the configured Service exposure.

#### Rollback (Step 2)
If initial deployment fails, diagnose and recover using the recorded chart and values. When abandoning the fresh deployment, verify no workloads or unrelated resources exist. Uninstall only releases created by this attempt (omit names that existed beforehand). PVC deletion is an irreversible cleanup action requiring approval and verification of exact PVC/PV ownership, reclaim policy and absence of retained data:
```bash
helm uninstall nats-surveyor nack nats -n nats --ignore-not-found
```

```bash
kubectl delete pvc -n nats nats-js-nats-0 nats-js-nats-1 nats-js-nats-2 --ignore-not-found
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

For standalone testing without NACK, use the explicit CLI resource creation examples in [Local Setup](app-guides/local-setup.md#2-option-a-fast-standalone-sandbox). NACK is the source of truth for the managed deployment. The DEFAULT static app identity is a bootstrap smoke-test exception to the tenant provisioning order; keep it reserved and verify all default CRs before any test traffic.

#### Verify
```bash
kubectl get accounts,streams,consumers -n nats
```
Expected: `account/default-account`, `stream/default-stream`, and `consumer/default-consumer` all report `READY=True`. Verify [current-generation readiness](operations/overview.md#nack-current-generation-readiness) and live JetStream configuration.

#### Rollback (Step 3)
For an abandoned fresh install, stop test traffic and revoke access if any consumers or publishers were enabled. Delete only the default CRs created by this attempt, in reverse dependency order (`Consumer -> Stream -> Account`), verifying absence in Kubernetes and JetStream at each stage. Keep NACK and its credentials available until cleanup completes:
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

1. Build and push the utility image from [deploy/util/Dockerfile](../deploy/util/Dockerfile) (see architecture-specific `arm64` / `amd64` commands inside the Dockerfile comments), then set `<registry>/nats-util:0.5.1-r1` or approved image digest (and uncomment `imagePullSecrets` for Quay/private registries) in `deploy/k8s/manifests/nats-util-pod.yaml`.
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

Execute the three ordered verification scripts inside `nats-util` against `NATS_SERVER`. The Platform and Application scripts are commissioning tests for a disposable DEFAULT account in a fresh or isolated test cluster. Confirm there is no application traffic or retained business data, no concurrent test execution, and that the test Consumer has no backlog, pending ACKs or waiting pulls. Some denied API probes (account purge and meta stepdown) can affect the cluster if permissions are wrong. Set `NATS_VERIFY_DISPOSABLE=1` only for this approved window. `jq` is required for the application assertions. Deploy the utility image rebuilt from the updated scripts under a new immutable tag or digest to avoid cached old scripts (the CLI remains 0.5.1).

1. **Cluster & `$SYS` verification (`sys-user`)**:

```bash
kubectl exec -n nats nats-util -- /scripts/verify-sys-access.sh
```
Expected: All `$SYS` server ping, cluster list, JetStream/account/connection reports, and `$SYS` tenant-stream isolation checks pass (`Failed=0`).

2. **Platform admin smoke + RBAC (`default-platform-user`)** using an isolated uniquely named temporary Stream (`PLATFORM_VERIFY_<test-id>`, cleaned up on exit where possible):

```bash
kubectl exec -n nats nats-util -- env NATS_VERIFY_DISPOSABLE=1 /scripts/verify-platform-access.sh
```
Expected: Temp stream/consumer create, edit, message get, and denied guardrails (`ACCOUNT.PURGE`, `MSG.DELETE`, `META.>`, `SERVER.>`, `$SYS.>`, `orders.created`) pass (`Failed=0`).

3. **Application least-privilege smoke + RBAC (`default-app-user`)** against `DEFAULT_STREAM` and `default-consumer`:

```bash
kubectl exec -n nats nats-util -- env NATS_VERIFY_DISPOSABLE=1 /scripts/verify-app-access.sh
```
Expected: exact `pong` reply, valid JetStream PubAck, duplicate PubAck with matching sequence, stored and pulled synthetic payload, consumer ACK floor progress and all 15 denied guardrails pass (`Failed=0`). Resource-targeted destructive probes use a unique absent Stream rather than the default Stream. Inspect cleanup and baseline resource readiness after tests; never run against an in-use durable.

### Basic TCP sanity without the NATS CLI

Run [verify-tcp-access.sh](../scripts/verify-tcp-access.sh) from a developer workstation or representative workload network to validate the DEFAULT JetStream handoff. It requires `sh`, `nc` and standard shell utilities (`awk`, `dd`, `mkfifo`, `mktemp`), with no NATS CLI, `jq` or Python. Supply the System and Application passwords via environment variables or the Kubernetes Secret fallback when available. Run against a disposable DEFAULT account with exclusive use of the empty durable.

```bash
export NATS_SERVER="nats://<approved-host>:4222"
export NATS_SYS_PASSWORD="<sys-password>"
export NATS_DEFAULT_APP_PASSWORD="<app-password>"
NATS_VERIFY_DISPOSABLE=1 ./scripts/verify-tcp-access.sh
```

Expected `Passed=9/9`. The System user verifies the endpoint and broker/JetStream health. The Application user verifies login, Stream subject and replica count, durable pull Consumer configuration, an idle test durable, PubAck, pull, and ACK progress. The Application user subscribes to reply inboxes for JetStream responses. The check leaves one synthetic message subject to Stream retention and advances the test durable cursor. The three commissioning scripts above cover ACLs and platform provisioning. `NATS_TCP_TIMEOUT` defaults to 30 seconds per user connection.

On exit, the script closes its connection and removes its local runtime files. If its own pull is still in flight, it waits for the five-second pull expiry. If a publish was attempted and the ACK remains unconfirmed, it reports the synthetic event ID. If the idle check reports `num_waiting` above zero, stop other test workers on the durable and let their pulls expire before rerunning. The script publishes only after all three counts reach zero.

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
kubectl get svc nats-svc -n nats -o jsonpath='{.status.loadBalancer.ingress[0].hostname}{"\n"}{.status.loadBalancer.ingress[0].ip}{"\n"}'
```

Set the approved hostname (AWS NLB normally supplies DNS) or private IP from the output after verifying target health and firewall rules:

```bash
export NATS_CLIENT_NLB="<approved-private-hostname-or-ip>"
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

## Day-0 Acceptance Checklist

SRE records each check and evidence in the deployment ticket before application traffic starts:

| Gate | Acceptance evidence |
| --- | --- |
| Infrastructure | [Managed Environment Acceptance](deployment.md#managed-environment-acceptance) complete, actual AZ/PVC placement and private network paths verified. |
| Configuration | Approved Git revision, installed Helm versions/revisions, ordered environment values and rendered image versions recorded. |
| Broker health | Three brokers online, meta leader elected, Stream and Consumer replicas synchronized and quotas verified. |
| Resource state | NACK current-generation Ready for all default CRs; live names, limits and ACLs agree with approved manifests. |
| Smoke and RBAC | All three scripts pass in the disposable DEFAULT window, temporary resources cleaned up, default resources intact. |
| Availability | In an approved test window, exercise one broker restart using [Server Restart](operations/server.md#21-restart), verify quorum, client reconnect, PubAck and replica catch-up. Qualify destructive PVC replacement only on an isolated testbed before approval for live use. |
| Monitoring | Surveyor endpoint healthy, scrape target `up == 1`, `nats_up == 1`, expected and surveyed server counts equal three; alert routing and physical PVC metrics verified. |
| Handoff | SRE/Platform approve the deployment, provide connection and ownership details, and record exceptions and remaining environment-specific tests. |

## Full Day-0 Teardown (Complete Rollback)

Only for an approved abandoned fresh installation with no application data or unrelated objects in the namespace. For an active cluster use [Cluster Delete](operations/cluster.md#15-delete). Verify exact release, Secret, PVC/PV and namespace ownership before each deletion; omit resources that predate the install. Remove resources in strict reverse order (`nats-util -> Consumer/Stream/Account CRDs -> Ingress -> Helm Releases -> PVCs/Secrets/Namespace`). Confirm each CR is absent in Kubernetes and each corresponding JetStream resource is gone before deleting its parent or uninstalling NACK. Verify the final namespace inventory before namespace deletion. **Warning**: This action is **permanent and non-rollbackable** once PVCs, PVs, and Secrets are deleted (Phase 1 has no Backup/Restore):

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
kubectl delete pvc nats-js-nats-0 nats-js-nats-1 nats-js-nats-2 -n nats --ignore-not-found
```

```bash
kubectl delete secret nats-auth-secret default-platform-auth default-app-auth -n nats --ignore-not-found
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
