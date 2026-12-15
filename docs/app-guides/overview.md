# Application Developer Guide

Platform guidance for microservice teams building on the Phase 1 shared Kubernetes NATS cluster. Assumes familiarity with Core NATS and JetStream concepts; focuses strictly on **what this platform enables, enforces, and blocks**.

---

## 1. Developer Journey & Documentation Map

| Stage | Guide | Purpose |
| --- | --- | --- |
| 1. Scope & Guardrails | This guide | Phase 1 supported vs excluded capabilities and platform boundaries |
| 2. Local Testing | [Local Setup Guide](local-setup.md) | Standalone sandbox loop vs 4-node KIND RBAC/NACK parity |
| 3. Resource Onboarding | [Application Onboarding Guide](onboarding/overview.md) | Request forms for Accounts (`ACC`), Streams (`STR`), Consumers (`CON`), and Users (`USR`) |
| 4. Subject Rules | [Subject Design & Platform Standards](../platform-guides/subject.md) | Mandatory `<domain>.<entity>.<action>` naming enforced on every request |
| 5. Client Config & Auth | [Client Setup Guide](client-setup.md) | Pinned SDKs, Secret auth, endpoints, and platform-enforced client options |
| 6. Consumer Standard | [Consumer Guide](consumer-guide.md) | Recommended Durable Pull, `AckExplicit`, and failure/no-DLQ handling |

---

## 2. Phase 1 Platform Capability Matrix

| Capability | Phase 1 Status | Platform Constraint / Enforcement |
| --- | --- | --- |
| **Core NATS (Pub/Sub, Queue Groups)** | Enabled | At-most-once in-memory routing; `max_payload: 1MB`; concrete publish subjects only |
| **Core NATS (Request-Reply)** | Enabled | `_INBOX.>` subscribe is granted automatically; **responders** must declare reply subjects in `USR-01/02` (`F7`) to receive `_INBOX.>` publish permission |
| **JetStream Streams** | Enabled (SRE-Managed) | Disk-backed `file` storage, `R=3`, `discard: old`, provisioned via `STR-01` ([Stream Standards](../platform-guides/stream.md)); optional `Nats-TTL` (`allowMsgTtl`) and `DIRECT.GET` (`allowDirect`) require explicit opt-in |
| **JetStream Consumers** | Enabled (SRE-Managed) | **Durable Pull (`AckExplicit`) ONLY** via `CON-01`; shared consumer per worker pool; finite `maxDeliver` (`3 - 10`) |
| **App-Side Stream / Consumer DDL** | **Blocked (RBAC)** | `CreateStream`, `UpdateStream`, `CreateConsumer`, `OrderedConsumer`, Push `deliverSubject`, and `StreamNames`/`ConsumerNames` return `Permissions Violation` |
| **Automated DLQ & Replay UI** | **Not Available** | Broker emits `MAX_DELIVERIES` advisories only; app handlers must `Term()` poison messages and alert/handle failures ([Consumer Guide](consumer-guide.md)) |
| **KV Store & Object Store** | **Deferred / Not Standard** | Phase 1 CRDs and onboarding focus on Core NATS and Stream/Consumer workloads |
| **TLS / mTLS & JWT / NKey Auth** | **Deferred (Phase 2)** | Plaintext `nats://` inside private VPC with K8s Secret username/password auth ([Client Setup](client-setup.md)) |
| **Backup, Restore & DR** | **Deferred (Phase 2)** | `R=3` survives 1 broker loss; deleted streams/data/secrets have no automated restore ([Scope](../scope.md)) |
| **Multi-Cluster / Gateways / Leaf Nodes / `jsDomain`** | **Excluded** | Single 3-node cluster per environment |

---

## 3. Core Platform Guardrails for Application Teams

- **Account & Subject Isolation:** Use `DEFAULT` for Dev smoke tests or request a domain Account (`ACC-01`) for independent JetStream quota isolation. Omit environment, region, account, and entity IDs from subjects ([Subject Standards](../platform-guides/subject.md)).
- **Plaintext VPC Payload Rule:** Because Phase 1 runs plaintext `nats://` inside the VPC boundary, do not publish unencrypted PII, PCI, or regulated data unless encrypted by the sending application.
- **1 MB Payload Ceiling:** Server enforces `max_payload: 1MB`. Offload larger blobs to object storage (S3) and publish references.
- **Pre-Provisioned Execution Order:** Core NATS services start after `USR-01`. JetStream Publishers wait for `STR-01 -> USR-01/02`. JetStream Consumers wait for `STR-01 -> CON-01 -> USR-01/02` ([Onboarding Order](onboarding/overview.md#strict-execution--decommissioning-order)).
