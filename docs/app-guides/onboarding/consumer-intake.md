# Consumer Onboarding Intake

Use these request tables to create, tune, replace, or delete a JetStream Durable Pull Consumer. Shared fields use the same Field ID across all Consumer forms (for example, F2 is Parent Stream Name, F3 is Consumer Name, and F6 is Filter Subject).

> **Phase 1 Consumption Rules:**
> - **Durable Pull Only:** Push consumers, runtime Ephemeral consumers, and SDK OrderedConsumer are blocked in Phase 1.
> - **One Consumer Per Worker Pool:** Scale multiple Kubernetes pods of the same microservice against one shared durable Consumer name (never one consumer per pod).
> - **ACL Sync Included:** Consuming services also need matching User pull/ACK ACLs (handled via USR-01 for new users or USR-02 for existing users).

---

## 1. Create Durable Pull Consumer (Form ID: CON-01)

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | CON-01 / Create Consumer | Keep this row so SRE can identify the form type |
| F1 | Account Name | | Existing NATS Account ID (e.g., PAYMENTS) |
| F2 | Parent Stream Name | | Existing or requested Stream name (e.g., PAYMENTS_ORDERS) |
| F3 | Consumer Name | | Lowercase kebab-case <service>-<role> (e.g., order-worker-fulfillment). Immutable after creation. |
| F4 | Consuming Service User | | Existing or requested <service>-app-user needing pull/ACK ACLs (e.g., order-worker-app-user) |
| F5 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F6 | Filter Subject(s) | | Narrowest subject pattern(s) inside parent Stream (e.g., payments.order.created). Immutable after creation. |
| F7 | Delivery Start Policy | | all / new / last / lastPerSubject / byStartSequence / byStartTime (immutable after creation) |
| F8 | Start Sequence or Timestamp | | Required only if F7 is byStartSequence (integer) or byStartTime (RFC3339 UTC timestamp) |
| F9 | Ack Wait Duration | | Processing timeout before redelivery (e.g., 30s; send InProgress heartbeats if jobs exceed Ack Wait) |
| F10 | Max Delivery Attempts | | Finite redelivery cap (3-10; never unlimited). Phase 1 emits advisories only (no automated DLQ). |
| F11 | Max In-Flight Messages | | Bounded concurrent unacked cap (max 1000; set 1 only for strict single-worker sequential order) |
| F12 | Retry Backoff Schedule | | Optional comma-separated retry delays overriding immediate redelivery (e.g., 5s, 30s, 2m) |
| F13 | Shared Pool & No-Auto-DLQ Accepted | [ ] Confirmed | Confirm one durable consumer shared across pod replicas and app handles Term / error alerting at max deliveries |

---

## 2. Update Mutable or Replace Immutable Consumer (Form ID: CON-02)

Filter Subject(s) (F6), Delivery Start Policy (F7), and Start Sequence/Timestamp (F8) are **immutable**. Changing an immutable field requires SRE to delete and recreate the Consumer, which **resets the delivery cursor** according to Delivery Start Policy (F7). Ack Wait (F9), Max Delivery Attempts (F10), Max In-Flight Messages (F11), and Retry Backoff Schedule (F12) update in place cleanly.

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | CON-02 / Update or Replace Consumer | Keep this row so SRE can identify the form type |
| F1 | Account Name | | Existing NATS Account ID (e.g., PAYMENTS) |
| F2 | Parent Stream Name | | Existing Stream name (e.g., PAYMENTS_ORDERS) |
| F3 | Consumer Name | | Existing lowercase consumer name (e.g., order-worker-fulfillment) |
| F4 | Consuming Service User | | Service username holding ACLs for this consumer (e.g., order-worker-app-user) |
| F5 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F6 | Filter Subject(s) | | Leave blank unless replacing immutable filter (triggers Delete + Recreate) |
| F7 | Delivery Start Policy | | Leave blank unless replacing immutable policy (triggers Delete + Recreate) |
| F8 | Start Sequence or Timestamp | | Required only if F7 changes to byStartSequence / byStartTime |
| F9 | Ack Wait Duration | | Current -> Requested; leave blank if unchanged (e.g., 30s -> 60s) |
| F10 | Max Delivery Attempts | | Current -> Requested (3-10); leave blank if unchanged |
| F11 | Max In-Flight Messages | | Current -> Requested (max 1000); leave blank if unchanged (e.g., 200 -> 500) |
| F12 | Retry Backoff Schedule | | Leave blank if unchanged |
| F14 | Immutable Cursor Reset Sign-Off | [ ] Confirmed / N/A | Required if changing F6/F7/F8: confirm worker pods stopped or cursor reset accepted |
| F15 | Reason for Change & Linked Request | | Tuning or migration reason and ticket reference (e.g., REQ-325) |

---

## 3. Delete Consumer (Form ID: CON-03)

Deleting a Consumer discards its acknowledgment cursor state. Messages remain in the Stream unless the Stream uses workqueue or interest retention.

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | CON-03 / Delete Consumer | Keep this row so SRE can identify the form type |
| F1 | Account Name | | Existing NATS Account ID (e.g., PAYMENTS) |
| F2 | Parent Stream Name | | Existing Stream name (e.g., PAYMENTS_ORDERS) |
| F3 | Consumer Name | | Existing lowercase consumer name (e.g., legacy-worker-audit) |
| F4 | Consuming Service User | | Service username currently holding pull/ACK ACLs for this consumer |
| F5 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F16 | Worker Pods Stopped & Backlog Checked | [ ] Confirmed | Confirm worker pods are scaled down and any pending messages are safe to drop or leave in Stream |
| F17 | User ACL Cleanup Action | | Remove consumer ACLs from User (via USR-02) / Keep ACLs / Retiring full User (via USR-04) |
