# NATS Account Platform Standards

SRE and Platform Team design standards and pre-change validation rules for NATS accounts, JetStream capacity budgeting, and NACK Account CRDs ([nats-values.yaml](../../deploy/k8s/nats/dev-values/nats-values.yaml), [01-default.account.yaml](../../deploy/k8s/nack/defaults/01-default.account.yaml)). For runtime lifecycle steps, see [Account Operations](../operations/account.md).

> **Responsibility Isolation (Account vs User vs Subject):** This guide owns Account isolation, JetStream resource quotas (`max_memory`, `max_file`, `max_streams`, `max_consumers`), and NACK Account CRDs. Authentication and Authorization / SBAC permissions are owned by [User & Permissions Standards](user.md), and Subject namespace contracts are owned by [Subject Standards](subject.md).

---

## 1. Naming, Manifests & Ownership

| Artifact / Field | Platform Standard (Option A: Suffix-Free CR) | Default Example |
| --- | --- | --- |
| System Account | `$SYS` (reserved strictly for sys-user, cluster ops, and Surveyor) | `$SYS` |
| NATS Account (`spec.name`) | `<ACCOUNT>` (uppercase snake-case in nats-values.yaml) | DEFAULT |
| K8s Account CR (`metadata.name`) | `<account>` (lowercase domain slug; no -account suffix; namespace nats) | default |
| Tenant CRD File Path | deploy/k8s/nack/tenants/<account>/account.yaml | deploy/k8s/nack/defaults/01-default.account.yaml |
| Password Env Var & Secret Key | `NATS_<ACCOUNT_UPPER>_PLATFORM_PASSWORD` <- nats-auth-secret[`<account>-platform-password`] | `NATS_DEFAULT_PLATFORM_PASSWORD` / `platform-password` |
| NACK Auth Secret | Secret/<account>-platform-auth (keys: `user`, `password`) | default-platform-auth |
| Account Owner & NACK CRD | Deployment/nack binds via `<account>-platform-user` (see [User Standards](user.md)) | default / default-platform-user |

---

## 2. Phase 1 Design Standards & Validations

Every tenant account must declare explicit JetStream bounds in nats-values.yaml (never `-1` / unlimited):

| Tier / Component | Storage Bound | Notes / Relationship |
| --- | --- | --- |
| Per-Node Block PVC | 300Gi (separate PV quota) | Dedicated RWO SSD per broker pod |
| Broker `fileStore.maxSize` | 210Gi per node | 70% of PVC (30% cushion for Raft WAL, snapshots, compaction) |
| 3-Node Cluster Capacity | 3 x 210Gi = 630Gi | ~540GB / ~178Gi/node allocatable at 85% ceiling |
| Baseline DEFAULT Quota | `max_file: << 180GB >>` | 60GB/node @ R=3; contains baseline DEFAULT_EVENTS stream (256MiB) |

| Quota Field | Phase 1 Default (DEFAULT) | Platform Validation Rule | Rationale |
| --- | --- | --- | --- |
| `max_memory` | 0 | Must stay 0 unless explicit memory-stream exception is approved. | Forces durable streams onto PVC disk instead of broker Go heap. |
| `max_file` | `<< 180GB >>` (60GB/node @ R=3) | `sum(all accounts max_file / 3) <= fileStore.maxSize * 0.85` (~178Gi allocatable across 210Gi/node). | Prevents overcommitting physical PVC capacity across R=3 replicas. |
| `max_streams` | 10 | Size per tenant tier (Small 5, Default 10, Medium 25). | Caps open file descriptors (~2 FDs/stream) and Raft metadata. |
| `max_consumers` | 50 | Keep `total max_consumers * 10.4 MB <= 75% GOMEMLIMIT`; stay well below NATS 2.15 cap of 1,000/stream. | Bounds Meta/Stream Leader RAM overhead and prevents consumer sprawl. |

---

## 3. Guidelines & Guardrails

- **Account Creation Order:** Provision Secrets (nats-auth-secret + `<account>-platform-auth`) -> add `container.env` and `config.merge.accounts.<ACCOUNT>` in nats-values.yaml -> `helm upgrade` -> apply account.yaml (Ready=True) before any Stream or Consumer.
- **Decommissioning Order:** Always delete NACK Consumer -> Stream -> Account CRs before removing the account from nats-values.yaml so JetStream streams clean up and NACK never crash-loops on revoked credentials.
- **No Unbounded Cross-Account Sharing:** Keep accounts isolated in Phase 1; cross-account exports/imports require explicit contract review.
- **Disjoint Subject Ownership:** Allocate one clear domain subject prefix per account (`<domain>.>`) per [Subject Standards](subject.md) before granting `publish.allow` rules in [User Standards](user.md).

---

## 4. SRE Onboarding Review & Provisioning Workflow

### 4.1 Intake Triggers & Pre-Approval Gate

Triggered by a submitted request from [Account Onboarding Intake](../app-guides/onboarding/account-intake.md) using Form ID ACC-01 (Create Account), ACC-02 (Update Account Quota), or ACC-03 (Delete Account). Validate every check before provisioning:

