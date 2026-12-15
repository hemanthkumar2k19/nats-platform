# NATS User & Permissions Platform Standards

SRE standards for Authentication (AuthN) and Subject-Based Access Control (AuthZ / SBAC) across cluster ops, JetStream management, and application data-plane access ([nats-values.yaml](../../deploy/k8s/nats/dev-values/nats-values.yaml), [02-auth-secrets.yaml.example](../../deploy/k8s/nack/defaults/02-auth-secrets.yaml.example)). Runtime steps live in [User Operations](../operations/user.md).

> **Scope Isolation:** This guide is the single source of truth for credentials and SBAC `allow` / `deny` profiles. Account quotas live in [Account Standards](account.md); subject naming lives in [Subject Standards](subject.md).

---

## 1. User Standards & Form-to-YAML Mapping

### Roles & Ownership

| Role Type | Account & Naming | Secret & CLI Context | Responsibility |
| --- | --- | --- | --- |
| System User | `$SYS` -> `sys-user` | Secret/nats-auth-secret (`sys-password`), nats-sys-user-ctx | SRE & Surveyor cluster health, `$SYS.>` metrics, meta/server ops |
| Platform User | Tenant -> `<account>-platform-user` | nats-auth-secret + `<account>-platform-auth`, nats-`<account>`-platform-user-ctx | NACK Account CR & SRE tenant Stream/Consumer lifecycle |
| Application User | Tenant -> `<service>-app-user` (or `<account>-app-user`) | nats-auth-secret + `<service>-app-auth`, nats-`<username>`-ctx | App publish, durable pull/ACK, INFO/DIRECT.GET on approved subjects |

### Form-to-YAML & Secret Translation (USR-01..04)

Triggered by [User Onboarding Intake](../app-guides/onboarding/user-intake.md) (USR-01 Create, USR-02 Update ACLs, USR-03 Rotate Password, USR-04 Delete):

| Intake Ref & Field | Target YAML / Secret Field | Naming, Validation & SRE Rule |
| --- | --- | --- |
| F1: Account Name (USR-01..04) | `config.merge.accounts.<ACCOUNT>.users` | Parent Account must exist and be Ready=True |
| F2: Service Name (USR-01..04) | `users[].user`, `container.env`, Secret/nats-auth-secret, Secret/`<service>-app-auth` | Derive `<username>` = `<service>-app-user`, env `NATS_<USER_UPPER>_PASSWORD` (replace `-` with `_`), key `<username>-password` (never share platform/sys users) |
| F4: Target K8s Workload Namespace (USR-01, USR-03, USR-04) | Workload namespace Secret/`<service>-app-auth` | Create/sync or delete Secret (`user`, `password` keys) in app namespace if pods run outside nats |
| F6: Publish Subjects (USR-01..02) | `permissions.publish.allow` | Validate against [Subject Standards](subject.md#11-naming-wildcard-versioning--form-enforcement-rules); zero root `>` |
| F7: Subscribe / Reply Subjects (USR-01..02) | `permissions.subscribe.allow` | Validate against [Subject Standards](subject.md#11-naming-wildcard-versioning--form-enforcement-rules) |
| F8: Target Stream Name(s) (USR-01..02) | `permissions.publish.allow` | When F5 uses JetStream: add `$JS.API.STREAM.INFO.<STREAM>`, `$JS.API.STREAM.MSG.GET.<STREAM>`, `$JS.API.DIRECT.GET.<STREAM>.>` |
| F9: Target Consumer Name(s) (USR-01..02) | `permissions.publish.allow` | When F5 uses JetStream Consume/Both: add `$JS.API.CONSUMER.MSG.NEXT.<STREAM>.<CONSUMER>`, `$JS.ACK.<STREAM>.<CONSUMER>.>`, `$JS.API.CONSUMER.INFO.<STREAM>.<CONSUMER>` |
| F3, F5, F10-F16: Governance & Sign-Offs | Audit Log / Review | Check max payload <= 1 MB (F10), VPC non-PII (F11), rollout window (F13), stopped pods & delete sign-off (F14-F16) |
| Platform-Fixed (Not on Form) | `users[].password`, `subscribe.allow`, `publish.allow`, `deny` | Expand `<< $NATS_<USER_UPPER>_PASSWORD >>` unquoted; allow `_INBOX.>` subscribe (+ `_INBOX.>` publish if F7 has Request-Reply responder); apply full mandatory `deny` profile (Section 4.3) |

---

## 2. SRE Provisioning Workflow & Guardrails

- **RBAC Guardrails:** Always attach explicit `deny` overrides on Platform and App Users (durable NACK pull only -- `$JS.API.CONSUMER.CREATE.>`, `STREAM.NAMES`, `CONSUMER.NAMES.>`, `META.>`, `SERVER.>`, and `$SYS.>` are blocked on apps, forcing apps to configure streamName/durableName explicitly; `$JS.API.META.>` and `$JS.API.SERVER.>` belong solely to sys-user).
- **Consumer Ordering Gate:** For JetStream Consume/Both (F5), confirm target Streams (STR-01) and Consumers (CON-01) are Ready=True (or applied right before USR-01/USR-02) so pull/ACK ACLs bind cleanly in one rollout.
- **Execution in [User Operations](../operations/user.md):**
  - **USR-01 (Create):** Patch nats-auth-secret + create `<service>-app-auth` (2.1 Create; mirror to F4 namespace if outside nats) -> add `container.env` + `users:` in nats-values.yaml -> `helm upgrade nats` (sequential pod roll) -> verify `pub` / `next` / blocked `stream ls`.
  - **USR-02 (Update ACLs):** Run 2.2 Update Option A (edits `permissions` only -> zero-downtime SIGHUP live reload via reloader).
  - **USR-03 (Rotate Password):** Run 2.2 Update Option B (patch Secrets in nats and F4 namespace -> meta stepdown -> `kubectl rollout restart sts/nats` -> app team rolls workload pods).
  - **USR-04 (Delete):** Confirm pods stopped (F14) -> run 2.3 Delete (remove user & env var from nats-values.yaml, delete Secrets in nats and F4 namespace, verify Authorization Violation).
- **Requester Handoff:** Return endpoint (`nats://${NATS_CLIENT_NLB}:4222` or `nats://nats-svc.nats.svc.cluster.local:4222`), Secret name (`<service>-app-auth` in F4 namespace), `<username>`, Account, Stream, Consumer, and approved subjects.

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

### 4.3 Application User (`<account>-app-user`, Tenant Account)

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
