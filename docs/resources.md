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
| Streams, Consumers & Subjects | 10 streams, 50 durable consumers (5/stream), 1,500 subjects | Aggregate workload planning assumptions (4,500 peak deliveries/ACKs per second across 5 fanouts). DEFAULT is reserved for smoke testing. |
| Client Connections | 40 persistent sockets | 1 socket per app pod (5 pub x 3 + 5 sub x 3 = 30) plus 10 admin/NACK/Surveyor sockets. |
| Fetch Batch & Safety Margin | 500 msgs/batch, 30% headroom (70% target utilization) | Planning assumption; validate actual batch sizes, payloads, latency and resource utilization with representative tests. |

---

### 1.2 Calculated Need vs. Recommended Machine Size

| Resource Layer | Raw Process Need (Per Node) | At 70% Target Utilization | Recommended K8s & AWS Size | Why This Size Is Proposed |
| --- | --- | --- | --- | --- |
| CPU | 234 mCPU | 334 mCPU (1 vCPU floor) | Pod: 500m req / 1500m limit; Node: 2 vCPU | Allows headroom for EKS system agents and helpers; verify peak throttling and recovery under load. |
| Memory | 496 MB | 709 MB | Pod: 1Gi req / 4Gi limit (3200MiB Go limit); Node: 8 GB | Allows headroom for replay and leader RAM spikes; measure total container memory and available node page cache. |
| Disk Storage (72h, 3x) | 192.4 GiB | 274.8 GiB | 300Gi current baseline; 450Gi per broker for the full modeled workload and DEFAULT reservation | The current 178Gi allocation ceiling cannot hold 192.4Gi of live data. A 450Gi PVC with a 315Gi store cap and 267Gi allocation ceiling accommodates the model plus the existing DEFAULT allocation (~55.9Gi). |
| Disk Write Speed | -- | 4.69 MB/s peak (14.1 MB/s cluster), including 96B overhead | AWS EBS gp3 baseline (125 MB/s, 3,000 IOPS) | Payload bandwidth estimate only; measure fsync latency, Raft and replay overhead, IOPS and recovery under load. |
| Total 3-Node Cluster | ~0.70 vCPU / ~1.5 GB / 577 GiB | ~1.0 vCPU / ~2.1 GB / 824 GiB | 3 x m6i.large (6 vCPU / 24 GB) + 3 x 300Gi baseline (900Gi) or 3 x 450Gi (1350Gi) | Proposed sizing; verify node allocatable resources, cache pressure and recovery with load tests. |

### 1.3 Storage Admission Budget

The workload calculation assumes all 300 messages/s are retained for 72 hours: `300 * (2560 + 96) * 72 * 3600 = 206,530,560,000 bytes` (192.35 GiB per broker with R=3). The peak rate is for burst qualification; sustained peaks require a larger retention budget.

| Setting | Current Dev manifests | Full modeled workload option |
| --- | --- | --- |
| PVC per broker | 300Gi | 450Gi |
| JetStream file store limit (70% of PVC) | 210Gi | 315Gi |
| Account quota allocation (85% of store, rounded down) | 178Gi | 267Gi |
| Available after reserving DEFAULT 60GB (~55.9GiB) | ~122.1Gi | ~211.1Gi |
| Maximum theoretical tenant rate at 72h and modeled message size, after DEFAULT reservation | ~190 msgs/s | ~329 msgs/s |

At 300 msgs/s, 178Gi provides at most ~66.6 hours across all account allocations, or ~45.7 hours for tenant workloads after retaining the DEFAULT reservation. DEFAULT currently has only 60GB usable before replication (~20.9 hours even if fully assigned). It is a smoke-test account: its reference Stream is further limited to 256MiB and 10,000 messages. Tenant Stream `maxBytes`, `maxMsgs`, account allocations, and actual overhead may reduce retention further. Plan finite quotas using [Account Standards](platform-guides/account.md) and [Stream Standards](platform-guides/stream.md).

Keep 300Gi for bounded Dev workloads. For the 300 msgs/s / 72h tenant target while retaining DEFAULT, approve additional storage capacity and expand all PVCs before increasing the store and account limits. Recalculate every quota and verify by workload testing.

