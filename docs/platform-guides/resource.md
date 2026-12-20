# NATS Resource Lifecycle

Shared operating model for Application Teams and SRE in [Phase 1](../scope.md). Applications submit Jira requests; SRE reviews and provisions resources manually from Git-tracked Helm values and NACK manifests.

## 1. Ownership

Platform owns design standards, capacity policy and exception approvals. SRE executes and verifies approved changes and operates the cluster. Kubernetes Infrastructure owns worker nodes, AZ placement, CSI storage, network and load-balancer provisioning. Observability owns scrape and alert configuration with SRE as the incident responder. Where one team performs several roles, keep the responsibilities in the change record.

| Activity | Application Team | SRE Team |
| --- | --- | --- |
| Design and request | Define messaging contract, traffic, retention, consumer behavior and workload identity | Review isolation, reuse, capacity, naming and permissions |
| Provision or change | Agree requirements, downtime and data-loss impact | Approve, record, apply and verify platform changes |
| Credentials | Consume the workload Secret and refresh clients when required | Manage broker and workload Secrets; retain System and Platform User credentials |
| Retirement | Identify all affected workloads, drain/stop them and approve data loss if applicable | Check dependencies, revoke access, retire resources and verify cleanup |
| Acceptance | Verify application connectivity and behavior | Provide verified resource details and operational evidence |

## 2. Resource Dependencies

| Resource | Dependency and purpose | Standard |
| --- | --- | --- |
| Account and Platform User | Tenant isolation and quota; Platform User authenticates NACK Account CR | [Account](account.md), [User](user.md) |
| Subject | Application messaging contract, represented in ACLs and applicable Stream/Consumer filters | [Subject](subject.md) |
| Stream | Existing Account and Platform User; persists approved subjects | [Stream](stream.md) |
| Consumer | Existing Stream; durable pull state per worker pool | [Consumer](consumer.md) |
| Application User | Existing Account and applicable Streams/Consumers; service identity and least-privilege ACLs | [User](user.md) |

The NACK Account CR references an existing NATS account through its credentials. Check names across the shared `nats` namespace before creating CRs. Stream CR names must be unique among Streams and Consumer CR names among Consumers, even across accounts. Check user names, environment variables and Secret names for collisions too. Keep the approved naming convention and resolve collisions by choosing a distinct tenant-qualified name before provisioning.

## 3. Resource Provisioning Flow

Reuse existing compatible resources when they meet the platform standards and readiness gates.

```mermaid
flowchart TD
    A[Application request] --> B[Platform design and capacity review]
    B --> C{Account already available?}
    C -->|No| D[Configure NATS Account and Platform User]
    D --> E[Create NACK Account CR and verify readiness]
    C -->|Yes| F[Verify existing Account and Platform User]
    E --> G{JetStream required?}
    F --> G
    G -->|Yes| H[Create or reuse Stream]
    H --> I{Consumer required for delivery or interest retention?}
    I -->|Yes| J[Create or reuse durable Consumer]
    J --> K[Create or update Application User and ACLs]
    I -->|No| K
    G -->|No| K
    K --> L[Verify credentials and permissions]
    L --> M[Application handoff and acceptance]
```

