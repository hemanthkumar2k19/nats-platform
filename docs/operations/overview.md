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
- Kubernetes `>= v1.22` with `>= 3` worker nodes (`4 vCPU / 16 GB RAM`, SSD block `StorageClass` such as `gp3` or `premium-rwo`, and storage capacity `>= 900Gi`).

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

## 3. Available Operations SOPs

| SOP | Operations |
| --- | --- |
| [Cluster Management](cluster.md) | `Create`, `Upgrade (Version Only)`, `Update`, `Add Node`, `Remove Node`, `Delete`, `Cluster Validation & CLI Context Setup` |
| [Server Management](server.md) | `Restart`, `Drain`, `Replace` |
| [Account Management](account.md) | `Create`, `Update`, `Delete` |
| [User Management](user.md) | `Create`, `Update (Permissions & Password Rotation)`, `Delete` |
| [Stream Management](stream.md) | `Create`, `Update`, `Delete` (NACK `Stream` CRDs + runtime maintenance) |
| [Consumer Management](consumer.md) | `Create`, `Update`, `Delete` (durable NACK `Consumer` CRDs + ACL sync) |

For design standards, naming rules, quotas, and pre-change validation criteria behind these SOPs, see [Platform Standards Overview](../platform-guides/overview.md).
