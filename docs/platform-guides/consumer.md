# NATS Consumer Platform Standards

SRE design standards and onboarding translation rules for NACK-managed durable JetStream consumers ([04-default-worker.consumer.yaml](../../deploy/k8s/nack/defaults/04-default-worker.consumer.yaml)). Runtime commands live in [Consumer Operations](../operations/consumer.md).

---

## 1. Consumer Standards & Form-to-YAML Mapping

Triggered by [Consumer Onboarding Intake](../app-guides/onboarding/consumer-intake.md) (`jetstream.nats.io/v1beta2` Consumer):

| Intake Ref & Field | Target File / Artifact | Target Field / Key | Validation, Scaling Rule & Rationale | Default |
| --- | --- | --- | --- | --- |
| F1: Account Name (CON-01..03) | deploy/k8s/nack/tenants/`<account>`/consumers/`<consumer>`.yaml | `spec.account` | Use the Account CRD name (must be Ready=True; DEFAULT uses default-account) | default-account |
| F2: Parent Stream Name (CON-01..03) | deploy/k8s/nack/tenants/`<account>`/consumers/`<consumer>`.yaml | `spec.streamName` | Parent Stream `spec.name` (must be Ready=True; immutable) | DEFAULT_STREAM |
| F3: Consumer Name (CON-01..03) | deploy/k8s/nack/tenants/`<account>`/consumers/`<consumer>`.yaml | `spec.durableName`, `metadata.name` | Lowercase kebab-case `<service>-<role>` (no -consumer suffix for tenant CRs; shared per worker pool; immutable; baseline uses default-consumer) | default-consumer |
| F4: Consuming Service User (CON-01..03) | deploy/k8s/nats/dev-values/nats-values.yaml | `permissions.publish.allow` | After Consumer readiness, sync `$JS.API.CONSUMER.MSG.NEXT.<STREAM>.<CONSUMER>`, `$JS.ACK.<STREAM>.<CONSUMER>.>`, `$JS.API.CONSUMER.INFO.<STREAM>.<CONSUMER>` ([User Standards](user.md)) | default-app-user ACLs |
| F6: Filter Subject(s) (CON-01..02) | deploy/k8s/nack/tenants/`<account>`/consumers/`<consumer>`.yaml | `spec.filterSubject` or `spec.filterSubjects[]` | Narrowest subset (< 300 patterns) inside parent Stream; disjoint consumer filters required for workqueue retention per [Subject Standards](subject.md#11-naming-wildcard-versioning--form-enforcement-rules) (Phase 1 replacement field) | `default.events` |
| F7: Delivery Start Policy (CON-01..02) | deploy/k8s/nack/tenants/`<account>`/consumers/`<consumer>`.yaml | `spec.deliverPolicy` | all / new / last / lastPerSubject / byStartSequence / byStartTime (immutable) | all |
| F8: Start Sequence or Timestamp (CON-01..02) | deploy/k8s/nack/tenants/`<account>`/consumers/`<consumer>`.yaml | `spec.optStartSeq` or `spec.optStartTime` | Required only when F7 is byStartSequence (int) or byStartTime (RFC3339 UTC) (immutable) | - |
| F9: Ack Wait Duration (CON-01..02) | deploy/k8s/nack/tenants/`<account>`/consumers/`<consumer>`.yaml | `spec.ackWait` | Bounded processing timeout before redelivery (mutable) | 30s |
| F10: Max Delivery Attempts (CON-01..02) | deploy/k8s/nack/tenants/`<account>`/consumers/`<consumer>`.yaml | `spec.maxDeliver` | Finite integer (3 - 10; never -1) to stop poison-pill loops (mutable) | 5 |
| F11: Max In-Flight Messages (CON-01..02) | deploy/k8s/nack/tenants/`<account>`/consumers/`<consumer>`.yaml | `spec.maxAckPending` | Bounded integer <= 1,000 (1 for strict single-worker ordering; mutable); review aggregate admitted Consumer count, ACK state and payload buffers against the [Account capacity budget](account.md) | 1000 |
| F12: Retry Backoff Schedule (CON-01..02) | deploy/k8s/nack/tenants/`<account>`/consumers/`<consumer>`.yaml | `spec.backoff[]` | Optional duration array e.g., `["5s", "30s", "2m"]` (mutable) | `[]` |
| F5, F13-F17: Governance & ACL Cleanup | Request Ticket / User Sync | Audit Log | Shared pool/no-auto-DLQ sign-off (F13), cursor reset (F14), stopped workers & ACL cleanup choice (F16-F17) | No CRD change |
| Platform-Fixed (Not on Form) | deploy/k8s/nack/tenants/`<account>`/consumers/`<consumer>`.yaml | `metadata.namespace`, `spec.ackPolicy`, `spec.deliverSubject`, `spec.replicas` | Always nats, explicit, empty `""` (Durable Pull only; Push/Ordered/Ephemeral blocked), 0 | nats / explicit / Pull / 0 |

---

## 2. SRE Onboarding Review & Trigger Routing

### 2.1 Pre-Approval Guardrails
- Enforce one shared durable pull consumer per microservice worker pool (never one per pod); keep `deliverSubject: ""` and finite `maxDeliver`.
- Verify the effective per-stream Consumer ceiling, parent Account's aggregate manual commitment and the global memory budget in [Account Standards](account.md). Inspect existing Consumers on the parent Stream before adding another.
- Require apps to configure `streamName` and `durableName` explicitly via config/env (`$JS.API.CONSUMER.NAMES.>` is denied per [User Standards](user.md#21-pre-approval-guardrails)) and avoid polling `ConsumerInfo()` inside every pull loop.
- Enforce Phase 1 replacement policy: `streamName`, `durableName`, `deliverPolicy`, `ackPolicy`, `filterSubject` / `filterSubjects`, `optStartSeq`, `optStartTime`, `maxWaiting` and `deliverSubject` require Delete and Recreate (with cursor reset sign-off F14).

- Check CR name uniqueness across all Consumers in namespace `nats`. Follow [Resource Lifecycle](resource.md) for provisioning and coordinated replacement.
- Review parent retention: workqueue consumers must have non-overlapping filters, `deliverPolicy: all` and explicit ACKs; interest retention can discard messages when matching consumer interest disappears. For replacement, capture ACK floor, pending and in-flight counts, agree restart policy, and record duplicate/loss implications before deleting the old durable.

### 2.2 Action Routing & Handoff

| Form & Action | Pre-Condition Check | Cross-Resource Dependencies | Operations SOP | Completion Output |
| --- | --- | --- | --- | --- |
| CON-01: Create Consumer | Account & Stream Ready=True; F6 inside Stream subjects; RAM check passes | Requires parent Stream (STR-01); triggers App User ACL provisioning/sync (`USR-01` or `USR-02`) in [User Standards](user.md#22-action-routing--handoff) | [Consumer Create](../operations/consumer.md#21-create) | Confirm `<CONSUMER>` Ready=True via Platform User; verify pull/ACK ACLs at subsequent User stage |
| CON-02: Update or Replace Consumer | Mutable edits (F9-F12) verified; replacement edits (F6-F8) require F14 cursor reset sign-off | Coordinate app processing for F9-F12; replacement requires approved restart position, backlog and retention impact | [Consumer Update](../operations/consumer.md#22-update) | Confirm updated thresholds or recreated consumer Ready=True |
| CON-03: Delete Consumer | Worker pods stopped and backlog cleared/safe (F16) | Must run before retiring parent Stream (STR-03); coordinate F17 ACL revocation before deletion via [User Update Option A](../operations/user.md#option-a-update-permissions-allow--deny-acls----zero-downtime-sighup) or [User Delete](../operations/user.md#23-delete) | [Consumer Delete](../operations/consumer.md#23-delete) | Confirm Consumer CRD removed and User ACLs cleaned as requested |

---

## 3. Phase 1 Scope Boundary

- **Advanced Routing & Partitioning:** Pull consumer Priority Groups, deterministic key-partitioned pools, and `preventDelete`/`preventUpdate` policy locks are deferred to Phase 2 ([Scope](../scope.md)) unless required by a specific workload.
