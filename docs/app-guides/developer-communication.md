# Developer Communication

Phase 1 offers Core NATS and JetStream on a shared three-node cluster. SRE manages resources and access. App Teams own client integration and message processing.

## 1. Connect to NATS

Confirm the environment and network access with SRE.

| Workload Location | NATS URL |
| --- | --- |
| Same EKS cluster, including different namespaces/subnets | `nats://nats-svc.nats.svc.cluster.local:4222` (requires Service DNS and TCP access; use the actual cluster DNS domain) |
| Different cluster or outside Kubernetes | SRE-provided internal NLB URL on port 4222, if enabled and reachable |
| Local development | `nats://127.0.0.1:4222` (follow [Local Setup](local-setup.md)) |

Use plaintext `nats://` over approved private networks with username/password authentication. Encrypt sensitive or regulated payloads in the application.

## 2. Try the Dev Defaults

Ask SRE to confirm resource readiness and approve a test window. The `default-app-auth` Secret already exists in namespace `nats`. With approved access to read it and create Secrets in your application namespace, copy it using `kubectl` and `jq`:

```bash
export APP_NAMESPACE=my-app # Replace with your application namespace

kubectl get secret default-app-auth -n nats -o json \
  | jq '{apiVersion, kind, metadata: {name: .metadata.name}, type, data}' \
  | kubectl create -n "$APP_NAMESPACE" -f -
```

If access is unavailable, ask SRE to assist. For external workloads, agree secure credential delivery with SRE. Keep credentials out of source, tickets and logs.

| Resource | Value |
| --- | --- |
| Account / User | `DEFAULT` / `default-app-user` |
| Stream / Subjects | `DEFAULT_STREAM` / `default.*` |
| JetStream test subject | `default.events` |
| Durable pull Consumer | `default-consumer` (filter `default.events`) |
| Stream limits | File, R=3, limits retention, discard old; 72h / 10,000 messages / 256 MiB |
| Consumer settings | Deliver all, explicit ACK, 30s ACK wait, 5 delivery attempts |

Follow [Client Setup](client-setup.md) to configure the SDK with the endpoint, Secret and resource names above. The client guide leads to Consumer Guide for JetStream consumption.

Use synthetic data only. For Core NATS, test pub/sub or request/reply on `default.verify.ping` (outside the Stream filter). For JetStream, verify PubAck on `default.events` and pull/ACK if consuming. Agree exclusive use of the shared durable and check its backlog with SRE before pulling. Workers sharing it compete for messages and advance the same cursor. Stop test workloads and coordinate cleanup/access removal with SRE.

## 3. Platform Capabilities

| Capability | Phase 1 Behavior |
| --- | --- |
| Core NATS | Pub/sub, queue groups, request/reply; at-most-once delivery; approved reply inbox scope |
| JetStream Streams | SRE-managed file storage, R=3, discard old; PubAck required; per-message TTL and direct reads require approval |
| JetStream Consumers | SRE-managed durable pull, explicit ACK, one durable per worker pool, 3-10 delivery attempts; idempotent processing required |
| Application administration | Stream/Consumer creation, updates, discovery, ordered/ephemeral and push Consumers blocked |
| Failure handling | Record permanent failures and alert; no automated DLQ or replay UI |
| Security | Private network, static username/password; TLS/mTLS and JWT/NKey deferred |
| Availability | Single three-node cluster per environment; tolerates one broker loss while quorum remains; no backup/restore or DR |
| Other capabilities | KV/Object Store deferred; multi-cluster, gateways, leaf nodes and jsDomain excluded |

Keep payloads within 1 MB and publish object-storage references for larger payloads.

## 4. Application Onboarding

DEFAULT is reserved for approved Dev smoke tests. Ongoing workloads require an approved domain Account and service-specific access. Reuse compatible resources and define concrete publish subjects using `<domain>.<entity>.<action>`, omitting environment, region, account and entity IDs. Follow the subject rules in the User & Subject ACLs intake when preparing Stream, Consumer and User requests.

| Requirement | Account | Stream | Consumer | User |
| --- | --- | --- | --- | --- |
| New domain/isolated tenant | ACC-01 | STR-01 if JetStream | CON-01 if required | USR-01 |
| Core NATS service in existing Account | Reuse | - | - | USR-01 |
| Publisher to existing Stream | Reuse | STR-02 if subjects change | CON-01 if interest retention requires a new Consumer | USR-01/02 |
| New consuming worker pool | Reuse | Reuse | CON-01 | USR-01/02 |
| New persistence boundary | Reuse | STR-01 | CON-01 if required | USR-01/02 |

Copy the applicable forms into Jira and link related requests. Include environment, owner, workloads, requirements and acceptance criteria. Keep passwords out of tickets.

| Request Forms | Create | Change | Delete |
| --- | --- | --- | --- |
| [Account](onboarding/account-intake.md) | ACC-01 | ACC-02 quota | ACC-03 |
| [Stream](onboarding/stream-intake.md) | STR-01 | STR-02 | STR-03 |
| [Consumer](onboarding/consumer-intake.md) | CON-01 | CON-02 update/replace | CON-03 |
| [User & Subject ACLs](onboarding/user-intake.md) | USR-01 | USR-02 ACLs / USR-03 password | USR-04 |

Follow the shared [Resource Lifecycle](../platform-guides/resource.md). SRE verifies Account, applicable Stream/Consumer and User permissions in dependency order. Ensure matching Consumers are ready before publishing to interest-retention Streams. For changes, agree dependencies, cutover, recovery and acceptance. For retirement, stop/drain affected workloads, revoke obsolete access and retire exclusive Consumers before Streams. Preserve shared resources; deleting data or cursors is irreversible in Phase 1.

## 5. Handoff & Acceptance

SRE provides the endpoint, Account, approved subjects, applicable Stream/Consumer names and settings, change impact and workload Secret (`<service>-app-auth`, keys `user`, `password`) in each approved namespace. Agree external Secret delivery and rotation for non-Kubernetes workloads.

1. Configure the client using the handed-off endpoint, Secret and resource identifiers. Use the same SDK setup as the Dev integration and verify connectivity.
2. Test applicable Core pub/sub and request/reply or JetStream PubAck and named durable pull/ACK on approved test messages. Confirm expected grants and denied access with SRE.
3. Verify reconnect, bounded timeouts, idempotent processing and graceful shutdown. Keep workloads unready until provisioned bindings are ready. After rotation, verify new credentials and SRE confirmation of old credential rejection.
4. Record acceptance or failures in Jira. SRE closes the request once live configuration and application acceptance agree.
