# NATS Account Platform Standards

SRE standards, quota validations, and onboarding translation rules for NATS accounts and NACK Account CRDs ([nats-values.yaml](../../deploy/k8s/nats/dev-values/nats-values.yaml), [01-default.account.yaml](../../deploy/k8s/nack/defaults/01-default.account.yaml)). Runtime steps live in [Account Operations](../operations/account.md).

> **Scope Isolation:** Account quotas and CRDs live here. Credentials and ACLs live in [User Standards](user.md); subject naming lives in [Subject Standards](subject.md).

---

## 1. Account Standards & Form-to-YAML Mapping

| Per-Node PVC | Broker `fileStore.maxSize` | 3-Node Allocatable (85%) | DEFAULT Baseline |
| --- | --- | --- | --- |
| 300Gi RWO SSD | 210Gi (70% of PVC; 30% WAL/compaction cushion) | ~178Gi (~191GB)/node (~575GB cluster) | 60GB/node (180GB cluster @ R=3) |

Triggered by [Account Onboarding Intake](../app-guides/onboarding/account-intake.md) (ACC-01 Create, ACC-02 Update Quota, ACC-03 Delete):

| Intake Ref & Field | Target File / Artifact | Target Field / Key | Validation & SRE Rule | Default |
| --- | --- | --- | --- | --- |
| F1: Account / Domain Name (ACC-01..03) | deploy/k8s/nats/dev-values/nats-values.yaml | `config.merge.accounts.<ACCOUNT>` | Uppercase snake-case (replace `-` with `_`, e.g., PAYMENTS_SANDBOX) | DEFAULT |
| F1: Account / Domain Name (ACC-01..03) | deploy/k8s/nack/tenants/`<account>`/account.yaml | `spec.name` | Matches `<ACCOUNT>` in nats-values.yaml | DEFAULT |
| F1: Account / Domain Name (ACC-01, ACC-03) | deploy/k8s/nack/tenants/`<account>`/account.yaml | `metadata.name` | Lowercase kebab-case (replace `_` with `-`, no -account suffix for tenant CRs; baseline uses default-account) | default-account |
| F1: Account / Domain Name (ACC-01, ACC-03) | nats-values.yaml, Secret/nats-auth-secret, Secret/`<account>`-platform-auth | `<account>-platform-user`, `NATS_<ACCOUNT_UPPER>_PLATFORM_PASSWORD`, `user` / `password` | Auto-provision NACK controller user and Secrets | default-platform-user |
| F4: Usable Retained Storage (GB) (ACC-01..02) | deploy/k8s/nats/dev-values/nats-values.yaml | `jetstream.max_file` | Usable GB x 3 unquoted (`<< 90GB >>`); `sum(all max_file / 3) <= 178Gi` (~131 GB usable/node or ~393 GB cluster `max_file` left after DEFAULT) | `<< 180GB >>` |
| F5: Expected Number of Streams (ACC-01..02) | deploy/k8s/nats/dev-values/nats-values.yaml | `jetstream.max_streams` | Bounded integer (Small 5, Default 10, Medium 25; never -1) | 10 |
| F6: Expected Total Consumers (ACC-01..02) | deploy/k8s/nats/dev-values/nats-values.yaml | `jetstream.max_consumers` | Bounded integer; `total max_consumers * 10.4 MB <= 75% GOMEMLIMIT` (2,400 MiB) | 50 |
| F2, F3, F7-F14: Governance & Sign-Offs | Request Ticket | Audit Log | Reuse (F7), VPC/file sign-offs (F8-F9), quota reason (F10), retired/stopped/delete sign-offs (F11-F14) | No YAML change |
| Platform-Fixed (Not on Form) | deploy/k8s/nats/dev-values/nats-values.yaml | `jetstream.max_memory` | Always 0 (disk-backed file streams only) | 0 |
| Platform-Fixed (Not on Form) | deploy/k8s/nack/tenants/`<account>`/account.yaml | `metadata.namespace`, `spec.servers`, `spec.user` | Always nats, `nats://nats-svc:4222`, and Secret keys `user` / `password` | nats / nats-svc:4222 |
| Platform-Fixed (Reserved) | deploy/k8s/nats/dev-values/nats-values.yaml | `config.merge.accounts.$SYS` | Reserved strictly for sys-user, cluster ops, and Surveyor | `$SYS` |

---

## 2. SRE Onboarding Review & Trigger Routing

### 2.1 Pre-Approval Guardrails
- Confirm genuine isolation need (F7) and Phase 1 boundary acceptances (F8, F9).
- Validate cluster disk ceiling (`sum(all max_file / 3) <= 178Gi`) and global consumer RAM (`<= 75% GOMEMLIMIT`).
- Enforce Phase 1 isolation (no cross-account exports/imports; allocate disjoint `<domain>.>` prefixes per [Subject Standards](subject.md)).

### 2.2 Action Routing & Handoff

| Form & Action | Pre-Condition Check | Cross-Resource Dependencies | Operations SOP | Completion Output |
| --- | --- | --- | --- | --- |
| ACC-01: Create Account | Section 2.1 passes; F4-F6 explicitly bounded | Triggers `<account>-platform-user` creation in [User Standards](user.md) before Account CRD readiness | [Account Create](../operations/account.md#21-create) | Confirm Account ID Ready to requester (never share platform-user credentials) |
| ACC-02: Update Account Quota | Requested F4-F6 do not undercut live usage; reason (F10) verified | None (`config.merge` quota update only) | [Account Update](../operations/account.md#22-update) | Confirm updated quota bounds to requester |
| ACC-03: Delete Account | F11-F14 signed off (zero workloads, irreversible loss accepted) | Dependent Consumers (CON-03) and Streams (STR-03) must retire first; triggers user cleanup in [User Standards](user.md) | [Account Delete](../operations/account.md#23-delete) | Confirm Account and associated user credentials removed |

---

## 3. Phase 1 Scope Boundary

- **Static Accounts Only:** Managed manually via nats-values.yaml and NACK Account CRDs (`--control-loop`); dynamic `nsc` NKey/JWT Security Controller and GitOps self-service are deferred to Phase 2 ([Scope](../scope.md)).
- **Cross-Account Exports / Imports:** Disabled in Phase 1 (deferred to Phase 2).
