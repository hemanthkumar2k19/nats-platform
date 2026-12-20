# NATS Platform Standards Overview

Shared index for Application Teams and SRE designing, validating, and governing NATS resources in Phase 1. Start with [Resource Lifecycle](resource.md) for ownership, provisioning, changes, retirement and handoff. Tenant-onboarded guides (Account, Subject, User, Stream, Consumer) follow one zero-duplication 3-section layout: **1. Standards & Form-to-YAML Mapping** (with separate Target File and Target Field columns), **2. SRE Onboarding Review & Trigger Routing** (`2.1 Pre-Approval Guardrails` and `2.2 Action Routing & Handoff`), and **3. Phase 1 Scope Boundary** (plus **4. Permission Profiles Reference** in `user.md`). Platform-internal guides (Cluster, Server) follow the same 3-section structure without App intake forms. Runtime CLI execution steps live strictly in [Operations Overview](../operations/overview.md) and Day-0 setup in [Installation Guide](../installation.md).

---

## 1. Platform Standards vs Operations Matrix

| NATS Layer | Design & Validation Guide | Runtime Operations SOP | Source Manifests |
| --- | --- | --- | --- |
| Resource Lifecycle | [Shared Resource Lifecycle](resource.md) | [Operations Overview](../operations/overview.md) | Jira requests, Git-tracked manifests and workload Secret references |
| Cluster & Helpers | [Cluster Standards](cluster.md) | [Cluster Operations](../operations/cluster.md), [NACK Operations](../operations/nack.md), [Surveyor Operations](../operations/surveyor.md) | charts/*.tgz, nats/dev-values/nats-values.yaml, nack/dev-values/nack-values.yaml, nats-surveyor/dev-values/nats-surveyor-values.yaml, manifests/nats-surveyor-ingress.yaml |
| Server | [Server Standards](server.md) | [Server Operations](../operations/server.md) | nats/dev-values/nats-values.yaml (resources, `GOMEMLIMIT`, reloader, PDB) |
| Account | [Account Standards](account.md) | [Account Operations](../operations/account.md) | nats/dev-values/nats-values.yaml, nack/defaults/01-default.account.yaml, nack/tenants/<account>/account.yaml |
| Subject | [Subject Standards](subject.md) | [User Operations](../operations/user.md), [Stream Operations](../operations/stream.md) | nats/dev-values/nats-values.yaml (User ACLs), nack Stream `spec.subjects` |
| User & RBAC | [User & Permissions Standards](user.md) | [User Operations](../operations/user.md) | nats/dev-values/nats-values.yaml, nack/defaults/02-auth-secrets.yaml.example |
| Stream | [Stream Standards](stream.md) | [Stream Operations](../operations/stream.md) | nack/defaults/03-default-events.stream.yaml, nack/tenants/<account>/streams/<stream>.yaml |
| Consumer | [Consumer Standards](consumer.md) | [Consumer Operations](../operations/consumer.md) | nack/defaults/04-default-worker.consumer.yaml, nack/tenants/<account>/consumers/<consumer>.yaml |

---

## 2. Supporting Architecture & SRE Reference Docs

| Document | Audience / Purpose |
| --- | --- |
| [Phase 1 vs Phase 2 Scope](../scope.md) | Authoritative Phase 1 vs Phase 2 enablement matrix, plaintext VPC boundary, and manual provisioning scope. |
| [Application Developer & Onboarding Guides](../app-guides/overview.md) | App Team platform hub ([Overview](../app-guides/overview.md), [Local Setup](../app-guides/local-setup.md), [Client Setup](../app-guides/client-setup.md), [Consumer Guide](../app-guides/consumer-guide.md)) and [Onboarding Intake](../app-guides/onboarding/overview.md). |
| [Day-0 Installation Guide](../installation.md) | Step-by-step Day-0 setup, default CRDs, in-cluster `nats-util` Pod verification, Smoke + RBAC scripts, and Rollbacks. |
| [Deployment Architecture](../deployment.md) | Topology diagram, Kubernetes object inventory, firewall/network matrix, and pinned versions. |
| [CSP Resource Requirements & Sizing](../resources.md) | EKS/GKE node/disk specs and mathematical capacity model. |
| [Observability & Metrics Onboarding](../observability.md) | Enterprise Prometheus scrape setup, curated metrics, and alert thresholds. |
| [Local KIND Setup & Validation](../../deploy/local/local_setup.md) | Local 4-node KIND testbed for validating Helm values, SBAC permissions, and failover before Dev deploy. |

---

## 3. Evolution Path & References

- **Phase 1 vs Phase 2 Delivery:** See [Scope](../scope.md) for Phase 1 (single 3-node cluster, manual Platform provisioning from request forms, static secrets, plaintext VPC, no Backup/DR/GitOps/Self-Service) vs Phase 2+ roadmap (Wave 1 GitOps + `NKey`+JWT Security Controller + OPA + TLS/mTLS + Backup/Tiering; Wave 2 Portal + Registry + Golden SDKs + DLQ + FinOps).
- **Official References:** [NATS Server Config](https://docs.nats.io/running-a-nats-service/configuration) | [JetStream Resource Management](https://docs.nats.io/running-a-nats-service/configuration/resource_management) | [Lame Duck Mode](https://docs.nats.io/running-a-nats-service/nats_admin/lame_duck_mode) | [Synadia JetStream Memory Patterns](https://www.synadia.com/blog/nats-jetstream-high-ram-usage) | [Go `GOMEMLIMIT`](https://pkg.go.dev/runtime) | [CSP Sizing](../resources.md)
