# NATS Server Platform Standards

SRE and Platform Team design standards and pre-change validation rules for NATS broker pods, runtime limits, storage ratios, and graceful shutdown behavior ([nats-values.yaml](../../deploy/k8s/nats/dev-values/nats-values.yaml)). For runtime pod operations, see [Server Operations](../operations/server.md).

---

## 1. Container Images & Runtime Defaults

| Component / Setting | Platform Standard | Pinned Value |
| --- | --- | --- |
| **NATS Broker Image** | Explicitly pinned tag (no `latest`) | `nats:2.15.3-alpine` |
| **Config Reloader Image** | Enabled sidecar watching `/etc/nats-config/nats.conf` | `natsio/nats-server-config-reloader:0.25.0` |
| **PromExporter Sidecar** | Disabled (use centralized `nats-surveyor` pod) | `promExporter.enabled: false` |
| **HTTP Monitoring** | Internal only (`8222`), explicitly enabled for reloader & `/varz` | `config.monitor.enabled: true`, `port: 8222` |
| **Kubernetes Safety Objects** | Explicit `PDB` (`maxUnavailable: 1`) and no unneeded NATS `ServiceAccount` | `podDisruptionBudget.enabled: true`, `serviceAccount.enabled: false` |

---

## 2. Phase 1 Sizing & Stability Validations

Verify every resource ratio and lifecycle invariant below before modifying `nats-values.yaml`:

| Setting | Phase 1 Dev Baseline | Standard Rule / Formula | Validation / Why |
| --- | --- | --- | --- |
| **Worker Node Sizing** | `2 vCPU / 8 GB RAM` (`3` dedicated `m6i.large` nodes) | Leave `~500m CPU / ~4 GB RAM` free per node for OS, `kubelet`, `reloader`, and Linux Page Cache (`nack`/`surveyor` run on separate Shared EKS nodes). | Prevents CPU/page-cache starvation (`m6i.xlarge` `4 vCPU / 16 GB` if heavy EKS DaemonSets exceed headroom). |
| **NATS CPU (Req / Limit)** | `500m` / `1500m` | `25%` req / `75%` limit of node vCPU (`>= +30%` burst over `334 mCPU` need). | Avoids CFS throttling during `3x` bursts and Raft catchup. |
| **NATS RAM (Req / Limit)** | `1Gi` / `4Gi` | `12.5%` req / `50%` limit of node RAM (sized for leader skew + `72h` replays). | Covers `709 MB` steady heap + replay spikes while leaving `~3-4 GB` host RAM for OS Page Cache. |
| **`GOMEMLIMIT`** | `"3200MiB"` | **`75% - 80%` of container `limits.memory`**. | Triggers Go GC inside container cgroup before Linux `OOMKill` (`Exit 137`). |
| **Helper Sidecar / Pods** | `reloader`: `10m/32Mi` -> `50m/64Mi`; `nack` & `surveyor`: `50m/64Mi` -> `200m/128Mi` | Bounded requests and limits on every container. | Ensures `LimitRange` compliance and predictable node headroom. |
| **JetStream PVC** | `300Gi` dedicated RWO SSD (`gp3` / `premium-rwo`) | Separate from node OS disk; **never use `ReadWriteMany` (NFS/EFS)**. | POSIX network filesystems break JetStream fsync latency and Raft safety. |
| **`fileStore.maxSize`** | `210Gi` / pod | **`<= 70%` of `fileStore.pvc.size`**. | Reserves `30%` disk headroom for Raft WAL, snapshots, and compaction (`ENOSPC` protection). |
| **Lame Duck Shutdown** | `lameDuckGracePeriod: 10s`, `lameDuckDuration: 30s`, `terminationGracePeriodSeconds: 60` | **`terminationGracePeriodSeconds >= grace + duration + 20s`**. | Guarantees clean client drain before `SIGKILL` during rolling upgrades or node drain. |
| **Protocol Defaults** | `max_payload: 1MB`, `max_pending: 64MB`, `max_connections: 64K`, `write_deadline: 10s`, `ping_interval: 2m` | Keep `max_pending >= 10x` peak payload; cap `max_connections`/`max_subscriptions` in shared Prod; set worker `LimitNOFILE=800000` for high-FD Prod nodes. | Drops slow consumers before broker heap stalls and protects OS file descriptors. |

- **Single-Node Co-location Check (`nats` + `reloader` [+ `nack` + `surveyor` if co-located])**: `500m`/`1Gi` (`nats` alone) or `~610 mCPU` / `~1.16 Gi` requests with all helpers (`~1.95 vCPU` / `~4.31 Gi` max limits, leaving `~3.7 GB` + OS headroom on `2 vCPU / 8 GB` nodes).
- **`300 GiB`/Node `@ 72h` Throughput Ceiling**: Supports **`300` avg JS/s** (`2.5 KiB` avg / `5 KiB` max, `1,500` peak writes/s, `7.46 MB/s` peak write BW); free host RAM serves reads via Linux OS Page Cache.

---

## 3. Guidelines & Guardrails

- **Live Reload vs Rolling Restart Rule**: Changes under `config.merge` (accounts, quotas, SBAC ACLs) update `nats-config` ConfigMap and reload via `reloader` (`SIGHUP`) with zero pod restarts. Changes under `container.env`, `resources`, or `image` update the StatefulSet Pod spec and roll pods `2 -> 1 -> 0` sequentially.
- **No Plaintext Secrets in Values/ConfigMaps**: Keep passwords in Kubernetes Secrets (`nats-auth-secret`) referenced via `container.env` (`secretKeyRef`) and expanded with unquoted `<< $VAR >>` in `nats.conf`. Because container env vars are cached at boot, rotating a Secret password requires a sequential `sts/nats` restart.
- **Single-Broker Maintenance Safety**: Never bypass `PDB maxUnavailable: 1` or restart `>= 2` NATS pods simultaneously on a 3-node (`R=3`) cluster.
- **Debug Profiling On-Demand Only**: Keep `config.profiling.enabled` commented/disabled (`65432`) unless capturing short-lived `pprof` heap profiles during leader-memory triage.

---

## 4. Phase 1 Scope Boundary (Parked for Later)

- **Pod `securityContext` Hardening & TLS Cert Mounts**: Basic container defaults in Phase 1 Dev; explicit non-root `securityContext`, `readOnlyRootFilesystem`, and `/etc/nats-certs` mTLS volumes added in Stage/Prod.
- **Secretless Config Reload (`file:` / JWT)**: Switching from `container.env` passwords to `.creds` / decentralized JWT auth is deferred to Prod hardening.
