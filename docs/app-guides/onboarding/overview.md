# Application Onboarding Guide

Phase 1 onboarding operates as a request-driven, SRE-fulfilled workflow (Application Onboarding: Request Intake, Platform Validations: Manual Review, GitOps: N/A, Self-Service: Not Available; see [Scope](../../scope.md) and [Application Developer Guide](../overview.md)).

Application Teams use these request forms in Jira to submit Create, Update, Delete and password rotation changes. The [shared Resource Lifecycle](../../platform-guides/resource.md) defines team responsibilities, execution order, change coordination and retirement. Submit related forms together or link their tickets; SRE verifies readiness before activating dependent permissions. Record environment, owner, affected workloads, related requests and acceptance criteria in the ticket. Never include passwords.

---

## 1. End-to-End Onboarding Journey

| Stage | Activity | Intake Guide | Dependency Gate |
| --- | --- | --- | --- |
| Stage 0 | Design Prep & Reuse Check | App Team prep | Confirm Core NATS vs JetStream, check if an existing Account or Stream can be shared, and design subjects per [Subject Design Standards](../../platform-guides/subject.md). |
| Stage 1 | Account Onboarding | [Account Intake](account-intake.md) (ACC-01..03) | Request only for a new domain or tenant. Otherwise identify the existing Account and SRE verifies readiness. |
| Stage 2 | Stream Onboarding | [Stream Intake](stream-intake.md) (STR-01..03) | Needed before Consumers when JetStream persistence is required and no existing compatible Stream can be reused. |
| Stage 3 | Consumer Onboarding | [Consumer Intake](consumer-intake.md) (CON-01..03) | Request a distinct durable pull Consumer per worker pool when needed; reuse only within the same compatible pool. |
| Stage 4 | User & Subject ACL Onboarding | [User Intake](user-intake.md) (USR-01..04) | Required per microservice for credentials, Kubernetes Secret delivery, and publish/subscribe/consumer permissions. Core NATS services proceed to handoff after Account and User readiness. |
| Stage 5 | Handoff & App Startup Verification | [Client Setup](../client-setup.md) & [Consumer Guide](../consumer-guide.md) | App Team verifies Secret mount, platform client options, publish/pull permissions, and LDM reconnect handling. |

---

## 2. Which Request Forms Do I Submit?

| Application Team Scenario | Account | Stream | Consumer | User & Subject ACLs |
| --- | --- | --- | --- | --- |
| New domain or isolated tenant | ACC-01 (Create) | STR-01 (if JetStream) | CON-01 (if consuming or matching interest-retention Consumer needed) | USR-01 (Create) |
| New microservice using Core NATS only | No | No | No | USR-01 (Create + pub/sub subjects) |
| New publisher to an existing Stream | No | Only if new subjects needed (STR-02) | If matching interest-retention Consumers are needed | USR-01 (Create) or USR-02 (Add subjects) |
| New worker service consuming an existing Stream (new user) | No | No | CON-01 (Create) | USR-01 (Create + consumer binding) |
| Add a new consumer for an existing App User | No | No | CON-01 (Create) | USR-02 (Bind consumer ACLs) |
| New persistence boundary (distinct retention / TPS / blast radius) | No | STR-01 (Create) | CON-01 (if consuming or matching interest-retention Consumer needed) | USR-01 or USR-02 (Update ACLs) |
| Tune limits / update ACLs / rotate password / retire resources | ACC-02 / ACC-03 | STR-02 / STR-03 | CON-02 / CON-03 | USR-02 / USR-03 / USR-04 |

### Strict Execution & Decommissioning Order

Follow [Resource Provisioning Flow](../../platform-guides/resource.md#3-resource-provisioning-flow), [Resource Change Flow](../../platform-guides/resource.md#4-resource-change-flow) and [Resource Decommissioning](../../platform-guides/resource.md#5-resource-decommissioning).

For changes, identify affected publishers, consumers, shared resources and permissions; agree the cutover window, recovery and acceptance with SRE. Before retirement, stop/drain affected workloads and coordinate revocation of obsolete access. Request deletion only for exclusive or explicitly approved Consumers and Streams; retain shared resources. For interest retention, ensure matching Consumers are ready before publishers start when retention is required.

> [!CAUTION]
> **No Automated Backup or Restore in Phase 1:** Deleting a Stream loses retained messages; deleting a Consumer loses its cursor and may affect interest retention. Deleted credentials require reissue if unavailable. Phase 1 has no backup/restore path for lost messages or cursor state. Verify dependent producers/consumers and backlog state before requesting deletion.

---

## 3. Resource Intake Catalog (Create / Update / Delete)

| Resource | Form IDs Covered | Request Guide |
| --- | --- | --- |
| Account | ACC-01 Create, ACC-02 Update Quota, ACC-03 Delete | [Account Onboarding Intake](account-intake.md) |
| User & Subject ACLs | USR-01 Create, USR-02 Update ACLs, USR-03 Rotate Password, USR-04 Delete | [User & Subject Onboarding Intake](user-intake.md) |
| Stream | STR-01 Create, STR-02 Update, STR-03 Delete | [Stream Onboarding Intake](stream-intake.md) |
| Consumer | CON-01 Create, CON-02 Update / Replace, CON-03 Delete | [Consumer Onboarding Intake](consumer-intake.md) |

---

## 4. Stage 5: Handoff & App Startup Verification

Once provisioning completes, Platform SRE records readiness and the [handoff details](../../platform-guides/resource.md#6-resource-handoff) on your ticket:

- **NATS Endpoint:** Private/internal load-balancer endpoint (TCP 4222) or in-cluster service address (nats-svc in namespace nats, port 4222)
- **Credentials:** Service username (<service>-app-user) and password delivered via Kubernetes Secret <service>-app-auth (keys: user, password) in every approved target workload namespace. For non-Kubernetes workloads, agree the approved external Secret delivery and rotation mechanism with SRE.
- **Assigned Identifiers:** Account name, Stream name(s), Durable Consumer name(s), approved publish/subscribe subjects, retention/delivery settings and change impact, as applicable

### Before Closing the Request, Confirm in App Dev

1. Verify the workload Secret, endpoint and assigned identifiers using application credentials.
2. Test only applicable capabilities on approved test subjects/messages: Core publish/subscription, request/reply (including response), JetStream PubAck, or named durable pull and ACK. Do not consume unrelated live messages to test access.
3. Confirm approved grants and denied obsolete/unapproved access with SRE. The service must not create or discover Streams/Consumers.
4. Validate reconnect, bounded request/pull timeouts, idempotent processing and graceful shutdown in local/Dev test windows. For credential rotation confirm new Secret use and SRE verification of old credential rejection.
5. Record application acceptance or report failures on the ticket. SRE closes the request after live configuration and acceptance agree.
