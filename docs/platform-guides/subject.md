# NATS Subject Design & Platform Standards

Single authoritative guide for **Application Teams** (designing messaging contracts) and **Platform SRE** (validating and enforcing subjects across User ACLs, Streams, and Consumers). Having one shared standard prevents contract drift between app code and broker enforcement ([Application Onboarding](../app-guides/onboarding/overview.md)).

> **No Standalone Subject CRD:** NATS subjects have no standalone CRD; they are enforced via [User Standards](user.md), [Stream Standards](stream.md), and [Consumer Standards](consumer.md).

---

## 1. Subject Standards & Form-to-Manifest Mapping

Pattern: **`<domain>.<entity>.<action>[.<detail>][.v<major>]`** (extend right-side only; omit environment, region, and NATS Account tokens; `default.events` is the 2-token DEFAULT sandbox exception).

| Token | Role & Allowed Values | Example |
| --- | --- | --- |
| `<domain>` | Business domain owning the contract | `orders`, `payments`, `documents` |
| `<entity>` | Domain entity or resource | `order`, `invoice`, `extraction` |
| `<action>` | Lifecycle event, command, or outcome | `created`, `settled`, `completed` |
| `<detail>` *(optional)* | Narrower right-side split when streams/consumers filter on it | `us`, `card`, `retry` |
| `v<major>` *(optional)* | Trailing major contract version only on breaking changes | `v1`, `v2` |

### 1.1 Naming, Wildcard, Versioning & Form Enforcement Rules

| Intake Ref / Rule | Target File / Artifact | Target Field / Key | Standard & Rationale |
| --- | --- | --- | --- |
| USR-01/02 F6: Publish Subjects | deploy/k8s/nats/dev-values/nats-values.yaml | `users[].permissions.publish.allow` | Publishers send to concrete subjects only (never wildcards or root `>`). Validated via [User Standards](user.md). |
| USR-01/02 F7: Subscribe / Reply Subjects | deploy/k8s/nats/dev-values/nats-values.yaml | `users[].permissions.subscribe.allow` | Prefer exact subjects or narrow `*` (`orders.order.*`); root `>` ACLs blocked unless justified. |
| STR-01/02 F4: Captured Subject Filter(s) | deploy/k8s/nack/tenants/`<account>`/streams/`<stream>`.yaml | `spec.subjects[]` | Subject filters across independent Streams inside the same Account must stay disjoint ([Stream Standards](stream.md)). |
| CON-01/02 F6: Filter Subject(s) | deploy/k8s/nack/tenants/`<account>`/consumers/`<consumer>`.yaml | `spec.filterSubject` / `spec.filterSubjects[]` | Must fall strictly inside parent Stream `spec.subjects` ([Consumer Standards](consumer.md)). |
| Syntax, Depth & Prefixes | All YAML & CRD subject lists | Subject token string | Lowercase `[a-z0-9-]` only (no `_` or uppercase); 3-5 tokens typical (max 8, max 256 chars); never start with `$` or `_`. |
| Wildcards (`*`, `>`) | Subscriptions, Streams, ACLs only | Subject pattern string | `*` matches 1 token; `>` matches 1+ trailing tokens and must be the final token. |
| No High-Cardinality IDs | Message headers or payload | Subject token string | Never put UUIDs, order IDs, timestamps, or emails in subjects (~313 B/subject trie bloat and cache thrashing). |
| No Env / Region / Infra | Application contract namespace | Subject token string | Omit env, region, account, Stream names, pods, or DB names (e.g., postgres) so app contracts stay portable into Phase 2+. |
| Versioning (`v<major>`) | Trailing contract token | Final subject token | Keep backward-compatible payload additions on existing subjects; add trailing `.v2` (never semver `.v1.2.3` or mid-subject) only on breaking changes. |

### 1.2 Compliant vs Non-Compliant Reference

