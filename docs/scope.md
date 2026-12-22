# Scope

## Phase 1 vs Phase 2 Enablement Matrix

| Capability / Area | Phase 1 (Current Scope) | Phase 2 (Deferred / Target) |
| --- | --- | --- |
| **Cluster Topology** | Single cluster | Single cluster (`multi-cluster / Gateway / Leafnode excluded`) |
| **Cluster Size** | 3-node cluster (`StatefulSet/nats`) | Odd scale-out (`5` / `7` nodes as demand grows) |
| **JetStream Replication** | `R=3` across `3` worker nodes (three AZs required for managed-cloud acceptance) | `R=3` (`plus S2 compression & S3 archival tier`) |
| **Cluster & Server Management** | SRE operated under Platform standards (Helm + `nats` CLI + in-pod LDM) | Platform Team managed + automated SRE workflows |
| **Provisioning (Account, User, Stream, Consumer)** | App Team requests; SRE provisions manually under Platform standards (`NACK` CRDs + Helm) | GitOps PR workflow (`ArgoCD` / `Flux`) + Security Controller & NACK CRDs |
| **AuthN & AuthZ** | Static username/password in `nats-values.yaml` (Helm as source of truth) + K8s Secrets | Custom Account/User CRDs reconciled by Security Controller (`NKey + JWT` Resolver) |
| **Encryption** | Disabled (plaintext `nats://` inside internal VPC boundary) | TLS / mTLS in transit (`cert-manager`) + hardened pod `securityContext` |
| **Backup & Restore** | Deferred (no scheduled JetStream backup or restore SLA) | Backup & Restore Controller (`BackupPolicy`/`RestoreRequest` CRDs -> encrypted S3/GCS) |
| **Disaster Recovery (DR)** | Not in scope | Cross-AZ/region cluster rebuild + S3 Backup/Restore Controller |
| **Application Onboarding** | Jira ticket intake ([Application Onboarding](app-guides/developer-communication.md#4-application-onboarding)) | GitOps PR / Self-Service workflow backed by Policy-as-Code & Registry |
| **Platform Validations** | Platform Team manual review against [Platform Guides](platform-guides/overview.md) | Automated CI policy checks + OPA/Kyverno admission gates |
| **GitOps** | N/A (SRE executes `helm` / `kubectl` manually from Git-tracked repo) | Primary Wave 1 foundation (`ArgoCD` / `Flux` syncing Helm, NACK & Security CRDs) |
| **Self-Service** | Not available | Self-service PR / Portal within Catalog & Policy-as-Code guardrails |

---

## Phase 1 Operating Boundaries & Risk Acceptance

- **No Phase 1 Backup, Restore, or DR**: `R=3` JetStream replication tolerates `1` broker or worker node loss automatically. Deleting a single failed broker PVC can recover from the other healthy replicas under [Server Replace](operations/server.md#22-replace). Deleting all copies, a Stream or its retained messages, or losing quorum permanently can cause unrecoverable data loss. Deleted credentials require reissue if unavailable. Phase 1 has no backup/restore path for lost data.
- **Plaintext Internal VPC Boundary (Encryption Disabled)**: In-cluster and NLB client traffic uses plaintext `nats://` (`TCP:4222`). Compensating controls require private VPC subnets, approved internal NLB/Ingress and firewall/network-policy rules ([Deployment Architecture](deployment.md)), least-privilege SBAC ACLs, and prohibiting unencrypted regulated/PII payloads unless encrypted by the sending application. SRE verifies these controls before handing over access.
- **Manual SRE Execution (No Automated GitOps / Self-Service)**: Git acts as the version-controlled source of truth for Helm charts, values, and manifests; SRE applies all changes manually via `helm` and `kubectl` after Jira review.

---

## Target Solution Architecture (Phase 2+)

Structured into **Wave 1 (Automation & Governance via GitOps)** as the immediate Phase 2 foundation, followed by **Wave 2 (Platformisation of the Solution)** to expose an enterprise messaging product on top of NATS (`Single Cluster`, `Tiered Storage + S2 Compression`, `NKey + JWT`, excluding `Multi-Cluster` and `Auth Callout`).

### Wave 1: Phase 2 -- Automation & Governance (GitOps & Security Foundation)

| Capability | Limitations of NATS | Design Proposed | Component / Build Type |
| --- | --- | --- | --- |
| **GitOps Provisioning Workflows** | NATS & Helm require manual CLI runs; `NACK` watches `Stream`/`Consumer` CRDs only after someone applies YAML manually. | GitOps controller (`ArgoCD` / `Flux`) reconciling Helm releases, NACK CRDs, and custom Security CRDs directly from peer-reviewed Git PRs. | Off-the-Shelf (`ArgoCD` / `Flux` + `NACK`) |
| **Security Controller (`Account` & `User` CRDs -> `NKey + JWT`)** | Static `nats.conf` requires Helm restarts; `NACK` `Account` CRDs only hold client creds and cannot create NATS accounts, mint NKeys, or push JWTs. | Custom K8s Security Controller reconciling `NATSAccount` / `NATSUser` CRDs, signing JWTs via KMS/Secret Store, pushing live via NATS Cluster Resolver (`0` broker restarts, dual-key rotation, no Auth Callout SPOF), and writing `.creds` Secrets. | K8s Operator (`nats-platform-operator`) |
| **Policy-as-Code & Admission Guardrails** | `NACK` validates CRD schema syntax only; does not block uppercase subjects, overlapping stream filters, `sum(max_file/3) > 178Gi` overcommit, or `>` ACLs. | CI policy linting + OPA/Kyverno Admission Webhook validating Subject Hierarchy, `R=3` capacity math, durable pull rules, and least-privilege SBAC before GitOps sync. | K8s Admission Webhook (`nats-platform-operator`) + CI / `Kyverno` |
| **Transport Encryption (`TLS / mTLS`)** | Static cert file paths only with no auto-rotation or lifecycle management. | `cert-manager` automated TLS/mTLS rotation for intra-cluster routes, `nats-svc`, and `nats-client-nlb`, paired with hardened pod `securityContext`. | Off-the-Shelf (`cert-manager`) |
| **Backup & Restore Controller (Single-Cluster DR)** | Manual `nats stream backup` CLI only; `NACK` has no backup CRDs; unthrottled snapshots spike leader CPU/RAM. | Custom K8s Operator (`BackupPolicy` / `RestoreRequest` CRDs) -> rate-limited replica snapshots, KMS-encrypted S3/GCS upload, checksum + automated sandbox restore drills. | K8s Operator (`nats-platform-operator`) |
| **Tiered Storage & Compression (`S2` + Cold S3)** | JetStream keeps `100%` retention on local block PVCs (`no S3 tier`); `s2` defaults off (`maxBytes` counts uncompressed bytes). | Enable `compression: s2` on medium/large JSON/Protobuf streams (`50-70%` disk/Raft savings) + stateless S3 Archiver (`Parquet/JSONL`) & replay job for long-term compliance retention. | Config (`NACK Stream CRD`) + Deployable Worker (`nats-platform-workers --mode=archiver`) |

### Wave 2: Platformisation of the Solution (Enterprise Messaging Product)

| Capability | Limitations of NATS | Design Proposed | Component / Build Type |
| --- | --- | --- | --- |
| **Subject, Stream & Consumer Registry** | Permissions/filters live in raw YAML/JWT strings; zero ownership lookup, dependency lineage, or cross-resource impact view. | Central Event Catalog (`DB + API/UI`) mapping `Team -> Account -> Subject -> Schema -> Stream -> Durable Workers` with dependency graph before any GitOps PR mutation. | Deployable Service + DB (`nats-platform-portal`) |
| **Message Contract Management** | Payloads are opaque `byte[]`; NATS routes on subjects without schema validation, allowing breaking producer changes. | Schema Registry (`Protobuf/JSON Schema/Avro`) bound to subjects in Catalog + CI `BACKWARD/FULL` compatibility checks + mandatory envelope headers (`schema-version`, `Nats-Msg-Id`). | Deployable Service + CI CLI (`nats-platform-portal`) |
| **Streaming Support & Golden SDKs** | Exposes ~30 raw JetStream knobs (`workqueue`, `maxAckPending`, `Priority Groups`); easy for app teams to misconfigure push/ephemeral anti-patterns. | Curated workload templates (*Work Queue*, *Event Log*, *KV State*, *Partitioned Pool*) + thin Platform SDKs enforcing durable pull, explicit `Ack/Nak`, `>1 MB` Claim-Check S3 helper, and LDM reconnects. | Client Libraries (`nats-platform-sdk` per language) |
| **DLQ & Poison-Message Redrive** | Only emits `MAX_DELIVERIES` advisory event; does not quarantine failed payloads or support replay. | Platform DLQ Router subscribing to `$JS.EVENT.ADVISORY.CONSUMER.MAX_DELIVERIES.>`, moving messages + error headers into `<account>-dlq` with audit-logged redrive CLI/UI. | Deployable Worker (`nats-platform-workers --mode=dlq`) + Portal Redrive UI |
| **Payload Security (Envelope Encryption)** | JetStream `.blk` files store raw message bytes unencrypted on PVC disk. | Optional client-side Field-Level / Envelope DEK Encryption (KMS/Vault-wrapped) inside Golden SDKs for regulated/PII small payloads + SSE-KMS & `sha256` Claim-Check for `>1 MB` blobs. | Client Libraries (`nats-platform-sdk`) |
| **Self-Service Portal & Console (Peek / Lag / Replay)** | `nats` CLI requires direct LB access and broad account privileges; no team-scoped read-only UI or PR generator. | SSO-authenticated Developer Portal compiling Catalog requests into validated GitOps PRs (`Wave 1` CRDs), plus team-scoped lag view, redacted `DIRECT.GET` peek, and audit-logged replay. | Deployable Web UI + API (`nats-platform-portal`) |
| **FinOps, Metering & Noisy-Neighbor Caps** | Surveyor exports raw Prometheus counters only; no team cost attribution or automated connection/storage abuse protection. | Metering pipeline joining Surveyor metrics with Registry ownership for team chargeback, `>80%` quota alerts, and per-user `max_connections` / slow-consumer SLO limits. | Portal API + `nats-surveyor` / Prometheus Rules |
