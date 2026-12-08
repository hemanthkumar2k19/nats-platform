# NATS Account & Subject Hierarchy Platform Standards

SRE and Platform Team design standards and pre-change validation rules for NATS accounts, JetStream capacity budgeting, NACK `Account` CRDs, and subject naming ([nats-values.yaml](../../deploy/k8s/nats/dev-values/nats-values.yaml), [01-account.yaml](../../deploy/k8s/nack/defaults/01-account.yaml)). For runtime lifecycle steps, see [Account Operations](../operations/account.md).

---

## 1. Naming & Account Structure

| Resource / Parameter | Platform Standard | Default Example |
| --- | --- | --- |
| **System Account** | `$SYS` (reserved strictly for `sys-user`, cluster telemetry & Surveyor) | `$SYS` |
| **Tenant Account Name** | `UPPERCASE_SNAKE_CASE` in `nats-values.yaml` (`config.merge.accounts`) | `DEFAULT` |
| **NACK `Account` CR** | `<account>-account` in `namespace: nats`, `-crd-connect` mode | `default-account` (`spec.name: DEFAULT`) |
| **NACK Auth Secret** | `<account>-platform-auth` (`user`, `password` keys) | `default-platform-auth` |
| **Baseline Users per Account** | Minimum `<account>-platform-user` + least-privilege `<account>-app-user` | `default-platform-user`, `default-app-user` |

---

## 2. Account Quota Standards & Validation (`R=3` Accounting)

Every tenant account **must** declare explicit JetStream bounds in `nats-values.yaml` (`never -1 / unlimited`):

```text
Per-Node Block PVC (separate PV quota): 300Gi
  |-- fileStore.maxSize: 210Gi (70% of PVC; 30% cushion for Raft WAL, snapshots, compaction)
  |-- 3-Node Cluster Capacity: 3 x 210Gi = 630Gi (up to ~540GB / ~178Gi/node allocatable @ 85%)
        |-- Account DEFAULT max_file: 180GB (= 60GB/node @ R3, baseline quota)
              |-- Default DEFAULT_STREAM (maxBytes: 256MiB portable; sized inside account max_file)
```

| Quota Field | Phase 1 Default (`DEFAULT`) | Platform Validation Rule | Rationale |
| --- | --- | --- | --- |
| `max_memory` | `0` | Must stay `0` unless explicit memory-stream exception is approved. | Forces durable JetStream streams onto PVC disk instead of broker Go heap. |
| `max_file` | `<< 180GB >>` (`60GB`/node @ `R=3`) | **`sum(all accounts max_file / 3) <= fileStore.maxSize * 0.85`** (`~178Gi` allocatable across `210Gi`/node). | Prevents overcommitting physical PVC capacity across `R=3` replicas. |
| `max_streams` | `10` | Size per tenant tier (Phase 1 tiers: Small `5`, Default `10`, Medium `25`). | Caps open file descriptors (`~2` FDs/stream) and Raft stream metadata. |
| `max_consumers` | `50` | Keep **`total max_consumers * 10.4 MB <= 75% GOMEMLIMIT`**; stay well below NATS `2.15` safety default of `1,000`/stream. | Bounds Meta/Stream Leader RAM overhead and prevents consumer sprawl. |

---

## 3. Subject Hierarchy Standards (NATS Design Best Practices)

In NATS, subjects double as routing keys, RBAC authorization scopes ([User Guide](user.md)), and JetStream stream filters. Validate every new account/service subject namespace against these rules before adding ACLs or Streams:

1. **Choose One Primary Hierarchy Pattern per Domain**:
   - **Namespace-First (Recommended for microservices)**: `<domain>.<region-or-env>.<entity>.<event-or-action>` (e.g., `payments.orders.created`, `default.events`). Aligns directly with team-owned Streams and ACLs (`payments.>`).
   - **Identifier-First (Multi-tenant / device streams)**: `<tenant>.<resource>.<action>` (e.g., `tenant-a.ledger.posted`). Isolates data cleanly per tenant prefix.
2. **General to Specific Ordering**: Put broad domain/service tokens on the left and specific entity/action tokens on the right so `*` and `>` wildcards filter cleanly for Streams and `subscribe.allow` rules.
3. **Lowercase Kebab-Case Only**: Use strictly lowercase alphanumeric tokens and hyphens (`[a-z0-9-]`), never mixed case (`orders.Created`) or flat underscores (`order_created`).
4. **Bound Token Depth**: Target `2 - 5` tokens per subject and never exceed `8` tokens (deep subjects indicate payload attributes are leaking into the routing key).
5. **Reserved Prefixes**: Never start application subjects with `$` or `_` (reserved for NATS `$SYS`, `$JS`, and `_INBOX`).
6. **No High-Cardinality IDs in Subjects (Anti-Pattern)**: Never embed UUIDs, correlation IDs, request IDs, timestamps, or customer emails in subjects -- doing so bloats server subscription tries (`~313 B`/subject) and thrashes routing caches. **Put correlation/entity IDs in NATS message headers instead.**

---

## 4. Guidelines & Guardrails

- **Account Creation Order**: Provision Secrets (`nats-auth-secret` + `<account>-platform-auth`) -> add `container.env` and `config.merge.accounts.<ACCOUNT>` in `nats-values.yaml` -> `helm upgrade` -> apply `<account>-account` CR (`Ready=True`) before any `Stream` or `Consumer`.
- **Decommissioning Order**: Always delete NACK `Consumer` -> `Stream` -> `Account` CRs **before** removing the account from `nats-values.yaml` so JetStream streams are cleaned up and NACK never crash-loops on stale credentials.
- **No Unbounded Cross-Account Exports/Imports in Phase 1**: Keep accounts strictly isolated without shared exports/imports until multi-team service integration requires explicit contract design.
