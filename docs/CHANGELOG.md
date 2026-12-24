# Changelog

## 2026-12-24

### Changed
- Correct TCP readiness pull validation to match the original JetStream event subject and the pull inbox subscription ID.
- Wait for the TCP readiness script's own unfinished pull to expire on exit and report the synthetic event ID if the ACK remains unconfirmed.
- Report the durable's pending, unacknowledged and waiting-pull counts when TCP readiness stops before publishing.
- Refocused TCP sanity on nine DEFAULT JetStream developer readiness checks, with System health checks and application-identity verification of Stream, Consumer, publish, pull, and ACK. ACL probes remain in the commissioning suite.
- Removed the Core request/reply probe from TCP sanity so the 12 remaining checks can run with an application user that can subscribe to reply inboxes for JetStream responses.

## 2026-12-23

### Added
- Added executable `scripts/verify-tcp-access.sh` for 13 basic three-tier sanity checks over plaintext TCP using shell and netcat, with no NATS CLI, jq or Python dependency. Retains the disposable DEFAULT guard, validates PubAck and ACK progress, and documents host-side usage.

### Documentation
- Documented KIND and shared Dev configuration parity, DEFAULT NACK resources and effective ACL inspection, and existing three-tier verification scripts. Unified application environment variables, SDK integration, publishing and acceptance guidance across Local Setup, Client Setup and Developer Communication.

## 2026-12-22

### Documentation
- Documented copying the existing DEFAULT application Secret into an approved workload namespace, with namespace selection and matching Client Setup guidance.
- Simplified developer navigation to connect, configure the SDK, test, onboard and accept. Removed quick-access and repeated standards links, retaining subject standards at request preparation and the shared resource lifecycle for onboarding.
- Consolidated the Application Overview and Application Onboarding overview into [Developer Communication](app-guides/developer-communication.md), retaining the task-specific guides and intake forms. Updated repository links to the consolidated entry point.
- Simplified Application Guide navigation and removed repeated onboarding and connectivity guidance. Clarified that teams obtain approved raw DEFAULT credentials from SRE and create the workload Secret in their application namespace.
- Promoted the temporary developer communication draft to [Developer Communication](app-guides/developer-communication.md), the Application Team entry point for connectivity, approved default smoke tests, onboarding, guide navigation and application readiness. Updated the Application Guides, README and Platform overview to direct teams to this entry point and clarify workload network access and DEFAULT usage.

## 2026-12-21

### Changed
- Updated the DEFAULT smoke-test permissions and verification scripts: request/reply inbox publish access for the sandbox only, actual PubAck and deduplication checks, stored/pulled payload and ACK floor validation, disposable-environment confirmation, unique temporary platform resources and safe absent-resource API probes. Removed the unused default direct-get ACL because the baseline Stream disables direct access. Rebuild the utility image before running the scripts.

