# NATS Account & Subject Hierarchy Platform Standards

SRE and Platform Team design standards and pre-change validation rules for NATS accounts, JetStream capacity budgeting, NACK `Account` CRDs, and account-level subject namespace naming ([nats-values.yaml](../../deploy/k8s/nats/dev-values/nats-values.yaml), [01-default.account.yaml](../../deploy/k8s/nack/defaults/01-default.account.yaml)). For runtime lifecycle steps, see [Account Operations](../operations/account.md).

> **Responsibility Isolation (`Account` vs `User`)**: This guide owns **Account Isolation, JetStream Resource Quotas (`max_memory`, `max_file`, `max_streams`, `max_consumers`), NACK `Account` CRDs, and Subject Namespace Contracts (`Section 5`)**. All **Authentication (`Secret`, `container.env`, CLI contexts) and Authorization / SBAC Permissions (`allow` / `deny` ACLs)** are owned exclusively by [User & Permissions Standards](user.md).

---

## 1. Naming, Manifests & Ownership

| Artifact / Field | Platform Standard (Option A: Suffix-Free CR) | Default Example |
| --- | --- | --- |
| **System Account** | `$SYS` (reserved strictly for `sys-user`, cluster ops, and Surveyor) | `$SYS` |
| **NATS Account (`spec.name`)** | `<ACCOUNT>` (`UPPERCASE_SNAKE_CASE` in `nats-values.yaml`) | `DEFAULT` |
| **K8s `Account` CR (`metadata.name`)** | `<account>` (lowercase domain slug; no `-account` suffix; `namespace: nats`) | `default` |
| **Tenant CRD File Path** | `deploy/k8s/nack/tenants/<account>/account.yaml` (defaults: `01-default.account.yaml`) | `deploy/k8s/nack/defaults/01-default.account.yaml` |
| **Password Env Var & Secret Key** | `NATS_<ACCOUNT_UPPER>_PLATFORM_PASSWORD` <- `nats-auth-secret[<account>-platform-password]` | `NATS_DEFAULT_PLATFORM_PASSWORD` / `platform-password` |
| **NACK Auth Secret** | `Secret/<account>-platform-auth` (`user`, `password` keys) | `default-platform-auth` |
| **Account Owner & NACK CRD** | `Deployment/nack` binds via `<account>-platform-user` (see [User Standards](user.md) for credentials/ACLs) | `default` / `default-platform-user` |

---

## 2. Phase 1 Design Standards & Validations

Every tenant account **must** declare explicit JetStream bounds in `nats-values.yaml` (`never -1 / unlimited`):

```text
Per-Node Block PVC (separate PV quota): 300Gi
  |-- fileStore.maxSize: 210Gi (70% of PVC; 30% cushion for Raft WAL, snapshots, compaction)
  |-- 3-Node Cluster Capacity: 3 x 210Gi = 630Gi (up to ~540GB / ~178Gi/node allocatable @ 85%)
        |-- Account DEFAULT max_file: 180GB (= 60GB/node @ R3, baseline quota)
              |-- Default DEFAULT_EVENTS stream (maxBytes: 256MiB portable; fits inside max_file)
```

| Quota Field | Phase 1 Default (`DEFAULT`) | Platform Validation Rule | Rationale |
| --- | --- | --- | --- |
| `max_memory` | `0` | Must stay `0` unless explicit memory-stream exception is approved. | Forces durable streams onto PVC disk instead of broker Go heap. |
| `max_file` | `<< 180GB >>` (`60GB`/node @ `R=3`) | **`sum(all accounts max_file / 3) <= fileStore.maxSize * 0.85`** (`~178Gi` allocatable across `210Gi`/node). | Prevents overcommitting physical PVC capacity across `R=3` replicas. |
| `max_streams` | `10` | Size per tenant tier (Small `5`, Default `10`, Medium `25`). | Caps open file descriptors (`~2` FDs/stream) and Raft metadata. |
| `max_consumers` | `50` | Keep **`total max_consumers * 10.4 MB <= 75% GOMEMLIMIT`**; stay well below NATS `2.15` default cap of `1,000`/stream. | Bounds Meta/Stream Leader RAM overhead and prevents consumer sprawl. |

---

## 3. Guidelines & Guardrails

- **Account Creation Order**: Provision Secrets (`nats-auth-secret` + `<account>-platform-auth`) -> add `container.env` and `config.merge.accounts.<ACCOUNT>` in `nats-values.yaml` -> `helm upgrade` -> apply `account.yaml` (`Ready=True`) before any `Stream` or `Consumer`.
- **Decommissioning Order**: Always delete NACK `Consumer` -> `Stream` -> `Account` CRs **before** removing the account from `nats-values.yaml` so JetStream streams clean up and NACK never crash-loops on revoked credentials.
- **No Unbounded Cross-Account Sharing**: Keep accounts isolated in Phase 1; cross-account exports/imports require explicit contract review.
- **Disjoint Subject Ownership**: Allocate one clear root subject prefix (`<account>.>` or domain prefix) per account before granting `publish.allow` rules.

---

## 4. Phase 1 Scope Boundary

- **Static `nats.conf` Accounts Only**: Accounts are managed manually via `nats-values.yaml` + NACK `Account` CRDs (`--control-loop`); dynamic `nsc` Operator/JWT resolvers and automated GitOps/self-service provisioning are deferred to Phase 2 ([Scope](../scope.md)).
- **Cross-Account Exports / Imports**: Disabled in Phase 1 (deferred to Phase 2).

---

## 5. Subject Hierarchy Reference

In NATS, subject strings define routing and JetStream stream filters (access-control `allow`/`deny` rules for those subjects live separately in [User & Permissions Standards](user.md)). Validate every tenant subject namespace against these hierarchy rules before provisioning Streams or requesting ACLs:

1. **Choose One Primary Hierarchy Pattern per Domain**:
   - **Namespace-First (Recommended for microservices)**: `<domain>.<region-or-env>.<entity>.<event-or-action>` (e.g., `payments.orders.created`, `default.events`). Aligns directly with team-owned Streams and ACLs (`payments.>`).
   - **Identifier-First (Multi-tenant / device streams)**: `<tenant>.<resource>.<action>` (e.g., `tenant-a.ledger.posted`). Isolates data cleanly per tenant prefix.
2. **General to Specific Ordering**: Put broad domain/service tokens on the left and specific entity/action tokens on the right so `*` and `>` wildcards filter cleanly for Streams and `subscribe.allow`.
3. **Lowercase Kebab-Case Only**: Use strictly `[a-z0-9-]` tokens, never mixed case (`orders.Created`) or underscores (`order_created`).
4. **Bound Token Depth**: Target `2 - 5` tokens per subject and never exceed `8` tokens.
5. **Reserved Prefixes**: Never start application subjects with `$` or `_` (reserved for NATS `$SYS`, `$JS`, and `_INBOX`).
6. **No High-Cardinality IDs in Subjects**: Never embed UUIDs, correlation IDs, timestamps, or customer emails in subjects (`~313 B`/subject trie bloat and cache thrashing). **Put IDs in NATS message headers instead.**
