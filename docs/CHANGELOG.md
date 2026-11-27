# Changelog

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
