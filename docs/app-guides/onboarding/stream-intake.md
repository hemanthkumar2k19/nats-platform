# Stream Onboarding Intake

Use these request tables to create, modify, or delete a JetStream Stream (persistence boundary). Shared fields use the same Field ID across all Stream forms (for example, F1 is Account Name, F2 is Stream Name, and F4 is Captured Subject Filters).

> **Reuse Existing Stream First:** Share an existing compatible Stream in your Account by default and request a new Durable Consumer only when your service requires its own consuming pool (CON-01). Request a new Stream only when your workload requires distinct retention bounds, high-volume isolation, or separate purge/lifecycle blast radius (see [Stream Platform Standards](../../platform-guides/stream.md#12-reuse-vs-create-decision-criteria)). Ensure F4 subjects follow [Subject Design & Platform Standards](../../platform-guides/subject.md).

---

## 1. Create Stream (Form ID: STR-01)

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | STR-01 / Create Stream | Keep this row so SRE can identify the form type |
| F1 | Account Name | | Existing or requested NATS Account ID (e.g., PAYMENTS) |
| F2 | Stream Name | | Immutable uppercase snake-case name (e.g., PAYMENTS_ORDERS). Cannot be renamed later. SRE checks derived CR name uniqueness across namespace nats. |
| F3 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F4 | Captured Subject Filter(s) | | Disjoint subject pattern(s) following <domain>.<entity>.<action> (e.g., payments.order.*). Must not overlap other Streams in the same Account. |
| F5 | Stream Purpose / Description | | Brief description of persisted events (e.g., Order lifecycle domain events for Payments) |
| F6 | Reuse Check Justification | | Explain why existing Account Streams cannot be shared (e.g., requires 7d recovery retention vs 24h on notifications) |
| F7 | Retention Policy | | limits (default; ACK does not remove messages), workqueue (non-overlapping filters; remove on ACK), or interest (remove when matching Consumers no longer need messages; provision matching Consumers before publishing). All modes obey limits. |
| F8 | Max Retention Duration | | Bounded max age, never unlimited (e.g., 72h or 7d) |
| F9 | Max Retained Storage | | Explicit storage cap per stream replica (e.g., 1GiB or 10GiB; SRE checks 3x fit inside Account quota) |
| F10 | Max Message Count | | Explicit message count ceiling alongside storage cap (e.g., 100000) |
| F11 | Max Payload Size | | Expected peak single-message size (max 1 MB; e.g., 16 KiB or 256 KiB) |
| F12 | Deduplication Window | | Window for Nats-Msg-Id duplicate suppression (default 2m; keep short to protect Stream Leader RAM) |
| F13 | Direct Replica Read Needed | | No (default) or Yes (enables direct high-speed replica point reads via DIRECT.GET) |
| F14 | Per-Message TTL Needed | | No (default) or Yes (enables per-message Nats-TTL header expiration) |
| F15 | Phase 1 Storage Accepted | [ ] Confirmed | Confirm disk-backed file storage, R=3 replicas, discard old, and no automated Phase 1 backup/restore |

---

## 2. Update Stream (Form ID: STR-02)

Stream Name (F2) and file Storage Type are **immutable** in NATS JetStream. To rename a Stream, submit STR-01 to create a replacement Stream and migrate publishers/consumers at the application level. Tightening limits (F8-F10) can permanently prune messages. Treat retention changes as migrations requiring SRE compatibility and data-impact review. Follow the [Resource Change Flow](../../platform-guides/resource.md#4-resource-change-flow).

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | STR-02 / Update Stream | Keep this row so SRE can identify the form type |
| F1 | Account Name | | Existing NATS Account ID (e.g., PAYMENTS) |
| F2 | Stream Name | | Existing uppercase Stream name (e.g., PAYMENTS_ORDERS) |
| F3 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F4 | Captured Subject Filter(s) | | Current -> Requested patterns; identify affected publishers, Consumer filters and ACLs; leave blank if unchanged |
| F7 | Retention Policy | | Current -> Requested; leave blank if unchanged. Include retention migration and data-impact assessment. |
| F8 | Max Retention Duration | | Current -> Requested; leave blank if unchanged (e.g., 72h -> 168h) |
| F9 | Max Retained Storage | | Current -> Requested; leave blank if unchanged (e.g., 1GiB -> 2GiB) |
| F10 | Max Message Count | | Current -> Requested; leave blank if unchanged |
| F11 | Max Payload Size | | Leave blank if unchanged (max 1 MB) |
| F12 | Deduplication Window | | Leave blank if unchanged (e.g., 1m -> 2m) |
| F13 | Direct Replica Read Needed | | Leave blank if unchanged (Yes / No) |
| F14 | Per-Message TTL Needed | | Leave blank if unchanged (Yes / No) |
| F16 | Tighter Limit Pruning Sign-Off | [ ] Confirmed / N/A | Required if shrinking F8/F9/F10 or changing F7; record approved data-loss impact, migration and recovery plan |
| F17 | Reason for Change & Linked Request | | Reason, affected workloads, cutover window, linked Consumer/User requests and acceptance criteria (e.g., REQ-280) |

---

## 3. Delete Stream (Form ID: STR-03)

Stop affected workloads, coordinate revocation of obsolete access, and retire all bound Consumers before deleting the Stream. Deleting a Stream permanently destroys all stored messages across all 3 cluster replicas.

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | STR-03 / Delete Stream | Keep this row so SRE can identify the form type |
| F1 | Account Name | | Existing NATS Account ID (e.g., PAYMENTS) |
| F2 | Stream Name | | Existing uppercase Stream name (e.g., PAYMENTS_SANDBOX_EVENTS) |
| F3 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F18 | Consumers & Publishers Stopped | [ ] Confirmed | Identify affected owners and linked CON-03/USR requests; confirm publishers and workers are stopped, obsolete access revoked, and Consumers retired before Stream removal |
| F19 | Irreversible Deletion Sign-Off | [ ] Accepted | Acknowledge Phase 1 has no backup/restore and all stored Stream messages are permanently lost |
| F20 | Approved By | | Tech Lead or Stream Owner name and date |
