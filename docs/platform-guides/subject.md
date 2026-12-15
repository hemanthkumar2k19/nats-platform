# NATS Subject Design & Platform Standards

Single authoritative guide for **Application Teams** (designing messaging contracts) and **Platform SRE** (reviewing and enforcing subjects across User ACLs, Streams, and Consumers). Having one shared standard prevents subject contract drift across application code and broker enforcement.

> **No Standalone Subject CRD:** NATS subjects are routing addresses rather than standalone provisioned objects. They are authorized through User ACLs in [User & Permissions Standards](user.md), captured for persistence in [Stream Standards](stream.md), filtered by workers in [Consumer Standards](consumer.md), and requested through [Application Onboarding](../app-guides/onboarding/overview.md).

---

## 1. Naming, Manifests & Ownership

### Canonical Subject Structure

Pattern: **`<domain>.<entity>.<action>[.<detail>][.v<major>]`**

- Always extend on the **right side** (`<detail>`) if sub-filtering is needed.
- **Do not** include environment, region, or NATS Account tokens in subject names (environment isolation belongs to cluster/K8s boundaries; tenant isolation belongs to NATS Accounts and credentials). *(Sandbox Exception: `default.events` is the 2-token DEFAULT smoke-test subject.)*

| Token | Role & Allowed Values | Example |
| --- | --- | --- |
| `<domain>` | Business domain owning the data contract | `orders`, `payments`, `documents` |
| `<entity>` | Resource or domain entity within the domain | `order`, `invoice`, `extraction` |
| `<action>` | Lifecycle event, command, or outcome | `created`, `settled`, `completed` |
| `<detail>` *(optional)* | Narrower right-side classification only when consumers/streams filter on it | `us`, `card`, `retry` |
| `v<major>` *(optional)* | Trailing major contract version only on breaking changes | `v1`, `v2` |

### Manifest Enforcement & Ownership

| Artifact / Scope | Where Enforced | Owner |
| --- | --- | --- |
| Business Subjects & Semantics | Application publish/subscribe contracts | Application Team (proposes) / SRE (validates) |
| User Publish & Subscribe ACLs | `config.merge.accounts.<ACCOUNT>.users[].permissions` ([nats-values.yaml](../../deploy/k8s/nats/dev-values/nats-values.yaml)) | Platform SRE via USR-01 / USR-02 |
| JetStream Persistence Capture | `Stream.spec.subjects[]` ([03-default-events.stream.yaml](../../deploy/k8s/nack/defaults/03-default-events.stream.yaml)) | Platform SRE via STR-01 / STR-02 |
| Consumer Delivery Filter | `Consumer.spec.filterSubject` ([04-default-worker.consumer.yaml](../../deploy/k8s/nack/defaults/04-default-worker.consumer.yaml)) | Platform SRE via CON-01 / CON-02 |

---

## 2. Phase 1 Design Standards & Validations

Every proposed subject must pass Sections 2.1 through 2.4 before SRE approves User ACLs, Stream filters, or Consumer bindings.

### 2.1 Core Naming, Depth & Cardinality Rules

| Rule | Phase 1 Standard (Must Pass) | Rationale |
| --- | --- | --- |
| Canonical Ordering | Broad-to-narrow business hierarchy: `<domain>.<entity>.<action>[.<detail>]` | Enables clean `*` and `>` filtering for Streams, Consumers, and ACLs. |
| No Env / Region / Account | Omit `<environment>`, `<region>`, and `<account>` tokens from subjects | Keeps hardcoded app subjects portable across environments and Phase 2 changes. |
| Lowercase Kebab-Case | Strictly `[a-z0-9-]` per token; use `-` as word separator (never `_` or uppercase) | Prevents case-sensitivity routing bugs and parsing inconsistencies. |
| Bounded Depth & Length | 3 - 5 tokens typical (max 8 tokens, max 256 chars total; `v<major>` counts toward depth) | Avoids over-nested namespaces with no routing or filtering value. |
| Reserved Prefixes | Never start application subjects with `$` or `_` | Reserved for NATS system/JetStream APIs (`$SYS`, `$JS`) and reply inboxes (`_INBOX`). |
| No High-Cardinality IDs | Never embed order IDs, UUIDs, timestamps, customer IDs, or emails in subjects | Unbounded unique subjects bloat the server routing trie (~313 B/subject) and thrash caches; put IDs in message headers or payloads. |
| No Infra / Stream / DB Names | Never embed Stream names, pods, regions, or database tech (e.g., postgres) | Prevents application messaging contracts from coupling to internal storage or topology. |
| Disjoint Stream Capture | Subjects across independent Streams inside the same Account must not overlap | JetStream rejects or conflicts on overlapping Stream subject capture. |

