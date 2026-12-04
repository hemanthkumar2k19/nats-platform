# NATS Enterprise Guidelines, Sizing & Limits

Single compact reference for Platform Teams deploying and operating a **3-node NATS JetStream (`R=3`)** cluster on Kubernetes, synthesizing empirical benchmarks ([infra_calc.html](../infra_calc.html)), official NATS docs (`docs.nats.io`), and Synadia production guidance (`docs.synadia.com`).

Current baseline targets **dedicated `4 vCPU / 16 GB RAM` Dev worker nodes** with a **separate `200Gi` PV quota** (`nats-values.yaml`), while lightweight laptop testing uses [nats-local-values.yaml](../deploy/local/nats-local-values.yaml). For future capacity changes, apply the **Proportional Rule** columns.

---

## 1. Topology, Placement & Standard Practices

- **Placement & Headroom**: `1` NATS pod per worker node via hard `podAntiAffinity` (`1000m`/`4Gi` req -> `3000m`/`12Gi` limit). Lightweight helpers (`nack`, `nats-surveyor`, optional future `otel-collector`) have **no pod affinity** and float into the remaining `~1 vCPU / ~4 GB` node headroom.
- **Storage Isolation**: `200Gi` JetStream PVCs (`600Gi` total) come from a dedicated PV quota (`gp3` on EKS, `premium-rwo` on GKE -- see [notes.md](notes.md)), separate from each node's `100GiB` OS/kubelet/image disk. Never use `ReadWriteMany` (NFS/EFS) for JetStream `fileStore`.
- **`infra_calc.html` `72h` Capacity Envelope** (`2,144 B` avg msg = `2,048 B` payload + `64 B` header + `32 B` framing, `+30%` headroom):
  - **Light Dev (`50` avg JS/s, `150` pk)**: `98 mCPU`, `247 MB` RAM, **`39.7 GB` (`37.0 GiB`) disk/node** (`119.0 GB` cluster).
  - **Standard Dev (`240` avg JS/s, `1,200` pk, `10` streams, `50` consumers)**: `420 mCPU`, `709 MB` RAM, **`190.5 GB` (`177.5 GiB`) disk/node** (`571.6 GB` cluster).
  - **Max `200 GiB`/node ceiling @ `72h`**: **`~270` avg JS/s** (`~1,350` pk), `<= 5.4 MB/s` write BW (well within `gp3` `3,000` IOPS / `125 MB/s`); free host RAM serves reads via **OS Page Cache**.

| Area | Standard Practice | Dev Baseline -> Prod Evolution |
| --- | --- | --- |
| **Clustering** | Use `StatefulSet` (never `Deployment`) with odd size (`3` or `5`) and `podAntiAffinity`. | Already active (`replicas: 3`, hard anti-affinity). |
| **Tenancy** | Isolate `$SYS` (admin telemetry) and app Accounts with explicit publish/subscribe ACLs; never grant `>` globally. | Active (`$SYS` + `DEFAULT` 3-tier SBAC); add per-team accounts/ACLs as onboarded. |
| **GitOps CRDs** | Enforce `replicas: 3` on durable streams and manage Streams/Consumers declaratively via NACK (`--control-loop`). | Active (`defaults/01-account.yaml`, `03-stream.yaml`, `04-consumer.yaml`). |
| **Subjects & Payloads** | Keep messages small (`<= 1MB` default; use Object Store or S3 claim-check for large blobs) and subjects bounded (`~313 B`/subj RAM). | Active (`max_payload: 1MB`); avoid unbounded UUIDs in subjects. |
| **Security Path** | Never store plaintext passwords in Git/ConfigMaps (`container.env` Secrets + `Account` Secret). | Now: Secrets + `ClusterIP` -> Stage: TLS/mTLS (`tlsCA`) -> Prod: `nsc` Operator/JWT. |

---

## 2. Enforced Limits, Sizing Math & Proportional Rules

### 2.1 Compute, Memory & `GOMEMLIMIT`

Reserve `~1 vCPU` and `~4 GB` per `4 vCPU / 16 GB` node for OS, `kubelet`, DaemonSets, `reloader`, `nack`, and `nats-surveyor`:

