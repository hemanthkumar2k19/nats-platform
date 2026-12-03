# NATS Limits & Sizing Reference (`4 vCPU / 16 GB RAM / 100 GB Disk` Baseline)

This document defines the limit architecture, proportional sizing rules, and operational rationale for a standard **3-node NATS JetStream (`R=3`) Dev cluster** running on **`4 vCPU, 16 GB RAM, 100 GB disk` per NATS worker node**, anchored to empirical benchmarks in [infra_calc.html](../infra_calc.html), official NATS documentation (`docs.nats.io`), and Synadia production guidance (`docs.synadia.com`).

When future capacity planning changes the node size (for example `8 vCPU / 32 GB / 500 GB`), apply the **Proportional Rule** column in each table to scale limits consistently.

---

## 1. Reference Infrastructure Envelope & Capacity Ceiling (`infra_calc.html`)

- **Cluster Topology**: `3` Kubernetes worker nodes, `1` NATS pod per node (`podAntiAffinity`), `R=3` file-backed JetStream.
- **Per-Node Hardware Budget**: `4 vCPU`, `16 GB RAM`, `100 GB` block PVC (`gp3` / `premium-rwo`).
- **Expected Workload Ceiling at `72h` Retention** (`1,120 B` avg msg = `1024 B` payload + `64 B` header + `32 B` framing, `+30%` headroom):
  - **Light Dev (`50` avg JS msgs/s, `150` peak)**: `98 mCPU`, `247 MB` RAM, **`20.7 GB` disk/node** (`62.2 GB` cluster).
  - **Realistic Standard Dev (`200` avg JS msgs/s, `600` peak)**: `161 mCPU`, `290 MB` RAM, **`82.9 GB` disk/node** (`248.8 GB` cluster).
  - **Max `100 GB`/node ceiling at `72h`**: **`~241` avg JS msgs/s** (`723` peak), **`2.33 - 1.1` MB/s** write bandwidth (easily inside `gp3` `3,000` IOPS / `125 MB/s`), using under `0.3 vCPU` and `~300 MB` process RAM.

> **Key Operational Insight**: In NATS JetStream, **Disk (`rate x retention x R3`)** hits its limit long before CPU or RAM. Meanwhile, unallocated host RAM on a `16 GB` node is not wasted -- Linux automatically uses free host RAM as **OS Page Cache**, serving live streaming consumers with zero physical disk read IOPS.

---

## 2. Compute, Memory & `GOMEMLIMIT` Sizing

Do **not** assign all `4 vCPU` or `16 GB` to the `nats` container limit. Reserve capacity for kubelet, CNI/DaemonSets, the `reloader` sidecar, and Linux OS Page Cache.

| Resource / Setting | Managed K8s Dev Default (`nats-values.yaml`, `4 vCPU / 16 GB`) | Local KIND Override (`nats-local-values.yaml`) | Proportional Rule for Future Re-Sizing | Operational Rationale |
| --- | --- | --- | --- | --- |
| `nats` CPU request / limit | `500m` / `2000m` | `100m` / `500m` | Request `>=` steady demand + `30%`; limit `50%-75%` of node vCPU (`2-3 vCPU` on `4 vCPU` node) | Leaves CPU for kubelet/DaemonSets and `reloader`, while giving `20-30%+` burst headroom (Synadia sizing rule) for JetStream Raft catchup and TLS/reconnect storms. |
| `nats` Memory request / limit | `1Gi` / `2Gi` (scale to `4Gi` only if > `100` consumers or millions of subjects) | `256Mi` / `512Mi` | Size to `(worst-case leader RAM + 30% headroom)` rounded up; keep total container limits well below host RAM (`<= 25-50%` of `16 GB`) | `infra_calc` assigns `128 MB` base + `~7.29 MB`/consumer + `~313 B`/subject (`50` consumers = `~707 MB` provisioned), **and** Meta/Stream leaders can hold several times more heap than followers (dedup tables + FileStore cache). Leaving `14 GB` unallocated on the `16 GB` host preserves Linux OS Page Cache. |
| `GOMEMLIMIT` | `1600MiB` (at `2Gi` limit) | `400MiB` (at `512Mi` limit) | **`75% - 80%` of container `limits.memory`** | `nats-server` is a Go binary. `GOMEMLIMIT` triggers Go GC aggressively before Linux cgroup hard-kills (`OOMKill`) the pod. Also caps auto-sized JetStream memory stores. |
| `reloader` sidecar | `10m`/`50m` CPU, `32Mi`/`64Mi` RAM | `10m`/`50m` CPU, `32Mi`/`64Mi` RAM | Fixed small footprint (not workload-proportional) | Only watches `/etc/nats-config/nats.conf` and signals `SIGHUP`; required for `LimitRange` compliance. |
| `nack` controller | `50m`/`200m` CPU, `64Mi`/`128Mi` RAM | `50m`/`200m` CPU, `64Mi`/`128Mi` RAM | Fixed (`100m`/`256Mi` RAM only if > `200` JetStream CRDs) | Reconciles Kubernetes CRDs via `$JS.API.>`; prevents BestEffort eviction. |
| `nats-surveyor` | `50m`/`200m` CPU, `64Mi`/`128Mi` RAM | `50m`/`200m` CPU, `64Mi`/`128Mi` RAM | Fixed (`256Mi` RAM if hundreds of streams/accounts with `accountsDetailed`) | Polls `$SYS` on scrape (`expectedServers=3`). |

