# NATS Cluster Platform Standards

SRE and Platform Team design standards and pre-change validation rules governing the Kubernetes NATS cluster topology, networking, and NATS `2.15` Raft behavior ([nats-values.yaml](../../deploy/k8s/nats/dev-values/nats-values.yaml)). For Day-0 install, see [Installation Guide](../installation.md); for Day-2 execution, see [Cluster Operations](../operations/cluster.md).

All six resource guides follow one standard layout: **1. Naming, Manifests & Ownership**, **2. Phase 1 Design Standards & Validations**, **3. Guidelines & Guardrails**, **4. Phase 1 Scope Boundary** (plus optional **5. Deep Reference**).

---

## 1. Naming, Manifests & Ownership

| Artifact / Setting | Standard Name / Path | Enforced Source |
| --- | --- | --- |
| **Target Namespace** | `nats` (`namespaceOverride: "nats"`) | `nats-values.yaml`, `nack-values.yaml`, CRDs |
| **Helm Releases** | `nats` (`nameOverride` / `fullnameOverride`), `nack`, `nats-surveyor` | `deploy/k8s/charts/*.tgz` |
| **Workloads & PDB** | `StatefulSet/nats`, `Deployment/nack`, `Deployment/nats-surveyor`, `PodDisruptionBudget/nats` | Rendered Helm manifests |
| **Network Services & Ingress** | `Service/nats-svc` (`ClusterIP:4222`), `Service/nats-headless` (`:6222`), `Service/nats-surveyor` (`:7777`), `Ingress/nats-surveyor` | `nats-values.yaml`, `nats-surveyor-values.yaml`, `manifests/nats-surveyor-ingress.yaml` |
| **External L4 LB Entry** | `nats-client-nlb` (`TCP:4222`, DNS/IP exported as `NATS_CLIENT_NLB`) | `deploy/k8s/nats/dev-values/nats-lb-values.yaml` |
| **Shared Auth & Config** | `ConfigMap/nats-config`, `Secret/nats-auth-secret` | `nats-values.yaml` |
| **Vendored Helm Archives** | `nats-2.15.3.tgz`, `nack-0.36.0.tgz`, `surveyor-0.20.12.tgz` | `deploy/k8s/charts/` |
| **Values & Tenant Folder Root** | `deploy/k8s/{nats,nack,nats-surveyor}/dev-values/*.yaml`, `deploy/k8s/nack/tenants/<account>/` | Source-of-truth repo (manual SRE execution) |
| **Pinned CLI Version** | `nats` `0.5.1` (`nats-<username>-ctx` contexts) | [Deployment Inventory](../deployment.md#versions) |

---

## 2. Phase 1 Design Standards & Validations

Verify every invariant below before merging cluster manifest changes:

| Area | Phase 1 Standard (Must Pass) | Validation / Rationale |
| --- | --- | --- |
| **Cluster Topology** | Always `StatefulSet/nats` with **odd replica count** (`3` for Dev; `5` only if scaling) and `config.cluster.enabled: true`. | Ensures Raft meta-group quorum (`2/3` or `3/5`); even replica counts add cost without quorum gain. |
| **Pod Anti-Affinity** | Hard `podAntiAffinity` (`kubernetes.io/hostname`) scoped to `app.kubernetes.io/name: nats`, `component: nats`. | Enforces `1` NATS broker per worker node so one node failure drops at most `1` Raft replica. |
| **Helper Scheduling** | `nack` and `nats-surveyor` stay untainted with **no pod affinity/anti-affinity** by default. | Schedules helpers on separate Shared EKS nodes away from broker node failures. |
| **Cross-Chart Sync** | `config.cluster.replicas` (`nats-values.yaml`) **must equal** `config.expectedServers` (`nats-surveyor-values.yaml`). | Surveyor alerts accurately on missing brokers only when `expectedServers` matches cluster size. |
| **Client Route Discovery** | Keep `config.cluster.noAdvertise: true` (`nats-values.yaml`). | Prevents external clients behind `nats-client-nlb` from trying internal pod IPs while intra-cluster routes still mesh via `nats-headless:6222`. |
| **External Exposure** | Keep `nats-svc` `ClusterIP` by default; external entry uses L4 TCP passthrough (`nats-lb-values.yaml`) with `:8222` strictly internal. | Preserves NATS server-first `INFO` protocol and blocks unauthenticated `/varz` exposure. |

---

## 3. Guidelines & Guardrails

- **NATS `2.15` Desired-State Meta Reconciliation**: NATS `2.15` continuously reconciles cluster stream/consumer placements across restarts or transient partitions. Scaling/decommissioning still follows ordered Raft hygiene (`step-down` -> `evacuate` -> StatefulSet shrink -> `peer-remove` on stopped servers only).
- **Verify Worker Headroom Before Scaling Replicas**: Confirm with Kubernetes infrastructure that `>= 5` `Ready` worker nodes (`2 vCPU / 8 GB`, `300Gi` PV quota) exist **before** raising `config.cluster.replicas`, and keep `expectedServers` synced via [Surveyor Management](../operations/surveyor.md#12-update).
- **Network Boundary Policy**: Keep Gateway (`7222`) and Leafnode (`7422`) disabled in Phase 1; cross-cluster federation is out of scope.
- **No Empty-Annotation Cloud LBs**: Never apply `nats-lb-values.yaml` or `nats-surveyor-ingress.yaml` with `annotations: {}`; SRE must supply internal-only LB/Ingress annotations.
- **Vendored Chart Integrity**: Keep upstream charts sealed inside `deploy/k8s/charts/*.tgz`; place environment overrides in `dev-values/` and standalone K8s manifests in `deploy/k8s/manifests/`.

---

## 4. Phase 1 Scope Boundary

- **JetStream Domains (`config.jetstream.domain`) & Federation**: Multi-cluster `Gateway`/`Leafnode` and `jsDomain` are deferred to Phase 2 ([Scope](../scope.md)).
- **Encryption (`TLS / mTLS`)**: Disabled inside the Phase 1 internal VPC boundary; deferred to Phase 2 alongside `cert-manager` SAN certificates.
