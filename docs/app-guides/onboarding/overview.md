# Application Onboarding Guide

Phase 1 onboarding operates as a request-driven, SRE-fulfilled workflow (Application Onboarding: Request Intake, Platform Validations: Manual Review, GitOps: N/A, Self-Service: Not Available; see [Scope](../../scope.md) and [Application Developer Guide](../overview.md)).

Application Teams use these request forms to submit Create, Update, and Delete changes across NATS resources, and verify connectivity after Platform SRE completes provisioning.

---

## 1. End-to-End Onboarding Journey

| Stage | Activity | Intake Guide | Dependency Gate |
| --- | --- | --- | --- |
| Stage 0 | Design Prep & Reuse Check | App Team prep | Confirm Core NATS vs JetStream, check if an existing Account or Stream can be shared, and design subjects per [Subject Design Standards](../../platform-guides/subject.md). |
| Stage 1 | Account Onboarding | [Account Intake](account-intake.md) (ACC-01..03) | Only needed when isolating a new domain or tenant (skip if joining an existing domain Account or DEFAULT). |
| Stage 2 | Stream Onboarding | [Stream Intake](stream-intake.md) (STR-01..03) | Needed before Consumers when JetStream persistence is required and no existing compatible Stream can be reused. |
| Stage 3 | Consumer Onboarding | [Consumer Intake](consumer-intake.md) (CON-01..03) | Required per microservice worker pool consuming from a Stream (Durable Pull only). |
| Stage 4 | User & Subject ACL Onboarding | [User Intake](user-intake.md) (USR-01..04) | Required per microservice for credentials, Kubernetes Secret delivery, and publish/subscribe/consumer permissions. Core NATS services stop here. |
| Stage 5 | Handoff & App Startup Verification | [Client Setup](../client-setup.md) & [Consumer Guide](../consumer-guide.md) | App Team verifies Secret mount, platform client options, publish/pull permissions, and LDM reconnect handling. |

---

## 2. Which Request Forms Do I Submit?

| Application Team Scenario | Account | Stream | Consumer | User & Subject ACLs |
| --- | --- | --- | --- | --- |
| New domain or isolated tenant | ACC-01 (Create) | STR-01 (if JetStream) | CON-01 (if consuming) | USR-01 (Create) |
| New microservice using Core NATS only | No | No | No | USR-01 (Create + pub/sub subjects) |
| New publisher to an existing Stream | No | Only if new subjects needed (STR-02) | No | USR-01 (Create) or USR-02 (Add subjects) |
| New worker service consuming an existing Stream (new user) | No | No | CON-01 (Create) | USR-01 (Create + consumer binding) |
| Add a new consumer for an existing App User | No | No | CON-01 (Create) | USR-02 (Bind consumer ACLs) |
| New persistence boundary (distinct retention / TPS / blast radius) | No | STR-01 (Create) | CON-01 (if consuming) | USR-01 or USR-02 (Update ACLs) |
| Tune limits / update ACLs / rotate password / retire resources | ACC-02 / ACC-03 | STR-02 / STR-03 | CON-02 / CON-03 | USR-02 / USR-03 / USR-04 |

### Strict Execution & Decommissioning Order

- **Core NATS Service:** Account (if new, ACC-01) -> User & Subject ACLs (USR-01).
- **JetStream Publisher:** Account (if new, ACC-01) -> Stream (STR-01) -> User & Subject ACLs (USR-01 or USR-02).
- **JetStream Consuming Service:** Account (if new, ACC-01) -> Stream (STR-01) -> Durable Consumer (CON-01) -> User & Consumer ACLs (USR-01, or USR-02 if User already exists).
- **Decommissioning Order (Retire):** Consumer (CON-03) -> Stream (STR-03) -> User (USR-04) -> Account (ACC-03).

> [!CAUTION]
> **No Automated Backup or Restore in Phase 1:** Deleting an Account, Stream, Consumer state, PVC/PV, or Secret is **permanent and non-rollbackable** for persisted messages and credentials. Verify dependent producers/consumers and backlog state before requesting deletion.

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

Once provisioning completes, Platform SRE replies on your request ticket with:

- **NATS Endpoint:** External load-balancer endpoint (TCP 4222) or in-cluster service address (nats-svc in namespace nats, port 4222)
- **Credentials:** Service username (<service>-app-user) and password delivered via Kubernetes Secret <service>-app-auth (keys: user, password) in your target workload namespace
- **Assigned Identifiers:** Account name, Stream name(s), Durable Consumer name(s), and approved publish/subscribe subject list

### Before Closing the Request, Confirm in App Dev

1. Service mounts Secret `<service>-app-auth` and connects per [Client Setup Guide](../client-setup.md) (plaintext `nats://`, username/password, `AllowReconnect: true`).
2. Service handles single-broker restarts (Lame Duck Mode reconnects) cleanly and drains on `SIGTERM`.
3. Publishing and durable pull acknowledgements (`Ack` / `Nak` / `Term`) per [Consumer Guide](../consumer-guide.md) succeed with zero permissions violations.
4. No application code calls stream creation, consumer creation, ordered consumer, or stream/consumer discovery APIs.
