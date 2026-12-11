# NATS Stream Platform Standards

SRE and Platform Team design standards and pre-change validation rules for NACK-managed JetStream streams ([03-default-events.stream.yaml](../../deploy/k8s/nack/defaults/03-default-events.stream.yaml)). For runtime lifecycle steps, see [Stream Operations](../operations/stream.md).

---

## 1. Naming, Manifests & Ownership

| Artifact / Field | Platform Standard (Option A: Suffix-Free CR) | Default Example |
| --- | --- | --- |
| **K8s `Stream` CR (`metadata.name`)** | `<stream>` domain name in lowercase kebab-case (no `-stream` suffix; `namespace: nats`) | `default-events` |
| **JetStream Stream (`spec.name`)** | `<STREAM>` (`UPPERCASE_SNAKE_CASE`, immutable after create) | `DEFAULT_EVENTS` |
| **Account Binding (`spec.account`)** | References K8s `Account` CR `metadata.name` (`<account>`) | `default` |
| **Tenant CRD File Path** | `deploy/k8s/nack/tenants/<account>/streams/<stream>.yaml` | `deploy/k8s/nack/defaults/03-default-events.stream.yaml` |
| **Managing Controller & CLI Context** | `Deployment/nack` (`jetstream.nats.io/v1beta2`, `--control-loop`, `15s` sync); `nats-<account>-platform-user-ctx` | `nats-default-platform-user-ctx` |

---

## 2. Phase 1 Design Standards & Validations

Every new or modified `Stream` CRD must pass all design checks below before applying:

| Field / Policy | Phase 1 Standard (Must Pass) | Default Value | Rationale / Scaling Guardrail |
| --- | --- | --- | --- |
| **`storage`** | **`file`** (immutable after create) | `file` | Persists data across pod restarts; `memory` requires explicit RAM budget approval. |
| **`replicas`** | **`3`** on 3-node clusters (no `R=1` for persistent streams) | `3` | Survives single node/pod failure with Raft quorum (`2/3`). |
| **`retention` & `discard`** | Default `limits` + `discard: old` (`workqueue` / `interest` by SRE review) | `limits`, `old` | Prevents accidental data loss or blocked publishers if a worker stalls. |
| **Bounded Limits** | **Both `maxBytes` and `maxAge` explicitly bounded** (never `-1`) | `268435456` (`256MiB`), `72h`, `maxMsgs: 10000` | `maxMsgs` alone is unsafe against `1MB` `max_payload`; **`maxBytes * 3` fits inside account `max_file`**. |
| **`subjects`** | Follow [Subject Hierarchy Reference](account.md#5-subject-hierarchy-reference) and stay disjoint inside account | `["default.*"]` | Prevents overlapping-subject capture errors and keeps ACL scoping clean. |
| **`duplicateWindow`** | Keep short (`2m` server default; `1s - 30s` if unused) | `2m` (server default) | Dedup state stays in **Stream Leader RAM** for the full window. |
| **`maxConsumers`** | Bounded inside account `max_consumers` (well below `1,000`/stream) | `-1` (bounded by account `50`) | Prevents consumer sprawl exhausting stream metadata and Raft leader RAM. |

---

## 3. Guidelines & Guardrails

- **Throughput & Payload Ceiling**: Keep payloads `<= 1MB` (use external S3/GCS claim-check pointers for large blobs). Shard independent subjects across streams before approaching `~7,000` writes/s or `~10,000` ACKs/s on a single Raft stream group.
- **Mutability Check Before Edit**: `spec.name` and `spec.storage` are immutable; changing them requires creating a replacement stream (which discards existing messages unless migrated at app level). Tightening limits (`maxBytes`/`maxAge`/`retention`) prunes existing messages immediately.
- **NATS `2.15` Evacuation & Rebalance**: `replicas: 3` lets NATS `2.15` desired-state reconciliation move replicas cleanly (`evacuate` / `peer-remove`) during single-broker maintenance without data loss.
- **Never Mutate Permanently via CLI**: Because NACK runs `--control-loop` (`15s`), commit stream YAML changes to the repo and apply manually via `kubectl apply` rather than running permanent `nats stream add/edit`.

---

## 4. Phase 1 Scope Boundary

- **Cross-Account Mirrors / Sources, `jsDomain`, Backup & DR**: Keep streams account-local in Phase 1; subject transforms, stream mirroring/sourcing, JetStream domains, scheduled backups/restores, and DR are deferred to Phase 2 ([Scope](../scope.md)).
- **Deletion Locks (`preventDelete` / `preventUpdate`)**: Kept `false` in Dev for smoke iteration; enable `true` if extra accidental-CRD-delete protection is required in Phase 1 (`Phase 2` policy automation deferred).
