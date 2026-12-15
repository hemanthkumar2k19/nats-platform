# NATS Consumer Platform Standards

SRE design standards and onboarding translation rules for NACK-managed durable JetStream consumers ([04-default-worker.consumer.yaml](../../deploy/k8s/nack/defaults/04-default-worker.consumer.yaml)). Runtime commands live in [Consumer Operations](../operations/consumer.md).

---

## 1. Consumer Standards & Form-to-YAML Mapping

Triggered by [Consumer Onboarding Intake](../app-guides/onboarding/consumer-intake.md) into deploy/k8s/nack/tenants/`<account>`/consumers/`<consumer>`.yaml (`jetstream.nats.io/v1beta2` Consumer):

| Intake Ref & Field | Target CRD / YAML Field | Validation, Scaling Rule & Rationale | Default Example |
| --- | --- | --- | --- |
| F1: Account Name (CON-01..03) | `spec.account`, tenants/`<account>`/consumers/ | Convert Account ID to lowercase kebab-case `<account>` CR `metadata.name` (must be Ready=True) | default |
| F2: Parent Stream Name (CON-01..03) | `spec.streamName` | Parent Stream `spec.name` (must be Ready=True; immutable) | DEFAULT_EVENTS |
| F3: Consumer Name (CON-01..03) | `spec.durableName`, `metadata.name`, `<consumer>`.yaml | Lowercase kebab-case `<service>-<role>` (no -consumer suffix; shared per worker pool; immutable) | default-worker |
| F4: Consuming Service User (CON-01..03) | `permissions.publish.allow` (nats-values.yaml) | Provision/sync `$JS.API.CONSUMER.MSG.NEXT.<STREAM>.<CONSUMER>`, `$JS.ACK.<STREAM>.<CONSUMER>.>`, `$JS.API.CONSUMER.INFO.<STREAM>.<CONSUMER>` ([User Standards](user.md)) | default-app-user ACLs |
| F6: Filter Subject(s) (CON-01..02) | `spec.filterSubject` or `spec.filterSubjects[]` | Narrowest disjoint subset (< 300 patterns) inside parent Stream per [Subject Standards](subject.md#11-naming-wildcard-versioning--form-enforcement-rules) (immutable) | `default.events` |
| F7: Delivery Start Policy (CON-01..02) | `spec.deliverPolicy` | all / new / last / lastPerSubject / byStartSequence / byStartTime (immutable; avoid unnecessary full-stream scans) | all |
| F8: Start Sequence or Timestamp (CON-01..02) | `spec.optStartSeq` or `spec.optStartTime` | Required only when F7 is byStartSequence (int) or byStartTime (RFC3339 UTC) (immutable) | - |
| F9: Ack Wait Duration (CON-01..02) | `spec.ackWait` | Bounded processing timeout before redelivery (mutable) | 30s |
| F10: Max Delivery Attempts (CON-01..02) | `spec.maxDeliver` | Finite integer (3 - 10; never -1) to prevent poison-pill loops (mutable) | 5 |
| F11: Max In-Flight Messages (CON-01..02) | `spec.maxAckPending` | Bounded integer <= 1,000 (use 1 for single-worker strict ordering; mutable); check `total max_consumers * 10.4 MB <= 75% GOMEMLIMIT` | 1000 |
| F12: Retry Backoff Schedule (CON-01..02) | `spec.backoff[]` | Optional duration array e.g., `["5s", "30s", "2m"]` (mutable) | `[]` |
| F5, F13-F17: Governance & ACL Cleanup | Audit Log / User Sync | Shared pool/no-auto-DLQ sign-off (F13), immutable cursor reset (F14), stopped workers & ACL cleanup action (F16-F17) | No CRD field |
| Platform-Fixed (Not on Form) | `metadata.namespace`, `ackPolicy`, `deliverSubject`, `replicas` | Always nats, explicit, empty `deliverSubject: ""` (Durable Pull only; Push/Ordered/Ephemeral blocked), replicas 0 | nats / explicit / Pull / 0 |

---

## 2. SRE Provisioning Workflow & Guardrails

- **Client & Scaling Guardrails:** Share 1 durable pull consumer across all worker pod replicas (never 1 per pod); never poll `ConsumerInfo()` inside every pull loop (loads Stream/Meta Leader); apps must configure `streamName` and `durableName` explicitly via config/env because `$JS.API.CONSUMER.NAMES.>` is denied ([User Standards](user.md#2-sre-provisioning-workflow--guardrails)).
- **Mutability Rule:** `streamName`, `durableName`, `deliverPolicy`, `ackPolicy`, `filterSubject`, `optStartSeq`, `optStartTime`, and `deliverSubject` are immutable -- updating any requires Delete -> Recreate (cursor reset).
- **Execution in [Consumer Operations](../operations/consumer.md):**
  - **CON-01 (Create):** Verify Account/Stream Ready=True, subject scope, and RAM cap -> `kubectl apply` consumers/`<consumer>`.yaml (2.1 Create -> Ready=True) -> provision/sync F4 pull & ACK ACLs via [User Operations](../operations/user.md) (USR-01 for new user, or USR-02 Option A SIGHUP for existing user) -> verify pull/ACK.
  - **CON-02 (Update / Replace):** Mutable fields (F9-F12) apply in-place (2.2 Update); immutable fields (F6-F8) require F14 cursor reset sign-off -> `kubectl delete` then `kubectl apply`.
  - **CON-03 (Delete):** Confirm workers stopped (F16) -> 2.3 Delete (`kubectl delete` consumers/`<consumer>`.yaml) -> execute requested F17 ACL cleanup via [User Update Option A](../operations/user.md#option-a-update-permissions-allow--deny-acls----zero-downtime-sighup) or [User Delete](../operations/user.md#23-delete).

---

## 3. Phase 1 Scope Boundary

- **Advanced Routing & Partitioning:** Pull consumer Priority Groups, deterministic key-partitioned pools, and `preventDelete`/`preventUpdate` policy locks are deferred to Phase 2 ([Scope](../scope.md)) unless required by a specific workload.