### 2.2 Wildcard & Subscription Scoping Rules

- **`*` (Single Token):** Matches exactly one token (example: `orders.*.created` matches `orders.customer.created`, not `orders.customer.line.created`).
- **`>` (Multi-Token Tail):** Matches one or more trailing tokens and must always be the final token (example: `orders.>` matches `orders.order.created` and `orders.order.line.created`).
- **Publishers Never Use Wildcards:** Publishers must always publish to fully specified subjects (`orders.order.created`), never `orders.order.*`.
- **Subscribers Use Narrowest Scope:** Prefer exact subjects or narrow `*` wildcards (`orders.order.*`). Root or overly broad `>` subscriptions/ACLs are blocked unless explicitly justified.

### 2.3 Subject Versioning Rules

- Keep backward-compatible payload additions (such as optional JSON/Protobuf fields) on the existing subject by default.
- Introduce a new version only for breaking schema or semantic changes where old and new consumers must coexist cleanly during migration.
- Place `v<major>` strictly as the final token using a positive integer (`v1`, `v2`), never semver (`v1.2.3`) or mid-subject positioning (`orders.v2.order.created`).
- Never reuse a retired version token for a different contract; keep both versions active only for the planned migration window.

### 2.4 Compliant vs Non-Compliant Reference & Anti-Patterns

| Scenario / Anti-Pattern | Compliant | Non-Compliant | Why |
| --- | --- | --- | --- |
| Casing & separators | `orders.order-processing.completed` | `orders.Order_Processing.Completed` | Must use lowercase alphanumeric tokens with hyphens only. |
| Token order | `orders.order-processing.completed` | `orders.completed.order-processing` | Must follow `<domain>.<entity>.<action>` order. |
| Env / region / account leak | `payments.invoice.settled` | `prod.us-east-1.payments.invoice.settled` | Infra, env, region, and account belong outside subject names. |
| Per-message ID in subject | `orders.order.created` (ID in header) | `orders.order.created.ord-12345` | High cardinality bloats broker memory; carry entity IDs in headers/payload. |
| Implementation coupling | `orders.order.created` | `orders.stream-a.postgres.insert` | Never encode storage engines or internal Stream names in subjects. |
| Wildcard publishing | `Publish("orders.order.created")` | `Publish("orders.order.*")` | Publishers must target concrete subjects only. |
| Broad root subscription | `Subscribe("orders.order.*")` | `Subscribe(">")` | Global wildcard is overly broad and rejected on App User ACLs. |
| Contract versioning | `orders.order.created.v2` | `orders.v2.order.created.v1.2.3` | Version must be major-only (`v<major>`) and strictly the final token. |
| Excessive hierarchy | `orders.order.line-item.added` | `orders.order.s1.s2.s3.s4.s5.s6.s7` | Exceeds 8-token ceiling without filtering benefit. |

---

## 3. Guidelines & Guardrails

- **Separate Conflicting Persistence Lifetimes by Subject Subtree:** Keep short-lived business events (`orders.order.*`) distinct from long-retention audit events (`orders.order-audit.*`) so Streams can enforce separate retention without overlapping subjects.
- **Consumer Filters Stay Inside Stream Scope:** Never request a Consumer `filterSubject` outside what its parent Stream captures (Stream captures `payments.order.*`; Consumer filters `payments.order.created`), or the Consumer receives zero messages.
- **Avoid Subject-Level Sprawl:** Do not invent extra Stream-driven or application-specific wrapper tokens inside subjects; express Stream sharing and consumer filtering via existing hierarchical tokens.
- **Treat Subject Renames as Migrations:** Changing an active subject requires coordinated producer/consumer cutover and ACL/Stream updates; never drop an active subject from ACLs or Streams without verifying downstream dependencies.

