# NATS User & Permissions Platform Standards

SRE standards for Authentication (AuthN) and Subject-Based Access Control (AuthZ / SBAC) across cluster ops, JetStream management, and application data-plane access ([nats-values.yaml](../../deploy/k8s/nats/dev-values/nats-values.yaml), [02-auth-secrets.yaml.example](../../deploy/k8s/nack/defaults/02-auth-secrets.yaml.example)). Runtime steps live in [User Operations](../operations/user.md).

> **Scope Isolation:** This guide is the single source of truth for credentials and SBAC `allow` / `deny` profiles. Account quotas live in [Account Standards](account.md); subject naming lives in [Subject Standards](subject.md).

---

## 1. User Standards & Form-to-YAML Mapping

### Roles & Ownership

| Role Type | Target Account | Naming Convention | Responsibility |
| --- | --- | --- | --- |
| System User | `$SYS` | `sys-user` | SRE & Surveyor cluster health, `$SYS.>` telemetry, meta/server ops |
| Platform User | Tenant (`DEFAULT`, `<ACCOUNT>`) | `<account>-platform-user` | NACK Account CR and SRE tenant Stream/Consumer lifecycle |
| Application User | Tenant (`DEFAULT`, `<ACCOUNT>`) | `<service>-app-user` (or `<account>-app-user`) | App publish, durable pull/ACK, INFO/DIRECT.GET on approved subjects |

### Form-to-YAML & Secret Translation (USR-01..04)

Triggered by [User Onboarding Intake](../app-guides/onboarding/user-intake.md) (USR-01 Create, USR-02 Update ACLs, USR-03 Rotate Password, USR-04 Delete):

