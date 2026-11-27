# Changelog

| Date | Area | Change | Reason |
|---|---|---|---|
| 2026-11-24 | docs | Added docs/deployment.md | Compact reference for architecture reviews and discussions |
| 2026-11-24 | docs | Initialized docs/CHANGELOG.md | Log tracking of repository changes |
| 2026-11-24 | docs | Converted responsibility split to matrix (docs/solution.md) | Structured Platform vs App team ownership for architecture reviews |
| 2026-11-24 | docs | Updated terminology in solution.md | Changed Owner -> Owns and Consumer -> Consumes |
| 2026-11-24 | docs | Converted K8s vs VM comparison to table (docs/solution.md) | Compact trade-off matrix for architecture reviews |
| 2026-11-24 | docs | Added Self-Service and Multi-Tenancy rows (docs/solution.md) | Extended K8s vs VM evaluation criteria |
| 2026-11-24 | docs | Added Self-Healing row (docs/solution.md) | Extended K8s vs VM evaluation criteria |
| 2026-11-24 | deploy | Added deploy/k8s/kind-config.yaml & nats-values.yaml | Multi-node KIND and Helm manifests for 3-node JetStream cluster |
| 2026-11-24 | deploy | Fixed nats-values.yaml Helm schema mappings | Corrected service.merge and config.merge for official nats chart |
| 2026-11-24 | deploy | Scoped podAntiAffinity to component: nats | Prevented nats-box from blocking nats-2 scheduling |
| 2026-11-24 | docs | Consolidated deployment runbook into README.md | Removed docs/DEPLOYMENT_GUIDE.md per developer request |
| 2026-11-24 | docs | Added K8s architecture diagram & object inventory (docs/deployment.md) | Documented Helm chart object model and networking routes |
| 2026-11-24 | deploy | Disabled promExporter (deploy/k8s/nats-values.yaml) | Removed metrics sidecar container per developer request |
| 2026-11-24 | docs | Updated deployment architecture diagram (docs/deployment.md) | Removed prom-exporter from diagram and deduplicated table |
| 2026-11-24 | docs | Added Node Lifecycle Management activities (docs/solution.md) | Categorized Scaling, Rolling Upgrade, and Hot Reload activities |
| 2026-11-24 | docs | Added Configuration Hot Reload Matrix (docs/solution.md) | Mapped properties and caveats across Servers, Clients, Raft, Security |
| 2026-11-24 | docs | Split Hot Reload matrix into Yes and No tables (docs/solution.md) | Separated reloadable vs restart-required properties for clarity |
| 2026-11-24 | deploy | Added NACK Helm values and sample CRDs (Account, User, Stream, Consumer) | Declarative GitOps stream management manifests |
| 2026-11-24 | deploy | Mapped NACK sample CRDs to Global Account ($G) | Ensured out-of-the-box compatibility with default NATS cluster auth |
| 2026-11-24 | deploy | Configured multi-account security (SYS and ECOMMERCE) | Enforce isolation between administrative telemetry and application workloads |
| 2026-11-24 | deploy | Added AuthN and scoped AuthZ for orders-client and platform-admin | Enforce credentials and restrict publish/subscribe permissions |
| 2026-11-24 | docs | Added NATS CLI context configuration and verification runbook | Enable seamless switching between sys-admin and orders-app in README.md |
| 2026-11-24 | deploy | Corrected system account name to $SYS in nats-values.yaml | Resolved cluster route connection drops and Unknown account $SYS errors |
| 2026-11-25 | docs | Expanded Teardown & Cleanup into 3 levels in README.md | Added separate cleanup steps for NACK samples, Helm/PVCs, and KIND cluster |
| 2026-11-25 | deploy | Annotated nack-values.yaml with full chart reference and enabled controlLoop | Documented all NACK Helm options and enabled drift reconciliation |
| 2026-11-25 | deploy | Annotated nats-values.yaml with full chart reference structure | Documented available nats/nats Helm options while keeping active demo config minimal |
| 2026-11-25 | docs | Split README.md commands into individual bash blocks | Improved copy-paste usability and updated drift check timing for controlLoop |
| 2026-11-25 | deploy | Appended jetstream-controller CLI flags reference to nack-values.yaml | Documented available additionalArgs flags from v0.25.0 --help output |
| 2026-11-25 | docs | Reordered Responsibility Split Matrix in docs/solution.md | Ordered rows from core NATS architecture and tenancy down to day-2 operations |
| 2026-11-25 | docs | Added Cross-Account Data Sharing and Account Quotas rows to Responsibility Split Matrix | Documented Imports/Exports governance and per-account noisy-neighbor limits in docs/solution.md |
| 2026-11-25 | docs | Added AuthN/AuthZ comparison matrix to docs/notes.md | Contrasted mTLS, Auth Callout, and Decentralized JWT+NKey across operational signals |
| 2026-11-25 | deploy | Migrated NATS and NACK manifests to Decentralized Auth (NKey + JWT) | Enabled FULL resolver in nats-values.yaml, switched NACK and Account CRD to .creds Secret, and kept seeds out of Git |
| 2026-11-25 | docs | Updated README.md with nsc Operator/JWT deployment and revocation runbook | Added clean reset, nsc trust-chain with Scoped Signing Key, --creds CLI contexts, and secret creation steps |
| 2026-11-25 | deploy | Added declarative tenancy YAMLs (deploy/auth/) and scripts/sync-auth.sh | Enabled GitOps YAML reconciliation for Operator, Accounts, Scoped Signing Keys, and Users via nsc |
| 2026-11-25 | deploy | Simplified sync-auth.sh and expanded ecommerce.yaml guardrails | Removed JSON grep check via direct --sk role lookup, added account limits, deny rules, expiry, and nsc validate |
| 2026-11-25 | docs | Removed custom deploy/auth/ and scripts/sync-auth.sh; restored pure nsc steps in README.md | Aligned POC strictly with official NATS tooling and single-command step-by-step documentation |
| 2026-11-25 | deploy | Fixed spec.creds schema in deploy/k8s/samples/01-account.yaml | Moved key to spec.creds.file per NACK v1beta2 Account CRD schema (secret only accepts name) |
| 2026-11-25 | docs | Cleaned up stale docs/logs and ordered NACK apply in README.md | Updated decentral_auth.md, 02-user-secret.yaml.example, deployment.md resolver PVCs, removed logs.txt, and staged CRD apply order |
| 2026-11-25 | deploy | Added complete commented Account CRD spec template to deploy/k8s/samples/01-account.yaml | Documented remaining v1beta2 Account spec fields (nkey, token, user, tls, tlsFirst) from kubectl explain without altering active config |
| 2026-11-25 | deploy | Added complete commented Stream CRD spec template to deploy/k8s/samples/03-stream.yaml | Documented all remaining v1beta2 Stream spec fields from kubectl explain in standard YAML format without altering active config |
| 2026-11-25 | deploy | Added complete commented Consumer CRD spec template to deploy/k8s/samples/04-consumer.yaml | Documented all remaining v1beta2 Consumer spec fields from kubectl explain in standard YAML format without altering active config |
| 2026-11-25 | docs | Updated docs/deployment.md to reflect full NATS Operator Mode + NACK + KIND topology | Added NACK controller, CRDs, orders-client-creds Secret, Operator JWT config override, KIND host port mappings, fixed /data mount path, and listed required images |
| 2026-11-25 | docs | Reordered README.md runbook and consolidated cleanup sections | Removed docs/ references, placed NACK GitOps before CLI validation tests, removed duplicate stream creation, and unified reset/teardown by tool level (kubectl, helm, nats, nsc, kind) |
| 2026-11-25 | docs | Completed section 3 (NSC and NACK mappings) in docs/tenant.md | Mapped single-file tenant.yaml inputs to consumable nsc outputs (JWTs, .creds Secrets) and ordered NACK v1beta2 CRDs |
| 2026-11-25 | docs | Expanded section 3 in docs/tenant.md with concrete commands and YAMLs | Added exact nsc/kubectl commands, Secret manifest, and ordered NACK Account/Stream/Consumer CRDs generated from tenant.yaml |
| 2026-11-25 | docs | Structured section 3.1 NSC in docs/tenant.md into 4 lifecycle phases | Split into Bootstrap, Runtime - Tenant Onboarding, Runtime - Client Onboarding, and Runtime - Change Request |
| 2026-11-25 | docs | Added section 2 (Validate and Parse) to docs/tenant.md | Documented 2.1 Policy Engine, 2.2 NSC Track, and 2.3 NACK Track with required tools, NATS connectivity, and exact permissions |
| 2026-11-25 | docs | Added section 4 (Known Failure Modes & Guardrails) to docs/tenant.md | Added compact 2-column table covering concurrency, idempotency, key overlap, NACK immutability, quota math, deletion protection, and secret rotation |
| 2026-11-25 | docs | Added Git-sync prune and delete-ordering guardrails to docs/tenant.md | Added diff checks (2.1), role/user/account prune + delete RBAC (2.2), GitOps prune + 1-to-1 naming (2.3), and reverse delete order rows (Section 4) |
| 2026-11-26 | docs | Added high-level Mermaid pipeline diagram to docs/tenant.md | Visualized 1. Input -> 2.1 Gate -> 2.2 NSC / 2.3 NACK tracks -> 3. Live Systems including create/update vs tenant delete ordering |
| 2026-11-26 | docs | Clarified conditional Human-in-Loop approval and removed numeric labels from pipeline diagram in docs/tenant.md | Added explicit App Review vs Platform Human-in-Loop routing, replaced numeric references with descriptive stage names, and added a compact reading guide |
| 2026-11-26 | docs | Made Platform Team Human-in-Loop review mandatory for all PRs in docs/tenant.md | Unified PR review gate via CODEOWNERS to align pipeline diagram and Policy Engine table with docs/solution.md Responsibility Matrix |
| 2026-11-26 | docs | Updated docs/tenant.md pipeline diagram to route Day-2 Change Requests independently | Added git diff Router splitting New Tenant, Auth/Quota CR (NSC-only), JetStream CR (NACK-only), and Tenant Delete while keeping single tenant.yaml |
| 2026-11-26 | docs | Closed cross-section logical gaps and sample inconsistencies in docs/tenant.md | Enforced metadata immutability, full cross-validation, --rm ACL diffing, rollout-before-revoke user rotation, tenant labels, maxBytes, and preventDelete across Sections 1-4 |
| 2026-11-26 | docs | Consolidated Section 4 into 8 core edge cases in docs/tenant.md | Grouped overlapping failure modes (deletions/renames/pruning, rotations, cross-section mismatches, immutability, concurrency, drift) cleanly in one 2-column table |
| 2026-11-26 | docs | Split declarative inputs into platform.yaml and tenant.yaml in docs/tenant.md | Moved Bootstrap, NACK defaults, URLs, and policyGuardrails into platform.yaml, kept tenant.yaml minimal for App Teams, added Platform Pipeline, and updated NSC/NACK tracks + outputs |
| 2026-11-26 | docs | Isolated 2.2 Tenant Pipeline diagram strictly to tenant.yaml in docs/tenant.md | Removed platform.yaml wiring from the Tenant Pipeline diagram and routed policy/template publishing through 2.1 Platform Pipeline |
| 2026-11-26 | docs | Split 2.2 Tenant Pipeline into 3 clear flows in docs/tenant.md | Replaced combined graph with dedicated linear Mermaid flows for New Tenant, Auth & Account Change, and JetStream Change plus offboarding note |
| 2026-11-26 | docs | Consolidated Section 2.3 into a unified Stage Breakdown matrix in docs/tenant.md | Merged the 3 verbose 2-column stage tables into one compact 4-column comparison table without dropping tools, permissions, or guardrails |
| 2026-11-26 | docs | Tightened Section 2.3 Tools column to single best-fit recommendations in docs/tenant.md | Replaced multi-option lists with one minimal tool per responsibility (Go CLI, nsc, Vault, kubectl, Helm, Argo CD, NACK) |
| 2026-11-26 | docs | Renamed Policy Engine stage to Validation & Governance in docs/tenant.md | Broadened stage naming across pipeline diagrams and Stage Breakdown to reflect schema, quota math, diff policy, and CODEOWNERS review |
| 2026-11-26 | docs | Renamed NSC Track and NACK Track to Tenancy & Auth and JetStream Provisioning in docs/tenant.md | Aligned all three stage names with functional responsibilities across Sections 2, 3, and 4 |
| 2026-11-26 | docs | Completed compact Pipeline list in docs/solution.md | Expanded PR, Pre-Merge Validation & Governance, Post-Merge Provisioning (Tenancy & Auth + JetStream), and diff-based routing/runtime verification |
| 2026-11-26 | docs | Formatted Pipeline section in docs/solution.md as a 2-column step table | Split each logical pipeline step (PR, Schema, Policy, Review, Routing, Tenancy & Auth, JetStream, Runtime) into its own row |
| 2026-11-26 | docs | Granularized Pipeline table in docs/solution.md to 1 tool/operation per row | Split Tenancy & Auth and JetStream Provisioning into 13 atomic single-tool rows (GitHub, Go CLI, CODEOWNERS, CI, Vault, nsc, kubectl, Helm, Argo CD, NACK, Reloader) |
| 2026-11-26 | docs | Expanded Pipeline table in docs/solution.md to 4 columns | Added Capability Needed and Recommended Tool columns for each of the 13 atomic pipeline steps |
| 2026-11-26 | docs | Added NATS Connection column and replaced Go CLI with modular OSS tools in docs/solution.md and docs/tenant.md | Replaced custom Go CLI with cue, OPA (conftest), and Terraform (natsjwt/nsc provider) and added explicit Yes/No NATS connection column to docs/solution.md |
| 2026-11-26 | docs | Polished Section 2.3 Pipeline Actions table in docs/tenant.md for presentation | Removed numeric step prefixes, step cross-reference ranges, and inline code backticks after user moved the table from docs/solution.md |
| 2026-11-26 | docs | Replaced CUE with Bash + yq in docs/tenant.md | Switched Schema & Units Check tool in Section 2.3 to pre-installed Bash + yq |
| 2026-11-26 | docs | Dropped Terraform from docs/tenant.md Section 2.3 | Replaced Terraform (natsjwt/nsc) with official nsc CLI + Bash + yq/jq for auth state diffing, signing, and live pushes |
| 2026-11-26 | docs | Added Stage (CI / CD) column to Section 2.3 in docs/tenant.md | Classified every pipeline action cleanly across Pre-Merge CI, Post-Merge CD, and Runtime |
| 2026-11-26 | docs | Added compact Horizontal Scaling of NATS Cluster notes for GKE, EKS, and OCP in docs/solution.md | Scoped Scaling Up/Down strictly to NATS brokers (multi-AZ Node Autoscaler headroom, Helm replicas, PDB/LDM/zonal storage guardrails, evacuate + peer-remove + PVC cleanup) |
