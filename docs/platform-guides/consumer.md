# NATS Consumer Platform Standards

SRE and Platform Team design standards and pre-change validation rules for NACK-managed durable JetStream consumers ([04-default-worker.consumer.yaml](../../deploy/k8s/nack/defaults/04-default-worker.consumer.yaml)). For runtime lifecycle steps, see [Consumer Operations](../operations/consumer.md).

---

## 1. Naming, Manifests & Ownership

| Artifact / Field | Platform Standard (Option A: Suffix-Free CR) | Default Example |
| --- | --- | --- |
| K8s Consumer CR (`metadata.name`) | `<service>-<role>` or `<consumer>` in lowercase kebab-case (no -consumer suffix; namespace nats) | default-worker |
| JetStream Durable (`spec.durableName`) | Matches `metadata.name` (lowercase kebab-case; immutable after create) | default-worker |
| Parent Bindings (`spec.streamName` / `spec.account`) | `<STREAM>`, `<account>` (both CRs Ready=True before apply) | DEFAULT_EVENTS, default |
| Tenant CRD File Path | deploy/k8s/nack/tenants/<account>/consumers/<consumer>.yaml | deploy/k8s/nack/defaults/04-default-worker.consumer.yaml |
| Paired App Identity & Context | `<service>-app-user`, Secret/`<service>-app-auth`, `nats-<username>-ctx` | default-app-user, default-app-auth, nats-default-app-user-ctx |

---

## 2. Phase 1 Design Standards & Validations

Every new or modified Consumer CRD must pass all design checks below before applying:

