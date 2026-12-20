# User & Subject ACL Onboarding Intake

Use these request tables to onboard a new microservice identity, update publish/subscribe or consumer permissions, rotate a static password, or delete a service user. Shared fields use the same Field ID across all User forms (for example, F1 is Account Name, F2 is Service Name, and F6/F7 are always Subject fields).

> **Why Subjects Live Here:** NATS has no standalone Subject object. Subjects are authorized through User ACLs (allow publish/subscribe rules) and, when persistence is needed, captured by a Stream. Core NATS services require Account readiness and approved User access before application acceptance.
>
> **Ordering Note:** Link the applicable Account, Stream and Consumer requests. SRE verifies Account and applicable Stream/Consumer readiness before activating Application User ACLs, per [Resource Lifecycle](../../platform-guides/resource.md).

---

## Subject Quick Check (Required for F6 and F7)

- **Canonical Standard:** See the complete [Subject Design & Platform Standards](../../platform-guides/subject.md) shared by Application Teams and Platform SRE.
- **Pattern:** <domain>.<entity>.<action> (extend on the right side only if sub-filtering is needed; typically 3-5 tokens, max 8; example: orders.order.created or payments.invoice.settled.v2).
- **Omit Env, Region & Account:** Never put environment, region, or account names in subject strings (sandbox exception: default.events in DEFAULT).
- **Token Rules:** Lowercase letters, digits, and hyphens only (a-z, 0-9, -); never start with $ or _; never put entity IDs, UUIDs, or timestamps inside subjects.

---

## 1. Create App User & Subject Access (Form ID: USR-01)

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | USR-01 / Create App User | Keep this row so SRE can identify the form type |
| F1 | Account Name | | Existing or requested NATS Account ID (e.g., PAYMENTS or DEFAULT) |
| F2 | Service Name | | Lowercase kebab-case service slug (e.g., order-worker). Platform creates order-worker-app-user and checks username, environment key and Secret name uniqueness. |
| F3 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F4 | Target K8s Workload Namespace | | All workload namespaces where SRE must deliver Secret order-worker-app-auth (user and password keys) |
| F5 | Messaging Mode | | Core NATS only / JetStream Publish / JetStream Consume / Both; identify any Core request/reply requirements |
| F6 | Publish Subjects | | Comma-separated concrete publish subjects (e.g., payments.order.created); no wildcard grants for new users |
| F7 | Subscribe / Reply Subjects | | Approved direct subscription subjects/patterns; identify responder subjects and requester inbox prefixes so SRE can grant scoped reply publishing when needed |
| F8 | Target Stream Name(s) | | Existing or requested uppercase Stream name(s), required for JetStream; identify INFO and explicitly justified point reads, including whether whole-Stream reads or only approved subject reads are required (DIRECT.GET requires allowDirect) |
| F9 | Target Consumer Name(s) | | Existing or requested exact Stream/Consumer pairs for JetStream consumption (e.g., PAYMENTS_ORDERS / order-worker-fulfillment) |
| F10 | Traffic & Max Payload Size | | Avg TPS, Peak TPS, Avg payload size, and Max payload size (max 1 MB; e.g., 50/150 TPS, 2 KiB/8 KiB) |
| F11 | Plaintext VPC Compliance | [ ] Confirmed | Confirm VPC plaintext transport only (no raw PII/PCI unless encrypted by the application) |

---

## 2. Update Subject ACLs or Consumer Bindings (Form ID: USR-02)

Use this form for ACL changes. SRE verifies dependencies and broker reload; coordinate app readiness, grants, revocations and acceptance before closure.

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | USR-02 / Update ACLs | Keep this row so SRE can identify the form type |
| F1 | Account Name | | Existing NATS Account ID (e.g., PAYMENTS) |
| F2 | Service Name | | Existing service slug or full username (e.g., order-worker or order-worker-app-user) |
| F3 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F6 | Publish Subjects | | Prefix with Add: or Remove: (e.g., Add: payments.order.cancelled) |
| F7 | Subscribe / Reply Subjects | | Prefix with Add: or Remove: (or leave blank if unchanged) |
| F8 | Target Stream Name(s) | | Stream(s) to bind/unbind INFO or explicitly justified point reads; identify capability and Add/Remove action |
| F9 | Target Consumer Name(s) | | Exact Stream/Consumer pairs to bind/unbind pull/ACK/INFO (Add/Remove) |
| F12 | Reason for Change & Linked Request | | Reason, resulting messaging mode, affected workloads, related requests, cutover and grant/revocation acceptance (e.g., REQ-308) |

---

## 3. Rotate User Password (Form ID: USR-03)

Because Phase 1 injects static passwords via Kubernetes Secrets and server environment variables, rotating a password requires a rolling restart of NATS brokers followed by restarting your application pods.

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | USR-03 / Rotate Password | Keep this row so SRE can identify the form type |
| F1 | Account Name | | Existing NATS Account ID (e.g., PAYMENTS) |
| F2 | Service Name | | Existing service slug or full username (e.g., order-worker-app-user) |
| F3 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F4 | Target K8s Workload Namespace | | All namespaces holding Secret <service>-app-auth to be updated |
| F13 | Coordinated Rollout Window Confirmed | [ ] Confirmed | Agree reconnect/outage window, stop affected workloads if required, restart after SRE confirms broker convergence, and verify new login; SRE checks old credential rejection |
| F12 | Reason for Change & Linked Request | | Scheduled credential rotation or incident reference (e.g., quarterly rotation REQ-410) |

---

## 4. Delete App User (Form ID: USR-04)

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | USR-04 / Delete App User | Keep this row so SRE can identify the form type |
| F1 | Account Name | | Existing NATS Account ID (e.g., PAYMENTS) |
| F2 | Service Name | | Existing service slug or full username (e.g., legacy-billing-app-user) |
| F3 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F4 | Target K8s Workload Namespace | | All namespaces where Secret <service>-app-auth can be cleaned up |
| F14 | Workloads Stopped | [ ] Confirmed | Confirm all affected workloads stopped/drained and cannot reconnect. Identify shared dependencies and linked Consumer/Stream retirement requests. |
| F15 | Irreversible Credential Removal Accepted | [ ] Accepted | Accept access revocation and fresh credential issuance if deleted credentials are unavailable |
| F16 | Approved By | | Tech Lead or Service Owner name and date |
