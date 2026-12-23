# Changelog

## 2026-12-23
### Changed
- Added CPU and memory requests and limits to both payment demo containers.
- Switched deployment instructions to Podman, consolidated commands into deployment artifacts, and simplified stateless pods with direct environment configuration.

### Removed
- Removed the local NATS deployment and provisioning instructions in favor of an existing NATS environment.

## 2026-12-22
### Added
- Added locally built payment application runtime images and Kubernetes deployments using the existing NATS application Secret.
- Added local NATS configuration with DEV account quotas and permissions, environment-based user credentials, and CLI provisioning instructions.

### Changed
- Switched the payment demo runtime image to Alpine Go with curl for in-pod testing.
- Reworked the application demo into payment submission and processing with Core NATS and JetStream pull consumption with explicit acknowledgements.
- Aligned payment demo credentials with the DEFAULT application user and moved resource names to entry-point constants.

### Removed
- Removed unused NATS diagnostics, countdown simulation, logger mode, and redundant client name configuration.
