# Scope

## Phase 1 vs Phase 2 Enablement Matrix

| Capability / Area | Phase 1 (Current Scope) | Phase 2 (Deferred / Target) |
| --- | --- | --- |
| **Cluster Topology** | Single cluster | Multi-cluster / federation (`Gateway`, `Leafnode`, `jsDomain`) |
| **Cluster Size** | 3-node cluster (`StatefulSet/nats`) | Odd scale-out (`5` / `7` nodes as demand grows) |
| **JetStream Replication** | `R=3` across `3` nodes / AZs | `R=3` (plus cross-cluster mirroring / sourcing) |
| **Cluster & Server Management** | Platform Team managed (Helm + `nats` CLI + in-pod LDM) | Platform Team managed + automated SRE workflows |
| **Provisioning (Account, User, Stream, Consumer)** | App Team requests; Platform Team provisions manually (`NACK` CRDs + Helm) | Automated pipeline / controller-driven provisioning |
| **AuthN & AuthZ** | Static username/password in `nats-values.yaml` (Helm as source of truth) + K8s Secrets | Decentralized `nsc` Operator / JWT / NKeys + `.creds` secretless reload |
| **Encryption** | Disabled (plaintext `nats://` inside internal VPC boundary) | TLS / mTLS in transit (`cert-manager`) + hardened pod `securityContext` |
| **Backup & Restore** | Deferred (no scheduled JetStream backup or restore SLA) | Automated scheduled `nats stream backup` to object store + tested restore SOP |
| **Disaster Recovery (DR)** | Not in scope | Cross-AZ/region DR + stream mirroring/sourcing recovery plan |
| **Application Onboarding** | Jira ticket intake ([Onboarding Guide](onboarding.md)) | Automated portal / PR-driven onboarding workflow |
| **Platform Validations** | Platform Team manual review against [Platform Guides](platform-guides/overview.md) | Automated CI policy checks (YAML/subject/quota lint + admission gates) |
| **GitOps** | N/A (Platform Team executes `helm` / `kubectl` manually from Git-tracked repo) | Automated GitOps controller (`ArgoCD` / `Flux`) syncing Helm & NACK CRDs |
| **Self-Service** | Not available | Self-service PR / CLI / UI for App Teams within bounded quotas |

---

## Phase 1 Operating Boundaries & Risk Acceptance

- **No Phase 1 Backup, Restore, or DR**: `R=3` JetStream replication tolerates `1` broker or worker node loss automatically. However, deleting a `PVC`, `PV`, `Account`, `Stream`, or `Secret` is **permanent and non-rollbackable** for persisted data or deleted credentials -- there is no Phase 1 backup/restore path.
- **Plaintext Internal VPC Boundary (Encryption Disabled)**: In-cluster and NLB client traffic uses plaintext `nats://` (`TCP:4222`). Compensating controls rely strictly on private VPC subnets, NLB/Ingress firewall rules ([Deployment Architecture](deployment.md)), least-privilege SBAC ACLs, and prohibiting unencrypted regulated/PII payloads unless encrypted by the sending application.
- **Manual SRE Execution (No Automated GitOps / Self-Service)**: Git acts as the version-controlled source of truth for Helm charts, values, and manifests; Platform engineers apply all changes manually via `helm` and `kubectl` after Jira review.
