# NATS Stream Platform Standards

Single authoritative guide for **Platform SRE** and **Application Teams** defining JetStream stream boundaries, design anti-patterns, CRD defaults, and onboarding translation rules for NACK-managed streams ([03-default-events.stream.yaml](../../deploy/k8s/nack/defaults/03-default-events.stream.yaml)). Runtime commands live in [Stream Operations](../operations/stream.md).

> **Stream Boundary Principle:** Subjects define the routing namespace, Streams define the persistence and blast-radius boundary, and Consumers define per-application read state. Create the minimum number of Streams needed -- share compatible Streams across services with multiple Consumers ([Consumer Standards](consumer.md)).

---

## 1. Stream Standards & Form-to-YAML Mapping

### 1.1 CRD Standards & Form Translation (STR-01..03)

Triggered by [Stream Onboarding Intake](../app-guides/onboarding/stream-intake.md) (`jetstream.nats.io/v1beta2` Stream, reconciled by Deployment/nack `--control-loop` 15s using CLI context `nats-<account>-platform-user-ctx`):

| Intake Ref & Field | Target File / Artifact | Target Field / Key | Validation, Conversion & Rationale | Default |
| --- | --- | --- | --- | --- |
| F1: Account Name (STR-01..03) | deploy/k8s/nack/tenants/`<account>`/streams/`<stream>`.yaml | `spec.account` | Use the Account CRD name (must be Ready=True; DEFAULT uses default-account) | default-account |
| F2: Stream Name (STR-01..03) | deploy/k8s/nack/tenants/`<account>`/streams/`<stream>`.yaml | `spec.name` | Uppercase snake-case `<STREAM>` (immutable after create) | DEFAULT_STREAM |
| F2: Stream Name (STR-01..03) | deploy/k8s/nack/tenants/`<account>`/streams/`<stream>`.yaml | `metadata.name` | Lowercase kebab-case `<stream>` (no -stream suffix for tenant CRs; baseline uses default-stream) | default-stream |
| F4: Captured Subject Filter(s) (STR-01..02) | deploy/k8s/nack/tenants/`<account>`/streams/`<stream>`.yaml | `spec.subjects[]` | Validated per [Subject Standards](subject.md#11-naming-wildcard-versioning--form-enforcement-rules); disjoint inside Account | `["default.*"]` |
| F5: Stream Purpose / Description (STR-01) | deploy/k8s/nack/tenants/`<account>`/streams/`<stream>`.yaml | `spec.description` | Optional brief description string | - |
| F7: Retention Policy (STR-01..02) | deploy/k8s/nack/tenants/`<account>`/streams/`<stream>`.yaml | `spec.retention` | limits (default), workqueue, or interest (with SRE review) | limits |
| F8: Max Retention Duration (STR-01..02) | deploy/k8s/nack/tenants/`<account>`/streams/`<stream>`.yaml | `spec.maxAge` | Explicitly bounded duration (never -1) | 72h |
| F9: Max Retained Storage (STR-01..02) | deploy/k8s/nack/tenants/`<account>`/streams/`<stream>`.yaml | `spec.maxBytes` | Convert GB/GiB to integer bytes (1GiB -> 1073741824); `sum(all streams maxBytes * 3) <= Account max_file` | 268435456 (256MiB) |
| F10: Max Message Count (STR-01..02) | deploy/k8s/nack/tenants/`<account>`/streams/`<stream>`.yaml | `spec.maxMsgs` | Explicitly bounded integer alongside `maxBytes` | 10000 |
| F11: Max Payload Size (STR-01..02) | deploy/k8s/nack/tenants/`<account>`/streams/`<stream>`.yaml | `spec.maxMsgSize` | Integer bytes <= 1048576 (or -1 to inherit 1MB server cap) | -1 |
| F12: Deduplication Window (STR-01..02) | deploy/k8s/nack/tenants/`<account>`/streams/`<stream>`.yaml | `spec.duplicateWindow` | Keep short (1s - 2m); dedup state sits in Stream Leader RAM for full window | 2m |
| F13: Direct Replica Read Needed (STR-01..02) | deploy/k8s/nack/tenants/`<account>`/streams/`<stream>`.yaml | `spec.allowDirect` | Yes -> true; No -> false | false |
| F14: Per-Message TTL Needed (STR-01..02) | deploy/k8s/nack/tenants/`<account>`/streams/`<stream>`.yaml | `spec.allowMsgTtl` | Yes -> true; No -> false | false |
| F3, F6, F15-F20: Governance & Sign-Offs | Request Ticket | Audit Log | Reuse check (F6), storage/no-backup sign-offs (F15, F18-F20), limit pruning (F16), reason (F17) | No YAML change |
| Platform-Fixed (Not on Form) | deploy/k8s/nack/tenants/`<account>`/streams/`<stream>`.yaml | `metadata.namespace`, `spec.storage`, `spec.replicas`, `spec.discard`, `spec.maxConsumers` | Always nats, file (immutable), 3 (R=3), old, -1 (default Stream setting; verify effective per-stream Account/server limits and aggregate admission budget) | nats / file / 3 / old / -1 |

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

## 2. SRE Onboarding Review & Trigger Routing

### 2.1 Pre-Approval Guardrails
- Evaluate Reuse vs Create (Section 1.2) before approving any new Stream.
- Validate parent Account Ready=True, `max_streams` headroom, `sum(all streams maxBytes * 3) <= Account max_file`, explicit bounded limits (`maxAge`, `maxBytes`, `maxMsgs`), and disjoint `spec.subjects` ([Subject Standards](subject.md)).
- Evaluate Stream sharding when representative load tests show Raft, IOPS or latency saturation. R=3 preserves quorum with one broker unavailable when replicas are healthy.
- Maintain Git-tracked CRDs only (`--control-loop` 15s overwrites manual CLI mutations); `spec.name` and `spec.storage` are immutable after create.

- Check CR name uniqueness across all Streams in namespace `nats`; see [Resource Lifecycle](resource.md#2-resource-dependencies).
- Retention review: `limits` supports independent replaying consumers; `workqueue` requires non-overlapping consumer filters, explicit ACKs and delivery of all available work; it removes acknowledged work; `interest` retains messages only while matching consumer interest requires them. Assess message loss when consumers are absent, replaced or deleted; coordinate producer startup accordingly. All modes remain subject to stream limits. See [NATS retention policies](https://docs.nats.io/learn/jetstream/retention-policies).
- For subject migration, review captured filters, existing messages, all subscribers and ACLs. Avoid simultaneous overlapping stream subjects; agree a cutover window when parallel capture is impossible.

### 2.2 Action Routing & Handoff

| Form & Action | Pre-Condition Check | Cross-Resource Dependencies | Operations SOP | Completion Output |
| --- | --- | --- | --- | --- |
| STR-01: Create Stream | Section 2.1 passes; Account quota & subject disjointness verified | Requires parent Account Ready (ACC-01); enables subsequent Consumers (CON-01) and User ACLs (USR-01/02) | [Stream Create](../operations/stream.md#21-create) | Confirm `<STREAM>` Ready=True with 3 online replicas to requester |
| STR-02: Update Stream | Reject renames (F2) or storage edits; pruning sign-off (F16) checked when shrinking limits; retention changes require approved migration and compatibility review | If F4 subjects change, review Consumer filters and coordinate producer/consumer cutover and User ACL changes via [Resource Lifecycle](resource.md) | [Stream Update](../operations/stream.md#22-update) | Confirm updated bounds/subjects reconciled on `Stream` CRD |
| STR-03: Delete Stream | Publishers stopped & irreversible sign-offs (F18-F20) recorded | Stop affected applications and revoke obsolete access, then retire dependent Consumers before Stream deletion | [Stream Delete](../operations/stream.md#23-delete) | Confirm Stream CRD removed (persisted messages purged across replicas) |

---

## 3. Phase 1 Scope Boundary

- **Account-Local Streams Only:** Subject transforms, stream mirroring/sourcing, `jsDomain`, scheduled backups/restores, and DR are deferred to Phase 2 ([Scope](../scope.md)).
- **Deletion Locks:** `preventDelete` and `preventUpdate` remain false in Dev for smoke iteration. `preventDelete: true` preserves the underlying JetStream resource when its CR is deleted; `preventUpdate: true` suppresses NACK updates. Neither prevents Kubernetes CR changes. Use deliberate approval and RBAC for deletion protection, and verify pinned controller behavior.
- **References:** [JetStream Concepts](https://docs.nats.io/concepts/jetstream) | [Synadia: How Many Subjects for a JetStream Stream?](https://www.synadia.com/blog/how-many-subjects-jetstream-stream)
