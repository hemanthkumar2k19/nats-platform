# NATS Server Platform Standards

SRE and Platform Team design standards and pre-change validation rules for NATS broker pods, runtime limits, storage ratios, and graceful shutdown behavior ([nats-values.yaml](../../deploy/k8s/nats/dev-values/nats-values.yaml)). For runtime pod operations, see [Server Operations](../operations/server.md).

---

## 1. Naming, Manifests & Ownership

| Artifact / Identifier | Platform Standard | Value / Source |
| --- | --- | --- |
| **Broker Pods** | `Pod/nats-<ordinal>` (`nats-0`, `nats-1`, `nats-2`) | Owned by `StatefulSet/nats` in `namespace: nats` |
| **Containers in Broker Pod** | `nats` (`nats:2.15.3-alpine`), `reloader` (`natsio/nats-server-config-reloader:0.25.0`) | `promExporter.enabled: false` (Surveyor handles `/metrics`) |
| **Config & PID Paths** | `/etc/nats-config/nats.conf`, `/var/run/nats/nats.pid` | Mounted from `ConfigMap/nats-config` |
| **Data Mount & PVC** | `/data` <-> `PVC/nats-js-nats-<ordinal>` (`300Gi` RWO SSD; `2Gi` `"standard"` on KIND) | Separate PV quota from host OS disk |
| **Ports & Probes** | Client `4222`, Cluster Route `6222`, Internal Monitor `8222`, Profiling `65432` (disabled) | `config.monitor.enabled: true` (`nats-values.yaml`) |
| **Lifecycle & Safety** | `preStop` LDM (`10s` grace + `30s` drain), `terminationGracePeriodSeconds: 60`, `PDB maxUnavailable: 1` | `nats-values.yaml`, `serviceAccount.enabled: false` |
| **Helper Workloads** | `Deployment/nack` (`jetstream-controller:0.25.0`), `Deployment/nats-surveyor` (`nats-surveyor:0.9.13`) | `nack-values.yaml`, `nats-surveyor-values.yaml` |

---

## 2. Phase 1 Design Standards & Validations

Verify every resource ratio and lifecycle invariant below before modifying `nats-values.yaml`:

| Setting | Phase 1 Dev Baseline | Standard Rule / Formula | Rationale |
| --- | --- | --- | --- |
| **Worker Node Sizing** | `2 vCPU / 8 GB RAM` (`3` `m6i.large` nodes) | Reserve `~500m CPU / ~4 GB RAM` host headroom for OS, `kubelet`, `reloader`, and Linux Page Cache (`nack`/`surveyor` on separate nodes). | Prevents CPU/page-cache starvation (`m6i.xlarge` if heavy DaemonSets exceed headroom). |
| **NATS CPU (Req / Limit)** | `500m` / `1500m` | `25%` req / `75%` limit of node vCPU (`>= +30%` burst over `334 mCPU` need). | Avoids CFS throttling during `3x` bursts and Raft catchup. |
| **NATS RAM (Req / Limit)** | `1Gi` / `4Gi` | `12.5%` req / `50%` limit of node RAM (sized for leader skew + `72h` replays). | Covers `709 MB` steady heap + replay spikes while preserving Linux Page Cache. |
| **`GOMEMLIMIT`** | `"3200MiB"` | **`75% - 80%` of container `limits.memory`**. | Triggers Go GC inside cgroup before Linux `OOMKill` (`Exit 137`). |
| **Helper Sidecar / Pods** | `reloader`: `10m/32Mi` -> `50m/64Mi`; `nack` & `surveyor`: `50m/64Mi` -> `200m/128Mi` | Bounded requests and limits on every container. | Ensures `LimitRange` compliance and predictable node headroom. |
| **JetStream PVC** | `300Gi` dedicated RWO SSD (`gp3` / `premium-rwo`) | Separate from OS disk; **never use `ReadWriteMany` (NFS/EFS)**. | POSIX network filesystems break JetStream fsync latency and Raft safety. |
| **`fileStore.maxSize`** | `210Gi` / pod | **`<= 70%` of `fileStore.pvc.size`**. | Reserves `30%` disk headroom for Raft WAL, snapshots, and compaction. |
| **Lame Duck Shutdown** | `grace: 10s`, `duration: 30s`, `terminationGracePeriodSeconds: 60` | **`terminationGracePeriodSeconds >= grace + duration + 20s`**. | Guarantees clean in-pod client drain (`Restart` / `Replace`) before `SIGKILL`. |
| **Protocol Defaults** | `max_payload: 1MB`, `max_pending: 64MB`, `max_connections: 64K`, `write_deadline: 10s`, `ping_interval: 2m` | `max_pending >= 10x` peak payload; `LimitNOFILE=800000` on Prod workers. | Drops slow consumers before broker heap stalls and protects OS descriptors. |

- **Co-Location & Ceiling**: `500m`/`1Gi` (`nats` alone; `~610 mCPU` / `~1.16 Gi` if helpers co-locate); `300 GiB`/node `@ 72h` supports **`300` avg JS/s** (`2.5 KiB` avg / `5 KiB` max, `1,500` peak writes/s, `7.46 MB/s` peak write BW).

---

## 3. Guidelines & Guardrails

- **Live Reload vs Rolling Restart**: Changes under `config.merge` (accounts, quotas, SBAC ACLs) update `nats-config` and reload via `reloader` (`SIGHUP`) with zero pod restarts. Changes under `container.env`, `resources`, or `image` roll pods `2 -> 1 -> 0` sequentially.
- **No Plaintext Secrets in Values**: Keep passwords in `Secret/nats-auth-secret` injected via `container.env` and expanded unquoted (`<< $VAR >>`) in `nats.conf`. Rotating a Secret password requires a sequential `sts/nats` rollout restart.
- **Single-Broker Maintenance Safety**: Never bypass `PDB maxUnavailable: 1` or restart `>= 2` NATS pods simultaneously on a 3-node (`R=3`) cluster.
- **On-Demand Profiling Only**: Keep `config.profiling.enabled` disabled unless capturing short-lived `pprof` heap profiles.

---

## 4. Phase 1 Scope Boundary

- **Encryption & Pod Hardening**: Plaintext `nats://` and basic container defaults in Phase 1; non-root `securityContext`, `readOnlyRootFilesystem`, and TLS/mTLS mounts are deferred to Phase 2 ([Scope](../scope.md)).
- **Secretless Reload (`file:` / JWT)**: Switching from `container.env` passwords to `.creds` / decentralized JWT auth is deferred to Phase 2.