| Stage | SRE Responsibility | Completion Gate | SOP |
| --- | --- | --- | --- |
| Account and Platform User | Configure tenant isolation, quotas and Platform User credentials, then provision NACK Account CR. | Account CR `Ready=True` and Platform User access verified. | [Account](../operations/account.md#21-create) |
| Stream (JetStream only) | Create or reuse compatible Stream. | Stream CR `Ready=True` for the current generation, approved subjects and healthy replicas. | [Stream](../operations/stream.md#21-create) |
| Consumer (when required by delivery or retention) | Provision or verify matching durable pull Consumers through NACK using Platform User. | Consumer CR `Ready=True` for the current generation with approved filter and delivery settings. | [Consumer](../operations/consumer.md#21-create) |
| Application User | Create service credentials or update existing permissions. | Approved grants and denials verified; workload Secret delivered. | [User](../operations/user.md#21-create) |
| Handoff | Provide connection and resource details. | SRE verification and Application Team acceptance recorded. | [Section 6](#6-resource-handoff) |

Core NATS applications proceed directly from Account readiness to Application User provisioning. JetStream publishers may omit the Consumer stage when the approved retention model permits it. For an interest-retention Stream, matching Consumers must be ready before publishing if messages are expected to be retained. An existing service adding a Consumer follows the same dependency order and updates its ACLs after Consumer readiness.

## 4. Resource Change Flow

```mermaid
flowchart TD
    A[Application Team submits change] --> B[SRE reviews dependencies and impact]
    B --> C{Change approved?}
    C -->|No| D[Revise request]
    D --> A
    C -->|Yes| E[Agree execution and recovery plan]
    E --> F[Coordinate application readiness]
    F --> G[SRE executes change]
    G --> H{Verification successful?}
    H -->|No| I[Recovery or rollback]
    I --> B
    H -->|Yes| J[Application acceptance]
    J --> K[Update records and close request]
```

| Change | Required coordination and ordering |
| --- | --- |
| Account quota | Review reserved and actual usage; increase parent quota before child limits, reduce child commitments before reducing parent quota. |
| Subject or Stream | Review every publisher, Consumer filter and ACL. Prepare compatible new resources, then grant access, cut over workloads and revoke obsolete access. Coordinate downtime if existing subject ownership prevents parallel resources. |
| Consumer | Review retention, pending messages, ACK floor and replay requirements. For replacement, stop pulling, agree restart position and duplicate/loss handling, recreate and verify before restarting workloads. |
| User ACL | Provision new dependencies before granting access; verify new grants and revoked permissions. |
| Password | Agree outage/reconnect window, affected namespaces and controllers; coordinate broker rollout, client refresh and old-password rejection. |

Record approval, affected resources and workloads, pre-change Git/Helm revisions, execution window, verification evidence and recovery decision in Jira. Serialize changes affecting the same Helm release or resource. If verification fails, stop further dependent changes and recover to the recorded configuration when safe. Data or cursor state deleted during a change cannot be recovered simply by restoring YAML. Phase 1 has no backup/restore SLA.

## 5. Resource Decommissioning

1. Inventory affected publishers, subscribers, users, Secrets, Streams and Consumers in the account, including shared resources. Obtain owner approval and explicit acceptance of irreversible loss where applicable.
2. Stop affected workloads, drain in-flight work if required and confirm they cannot reconnect or publish during cleanup. Revoke obsolete application permissions or retire exclusive users; retain access needed by unaffected workloads.
3. Delete exclusive Consumers and verify absence in Kubernetes and JetStream. Keep shared Consumers in use by other workloads.
4. Delete approved Streams only after their Consumers have retired and all affected publishers have stopped. Verify absence in Kubernetes and JetStream.
5. For full account retirement, remove every remaining Application User, then the NACK Account CR, then the static account and Platform User credentials. Keep NACK and Platform User access available until dependent CR cleanup succeeds.
6. Remove obsolete manifests, workload Secrets and operator contexts; verify rejected access and unaffected resources. Record the outcome in Jira.

For a full cluster retirement, complete tenant cleanup before uninstalling NACK, Surveyor and NATS. See [Operations Overview](../operations/overview.md).

## 6. Resource Handoff

Provide the requested account, connection endpoint, approved publish/subscribe subjects, Stream and durable Consumer names where applicable, workload namespace and Secret reference, approved retention/delivery settings, and change impact. Share credentials through the approved Secret delivery channel. Application Team confirms connectivity and relevant publish, subscribe or pull/ACK behavior using application credentials. SRE records acceptance and closes the request after configuration and live state agree.

## 7. Request Routing

| Request | Intake | Standards | SOP |
| --- | --- | --- | --- |
| Account create, quota update, delete | [ACC-01..03](../app-guides/onboarding/account-intake.md) | [Account](account.md) | [Account Operations](../operations/account.md) |
| Stream create, update, delete | [STR-01..03](../app-guides/onboarding/stream-intake.md) | [Stream](stream.md) | [Stream Operations](../operations/stream.md) |
| Consumer create, update, delete | [CON-01..03](../app-guides/onboarding/consumer-intake.md) | [Consumer](consumer.md) | [Consumer Operations](../operations/consumer.md) |
| Application User create, ACL update, rotation, delete | [USR-01..04](../app-guides/onboarding/user-intake.md) | [User](user.md) | [User Operations](../operations/user.md) |

Use the existing Jira request and Git manifest history to record owner, environment, account, CR names, JetStream names, users, workload namespaces, dependencies, aggregate Consumer commitments, per-stream limits and approval. Review this inventory against live state before changes and during recurring capacity reviews.