#### Why 500 mCPU / 1 GB NATS Needs 2 vCPU / 8 GB Worker Nodes
CPU and memory figures are planning estimates for the NATS server at steady state and require representative load testing. On a real Shared EKS worker node, four things share each machine:
1. Linux OS + kubelet + EKS system pods (CNI, kube-proxy, EBS CSI): consumes ~250-400 mCPU and ~1.0-1.5 GB RAM per node.
2. Sidecar & helper pods (config reloader, NACK controller, NATS Surveyor): requests ~110 mCPU / ~160 MB (bursting higher during CRD syncs or metric scrapes).
3. NATS burst & recovery spikes: pod restarts (re-syncing 72h Raft data) and full-stream consumer replays temporarily spike CPU and Go heap 3x-4x above steady state.
4. Linux OS Page Cache (available RAM): Linux can cache recent JetStream messages; actual cache hit rate and IOPS depend on workload, cgroup constraints and competing processes.

**AWS Instance Choice**: m6i.large (2 vCPU / 8 GB) is the proposed non-burstable general-purpose baseline. Validate allocatable resources independently of advertised node size. Propose m6i.xlarge (4 vCPU / 16 GB) only if Shared EKS enforces heavy security/logging DaemonSets (> 500 mCPU / > 1 GB per node) or Dev is also used for high-scale stress tests.

*(Growth Note: For approximately double the modeled storage demand, recalculate the allocation ceiling and volume size using Section 1.3. Follow [Cluster Operations](operations/cluster.md#12-update) for approved PVC expansion; 600Gi with a 420Gi store cap would allocate only 357Gi per broker, below the ~385Gi modeled raw data need even before reserving DEFAULT.)*

---

## 2. AWS EKS Infrastructure & Resource Proposal

All NATS components (nats StatefulSet, nack, and nats-surveyor) run inside a dedicated namespace (nats) on Shared EKS using ClusterIP Services by default, with internal Layer-4 NLB and Layer-7 ALB handling external VPC traffic.

| Resource Domain | Cloud-Agnostic Requirement | AWS (Shared EKS) Recommendation | Operational Purpose & Design Notes |
| --- | --- | --- | --- |
| Kubernetes Cluster & Namespace | Managed K8s (>= v1.22), dedicated namespace nats | Shared AWS EKS (>= v1.22) with namespace nats | Isolates NATS RBAC, Secrets, Quotas, and NetworkPolicy from other tenant workloads. |
| Dedicated Node Pool (Proposed) | 3 dedicated worker nodes, 2 vCPU / 8 GB RAM each across 3 AZs | Dedicated EKS Managed Node Group: 3 x m6i.large (taint workload=nats:NoSchedule) | Protects AZ-pinned gp3 PVCs, podAntiAffinity rescheduling, EBS IOPS, and Linux Page Cache from noisy neighbors. Keep base YAML cloud-agnostic; pass nodeSelector/tolerations via SRE override. |
| Persistent Block Storage | 3 x 300Gi (900Gi total) ReadWriteOnce SSD PVCs + CSI | 3 x 300Gi EBS gp3 baseline, or 3 x 450Gi for the 72h modeled workload plus DEFAULT (3,000 IOPS, 125 MB/s per volume) + AWS EBS CSI Driver | Separate from 100GiB OS disk; fast block fsync is mandatory for JetStream Raft (avoid gp2 and shared NFS/EFS). Set storageClassName to gp3 at deploy time. |
| L4 Client Ingress (nats-client-nlb) | 1x Internal Layer-4 TCP LB (TCP 4222 -> nats-svc) | Internal AWS NLB (Terraform or [nats-lb-values.yaml](../deploy/k8s/nats/dev-values/nats-lb-values.yaml)) | Exposes NATS client port 4222 (noAdvertise enabled); monitoring port 8222 stays internal. |
| L7 Metrics Ingress (nats-surveyor-alb) | 1x Internal Layer-7 HTTP LB (approved HTTP/HTTPS listener, backend 7777 /metrics) | Internal AWS ALB ([nats-surveyor-ingress.yaml](../deploy/k8s/manifests/nats-surveyor-ingress.yaml)) | Exposes Prometheus /metrics to observability scrapers (healthcheck on /healthz). |
| Network, DNS & Registry | Private VPC subnets, App -> NLB (4222), Scraper -> ALB (7777/443) | VPC private subnets, Security Groups, Route53 Private Zone, Amazon ECR mirror | Zero cross-cluster routing (ports 7222/7422 disabled); see [deployment.md](deployment.md#network--firewall-architecture-single-namespace-nats). |
