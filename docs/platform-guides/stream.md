# NATS Stream Platform Standards

Single authoritative guide for **Platform SRE** and **Application Teams** defining JetStream stream boundaries, design anti-patterns, CRD defaults, and onboarding translation rules for NACK-managed streams ([03-default-events.stream.yaml](../../deploy/k8s/nack/defaults/03-default-events.stream.yaml)). Runtime commands live in [Stream Operations](../operations/stream.md).

> **Stream Boundary Principle:** Subjects define the routing namespace, Streams define the persistence and blast-radius boundary, and Consumers define per-application read state. Create the minimum number of Streams needed -- share compatible Streams across services with multiple Consumers ([Consumer Standards](consumer.md)).

---

## 1. Stream Standards & Form-to-YAML Mapping

### 1.1 CRD Standards & Form Translation (STR-01..03)

Triggered by [Stream Onboarding Intake](../app-guides/onboarding/stream-intake.md) into deploy/k8s/nack/tenants/`<account>`/streams/`<stream>`.yaml (`jetstream.nats.io/v1beta2` Stream, reconciled by Deployment/nack `--control-loop` 15s, CLI context `nats-<account>-platform-user-ctx`):

| Intake Ref & Field | Target CRD Field | Validation, Conversion & Rationale | Default Example |
| --- | --- | --- | --- |
| F1: Account Name (STR-01..03) | `spec.account`, tenants/`<account>`/streams/ | Convert Account ID to lowercase kebab-case `<account>` CR `metadata.name` (must be Ready=True) | default |
| F2: Stream Name (STR-01..03) | `spec.name`, `metadata.name`, `<stream>`.yaml | Uppercase `<STREAM>` + lowercase kebab `<stream>` (no -stream suffix; immutable) | DEFAULT_EVENTS / default-events |
| F4: Captured Subject Filter(s) (STR-01..02) | `spec.subjects[]` | Validated per [Subject Standards](subject.md#11-naming-wildcard-versioning--form-enforcement-rules); must stay disjoint inside Account | `["default.*"]` |
| F5: Stream Purpose / Description (STR-01) | `spec.description` | Optional brief description string | - |
| F7: Retention Policy (STR-01..02) | `spec.retention` | limits (default), workqueue, or interest (with SRE review) | limits |
| F8: Max Retention Duration (STR-01..02) | `spec.maxAge` | Explicitly bounded duration (never -1) | 72h |
| F9: Max Retained Storage (STR-01..02) | `spec.maxBytes` | Convert GB/GiB to integer bytes (e.g., 1GiB -> 1073741824); `sum(all streams maxBytes * 3) <= Account max_file` | 268435456 (256MiB) |
| F10: Max Message Count (STR-01..02) | `spec.maxMsgs` | Explicitly bounded integer alongside `maxBytes` | 10000 |
| F11: Max Payload Size (STR-01..02) | `spec.maxMsgSize` | Integer bytes <= 1048576 (or -1 to inherit 1MB server cap) | -1 |
| F12: Deduplication Window (STR-01..02) | `spec.duplicateWindow` | Keep short (1s - 2m); dedup state sits in Stream Leader RAM for full window | 2m |
| F13: Direct Replica Read Needed (STR-01..02) | `spec.allowDirect` | Yes -> true; No -> false | false |
| F14: Per-Message TTL Needed (STR-01..02) | `spec.allowMsgTtl` | Yes -> true; No -> false | false |
| F3, F6, F15-F20: Governance & Sign-Offs | Audit Log / Review | Reuse check (F6), storage/no-backup sign-offs (F15, F18-F20), limit pruning sign-off (F16), reason (F17) | No CRD field |
| Platform-Fixed (Not on Form) | `metadata.namespace`, `storage`, `replicas`, `discard`, `maxConsumers` | Always nats, file (immutable), 3 (R=3), old, -1 (bounded by Account `max_consumers` < 1,000/stream) | nats / file / 3 / old / -1 |

### 1.2 Reuse vs Create Decision Criteria

Default to **reusing an existing compatible Stream** in the same Account and adding a Consumer (CON-01). Only create a separate Stream when a workload introduces at least one isolation trigger below:

| Separation Trigger | Reuse Existing Stream When | Create a New Stream When |
| --- | --- | --- |
| Retention & Lifecycle | Subjects share `retention` (limits vs workqueue/interest) and compatible `maxAge` / `maxBytes` | One workload needs 24h recovery while another requires 7d-30d retention or workqueue removal |
| Workload & Volume | Traffic rates and payload sizes fit shared `maxBytes` without starving other subjects | High-throughput bursts would trigger `discard: old` eviction of lower-volume critical events |
| Operational Blast Radius | Subjects can be purged, sealed, tightened, or deleted together safely | Workloads require independent purge/delete/config lifecycle without risking unrelated domains |
| Consumer Read Impact | Multiple services consume the same data with separate filterSubjects/acks (add Consumers, not Streams) | Heavy full-stream replays or extreme Consumer churn would disrupt latency-sensitive consumers |

### 1.3 Design Anti-Patterns

| Anti-Pattern | Problem / Operational Impact | Correct Phase 1 Pattern |
| --- | --- | --- |
| Catch-All Stream | Couples unrelated retention, mixes high/low volume, widens purge/delete blast radius | Split Streams by compatible retention, TPS, and lifecycle boundary |
| One Stream per Subject or per App | Stream proliferation wastes FDs and Raft meta groups and multiplies CRDs | Group compatible domain subjects (`payments.order.*`) inside one domain Stream |
| Grouping by Subject Prefix Only | Similar names do not guarantee compatible TPS or retention | Group by compatible retention and workload profile first |
| Splitting Streams for Consumer Needs | Fragments persistence when services only need separate filters, start positions, or ackWait | Share one compatible Stream with multiple independent Durable Consumers |

---

## 2. SRE Provisioning Workflow & Guardrails

- **Operational Guardrails:** Shard streams before hitting ~7,000 writes/s or ~10,000 ACKs/s on one Raft group; never permanently mutate streams via `nats stream add/edit` because NACK `--control-loop` (15s) reconciles from Git-applied YAML; R=3 lets NATS 2.15 move replicas cleanly during maintenance (`evacuate` / `peer-remove`).
- **Pre-Approval Gate:** Verify Reuse vs Create (1.2), Account `max_streams` and `maxBytes * 3 <= remaining max_file`, disjoint `spec.subjects` (`nats stream ls` + Section 1.1), and explicit bounded limits.
- **Execution in [Stream Operations](../operations/stream.md):**
  - **STR-01 (Create):** `kubectl apply` streams/`<stream>`.yaml (2.1 Create -> Ready=True -> verify R=3 via `nats stream info`) -> proceed to Consumer (CON-01) or User (USR-01/02).
  - **STR-02 (Update):** Reject renames (F2) or storage changes (require new STR-01 + app migration); confirm pruning sign-off (F16) before tightening limits; apply mutable edits via 2.2 Update.
  - **STR-03 (Delete):** Delete all bound Consumers first (CON-03 / [Consumer Delete](../operations/consumer.md#23-delete)) -> confirm publishers stopped & irreversible sign-off (F18-F20) -> run 2.3 Delete.

---

## 3. Phase 1 Scope Boundary

- **Account-Local Streams Only:** Subject transforms, stream mirroring/sourcing, `jsDomain`, scheduled backups/restores, and DR are deferred to Phase 2 ([Scope](../scope.md)).
- **Deletion Locks:** `preventDelete` and `preventUpdate` remain false in Dev for smoke iteration; enable true if extra CRD protection is needed in Phase 1 (Phase 2 policy automation deferred).
- **References:** [JetStream Concepts](https://docs.nats.io/concepts/jetstream) | [Synadia: How Many Subjects for a JetStream Stream?](https://www.synadia.com/blog/how-many-subjects-jetstream-stream)
