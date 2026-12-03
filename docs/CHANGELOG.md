# Changelog

## 2026-12-03

### Added
- Added `deploy/local/nats-local-values.yaml` carrying uncommented KIND overrides (`2Gi` `"standard"` PVC, `1Gi` `maxSize`, `1536MB` `ECOMMERCE.max_file`, `500m`/`512Mi` limits, `400MiB` `GOMEMLIMIT`, and `NodePort` `30222`/`30822`).
- Added `docs/limits.md` shaped around the `4 vCPU / 16 GB RAM / 100 GB` per-node Dev baseline (`72h` retention, `infra_calc.html` benchmark ratios, proportional scaling rules, starter/KIND comparison, Synadia JetStream memory-skew/dedup review, and NATS/Synadia references).

### Changed
- Finalized `deploy/k8s/nats/nats-values.yaml` to match the Managed K8s Dev baseline (`500m`/`2000m` CPU, `1Gi`/`2Gi` RAM, `GOMEMLIMIT: "1600MiB"`, `100Gi` PVC, `70Gi` `fileStore.maxSize`, `90GB` `ECOMMERCE.max_file`) while keeping lightweight laptop defaults in `deploy/local/nats-local-values.yaml`.
- Added container CPU/memory requests and limits across `nats-values.yaml`, `reloader.merge.resources`, `nack-values.yaml`, and `nats-surveyor-values.yaml`.
- Bounded `ECOMMERCE` account JetStream quotas (`max_memory: 0`, `max_file: 90GB`, `max_streams: 10`, `max_consumers: 50`) in `deploy/k8s/nats/nats-values.yaml` and added `maxBytes: 268435456` (`256MiB`, portable across KIND and Managed K8s Dev) to `deploy/k8s/nack/03-stream.yaml`.
- Enabled namespace-scoped NACK RBAC (`namespaced: true`) in `deploy/k8s/nack/nack-values.yaml` (`Role`/`RoleBinding` inside namespace `nats`).
- Defaulted `deploy/k8s/nats/nats-values.yaml` to Managed K8s-friendly `ClusterIP` service and empty `storageClassName` (with EKS `gp3` / GKE `premium-rwo` comments), moving KIND-specific overrides to `deploy/local/nats-local-values.yaml`.

### Documentation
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
