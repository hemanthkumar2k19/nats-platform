# NATS Enterprise Deployment & Operations Guidelines

Compact reference for Platform Teams deploying and operating NATS + JetStream on Kubernetes, synthesized from official NATS (`docs.nats.io`) and Synadia (`docs.synadia.com`) guidance.

Current repo scope starts with a **Dev baseline** (3-node JetStream, static `nats.conf` user/password auth, NACK CRDs) and scales toward **Production** (TLS/mTLS -> Decentralized Operator/JWT Auth -> automated observability and DR). Items marked **[Start in Dev]** should be enforced from day one so applications do not build unsafe assumptions before reaching production.

---

## 1. Standard Practices

| Area | Standard Practice | Action Now (Dev) vs Later (Prod) |
|---|---|---|
| **Topology** | Run NATS in a `StatefulSet` (never `Deployment`) with an **odd** cluster size (`3` or `5` pods) so JetStream Raft maintains clear quorum. | **[Start in Dev]** Keep `replicas: 3` and hard `podAntiAffinity` (1 NATS pod per worker node). |
| **Storage** | Use dedicated fast `ReadWriteOnce` SSD/NVMe block storage for JetStream `fileStore`. Never use `ReadWriteMany` (NFS/EFS) for Raft WAL/stores. | **[Start in Dev]** Override `storageClassName` (`gp3` on EKS, `premium-rwo` on GKE -- see [docs/notes.md](notes.md)). |
| **Account Isolation** | Isolate workloads into separate NATS Accounts (plus `$SYS` for cluster telemetry). Never share one app account across unrelated teams or grant wildcard `>` globally. | **[Start in Dev]** Separate `$SYS` and app accounts (`ECOMMERCE`) with explicit publish/subscribe ACLs. |
| **JetStream Defaults** | Enable explicit stream replication (`replicas: 3`) for durable data (`R=1` is single-node only). Manage Streams/Consumers declaratively via **NACK CRDs**, not ad-hoc CLI changes. | **[Start in Dev]** Enforce `replicas: 3` and NACK `--control-loop` GitOps flow. |
| **Subject & Payload Design** | Keep messages small (< 1 MiB default) and subjects bounded/hierarchical (`domain.entity.action`). Use Object Store or claim-check (S3/blob URL) for large blobs. | **[Start in Dev]** Keep default `max_payload: 1MB`; avoid unbounded dynamic tokens (like UUIDs) in subjects if millions of unique subjects are indexed. |
| **Security Progression** | Never keep plaintext passwords in Git/ConfigMaps. Progress cleanly: K8s Secret env injection (Dev) -> TLS/mTLS (Shared/Stage) -> Decentralized Operator/JWT (`nsc`) for multi-tenant self-service (Prod). | **[Start in Dev]** Use `container.env` Secret injection now; enable `config.nats.tls`, `config.cluster.tls`, and `tlsCA` before Prod. |

---

## 2. Limits to Enforce & Recommendations

### 2.1 Server, Connection & Memory Guardrails (`nats.conf` / Container)

| Limit / Setting | Default | Recommendation & Why |
|---|---|---|
| `GOMEMLIMIT` + Pod Memory Limits | Unset | **[Start in Dev]** Set container `resources.requests/limits` and set `GOMEMLIMIT` to ~80-90% of container memory limit so Go GC reclaims memory before Kubernetes triggers an `OOMKill` (unconfigured JetStream memory store caps at 75% RAM or `GOMEMLIMIT`). |
| `max_payload` | `1MB` | Keep at `1MB` (hard max `64MB`, maintainers advise `<= 8MB`) to avoid TCP/route buffer bloat and memory fragmentation. Must be `<= max_pending`. |
| `max_pending` | `64MB` | Keep at least `>= max_payload` (recommended `>= 10x` peak message size). Protects the broker from slow consumers: clients exceeding this buffer are disconnected as slow consumers. |
| `max_connections` | `64K` (global) | Set explicit per-account/server connection limits in multi-tenant clusters so one leaking service cannot exhaust server file descriptors. |
| `max_subscriptions` | `0` (unlimited) | Cap per-connection/account subscriptions in shared clusters to stop subscription leaks from exhausting routing/trie memory. |
| `max_control_line` | `4KB` | Keep `4KB` default to limit oversized `SUB`/protocol lines. |
| `write_deadline` / `ping_interval` | `10s` / `2m` | Enforce cluster/route `write_deadline` (e.g. `2s`-`10s`) and keepalive `ping_interval` so stalled network peers are detected and dropped quickly. |
| Open File Descriptors (`LimitNOFILE`) | Node OS default | In production, ensure worker nodes/runtime allow high FD limits (official guidance recommends `800000` for high-connection/stream nodes; JetStream uses ~2 FDs per stream plus sockets). |

### 2.2 JetStream Server & Account Quotas

| Limit / Setting | Guidance & Why |
|---|---|
| `max_memory_store` & `max_file_store` | Explicitly set `maxSize` (`fileStore` / `memoryStore`) below PVC size (leave ~20-25% headroom for Raft WAL, snapshots, and metadata). On containers, unconfigured `fileStore` defaults to 75% of the mounted volume. Wait-free disk exhaustion stops Raft writes (`ENOSPC`). |
| **Account JetStream Quotas** | **Never leave accounts unlimited in shared/prod clusters.** Enforce per-account `max_storage`, `max_memory`, `max_streams`, and `max_consumers` (in `nats.conf` or Account JWT) so one runaway tenant cannot fill cluster disk and break other accounts. |
| **R3 Storage Multiplier** | Every `replicas: 3` stream consumes **3x** its `max_bytes` across cluster disks (`3 x stream_size` against total/account storage reservations). Plan PVC size and account storage quotas accordingly. |

