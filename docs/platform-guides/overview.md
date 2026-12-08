# NATS Platform Standards Overview

Master index for SRE and Platform Engineers designing, validating, and governing NATS resources in **Phase 1**. Each Platform Guide defines mandatory naming, quota, sizing, and policy standards backed by `deploy/k8s/` manifests and paired with its runtime execution SOP in [Operations Overview](../operations/overview.md).

---

## 1. Platform Standards vs Operations Matrix

| NATS Layer | Design & Validation Guide (`docs/platform-guides/`) | Runtime Operations SOP (`docs/operations/`) | Source Manifests (`deploy/k8s/`) |
| --- | --- | --- | --- |
| **Cluster** | [Cluster Standards](cluster.md) | [Cluster Operations](../operations/cluster.md) | `charts/*.tgz`, `nats/dev-values/nats-values.yaml`, `nats/dev-values/nats-lb-values.yaml`, `manifests/nats-surveyor-ingress.yaml` |
| **Server** | [Server Standards](server.md) | [Server Operations](../operations/server.md) | `nats/dev-values/nats-values.yaml` (`resources`, `GOMEMLIMIT`, `reloader`, `PDB`) |
| **Account & Subjects** | [Account & Subject Standards](account.md) | [Account Operations](../operations/account.md) | `nats/dev-values/nats-values.yaml`, `nack/defaults/01-account.yaml` |
| **User & RBAC** | [User & Permissions Guide](user.md) | [User Operations](../operations/user.md) | `nats/dev-values/nats-values.yaml`, `nack/defaults/02-user-secret.yaml.example` |
| **Stream** | [Stream Standards](stream.md) | [Stream Operations](../operations/stream.md) | `nack/defaults/03-stream.yaml` |
| **Consumer** | [Consumer Standards](consumer.md) | [Consumer Operations](../operations/consumer.md) | `nack/defaults/04-consumer.yaml` |

---

## 2. Supporting Architecture & SRE Reference Docs

| Document | Audience / Purpose |
| --- | --- |
| [Deployment Architecture](../deployment.md) | Topology diagram, Kubernetes object inventory, firewall/network matrix, and pinned versions. |
| [CSP Resource Requirements & Sizing](../resources.md) | EKS/GKE node/disk specs and mathematical capacity model (`infra_calc.html`). |
| [Observability & Metrics Onboarding](../observability.md) | Enterprise Prometheus scrape setup, `34` curated metrics, and alert thresholds. |
| [Local KIND Setup & Validation](../../deploy/local/local_setup.md) | Local 4-node KIND testbed for validating Helm values, SBAC permissions, and failover before Dev deploy. |

---

## 3. Evolution Path & References

- **Security & Hardening Roadmap**: Phase 1 Dev (K8s Secrets + `ClusterIP` + bounded quotas) -> Stage (`TLS/mTLS` + `ServiceMonitor`/OTel + CRD `preventDelete`/`preventUpdate`) -> Prod (`nsc` Operator/JWT + ESO/cert-manager).
- **NATS Server Configuration & Limits**: https://docs.nats.io/running-a-nats-service/configuration
- **JetStream Resource Management (`GOMEMLIMIT`, `max_file_store`)**: https://docs.nats.io/running-a-nats-service/configuration/resource_management
- **NATS Lame Duck Mode**: https://docs.nats.io/running-a-nats-service/nats_admin/lame_duck_mode
- **Synadia JetStream Memory Usage Patterns**: https://www.synadia.com/blog/nats-jetstream-high-ram-usage
- **Go Runtime `GOMEMLIMIT`**: https://pkg.go.dev/runtime
- **Empirical Benchmark Model**: [infra_calc.html](../../infra_calc.html)