---

## 3. Storage & Account Quota Nesting (`100 GB` Disk Baseline)

With `R=3`, every JetStream byte is stored **3 times** (once per pod). Storage limits must nest strictly inside each node's PVC so disk compaction, Raft logs, and snapshots never hit `ENOSPC` (which halts JetStream writes cluster-wide):

```text
Per-Node Block PVC: 100Gi
  |-- Server fileStore.maxSize: 70Gi (70% of PVC; 30% headroom for Raft WAL, snapshots, compaction)
  |-- 3-Node Cluster JetStream Capacity: 3 x 70Gi = 210Gi
        |-- Account ECOMMERCE max_file: 90GB (= 30GB/node @ R3, ~43% of node capacity)
              |-- Stream ORDERS maxBytes: 10GiB -> 3 x 10GiB = 30GiB (~36% of ECOMMERCE quota)
```

| Layer | Managed K8s Dev Default (`nats-values.yaml`, `100 GB`) | Local KIND Override (`nats-local-values.yaml`) | Proportional Rule for Future Re-Sizing | Operational Rationale |
| --- | --- | --- | --- | --- |
| PVC size (`fileStore.pvc.size`) | `100Gi` per pod (`300Gi` cluster) | `2Gi` per pod (`"standard"` StorageClass) | Size from `infra_calc` (`avg JS B/s x retention + 30%` headroom) | Dedicated `ReadWriteOnce` SSD block disk (`gp3` on EKS, `premium-rwo` on GKE); never share RWX/NFS. |
| Server cap (`fileStore.maxSize`) | `70Gi` per pod | `1Gi` per pod | **`70%` of PVC size** (leaves `30%` safety cushion) | Prevents full-disk `ENOSPC` freezes during Raft snapshots, log compaction, and metadata growth. |
| Account `ECOMMERCE.max_file` | `90GB` (`30GB`/node @ R3) | `1536MB` (`512MB`/node @ R3) | Sum of active account `max_file` `<= 3 x fileStore.maxSize x 0.85` | Synadia guidance forbids unlimited accounts; bounds single-tenant blast radius while accounting for `R=3` 3x storage consumption. |
| Account `ECOMMERCE.max_memory` | `0` | `0` | `0` unless explicit RAM-only streams are required (must fit `<= 50%` of `GOMEMLIMIT`) | Forces durable streams onto PVC disk so workload bursts cannot consume Go heap. |
| Account `max_streams` / `max_consumers` | `10` / `50` | `10` / `50` | Keep `max_consumers x 10.4 MB <= 75%` of `GOMEMLIMIT` | Each consumer adds `~7.29 MB` raw (`~10.4 MB` provisioned) RAM; each stream uses `~2` FDs (`LimitNOFILE`). |

---

## 4. Stream, Consumer, Protocol & Lifecycle Guardrails

