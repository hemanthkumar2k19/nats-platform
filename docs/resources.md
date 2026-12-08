# NATS JetStream Dev Environment - AWS Shared EKS Sizing & Resource Requirements

Infrastructure and capacity specification for a 3-node **NATS JetStream (`R=3`)** deployment targeting **AWS Shared EKS** (dedicated namespace `nats`), while keeping repository Helm values cloud-agnostic (`storageClassName: ""`, no hardcoded AWS labels/annotations) so Platform/SRE teams apply cloud specifics cleanly at deploy time.

---

## 1. AWS EKS Resource Requirements & Node Pool Proposal

All NATS components (`nats` StatefulSet, `nack`, and `nats-surveyor`) run inside **dedicated namespace `nats`** on Shared EKS (`ClusterIP` Services by default; internal L4 NLB / L7 ALB for external traffic).

| Resource Domain | Cloud-Agnostic Baseline Requirement | AWS (Shared EKS) Recommendation | Operational Purpose & Design Notes |
| --- | --- | --- | --- |
| **Kubernetes Cluster & Namespace** | Managed K8s (`>= v1.22`), **dedicated namespace `nats`** | **Shared AWS EKS** (`>= v1.22`) with namespace `nats` | Isolates NATS RBAC, Secrets, Quotas, and `NetworkPolicy` from other tenant workloads. |
| **Dedicated Node Pool *(Proposed)*** | **3 dedicated worker nodes**, `4 vCPU / 16 GB RAM` each across 3 AZs | **Dedicated EKS Managed Node Group**: `3 x m6i.xlarge` (taint `workload=nats:NoSchedule`) | **Strongly proposed** on Shared EKS: protects AZ-pinned `gp3` PVCs, `podAntiAffinity` rescheduling, EBS IOPS, and Linux OS Page Cache from noisy neighbors. *(Keep base YAML cloud-agnostic; pass nodeSelector/tolerations via SRE override. If shared nodes are mandated, enforce `requests == limits` Guaranteed QoS.)* |
| **Persistent Block Storage** | **3 x `300Gi` (`900Gi` total)** `ReadWriteOnce` SSD block PVCs + CSI | **3 x `300Gi` EBS `gp3`** (`3,000` IOPS, `125 MB/s`) + **AWS EBS CSI Driver** | Separate from `100GiB` OS disk; fast block fsync is mandatory for JetStream Raft (avoid `gp2` and shared NFS/EFS). Set `storageClassName: "gp3"` at deploy time. |
| **L4 Client Ingress (`nats-client-nlb`)** | 1x Internal Layer-4 TCP LB (`TCP:4222` -> `Service/nats-svc`) | **Internal AWS NLB** (Terraform or [nats-lb-values.yaml](../deploy/k8s/nats/dev-values/nats-lb-values.yaml)) | Exposes NATS `TCP:4222` (`noAdvertise: true`); monitoring port `8222` stays internal. |
| **L7 Metrics Ingress (`nats-surveyor-alb`)** | 1x Internal Layer-7 HTTP LB (`TCP:7777` `/metrics`, `/healthz`) | **Internal AWS ALB** ([nats-surveyor-ingress.yaml](../deploy/k8s/manifests/nats-surveyor-ingress.yaml)) | Exposes Prometheus `/metrics` to observability scrapers (`healthcheck: /healthz`). |
| **Network, DNS & Registry** | Private VPC subnets, App -> NLB (`4222`), Scraper -> ALB (`7777`/`443`) | VPC private subnets, Security Groups, **Route53 Private Zone**, **Amazon ECR** mirror | Zero cross-cluster routing (`7222`/`7422` disabled); see [deployment.md](deployment.md#network--firewall-architecture-single-namespace-nats). |

---

## 2. Capacity Estimation (Simple Summary)

Built using [infra_calc.html](../infra_calc.html) with **Conservative Approach A** (`100%` durable JetStream traffic):
- **Traffic**: 300 messages/sec sustained (`5x` burst to 1,500 writes/sec and 7,500 consumer deliveries/sec across 10 streams and 50 consumers).
- **Message Size**: 2.5 KiB average payload (5 KiB max), plus ~96 bytes for headers and NATS framing (~2.66 KB stored per message; ~5.2 KB max).
- **Retention & Replication**: 72 hours (3 days) stored across all 3 brokers (`R=3`), keeping **30% spare headroom** on disk, CPU, and memory.

| Resource | Simple Calculation (Per Node) | Calculated Need (+30% Headroom) | Configured in Kubernetes (`nats-values.yaml`) | Why This Size |
| --- | --- | --- | --- | --- |
| **Disk Storage (72h)** | 300 msgs/s x ~2.66 KB x 72h = ~192 GiB raw (+30% margin) | **~275 GiB** | **300Gi PVC per pod** (900Gi cluster total), `maxSize` **210Gi** | 300Gi holds 72h of data safely; capping JetStream at 210Gi (70%) leaves 90Gi free for Raft logs and compaction. |
| **Disk Write Speed** | 1,500 peak msgs/s x ~5.2 KB | **7.5 MB/s** peak | **EBS gp3** baseline (125 MB/s, 3,000 IOPS) | Uses under 6% of gp3 disk throughput with plenty of burst margin. |
| **CPU (Broker Pod)** | Base server + 1,500 writes/s + 7,500 ACKs/s = ~0.35 vCPU raw (+30% margin) | **~0.50 vCPU** | **1000m (1 vCPU) request / 3000m (3 vCPU) limit** | Prevents CPU throttling during 5x traffic bursts and pod recovery syncs. |
| **Memory (Broker Pod)** | Base process + 50 consumers + 10 streams + 40 sockets = ~496 MB raw (+30% margin) | **~709 MB** | **4Gi request / 12Gi limit** (`GOMEMLIMIT` 9600MiB) | Leaves generous memory for JetStream leader spikes and OS disk read caching before GC/OOM limits. |
| **Worker Node Fit** | NATS + reloader + NACK + Surveyor requests combined (~1.1 vCPU / ~4.15 Gi) | **~3 vCPU / ~12 GiB** allocated | **3 x (4 vCPU / 16 GB RAM)** dedicated nodes | Leaves ~1 vCPU and ~4 GB free per node for OS, `kubelet`, and Linux page cache. |

> *(Growth Note: If traffic later averages a full 5 KiB on every message or reaches 600 msgs/sec sustained, resize the `gp3` PVCs online to 600Gi and set `maxSize` to 420Gi per [Cluster Operations](operations/cluster.md#13-update).)*
