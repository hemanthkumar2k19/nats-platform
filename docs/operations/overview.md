# NATS Operations Overview

Compact Standard Operating Procedures (SOP) for SRE and Platform Engineers managing the 3-node **NATS JetStream (`R=3`)** cluster on Managed Kubernetes (`namespace: nats`).

Every SOP uses **one command per copy block** for clean copy-paste and keeps **inline Rollback steps** directly beside each change so recovery instructions are never scattered.

---

## 1. Prerequisites & Starting Point

### Start From This Repository
All chart archives (`./deploy/k8s/charts/*.tgz`), Helm values (`deploy/k8s/...`), NACK CRDs (`deploy/k8s/nack/defaults/`), and smoke scripts (`./scripts/*.sh`) must run from the root of this repository on the execution host:

```bash
git clone <this-repository-url>
```

```bash
cd nats-deploy
```

*(If you already have a local clone, sync before starting any change:)*

```bash
git pull
```

### Execution Host & Cluster Requirements

| Requirement | Details |
| --- | --- |
| **Kubernetes Admin Access** | `kubectl` and `helm` authenticated with cluster-admin (`master`) permissions on the target cluster. |
| **Kubernetes Cluster** | `>= v1.22` with `>= 3` worker nodes (`2 vCPU / 8 GB RAM`, SSD block `StorageClass` such as `gp3` or `premium-rwo`, `>= 900Gi` PV quota). |
| **Artifact Access** | Offline Helm charts inside `deploy/k8s/charts/` (no external Helm repo needed) + registry mirror access for pinned container images. |

---

## 2. Tools Required

| Tool | Required Version | Purpose |
| --- | --- | --- |
| `git` | Any modern v2+ | Clone/pull latest manifests and track `deploy/k8s/` changes in GitHub |
| `kubectl` | Matching cluster minor (`+/- 1`) | Pod/PVC/CRD inspection, port-forwarding, node cordoning/draining |
| `helm` | `v3+` | Chart install, upgrades, config updates, and rollbacks using `deploy/k8s/charts/*.tgz` |
| `nats` CLI | `0.5.1` | Cluster quorum checks, meta step-downs, peer removal, stream/consumer verification |
| `curl` | Any | Verify Surveyor `/metrics` and `/healthz` endpoints during validation |

---

## 3. Quick Operations Story (End-to-End Flow)

Follow this journey when onboarding a cluster and its first workload from scratch:

```text
[Step 0] git clone / git pull (enter nats-deploy repo root)
   |
   v
[Step 1] Cluster Create (cluster.md) -> deploy nats, nack, surveyor -> ./scripts/verify-sys-access.sh
   |
   v
[Step 2] Account & User (account.md / user.md) -> default-account / custom tenant + Secrets -> ./scripts/verify-platform-access.sh
   |
   v
[Step 3] Stream & Consumer (stream.md / consumer.md) -> apply NACK CRDs + verify -> ./scripts/verify-app-access.sh
   |
   v
[Step 4] Day-2 Maintenance (server.md / cluster.md) -> single-pod Restart, Drain, Replace, Upgrade, Scale
```

---

## 4. Recommended Operations Order & Readiness Gates

Follow the table **top-to-bottom when provisioning** (and **reverse order -- `Consumer -> Stream -> User -> Account -> Cluster` -- when decommissioning**). Each layer depends on the quorum, credentials, or parent JetStream state above it; skipping a readiness gate turns simple lower-layer issues into misleading timeouts, `Authorization Violation` errors, or crash-looping NACK controllers.

| Order | SOP | Operations | Ensure Before Moving to Next Step |
| --- | --- | --- | --- |
| **1** | [Cluster Management](cluster.md) | `Create`, `Upgrade`, `Update`, `Add Node`, `Remove Node`, `Delete`, `Validation & Contexts` | `3/3` NATS pods `Ready`, NACK running, `nats-auth-secret` created, and `$SYS` / Raft quorum healthy (`./scripts/verify-sys-access.sh`). |
| **2** | [Server Management](server.md) | `Restart`, `Drain`, `Replace` | Confirm `R=3` quorum before acting (`<= 1` broker down at a time); wait until restarted/replaced pod is `Ready` and JetStream replicas are synced. |
| **3** | [Account Management](account.md) | `Create`, `Update`, `Delete` | Cluster capacity rule passes (`sum(max_file / 3) <= 178Gi`), account quota is live in `nats-values.yaml`, and NACK `Account` CRD reports `Ready=True`. |
| **4** | [User Management](user.md) | `Create`, `Update (Permissions & Password)`, `Delete` | Parent Account exists; Secret keys and SBAC ACLs (`Platform User` / `Application User`) are loaded via `SIGHUP`/upgrade (`./scripts/verify-platform-access.sh`). |
| **5** | [Stream Management](stream.md) | `Create`, `Update`, `Delete` (NACK `Stream` CRDs + maintenance) | Parent `Account` and `Platform User` are ready; Stream fits `max_file`/`max_streams`, NACK `Stream` CRD is ready, and `R=3` replicas are online. |
| **6** | [Consumer Management](consumer.md) | `Create`, `Update`, `Delete` (durable NACK `Consumer` CRDs + ACL sync) | Parent `Stream` exists and `<app-user>` has matching `MSG.NEXT`, `$JS.ACK`, and `CONSUMER.INFO` ACLs; confirm end-to-end pull + ACK (`./scripts/verify-app-access.sh`). |

For design standards, naming rules, quotas, and pre-change validation criteria behind these SOPs, see [Platform Standards Overview](../platform-guides/overview.md).
