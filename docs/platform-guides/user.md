# NATS User & Permissions Guide

SRE and Platform Team reference for creating and maintaining NATS users using 3-tier Subject-Based Access Control (SBAC) across cluster operations, JetStream resource management, and application data-plane access.

---

## 1. Naming

| Resource | Naming Convention | Default Example |
| --- | --- | --- |
| **System User (`$SYS`)** | `sys-user` | `sys-user` |
| **Tenant Platform User** | `<account>-platform-user` | `default-platform-user` |
| **Tenant Application User** | `<account>-app-user` (or `<service>-app-user`) | `default-app-user` |
| **Kubernetes Auth Secrets** | `nats-auth-secret`, `<account>-platform-auth`, `<account>-app-auth` | `default-platform-auth`, `default-app-auth` |
| **Operator CLI Context** | `nats-<username>-ctx` | `nats-sys-user-ctx`, `nats-default-platform-user-ctx`, `nats-default-app-user-ctx` |

---

## 2. Default Types & Who Uses Them

| Role Type | Account Scope | Who Uses It | Primary Responsibility |
| --- | --- | --- | --- |
| **System User (`sys-user`)** | `$SYS` | SRE Team & `nats-surveyor` | Cluster/server health, `$SYS.>` telemetry, meta-group leader stepdown, server evacuate, and peer removal. |
| **Platform User** | Tenant Account (e.g., `DEFAULT`) | NACK Controller (`Account` CR) & SRE Tenant Ops | Account-scoped JetStream management: `Stream`, `Consumer`, and `Account` quota/leader reconciliation. |
| **Application User** | Tenant Account (e.g., `DEFAULT`) | Application Microservices | Data-plane publish, pull/ACK, and `INFO`/`DIRECT.GET` against SRE-provisioned streams and durable consumers. |

### SRE vs App Responsibility Matrix

| Lifecycle Action | Owner | Mechanism |
| --- | --- | --- |
| Cluster / Server / Meta / Peer Ops | SRE Team (`sys-user`) | Helm + `nats` CLI (`cluster.md`, `server.md`) |
| Accounts, Users & SBAC Permissions | SRE Team | GitOps `nats-values.yaml` + Kubernetes Secrets |
| Streams & Durable Consumers | SRE Team (`platform-user`) | Declarative NACK CRDs (`Account`, `Stream`, `Consumer`) |
| Publish, Pull, Ack & Point Get | App Team (`app-user`) | NATS SDKs on approved business topics |

---

## 3. Guidelines

- **Management APIs Only**: This guide governs NATS/JetStream management subjects (`$SYS.*`, `$JS.API.*`, `$JS.ACK.*`, `_INBOX.*`). Application business topics are reviewed and allowed per tenant/app by SRE in `nats-values.yaml`.
- **Durable Consumers Only (No Ephemeral / Ordered Consumers)**: Ephemeral and SDK `OrderedConsumer` patterns call `$JS.API.CONSUMER.CREATE.>` dynamically and are blocked (`Permissions Violation`) under the Application User profile. Apps must bind strictly to SRE-provisioned durable NACK consumers.
- **Explicit Stream & Consumer Names**: Because `$JS.API.STREAM.NAMES` and `$JS.API.CONSUMER.NAMES.>` are denied to Application Users, apps must configure stream/consumer names directly (avoid `StreamNameBySubject` discovery helpers).
- **Leader Stepdown Boundary**: Cluster meta leader stepdown (`$JS.API.META.>`) and server evacuate/remove (`$JS.API.SERVER.>`) belong strictly to `sys-user` (`$SYS`), while stream/consumer-level leader stepdowns (`$JS.API.STREAM.>` / `$JS.API.CONSUMER.>`) belong to the tenant `Platform User`.

---

## 4. Permission Profiles

### 4.1 System User (`sys-user`, `$SYS` Account)

Unrestricted `$SYS` privileges for cluster diagnostics, Surveyor scraping, and server/meta Raft operations:

- `$SYS.REQ.SERVER.PING` - Server ping and latency monitoring.
- `$SYS.REQ.SERVER.STATZ` - Server metrics and JetStream cluster reports.
- `$SYS.REQ.SERVER.CONNZ` - Client connection listings and telemetry.
- `$SYS.REQ.ACCOUNT.STATZ` - Account resource reports.
- `$SYS.>` - Server event advisories, meta consensus state, and system logging.

---

### 4.2 Platform User (`<account>-platform-user`, Tenant Account)

Manages tenant JetStream resources (`NACK` + SRE stream/consumer operations) with guardrails against cluster-wide `$SYS` access and destructive wipes:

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
| `$JS.API.META.>` | Cluster Meta (Publish) | Reserved strictly for `sys-user` (`$SYS`) cluster consensus operations. |
| `$JS.API.SERVER.>` | Server Ops (Publish) | Reserved strictly for `sys-user` (`$SYS`) server evacuate/remove operations. |
| `$SYS.>` | System Telemetry (Publish/Subscribe) | Reserved strictly for `sys-user` (`$SYS`). |

---

### 4.3 Application User (`<account>-app-user`, Tenant Account)

Least-privilege data-plane profile with zero JetStream lifecycle privileges (plus SRE-approved business topic `Allow` rules per app):

#### Allow
| Subject | API | Reason |
| --- | --- | --- |
| `$JS.API.CONSUMER.MSG.NEXT.<stream>.<consumer>` | Consumer Next (Publish) | Request next message batch for SRE-provisioned durable pull consumers. |
| `$JS.ACK.<stream>.<consumer>.>` (or `$JS.ACK.>`) | Consumer Ack (Publish) | Acknowledge processed messages (`Ack`, `Nak`, `Term`, `InProgress`). |
| `$JS.API.CONSUMER.INFO.<stream>.<consumer>` | Consumer Info (Publish) | Inspect consumer state during SDK initialization and health checks. |
| `$JS.API.STREAM.INFO.<stream>` | Stream Info (Publish) | Inspect stream status and bounds during SDK initialization. |
| `$JS.API.STREAM.MSG.GET.<stream>` | Direct Msg Get (Publish) | Retrieve individual message by sequence or last-by-subject. |
| `$JS.API.DIRECT.GET.<stream>.>` | Direct Scale Get (Publish) | High-performance read directly from stream replicas. |
| `_INBOX.>` | Reply Inbox (Subscribe) | Receive `PubAck`, pull message batches, and JetStream API responses. |

#### Deny
| Subject | API | Reason |
| --- | --- | --- |
| `$JS.API.STREAM.CREATE.>` | Stream Create (Publish) | Block unauthorized stream creation outside SRE NACK lifecycle. |
| `$JS.API.STREAM.UPDATE.>` | Stream Update (Publish) | Block altering retention, storage, max bytes, or subject filters. |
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
| `$JS.API.ACCOUNT.>` | Account Admin (Publish) | Block modifying account JetStream tier limits. |
| `$JS.API.META.>` / `$JS.API.SERVER.>` | Cluster Meta / Server (Publish) | Block cluster consensus and server placement controls. |
| `$SYS.>` | System Telemetry (Publish/Subscribe) | Block access to server internals, cluster events, and metrics. |
