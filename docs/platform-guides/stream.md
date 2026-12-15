# NATS Stream Platform Standards

Single authoritative guide for **Platform SRE** and **Application Teams** defining JetStream stream boundaries, design anti-patterns, and pre-change validation rules for NACK-managed streams ([03-default-events.stream.yaml](../../deploy/k8s/nack/defaults/03-default-events.stream.yaml)). For runtime lifecycle steps, see [Stream Operations](../operations/stream.md).

> **Stream Boundary Principle:** Subjects define the routing namespace, Streams define the persistence and operational blast-radius boundary, and Consumers define per-application read state. Create the minimum number of Streams needed to isolate genuinely incompatible persistence or operational workloads -- share compatible Streams across services with multiple Consumers ([Consumer Standards](consumer.md)).

---

## 1. Naming, Manifests & Ownership

| Artifact / Field | Platform Standard (Option A: Suffix-Free CR) | Default Example |
| --- | --- | --- |
| K8s Stream CR (`metadata.name`) | `<stream>` domain name in lowercase kebab-case (no -stream suffix; namespace nats) | default-events |
| JetStream Stream (`spec.name`) | `<STREAM>` (uppercase snake-case, immutable after create) | DEFAULT_EVENTS |
| Account Binding (`spec.account`) | References K8s Account CR `metadata.name` (`<account>`) | default |
| Tenant CRD File Path | deploy/k8s/nack/tenants/<account>/streams/<stream>.yaml | deploy/k8s/nack/defaults/03-default-events.stream.yaml |
| Managing Controller & CLI Context | Deployment/nack (`jetstream.nats.io/v1beta2`, `--control-loop`, 15s sync); `nats-<account>-platform-user-ctx` | nats-default-platform-user-ctx |

---

## 2. Phase 1 Design Standards & Validations

Every new or modified Stream CRD must pass Sections 2.1 through 2.3 before applying.

### 2.1 CRD Bounds & Storage Standards