| Intake Ref & Field | Target File / Artifact | Target Field / Key | Validation & SRE Rule |
| --- | --- | --- | --- |
| F1: Account Name (USR-01..04) | deploy/k8s/nats/dev-values/nats-values.yaml | `config.merge.accounts.<ACCOUNT>.users` | Parent Account must exist and be Ready=True |
| F2: Service Name (USR-01..04) | deploy/k8s/nats/dev-values/nats-values.yaml | `users[].user`, `container.env.NATS_<USER_UPPER>_PASSWORD` | Derive `<username>` = `<service>-app-user`; replace `-` with `_` in `<USER_UPPER>` (never share platform/sys users) |
| F2: Service Name (USR-01, USR-03, USR-04) | Secret/nats-auth-secret (namespace nats) | `<username>-password` | Holds broker-side static password |
| F2: Service Name (USR-01, USR-03, USR-04) | Secret/`<service>-app-auth` (namespace nats) | `user`, `password` | Holds service credentials (`nats-<username>-ctx` CLI context) |
| F4: Target K8s Workload Namespace (USR-01, USR-03, USR-04) | Workload namespace Secret/`<service>-app-auth` | `user`, `password` | Deliver or clean up Secret in target app namespace if pods run outside nats |
| F6: Publish Subjects (USR-01..02) | deploy/k8s/nats/dev-values/nats-values.yaml | `permissions.publish.allow` | Validate against [Subject Standards](subject.md#11-naming-wildcard-versioning--form-enforcement-rules); zero root `>` |
| F7: Subscribe / Reply Subjects (USR-01..02) | deploy/k8s/nats/dev-values/nats-values.yaml | `permissions.subscribe.allow` | Validate against [Subject Standards](subject.md#11-naming-wildcard-versioning--form-enforcement-rules) |
| F8: Target Stream Name(s) (USR-01..02) | deploy/k8s/nats/dev-values/nats-values.yaml | `permissions.publish.allow` | When F5 uses JetStream: add `$JS.API.STREAM.INFO.<STREAM>`; add `$JS.API.STREAM.MSG.GET.<STREAM>` and `$JS.API.DIRECT.GET.<STREAM>.>` only when Consume/Both or point-read lookups are needed (`DIRECT.GET` also requires `allowDirect: true` on Stream) |
| F9: Target Consumer Name(s) (USR-01..02) | deploy/k8s/nats/dev-values/nats-values.yaml | `permissions.publish.allow` | When F5 uses JetStream Consume/Both: add `$JS.API.CONSUMER.MSG.NEXT.<STREAM>.<CONSUMER>`, `$JS.ACK.<STREAM>.<CONSUMER>.>`, `$JS.API.CONSUMER.INFO.<STREAM>.<CONSUMER>` |
| F3, F5, F10-F16: Governance & Sign-Offs | Request Ticket | Audit Log | Check max payload <= 1 MB (F10), VPC non-PII (F11), rollout window (F13), stopped pods & delete sign-off (F14-F16) |
| Platform-Fixed (Not on Form) | deploy/k8s/nats/dev-values/nats-values.yaml | `users[].password`, `subscribe.allow`, `publish.allow`, `deny` | Expand `<< $NATS_<USER_UPPER>_PASSWORD >>` unquoted; allow `_INBOX.>` subscribe (plus `_INBOX.>` publish if F7 has Request-Reply responder); apply full mandatory `deny` profile (Section 4.3) |

---

## 2. SRE Onboarding Review & Trigger Routing

### 2.1 Pre-Approval Guardrails
- Always enforce explicit `deny` overrides on Platform Users and App Users (Section 4.2 and 4.3).
- Block `$JS.API.CONSUMER.CREATE.>`, `STREAM.NAMES`, and `CONSUMER.NAMES.>` on all App Users so services use durable NACK pull consumers and configure streamName/durableName explicitly.
- Reserve `$JS.API.META.>` and `$JS.API.SERVER.>` strictly for sys-user; Tenant stream/consumer stepdown belongs to `<account>-platform-user`.
- Confirm parent Account (ACC-01), Streams (STR-01), and Consumers (CON-01) exist before approving JetStream Consume ACLs (F8, F9), and enforce max payload <= 1 MB (F10) plus VPC non-PII sign-off (F11).

### 2.2 Action Routing & Handoff

| Form & Action | Pre-Condition Check | Cross-Resource Dependencies | Operations SOP | Completion Output |
| --- | --- | --- | --- | --- |
| USR-01: Create App User | Account Ready=True; F6/F7 valid; F10/F11 approved | Requires parent Streams (STR-01) and Consumers (CON-01) Ready if F5 consumes from JetStream | [User Create](../operations/user.md#21-create) | Return NLB/ClusterIP endpoint, `<service>-app-auth` Secret (F4 namespace), `<username>`, Account/Stream/Consumer names, and approved subjects |
| USR-02: Update ACLs | New F6/F7 subjects compliant; new F8/F9 CRs Ready | Synced after [Consumer Create / Delete](consumer.md) or [Stream Create](stream.md) | [User Update Option A](../operations/user.md#option-a-update-permissions-allow--deny-acls----zero-downtime-sighup) | Confirm updated publish/subscribe/consumer ACLs live (`SIGHUP` zero-downtime) |
| USR-03: Rotate Password | Coordinated broker + app restart window accepted (F13) | Triggers broker StatefulSet rollout + workload pod restart in F4 namespace | [User Update Option B](../operations/user.md#option-b-rotate-password-secret-update--rolling-pod-restart) | Confirm new Secret synced to F4 namespace and old password rejected |
| USR-04: Delete App User | Workloads scaled to zero (F14); irreversible sign-off (F15, F16) | Retire any exclusive Consumers (CON-03) first if decommissioning service; triggered by ACC-03 for cleanup | [User Delete](../operations/user.md#23-delete) | Confirm user removed from `nats-values.yaml` and Secrets deleted in nats & F4 namespace |

---

## 3. Phase 1 Scope Boundary

- **Static Passwords via `container.env`:** Phase 1 uses Kubernetes Secrets expanded into server env vars (rotating passwords requires rolling StatefulSet/nats).
- **Secretless Operator / NKey+JWT Auth:** Decentralized `.creds` and zero-downtime credential rotation are deferred to Phase 2 ([Scope](../scope.md)).

---

## 4. Permission Profiles Reference

### 4.1 System User (`sys-user`, `$SYS` Account)

Unrestricted `$SYS` privileges for cluster diagnostics, Surveyor scraping, and server/meta Raft operations:

- `$SYS.REQ.SERVER.PING` - Server ping and latency monitoring.
- `$SYS.REQ.SERVER.STATZ` - Server metrics and JetStream cluster reports.
- `$SYS.REQ.SERVER.CONNZ` - Client connection listings and telemetry.
- `$SYS.REQ.ACCOUNT.STATZ` - Account resource reports.
- `$SYS.>` - Server event advisories, meta consensus state, and system logging.

### 4.2 Platform User (`<account>-platform-user`, Tenant Account)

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

### 4.3 Application User (`<service>-app-user`, Tenant Account)

#### Allow
| Subject | API | Reason |
| --- | --- | --- |
| `$JS.API.CONSUMER.MSG.NEXT.<STREAM>.<CONSUMER>` | Consumer Next (Publish) | Request next message batch for SRE-provisioned durable pull workers. |
| `$JS.ACK.<STREAM>.<CONSUMER>.>` | Consumer Ack (Publish) | Acknowledge processed messages (Ack, Nak, Term, InProgress). |
| `$JS.API.CONSUMER.INFO.<STREAM>.<CONSUMER>` | Consumer Info (Publish) | Inspect consumer state during SDK startup and health checks. |
| `$JS.API.STREAM.INFO.<STREAM>` | Stream Info (Publish) | Inspect stream status and bounds during SDK initialization. |
| `$JS.API.STREAM.MSG.GET.<STREAM>` | Direct Msg Get (Publish) | Retrieve individual message by sequence or last-by-subject. |
| `$JS.API.DIRECT.GET.<STREAM>.>` | Direct Scale Get (Publish) | High-performance read directly from stream replicas (requires `allowDirect: true` on Stream). |
| `_INBOX.>` | Reply Inbox (Subscribe) | Receive PubAck, pull batches, and JetStream API replies (+ Publish if Request-Reply responder). |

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