### Documentation
- Corrected SRE/Platform handoff consistency across deployment, installation, capacity, resource lifecycle, Day-2 operations, observability, troubleshooting and Application Guides. Documented actual 178Gi admission ceiling, 450Gi sizing option (including DEFAULT's reserved quota) for the modeled workload, Consumer quota semantics, explicit point-read and inbox scope, environment acceptance, active Helm values and staged rollback, controlled smoke-test/teardown, alert expressions and current-generation CR readiness. Fixed case-sensitive links and local setup dependency ordering.

## 2026-12-20

### Documentation
- Aligned all nine [Application Guides](app-guides/developer-communication.md) with the shared resource lifecycle and Platform/SRE standards, preserving intake Form IDs, Field IDs and SDK pins. Corrected onboarding and retirement coordination, retention and cursor-reset rules, exact ACL bindings, workload Secret delivery, connection readiness, publish acknowledgments, explicit Consumer binding, delayed retry and graceful shutdown guidance. Added local acceptance checks and application troubleshooting.

## 2026-12-18

### Added
- Added lightweight utility container [deploy/util/Dockerfile](../deploy/util/Dockerfile) (built from `NATS_BOX_IMAGE=natsio/nats-box:0.20.2` with baked `scripts/`, zero external GitHub/Go downloads during build) and clean on-demand Kubernetes Pod manifest [deploy/k8s/manifests/nats-util-pod.yaml](../deploy/k8s/manifests/nats-util-pod.yaml) (`nats://nats-svc:4222`, `nats-auth-secret` env injection, `automountServiceAccountToken: false`, commented `quay-pull-secret` block) for running Day-0 verification scripts via `kubectl exec` without external NLB or workstation `nats` CLI.

### Changed
- Added explicit `Step 6: Stop & Remove the nats-util Pod` cleanup to `docs/installation.md`, made in-cluster `nats-util` Pod execution the primary Step 4 / Step 5 validation path (preserving optional workstation NLB/CLI context setup and syncing cross-anchors across `docs/operations/{overview,cluster,account,server,user}.md` and `docs/platform-guides/overview.md`).
- Expanded `deploy/k8s/manifests/nats-util-pod.yaml` env controls (`NATS_SERVER`, `NATS_REPLICAS`, `NATS_NAMESPACE`, `NATS_AUTH_SECRET`, `HOME`, `XDG_CONFIG_HOME`, commented `NATS_CLIENT_NLB`) and simplified `deploy/util/Dockerfile` to layer `scripts/` directly onto `NATS_BOX_IMAGE` (`ENTRYPOINT []` + clean `trap` loop) with `arm64`, `amd64`, and Quay mirror build guide comments.
- Converted all `4` verification/provisioning scripts in `scripts/*.sh` from `bash` to strict POSIX `#!/bin/sh` (`set -eu`, `[ ... ]`, POSIX endpoint splitting, `sleep 1`) so they execute natively under Alpine BusyBox `ash` inside `natsio/nats-box:0.20.2` (and updated `nats-util` interactive shell examples in `nats-util-pod.yaml`, `docs/installation.md`, and `docs/deployment.md` to `sh`).
- Updated `scripts/verify-app-access.sh` defaults to `DEFAULT_STREAM` / `default-consumer` (with optional `NATS_STREAM_NAME` / `NATS_CONSUMER_NAME` / `NATS_EVENT_SUBJECT` env overrides) matching the reverted default CRDs (`01-default.account.yaml`, `03-default-events.stream.yaml`, `04-default-worker.consumer.yaml`).
- Aligned the default application user ACLs, CLI provisioning helper, deployment and local setup examples, and platform and operations guides with the active NACK default CRDs: `default-account` (NATS account `DEFAULT`), `default-stream` (JetStream stream `DEFAULT_STREAM`), and `default-consumer`. This corrects readiness checks, permissions, and verification commands for the existing default resources.

### Documentation
- Established [Resource Lifecycle](platform-guides/resource.md) as the shared Application Team/SRE reference for provisioning, change coordination, retirement, handoff and request routing. Aligned Platform standards and Operations SOPs with dependency order, namespace uniqueness, retention, credential verification, staged broker maintenance, environment overlays, compatibility checks and recovery. Application Guides and deployment manifests were outside the documentation change scope.
- Added an SRE resource provisioning flow and aligned Day-2 readiness gates in [Operations Overview](operations/overview.md), clarifying Account and Platform User bootstrap, Stream and Consumer dependencies, and Application User provisioning before handoff.
- Reworked [AGENTS.md](../AGENTS.md) into compact repository implementation and maintenance instructions covering configuration, scripts, source code, related documentation updates, change records, and validation, with platform design decisions governed by the relevant project context.
- Updated `docs/installation.md`, `docs/deployment.md`, and `README.md` to document `deploy/util/Dockerfile` and `deploy/k8s/manifests/nats-util-pod.yaml`.

## 2026-12-15

### Added
- Added `4` compact, Phase-1-aligned Application Developer Guides under `docs/app-guides/` (overview, [local-setup.md](app-guides/local-setup.md), [client-setup.md](app-guides/client-setup.md), [consumer-guide.md](app-guides/consumer-guide.md)) distilled from `old-version-docs/developer-docs/` with pinned SDK versions aligned to `nats:2.15.3-alpine` (`nats.go` `v1.55.0`, `jnats` `2.27.0`, `nats-py` `2.17.0`), platform-enforced client/auth options, and Durable Pull Consumer standards, linked from the onboarding and Platform overviews.
- Created dedicated [docs/platform-guides/subject.md](platform-guides/subject.md) as the single unified Subject Design & Platform Standards guide for both Application Teams and Platform SRE (`1..5` layout combining `<domain>.<entity>.<action>[.<detail>][.v<major>]` hierarchy, wildcard scoping, versioning policy, anti-patterns, compliant/non-compliant examples, and onboarding enforcement matrix from `old-version-docs/subject-guide.md`) and cross-referenced it across `user.md`, `stream.md`, `consumer.md`, and `docs/app-guides/onboarding/`.
- Standardized the full Application Onboarding suite under `docs/app-guides/onboarding/` (`overview.md`, `account-intake.md`, `user-intake.md`, `stream-intake.md`, `consumer-intake.md`) as Confluence-ready pure Markdown tables (`0` backticks, `0` code fences, tool-agnostic) with Form IDs (`ACC-01..03`, `USR-01..04`, `STR-01..03`, `CON-01..03`) and persistent per-resource Field IDs (`F1..`).
- Added 1-to-1 SRE Form-to-YAML/CRD translation matrices in `docs/platform-guides/{account,subject,user,stream,consumer}.md` with separated `Target File / Artifact` and `Target Field / Key` columns connecting every onboarding form field (`F1..`) directly to `nats-values.yaml`, Kubernetes Secrets, and NACK CRDs (`Account`, `Stream`, `Consumer`).

### Changed
- Fixed end-to-end onboarding dependency logic across `onboarding/overview.md` and `platform-guides/{user,consumer}.md` (`Stream -> Consumer -> App User` for new consuming services or `Consumer -> User ACL Update` via `SIGHUP` for existing users, plus workload-namespace Secret delivery clarity in `platform-guides/user.md` and `maxDeliver`/`backoff` alignment in `consumer.md`).
- Absorbed Stream Boundary design principles, Reuse vs Create decision criteria, and anti-patterns from `old-version-docs/stream-design.md` into `docs/platform-guides/stream.md` (`1.2`-`1.4`) and linked the criteria from `docs/app-guides/onboarding/stream-intake.md`.
- Refactored all `8` guides in `docs/platform-guides/` into a uniform, zero-duplication `3`-section structure (`1. Standards & Form-to-YAML Mapping`, `2. SRE Onboarding Review & Trigger Routing` split into `2.1 Pre-Approval Guardrails` and `2.2 Action Routing & Handoff`, `3. Phase 1 Scope Boundary`, plus `4. Permission Profiles Reference` in `user.md`), separating `Target File / Artifact` and `Target Field / Key` (`Target Field / Setting` in `cluster.md` and `server.md`), removing workflow arrow chains and runtime CLI commands into `docs/operations/`, preserving exact `F1..` Field ID parity, and syncing cross-links (`stream-intake.md`, `operations/user.md`).
- Updated `docs/operations/user.md` guardrail link to `../platform-guides/user.md#21-pre-approval-guardrails` alongside `#4-permission-profiles-reference`, added `<workload-namespace>` Secret create/rotate/delete commands matching `USR-01`/`03`/`04` (`F4`), and repaired cross-links across `docs/scope.md`, `docs/deployment.md`, `docs/operations/{overview,user}.md`, and `docs/platform-guides/`.
- Fixed logical consistency findings across `docs/platform-guides/`: aligned `server.md` capacity ceiling to `900` peak writes/s and `4.48 MB/s` (`13.4 MB/s` cluster) per `docs/resources.md`, clarified `GiB`/`GB` and remaining per-node vs cluster `max_file` headroom in `account.md`, synced `<service>-app-user` naming and read-API applicability in `user.md`, added `filterSubjects` immutability in `consumer.md`, linked both Create and Update anchors in `subject.md`, and tightened helper scheduling wording in `cluster.md`.

### Removed
- Removed monolithic `docs/app-guides/onboarding.md`, splitting App Team intake/verification from Platform SRE review/provisioning.

## 2026-12-13

### Added
- Added `Component / Build Type` column to both `Wave 1` and `Wave 2` tables in `docs/scope.md`, mapping every capability to off-the-shelf CNCF tools (`ArgoCD`/`Flux`, `cert-manager`), `nats-platform-operator` (K8s Operator), `nats-platform-portal` (Web/API + DB), `nats-platform-workers` (`dlq`/`archiver`), and `nats-platform-sdk` (Client Libraries), including the Field-Level DEK vs Claim-Check payload encryption strategy.
- Added the `Target Platform Architecture (Phase 2+)` capability matrix (`Capability | Limitations of NATS | Design Proposed`) to `docs/scope.md` covering Backup/Restore, Tiered Storage + S2 Compression, NKey+JWT Resolver, TLS/Encryption, Subject/Consumer Registry, Message Contracts, Golden SDKs, DLQ/Redrive, OTel Tracing, Self-Service + OPA Policy, Developer Console, and FinOps Metering.

### Changed
- Renamed `Target Platform Architecture` -> `Target Solution Architecture (Phase 2+)` in `docs/scope.md`, split target capabilities into **Wave 1: Phase 2 -- Automation & Governance** (GitOps PR workflows, custom Security Controller managing `NATSAccount`/`NATSUser` CRDs with `NKey + JWT`, Policy-as-Code/Admission Gate, `cert-manager` TLS/mTLS, Backup/Restore Controller, Tiered Storage + S2 Compression) and **Wave 2: Platformisation of the Solution** (Registry, Message Contracts, Golden SDKs, DLQ/Redrive, Payload Security, Self-Service Developer Portal/Console, FinOps; omitting OTel tracing), and aligned the Phase 2 matrix rows accordingly.
- Aligned `Phase 2` cells in `docs/scope.md` (`Cluster Topology`, `JetStream Replication`, `Disaster Recovery`) to lock single-cluster topology (`multi-cluster / Gateway / Leafnode excluded`) consistently across the document.

## 2026-12-11

### Added
- Populated `docs/scope.md` with the authoritative `Phase 1 vs Phase 2` Enablement Matrix, plaintext VPC security boundary, and manual provisioning scope.
- Created `docs/onboarding.md` containing the Jira Request Intake Template, Platform Team Manual Review Checklist, manual fulfillment order, and App Team Handoff & SDK Contract.
- Created `docs/operations/troubleshooting.md` for Phase 1 single-cluster Incident Triage (`Pod Crash/Pending`, `JetStream ENOSPC`, `NACK READY=False`, and `>= 2/3` Raft quorum loss recovery rules).
- Created dedicated Day-2 SOPs in `docs/operations/nack.md` and `docs/operations/surveyor.md` (`Upgrade`, `Update`, `Restart`, `Delete`, with inline Rollbacks) including public-to-internal Helm `.tgz` vendoring (`https://nats-io.github.io/k8s/helm/charts/` -> `deploy/k8s/charts/` -> `git push`) and server-side CRD application for NACK upgrades.

### Changed
- Removed `nats stream backup`/`stream restore` and `Vault/backup` recovery assumptions across `docs/operations/{cluster,server,account,user,stream}.md`, `docs/installation.md`, and `docs/platform-guides/stream.md`, explicitly marking PVC/PV/Account/Stream/Secret deletions as permanent and non-rollbackable in Phase 1.
- Aligned `GitOps = N/A` (`manual SRE execution from Git-tracked manifests`) and unified `"Phase 2"` boundary wording across `docs/platform-guides/*`, `docs/operations/overview.md`, `docs/deployment.md`, and `scripts/enable-app-access.sh`.
- Separated helper operations and Kubernetes worker node lifecycle out of `docs/operations/cluster.md` and `docs/operations/server.md` (removed `kubectl cordon`/`drain`/`uncordon` and standalone `Server Drain`, embedding in-pod `preStop`/`nats-server -sl=ldm` drain cleanly into `Restart` and `Replace`), added upstream-to-internal `.tgz` vendoring to `cluster.md`, and updated `docs/operations/overview.md` and `docs/platform-guides/{overview,cluster,server}.md`.
- Isolated `Account` vs `User` scope across `docs/platform-guides/{account,user}.md` and `docs/operations/{account,user}.md`: `Account` owns quotas, `Account` CRDs, and subject namespace design, while `User` is the single source of truth for AuthN (`Secret`, `container.env`, CLI contexts) and AuthZ/SBAC permissions (removing duplicated RBAC YAML from `docs/operations/account.md` and adding both Platform + Application user templates and `${NATS_SERVER}` alignment to `docs/operations/user.md`).
- Standardized all 6 resource guides in `docs/platform-guides/` (`cluster.md`, `server.md`, `account.md`, `user.md`, `stream.md`, `consumer.md`) and `overview.md` onto a uniform 4-section template (`1. Naming, Manifests & Ownership`, `2. Phase 1 Design Standards & Validations`, `3. Guidelines & Guardrails`, `4. Phase 1 Scope Boundary`, plus `5. Reference` in `account.md` and `user.md`) covering all minor Kubernetes/NATS identifiers, YAML paths, env vars, Secrets, and CLI contexts.
- Adopted **Option A (suffix-free CRD `metadata.name` and domain-driven file naming)** across `deploy/k8s/nack/defaults/` (`01-default.account.yaml` `default`/`DEFAULT`, `02-auth-secrets.yaml.example`, `03-default-events.stream.yaml` `default-events`/`DEFAULT_EVENTS`, `04-default-worker.consumer.yaml` `default-worker`), defined the tenant CRD directory standard (`deploy/k8s/nack/tenants/<account>/{account.yaml,streams/<stream>.yaml,consumers/<consumer>.yaml}`), and aligned `nats-values.yaml`, `nack-values.yaml`, `deploy/local/local_setup.md`, `docs/installation.md`, `docs/operations/`, `docs/deployment.md`, `docs/observability.md`, `README.md`, and `scripts/`.

## 2026-12-08

### Added
- Created dedicated `docs/installation.md` covering the complete Day-0 SRE onboarding journey (repo clone/pull, namespace & Secrets, vendored Helm installs, default NACK CRDs, CLI context setup, ordered `./scripts/verify-*.sh` Smoke + RBAC checks, single-command copy blocks, and inline + full teardown Rollbacks).
- Added commented dedicated-node-pool `nodeSelector` (`workload: nats`) and `tolerations` (`workload=nats:NoSchedule`) blocks across `deploy/k8s/{nats,nack,nats-surveyor}/dev-values/*.yaml` and documented the Shared EKS placement option in `docs/deployment.md`.

### Changed
- Updated `docs/installation.md` Step 4 and Step 5 (plus cross-links in `docs/operations/`) to target the cluster's L4 NLB endpoint via exported `NATS_CLIENT_NLB` and `NATS_SERVER="nats://${NATS_CLIENT_NLB}:4222"` instead of defaulting to `kubectl port-forward`, and updated `scripts/*.sh` to honor `NATS_CLIENT_NLB` automatically when `NATS_SERVER` is unset.
- Streamlined `docs/operations/overview.md` and `docs/operations/cluster.md` for Day-2 ongoing operations (`Upgrade`, `Update`, `Add Node`, `Remove Node`, `Delete`), linking Day-0 provisioning, default CRDs, CLI setup, and smoke tests to `docs/installation.md`, and updated cross-references across `docs/deployment.md`, `docs/resources.md`, and `docs/operations/`.
- Reordered `docs/operations/cluster.md` so `1.2 Validation & CLI Context Setup` immediately follows `1.1 Create` before any Day-2 operation (`2.1 Upgrade` through `2.5 Delete`), ensuring `nats-sys-user-ctx` exists in reading order, and updated `cluster.md#*` links across `docs/resources.md` and `docs/operations/`.
- Standardized all 7 runbooks in `docs/operations/` (`overview.md`, `cluster.md`, `server.md`, `account.md`, `user.md`, `stream.md`, `consumer.md`) with a GitHub repo-first quick journey in `overview.md`, strict single-command copy blocks across every procedure, and inline `Rollback` steps directly under each mutating operation.
- Fixed `run_denied` / `run_expected_isolation` in `scripts/verify-{platform,app,sys}-access.sh` to detect server-logged `Permissions Violation` / `Authorization Violation` messages before checking exit status, avoiding false negatives when `nats req` or `nats server ping` exit `0` after async permission errors.
- Updated `docs/operations/overview.md` Section 3 into an ordered `Recommended Operations Order & Readiness Gates` table explaining why top-down provisioning / reverse decommissioning order is required and what each gate validates before moving to the next SOP.
- Added fail-fast layered diagnostics (`Tooling/Credentials` -> `TCP Network Reachability` -> `NATS AuthN/RTT` -> `Subsystem/Resource Readiness` -> `End-to-End Smoke Test` -> `RBAC Guardrails`) and fixed `nats-auth-secret` fallback key lookup (`sys-password`, `platform-password`, `app-password`) across all four scripts in `scripts/`.
- Aligned `scripts/` (`enable-app-access.sh`, `verify-sys-access.sh`, `verify-platform-access.sh`, `verify-app-access.sh`) to the current accounts (`$SYS`, `DEFAULT`), users (`sys-user`, `default-platform-user`, `default-app-user`), resources (`DEFAULT_STREAM`, durable pull `default-consumer`, `default.*`), Secret/env-var password resolution (`NATS_SYS_PASSWORD`, `NATS_DEFAULT_PLATFORM_PASSWORD`, `NATS_DEFAULT_APP_PASSWORD`), and current SBAC allow/deny rules (removing legacy `payment-system`/`DELIVERY`/`*.secret.>` checks and adding `$JS.API.META.>`/`$JS.API.SERVER.>`/`$JS.API.INFO` boundary checks).
- Aligned all Helm values and documentation (`deploy/k8s/nats/dev-values/nats-values.yaml`, `nack-values.yaml`, `nats-surveyor-values.yaml`, `README.md`, `docs/deployment.md`, `docs/operations/`, and `docs/platform-guides/`) to the `docs/resources.md` baseline: `3 x 2 vCPU / 8 GB` (`m6i.large`) worker nodes, NATS pod `500m/1500m` CPU, `1Gi/4Gi` RAM, and `GOMEMLIMIT: "3200MiB"`.
- Converted the node placement note in `docs/deployment.md` into a compact `Pod Placement Strategy` section detailing 1-per-node broker `podAntiAffinity` / `workload=nats:NoSchedule` isolation and keeping `nack`/`nats-surveyor` helper pods on separate Shared EKS nodes for outage resilience.
- Reordered and decluttered `docs/resources.md` (Section 1.1 Assumptions -> Section 1.2 Outputs & Rounded Size with `2 vCPU / 8 GB` node justification -> Section 2 AWS EKS Infrastructure Proposal at the end, removing dense inline code formatting).
- Updated `docs/resources.md` with two structured tables (`Table 1` `infra_calc.html` inputs at `3.0x` peak burst; `Table 2` `infra_calc.html` outputs + recommended rounded `3 x m6i.large` `2 vCPU / 8 GB` + `3 x 300Gi gp3` machine size) and explicit Dev environment / Shared EKS DaemonSet guidance.
- Simplified Section 2 of `docs/resources.md` into a plain-English, single-table capacity summary for quick review.
- Scaled baseline JetStream storage to **`300Gi` PVC x 3 (`900Gi` cluster)** and `fileStore.maxSize: 210Gi` (`~178Gi`/node allocatable @ `85%`, keeping `DEFAULT.max_file: << 180GB >>`) for Conservative Approach A (`300` JS/s `100%` JetStream, `2.5 KiB` avg -> `5 KiB` max payload, `72h`, `R=3`), simplified `docs/resources.md` into an AWS Shared EKS / cloud-agnostic single-table estimation with a dedicated EKS Node Group proposal, and updated `deploy/k8s/nats/dev-values/nats-values.yaml`, `README.md`, `docs/deployment.md`, `docs/operations/`, and `docs/platform-guides/`.
- Aligned `docs/operations/account.md` (`--control-loop` mode note and `<= 119Gi` / `85%` cluster capacity guardrail matching `docs/platform-guides/account.md`) and `docs/operations/consumer.md` (`nats-<app-username>-ctx` context naming) during final `docs/operations/` audit.
- Packaged vendored upstream Helm charts into sealed `.tgz` archives under `deploy/k8s/charts/` (`nats-2.15.3.tgz`, `nack-0.36.0.tgz`, `surveyor-0.20.12.tgz`), removed untarred upstream directories/files from `deploy/k8s/{nats,nack,nats-surveyor}/`, and updated `README.md`, `deploy/local/`, and `docs/` commands to install directly from `./deploy/k8s/charts/*.tgz`.
- Reorganized `deploy/k8s/` into self-contained per-component Helm chart directories (`deploy/k8s/{nats,nack,nats-surveyor}/` with `dev-values/` subfolders for environment overrides) and moved `nats-surveyor-ingress.yaml` to the platform-agnostic `deploy/k8s/manifests/` folder.
- Updated `README.md`, `deploy/local/`, `docs/operations/`, `docs/platform-guides/`, `docs/deployment.md`, and `docs/resources.md` to reference local chart paths (`./deploy/k8s/{nats,nack,nats-surveyor}`) and `dev-values/` without requiring external Helm repo access.

## 2026-12-06

### Added
- Created `docs/platform-guides/overview.md` mapping all 6 Platform Standards guides (`cluster`, `server`, `account`, `user`, `stream`, `consumer`) to their Operations SOPs, source manifests, and architecture/sizing/observability docs.
- Created Phase 1 Platform Standards and pre-change validation guides in `docs/platform-guides/cluster.md`, `docs/platform-guides/server.md`, `docs/platform-guides/account.md`, `docs/platform-guides/stream.md`, and `docs/platform-guides/consumer.md` (alongside existing `user.md`), incorporating NATS `2.15` desired-state reconciliation/evacuation, JetStream scaling anti-patterns, and Subject Hierarchy design standards.

### Changed
- Merged remaining unique sizing/co-location math, protocol defaults, storage quota tree, and references from `docs/guidelines.md` into `docs/platform-guides/{overview,server,account}.md`, updated `docs/deployment.md`, and removed redundant `docs/guidelines.md`.
- Aligned `docs/deployment.md` (`nats-svc` `:4222` default port vs KIND `:8222` NodePort, NACK `--control-loop` Account CR connection behavior, and updated `operations/` / `platform-guides/` links) and linked `docs/platform-guides/overview.md` in `docs/operations/overview.md`.

## 2026-12-04

### Added
- Created end-to-end SRE lifecycle SOPs in `docs/operations/stream.md` (`Create`, `Update`, `Delete` via NACK `Stream` CRDs, mutability rules, and quota checks) and `docs/operations/consumer.md` (`Create`, `Update`, `Delete` via durable NACK `Consumer` CRDs, app SBAC ACL sync, and mutability rules), and linked them in `docs/operations/overview.md`.
- Created end-to-end SRE lifecycle SOPs in `docs/operations/account.md` (`Create`, `Update`, `Delete` across Secrets, `nats-values.yaml`, NACK `Account` CRD, and `nats` CLI) and `docs/operations/user.md` (`Create`, `Update` via live `SIGHUP` ACLs vs Secret password rotation restart, and `Delete`) and linked them in `docs/operations/overview.md`.
- Created standardized default reference & smoke-test manifests under `deploy/k8s/nack/defaults/` (`01-account.yaml` `DEFAULT` / `default-account`, `02-user-secret.yaml.example`, `03-stream.yaml` `DEFAULT_STREAM`, `04-consumer.yaml` `default-consumer`) and removed legacy `ECOMMERCE` / `ORDERS` manifests.
- Created `docs/observability.md` as a Confluence-ready Enterprise Observability onboarding guide with a simplified `TBD` SRE firewall placeholder, expanded Dev troubleshooting metrics (`34` metrics verified against `docs/notes.md`), and nominal operational-health alert thresholds.
- Created compact SRE/Platform operational SOPs in `docs/operations/overview.md` (Prerequisites, Tools Required, CLI Context Setup), `docs/operations/cluster.md` (Create, Upgrade, Update, Add Node, Remove Node, Delete), and `docs/operations/server.md` (Restart, Drain, Replace) following official NATS/Kubernetes guidance.
- Populated `docs/resources.md` with Section 1 (Standard Estimation of Traffic for a Payments Bank Dev workload at `72h` retention backed by exact `infra_calc.html` formulas) and Section 2 (Required CSP Resources: cloud-agnostic requirements, AWS/GCP/Azure recommendations, and excluded/conditional services).

### Changed
- Expanded `deploy/local/local_setup.md` with full local YAML validation, KIND deployment using `deploy/local/nats-local-values.yaml`, NACK default CRD smoke tests, 3-tier SBAC checks, R=3 pod failover, Surveyor checks, and teardown steps (replacing its old pointer to `README.md`).
- Pinned Helm naming/namespace defaults (`nameOverride`, `fullnameOverride`, `namespaceOverride: "nats"`), `config.cluster.port: 6222`, `config.cluster.noAdvertise: true`, `config.nats.port: 4222`, `config.monitor` (`8222`), `service.ports`, `podDisruptionBudget.enabled: true`, and `serviceAccount.enabled: false` in `deploy/k8s/nats/nats-values.yaml`; pinned overrides in `nack-values.yaml` and `nats-surveyor-values.yaml`; added `namespace: nats` across `deploy/k8s/nack/defaults/`; fixed `.gitignore` path for `deploy/k8s/nack/defaults/02-user-secret.yaml`; and aligned `docs/operations/`, `docs/deployment.md`, and `README.md`.
- Simplified `README.md` to focus strictly on repository structure, pinned versions, baseline sizing/architecture, and auth/CRD model (removing operational install, verification, failover, and teardown commands covered in `docs/operations/` and `docs/deployment.md`).
- Uncommented and pinned container image tags (`nats:2.15.3-alpine`, `natsio/nats-server-config-reloader:0.25.0`, and `natsio/jetstream-controller:0.25.0`) across `deploy/k8s/nats/nats-values.yaml` and `deploy/k8s/nack/nack-values.yaml`.
- Standardized SRE user and permission documentation in `docs/platform-guides/user.md` (`1. Naming`, `2. Default Types & Who Uses Them`, `3. Guidelines`, `4. Permission Profiles`), renamed `sys-operator` to `sys-user`, standardized CLI context names to `nats-<username>-ctx` (`nats-sys-user-ctx`, `nats-default-platform-user-ctx`, `nats-default-app-user-ctx`), moved `$JS.API.META.>` and `$JS.API.SERVER.>` strictly under `sys-user`, removed `*.secret.>` carve-outs, and kept consumer policy NACK durable-only across `deploy/k8s/`, `README.md`, and `docs/`.
- Replaced `ECOMMERCE` / `ORDERS` / `orders-client` / `platform-admin` with `DEFAULT` / `DEFAULT_STREAM` / `default-platform-user` / `default-app-user` / `sys-operator` and implemented full 3-tier SBAC permissions from `docs/platform-guides/user.md` across `deploy/k8s/nats/nats-values.yaml`, `deploy/local/nats-local-values.yaml`, `deploy/k8s/nats-surveyor/nats-surveyor-values.yaml`, `README.md`, and all `docs/` guides (including `docs/notes.md`).
- Streamlined `docs/operations/cluster.md` (removed redundant Naming Convention section, replaced multi-line commented bash blocks with single-command blocks under clean sub-headings, added explicit Pre-Check expectations, and scoped `Create`/validation to NATS, NACK, and Surveyor without sample streams/consumers) and updated `docs/operations/server.md` section link.
- Refined `docs/operations/overview.md` (single internal artifact repo note, cluster infrastructure-only prerequisites, bottom `SOP | Operations` table) and moved namespace/Secret creation and `Cluster Validation & CLI Context Setup` into `docs/operations/cluster.md` (with `docs/operations/server.md` linking accordingly).
- Reformatted `docs/resources.md` for formal Confluence/SRE handoff: placed Section 1 (single formal CSP Resource Requirements & Recommendations table for AWS EKS and GCP GKE) first, followed by Section 2 (Capacity Estimation & Sizing Justification with full `infra_calc.html` disk, CPU, RAM, and guardrail math).
- Scaled Managed Kubernetes Dev JetStream storage defaults to **`200Gi` PVC x 3 (`600Gi` cluster)**, `fileStore.maxSize: 140Gi`, and `ECOMMERCE.max_file: << 180GB >>` across `deploy/k8s/nats/nats-values.yaml`, `README.md`, `docs/resources.md`, `docs/guidelines.md`, and `docs/deployment.md`, driven by bumping `payload_avg` to `2,048 B` (`2.0x` -> `4,096 B` peak -> `124.21 GiB` raw / `177.45 GiB` provisioned per node at `72h`).
- Updated Section 1 traffic estimates in `docs/resources.md` to a `40/60` Core NATS (`160/s`) vs JetStream (`240/s`) transactional split with `10` active streams, `50` durable consumers, and `40` connections (`5` pub + `5` sub svcs x `3` pods + `10` admin sockets).

## 2026-12-03

### Added
- Added `deploy/k8s/nats/nats-lb-values.yaml` as a platform-agnostic L4 `LoadBalancer` overlay exposing `TCP:4222` (keeping `8222` internal) with commented cloud annotation slots for AWS NLB, GCP ILB, and Azure internal LB.
- Added `deploy/k8s/nats-surveyor/nats-surveyor-ingress.yaml` as a standalone `networking.k8s.io/v1` `Ingress` exposing `/metrics` on `HTTP:7777` (avoiding the deprecated `networking.k8s.io/v1beta1` Ingress template in `nats/surveyor` chart `0.20.12`).
- Added `deploy/local/nats-local-values.yaml` carrying uncommented KIND overrides (`2Gi` `"standard"` PVC, `1Gi` `maxSize`, `1536MB` `ECOMMERCE.max_file`, `500m`/`512Mi` limits, `400MiB` `GOMEMLIMIT`, and `NodePort` `30222`/`30822`).

### Changed
- Customized the NATS client `ClusterIP` Service name to `nats-svc` (`service.name: "nats-svc"` in `deploy/k8s/nats/nats-values.yaml`) and updated `deploy/k8s/nack/nack-account.yaml`, `deploy/k8s/nats-surveyor/nats-surveyor-values.yaml`, `README.md`, and `docs/deployment.md` to target `nats://nats-svc:4222`, keeping `nats-surveyor` unchanged.
- Made `deploy/k8s/` and `README.md` self-contained for the separate Managed Kubernetes Dev repository by removing `deploy/local/`, KIND/`NodePort`, and `docs/` references from `README.md`, `deploy/k8s/nats/nats-values.yaml`, and `deploy/k8s/nack/03-stream.yaml`.
- Wrapped `accounts.ECOMMERCE.jetstream.max_file` in `<< ... >>` in `deploy/k8s/nats/nats-values.yaml` (`<< 90GB >>`) and `deploy/local/nats-local-values.yaml` (`<< 1536MB >>`) so the `nats/nats` Helm chart emits unquoted size units into `nats.conf`.
- Documented why `ingress.enabled` remains disabled in `deploy/k8s/nats-surveyor/nats-surveyor-values.yaml` (chart `0.20.12` renders deprecated `networking.k8s.io/v1beta1`), directing Kubernetes `1.22+` deployments to `deploy/k8s/nats-surveyor/nats-surveyor-ingress.yaml`.
- Consolidated `docs/guidelines.md` and `docs/limits.md` into a single compact `docs/guidelines.md` covering enterprise NATS standards, dedicated `4 vCPU / 16 GB` + separate `100Gi` PV sizing (`72h` retention, `infra_calc.html` benchmarks, worst-case helper co-location math, proportional rules, Synadia memory-skew insights), operational best practices, and references.
- Finalized `deploy/k8s/nats/nats-values.yaml`, `deploy/k8s/nack/nack-values.yaml`, and `deploy/k8s/nats-surveyor/nats-surveyor-values.yaml` around the 1-NATS-pod-per-node (`1000m`/`3000m` CPU, `4Gi`/`12Gi` RAM, `GOMEMLIMIT: "9600MiB"`, `100Gi` separate PV, `70Gi` `fileStore.maxSize`, `90GB` `ECOMMERCE.max_file`) + affinity-free lightweight helper headroom model (`50m`/`64Mi` -> `200m`/`128Mi`), keeping lightweight laptop defaults in `deploy/local/nats-local-values.yaml`.
- Added container CPU/memory requests and limits across `nats-values.yaml`, `reloader.merge.resources`, `nack-values.yaml`, and `nats-surveyor-values.yaml`.
- Bounded `ECOMMERCE` account JetStream quotas (`max_memory: 0`, `max_file: 90GB`, `max_streams: 10`, `max_consumers: 50`) in `deploy/k8s/nats/nats-values.yaml` and added `maxBytes: 268435456` (`256MiB`, portable across KIND and Managed K8s Dev) to `deploy/k8s/nack/03-stream.yaml`.
- Enabled namespace-scoped NACK RBAC (`namespaced: true`) in `deploy/k8s/nack/nack-values.yaml` (`Role`/`RoleBinding` inside namespace `nats`).
- Defaulted `deploy/k8s/nats/nats-values.yaml` to Managed K8s-friendly `ClusterIP` service and empty `storageClassName` (with EKS `gp3` / GKE `premium-rwo` comments), moving KIND-specific overrides to `deploy/local/nats-local-values.yaml`.

### Documentation
- Split the network section in `docs/deployment.md` into `Network Components` (naming `nats-client-nlb` and `nats-surveyor-alb`) and `Network Policies & Traffic Matrix` showing explicit `NLB/ALB -> ClusterIP Service -> Pods` hops.
- Added the single-namespace `Network & Firewall Matrix` section (external `TCP:4222` / `HTTP:7777` boundaries, blocked `8222`, intra-cluster FYI flows, and unused cross-cluster ports) to `docs/deployment.md`.
- Updated `README.md` and `docs/deployment.md` to document optional external ingress templates `deploy/k8s/nats/nats-lb-values.yaml` (`TCP:4222` L4 LoadBalancer overlay) and `deploy/k8s/nats-surveyor/nats-surveyor-ingress.yaml` (`HTTP:7777` `networking.k8s.io/v1` Ingress), plus Surveyor `ServiceAccount` details in `docs/deployment.md`.
- Consolidated `Versions` and `Container Images Required` in `docs/deployment.md` into a single `Versions` table categorized by `Type` (`Helm Chart`, `Image`, `CLI`), preserving all pinned versions (`2.15.3`, `0.25.0`, `0.36.0`, `0.20.12`, `0.9.13`, `0.5.1`) and removing `kindest/node`.
- Updated `deploy/local/local_setup.md` and `docs/deployment.md` to reflect `nats-local-values.yaml`, namespace-scoped NACK `Role`/`RoleBinding`, bounded quotas, and `docs/limits.md`.

## 2026-12-01

### Added
- Configured `deploy/k8s/nats-surveyor/nats-surveyor-values.yaml` for the 3-node static-auth NATS cluster (`expectedServers: 3`, `accounts`, `accountsDetailed`, `raftz`, `jsz: all`, `jszLeadersOnly`, `$SYS` auth via `nats-auth-secret`/`sys-password`, `jetstream.enabled: false`) while keeping all unused master chart values commented for reference.

### Changed
- Aligned `.gitignore`, Helm values comments, and documentation references with the reorganized `deploy/k8s/nats/` and `deploy/k8s/nack/` paths.

### Documentation
- Reconciled `docs/deployment.md` Kubernetes Object Inventory from Helm template inspection (`temp.md`) into a plain 4-column table with exact NACK RBAC names (`jetstream-controller`, `jetstream-controller-cluster-role`, `jetstream-controller-cluster-role-binding`), `nats-surveyor` ServiceAccount, and removal of nonexistent `nats` ServiceAccount.
- Narrowed `deploy/local/local_setup.md` strictly to KIND cluster setup and deletion, and consolidated all NATS host access (`127.0.0.1` NodePort and monitoring checks) into `README.md`.
- Updated `README.md`, `deploy/local/local_setup.md`, and `docs/deployment.md` to document optional `nats/surveyor` deployment, verification (`:7777/metrics`), architecture, and teardown.

## 2026-11-27

### Changed
- Scoped the repository to dev-ready Kubernetes deployment files using static `nats.conf` Username/Password AuthN and AuthZ without `nsc`.
- Updated `deploy/k8s/nats-values.yaml` to disable Operator/Resolver mode, configure `$SYS` (`platform-admin`) and `ECOMMERCE` (`orders-client`) accounts under `config.merge`, and inject passwords from Kubernetes Secret `nats-auth-secret` via `container.env`.
- Updated `deploy/k8s/nack/nack-values.yaml` to remove `.creds` Secret mounts and use `-crd-connect` mode with `Account` CR credentials.
- Updated `deploy/k8s/samples/01-account.yaml` and `deploy/k8s/samples/02-user-secret.yaml.example` to authenticate with Kubernetes Secret `orders-client-auth` (`spec.user`).
- Updated `.gitignore` to ignore `deploy/k8s/samples/02-user-secret.yaml` and remove `nsc`/JWT entries.
- Reorganized local KIND topology (`deploy/local/kind-config.yaml`) and separated local KIND instructions from standard SRE/Platform Kubernetes deployment docs.

### Removed
- Removed local `nsc`-generated credential artifacts (`deploy/k8s/creds/` and `deploy/k8s/nats-jwt-values.yaml`).
- Reset prior POC changelog history for a clean dev-ready baseline.

### Documentation
- Rewrote `README.md` as the standard SRE/Platform Team Kubernetes deployment runbook (`kubectl port-forward`, StorageClass/Service pre-flight checks, Secrets, Helm, NACK CRDs, verification, teardown).
- Populated `deploy/local/local_setup.md` with KIND cluster creation (`nats-local`), localhost `4222`/`8222` bridging, and KIND teardown instructions.
- Added `docs/notes.md` with EKS (`gp3`) and GKE (`premium-rwo`) StorageClass recommendations.
- Added `docs/guidelines.md` summarizing official NATS and Synadia standard practices, server/JetStream limits, and operational best practices for Platform Teams.
- Updated `docs/deployment.md` architecture diagram, Kubernetes object inventory, and file mapping to match static `nats.conf` Username/Password auth, Secret injection, `-crd-connect` NACK, and `deploy/local/` structure.
