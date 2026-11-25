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