1. **Reuse Check (ACC-01 / F7):** Confirm genuine domain isolation is required instead of joining an existing Account or the DEFAULT sandbox.
2. **Cluster Disk Capacity (ACC-01 & ACC-02 / F4):** Verify `sum(all accounts max_file / 3) <= 178Gi` (85% of 210Gi `fileStore.maxSize`, ~191 GB usable total across nodes; DEFAULT reserves 60GB/node, leaving ~131 GB usable headroom before expanding PVCs).
3. **Consumer RAM Ceiling (ACC-01 & ACC-02 / F6):** Verify `sum(all accounts max_consumers) * 10.4 MB <= 75% GOMEMLIMIT` (2,400 MiB).
4. **Phase 1 Boundary Sign-Offs (ACC-01 / F8, F9):** Confirm VPC plaintext non-PII compliance (F8) and disk-backed storage / no cross-account export-import acceptance (F9).
5. **Action-Specific Guardrails:**
   - **ACC-02 (Update Quota):** Run `nats account info` and confirm requested quotas (F4-F6) do not undercut existing live stream or consumer usage; verify business reason (F10).
   - **ACC-03 (Delete Account):** Confirm zero Consumers, Streams, and App Users remain (F11), workloads are scaled to zero (F12), and irreversible deletion sign-off (F13, F14) is recorded.

### 4.2 App Form to YAML & CRD Translation

Translate App Team form inputs directly into [nats-values.yaml](../../deploy/k8s/nats/dev-values/nats-values.yaml) (`config.merge.accounts`) and deploy/k8s/nack/tenants/<account>/account.yaml (`jetstream.nats.io/v1beta2` Account):

| Field ID | App Form Field Name | Forms Used | SRE Translation / Rule | Target YAML / CRD Field |
| --- | --- | --- | --- | --- |
| F1 | Account / Domain Name | ACC-01, ACC-02, ACC-03 | Derive uppercase snake-case `<ACCOUNT>` (replace `-` with `_`, e.g., PAYMENTS or PAYMENTS_SANDBOX) | `config.merge.accounts.<ACCOUNT>` and `Account` `spec.name` |
| F1 | Account / Domain Name | ACC-01, ACC-03 | Derive lowercase kebab-case `<account>` (replace `_` with `-`, e.g., payments or payments-sandbox) | `Account` `metadata.name` and path tenants/<account>/account.yaml |
| F1 | Account / Domain Name | ACC-01, ACC-03 | Auto-provision `<account>-platform-user` for NACK | `config.merge.accounts.<ACCOUNT>.users` + Secret/<account>-platform-auth |
| F4 | Usable Retained Storage (GB) | ACC-01, ACC-02 | Multiply usable GB by 3 for R=3 (`<< 90GB >>`; must wrap in `<< ... >>` unquoted) | `config.merge.accounts.<ACCOUNT>.jetstream.max_file` |
| F5 | Expected Number of Streams | ACC-01, ACC-02 | Direct integer limit | `config.merge.accounts.<ACCOUNT>.jetstream.max_streams` |
| F6 | Expected Total Consumers | ACC-01, ACC-02 | Direct integer limit | `config.merge.accounts.<ACCOUNT>.jetstream.max_consumers` |
| F2, F3, F7-F14 | Governance, Contact & Sign-Off Fields | ACC-01, ACC-02, ACC-03 | Recorded in ticket approval & audit trail | No YAML or CRD field |
| Platform-Fixed | *(Not on App Form)* | All | Always 0 (disk-backed streams only) | `config.merge.accounts.<ACCOUNT>.jetstream.max_memory` |
| Platform-Fixed | *(Not on App Form)* | ACC-01 | Always nats, `nats://nats-svc:4222`, and keys `user` / `password` | `Account` `metadata.namespace`, `spec.servers`, `spec.user` |

### 4.3 Fulfillment Execution

Execute manually from Git-tracked manifests in [Account Operations](../operations/account.md):

- **Create Account (ACC-01):** Add quota block in nats-values.yaml -> provision `<account>-platform-user` and Secrets via [User Create](../operations/user.md#21-create) -> `helm upgrade nats` (sequential pod roll for new `container.env` secret key) -> `kubectl apply` account.yaml (Ready=True) -> confirm Account ID back to requester so they can proceed to User/Stream onboarding (never share `<account>-platform-user` credentials).
- **Update Account Quota (ACC-02):** Update `jetstream` bounds in nats-values.yaml -> `helm upgrade nats` (SIGHUP zero-downtime live reload) -> verify via `nats account info`.
- **Delete Account (ACC-03):** Confirm all Consumer and Stream CRs are deleted -> `kubectl delete` account.yaml -> clean up `<account>-platform-user` (and any remaining tenant users), Secrets, and env vars via [User Delete](../operations/user.md#23-delete) -> remove `accounts.<ACCOUNT>` from nats-values.yaml -> `helm upgrade nats`.

---

## 5. Phase 1 Scope Boundary

- **Static Accounts Only:** Accounts are managed manually via nats-values.yaml + NACK Account CRDs (`--control-loop`); dynamic `nsc` Operator/JWT resolvers and automated GitOps/self-service provisioning are deferred to Phase 2 ([Scope](../scope.md)).
- **Cross-Account Exports / Imports:** Disabled in Phase 1 (deferred to Phase 2).