| Scenario / Anti-Pattern | Compliant | Non-Compliant | Why |
| --- | --- | --- | --- |
| Casing & separators | `orders.order-processing.completed` | `orders.Order_Processing.Completed` | Lowercase alphanumeric and hyphens only |
| Token order | `orders.order-processing.completed` | `orders.completed.order-processing` | Must follow `<domain>.<entity>.<action>` order |
| Env / region / account leak | `payments.invoice.settled` | `prod.us-east-1.payments.invoice.settled` | Cluster/K8s/Account boundaries handle env & isolation |
| Per-message ID in subject | `orders.order.created` (ID in header) | `orders.order.created.ord-12345` | High cardinality bloats broker routing memory |
| Implementation coupling | `orders.order.created` | `orders.stream-a.postgres.insert` | Never couple subjects to storage engines or Stream names |
| Wildcard publishing | `Publish("orders.order.created")` | `Publish("orders.order.*")` | Publishers must address concrete subjects only |
| Broad root subscription | `Subscribe("orders.order.*")` | `Subscribe(">")` | Global wildcard rejected on App User ACLs |
| Contract versioning | `orders.order.created.v2` | `orders.v2.order.created.v1.2.3` | Version must be major-only and strictly final token |
| Excessive hierarchy | `orders.order.line-item.added` | `orders.order.s1.s2.s3.s4.s5.s6.s7` | Exceeds 8-token ceiling without filtering benefit |

---

## 2. SRE Onboarding Review & Trigger Routing

### 2.1 Pre-Approval Guardrails
- Confirm all requested subjects satisfy Section 1.1 syntax, depth, no-ID, and no-env/infra rules.
- Reject root `>` wildcards and wildcard publish permissions on new application requests. The existing DEFAULT sandbox ACL `default.>` is a baseline exception; publishers still use concrete subjects.
- Separate conflicting persistence lifetimes into distinct subtrees (`orders.order.*` vs `orders.order-audit.*`) so Stream retention rules never collide.
- Treat any subject rename as a coordinated producer/consumer migration following [Resource Change Flow](resource.md#4-resource-change-flow). Check all Stream filters, Consumer filters and ACLs before cutover.

### 2.2 Action Routing & Handoff

| Trigger Intake & Fields | Pre-Condition Check | Cross-Resource Dependencies | Operations SOP | Completion Output |
| --- | --- | --- | --- | --- |
| USR-01 / USR-02 (F6, F7) | Valid syntax; concrete publish subjects; narrowest subscribe patterns | JetStream subjects must match a parent Stream ([Stream Standards](stream.md)) | [User Create](../operations/user.md#21-create) / [Update ACLs](../operations/user.md#option-a-update-permissions-allow--deny-acls----zero-downtime-sighup) | Approved publish/subscribe subjects confirmed in User handoff |
| STR-01 / STR-02 (F4) | Disjoint from every existing Stream inside the same Account | Updates dependent User publish/info ACLs if new subjects added | [Stream Create](../operations/stream.md#21-create) / [Update](../operations/stream.md#22-update) | Captured subject pattern active on `Stream` CRD |
| CON-01 / CON-02 (F6) | Strictly narrower than or equal to parent Stream `spec.subjects` | Phase 1 treats filter changes as coordinated Consumer replacement; triggers Consumer ACL sync in [User Standards](user.md) | [Consumer Create](../operations/consumer.md#21-create) / [Update](../operations/consumer.md#22-update) | Filter pattern active on `Consumer` CRD |

---

## 3. Phase 1 Scope Boundary

- **Static Subject Lists & Manual Review:** Enforced via static nats-values.yaml ACLs and NACK Stream/Consumer CRDs.
- **Deferred to Phase 2 ([Scope](../scope.md)):** Server-side subject mappings/transforms, cross-account exports/imports, Event Catalog & Schema Registry, and CI/OPA linting.
- **References:** [NATS Subjects & Wildcards](https://docs.nats.io/nats-concepts/subjects) | [Synadia: Designing NATS Subject Hierarchies](https://www.synadia.com/blog/designing-nats-subject-hierarchies)
