# NATS User & Permissions Platform Standards

SRE and Platform Team design standards for Authentication (AuthN) and Subject-Based Access Control (AuthZ / SBAC) across cluster administration, JetStream resource management, and application data-plane access ([nats-values.yaml](../../deploy/k8s/nats/dev-values/nats-values.yaml), [02-auth-secrets.yaml.example](../../deploy/k8s/nack/defaults/02-auth-secrets.yaml.example)). For runtime user lifecycle steps, see [User Operations](../operations/user.md).

> **Responsibility Isolation (User vs Account):** This guide is the single source of truth for all credentials and SBAC `allow` / `deny` permission profiles. Account JetStream quotas live in [Account Standards](account.md), and subject naming contracts live in [Subject Standards](subject.md).

---

## 1. Naming, Manifests & Ownership

| Artifact / Role | Platform Standard | Default Example |
| --- | --- | --- |
| System User (`$SYS`) | `sys-user` | sys-user |
| Platform User | `<account>-platform-user` (owner: SRE / NACK) | default-platform-user |
| Application User | `<account>-app-user` or `<service>-app-user` (owner: App Team / SRE ACL) | default-app-user |
| Broker Secret & Keys | Secret/nats-auth-secret (`sys-password`, `<account>-platform-password`, `<username>-password`) | sys-password, platform-password, app-password |
| Broker Env Vars | `NATS_SYS_PASSWORD`, `NATS_<ACCOUNT_UPPER>_PLATFORM_PASSWORD`, `NATS_<USER_UPPER>_PASSWORD` | `NATS_DEFAULT_APP_PASSWORD` |
| NACK / App Secrets | `<account>-platform-auth`, `<account>-app-auth` or `<service>-app-auth` (keys: `user`, `password`) | default-platform-auth, default-app-auth |
| Operator CLI Context | `nats-<username>-ctx` | nats-sys-user-ctx, nats-default-platform-user-ctx, nats-default-app-user-ctx |

---

## 2. Phase 1 Design Standards & Validations

Every user added in nats-values.yaml must align with its tier and explicit responsibility boundary:

| Role Type | Account Scope | Who Uses It | Primary Responsibility |
| --- | --- | --- | --- |
| System User (sys-user) | `$SYS` | SRE Team & nats-surveyor | Cluster/server health, `$SYS.>` telemetry, meta leader stepdown, server evacuate, and peer removal. |
| Platform User | Tenant (DEFAULT, `<ACCOUNT>`) | NACK Account CR & SRE Ops | Tenant JetStream lifecycle (Stream, Consumer, Account quota/leader reconciliation). |
| Application User | Tenant (DEFAULT, `<ACCOUNT>`) | Application Microservices | Data-plane publish, pull/ACK, and INFO/DIRECT.GET against SRE-provisioned streams and durable workers. |

### SRE vs App Responsibility Matrix

| Lifecycle Action | Owner | Enforced Mechanism |
| --- | --- | --- |
| Cluster / Server / Meta / Peer Ops | SRE Team (sys-user) | Helm + `nats` CLI (cluster.md, server.md) |
| Accounts, Users & SBAC Permissions | SRE Team (Manual Review) | Helm nats-values.yaml + Kubernetes Secrets |
| Streams & Durable Consumers | SRE Team (`<account>-platform-user`) | Declarative NACK CRDs (deploy/k8s/nack/tenants/<account>/) |
| Publish, Pull, Ack & Point Get | App Team (`<username>`) | NATS SDKs on approved business topics |

---

## 3. Guidelines & Guardrails

- **Management APIs + Approved Business Topics Only:** Never grant `>` wildcard publish/subscribe across all subjects. Business topics must comply with [Subject Standards](subject.md) (`default.>` for default tests).
- **Mandatory Explicit Deny Blocks:** Every Platform User and Application User must include an explicit `deny` list blocking higher-tier `$JS.API.*` and `$SYS.>` subjects (default-deny defense-in-depth).
- **Durable Pull Consumers Only:** Ephemeral and SDK OrderedConsumer calls issue `$JS.API.CONSUMER.CREATE.>` and are blocked (Permissions Violation) on Application Users. Apps bind strictly to SRE-provisioned durable NACK consumers.
- **Explicit Stream & Consumer Names:** Because `$JS.API.STREAM.NAMES` and `$JS.API.CONSUMER.NAMES.>` are denied to Application Users, apps must configure streamName and durableName explicitly (DEFAULT_EVENTS, default-worker).
- **Leader Stepdown Boundary:** Cluster consensus stepdown (`$JS.API.META.>`) and server ops (`$JS.API.SERVER.>`) belong strictly to sys-user, whereas stream/consumer leader stepdown belongs to the tenant Platform User.

