# User & Subject ACL Onboarding Intake

Use these request tables to onboard a new microservice identity, update publish/subscribe or consumer permissions, rotate a static password, or delete a service user. Shared fields use the same Field ID across all User forms (for example, F1 is Account Name, F2 is Service Name, and F6/F7 are always Subject fields).

> **Why Subjects Live Here:** NATS has no standalone Subject object. Subjects are authorized through User ACLs (allow publish/subscribe rules) and, when persistence is needed, captured by a Stream. Core NATS services stop after USR-01 provisioning.
>
> **Ordering Note for Consumers:** If your service consumes from a JetStream Stream, ensure the Stream (STR-01) and Durable Consumer (CON-01) exist or are requested alongside this form so SRE binds exact pull and ACK permissions in one rollout.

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
| F2 | Service Name | | Lowercase kebab-case service slug (e.g., order-worker). Platform creates order-worker-app-user. |
| F3 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F4 | Target K8s Workload Namespace | | Namespace where app pods run so SRE delivers Secret order-worker-app-auth (user and password keys) |
| F5 | Messaging Mode | | Core NATS only / JetStream Publish / JetStream Consume / Both |
| F6 | Publish Subjects | | Comma-separated fully scoped subjects or domain subtrees (e.g., payments.order.created) |
| F7 | Subscribe / Reply Subjects | | Subjects app subscribes to directly (Core NATS / Request-Reply responder, e.g., payments.order.validate) |
| F8 | Target Stream Name(s) | | Existing or requested uppercase Stream name(s) if using JetStream (e.g., PAYMENTS_ORDERS) |
| F9 | Target Consumer Name(s) | | Existing or requested Durable Consumer name(s) if consuming (e.g., order-worker-fulfillment) |
| F10 | Traffic & Max Payload Size | | Avg TPS, Peak TPS, Avg payload size, and Max payload size (max 1 MB; e.g., 50/150 TPS, 2 KiB/8 KiB) |
| F11 | Plaintext VPC Compliance | [ ] Confirmed | Confirm VPC plaintext transport only (no raw PII/PCI unless encrypted by the application) |

---

## 2. Update Subject ACLs or Consumer Bindings (Form ID: USR-02)

Use this form for permission updates (zero-downtime live reload on NATS brokers).

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | USR-02 / Update ACLs | Keep this row so SRE can identify the form type |
| F1 | Account Name | | Existing NATS Account ID (e.g., PAYMENTS) |
| F2 | Service Name | | Existing service slug or full username (e.g., order-worker or order-worker-app-user) |
| F3 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F6 | Publish Subjects | | Prefix with Add: or Remove: (e.g., Add: payments.order.cancelled) |
| F7 | Subscribe / Reply Subjects | | Prefix with Add: or Remove: (or leave blank if unchanged) |
| F8 | Target Stream Name(s) | | Stream(s) to bind or unbind read/info access (e.g., Add: PAYMENTS_ORDERS) |
| F9 | Target Consumer Name(s) | | Durable Consumer(s) to bind or unbind pull/ACK access (e.g., Add: order-worker-audit) |
| F12 | Reason for Change & Linked Request | | Business/feature reason and related stream/consumer ticket (e.g., REQ-308) |

---

## 3. Rotate User Password (Form ID: USR-03)

Because Phase 1 injects static passwords via Kubernetes Secrets and server environment variables, rotating a password requires a rolling restart of NATS brokers followed by restarting your application pods.

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | USR-03 / Rotate Password | Keep this row so SRE can identify the form type |
| F1 | Account Name | | Existing NATS Account ID (e.g., PAYMENTS) |
| F2 | Service Name | | Existing service slug or full username (e.g., order-worker-app-user) |
| F3 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F4 | Target K8s Workload Namespace | | Namespace holding Secret <service>-app-auth to be updated |
| F13 | Coordinated Rollout Window Confirmed | [ ] Confirmed | Confirm app team will restart workload pods to pick up the rotated Secret after broker rollout |
| F12 | Reason for Change & Linked Request | | Scheduled credential rotation or incident reference (e.g., quarterly rotation REQ-410) |

---

## 4. Delete App User (Form ID: USR-04)

| Field ID | Field Name | Input | Guidance & Example |
| --- | --- | --- | --- |
| - | Form ID / Action | USR-04 / Delete App User | Keep this row so SRE can identify the form type |
| F1 | Account Name | | Existing NATS Account ID (e.g., PAYMENTS) |
| F2 | Service Name | | Existing service slug or full username (e.g., legacy-billing-app-user) |
| F3 | Technical Contact | | Owner email and team channel (e.g., owner@company.com / #payments-dev) |
| F4 | Target K8s Workload Namespace | | Namespace where Secret <service>-app-auth can be cleaned up |
| F14 | Workloads Stopped | [ ] Confirmed | Confirm all application pods authenticating as this user are scaled to zero |
| F15 | Irreversible Credential Removal Accepted | [ ] Accepted | Acknowledge deleted credentials cannot be rolled back once Secrets are removed |
| F16 | Approved By | | Tech Lead or Service Owner name and date |
