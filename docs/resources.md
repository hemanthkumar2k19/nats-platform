# NATS JetStream Dev Environment - CSP Resource Requirements & Sizing Justification

Formal infrastructure specification for the 3-node **NATS JetStream (`R=3`)** Managed Kubernetes Dev deployment ([nats-values.yaml](../deploy/k8s/nats/nats-values.yaml)), formatted for direct SRE / Architecture handoff and Confluence import.

---

## 1. CSP Resource Requirements & Recommendations

All NATS workloads (`nats` StatefulSet, `nack` controller, and `nats-surveyor` exporter) run inside a single Kubernetes namespace (`nats`) using `ClusterIP` Services by default, with external boundary traffic routed through two dedicated internal Load Balancers.

| Resource Domain | Platform-Agnostic Requirement | AWS (EKS) Recommendation | GCP (GKE) Recommendation | Operational Purpose & Sizing Notes |
| --- | --- | --- | --- | --- |
| **Kubernetes Control Plane** | Managed Kubernetes cluster (`>= v1.22` for `networking.k8s.io/v1` Ingress) | **Amazon EKS** (`>= v1.22`) | **Google GKE Standard** (`>= v1.22`) | Single dedicated namespace `nats` hosting `nats`, `nack`, and `nats-surveyor`. |
| **Worker Node Pool (Compute)** | **3 worker nodes**, **`4 vCPU / 16 GB RAM`** each across 3 AZs | **3 x `m6i.xlarge`** (or `m7i.xlarge`; `t3.xlarge` acceptable for low-cost Dev) | **3 x `n2-standard-4`** (or `e2-standard-4` for low-cost Dev) | Enforces `1` NATS broker pod per node via `podAntiAffinity`; allocates `~3 vCPU / ~12 GB` to NATS and leaves `~1 vCPU / ~4 GB` for OS, `kubelet`, `reloader`, `nack`, and `nats-surveyor`. |
| **Persistent Block Storage** | **3 x `200Gi` (`600Gi` total)** `ReadWriteOnce` SSD block volumes + CSI driver | **3 x `200Gi` EBS `gp3`** (`3,000` baseline IOPS, `125 MB/s`) + **AWS EBS CSI Driver** | **3 x `200Gi` `premium-rwo`** (`pd-ssd`) + **GCE PD CSI Driver** | Dedicated disk separate from `100GiB` node OS root volume. Low-latency block fsync is mandatory for JetStream Raft; avoid `gp2` (IOPS-throttled) and shared NFS/EFS. |
| **L4 Client Ingress (`nats-client-nlb`)** | 1x Internal Layer-4 TCP Load Balancer (`TCP:4222` -> `Service/nats-svc`) + LB Controller | **Internal NLB** + **AWS Load Balancer Controller** | **Internal Passthrough Network LB (L4 ILB)** | Exposes client pub/sub & JetStream (`TCP:4222`) to external application subnets (`deploy/k8s/nats/nats-lb-values.yaml`); monitoring port `8222` stays internal. |
| **L7 Metrics Ingress (`nats-surveyor-alb`)** | 1x Internal Layer-7 HTTP Load Balancer (`TCP:7777` `/metrics`, `/healthz` -> `Service/nats-surveyor`) | **Internal ALB** (`ingressClassName: alb`) + **AWS Load Balancer Controller** | **Internal Application LB** (`ingressClassName: gce-internal`) | Exposes Prometheus `/metrics` to external observability scrapers (`deploy/k8s/nats-surveyor/nats-surveyor-ingress.yaml`) with target health check on `/healthz`. |
| **Network, Firewall & DNS** | Private VPC subnets, App -> NLB (`TCP:4222`), Scraper -> ALB (`TCP:7777` or `443`), internal DNS | VPC private subnets, Security Groups / NACLs, **Route53 Private Hosted Zone** | VPC private subnets, VPC Firewall rules, **Cloud DNS Private Zone** | Zero cross-cluster NATS routing (`7222`/`7422` disabled); see [deployment.md](deployment.md#network--firewall-architecture-single-namespace-nats). |
| **Container Registry Access** | Outbound HTTPS (`443`) to Docker Hub or private mirror for pinned images + Helm repo | **Amazon ECR** (pull-through cache / mirror if air-gapped) | **Artifact Registry** (mirror if air-gapped) | Required images: `nats:2.15.3-alpine`, `natsio/nats-server-config-reloader:0.25.0`, `natsio/jetstream-controller:0.25.0`, `natsio/nats-surveyor:0.9.13`. |

---

## 2. Capacity Estimation & Sizing Justification

Resource allocations are derived from a standard transactional Payments Bank Dev traffic model at **`72h` retention (`R=3`)** and computed using the empirical benchmark constants in [infra_calc.html](../infra_calc.html) (`targetUtil = 0.70`, preserving `30%` headroom).

### 2.1 Traffic & Workload Assumptions (Payments Bank Dev, 40/60 Split)

The baseline models `400` msgs/s sustained steady throughput split **`40%` Core NATS / `60%` JetStream** to reflect transactional banking flows (payment initiation, ISO 20022/UPI/ACH leg events, fraud scoring, core ledger postings, and webhook notifications):

| Input Parameter | Symbol | Baseline (Avg) | Peak / Multiplier | Banking Workload Justification |
| --- | --- | --- | --- | --- |
| **Core NATS Rate** (`40%`) | `x_core_avg`, `k_peak_core` | `160` msgs/s | `3.0x` -> `480` msgs/s | Ephemeral RPC request/reply, account lookups, heartbeats (`c_core = 2` -> `960` deliveries/s peak). |
| **JetStream Write Rate** (`60%`) | `x_js_avg`, `k_peak_js` | `240` msgs/s | `5.0x` -> `1,200` msgs/s | `~20.74M` durable events/day; `5x` burst covers salary-day spikes, EOD settlement cutoffs, and load tests. |
| **Consumers per Stream** | `c_js` | `5` | -- | Average fanout per stream (e.g., Ledger, Fraud, Settlement, Audit, Notifications -> `y_js = 6,000` ACKs/s peak). |
| **Payload Size** | `payload_avg`, `k_payload_peak` | `2,048` B (`2 KiB`) | `2.0x` -> `4,096` B (`4 KiB`) | Full JSON / ISO 20022 event payload with buffer for larger remittance/enrichment messages. |
| **Headers + Wire Framing** | `header`, `s_proto` | `64` B + `32` B | -- | Total on-disk message size: `s_msg_avg = 2,144 B` (`4,192 B` peak). |
| **Retention & Replication** | `retention_hours`, `R` | `72` h (`259,200` s) | `R = 3` | Standard 3-day weekend/incident replay window across `3` Raft replicas. |
| **Streams, Consumers & Subjects** | `n_stream`, `n_consumer`, `n_subj` | `10` streams | `50` consumers, `1,500` subjects | Provides headroom matching account quotas in `nats-values.yaml` (`max_streams: 10`, `max_consumers: 50`). |
| **Client Connections** | `n_conn` | `40` sockets | -- | `5` pub services x `3` pods + `5` sub services x `3` pods (`1` conn/pod = `30`) + `10` admin/ops sockets (`nack`, `surveyor`, CLI). |
| **Batch Size & Headroom** | `batch_size`, `headroom` | `500` msgs/fetch | `30%` (`targetUtil = 0.70`) | Standard pull batching and `30%` operational safety buffer. |

---

### 2.2 Mathematical Sizing Calculations (`infra_calc.html` Model)

All formulas below calculate per-node resource demand (before rounding to Kubernetes requests/limits and cloud VM SKUs):

#### A. Disk Capacity & Bandwidth Math (`72h` Retention, `R=3`)
1. **Average Stored Message Size (`s_msg_avg`)**:
   ```text
   s_msg_avg = payload_avg + header + s_proto = 2,048 + 64 + 32 = 2,144 bytes
   s_msg_peak = payload_peak + header + s_proto = 4,096 + 64 + 32 = 4,192 bytes
   ```
2. **Raw Stored Data per Node (`72h = 259,200 s`)**:
   Because `R=3` stores a full replica of JetStream data on each of the `3` brokers:
   ```text
   raw_disk_node = x_js_avg * s_msg_avg * (72 * 3600)
                 = 240 * 2,144 * 259,200
                 = 133,373,952,000 bytes = 133.37 GB (124.21 GiB)
   ```
3. **Provisioned Disk per Node (`30%` Headroom -> `targetUtil = 0.70`)**:
   ```text
   prov_disk_node = raw_disk_node / 0.70
                  = 133.37 GB / 0.70 = 190.53 GB (177.45 GiB)
   cluster_total  = 190.53 GB * 3     = 571.60 GB (532.35 GiB)
   ```
4. **Peak Disk Write Bandwidth**:
   ```text
   write_bw_node    = (x_js_peak * s_msg_peak) / (1024 * 1024)
                    = (1,200 * 4,192) / 1,048,576 = 4.80 MB/s per node (14.39 MB/s cluster)
   ```

#### B. CPU Math (Per Node, `mCPU`)
Using `infra_calc.html` benchmark coefficients (`mcpu_base = 50`, `ALPHA_JS_WRITE = 0.0320`, `ALPHA_ACK = 0.0330`, `ALPHA_BATCH = 0.0011`, `ALPHA_CORE_PUB = 0.0005`, `ALPHA_CORE_SUB = 0.0006`, `ALPHA_STREAM = 0.6600`, `ALPHA_CONN = 0.0100`):
```text
mcpu_js_write = 0.0320 * 1,200                     =  38.40 mCPU
mcpu_ack      = 0.0330 * 6,000                     = 198.00 mCPU
mcpu_batch    = 0.0011 * (6,000 / 500)             =   0.01 mCPU
mcpu_core     = (0.0005 * 480) + (0.0006 * 960)    =   0.82 mCPU
mcpu_stream   = 0.6600 * 10                        =   6.60 mCPU
mcpu_conn     = 0.0100 * (40 / 3)                  =   0.13 mCPU
raw_mcpu      = 50.00 + 38.40 + 198.00 + 0.01 + 0.82 + 6.60 + 0.13 = 293.96 mCPU
prov_mcpu     = 293.96 / 0.70                      = 419.95 mCPU (0.42 vCPU -> 1 vCPU floor)
```

#### C. Memory Math (Per Node, Go Process RAM)
Using `infra_calc.html` memory coefficients (`ram_base = 128 MB`, `BETA_SUBJ = 313.33 B`, `BETA_STREAM = 234 KiB`, `BETA_CONSUMER = 7.293 MB`, `BETA_CONN = 64 KiB`):
```text
ram_subj     = (313.33 / 1,048,576) * 1,500        =   0.45 MB
ram_stream   = (234 / 1,024) * 10                  =   2.29 MB
ram_consumer = 7.293 * 50                          = 364.65 MB
ram_conn     = (64 / 1,024) * (40 / 3)             =   0.83 MB
raw_ram      = 128.00 + 0.45 + 2.29 + 364.65 + 0.83 = 496.22 MB
prov_ram     = 496.22 / 0.70                       = 708.88 MB (0.69 GiB; 2.08 GB cluster)
```

#### D. Architecture Guardrail Verification
- **Writes / Stream**: `1,200 / 10 = 120 writes/s/stream <= 7,000` ceiling -> **PASS**
- **ACKs / Stream**: `6,000 / 10 = 600 ACKs/s/stream <= 10,000` ceiling -> **PASS**
- **Peak Payload**: `4.00 KiB <= 8.0 KiB` socket bloat threshold -> **PASS**
- **Storage Write Bandwidth**: `4.80 MB/s` peak is `< 4%` of AWS `gp3` (`125 MB/s`, `3,000 IOPS`) and `< 6%` of `200Gi` GCP `premium-rwo` (`~96 MB/s`, `3,000 IOPS`).

---

### 2.3 Bridging `infra_calc` Floor to Kubernetes Dev Allocations

| Layer | `infra_calc.html` Calculated Floor | Configured K8s Dev Allocation (`nats-values.yaml`) | Engineering Justification |
| --- | --- | --- | --- |
| **Disk (PVC / Node)** | `190.53 GB` (`177.45 GiB`) | **`200Gi` PVC (`600Gi` total)**, `fileStore.maxSize: 140Gi`, `ECOMMERCE.max_file: << 180GB >>` | Rounds `177.45 GiB` cleanly to standard `200Gi` block storage. `140Gi` (`70%` of PVC) holds `124.21 GiB` raw `72h` payload data with `~15.8 GiB` buffer plus `60Gi` reserved for Raft WAL/snapshots/compaction; `180GB` (`60GB/node`) bounds a single tenant inside `140Gi`. |
| **CPU (Pod Req / Limit)** | `420 mCPU` steady | **`1000m` req / `3000m` limit** (`reloader: 10m/50m`) | Prevents CFS throttling during `5x`-`10x` burst tests, Raft snapshot transfers on pod restart, and TLS/auth handshakes. |
| **Memory (Pod Req / Limit)** | `709 MB` steady Go heap | **`4Gi` req / `12Gi` limit** (`GOMEMLIMIT: "9600MiB"`, `reloader: 32Mi/64Mi`) | Allocates `~78%` Go GC soft ceiling (`9600MiB`) to absorb JetStream Meta/Stream Leader skew (`2m` dedup tables + `50`-consumer `deliverPolicy: all` scans) and prevent `OOMKill` (`Exit 137`), while leaving host RAM for Linux OS Page Cache. |
| **Worker Node VM Size** | -- | **`3 x (4 vCPU / 16 GB RAM)`** nodes | Dedicated `~3 vCPU / ~12 GB` for `nats` + `reloader`, preserving `~1 vCPU / ~4 GB` headroom for OS, `kubelet`, DaemonSets, `nack` (`50m/64Mi` -> `200m/128Mi`), `nats-surveyor` (`50m/64Mi` -> `200m/128Mi`), and Linux Page Cache cushioning for zero-IOPS live consumer reads. |
