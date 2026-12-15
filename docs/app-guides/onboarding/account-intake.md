# Account Onboarding Intake

Use these request tables to submit a new NATS Account request, quota update, or Account deletion. Shared fields use the same Field ID across all Account forms (for example, F1 is always Account / Domain Name, and F4-F6 are always JetStream quota fields).

> **When to Raise This Request:** An Account is an isolated tenant boundary for JetStream resource budgets (storage, stream count, and consumer count), not a per-microservice container. If your service runs under an existing domain Account or the DEFAULT sandbox, skip this form and start with User Onboarding.

---

## 1. Create Account (Form ID: ACC-01)

Copy this table into your request ticket and complete the Input column:

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | ACC-01 / Create Account | Keep this row so SRE can identify the form type |
| F1 | Account / Domain Name | | Proposed short lowercase domain slug (3-20 lowercase letters, digits, or hyphens; e.g., payments). Platform derives Account ID (PAYMENTS) and Kubernetes name (payments). |
| F2 | Owning Team & Cost Center | | Owning team or business unit (e.g., Payments Platform) |
| F3 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F4 | Usable Retained Storage (GB) | | Total live retained data needed across all streams (e.g., 30 GB; never unlimited). Platform allocates 3x for R=3 replication (90 GB). |
| F5 | Expected Number of Streams | | Positive integer ceiling for JetStream streams (tier guidance: 5, 10, or 25) |
| F6 | Expected Total Consumers | | Positive integer ceiling across all streams (default baseline: 50) |
| F7 | Isolation Justification | | Why an existing Account cannot be shared (e.g., independent domain quota and blast-radius boundary) |
| F8 | Plaintext VPC Compliance | [ ] Confirmed | Confirm VPC plaintext transport only (no raw PII/PCI unless encrypted by the application) |
| F9 | Phase 1 Boundaries Accepted | [ ] Confirmed | Confirm disk-backed file storage only (no memory-only streams) and no cross-account exports/imports |

---

## 2. Update Account Quota (Form ID: ACC-02)

Use this form when an existing Account needs higher JetStream storage, stream, or consumer ceilings. Decreasing limits below current live usage is not permitted without trimming streams or consumers first.

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | ACC-02 / Update Account Quota | Keep this row so SRE can identify the form type |
| F1 | Account / Domain Name | | Existing uppercase Account ID (e.g., PAYMENTS) |
| F3 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F4 | Usable Retained Storage (GB) | | Current -> Requested GB; leave blank if unchanged (e.g., 30 GB -> 60 GB; SRE allocates 3x for R=3) |
| F5 | Expected Number of Streams | | Current -> Requested count; leave blank if unchanged (e.g., 10 -> 15) |
| F6 | Expected Total Consumers | | Current -> Requested count; leave blank if unchanged (e.g., 50 -> 75) |
| F10 | Reason for Change & Linked Request | | Growth driver or ticket reference (e.g., adding 2 settlement streams under REQ-214) |

---

## 3. Delete Account (Form ID: ACC-03)

Accounts cannot be deleted while any Users, Streams, or Consumers still exist inside them. Complete Consumer, Stream, and User retirement requests first (Decommission Order: Consumer -> Stream -> User -> Account).

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | ACC-03 / Delete Account | Keep this row so SRE can identify the form type |
| F1 | Account / Domain Name | | Existing uppercase Account ID (e.g., PAYMENTS_SANDBOX) |
| F3 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F11 | Dependencies Retired | [ ] Confirmed | Confirm all Consumers, Streams, and App Users under this Account are retired or queued before Account removal |
| F12 | Workloads Stopped | [ ] Confirmed | Confirm all application workloads using this Account are scaled to zero |
| F13 | Irreversible Deletion Sign-Off | [ ] Accepted | Acknowledge Phase 1 has no automated backup/restore; Account deletion is permanent and non-rollbackable |
| F14 | Approved By | | Tech Lead or Account Owner name and date |
