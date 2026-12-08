# NATS Operations Overview

Compact Standard Operating Procedures (SOP) for SRE and Platform Engineers managing the 3-node **NATS JetStream (`R=3`)** cluster on Managed Kubernetes (`namespace: nats`).

---

## 1. Prerequisites

### Execution Host Requirements
All operations run from a dedicated **operator / automation host** with:

| Requirement | Details |
| --- | --- |
| **Kubernetes Admin Access** | `kubectl` and `helm` authenticated with cluster-admin (`master`) permissions on the target cluster. |
| **GitHub Repository Access** | Local clone of this repository with pull/push access for GitOps value changes. |
| **NATS CLI Installed** | `nats` CLI installed on the execution host (`0.5.1` tested). |
| **Artifact Access** | Local vendored Helm chart archives inside `deploy/k8s/charts/` (no external Helm repo needed) + container registry mirror for pinned images. |

### Cluster Requirements
- Kubernetes `>= v1.22` with `>= 3` worker nodes (`2 vCPU / 8 GB RAM`, SSD block `StorageClass` such as `gp3` or `premium-rwo`, and storage capacity `>= 900Gi`).

---

## 2. Tools Required

| Tool | Required Version | Purpose |
| --- | --- | --- |
| `kubectl` | Matching cluster minor (`+/- 1`) | Pod/PVC/CRD inspection, port-forwarding, node cordoning/draining |
| `helm` | `v3+` | Chart install, version upgrades, and config updates using vendored `.tgz` charts in `deploy/k8s/charts/` |
| `nats` CLI | `0.5.1` | Cluster quorum checks, meta leader step-downs, peer removal, stream/consumer checks |
| `git` | Any modern v2+ | Pull latest manifests and track `deploy/k8s/` changes in GitHub |
| `curl` | Any | Verify Surveyor `/metrics` and `/healthz` endpoints during validation |

---

## 3. Recommended Operations Order & Readiness Gates

Follow the layers below **top-to-bottom when provisioning** (and **reverse order -- `Consumer -> Stream -> User -> Account -> Cluster` -- when decommissioning**). Each layer depends on the quorum, credentials, or parent JetStream objects of the layer above it; skipping a gate turns simple lower-layer issues into misleading timeouts, `Authorization Violation` errors, or crash-looping NACK controllers.

| Order | SOP | Operations | Ensure Before Moving to Next Step |
| --- | --- | --- | --- |
| **1** | [Cluster Management](cluster.md) | `Create`, `Upgrade (Version Only)`, `Update`, `Add Node`, `Remove Node`, `Delete`, `Cluster Validation & CLI Context Setup` | `3/3` NATS pods `Ready`, NACK running, `nats-auth-secret` created, and `$SYS` / Raft quorum healthy (`./scripts/verify-sys-access.sh`). |
| **2** | [Server Management](server.md) | `Restart`, `Drain`, `Replace` | Confirm `R=3` quorum before acting (`<= 1` broker down at a time); wait until restarted/replaced pod is `Ready` and JetStream replicas are synced. |
| **3** | [Account Management](account.md) | `Create`, `Update`, `Delete` | Cluster capacity rule passes (`sum(max_file / 3) <= 178Gi`), account quota is live in `nats-values.yaml`, and NACK `Account` CRD reports `Ready=True`. |
| **4** | [User Management](user.md) | `Create`, `Update (Permissions & Password Rotation)`, `Delete` | Parent Account exists; Secret keys and SBAC ACLs (`Platform User` / `Application User`) are loaded via `SIGHUP`/upgrade (`./scripts/verify-platform-access.sh`). |
| **5** | [Stream Management](stream.md) | `Create`, `Update`, `Delete` (NACK `Stream` CRDs + runtime maintenance) | Parent `Account` and `Platform User` are ready; Stream fits `max_file`/`max_streams`, NACK `Stream` CRD is ready, and `R=3` replicas are online. |
| **6** | [Consumer Management](consumer.md) | `Create`, `Update`, `Delete` (durable NACK `Consumer` CRDs + ACL sync) | Parent `Stream` exists and `<app-user>` has matching `MSG.NEXT`, `$JS.ACK`, and `CONSUMER.INFO` ACLs; confirm end-to-end pull + ACK (`./scripts/verify-app-access.sh`). |

For design standards, naming rules, quotas, and pre-change validation criteria behind these SOPs, see [Platform Standards Overview](../platform-guides/overview.md).
