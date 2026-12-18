# NATS Operations Overview

Standard Operating Procedures (SOP) for SRE and Platform Engineers operating the **NATS JetStream (`R=3`)** cluster and helper components (`namespace: nats`). Underlying Kubernetes worker node lifecycle (node provisioning, cordoning, OS patching) belongs to Kubernetes infrastructure management and is out of scope for these NATS SOPs.

- **Scope & Operating Model**: See [Phase 1 vs Phase 2 Scope](../scope.md) (`GitOps = N/A`, `Backup/Restore = Deferred`, `DR = Not in Scope`, `Encryption = Disabled`) and [Application Onboarding Guide](../app-guides/onboarding/overview.md) (Jira intake + manual SRE review).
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

---

## 3. Day-0 vs Day-2 Journey

```text
[Day-0] docs/installation.md
   |  Clone repo -> Secrets -> Helm deploy (nats, nack, surveyor) -> Default CRDs -> CLI setup -> ./scripts/verify-*.sh
   v
[Day-2] docs/operations/ (SOPs below)
   |  NATS Cluster -> NACK -> Surveyor -> Server (LDM Restart / Replace) -> Account -> User -> Stream -> Consumer
```

---

## 4. Recommended Day-2 Operations Order & Readiness Gates

Follow the table **top-to-bottom when upgrading infrastructure or adding tenant layers** (and **reverse order -- `Consumer -> Stream -> User -> Account -> Helpers -> Cluster` -- when decommissioning**). Skipping a readiness gate turns lower-layer issues into cascading timeouts, `Authorization Violation` errors, or crash-looping NACK controllers.

| Order | SOP | Day-2 Operations | Ensure Before Moving to Next Step |
| --- | --- | --- | --- |
| **0 (First)** | [Day-0 Installation Guide](../installation.md) | `Initial Install`, `Default CRDs`, `nats-util Pod`, `Smoke + RBAC Verification` | Day-0 completed cleanly and all three `./scripts/verify-*.sh` checks pass. |
| **1** | [Cluster Management](cluster.md) | `Upgrade (.tgz sync)`, `Update`, `Add Node`, `Remove Node`, `Delete` | `3/3` NATS pods `Ready` and `$SYS` / Raft quorum healthy (`./scripts/verify-sys-access.sh`). |
| **2** | [NACK Management](nack.md) | `Upgrade (.tgz + CRDs)`, `Update Config`, `Restart`, `Delete` | `nack` deployment `1/1 Ready`, CRDs up to date, and controller reconciles cleanly. |
| **3** | [Surveyor Management](surveyor.md) | `Upgrade (.tgz sync)`, `Update Config & Ingress`, `Restart`, `Delete` | `nats-surveyor` `1/1 Ready` (`expectedServers` matches broker count; `nats_up == 1`). |
| **4** | [Server Management](server.md) | `Restart (with LDM Drain)`, `Replace` | Confirm `R=3` quorum (`<= 1` broker down at a time); wait until restarted/replaced pod is `Ready` and replicas sync. |
| **5** | [Account Management](account.md) | `Create`, `Update`, `Delete` | Cluster capacity rule passes (`sum(max_file / 3) <= 178Gi`), quota live in `nats-values.yaml`, and `Account` CR `Ready=True`. |
| **6** | [User Management](user.md) | `Create`, `Update (ACL & Password)`, `Delete` | Parent Account exists; Secret keys and SBAC `allow`/`deny` rules loaded via `SIGHUP`/upgrade (`./scripts/verify-platform-access.sh`). |
| **7** | [Stream Management](stream.md) | `Create`, `Update`, `Delete` (NACK `Stream` CRDs + maintenance) | Parent `Account` and `Platform User` ready; Stream fits quotas, CRD `Ready=True`, and `R=3` replicas online. |
| **8** | [Consumer Management](consumer.md) | `Create`, `Update`, `Delete` (durable NACK `Consumer` CRDs + ACL sync) | Parent `Stream` exists and `<username>` has `MSG.NEXT`, `$JS.ACK`, `CONSUMER.INFO` ACLs; pull + ACK verified (`./scripts/verify-app-access.sh`). |
| **9 (Triage)** | [Incident Triage](troubleshooting.md) | `Pod Crash/Pending`, `Disk Full`, `NACK Stuck`, `Quorum Loss` | Diagnose without deleting PVCs/PVs unless replacing a single failed broker (`R=3` quorum intact). |

For design standards, naming rules, quotas, and pre-change validation criteria behind these SOPs, see [Platform Standards Overview](../platform-guides/overview.md).
