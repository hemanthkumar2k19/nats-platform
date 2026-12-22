# NATS Operations Overview

Standard Operating Procedures (SOP) for SRE and Platform Engineers operating the **NATS JetStream (`R=3`)** cluster and helper components (`namespace: nats`). Underlying Kubernetes worker node lifecycle (node provisioning, cordoning, OS patching) belongs to Kubernetes infrastructure management and is out of scope for these NATS SOPs.

- **Scope & Operating Model**: See [Phase 1 vs Phase 2 Scope](../scope.md) (`GitOps = N/A`, `Backup/Restore = Deferred`, `DR = Not in Scope`, `Encryption = Disabled`) and [Application Onboarding](../app-guides/developer-communication.md#4-application-onboarding) (Jira intake + manual SRE review).
- **Day-0 Initial Setup, Default Resources & Smoke Verification**: Use the dedicated [Installation Guide](../installation.md) (`Namespace/Secrets` -> `Helm deploy` -> `Default NACK CRDs` -> `nats-util Pod` -> `Verify via kubectl exec` -> `Rollbacks`).
- **Day-2 Ongoing Operations**: Use the SOPs below (executed manually from Git-tracked manifests, `one command per copy block` with inline `Rollback` steps or irreversibility notes). For live issues, see [Phase 1 Incident Triage](troubleshooting.md).

---

## 1. Prerequisites & Starting Point

All chart archives (`./deploy/k8s/charts/*.tgz`), Helm values (`deploy/k8s/...`), NACK CRDs (`deploy/k8s/nack/defaults/`), and smoke scripts (`./scripts/*.sh`) run from the root of this repository on the execution host:

```bash
git clone <this-repository-url>
```

```bash
cd nats-deploy
```

```bash
git pull
```

### Host & Cluster Requirements

| Requirement | Details |
| --- | --- |
| **Kubernetes Admin Access** | `kubectl` and `helm` authenticated on namespace `nats` (plus CRD apply access for NACK upgrades). |
| **Kubernetes Cluster** | `>= v1.22` with `>= 3` worker nodes (`2 vCPU / 8 GB RAM`, SSD block `StorageClass` such as `gp3` or `premium-rwo`, `>= 900Gi` PV quota). |
| **Artifact Access** | Internal Git repository for vendored `.tgz` charts (`deploy/k8s/charts/`), plus `https://nats-io.github.io/k8s/helm/charts/` access when pulling new upstream chart versions. |

---

## 2. Tools Required

| Tool | Required Version | Purpose |
| --- | --- | --- |
| `git` | Any modern v2+ | Clone/pull manifests and push vendored `.tgz` updates to internal repo |
| `kubectl` | Matching cluster minor (`+/- 1`) | Pod/PVC/CRD inspection, port-forwarding, Helm dry-run validation |
| `helm` | `v3+` | Pull upstream `.tgz` charts, run upgrades, config updates, and rollbacks |
| `nats` CLI | `0.5.1` | Cluster quorum checks, meta step-downs, peer removal, stream/consumer checks |
| `curl` | Any | Verify Surveyor `/metrics` and `/healthz` endpoints during validation |
| `jq` | From utility image or workstation | Check JSON PubAck/Consumer state and encode Secret patch JSON |

---

### Operator connectivity and change preparation

- Run `kubectl`, `helm` and Git commands from the execution host. Run `nats` commands in one consistent CLI environment: either the workstation with the internal NLB endpoint, or an interactive shell inside the on-demand `nats-util` Pod with `NATS_SERVER=nats://nats-svc:4222` (see [Installation](../installation.md#step-4-deploy-in-cluster-validation-pod-nats-util)). Create the required contexts there using the approved Secret values. For broker-specific checks, use a temporary port-forward to each broker or its reachable in-cluster address. Remove the utility Pod after use. If an env-injected Secret changes during the operation, use the explicitly approved new credential or recreate the utility Pod.
- Confirm `kubectl config current-context`, the approved cluster/namespace and NATS context endpoint/account before each operation. Record the approved change, target cluster, Git revision and current Helm release revision before modifying anything. Capture live resource state and confirm the expected manifests match it. Review drift and concurrent changes before proceeding. Revert Git to the recorded pre-change configuration when rolling back, and reconcile actual state (including Secrets and CRs) before closing the request.
- On the execution host, use Bash and initialize the chart paths and ordered values arguments below. The initial values are the repository pins; for Day-2 set each path to the approved active installed chart from `helm list -n nats` and the environment deployment record. Append every active environment overlay in the original order (including registry, StorageClass and placement overrides). Use the same array for NATS Helm validation and deployment. Check the rendered Service type, annotations, storage and scheduling against the active deployment. Use the approved chart version, and avoid `--reuse-values`.

```bash
NATS_CHART=./deploy/k8s/charts/nats-2.15.3.tgz
NACK_CHART=./deploy/k8s/charts/nack-0.36.0.tgz
SURVEYOR_CHART=./deploy/k8s/charts/surveyor-0.20.12.tgz
NATS_VALUES_ARGS=(-f deploy/k8s/nats/dev-values/nats-values.yaml)
NACK_VALUES_ARGS=(-f deploy/k8s/nack/dev-values/nack-values.yaml)
SURVEYOR_VALUES_ARGS=(-f deploy/k8s/nats-surveyor/dev-values/nats-surveyor-values.yaml)
NATS_ROLLOUT_ARGS=()
```

If the NLB overlay is active, append it at its approved position:

```bash
NATS_VALUES_ARGS+=(-f deploy/k8s/nats/dev-values/nats-lb-values.yaml)
```

Before changes, inspect `helm get values <release> -n nats` and reconcile all overrides for each release with the approved files. Store the exact chart paths, values file order and environment overlays in the deployment record and use them for every upgrade, validation and reinstall. For Day-0 record the installed revisions and values after success. Keep `NATS_ROLLOUT_ARGS=()` for config-only changes.

### Staged broker rollout

For pod-template changes, use a temporary StatefulSet RollingUpdate partition equal to the broker count (3 in Phase 1). Set `NATS_ROLLOUT_ARGS=(--set statefulSet.merge.spec.updateStrategy.rollingUpdate.partition=3)` before both Helm template and upgrade commands; for `kubectl rollout restart` or rollback, first set the live partition to 3 and ensure the target Helm configuration preserves that partition if applying a release change. Record the live `currentRevision`, `updateRevision` and Pod revision hashes, and verify the rendered StatefulSet and current partition before starting. For rollback of a broker template, deploy the recorded old chart and values with the temporary partition rather than allowing an ungated Helm rollback.

```bash
kubectl patch sts nats -n nats --type=merge -p '{"spec":{"updateStrategy":{"type":"RollingUpdate","rollingUpdate":{"partition":3}}}}'
```

After the target template is applied or restart requested, reduce the partition one ordinal at a time (2, then 1, then 0):

```bash
kubectl patch sts nats -n nats --type=merge -p '{"spec":{"updateStrategy":{"rollingUpdate":{"partition":<NEXT_PARTITION>}}}}'
```

```bash
kubectl get sts,pods -n nats -o wide
```

Wait for the updated ordinal to have the target `controller-revision-hash` and be Ready. Verify broker connectivity, meta quorum and synchronized Stream/Consumer replicas before lowering the partition again. Stop on any failure. PDB governs eviction requests; direct deletion and StatefulSet updates need these independent checks. After all brokers converge, reset `NATS_ROLLOUT_ARGS=()` and, for Helm changes, reapply the same approved chart/values without the temporary partition flag and verify the normal update strategy is restored. For restart-only operations, leave the completed live partition at 0 and verify the configured strategy; avoid a Helm change solely to remove the restart annotation. For credential changes, pre-stage the partition before patching Secrets if a restart is imminent. A config-only reload needs confirmation on every broker but does not need a pod-template rollout.

If a target Pod never becomes Ready, stop the rollout, preserve the other brokers and confirm their quorum. Set the partition back to 3 and restore the recorded working chart/values **without** `--wait`. Confirm `.status.currentRevision` is the recorded known-good revision. With partition 3, deleting only the failed Pod recreates it at the current revision without restarting healthy higher ordinals. If the current revision is no longer the working revision, keep the rollout frozen and restore the known-good template using a temporary `OnDelete` update strategy (set `statefulSet.merge.spec.updateStrategy.type=OnDelete`, omit the partition and verify the rendered/live strategy has no `rollingUpdate` field). Delete only the failed Pod after confirming the target template and surviving quorum. Wait for its new UID, correct revision, readiness and Raft synchronization. Once all three brokers are healthy, restore RollingUpdate with partition 3 and reconcile any remaining changed Pods one at a time. Never lower the partition or restart a healthy broker while a different broker is unavailable. Do not delete PVCs. See [StatefulSet forced rollback](https://kubernetes.io/docs/concepts/workloads/controllers/statefulset/#forced-rollback).

Verify approved changes against live NATS configuration and NACK status, not just Kubernetes API acceptance. Test application permissions with approved non-disruptive test traffic or a controlled test window; never pull/ACK live production messages merely to test access.

### NACK current-generation readiness

After applying or updating an Account, Stream or Consumer, wait for `Ready=True`, then compare the reconciled and desired generation and actual live JetStream settings. A previous Ready condition can remain visible while a new revision is being reconciled.

```bash
kubectl get <kind>/<name> -n nats -o jsonpath='{.metadata.generation}{" "}{.status.observedGeneration}{"\n"}'
```

Require matching generations, current Ready status and live configuration before applying dependent resources or closing a change. If the controller never advances the generation, inspect status conditions and logs using [Incident Triage](troubleshooting.md).

## 3. Day-0 vs Day-2 Journey

```text
[Day-0] docs/installation.md
   |  Clone repo -> Secrets -> Helm deploy (nats, nack, surveyor) -> Default CRDs -> CLI setup -> ./scripts/verify-*.sh
   v
[Day-2] docs/operations/ (SOPs below)
   |  Infrastructure maintenance: NATS Cluster, NACK, Surveyor, Server (LDM Restart / Replace)
   |  Resource provisioning: see shared Resource Lifecycle guide (Stream/Consumer stages as applicable)
```

---

## 4. Recommended Day-2 Operations Order & Readiness Gates

Use the infrastructure readiness gates before provisioning tenant resources. Steps 5-8 apply only to the dependencies required by the approved request. Follow the [Resource Provisioning Flow](../platform-guides/resource.md#3-resource-provisioning-flow) for the resource dependencies applicable to each request. When decommissioning a tenant, retire its dependent resources before removing the account and its platform credentials. For full cluster decommissioning, retire tenants before uninstalling the helpers and NATS cluster. Skipping a readiness gate turns lower-layer issues into cascading timeouts, `Authorization Violation` errors, or crash-looping NACK controllers.

| Order | SOP | Day-2 Operations | Ensure Before Moving to Next Step |
| --- | --- | --- | --- |
| **0 (First)** | [Day-0 Installation Guide](../installation.md) | `Initial Install`, `Default CRDs`, `nats-util Pod`, `Smoke + RBAC Verification` | [Day-0 acceptance checklist](../installation.md#day-0-acceptance-checklist) completed; smoke scripts on disposable DEFAULT resources only. |
| **1** | [Cluster Management](cluster.md) | `Upgrade (.tgz sync)`, `Update`, `Add Node`, `Remove Node`, `Delete` | `3/3` NATS pods `Ready` and `$SYS` / Raft quorum healthy (`./scripts/verify-sys-access.sh` plus replica checks). |
| **2** | [NACK Management](nack.md) | `Upgrade (.tgz + CRDs)`, `Update Config`, `Restart`, `Delete` | `nack` deployment `1/1 Ready`, CRDs up to date, and controller reconciles cleanly. |
| **3** | [Surveyor Management](surveyor.md) | `Upgrade (.tgz sync)`, `Update Config & Ingress`, `Restart`, `Delete` | `nats-surveyor` `1/1 Ready`, scraper `up == 1`, `nats_up == 1`, expected and surveyed counts match broker count. |
| **4** | [Server Management](server.md) | `Restart (with LDM Drain)`, `Replace` | Confirm `R=3` quorum (`<= 1` broker down at a time); wait until restarted/replaced pod is `Ready` and replicas sync. |
| **5** | [Account Management](account.md) | `Create`, `Update`, `Delete` | Cluster capacity rule passes (`sum(max_file / 3) <= approved allocation ceiling` (178Gi in base Dev)), account quota and Platform User are configured, and `Account` CR is `Ready=True` for the current generation. |
| **6** | [Stream Management](stream.md) | `Create`, `Update`, `Delete` (NACK `Stream` CRDs + maintenance) | Parent `Account` and `Platform User` ready, Stream fits quotas, CRD `Ready=True` for the current generation, and `R=3` replicas online. |
| **7** | [Consumer Management](consumer.md) | `Create`, `Update`, `Delete` (durable NACK `Consumer` CRDs + ACL sync) | Parent `Stream` exists and Consumer CRD is `Ready=True` for the current generation. Application User ACLs are bound in the next step. |
| **8** | [User Management](user.md) | `Create`, `Update (ACL & Password)`, `Delete` | Parent Account and any required Streams and Consumers are ready. Verify credentials and approved permissions, including pull + ACK for consuming services. |
| **9 (Triage)** | [Incident Triage](troubleshooting.md) | `Pod Crash/Pending`, `Disk Full`, `NACK Stuck`, `Quorum Loss` | Diagnose without deleting PVCs/PVs unless replacing a single failed broker (`R=3` quorum intact). |

For shared provisioning, change and retirement workflows, see [Resource Lifecycle](../platform-guides/resource.md). For design standards, naming rules, quotas, and pre-change validation criteria behind these SOPs, see [Platform Standards Overview](../platform-guides/overview.md).
