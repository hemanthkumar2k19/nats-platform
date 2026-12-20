# Account Onboarding Intake

Use these request tables to submit a new NATS Account request, quota update, or Account deletion. Shared fields use the same Field ID across all Account forms (for example, F1 is always Account / Domain Name, and F4-F6 are always JetStream quota fields).

> **When to Raise This Request:** An Account is an isolated tenant boundary for JetStream resource budgets (storage, stream count, and consumer count), not a per-microservice container. If your service runs under an existing domain Account or the DEFAULT sandbox, skip Account creation and identify applicable Stream, Consumer and User requests in the [Onboarding Guide](overview.md). SRE checks the existing Account readiness.

---

## 1. Create Account (Form ID: ACC-01)

Copy this table into your request ticket and complete the Input column:

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | ACC-01 / Create Account | Keep this row so SRE can identify the form type |
| F1 | Account / Domain Name | | Proposed short lowercase domain slug (3-20 lowercase letters, digits, or hyphens; e.g., payments). Platform derives Account ID (PAYMENTS) and Kubernetes name (payments) and checks for naming collisions. |
| F2 | Owning Team & Cost Center | | Owning team or business unit (e.g., Payments Platform) |
| F3 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F4 | Usable Retained Storage (GB) | | Total live retained data needed across all streams (e.g., 30 GB; never unlimited). Platform allocates 3x for R=3 replication (90 GB). |
| F5 | Expected Number of Streams | | Positive integer ceiling for JetStream streams (tier guidance: 5, 10, or 25) |
| F6 | Expected Total Consumers | | Total positive Consumer commitment across all streams (planning baseline: 50). Include the largest expected count per Stream for the broker's per-stream limit. |
| F7 | Isolation Justification | | Why an existing Account cannot be shared (e.g., independent domain quota and blast-radius boundary) |
| F8 | Plaintext VPC Compliance | [ ] Confirmed | Confirm VPC plaintext transport only (no raw PII/PCI unless encrypted by the application) |
| F9 | Phase 1 Boundaries Accepted | [ ] Confirmed | Confirm disk-backed file storage only (no memory-only streams) and no cross-account exports/imports |

---

## 2. Update Account Quota (Form ID: ACC-02)

Use this form to increase or decrease Account limits. Coordinate child Stream/Consumer commitments and actual usage before reducing a quota; increase parent quota before increasing child limits. See the [Resource Change Flow](../../platform-guides/resource.md#4-resource-change-flow).

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | ACC-02 / Update Account Quota | Keep this row so SRE can identify the form type |
| F1 | Account / Domain Name | | Existing uppercase Account ID (e.g., PAYMENTS) |
| F3 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F4 | Usable Retained Storage (GB) | | Current -> Requested GB; leave blank if unchanged (e.g., 30 GB -> 60 GB; SRE allocates 3x for R=3) |
| F5 | Expected Number of Streams | | Current -> Requested count; leave blank if unchanged (e.g., 10 -> 15) |
| F6 | Expected Total Consumers | | Current -> Requested total and largest per-Stream count; leave blank if unchanged (e.g., 50 -> 75 total). |
| F10 | Reason for Change & Linked Request | | Growth or reduction reason, affected child resources and linked requests (e.g., REQ-214) |

---

## 3. Delete Account (Form ID: ACC-03)

For full Account retirement, follow [Resource Decommissioning](../../platform-guides/resource.md#5-resource-decommissioning). Coordinate all affected workload owners, revoke obsolete application access and retire Consumers before Streams. SRE retains Platform User credentials until NACK cleanup completes. DEFAULT remains reserved for smoke tests.

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | ACC-03 / Delete Account | Keep this row so SRE can identify the form type |
| F1 | Account / Domain Name | | Existing uppercase Account ID (e.g., PAYMENTS_SANDBOX) |
| F3 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F11 | Dependencies Retired | [ ] Confirmed | List all Consumers, Streams, App Users, their owners and linked retirement requests; confirm cleanup is approved before Account removal |
| F12 | Workloads Stopped | [ ] Confirmed | Confirm all affected workloads are stopped/drained and cannot reconnect during cleanup |
| F13 | Irreversible Deletion Sign-Off | [ ] Accepted | Acknowledge Phase 1 has no automated backup/restore; Account deletion is permanent and non-rollbackable |
| F14 | Approved By | | Tech Lead or Account Owner name and date |
