# NATS Account Platform Standards

SRE standards, quota validations, and onboarding translation rules for NATS accounts and NACK Account CRDs ([nats-values.yaml](../../deploy/k8s/nats/dev-values/nats-values.yaml), [01-default.account.yaml](../../deploy/k8s/nack/defaults/01-default.account.yaml)). Runtime commands live in [Account Operations](../operations/account.md).

> **Scope Isolation:** Account quotas and CRDs live here. Credentials and ACLs live in [User Standards](user.md); subject naming lives in [Subject Standards](subject.md).

---

## 1. Account Standards & Form-to-YAML Mapping

| Per-Node PVC | Broker `fileStore.maxSize` | 3-Node Allocatable (85%) | DEFAULT Baseline |
| --- | --- | --- | --- |
| 300Gi RWO SSD | 210Gi (70% of PVC; 30% WAL/compaction cushion) | ~178Gi/node (~540GB cluster) | 60GB/node (180GB cluster @ R=3) |

Triggered by [Account Onboarding Intake](../app-guides/onboarding/account-intake.md) (ACC-01 Create, ACC-02 Update Quota, ACC-03 Delete):

| Intake Ref & Field | Target YAML / CRD Field | Naming, Validation & SRE Rule | Default (DEFAULT) |
| --- | --- | --- | --- |
| F1: Account / Domain Name (ACC-01..03) | `config.merge.accounts.<ACCOUNT>`, `Account` `spec.name` | Uppercase snake-case (`-` -> `_`, e.g., PAYMENTS or PAYMENTS_SANDBOX) | DEFAULT |
| F1: Account / Domain Name (ACC-01, ACC-03) | `Account` `metadata.name`, tenants/<account>/account.yaml | Lowercase kebab-case (`_` -> `-`, namespace nats; no -account suffix) | default |
| F1: Account / Domain Name (ACC-01, ACC-03) | `<account>-platform-user`, Secret/`<account>-platform-auth` | Auto-provision NACK user (keys `user`, `password`; env `NATS_<ACCOUNT_UPPER>_PLATFORM_PASSWORD`) | default-platform-user |
| F4: Usable Retained Storage (GB) (ACC-01..02) | `jetstream.max_file` (nats-values.yaml) | Usable GB x 3 wrapped unquoted (`<< 90GB >>`); `sum(all max_file / 3) <= 178Gi` (~131 GB left after DEFAULT) | `<< 180GB >>` |
| F5: Expected Number of Streams (ACC-01..02) | `jetstream.max_streams` (nats-values.yaml) | Bounded integer (Small 5, Default 10, Medium 25); never -1 | 10 |
| F6: Expected Total Consumers (ACC-01..02) | `jetstream.max_consumers` (nats-values.yaml) | Bounded integer; `total max_consumers * 10.4 MB <= 75% GOMEMLIMIT` (2,400 MiB) | 50 |
| F2, F3, F7-F14: Governance & Sign-Offs | Request Ticket & Audit Log | Reuse check (F7), VPC/file sign-offs (F8-F9), quota reason (F10), zero-deps/stopped/delete sign-offs (F11-F14) | No YAML field |
| Platform-Fixed (Not on Form) | `jetstream.max_memory` (nats-values.yaml) | Always 0 (disk-backed file streams only) | 0 |
| Platform-Fixed (Not on Form) | `Account` `metadata.namespace`, `spec.servers`, `spec.user` | Always nats, `nats://nats-svc:4222`, and keys `user` / `password` (`Secret/<account>-platform-auth`) | nats / nats-svc:4222 |
| Platform-Fixed (Reserved) | `$SYS` account | Reserved strictly for sys-user, cluster ops, and Surveyor | `$SYS` |

---

## 2. SRE Provisioning Workflow & Guardrails

Verify Section 1 math and sign-offs, confirm cross-account isolation (no sharing in Phase 1), and allocate disjoint `<domain>.>` prefixes per [Subject Standards](subject.md). Execute in [Account Operations](../operations/account.md):

- **ACC-01 (Create):** Add quota block in nats-values.yaml -> provision `<account>-platform-user` via [User Create](../operations/user.md#21-create) -> `helm upgrade nats` (rolling restart for new `container.env` secret key) -> `kubectl apply` account.yaml (Ready=True) before any Stream or Consumer -> confirm Account ID to requester (never share platform-user credentials).
- **ACC-02 (Update Quota):** Check `nats account info` (do not undercut live usage) -> update `jetstream` bounds -> `helm upgrade nats` (SIGHUP live reload) -> verify `nats account info`.
- **ACC-03 (Delete):** Delete NACK Consumer -> Stream -> Account CRs before removing `<account>-platform-user` (via [User Delete](../operations/user.md#23-delete)) and `accounts.<ACCOUNT>` from nats-values.yaml so NACK never crash-loops on revoked credentials.

---

## 3. Phase 1 Scope Boundary

- **Static Accounts Only:** Managed manually via nats-values.yaml and NACK Account CRDs (`--control-loop`); dynamic `nsc` NKey/JWT Security Controller and GitOps self-service are deferred to Phase 2 ([Scope](../scope.md)).
- **Cross-Account Exports / Imports:** Disabled in Phase 1 (deferred to Phase 2).
