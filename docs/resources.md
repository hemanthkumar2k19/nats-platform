# NATS JetStream Dev Environment - Capacity Estimation & AWS EKS Resource Proposal

Compact sizing analysis and infrastructure recommendation for a 3-node NATS JetStream (3x replication) deployment on AWS Shared EKS using a dedicated namespace (nats), while keeping repository Helm configuration cloud-agnostic so Platform/SRE teams plug in AWS-specific settings at deploy time.

---

## 1. Capacity Estimation

### 1.1 Traffic & Workload Assumptions (Conservative Approach A, 3x Burst)

| Parameter | Baseline Value | Assumption & Context |
| --- | --- | --- |
| Core NATS Traffic | 0 msgs/sec | 100% of transactional workload is treated as durable JetStream. |
| JetStream Write Rate | 300 msgs/sec avg (900 msgs/sec peak at 3x burst) | Models 300 TPS sustained transactions with 3x Dev load-test and settlement spikes. |
| Payload Size | 2.5 KiB avg (5 KiB max) | Conservative average size under the 5 KiB maximum payload requirement. |
| Message Overhead | 96 bytes (64 B headers + 32 B framing) | Total stored size per message is ~2.66 KB avg (~5.2 KB max). |
| Retention & Replication | 72 hours (3 days), 3x replicas | Standard 3-day Dev incident and weekend replay window across all 3 brokers. |
| Streams, Consumers & Subjects | 10 streams, 50 durable consumers (5/stream), 1,500 subjects | Matches default account bounds (4,500 peak deliveries/ACKs per second across 5 fanouts). |
| Client Connections | 40 persistent sockets | 1 socket per app pod (5 pub x 3 + 5 sub x 3 = 30) plus 10 admin/NACK/Surveyor sockets. |
| Fetch Batch & Safety Margin | 500 msgs/batch, 30% headroom (70% target utilization) | Standard pull batch size with a 30% operational buffer via [infra_calc.html](../infra_calc.html). |

---

### 1.2 Calculated Need vs. Recommended Machine Size

| Resource Layer | Raw Process Need (Per Node) | With +30% Headroom | Recommended K8s & AWS Size | Why This Size Is Proposed |
| --- | --- | --- | --- | --- |
| CPU | 234 mCPU | 334 mCPU (1 vCPU floor) | Pod: 500m req / 1500m limit; Node: 2 vCPU | Accommodates EKS system agents, NACK/Surveyor/reloader helpers, and 3x Dev burst restarts without throttling. |
| Memory | 496 MB | 709 MB | Pod: 1Gi req / 4Gi limit (3200MiB Go limit); Node: 8 GB | Absorbs 72h replay/leader RAM spikes while keeping ~3-4 GB free for Linux Page Cache so reads stay in memory. |
| Disk Storage (72h, 3x) | 192.4 GiB | 274.8 GiB | 300Gi EBS gp3 per pod (900Gi total); 210Gi store cap | Holds 72h of data safely; capping JetStream at 210Gi (70%) leaves 90Gi free for Raft logs, snapshots, and compaction. |
| Disk Write Speed | -- | 4.48 MB/s peak (13.4 MB/s cluster) | AWS EBS gp3 baseline (125 MB/s, 3,000 IOPS) | Uses under 4% of gp3 bandwidth (90 writes/sec/stream and 450 ACKs/sec/stream stay far below 7k/10k limits). |
| Total 3-Node Cluster | ~0.70 vCPU / ~1.5 GB / 577 GiB | ~1.0 vCPU / ~2.1 GB / 824 GiB | 3 x m6i.large (6 vCPU / 24 GB) + 3 x 300Gi gp3 (900Gi) | Balanced Dev baseline caching ~12.6 hours of recent reads in RAM at half the EC2 cost of m6i.xlarge. |

