# NATS Cluster Platform Standards

SRE and Platform Team design standards and pre-change validation rules governing the Kubernetes NATS cluster topology, networking, and NATS `2.15` Raft cluster behavior ([nats-values.yaml](../../deploy/k8s/nats/dev-values/nats-values.yaml)). For runtime execution, see [Cluster Operations](../operations/cluster.md).

---

## 1. Naming & Chart Pinning

| Resource / Setting | Platform Standard | Enforced Source |
| --- | --- | --- |
| **Cluster Name & Release Prefix** | `nameOverride: "nats"`, `fullnameOverride: "nats"` | `nats-values.yaml` |
| **Target Namespace** | Single namespace `nats` (`namespaceOverride: "nats"`) | `nats-values.yaml`, `nack-values.yaml`, CRDs |
| **NACK & Surveyor Releases** | `nack` (`namespaceOverride: "nats"`), `nats-surveyor` (`fullnameOverride: "nats-surveyor"`) | `nack-values.yaml`, `nats-surveyor-values.yaml` |
| **Client & Route Services** | Client `ClusterIP` `nats-svc:4222`, Headless `nats-headless:6222` | `nats-values.yaml` (`service.name: "nats-svc"`) |
| **Pinned Chart / CLI Versions** | `nats/nats` `2.15.3`, `nats/nack` `0.36.0`, `nats/surveyor` `0.20.12`, `nats` CLI `0.5.1` | [Deployment Inventory](../deployment.md#versions) |

---

## 2. Phase 1 Standards & Design Validations

Anyone designing or modifying cluster manifests must verify every invariant below before merge:

| Area | Phase 1 Standard (Must Pass) | Validation / Rationale |
| --- | --- | --- |
| **Cluster Topology** | Always `StatefulSet` with **odd replica count** (`3` for Dev; `5` only if scaling) and `config.cluster.enabled: true`. | Ensures Raft meta-group quorum (`2/3` or `3/5`); even replica counts provide no extra fault tolerance. |
| **Pod Anti-Affinity** | Hard `podAntiAffinity` (`kubernetes.io/hostname`) scoped to `app.kubernetes.io/name: nats`, `component: nats`. | Enforces strict `1` NATS broker per worker node so one node outage loses at most `1` Raft replica. |
| **Helper Scheduling** | `nack` and `nats-surveyor` have **no pod affinity/anti-affinity** (and stay untainted by default). | Helpers schedule onto separate Shared EKS nodes (away from NATS broker outages) or into remaining node headroom. |
| **Cross-Chart Sync** | `config.cluster.replicas` (`nats-values.yaml`) **must equal** `config.expectedServers` (`nats-surveyor-values.yaml`). | Surveyor alerts accurately on missing servers only when `expectedServers` matches broker count. |
| **Client Route Discovery** | Keep `config.cluster.noAdvertise: true` (`nats-values.yaml`). | External clients behind `nats-client-nlb` cannot route to internal pod IPs in `connect_urls`; intra-cluster routing still meshes via `nats-headless:6222`. |
| **External Exposure** | Keep `nats-svc` `ClusterIP` by default; external access uses L4 TCP passthrough (`nats-lb-values.yaml`) with `8222` strictly internal. | Preserves NATS server-first `INFO` -> TLS upgrade compatibility and blocks unauthenticated `/varz` exposure. |

---

## 3. Guidelines & Guardrails (NATS 2.15 Alignment)

- **NATS `2.15` Desired-State Meta Reconciliation**: NATS `2.15` continuously reconciles cluster stream/consumer placements toward desired state, resuming safely across pod restarts or transient partitions without brittle manual state repair. Operations still follow ordered Raft hygiene (`step-down` -> `evacuate` -> StatefulSet shrink -> `peer-remove` on stopped servers only).
- **Scale Before Upgrading Topology**: Provision new worker nodes (`2 vCPU / 8 GB`, `300Gi` PV quota) **before** raising `config.cluster.replicas`, and keep scaling changes paired with `nats-surveyor-values.yaml` (`expectedServers`).
- **Network Boundary Policy**: Keep Gateway (`7222`) and Leafnode (`7422`) disabled in Phase 1; cross-cluster federation is out of scope.
- **No Unreviewed Public LoadBalancers**: Never apply `nats-lb-values.yaml` or `nats-surveyor-ingress.yaml` in cloud clusters with empty `annotations: {}`; SRE must supply internal-only cloud LB/Ingress annotations.
- **Vendored Chart Integrity**: Keep upstream charts sealed as `.tgz` archives inside `deploy/k8s/charts/` (`nats-2.15.3.tgz`, `nack-0.36.0.tgz`, `surveyor-0.20.12.tgz`); keep all environment customizations inside `dev-values/` and platform-agnostic manifests inside `deploy/k8s/manifests/`.

---

## 4. Phase 1 Scope Boundary (Parked for Later)

- **JetStream Domains (`config.jetstream.domain`)**: Parked in Phase 1 (default `"Default"` domain only).
- **TLS / mTLS & Gateway/Leafnode**: Disabled in Phase 1 internal VPC boundary; enabled in Stage/Prod alongside SAN certificates matching `nats-client-nlb` and `nats-svc`.
