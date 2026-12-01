# Changelog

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