---

## 4. SRE Onboarding Review & Provisioning Workflow

### 4.1 Intake Triggers & Pre-Approval Gate

Triggered by a submitted request from [User Onboarding Intake](../app-guides/onboarding/user-intake.md) using Form ID USR-01 (Create App User), USR-02 (Update ACLs), USR-03 (Rotate Password), or USR-04 (Delete App User). Validate every check before provisioning:

1. **Identity & Parent Account (USR-01 / F1, F2):** Verify parent Account exists (Ready=True) and service identity follows dedicated `<service>-app-user` naming (never share platform-user or sys-user).
2. **Workload Namespace (USR-01, USR-03, USR-04 / F4):** Confirm Target K8s Workload Namespace for delivering or cleaning up Secret/`<service>-app-auth`.
3. **Subject Validation (USR-01 & USR-02 / F6, F7):** Validate all publish and subscribe subjects against [Subject Standards](subject.md#2-phase-1-design-standards--validations) (`<domain>.<entity>.<action>[.<detail>]`, zero root `>`, zero env/region/account/ID tokens).
4. **Stream & Consumer Ordering (USR-01 & USR-02 / F8, F9):** If F5 uses JetStream, verify target Streams (STR-01) and Consumers (CON-01) exist (Ready=True) or are applied immediately before USR-01/USR-02 so ACLs bind cleanly in one rollout.
5. **Payload, Plaintext VPC & Deny Guardrails (USR-01 / F10, F11):** Confirm max payload <= 1 MB, non-PII/app-encrypted VPC compliance (F11), and mandatory explicit `deny` block (`STREAM.CREATE.>`, `CONSUMER.CREATE.>`, `STREAM.NAMES`, `CONSUMER.NAMES.>`, `META.>`, `SERVER.>`, `ACCOUNT.>`, `$SYS.>`).
6. **Update / Delete Guardrails:**
   - **USR-03 (Rotate Password):** Confirm coordinated app restart window accepted (F13).
   - **USR-04 (Delete App User):** Confirm workloads stopped (F14) and irreversible credential removal accepted (F15, F16).

### 4.2 App Form to YAML & Secret Translation

Translate App Team form inputs into [nats-values.yaml](../../deploy/k8s/nats/dev-values/nats-values.yaml), Secret/nats-auth-secret, and Secret/`<service>-app-auth`:

| Field ID | App Form Field Name | Forms Used | SRE Translation / Rule | Target YAML / Secret Field |
| --- | --- | --- | --- | --- |
| F1 | Account Name | USR-01 to USR-04 | Uppercase `<ACCOUNT>` block | `config.merge.accounts.<ACCOUNT>.users` |
| F2 | Service Name | USR-01 to USR-04 | Derive `<username>` = `<service>-app-user`, env `NATS_<USER_UPPER>_PASSWORD`, key `<username>-password` | `users[].user`, `container.env`, Secret/nats-auth-secret, Secret/`<service>-app-auth` |
| F4 | Target K8s Workload Namespace | USR-01, USR-03, USR-04 | Create/sync or delete Secret/`<service>-app-auth` in app namespace if outside nats | Workload namespace Secret/`<service>-app-auth` (`user`, `password`) |
| F6 | Publish Subjects | USR-01, USR-02 | Validated business publish topics (`allow` list per subject.md) | `permissions.publish.allow` |
| F7 | Subscribe / Reply Subjects | USR-01, USR-02 | Validated Core/Reply subscribe topics (`allow` list per subject.md) | `permissions.subscribe.allow` |
| F8 | Target Stream Name(s) | USR-01, USR-02 | When F5 uses JetStream: add `$JS.API.STREAM.INFO.<STREAM>`, `$JS.API.STREAM.MSG.GET.<STREAM>`, `$JS.API.DIRECT.GET.<STREAM>.>` | `permissions.publish.allow` |
| F9 | Target Consumer Name(s) | USR-01, USR-02 | When F5 uses JetStream Consume/Both: add `$JS.API.CONSUMER.MSG.NEXT.<STREAM>.<CONSUMER>`, `$JS.ACK.<STREAM>.<CONSUMER>.>`, `$JS.API.CONSUMER.INFO.<STREAM>.<CONSUMER>` | `permissions.publish.allow` |
| F3, F5, F10-F16 | Contact, Mode, Traffic, Sign-Offs | USR-01 to USR-04 | Validated for capacity/VPC compliance & audit trail | No direct YAML field |
| Platform-Fixed | *(Not on App Form)* | All | Unquoted `<< $NATS_<USER_UPPER>_PASSWORD >>`, `_INBOX.>` subscribe allow (plus `_INBOX.>` publish allow when F7 includes Request-Reply responder), and mandatory admin/system `deny` lists | `users[].password`, `subscribe.allow`, `publish.allow`, `publish.deny`, `subscribe.deny` |

### 4.3 Fulfillment Execution & App Handoff

Execute manually in [User Operations](../operations/user.md):

- **Create App User (USR-01):** Provision nats-auth-secret + `<service>-app-auth` (2.1 Create) and deliver `<service>-app-auth` to Target Workload Namespace (F4) if pods run outside nats -> update `container.env` and `users:` in nats-values.yaml -> `helm upgrade nats` (sequential pod roll for new env var) -> verify `pub` / `next` / denied `stream ls`.
- **Update ACLs (USR-02):** Follow 2.2 Update Option A (edits `permissions` only -> zero-downtime SIGHUP live reload via reloader).
- **Rotate Password (USR-03):** Follow 2.2 Update Option B (patch nats-auth-secret + `<service>-app-auth` in both nats and F4 namespace -> meta stepdown -> `kubectl rollout restart sts/nats` -> app team rolls workload pods).
- **Delete App User (USR-04):** Follow 2.3 Delete (remove user & env var from nats-values.yaml, delete Secrets in nats and F4 namespace, verify Authorization Violation).
- **Requester Handoff:** Return endpoint (`nats://${NATS_CLIENT_NLB}:4222` or `nats://nats-svc.nats.svc.cluster.local:4222`), Secret name (`<service>-app-auth` in F4 namespace), username (`<service>-app-user`), Account, Stream, Consumer, and approved publish/subscribe subjects.

---

## 5. Phase 1 Scope Boundary

- **Password Injection via `container.env`:** Phase 1 uses static nats.conf passwords sourced from Kubernetes Secrets; rotating a password requires rolling StatefulSet/nats (user.md Option B).
- **Secretless Operator / JWT Auth:** Decentralized Operator/NKey/JWT credentials (`.creds`) and zero-downtime credential rotation are deferred to Phase 2 ([Scope](../scope.md)).

---

## 6. Permission Profiles Reference

### 6.1 System User (`sys-user`, `$SYS` Account)

Unrestricted `$SYS` privileges for cluster diagnostics, Surveyor scraping, and server/meta Raft operations:

- `$SYS.REQ.SERVER.PING` - Server ping and latency monitoring.
- `$SYS.REQ.SERVER.STATZ` - Server metrics and JetStream cluster reports.
- `$SYS.REQ.SERVER.CONNZ` - Client connection listings and telemetry.
- `$SYS.REQ.ACCOUNT.STATZ` - Account resource reports.
- `$SYS.>` - Server event advisories, meta consensus state, and system logging.

### 6.2 Platform User (`<account>-platform-user`, Tenant Account)

#### Allow
| Subject | API | Reason |
| --- | --- | --- |
| `$JS.API.STREAM.>` | Stream Management (Publish) | Create, update, purge, snapshot, restore, stepdown/peer rebalance, and delete streams. |
| `$JS.API.CONSUMER.>` | Consumer Management (Publish) | Create, update, pause, stepdown, inspect, and delete consumers. |
| `$JS.API.ACCOUNT.>` | Account Administration (Publish) | Inspect and manage JetStream account quotas and templates. |
| `$JS.API.INFO` | Account Info (Publish) | Query JetStream capacity utilization and resource counts. |
| `_INBOX.>` | Reply Inbox (Publish/Subscribe) | Receive NACK / CLI JetStream API replies. |

#### Deny
| Subject | API | Reason |
| --- | --- | --- |
| `$JS.API.ACCOUNT.PURGE` | Account Purge (Publish) | Block single-command account wiping; enforce stream-by-stream decommissioning. |
| `$JS.API.STREAM.MSG.DELETE.>` | Message Tampering (Publish) | Protect audit log immutability; prevent point message deletion. |
| `$JS.API.META.>` | Cluster Meta (Publish) | Reserved strictly for sys-user (`$SYS`) cluster consensus operations. |
| `$JS.API.SERVER.>` | Server Ops (Publish) | Reserved strictly for sys-user (`$SYS`) server evacuate/remove operations. |
| `$SYS.>` | System Telemetry (Publish/Subscribe) | Reserved strictly for sys-user (`$SYS`). |

### 6.3 Application User (`<account>-app-user`, Tenant Account)

#### Allow
| Subject | API | Reason |
| --- | --- | --- |
| `$JS.API.CONSUMER.MSG.NEXT.<STREAM>.<CONSUMER>` | Consumer Next (Publish) | Request next message batch for SRE-provisioned durable pull workers. |
| `$JS.ACK.<STREAM>.<CONSUMER>.>` | Consumer Ack (Publish) | Acknowledge processed messages (Ack, Nak, Term, InProgress). |
| `$JS.API.CONSUMER.INFO.<STREAM>.<CONSUMER>` | Consumer Info (Publish) | Inspect consumer state during SDK startup and health checks. |
| `$JS.API.STREAM.INFO.<STREAM>` | Stream Info (Publish) | Inspect stream status and bounds during SDK initialization. |
| `$JS.API.STREAM.MSG.GET.<STREAM>` | Direct Msg Get (Publish) | Retrieve individual message by sequence or last-by-subject. |
| `$JS.API.DIRECT.GET.<STREAM>.>` | Direct Scale Get (Publish) | High-performance read directly from stream replicas. |
| `_INBOX.>` | Reply Inbox (Subscribe) | Receive PubAck, pull batches, and JetStream API replies. |

#### Deny
| Subject | API | Reason |
| --- | --- | --- |
| `$JS.API.STREAM.CREATE.>` | Stream Create (Publish) | Block unauthorized stream creation outside NACK. |
| `$JS.API.STREAM.UPDATE.>` | Stream Update (Publish) | Block altering retention, storage, max bytes, or subjects. |
| `$JS.API.STREAM.DELETE.>` | Stream Delete (Publish) | Block unauthorized stream deletion. |
| `$JS.API.STREAM.PURGE.>` | Stream Purge (Publish) | Block clearing persisted stream data. |
| `$JS.API.STREAM.MSG.DELETE.>` | Message Delete (Publish) | Block deleting individual persisted messages. |
| `$JS.API.STREAM.SNAPSHOT.>` | Stream Snapshot (Publish) | Block triggering heavy backup snapshots. |
| `$JS.API.STREAM.RESTORE.>` | Stream Restore (Publish) | Block overwriting existing streams. |
| `$JS.API.STREAM.LIST` / `$JS.API.STREAM.NAMES` | Stream Discovery (Publish) | Block enumerating all account streams. |
| `$JS.API.CONSUMER.CREATE.>` | Consumer Create (Publish) | Block durable, ephemeral, or ordered consumer creation outside NACK. |
| `$JS.API.CONSUMER.DELETE.>` | Consumer Delete (Publish) | Block deleting provisioned consumers. |
| `$JS.API.CONSUMER.PAUSE.>` | Consumer Pause (Publish) | Block pausing message deliveries. |
| `$JS.API.CONSUMER.LIST.>` / `$JS.API.CONSUMER.NAMES.>` | Consumer Discovery (Publish) | Block enumerating all stream consumers. |
| `$JS.API.*.LEADER.STEPDOWN.>` | Leader Stepdown (Publish) | Block disrupting stream or consumer Raft leaders. |
| `$JS.API.*.PEER.>` | Peer Operations (Publish) | Block modifying Raft replica topology. |
| `$JS.API.ACCOUNT.PURGE` | Account Purge (Publish) | Block wiping all stream data across the account. |
| `$JS.API.ACCOUNT.>` | Account Admin (Publish) | Block modifying account JetStream limits. |
| `$JS.API.META.>` / `$JS.API.SERVER.>` | Cluster Meta / Server (Publish) | Block cluster consensus and server placement controls. |
| `$SYS.>` | System Telemetry (Publish/Subscribe) | Block access to server internals, cluster events, and metrics. |
