# NATS Server Platform Standards

SRE design standards and pre-change validation rules for NATS broker pods, compute/storage ratios, and graceful shutdown behavior ([nats-values.yaml](../../deploy/k8s/nats/dev-values/nats-values.yaml)). Runtime pod procedures live in [Server Operations](../operations/server.md).

---

## 1. Server Standards, Sizing & Manifests

| Area / Rule | Target File / Artifact | Target Field / Setting | Standard & Rationale |
| --- | --- | --- | --- |
| Broker & Helper Workloads | nats-values.yaml, helper values | StatefulSet/nats (nats:2.15.3-alpine + reloader:0.25.0), `promExporter.enabled: false`, `serviceAccount.enabled: false` | Surveyor handles `/metrics`; keeps broker pods strictly at 2 containers |
| Worker Node Sizing | Cluster Infrastructure | 2 vCPU / 8 GB RAM (3 m6i.large nodes) | Reserves ~500m CPU and ~4 GB RAM host headroom for OS, kubelet, reloader, and Page Cache |
| NATS CPU & RAM Limits | deploy/k8s/nats/dev-values/nats-values.yaml | `container.merge.resources`: CPU 500m req / 1500m limit; RAM 1Gi req / 4Gi limit | 25%/75% vCPU (>= +30% burst headroom); 12.5%/50% RAM covers 709 MB steady heap + 72h replay spikes |
| Go Memory Soft Limit | deploy/k8s/nats/dev-values/nats-values.yaml | `container.env.GOMEMLIMIT: "3200MiB"` | Set to 75%-80% of container memory limit as a Go runtime soft target; verify total container memory and page cache against the cgroup limit to avoid Linux OOMKill (Exit 137) |
| Sidecar & Helper Resources | nats-values.yaml, nack-values.yaml, nats-surveyor-values.yaml | reloader 10m/32Mi req -> 50m/64Mi limit; nack & surveyor 50m/64Mi req -> 200m/128Mi limit | Bounded requests and limits ensure LimitRange compliance and predictable headroom |
| Storage & Max File Size | deploy/k8s/nats/dev-values/nats-values.yaml | `config.jetstream.fileStore`: PVC 300Gi RWO SSD (2Gi KIND), `maxSize: 210Gi` | `maxSize` <= 70% of PVC reserves 30% for Raft WAL, snapshots, and compaction; never use ReadWriteMany (NFS/EFS) |
| Lame Duck Shutdown & PDB | deploy/k8s/nats/dev-values/nats-values.yaml | `lameDuckGracePeriod: 10s`, `lameDuckDuration: 30s`, `terminationGracePeriodSeconds: 60`, PDB `maxUnavailable: 1` | `terminationGracePeriodSeconds` >= grace + duration + 20s allows time for graceful drain before SIGKILL |
| Ports, Paths & Protocol | ConfigMap/nats-config, nats-values.yaml | Client 4222, Route 6222, Monitor 8222, `max_payload: 1MB`, `max_pending: 64MB`, `max_connections: 64K`, `write_deadline: 10s`, `ping_interval: 2m` (NATS server defaults; not explicit in current values) | Verify effective limits; configure `LimitNOFILE=800000` on Prod workers; `max_pending` drops slow consumers before broker heap stalls |

- **Capacity Ceiling:** Broker requests are 500m/1Gi (~610m/~1.16Gi if helpers co-locate). With 300Gi PVCs, the 178Gi allocation ceiling supports at most ~277 sustained messages/sec at 72h across all allocations, or ~190 for tenant traffic after the existing DEFAULT quota reservation, at the 2.5KiB + 96B modeled message size. The 300 msgs/s tenant target needs expanded storage (450Gi proposal including DEFAULT) and validated workload performance. See [Capacity Estimation](../resources.md#13-storage-admission-budget).

---

## 2. SRE Design & Maintenance Guardrails

- **Live Reload vs Rolling Restart:** Changes under `config.merge` (accounts, quotas, SBAC ACLs) update ConfigMap/nats-config and reload via reloader (SIGHUP) without planned pod restarts for supported reloadable fields. Changes under `container.env`, `resources`, or `image` trigger a StatefulSet rollout; verify each broker and its replicas before proceeding.
- **Secret Injection Rule:** Store passwords in Secret/nats-auth-secret via `container.env` expanded unquoted (`<< $VAR >>`) in `nats.conf`; rotating any password requires a sequential StatefulSet rollout restart via [Server Operations](../operations/server.md).
- **Maintenance & Profiling Safety:** PDB `maxUnavailable: 1` governs eviction API requests. Direct pod deletion and StatefulSet rollouts require separate SRE sequencing and health checks. Restart only one broker at a time on a 3-node R=3 cluster; keep `config.profiling.enabled` disabled unless capturing short-lived `pprof` profiles.

---

- **Capacity Review:** Track per-broker disk usage, account quota commitments, CPU, memory, pending ACKs and recovery headroom. Review trends before admitting additional workloads or increasing quotas. Treat sizing figures as estimates; use container memory, CPU, physical PVC usage and recovery load measurements.
- **Maintenance Reference:** [Kubernetes disruptions](https://kubernetes.io/docs/concepts/workloads/pods/disruptions/).

## 3. Phase 1 Scope Boundary

- **Encryption & Pod Hardening:** Plaintext `nats://` and basic container defaults in Phase 1; non-root `securityContext`, `readOnlyRootFilesystem`, and TLS/mTLS mounts are deferred to Phase 2 ([Scope](../scope.md)).
- **Secretless Reload:** Switching from `container.env` passwords to `.creds` / decentralized JWT auth is deferred to Phase 2.
