# NATS Cluster Platform Standards

SRE design standards and pre-change validation rules governing the Kubernetes NATS cluster topology, networking, and NATS 2.15 Raft behavior ([nats-values.yaml](../../deploy/k8s/nats/dev-values/nats-values.yaml)). Day-0 install steps live in [Installation Guide](../installation.md); Day-2 runtime procedures live in [Cluster Operations](../operations/cluster.md).

---

## 1. Cluster Standards, Manifests & Topology Rules

| Area / Rule | Target File / Artifact | Target Field / Setting | Standard & Rationale |
| --- | --- | --- | --- |
| Namespace & Helm Releases | deploy/k8s/charts/*.tgz, nats-values.yaml, nack-values.yaml | `namespaceOverride: "nats"`, `nameOverride` / `fullnameOverride` | Keep charts sealed (nats 2.15.3, nack 0.36.0, surveyor 0.20.12) in namespace nats |
| Cluster Topology & Workloads | deploy/k8s/nats/dev-values/nats-values.yaml | `config.cluster.enabled: true`, `config.cluster.replicas: 3`, StatefulSet/nats, PodDisruptionBudget/nats | Phase 1 uses 3 brokers (2/3 quorum); 5/7 broker scale-out is Phase 2; Deployment/nack and Deployment/nats-surveyor run alongside |
| Broker Anti-Affinity | deploy/k8s/nats/dev-values/nats-values.yaml | Hard `podAntiAffinity` (`kubernetes.io/hostname`) on `app.kubernetes.io/name: nats`, `component: nats` | Enforces 1 broker pod per host; require approved zone spread/placement and verify three actual AZs and AZ-compatible PVC placement in managed environments |
| Helper Scheduling | deploy/k8s/nack/dev-values/nack-values.yaml, nats-surveyor-values.yaml | No pod affinity or anti-affinity rules | Helpers have no enforced separation; dedicated tainted broker nodes exclude helpers unless tolerated. Verify placement and capacity. |
| Cross-Chart Sync | nats-values.yaml, nats-surveyor-values.yaml | `config.cluster.replicas` == `config.expectedServers` | Surveyor alerts accurately on missing brokers only when both counts match |
| Client Route Discovery | deploy/k8s/nats/dev-values/nats-values.yaml | `config.cluster.noAdvertise: true` | Prevents external clients behind NLB from trying internal pod IPs while routes mesh over Service/nats-headless (:6222) |
| External Exposure & Ingress | nats-lb-values.yaml, deploy/k8s/manifests/nats-surveyor-ingress.yaml | Service/nats-svc (ClusterIP:4222), Service/nats-surveyor (:7777), internal annotations | Keep monitoring port 8222 internal (blocks unauthenticated `/varz`); require non-empty internal LB/Ingress annotations |
| CLI & Tenant Folder Root | deploy/k8s/nack/tenants/`<account>`/ | Pinned nats CLI 0.5.1 (nats-`<username>`-ctx) | Keeps operator contexts and tenant CRD layout standardized ([Deployment Inventory](../deployment.md#versions)) |

---

## 2. SRE Design & Maintenance Guardrails

- **NATS 2.15 Raft Ordering:** NATS 2.15 desired-state reconciliation handles transient pod restarts automatically, while permanent node scaling or decommissioning requires ordered Raft steps executed via [Cluster Operations](../operations/cluster.md) (meta step-down, stream replica evacuation, StatefulSet scale change, and peer removal only on stopped servers).
- **Phase 2 Scale-Out Preparation:** Confirm 5 or more Ready worker nodes (2 vCPU / 8 GB RAM, 300Gi PV quota) exist before raising cluster replicas, and sync `expectedServers` via [Surveyor Management](../operations/surveyor.md#12-update).
- **Managed Environment Readiness:** Complete the [Deployment Acceptance](../deployment.md#managed-environment-acceptance) checks before workload access. SRE and Kubernetes Infrastructure own verified zone placement, storage and private connectivity.
- **Network & Manifest Hygiene:** Keep Gateway (7222) and Leafnode (7422) disabled; never apply LB or Ingress overlays with empty `annotations: {}`; keep upstream `.tgz` archives sealed and store environment overrides strictly in `dev-values/`.

---

## 3. Phase 1 Scope Boundary

- **JetStream Domains & Federation:** Multi-cluster Gateway/Leafnode and `config.jetstream.domain` are deferred or excluded ([Scope](../scope.md)).
- **Encryption (TLS / mTLS):** Disabled inside the Phase 1 internal VPC boundary; deferred to Phase 2 alongside cert-manager SAN certificates.