#### Why 500 mCPU / 1 GB NATS Needs 2 vCPU / 8 GB Worker Nodes
The sizing calculator measures only the NATS server process at steady state. On a real Shared EKS worker node, four things share each machine:
1. Linux OS + kubelet + EKS system pods (CNI, kube-proxy, EBS CSI): consumes ~250-400 mCPU and ~1.0-1.5 GB RAM per node.
2. Sidecar & helper pods (config reloader, NACK controller, NATS Surveyor): requests ~110 mCPU / ~160 MB (bursting higher during CRD syncs or metric scrapes).
3. NATS burst & recovery spikes: pod restarts (re-syncing 72h Raft data) and full-stream consumer replays temporarily spike CPU and Go heap 3x-4x above steady state.
4. Linux OS Page Cache (~3-4 GB spare RAM): free host RAM is not wasted -- Linux automatically caches recent JetStream messages there so consumer reads happen from memory with zero extra EBS read IOPS.

**AWS Instance Choice**: m6i.large (2 vCPU / 8 GB) is AWS's smallest non-burstable general-purpose instance (burstable t3 instances throttle CPU credits under sustained load, and 4 GB VMs starve the page cache). Propose m6i.xlarge (4 vCPU / 16 GB) only if Shared EKS enforces heavy security/logging DaemonSets (> 500 mCPU / > 1 GB per node) or Dev is also used for high-scale stress tests.

*(Growth Note: If average payload reaches a constant 5 KiB or sustained rate hits 600 TPS, expand gp3 PVCs online to 600Gi and set store maxSize to 420Gi per [Cluster Operations](operations/cluster.md#13-update).)*

---

## 2. AWS EKS Infrastructure & Resource Proposal

All NATS components (nats StatefulSet, nack, and nats-surveyor) run inside a dedicated namespace (nats) on Shared EKS using ClusterIP Services by default, with internal Layer-4 NLB and Layer-7 ALB handling external VPC traffic.

| Resource Domain | Cloud-Agnostic Requirement | AWS (Shared EKS) Recommendation | Operational Purpose & Design Notes |
| --- | --- | --- | --- |
| Kubernetes Cluster & Namespace | Managed K8s (>= v1.22), dedicated namespace nats | Shared AWS EKS (>= v1.22) with namespace nats | Isolates NATS RBAC, Secrets, Quotas, and NetworkPolicy from other tenant workloads. |
| Dedicated Node Pool (Proposed) | 3 dedicated worker nodes, 2 vCPU / 8 GB RAM each across 3 AZs | Dedicated EKS Managed Node Group: 3 x m6i.large (or t3.large; taint workload=nats:NoSchedule) | Protects AZ-pinned gp3 PVCs, podAntiAffinity rescheduling, EBS IOPS, and Linux Page Cache from noisy neighbors. Keep base YAML cloud-agnostic; pass nodeSelector/tolerations via SRE override. |
| Persistent Block Storage | 3 x 300Gi (900Gi total) ReadWriteOnce SSD PVCs + CSI | 3 x 300Gi EBS gp3 (3,000 IOPS, 125 MB/s) + AWS EBS CSI Driver | Separate from 100GiB OS disk; fast block fsync is mandatory for JetStream Raft (avoid gp2 and shared NFS/EFS). Set storageClassName to gp3 at deploy time. |
| L4 Client Ingress (nats-client-nlb) | 1x Internal Layer-4 TCP LB (TCP 4222 -> nats-svc) | Internal AWS NLB (Terraform or [nats-lb-values.yaml](../deploy/k8s/nats/dev-values/nats-lb-values.yaml)) | Exposes NATS client port 4222 (noAdvertise enabled); monitoring port 8222 stays internal. |
| L7 Metrics Ingress (nats-surveyor-alb) | 1x Internal Layer-7 HTTP LB (TCP 7777 /metrics, /healthz) | Internal AWS ALB ([nats-surveyor-ingress.yaml](../deploy/k8s/manifests/nats-surveyor-ingress.yaml)) | Exposes Prometheus /metrics to observability scrapers (healthcheck on /healthz). |
| Network, DNS & Registry | Private VPC subnets, App -> NLB (4222), Scraper -> ALB (7777/443) | VPC private subnets, Security Groups, Route53 Private Zone, Amazon ECR mirror | Zero cross-cluster routing (ports 7222/7422 disabled); see [deployment.md](deployment.md#network--firewall-architecture-single-namespace-nats). |
