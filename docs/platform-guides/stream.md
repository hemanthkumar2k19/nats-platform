# NATS Stream Platform Standards

SRE and Platform Team design standards and pre-change validation rules for NACK-managed JetStream streams ([03-stream.yaml](../../deploy/k8s/nack/defaults/03-stream.yaml)). For runtime lifecycle steps, see [Stream Operations](../operations/stream.md).

---

## 1. Naming & NACK Ownership

| Resource / Field | Platform Standard | Default Example |
| --- | --- | --- |
| **Kubernetes CR (`metadata.name`)** | Lowercase kebab-case in `namespace: nats` | `default-stream` |
| **JetStream Stream (`spec.name`)** | `UPPERCASE_SNAKE_CASE` (immutable after create) | `DEFAULT_STREAM` |
| **Account Binding (`spec.account`)** | Must reference an active NACK `Account` CR | `default-account` |
| **Controller Governance** | Strictly NACK `Stream` CRDs (`--control-loop`, `15s` sync); never manage permanently via CLI | `jetstream.nats.io/v1beta2` |

---

## 2. Phase 1 Stream Standards & Validations

Every new or modified `Stream` CRD must pass all design checks below before applying:

| Field / Policy | Phase 1 Standard (Must Pass) | Default Value | Rationale / Scaling Guardrail |
| --- | --- | --- | --- |
| **`storage`** | **`file`** (immutable after create) | `file` | Ensures persisted durability across pod restarts; `memory` requires explicit RAM budget approval. |
| **`replicas`** | **`3`** on 3-node clusters (no `R=1` for persistent streams) | `3` | Survives single node/pod failure with Raft quorum intact (`2/3`). |
| **`retention` & `discard`** | Default `limits` + `discard: old` (`workqueue` / `interest` only by SRE review) | `limits`, `old` | Prevents accidental data loss or blocked publishers when a consumer falls behind. |
| **Bounded Limits** | **Both `maxBytes` and `maxAge` explicitly bounded** (never `-1` / unlimited) | `268435456` (`256MiB`), `72h`, `maxMsgs: 10000` | `maxMsgs` alone is unsafe against `1MB` `max_payload`; **`maxBytes * 3` must fit inside account `max_file`**. |
| **`subjects`** | Must follow [Subject Hierarchy Standards](account.md#3-subject-hierarchy-standards-nats-design-best-practices) and stay disjoint within the account | `["default.*"]` | Avoids overlapping-subject capture errors and keeps ACL scoping clean. |
| **`duplicateWindow`** | Keep short (`2m` server default; `1s - 30s` if publisher dedup is unused) | `2m` (server default) | Dedup state lives in **Stream Leader RAM** for the full window; long windows cause leader memory skew. |
| **Consumer Cap (`maxConsumers`)** | Bounded inside account `max_consumers` (below NATS `2.15` default safety cap of `1,000`/stream) | `-1` (bounded by account `50`) | Prevents runaway consumer sprawl exhausting stream metadata and Raft leader RAM. |

---

## 3. Guidelines & Guardrails (Scale & NATS 2.15)

- **Throughput & Payload Ceiling**: Keep payloads `<= 1MB` (use external S3/GCS claim-check pointers for large files). Shard independent subjects across multiple streams before approaching `~7,000` writes/s or `~10,000` ACKs/s on a single Raft stream group.
- **Mutability Check Before Edit**: `spec.name` and `spec.storage` cannot be modified in-place; changing them requires creating a replacement stream or backup/recreate. Tightening `maxBytes`/`maxAge` or changing `retention` prunes messages immediately.
- **NATS `2.15` Evacuation & Backup Compatibility**: Setting `replicas: 3` lets NATS `2.15` desired-state reconciliation move replicas (`evacuate` / `peer-remove`) cleanly during node maintenance without losing quorum, and `nats stream backup` preserves metadata and payloads cleanly.
- **Production Lock Readiness**: `preventDelete` and `preventUpdate` remain `false` in Dev for smoke-test iteration; enable `true` on critical Stage/Prod audit streams.

---

## 4. Phase 1 Scope Boundary (Parked for Later)

- **Cross-Account Mirrors / Sources & `jsDomain`**: Keep streams account-local in Phase 1; subject transforms, stream mirroring/sourcing, and JetStream domains are deferred to Phase 2.