| Field / Policy | Phase 1 Standard (Must Pass) | Default Value | Rationale / Scaling Guardrail |
| --- | --- | --- | --- |
| `storage` | file (immutable after create) | file | Persists data across pod restarts; memory requires explicit RAM budget approval. |
| `replicas` | 3 on 3-node clusters (no R=1 for persistent streams) | 3 | Survives single node/pod failure with Raft quorum (2/3). |
| `retention` & `discard` | Default limits + discard old (workqueue / interest by SRE review) | limits, old | Prevents accidental data loss or blocked publishers if a worker stalls. |
| Bounded Limits | Both `maxBytes` and `maxAge` explicitly bounded (never -1) | 268435456 (256MiB), 72h, `maxMsgs`: 10000 | `maxMsgs` alone is unsafe against 1MB `max_payload`; `maxBytes * 3` fits inside account `max_file`. |
| `subjects` | Follow [Subject Standards](subject.md#2-phase-1-design-standards--validations) and stay disjoint inside account | `["default.*"]` | Prevents overlapping-subject capture errors and keeps ACL scoping clean. |
| `duplicateWindow` | Keep short (2m server default; 1s - 30s if unused) | 2m (server default) | Dedup state stays in Stream Leader RAM for the full window. |
| `maxConsumers` | Bounded inside account `max_consumers` (well below 1,000/stream) | -1 (bounded by account 50) | Prevents consumer sprawl exhausting stream metadata and Raft leader RAM. |

### 2.2 Reuse vs Create Decision Criteria

Default to **reusing an existing compatible Stream** in the same Account and adding a Consumer (CON-01). Only create a separate Stream when a workload introduces at least one isolation trigger below:

| Separation Trigger | Reuse Existing Stream When | Create a New Stream When |
| --- | --- | --- |
| Retention & Lifecycle | Subjects share `retention` (limits vs workqueue/interest) and compatible `maxAge` / `maxBytes` | One workload needs 24h ephemeral recovery while another requires 7d-30d retention or `workqueue` removal |
| Workload & Volume | Traffic rates and payload sizes fit shared `maxBytes` without starving other subjects | High-throughput bursts would trigger `discard: old` eviction of lower-volume critical business events |
| Operational Blast Radius | Subjects can be purged, sealed, tightened, or deleted together safely | Workloads require independent purge/delete/config lifecycle without risking unrelated domains |
| Consumer Read Impact | Multiple microservices consume the same data with separate filterSubjects or ack states (add Consumers, not Streams) | Heavy full-stream replays or extreme Consumer churn would disrupt active latency-sensitive consumers |

### 2.3 Design Anti-Patterns to Avoid

| Anti-Pattern | Problem / Operational Impact | Correct Phase 1 Pattern |
| --- | --- | --- |
| Catch-All Stream | Couples unrelated retention policies, mixes high/low volume traffic, and widens purge/delete blast radius | Split Streams by compatible retention, TPS, and lifecycle boundary |
| One Stream per Subject or per App | Creates Stream proliferation, wastes open FDs and Raft meta groups, and multiplies CRD management | Group compatible domain subjects (e.g., `payments.order.*`) inside one domain Stream |
| Grouping by Subject Prefix Only | Similar names do not guarantee compatible TPS or retention (e.g., short alerts vs long audit events) | Group by compatible retention and workload profile first |
| Splitting Streams for Consumer Needs | Fragments persistence when applications only need separate `filterSubject`, `deliverPolicy`, or `ackWait` | Share one compatible Stream with multiple independent Durable Consumers |

---

## 3. Guidelines & Guardrails

- **Throughput & Payload Ceiling:** Keep payloads <= 1MB (use external S3/GCS claim-check pointers for large blobs in Phase 2). Shard independent subjects across streams before approaching ~7,000 writes/s or ~10,000 ACKs/s on a single Raft stream group.
- **Mutability Check Before Edit:** `spec.name` and `spec.storage` are immutable; changing them requires creating a replacement stream (which discards existing messages unless migrated at app level). Tightening limits (`maxBytes`/`maxAge`/`retention`) prunes existing messages immediately.
- **NATS 2.15 Evacuation & Rebalance:** `replicas: 3` lets NATS 2.15 desired-state reconciliation move replicas cleanly (`evacuate` / `peer-remove`) during single-broker maintenance without data loss.
- **Disjoint Subject Ownership:** Every `Stream.spec.subjects` list must follow [Subject Standards](subject.md) and remain disjoint inside its Account.
- **Never Mutate Permanently via CLI:** Because NACK runs `--control-loop` (15s), commit stream YAML changes to the repo and apply manually via `kubectl apply` rather than running permanent `nats stream add/edit`.

---

## 4. SRE Onboarding Review & Provisioning Workflow

### 4.1 Intake Triggers & Pre-Approval Gate

Triggered by a submitted request from [Stream Onboarding Intake](../app-guides/onboarding/stream-intake.md) using Form ID STR-01 (Create Stream), STR-02 (Update Stream), or STR-03 (Delete Stream). Validate every check before provisioning:

1. **Reuse-Before-Create (STR-01 / F6):** Evaluate against Section 2.2 criteria to confirm existing Account Streams cannot safely absorb the workload via a Consumer (CON-01).
2. **Account & Replicated Storage Math (STR-01 & STR-02 / F1, F9):** Verify parent Account Ready=True, current stream count < `max_streams`, and `maxBytes * 3` (R=3) fits inside remaining Account `max_file`.
3. **Bounded Limits & Payload (F8-F11):** Confirm explicit `maxAge` (F8), `maxBytes` (F9), and `maxMsgs` (F10) (never -1), and max payload <= 1 MB (F11).
4. **Subject Validation & Disjoint Capture (STR-01 & STR-02 / F4):** Validate subject filters against [Subject Standards](subject.md#2-phase-1-design-standards--validations) and run `nats stream ls` to confirm zero overlap with other Streams in the same Account.
5. **Action-Specific Guardrails:**
   - **STR-02 (Update Stream):** Reject any rename (F2) or storage change (require new STR-01 + migration); confirm pruning sign-off (F16) before tightening F7-F10.
   - **STR-03 (Delete Stream):** Confirm all dependent Consumers and Publishers are stopped (F18) and irreversible deletion sign-off (F19, F20) is recorded.

### 4.2 App Form to YAML & CRD Translation

Translate App Team form inputs directly into deploy/k8s/nack/tenants/<account>/streams/<stream>.yaml (`jetstream.nats.io/v1beta2` Stream):

| Field ID | App Form Field Name | Forms Used | SRE Translation / Rule | Target CRD Field |
| --- | --- | --- | --- | --- |
| F1 | Account Name | STR-01 to STR-03 | Lowercase `<account>` CR name | `spec.account` and folder tenants/<account>/streams/ |
| F2 | Stream Name | STR-01 to STR-03 | Immutable uppercase `<STREAM>` + lowercase kebab `<stream>` | `spec.name` and `metadata.name` / `<stream>.yaml` |
| F4 | Captured Subject Filter(s) | STR-01, STR-02 | Validated disjoint subject list (subject.md) | `spec.subjects[]` |
| F5 | Stream Purpose / Description | STR-01 | Optional brief string | `spec.description` |
| F7 | Retention Policy | STR-01, STR-02 | limits (default), workqueue, or interest | `spec.retention` |
| F8 | Max Retention Duration | STR-01, STR-02 | Duration string (e.g., 72h) | `spec.maxAge` |
| F9 | Max Retained Storage | STR-01, STR-02 | Convert GB/GiB to exact integer bytes (e.g., 1GiB -> 1073741824) | `spec.maxBytes` |
| F10 | Max Message Count | STR-01, STR-02 | Positive integer cap | `spec.maxMsgs` |
| F11 | Max Payload Size | STR-01, STR-02 | Bytes <= 1048576 (or -1 to inherit 1MB server cap) | `spec.maxMsgSize` |
| F12 | Deduplication Window | STR-01, STR-02 | Duration string (default 2m; keep short for RAM) | `spec.duplicateWindow` |
| F13 | Direct Replica Read Needed | STR-01, STR-02 | Yes -> true; No -> false (default) | `spec.allowDirect` |
| F14 | Per-Message TTL Needed | STR-01, STR-02 | Yes -> true; No -> false (default) | `spec.allowMsgTtl` |
| F3, F6, F15-F20 | Contact, Reuse, Sign-Offs | STR-01 to STR-03 | Recorded in ticket approval & audit trail | No CRD field |
| Platform-Fixed | *(Not on App Form)* | All | Always nats, file, 3, old, -1 | `metadata.namespace`, `storage`, `replicas`, `discard`, `maxConsumers` |

### 4.3 Fulfillment Execution

Execute manually from Git-tracked manifests in [Stream Operations](../operations/stream.md):

- **Create Stream (STR-01):** Follow 2.1 Create (`kubectl apply` streams/<stream>.yaml -> Ready=True -> confirm R=3 replicas via `nats stream info`), then proceed to Consumer (CON-01) or User (USR-01/USR-02) provisioning.
- **Update Stream (STR-02):** Follow 2.2 Update (mutable fields only; confirm Ready=True).
- **Delete Stream (STR-03):** Delete all bound Consumers first (CON-03 / [Consumer Delete](../operations/consumer.md#23-delete)) -> follow 2.3 Delete (`kubectl delete` streams/<stream>.yaml).

---

## 5. Phase 1 Scope Boundary

- **Cross-Account Mirrors / Sources, `jsDomain`, Backup & DR:** Keep streams account-local in Phase 1; subject transforms, stream mirroring/sourcing, JetStream domains, scheduled backups/restores, and DR are deferred to Phase 2 ([Scope](../scope.md)).
- **Deletion Locks:** `preventDelete` and `preventUpdate` remain false in Dev for smoke iteration; enable true if extra accidental-CRD-delete protection is required in Phase 1 (Phase 2 policy automation deferred).
- **References:** [JetStream Concepts](https://docs.nats.io/concepts/jetstream) | [Synadia: How Many Subjects for a JetStream Stream?](https://www.synadia.com/blog/how-many-subjects-jetstream-stream)