| Setting | Target Value | Proportional / Operational Rule | Rationale |
| --- | --- | --- | --- |
| Stream `retention` & `maxBytes` | `maxAge: 72h`, `maxBytes: 10GiB` (`100 GB` node) or `256MiB` (KIND starter), `discard: old`, `replicas: 3` | Keep `sum(stream maxBytes x replicas) <= account max_file` | Never use unbounded streams (`-1`/`0`). Relying on `maxMsgs` alone is unsafe against `1MB` `max_payload`; explicit `maxBytes` enforces a hard disk cap, and `maxMsgs` (when set) must fit `(avg msg/s x 72h)` (`~52M` msgs at `200/s x 72h`, or `-1` so `maxBytes` + `maxAge` govern). |
| Stream `duplicateWindow` | `2m` default (`03-stream.yaml` commented); shrink to `1s`-`30s` if unused/external dedup | Keep window no longer than real publisher retry window | JetStream stores `Nats-Msg-Id` tables in **server RAM** for the full window; large `2m` dedup tables + high msg/s can bloat leader heap even though message volume primarily affects disk. |
| Consumer lifecycle & `deliverPolicy` | Durable consumer (`durableName: order-processor`), `filterSubject` scoped | Prefer long-lived durable consumers; avoid short-lived consumer churn and unnecessary full-stream scans | Short-lived ephemeral consumers, `deliverPolicy: all` scans on large streams, and per-stream `FileStore` caching keep heap elevated on stream leaders long after clients stop. |
| Consumer `ackWait` & `maxDeliver` | `ackWait: 30s`, `maxDeliver: 5`, `maxAckPending: 1000` (default) | Size `maxAckPending` to worker concurrency; monitor at `80%` | Prevents poison messages from looping forever and enforces backpressure before unacked deliveries spike broker RAM. |
| `max_payload` / `max_pending` | `1MB` / `64MB` (NATS defaults) | Maintain `max_pending >= max_payload` (`>= 10x` peak payload) | Protects broker memory from slow consumers without fragmenting TCP route buffers (`docs.nats.io` discourages `max_payload > 8MB`). |
| Lame Duck Mode + `terminationGracePeriodSeconds` | `10s` grace + `30s` drain, `60s` termination grace | Always `terminationGracePeriodSeconds >= grace + duration + 20s` | Allows clients to drain cleanly to healthy peers during rolling upgrades (`PDB maxUnavailable: 1`). |
| Per-Stream Benchmark Guardrails (`infra_calc.html`) | `<= 7,000` msgs/s/stream writes, `<= 10,000` ACKs/s/stream, `<= 8 KiB` alert threshold for socket bloat | Shard high-rate subjects across multiple streams if single-stream fsync/ACK approaches ceiling | Avoids per-stream Raft fsync serialization bottlenecks. |

---

## 5. JetStream Memory Drivers & Leader Skew (Synadia Operational Review)

Per Synadia's JetStream memory analysis, RAM consumption is driven more by **architecture and leadership concentration** than by stored disk volume alone, and a single leader pod (Meta-Leader + Stream Leaders) can hold **several times more RAM** than follower pods:

1. **Cluster Meta-Leader & Stream Leader Concentration**: Size pod `limits.memory` and `GOMEMLIMIT` for the **worst-case leader node**, not the average follower. Balance or step down stream/meta leaders if one pod carries disproportionate state.
2. **In-Memory Deduplication Tables**: `duplicateWindow` defaults to `2m`. Lower it per stream (`1s`-`30s`) when publishers do not need a 2-minute dedup window or handle deduplication externally.
3. **FileStore Caching & Consumer Churn**: Long-lived durable consumers with scoped `filterSubject` (`04-consumer.yaml`) keep memory flat; frequent ephemeral consumer creation or `deliverPolicy: all` full-stream scans inflate FileStore heap caches.
4. **Diagnostic Triage**: When heap stays elevated even at low traffic, temporarily enable `config.profiling.enabled: true` (`port 65432`) via `kubectl port-forward` and capture Go `pprof` heap/goroutine profiles.

---

## References

- NATS Server Configuration & Protocol Limits: https://docs.nats.io/running-a-nats-service/configuration
- NATS JetStream Resource Management (`GOMEMLIMIT`, `max_file_store`): https://docs.nats.io/running-a-nats-service/configuration/resource_management
- NATS Lame Duck Mode: https://docs.nats.io/running-a-nats-service/nats_admin/lame_duck_mode
- Synadia Blog -- Understanding JetStream Memory Usage Patterns: https://www.synadia.com/blog/nats-jetstream-high-ram-usage
