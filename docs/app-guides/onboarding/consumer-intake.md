# Consumer Onboarding Intake

Use these request tables to create, tune, replace, or delete a JetStream Durable Pull Consumer. Shared fields use the same Field ID across all Consumer forms (for example, F2 is Parent Stream Name, F3 is Consumer Name, and F6 is Filter Subject).

> **Phase 1 Consumption Rules:**
> - **Durable Pull Only:** Push consumers, runtime Ephemeral consumers, and SDK OrderedConsumer are blocked in Phase 1.
> - **One Consumer Per Worker Pool:** Scale multiple Kubernetes pods of the same microservice against one shared durable Consumer name (never one consumer per pod).
> - **ACL Sync:** Link USR-01 (new users) or USR-02 (existing users); SRE provisions the Consumer before activating exact pull/ACK/INFO permissions. Review parent retention in [Consumer Standards](../../platform-guides/consumer.md).

---

## 1. Create Durable Pull Consumer (Form ID: CON-01)

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | CON-01 / Create Consumer | Keep this row so SRE can identify the form type |
| F1 | Account Name | | Existing NATS Account ID (e.g., PAYMENTS) |
| F2 | Parent Stream Name | | Existing or requested Stream name (e.g., PAYMENTS_ORDERS) |
| F3 | Consumer Name | | Lowercase kebab-case <service>-<role> (e.g., order-worker-fulfillment). Immutable after creation; SRE checks CR name uniqueness across namespace nats. |
| F4 | Consuming Service User | | Existing or requested <service>-app-user needing pull/ACK/INFO ACLs; link User request (e.g., order-worker-app-user) |
| F5 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F6 | Filter Subject(s) | | Narrowest pattern(s) within parent Stream (e.g., payments.order.created); disjoint across Consumers for workqueue. Filter edits follow Phase 1 replacement policy. |
| F7 | Delivery Start Policy | | all / new / last / lastPerSubject / byStartSequence / byStartTime (immutable; workqueue requires all) |
| F8 | Start Sequence or Timestamp | | Required only if F7 is byStartSequence (integer) or byStartTime (RFC3339 UTC timestamp) |
| F9 | Ack Wait Duration | | Processing timeout before redelivery (e.g., 30s; send InProgress before the effective timeout; backoff overrides Ack Wait) |
| F10 | Max Delivery Attempts | | Finite total delivery attempts (3-10; never unlimited). At exhaustion an advisory is emitted; no automated DLQ. |
| F11 | Max In-Flight Messages | | Bounded concurrent unacked cap (max 1000; set 1 only for strict single-worker sequential order) |
| F12 | Retry Backoff Schedule | | Optional ACK-timeout backoff (e.g., 5s, 30s, 2m; length <= Max Deliver). Overrides Ack Wait; NAK is immediate unless explicitly delayed. |
| F13 | Shared Pool & No-Auto-DLQ Accepted | [ ] Confirmed | Confirm one durable per worker pool, idempotent processing, permanent failure handling and escalation for exhausted delivery attempts |

---

## 2. Update Mutable or Replace Immutable Consumer (Form ID: CON-02)

Phase 1 treats F6-F8 changes as coordinated replacement. Deleting/recreating a Consumer resets its cursor according to the approved start policy. Stop workers and review ACK floor, pending/in-flight messages, replay, duplicates and retention before replacement. F9-F12 can be tuned in place with SRE review. See [Resource Change Flow](../../platform-guides/resource.md#4-resource-change-flow).

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | CON-02 / Update or Replace Consumer | Keep this row so SRE can identify the form type |
| F1 | Account Name | | Existing NATS Account ID (e.g., PAYMENTS) |
| F2 | Parent Stream Name | | Existing Stream name (e.g., PAYMENTS_ORDERS) |
| F3 | Consumer Name | | Existing lowercase consumer name (e.g., order-worker-fulfillment) |
| F4 | Consuming Service User | | Service username holding ACLs for this consumer (e.g., order-worker-app-user) |
| F5 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F6 | Filter Subject(s) | | Leave blank unless replacing filter (triggers Delete + Recreate) |
| F7 | Delivery Start Policy | | Leave blank unless replacing immutable policy (triggers Delete + Recreate) |
| F8 | Start Sequence or Timestamp | | Supply the approved start sequence or UTC timestamp whenever the replacement uses byStartSequence / byStartTime (including an F8-only change) |
| F9 | Ack Wait Duration | | Current -> Requested; leave blank if unchanged (e.g., 30s -> 60s) |
| F10 | Max Delivery Attempts | | Current -> Requested (3-10); leave blank if unchanged |
| F11 | Max In-Flight Messages | | Current -> Requested (max 1000); leave blank if unchanged (e.g., 200 -> 500) |
| F12 | Retry Backoff Schedule | | Leave blank if unchanged |
| F14 | Immutable Cursor Reset Sign-Off | [ ] Confirmed / N/A | Required if changing F6/F7/F8: confirm workers stopped, agreed restart position, backlog and cursor reset accepted, including duplicate and loss impact |
| F15 | Reason for Change & Linked Request | | Reason, affected workers, restart/cutover plan, linked requests and acceptance criteria (e.g., REQ-325) |

---

## 3. Delete Consumer (Form ID: CON-03)

Deleting a Consumer discards its acknowledgment cursor state. Limits retention keeps messages until limits expire them; interest retention can drop messages when no Consumer needs them. Workqueue messages normally remain until ACKed or removed by limits. Review these effects before deletion.

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | CON-03 / Delete Consumer | Keep this row so SRE can identify the form type |
| F1 | Account Name | | Existing NATS Account ID (e.g., PAYMENTS) |
| F2 | Parent Stream Name | | Existing Stream name (e.g., PAYMENTS_ORDERS) |
| F3 | Consumer Name | | Existing lowercase consumer name (e.g., legacy-worker-audit) |
| F4 | Consuming Service User | | Service username currently holding pull/ACK ACLs for this consumer |
| F5 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F16 | Worker Pods Stopped & Backlog Checked | [ ] Confirmed | Confirm all workers stopped/drained, owners approved backlog and cursor loss, and retention effects reviewed |
| F17 | User ACL Cleanup Action | | Coordinate revocation of obsolete pull/ACK/INFO ACLs via USR-02 or USR-04 before deletion; retain only approved access needed by unaffected workloads. Link requests. |