---

## 4. SRE Onboarding Review & Provisioning Workflow

### 4.1 Intake Triggers & Pre-Approval Gate

Subject design reviews trigger automatically from three onboarding intake resources:

- **User & Subject ACLs:** [User Onboarding Intake](../app-guides/onboarding/user-intake.md) (USR-01, USR-02: F6 Publish Subjects, F7 Subscribe / Reply Subjects)
- **Stream Capture:** [Stream Onboarding Intake](../app-guides/onboarding/stream-intake.md) (STR-01, STR-02: F4 Captured Subject Filter(s))
- **Consumer Filtering:** [Consumer Onboarding Intake](../app-guides/onboarding/consumer-intake.md) (CON-01, CON-02: F6 Filter Subject(s))

Validate all four checks before provisioning:

1. Check syntax against Section 2 (`<domain>.<entity>.<action>[.<detail>][.v<major>]`, `[a-z0-9-]`, 3 - 5 tokens typical / max 8, no env/region/account tokens, no entity IDs, no `$`/`_`).
2. Confirm no root `>` wildcard or wildcard publish is requested on USR-01 / USR-02.
3. For JetStream subjects (STR-01 / STR-02), verify F4 does not overlap any existing Stream inside the same Account (`nats stream ls`).
4. For Consumers (CON-01 / CON-02), verify F6 is strictly narrower than or equal to the parent Stream's `spec.subjects`.

### 4.2 Intake Field to Manifest Enforcement Matrix

| Intake Form & Field ID | App Form Field Name | Validated Target | Target YAML / CRD Field |
| --- | --- | --- | --- |
| USR-01 / USR-02 (F6) | Publish Subjects | User publish ACLs ([User Standards](user.md)) | `config.merge.accounts.<ACCOUNT>.users[].permissions.publish.allow` |
| USR-01 / USR-02 (F7) | Subscribe / Reply Subjects | User subscribe ACLs ([User Standards](user.md)) | `config.merge.accounts.<ACCOUNT>.users[].permissions.subscribe.allow` |
| STR-01 / STR-02 (F4) | Captured Subject Filter(s) | Stream capture list ([Stream Standards](stream.md)) | `Stream` `spec.subjects[]` |
| CON-01 / CON-02 (F6) | Filter Subject(s) | Worker filter scope ([Consumer Standards](consumer.md)) | `Consumer` `spec.filterSubject` or `spec.filterSubjects[]` |

### 4.3 Fulfillment Execution

Subjects have no standalone apply step; apply validated subject lists inside the owning resource SOPs:

- **User ACLs:** [User Operations](../operations/user.md) (2.1 Create or 2.2 Update Option A live SIGHUP reload)
- **Stream Filters:** [Stream Operations](../operations/stream.md) (2.1 Create or 2.2 Update)
- **Consumer Filters:** [Consumer Operations](../operations/consumer.md) (2.1 Create or 2.2 Update immutable replacement)

---

## 5. Phase 1 Scope Boundary

- **Static Subject Lists & Manual Review:** Subjects are designed by Application Teams using Sections 1-3, validated manually by Platform SRE in Section 4, and configured in static nats-values.yaml ACLs and NACK Stream/Consumer CRDs.
- **Deferred to Phase 2 ([Scope](../scope.md)):** NATS server-side subject transforms/mappings, cross-account exports/imports, automated Event Catalog & Schema Registry, and CI/OPA Admission linting blocking non-compliant subjects.
- **References:** [NATS Subjects & Wildcards](https://docs.nats.io/nats-concepts/subjects) | [Synadia: Designing NATS Subject Hierarchies](https://www.synadia.com/blog/designing-nats-subject-hierarchies)
