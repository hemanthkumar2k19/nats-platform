# NATS Server Platform Standards

SRE design standards and pre-change validation rules for NATS broker pods, compute/storage ratios, and graceful shutdown behavior ([nats-values.yaml](../../deploy/k8s/nats/dev-values/nats-values.yaml)). For runtime pod operations, see [Server Operations](../operations/server.md).

---

## 1. Server Standards, Sizing & Manifests

| Area / Artifact | Phase 1 Baseline & Manifest Setting | Standard Rule / Rationale | Source |
| --- | --- | --- | --- |
| Broker & Helper Workloads | StatefulSet/nats -> Pod/nats-0..2 (nats:2.15.3-alpine + reloader:0.25.0); Deployment/nack; Deployment/nats-surveyor | `promExporter.enabled: false` (Surveyor handles `/metrics`); `serviceAccount.enabled: false` | nats-values.yaml, helper values |
| Worker Node Sizing | 2 vCPU / 8 GB RAM (3 m6i.large nodes) | Reserve ~500m CPU / ~4 GB RAM host headroom for OS, kubelet, reloader, and Page Cache | Infrastructure sizing |
| NATS CPU & RAM Limits | CPU 500m req / 1500m limit; RAM 1Gi req / 4Gi limit | 25%/75% vCPU (>= +30% burst headroom); 12.5%/50% RAM covers 709 MB steady heap + 72h replay spikes | nats-values.yaml |
| Go Memory Soft Limit | `GOMEMLIMIT: "3200MiB"` | Set to 75% - 80% of container `limits.memory` so Go GC runs before Linux OOMKill (Exit 137) | nats-values.yaml |
| Sidecar & Helper Resources | reloader 10m/32Mi -> 50m/64Mi; nack & surveyor 50m/64Mi -> 200m/128Mi | Bounded requests and limits ensure LimitRange compliance and predictable headroom | nats/nack/surveyor values |
| Storage & `fileStore.maxSize` | /data <-> PVC/nats-js-nats-<ordinal> (300Gi RWO SSD; 2Gi KIND); `maxSize: 210Gi` | <= 70% of PVC reserves 30% for Raft WAL, snapshots, compaction; never use ReadWriteMany (NFS/EFS) | nats-values.yaml |
| Lame Duck Shutdown & PDB | `preStop` LDM (10s grace + 30s drain), `terminationGracePeriodSeconds: 60`, PDB maxUnavailable 1 | `terminationGracePeriodSeconds` >= grace + duration + 20s guarantees clean drain before SIGKILL | nats-values.yaml |
| Ports, Paths & Protocol | Client 4222, Route 6222, Monitor 8222 (`config.monitor.enabled: true`), pprof 65432 off; /etc/nats-config/nats.conf, /var/run/nats/nats.pid | `max_payload: 1MB`, `max_pending: 64MB`, `max_connections: 64K`, `write_deadline: 10s`, `ping_interval: 2m`, LimitNOFILE 800000 | nats-values.yaml, ConfigMap/nats-config |

- **Capacity Ceiling:** 500m/1Gi (nats alone; ~610 mCPU / ~1.16 Gi if helpers co-locate); 300 GiB/node @ 72h supports 300 avg JS/s (2.5 KiB avg / 5 KiB max, 1,500 peak writes/s, 7.46 MB/s peak write BW).

---

## 2. SRE Guidelines & Maintenance Guardrails

- **Live Reload vs Rolling Restart:** Changes under `config.merge` (accounts, quotas, SBAC ACLs) reload via reloader (SIGHUP) with zero pod restarts. Changes under `container.env`, `resources`, or `image` roll pods 2 -> 1 -> 0 sequentially.
- **Secret Injection Rule:** Keep passwords in Secret/nats-auth-secret via `container.env` expanded unquoted (`<< $VAR >>`) in nats.conf; rotating a Secret password requires a sequential StatefulSet rollout restart.
- **Maintenance & Profiling Safety:** Never bypass PDB `maxUnavailable: 1` or restart 2+ brokers simultaneously on a 3-node (R=3) cluster; keep `config.profiling.enabled` off unless capturing short-lived `pprof` profiles.

---

## 3. Phase 1 Scope Boundary

- **Encryption & Pod Hardening:** Plaintext `nats://` and basic container defaults in Phase 1; non-root `securityContext`, `readOnlyRootFilesystem`, and TLS/mTLS mounts are deferred to Phase 2 ([Scope](../scope.md)).
- **Secretless Reload:** Switching from `container.env` passwords to `.creds` / decentralized JWT auth is deferred to Phase 2.
