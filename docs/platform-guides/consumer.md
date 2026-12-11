# NATS Consumer Platform Standards

SRE and Platform Team design standards and pre-change validation rules for NACK-managed durable JetStream consumers ([04-default-worker.consumer.yaml](../../deploy/k8s/nack/defaults/04-default-worker.consumer.yaml)). For runtime lifecycle steps, see [Consumer Operations](../operations/consumer.md).

---

## 1. Naming, Manifests & Ownership

| Artifact / Field | Platform Standard (Option A: Suffix-Free CR) | Default Example |
| --- | --- | --- |
| **K8s `Consumer` CR (`metadata.name`)** | `<service>-<role>` or `<consumer>` in lowercase kebab-case (no `-consumer` suffix; `namespace: nats`) | `default-worker` |
| **JetStream Durable (`spec.durableName`)** | Matches `metadata.name` (lowercase kebab-case; immutable after create) | `default-worker` |
| **Parent Bindings (`spec.streamName` / `spec.account`)** | `<STREAM>`, `<account>` (both CRs `Ready=True` before apply) | `DEFAULT_EVENTS`, `default` |
| **Tenant CRD File Path** | `deploy/k8s/nack/tenants/<account>/consumers/<consumer>.yaml` | `deploy/k8s/nack/defaults/04-default-worker.consumer.yaml` |
| **Paired App Identity & Context** | `<service>-app-user`, `Secret/<service>-app-auth`, `nats-<username>-ctx` | `default-app-user`, `default-app-auth`, `nats-default-app-user-ctx` |

---

## 2. Phase 1 Design Standards & Validations

Every new or modified `Consumer` CRD must pass all design checks below before applying:

| Field / Policy | Phase 1 Standard (Must Pass) | Default Value | Rationale / Scaling Guardrail |
| --- | --- | --- | --- |
| **Consumer Model** | **Durable pull consumer only** (`durableName` set, `deliverSubject: ""`) | Pull (`deliverSubject: ""`) | Ephemeral and `OrderedConsumer` patterns are blocked; pull gives explicit client backpressure. |
| **Filter Discipline** | Narrow `filterSubject` (or small list `<< 300` disjoint filters) | `"default.events"` | Large sets (`> 300`) of disjoint subject filters increase broker matching overhead. |
| **`deliverPolicy`** | Explicitly chosen (`all` / `new` / `last` / `lastPerSubject`) | `all` | Immutable after create; avoid unnecessary `all` full-stream scans on huge streams. |
| **`ackPolicy` & `ackWait`** | `explicit` acknowledgment with bounded `ackWait` | `explicit`, `30s` | Prevents silent message loss and ensures stalled workers trigger timely redelivery. |
| **`maxDeliver` & `backoff`** | **Finite `maxDeliver`** (`3 - 10`; never `-1`) | `5` | Stops poison-pill messages from looping endlessly and saturating leader CPU/disk. |
| **`maxAckPending`** | **Bounded in-flight cap** (`<= 1,000` default unless benchmarked higher) | `1000` (comment default) | Caps unacked tracking RAM on the Stream Leader and enforces worker backpressure. |
| **App User SBAC Sync** | Matching `MSG.NEXT`, `$JS.ACK`, and `CONSUMER.INFO` grants added in `nats-values.yaml` | `default-app-user` ACLs | Ensures least-privilege apps can pull and ACK only their approved consumers. |

---

## 3. Guidelines & Guardrails

- **Avoid Frequent `consumer info` Polling (Scaling Anti-Pattern)**: Calling `ConsumerInfo()` inside every pull loop loads the Stream Leader and Meta Leader. Read delivery metadata on fetched messages and keep `INFO` calls to startup/low-frequency checks.
- **Prevent Consumer Sprawl**: Share **one durable pull consumer per microservice worker pool** across all pod replicas (`load-balanced pull`), never one consumer per pod or request.
- **Explicit Configuration in App Code**: Because `$JS.API.CONSUMER.NAMES.>` is denied to Application Users, services must configure `streamName` and `durableName` explicitly via config/env vars ([User Guidelines](user.md#3-guidelines--guardrails)).
- **Immutable Field Rule**: `streamName`, `durableName`, `deliverPolicy`, `ackPolicy`, `filterSubject`, `optStartSeq`, `optStartTime`, and `deliverSubject` cannot update in-place. Changing them requires Delete -> Recreate (`deliverPolicy` re-anchors the cursor).

---

## 4. Phase 1 Scope Boundary

- **Advanced Routing & Partitioning**: Pull consumer **Priority Groups**, deterministic key-partitioned pools, `backoff` schedules, and `preventDelete`/`preventUpdate` policy locks are deferred to Phase 2 ([Scope](../scope.md)) unless required by a specific workload.