### 2.3 Stream & Consumer Guardrails (App / NACK CRD Enforced)

| Limit / Setting | Recommendation & Why |
|---|---|
| Stream Retention (`max_bytes`, `max_age`, `max_msgs`) | **[Start in Dev]** **Never deploy unbounded streams** (`max_bytes: -1`, `max_msgs: -1`, `max_age: 0`). Always set at least `max_bytes` and/or `max_age` with `discard: old` (or `new` when backpressuring publishers is desired) so disk cannot fill indefinitely. |
| `replicas` | `3` for durable production streams (`1` only for ephemeral/disposable dev data). |
| `duplicate_window` | Default `2m`; keep tight (`2m` or less unless required) because deduplication tracking uses server RAM proportional to message rate inside the window. |
| Consumer `max_ack_pending` | Set explicitly (e.g. `1000` or sized to worker concurrency). Acts as pull/push backpressure and prevents unacked delivery memory buildup. |
| Consumer `ack_wait` & `max_deliver` | **[Start in Dev]** Always set `max_deliver` (e.g. `5`-`10`) and realistic `ack_wait` (or use `InProgress` heartbeats for long jobs) so poison messages do not retry infinitely; route max-delivery advisories to DLQ/alerts. |

---

## 3. Operational Best Practices

### 3.1 Safe Upgrades, Scaling & Node Maintenance
- **Lame Duck Mode (LDM) + `terminationGracePeriodSeconds`**: Keep `lameDuckGracePeriod + lameDuckDuration + 20s <= terminationGracePeriodSeconds` (current baseline: `10s + 30s + 20s = 60s`) so clients drain and reconnect to healthy peers before SIGKILL.
- **PodDisruptionBudget (PDB)**: Keep `maxUnavailable: 1` (chart default when enabled) on a 3-node cluster so Cluster Autoscaler or K8s node upgrades never evict two brokers simultaneously and break Raft quorum.
- **Headroom & Scaling Rules**: Overprovision CPU by **20-30%** over steady-state to absorb Raft catchup and TLS reconnect spikes if one node fails. Scale out **worker nodes before scaling** `config.cluster.replicas` (because of hard `podAntiAffinity`), and remember changing PVC sizes on an existing `StatefulSet` requires patching PVCs and recreating the StatefulSet with `--cascade=orphan`.

### 3.2 Observability & Alerting
- **Split Always-On vs Deep Diagnostics**:
  - `monitor` (`8222`) + `prometheus-nats-exporter` (enable `promExporter` before Prod): scrape `/varz`, `/jsz`, `/connz`, `/routez` continuously for dashboards and alerts.
  - `profiling` (`65432`): keep `enabled: false` normally; turn on temporarily via `kubectl port-forward` for heap/CPU/goroutine forensics.
- **Must-Have Production Alerts**:
  1. Disk usage (`fileStore` > 75-80% of PVC or `maxSize`) -- **critical** before `ENOSPC` halts JetStream.
  2. Memory usage vs `GOMEMLIMIT` / container limit (> 80%) and slow-consumer disconnects.
  3. JetStream Raft health: missing meta-leader, stream/consumer replicas offline (`< 3`), or quorum loss.
  4. Consumer lag / `num_ack_pending` approaching `max_ack_pending` (> 80%), stalled `last_ack`, and `$JS.EVENT.ADVISORY.CONSUMER.MAX_DELIVERIES.*`.

### 3.3 Backup, Recovery & Security Hardening Roadmap
- **GitOps + Snapshots**: Keep NACK CRDs (`Account`, `Stream`, `Consumer`) in Git for config recovery, and run scheduled `nats stream backup` / `nats stream restore` jobs to object storage (S3/GCS) for data recovery (Raft protects against node loss, not accidental `stream purge` or delete).
- **Preventive Controls**: Enable `preventDelete: true` / `preventUpdate: true` on critical NACK `Stream` CRDs in Prod so accidental CR deletion does not wipe production streams.
- **Phased Hardening from Current Dev Baseline**:
  1. **Now (Dev)**: `nats.conf` user/password via `container.env` Secrets + scoped ACLs + bounded CRDs (`maxAge`, `maxMsgs`, `maxDeliver`, `replicas: 3`).
  2. **Next (Shared / Staging)**: Enable `config.nats.tls` + `config.cluster.tls` + `tlsCA` (`verify: true` mTLS), enable `promExporter`, set `GOMEMLIMIT` + `resources`, and switch Service from `NodePort` to `ClusterIP`/internal LB.
  3. **Production / Multi-Tenant**: Adopt Operator/JWT decentralized auth (`nsc` + `config.resolver` full sync + per-account JetStream limits) and external secret/PKI automation (`cert-manager`, External Secrets Operator).

---

## Official References

- NATS Server Configuration & Limits: https://docs.nats.io/running-a-nats-service/configuration
- NATS Production & Sizing / Lame Duck Mode: https://docs.nats.io/running-a-nats-service/nats_admin/lame_duck_mode
- NATS Securing NATS (TLS & Decentralized Auth): https://docs.nats.io/running-a-nats-service/configuration/securing_nats/tls
- NATS JetStream Concepts & Operations: https://docs.nats.io/nats-concepts/jetstream
- Synadia Platform & JetStream Best Practices: https://docs.synadia.com