| Component / Setting | Managed K8s Dev (`nats-values.yaml`) | KIND Override (`nats-local-values.yaml`) | Proportional Rule (Future Re-Sizing) | Rationale |
| --- | --- | --- | --- | --- |
| `nats` CPU req / limit | `1000m` / `3000m` | `100m` / `500m` | `25%` node vCPU req / `75%` node vCPU limit (`>= +30%` over steady demand) | Prevents CFS throttling during Raft catchup, TLS, and reconnect bursts while protecting node OS/system pods. |
| `nats` Memory req / limit | `4Gi` / `12Gi` | `256Mi` / `512Mi` | `25%` node RAM req / `75%` node RAM limit (size for worst-case leader) | Covers `infra_calc` (`128 MB` base + `~7.29 MB`/consumer + `~313 B`/subj), Meta/Stream leader skew, and cgroup v2 page cache. |
| `GOMEMLIMIT` | `"9600MiB"` (`~78%` of `12Gi`) | `"400MiB"` (`~78%` of `512Mi`) | **`75% - 80%` of container `limits.memory`** | Forces Go GC inside the container cgroup before Linux `OOMKill` (`Exit 137`); caps auto-sized JS memory store. |
| `reloader` sidecar | `10m`/`50m` CPU, `32Mi`/`64Mi` RAM | Inherited | Fixed small footprint | Idle file watcher (`SIGHUP` on `nats.conf` change); needed for `LimitRange` compliance. |
| `nack` controller | `50m`/`200m` CPU, `64Mi`/`128Mi` RAM | Inherited | Fixed (`100m`/`256Mi` if `> 200` CRDs) | No pod affinity; floats into node headroom (`--namespace=nats`). |
| `nats-surveyor` | `50m`/`200m` CPU, `64Mi`/`128Mi` RAM | Inherited | Fixed (`256Mi` if hundreds of accounts) | No pod affinity; polls `$SYS` (`expectedServers=3`) on scrape. |

- **Worst-Case Single-Node Co-location (`nats` + `reloader` + `nack` + `surveyor` [+ future `otel-collector` `100m/250m`, `128Mi/256Mi`])**:
  - **Requests**: `~1.11 - 1.21 vCPU`, `~4.15 - 4.28 Gi` (schedules cleanly inside node `Allocatable`).
  - **Limits**: `~3.45 - 3.70 vCPU`, `~12.31 - 12.56 Gi` (leaves `~3.4 - 3.7 GB` + OS CPU headroom).

### 2.2 JetStream Storage & Account Quotas (`R=3` 3x Accounting)

```text
Per-Node Block PVC (separate PV quota): 200Gi
  |-- fileStore.maxSize: 140Gi (70% of PVC; 30% cushion for Raft WAL, snapshots, compaction)
  |-- 3-Node Cluster Capacity: 3 x 140Gi = 420Gi
        |-- Account DEFAULT max_file: 180GB (= 60GB/node @ R3, ~40% of node capacity)
              |-- Default DEFAULT_STREAM (maxBytes: 256MiB portable; up to 20GiB -> 60GiB @ R3 in Dev)
```

| Limit / Setting | Managed K8s Dev | KIND Override | Proportional Rule | Rationale |
| --- | --- | --- | --- | --- |
| `fileStore.pvc.size` | `200Gi` / pod (`600Gi` total) | `2Gi` (`"standard"`) | `avg JS B/s x retention + 30%` (`infra_calc`) | Dedicated RWO SSD block disk; separate from node OS disk. |
| `fileStore.maxSize` | `140Gi` / pod | `1Gi` / pod | **`70%` of PVC size** | Leaves 30% cushion; hitting 100% triggers `ENOSPC` and halts JetStream writes. |
| Account `max_file` (`DEFAULT`) | `180GB` (`60GB`/node @ R3) | `1536MB` | `sum(accounts) <= 3 x maxSize x 0.85` | **Never leave accounts unlimited**; caps single-tenant blast radius across `R=3`. |
| Account `max_memory` (`DEFAULT`) | `0` | `0` | `0` unless RAM streams needed (`<= 50% GOMEMLIMIT`) | Forces durable streams onto disk rather than Go heap. |
| Account `max_streams` / `max_consumers` | `10` / `50` | `10` / `50` | Keep `max_consumers x 10.4 MB <= 75% GOMEMLIMIT` | Bounds Raft metadata RAM and open FDs (`~2` FDs per stream). |

### 2.3 Stream, Consumer & Protocol Guardrails

