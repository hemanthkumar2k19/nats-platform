# NATS Cluster Platform Standards

SRE design standards and pre-change validation rules governing the Kubernetes NATS cluster topology, networking, and NATS 2.15 Raft behavior ([nats-values.yaml](../../deploy/k8s/nats/dev-values/nats-values.yaml)). For Day-0 install, see [Installation Guide](../installation.md); for Day-2 execution, see [Cluster Operations](../operations/cluster.md).

---

## 1. Cluster Standards, Manifests & Topology Rules

| Area / Artifact | Phase 1 Standard & Target Value | Validation / Rationale | Source |
| --- | --- | --- | --- |
| Namespace & Helm Releases | Namespace nats (`namespaceOverride: "nats"`); releases nats, nack, nats-surveyor | Keep all charts sealed in deploy/k8s/charts/*.tgz (nats 2.15.3, nack 0.36.0, surveyor 0.20.12) | nats-values.yaml, charts/*.tgz |
| Cluster Topology & Workloads | StatefulSet/nats with odd replicas (3 Dev; 5 if scaling), `config.cluster.enabled: true`, PodDisruptionBudget/nats | Ensures Raft quorum (2/3 or 3/5); Deployment/nack and Deployment/nats-surveyor run alongside | nats-values.yaml |
| Broker Anti-Affinity | Hard `podAntiAffinity` (`kubernetes.io/hostname`) on `app.kubernetes.io/name: nats`, `component: nats` | Enforces 1 broker pod per node so 1 node loss drops at most 1 Raft replica | nats-values.yaml |
| Helper Scheduling | nack and nats-surveyor remain untainted with no affinity/anti-affinity rules | Schedules helpers on separate worker nodes away from broker node failures | nack-values.yaml, nats-surveyor-values.yaml |
| Cross-Chart Sync | `config.cluster.replicas` must equal `config.expectedServers` | Surveyor alerts accurately on missing brokers only when `expectedServers` matches cluster size | nats-values.yaml, nats-surveyor-values.yaml |
| Client Route Discovery | `config.cluster.noAdvertise: true` | Stops clients behind NLB from trying internal pod IPs; routes mesh via Service/nats-headless (:6222) | nats-values.yaml |
| External Exposure & Ingress | Service/nats-svc (ClusterIP:4222) + optional L4 LB nats-client-nlb; Service/nats-surveyor (:7777) + Ingress | Port 8222 stays internal to block unauthenticated `/varz`; LB/Ingress require non-empty internal annotations | nats-lb-values.yaml, nats-surveyor-ingress.yaml |
| CLI & Tenant Folder Root | Pinned nats CLI 0.5.1 (nats-<username>-ctx); custom CRDs in deploy/k8s/nack/tenants/<account>/ | Keeps operator CLI contexts and tenant manifests standardized ([Deployment Inventory](../deployment.md#versions)) | deploy/k8s/ |

---

## 2. SRE Guidelines & Maintenance Guardrails

- **NATS 2.15 Desired-State Meta Reconciliation:** NATS 2.15 continuously reconciles stream/consumer placements across restarts; scaling or decommissioning still requires ordered Raft steps (step-down -> evacuate -> StatefulSet shrink -> peer-remove on stopped servers only).
- **Verify Worker Headroom Before Scaling:** Confirm 5+ Ready worker nodes (2 vCPU / 8 GB, 300Gi PV quota) exist before raising `config.cluster.replicas`, and sync `expectedServers` via [Surveyor Management](../operations/surveyor.md#12-update).
- **Network & Manifest Hygiene:** Keep Gateway (7222) and Leafnode (7422) disabled; never apply LB/Ingress overlays with `annotations: {}`; keep upstream `.tgz` charts untouched and place customizations in dev-values/.

---

## 3. Phase 1 Scope Boundary

- **JetStream Domains & Federation:** Multi-cluster Gateway/Leafnode and `config.jetstream.domain` are deferred or excluded ([Scope](../scope.md)).
- **Encryption (TLS / mTLS):** Disabled inside the Phase 1 internal VPC boundary; deferred to Phase 2 alongside cert-manager SAN certificates.