| Field / Policy | Phase 1 Standard (Must Pass) | Default Value | Rationale / Scaling Guardrail |
| --- | --- | --- | --- |
| Consumer Model | Durable pull consumer only (`durableName` set, `deliverSubject: ""`) | Pull (`deliverSubject: ""`) | Ephemeral and OrderedConsumer patterns are blocked; pull gives explicit client backpressure. |
| Filter Discipline | Narrow `filterSubject` (or small list << 300 disjoint filters) compliant with [Subject Standards](subject.md#2-phase-1-design-standards--validations) | `default.events` | Large sets (> 300) of disjoint subject filters increase broker matching overhead. |
| `deliverPolicy` | Explicitly chosen (all / new / last / lastPerSubject / byStartSequence / byStartTime) | all | Immutable after create; avoid unnecessary full-stream scans on huge streams. |
| `ackPolicy` & `ackWait` | explicit acknowledgment with bounded `ackWait` | explicit, 30s | Prevents silent message loss and ensures stalled workers trigger timely redelivery. |
| `maxDeliver` & `backoff` | Finite `maxDeliver` (3 - 10; never -1); optional retry backoff schedule | 5 | Stops poison-pill messages from looping endlessly and saturating leader CPU/disk. |
| `maxAckPending` | Bounded in-flight cap (<= 1,000 default unless benchmarked higher) | 1000 | Caps unacked tracking RAM on the Stream Leader and enforces worker backpressure. |
| App User SBAC Sync | Matching `MSG.NEXT`, `$JS.ACK`, and `CONSUMER.INFO` grants added in nats-values.yaml | default-app-user ACLs | Ensures least-privilege apps can pull and ACK only their approved consumers. |

---

## 3. Guidelines & Guardrails

- **Avoid Frequent Consumer Info Polling:** Calling `ConsumerInfo()` inside every pull loop loads the Stream Leader and Meta Leader. Read delivery metadata on fetched messages and keep INFO calls to startup/low-frequency checks.
- **Prevent Consumer Sprawl:** Share one durable pull consumer per microservice worker pool across all pod replicas (load-balanced pull), never one consumer per pod or request.
- **Explicit Configuration in App Code:** Because `$JS.API.CONSUMER.NAMES.>` is denied to Application Users, services must configure `streamName` and `durableName` explicitly via config/env vars ([User Guidelines](user.md#3-guidelines--guardrails)).
- **Immutable Field Rule:** `streamName`, `durableName`, `deliverPolicy`, `ackPolicy`, `filterSubject`, `optStartSeq`, `optStartTime`, and `deliverSubject` cannot update in-place. Changing them requires Delete -> Recreate (`deliverPolicy` re-anchors the cursor).

---

## 4. SRE Onboarding Review & Provisioning Workflow

### 4.1 Intake Triggers & Pre-Approval Gate

Triggered by a submitted request from [Consumer Onboarding Intake](../app-guides/onboarding/consumer-intake.md) using Form ID CON-01 (Create Consumer), CON-02 (Update or Replace Consumer), or CON-03 (Delete Consumer). Validate every check before provisioning:

1. **Parent Readiness & Pool Naming (F1-F3):** Verify Account (F1) and parent Stream (F2) CRs are Ready=True, and Consumer Name (F3) is `<service>-<role>` shared across all worker replicas (never per pod).
2. **Filter Subject Compliance (F6):** Verify F6 complies with [Subject Standards](subject.md#2-phase-1-design-standards--validations) and falls strictly inside parent Stream `spec.subjects`.
3. **Pull & Bounds Policy (F7-F12):** Enforce Durable Pull (`deliverSubject: ""`), explicit ack, finite `maxDeliver` (3 - 10), `maxAckPending` <= 1,000, and global consumer RAM ceiling (`total max_consumers * 10.4 MB <= 75% GOMEMLIMIT`).
4. **Paired Service User ACL Sync (F4):** Identify whether F4 (`<service>-app-user`) is new (USR-01 runs right after CON-01) or existing (USR-02 Option A syncs pull/ACK ACLs).
5. **Update / Delete Guardrails:**
   - **CON-02 (Immutable Fields):** If changing F6, F7, or F8, confirm cursor reset sign-off (F14) for Delete -> Recreate.
   - **CON-03 (Delete Consumer):** Confirm workers stopped (F16) and execute requested ACL cleanup (F17).

### 4.2 App Form to YAML & CRD Translation

Translate App Team form inputs directly into deploy/k8s/nack/tenants/<account>/consumers/<consumer>.yaml (`jetstream.nats.io/v1beta2` Consumer):

| Field ID | App Form Field Name | Forms Used | SRE Translation / Rule | Target CRD / YAML Field |
| --- | --- | --- | --- | --- |
| F1 | Account Name | CON-01 to CON-03 | Lowercase `<account>` CR name | `spec.account` and folder tenants/<account>/consumers/ |
| F2 | Parent Stream Name | CON-01 to CON-03 | Uppercase `<STREAM>` (immutable) | `spec.streamName` |
| F3 | Consumer Name | CON-01 to CON-03 | Lowercase `<consumer>` (`<service>-<role>`, immutable) | `spec.durableName`, `metadata.name`, `<consumer>.yaml` |
| F4 | Consuming Service User | CON-01 to CON-03 | Trigger/sync `$JS.API.CONSUMER.MSG.NEXT.<STREAM>.<CONSUMER>`, `$JS.ACK.<STREAM>.<CONSUMER>.>`, `CONSUMER.INFO` | nats-values.yaml (`permissions.publish.allow` via user.md) |
| F6 | Filter Subject(s) | CON-01, CON-02 | Single pattern -> `filterSubject`; multiple -> `filterSubjects[]` (immutable) | `spec.filterSubject` or `spec.filterSubjects[]` |
| F7 | Delivery Start Policy | CON-01, CON-02 | all / new / last / lastPerSubject / byStartSequence / byStartTime (immutable) | `spec.deliverPolicy` |
| F8 | Start Sequence or Timestamp | CON-01, CON-02 | Integer seq or RFC3339 UTC timestamp when F7 is byStart* (immutable) | `spec.optStartSeq` or `spec.optStartTime` |
| F9 | Ack Wait Duration | CON-01, CON-02 | Duration string (e.g., 30s) | `spec.ackWait` |
| F10 | Max Delivery Attempts | CON-01, CON-02 | Finite integer (3 - 10) | `spec.maxDeliver` |
| F11 | Max In-Flight Messages | CON-01, CON-02 | Integer <= 1000 (1 for single-worker ordering) | `spec.maxAckPending` |
| F12 | Retry Backoff Schedule | CON-01, CON-02 | Optional duration array (e.g., `["5s", "30s", "2m"]`) | `spec.backoff[]` |
| F5, F13-F17 | Contact, Sign-Offs, ACL Action | CON-01 to CON-03 | Governance log & triggers USR-02/USR-04 cleanup | No CRD field |
| Platform-Fixed | *(Not on App Form)* | All | Always nats, explicit, empty `deliverSubject: ""`, replicas 0 | `metadata.namespace`, `ackPolicy`, `deliverSubject`, `replicas` |

### 4.3 Fulfillment Execution

Execute manually from Git-tracked manifests in [Consumer Operations](../operations/consumer.md):

- **Create Consumer (CON-01):** `kubectl apply` consumers/<consumer>.yaml -> confirm Ready=True (2.1 Create) -> provision/sync F4 pull & ACK ACLs via [User Operations](../operations/user.md) (USR-01 for new service, or USR-02 2.2 Update Option A live SIGHUP for existing user) -> verify pull/ACK.
- **Update / Replace Consumer (CON-02):** For mutable fields (F9-F12), edit YAML and `kubectl apply` (2.2 Update); for immutable fields (F6-F8), run `kubectl delete` then `kubectl apply` with cursor reset sign-off (F14).
- **Delete Consumer (CON-03):** Follow 2.3 Delete (`kubectl delete` consumers/<consumer>.yaml), then execute requested F17 ACL cleanup via [User Update Option A](../operations/user.md#option-a-update-permissions-allow--deny-acls----zero-downtime-sighup) or [User Delete](../operations/user.md#23-delete).

---

## 5. Phase 1 Scope Boundary

- **Advanced Routing & Partitioning:** Pull consumer Priority Groups, deterministic key-partitioned pools, and `preventDelete`/`preventUpdate` policy locks are deferred to Phase 2 ([Scope](../scope.md)) unless required by a specific workload.