| Setting | Baseline / Default | Rule & Why |
| --- | --- | --- |
| Stream retention & `maxBytes` | `maxAge: 72h`, `maxBytes: 256MiB` (`03-stream.yaml` portable sample; raise e.g. `10GiB` in Dev), `discard: old`, `replicas: 3` | **Never deploy unbounded streams** (`-1`/`0`). `maxMsgs` alone is unsafe against `1MB` `max_payload` (`10k x 1MB = 10GB`); explicit `maxBytes` enforces a hard cap, and `maxMsgs` must fit `avg/s x 72h` (or `-1`). |
| Stream `duplicateWindow` | `2m` server default (`1s`-`30s` if unused/external) | Dedup tables live in **leader RAM** for the full window; shrink window to minimize leader heap bloat. |
| Consumer lifecycle & flow | Durable (`default-consumer`), `ackWait: 30s`, `maxDeliver: 5`, `maxAckPending: 1000` | Avoid short-lived consumer churn and unneeded `deliverPolicy: all` scans; `maxDeliver` stops poison-pill loops; `maxAckPending` applies backpressure. |
| Broker protocol limits | `max_payload: 1MB`, `max_pending: 64MB`, `max_connections: 64K`, `max_subscriptions: 0`, `write_deadline: 10s`, `ping_interval: 2m` | Keep `max_pending >= max_payload` (`>= 10x` peak payload) to drop slow consumers; cap `max_connections`/`max_subscriptions` per account in shared prod clusters; set worker `LimitNOFILE=800000` for high-FD prod nodes. |
| `infra_calc` per-stream ceilings | `<= 7,000` msgs/s/stream write, `<= 10,000` ACKs/s/stream, `<= 8 KiB` socket bloat warn | Shard subjects across multiple streams before hitting per-stream Raft fsync serialization limits. |

---

## 3. Operations, Leader Memory Skew & Security

- **Graceful Upgrades & Scaling**: Keep `lameDuckGracePeriod (10s) + lameDuckDuration (30s) + 20s <= terminationGracePeriodSeconds (60s)` with `PodDisruptionBudget maxUnavailable: 1`. Add worker nodes before scaling `replicas`, and note PVC expansion on an existing StatefulSet requires patching PVCs and recreating the StatefulSet with `--cascade=orphan`.
- **JetStream Leader Memory Skew (Synadia)**: Meta-Leader and Stream Leaders can consume **several times more RAM** than followers due to `2m` dedup tables, `FileStore` read caches, and full-stream scans (`deliverPolicy: all`). Size `limits.memory` / `GOMEMLIMIT` for the **worst-case leader**, prefer durable scoped consumers, and use `config.profiling.enabled: true` (`port 65432` via `kubectl port-forward`) for `pprof` heap triage.
- **Observability & Alerts**: Scrape `nats-surveyor` (`ClusterIP :7777/metrics`, optional OTel Collector OTLP handoff); keep `8222` internal. Alert on: `fileStore > 75-80%`, `GOMEMLIMIT > 80%`, slow-consumer disconnects, missing Raft meta-leader / offline replicas (`< 3`), `num_ack_pending > 80%`, stalled `last_ack`, and `$JS.EVENT.ADVISORY.CONSUMER.MAX_DELIVERIES.*`.
- **Backup & Hardening**: Keep NACK CRDs in Git, schedule `nats stream backup`/`restore` to S3/GCS, and enable `preventDelete: true` / `preventUpdate: true` on Prod `Stream` CRDs. Phased path: Dev (Secret env + `ClusterIP` + limits) -> Stage (`TLS/mTLS` + `ServiceMonitor`/OTel) -> Prod (`nsc` Operator/JWT + ESO/cert-manager).

---

## References

- NATS Server Configuration & Limits: https://docs.nats.io/running-a-nats-service/configuration
- NATS JetStream Resource Management (`GOMEMLIMIT`, `max_file_store`): https://docs.nats.io/running-a-nats-service/configuration/resource_management
- NATS Lame Duck Mode: https://docs.nats.io/running-a-nats-service/nats_admin/lame_duck_mode
- Synadia Production Readiness & Account/Stream Sizing: https://docs.synadia.com
- Synadia Blog -- Understanding JetStream Memory Usage Patterns: https://www.synadia.com/blog/nats-jetstream-high-ram-usage
- Go Runtime `GOMEMLIMIT`: https://pkg.go.dev/runtime
- Empirical Benchmark Model: [infra_calc.html](../infra_calc.html)
