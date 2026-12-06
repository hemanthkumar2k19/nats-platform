# NATS Consumer Platform Standards

SRE and Platform Team design standards and pre-change validation rules for NACK-managed JetStream consumers ([04-consumer.yaml](../../deploy/k8s/nack/defaults/04-consumer.yaml)). For runtime lifecycle steps, see [Consumer Operations](../operations/consumer.md).

---

## 1. Naming & NACK Ownership

| Resource / Field | Platform Standard | Default Example |
| --- | --- | --- |
| **Kubernetes CR (`metadata.name`)** | Lowercase kebab-case in `namespace: nats` | `default-consumer` |
| **JetStream Durable (`spec.durableName`)** | Must match `metadata.name` (lowercase kebab-case; immutable) | `default-consumer` |
| **Stream & Account Binding** | `spec.streamName` + `spec.account` (`Ready=True` before apply) | `DEFAULT_STREAM`, `default-account` |
| **Controller & RBAC Scope** | SRE-provisioned NACK CRDs only; `$JS.API.CONSUMER.CREATE.>` denied to apps | [User Standards](user.md#3-guidelines) |

---

## 2. Phase 1 Consumer Standards & Validations

Every new or modified `Consumer` CRD must pass all design checks below before applying:

| Field / Policy | Phase 1 Standard (Must Pass) | Default Value | Rationale / Scaling Guardrail |
| --- | --- | --- | --- |
| **Consumer Model** | **Durable pull consumer only** (`durableName` set, `deliverSubject: ""`) | Pull (`deliverSubject: ""`) | Ephemeral and SDK `OrderedConsumer` patterns are blocked; pull gives explicit client backpressure. |
| **Filter Discipline** | Specific narrow `filterSubject` (or small list `<< 300` disjoint filters) | `"default.events"` | Large sets (`> 300`) of disjoint subject filters degrade broker subject matching overhead. |
| **`deliverPolicy`** | Explicitly chosen (`all` / `new` / `last` / `lastPerSubject`) | `all` | Immutable after create; avoid unnecessary `all` full-stream scans on huge historical streams unless needed. |
| **`ackPolicy` & `ackWait`** | `explicit` acknowledgment with bounded `ackWait` | `explicit`, `30s` | Prevents silent message loss and ensures stalled workers trigger timely redelivery. |
| **`maxDeliver` & `backoff`** | **Finite `maxDeliver`** (`3 - 10`; never unlimited `-1`) | `5` | Stops poison-pill messages from looping indefinitely and saturating Stream Leader CPU/disk. |
| **`maxAckPending`** | **Bounded in-flight cap** (`<= 1,000` default unless benchmarked higher) | `1000` (comment default) | Caps unacked tracking RAM on the Stream Leader and enforces worker backpressure. |
| **App User SBAC Sync** | Matching `MSG.NEXT`, `$JS.ACK`, and `CONSUMER.INFO` grants added in `nats-values.yaml` | `default-app-user` ACLs | Ensures least-privilege apps can pull and ACK only their approved consumers. |

---

## 3. Guidelines & Guardrails (JetStream Scaling Anti-Patterns)

- **Avoid Frequent `consumer info` Polling (Scaling Anti-Pattern)**: Calling `ConsumerInfo()` on every pull loop or tight health timer puts heavy metadata/state calculation load on the Stream Leader and Meta Leader. Applications must inspect metadata on delivered messages instead and limit `INFO` calls to startup/low-frequency checks.
- **Prevent Consumer Sprawl**: Share **one durable pull consumer per microservice worker pool** across all pod replicas (`load-balanced pull`), rather than creating one durable/ephemeral consumer per pod, tenant user, or request.
- **Explicit Configuration in App Code**: Because `$JS.API.CONSUMER.NAMES.>` is denied to Application Users, services must configure `streamName` and `durableName` explicitly via config/env vars.
- **Immutable Field Rule**: `streamName`, `durableName`, `deliverPolicy`, `ackPolicy`, `filterSubject`, `optStartSeq`, `optStartTime`, and `deliverSubject` cannot be updated in-place. Changing them requires Delete -> Recreate (`deliverPolicy` re-anchors the cursor).

---

## 4. Phase 1 Scope Boundary (Parked for Later)

- **Advanced Routing & Partitioning**: Pull consumer **Priority Groups** (pinned/overflow routing), deterministic key-partitioned consumer pools, `backoff` schedules, and `preventDelete`/`preventUpdate` locks are deferred to Stage/Prod unless a specific workload requires them.
