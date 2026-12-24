# NATS Kubernetes Deployment

Standard Helm values and Kubernetes manifests for running a 3-node **NATS JetStream** cluster on Managed Kubernetes (EKS, GKE, AKS, OpenShift) with static `nats.conf` **3-tier Role-Based AuthN/AuthZ** (`sys-user`, `Platform User`, `Application User`), Kubernetes Secret password injection, and declarative JetStream management via **NACK** (`Account`, `Stream`, `Consumer` CRDs).

- Target audience: **SRE and Platform Teams** managing deployment manifests and baseline tenant defaults.
- Operational procedures (installation, upgrades, node scaling, server maintenance, monitoring alerts, and user onboarding) are maintained in the dedicated SRE operations and platform guides.
- Application Teams should start with [Developer Communication](docs/app-guides/developer-communication.md) for connection prerequisites, Dev smoke tests, onboarding and developer guide navigation.

---

## Repository Structure

```text
.
|-- README.md
`-- deploy/
    `-- k8s/
        |-- charts/                               # Vendored offline Helm chart archives
        |   |-- nats-2.15.3.tgz                   # Official nats/nats chart (2.15.3)
        |   |-- nack-0.36.0.tgz                   # Official nats/nack chart (0.36.0)
        |   `-- surveyor-0.20.12.tgz              # Official nats/surveyor chart (0.20.12)
        |-- manifests/                            # Platform-agnostic standalone K8s manifests
        |   |-- nats-surveyor-ingress.yaml        # Optional L7 v1 Ingress (HTTP 7777 /metrics)
        |   `-- nats-util-pod.yaml                # Optional on-demand in-cluster verification Pod
        |-- nats/
        |   `-- dev-values/
        |       |-- nats-values.yaml              # 3-node NATS JetStream + static nats.conf accounts
        |       `-- nats-lb-values.yaml           # Optional L4 LoadBalancer overlay (TCP 4222)
        |-- nack/
        |   |-- dev-values/
        |   |   `-- nack-values.yaml              # NACK controller (--control-loop, --sync-interval=15s)
        |   `-- defaults/                         # Default reference & initial smoke-test resources
        |       |-- 01-default.account.yaml       # Default Account CRD (default-account / DEFAULT -> default-platform-auth)
        |       |-- 02-auth-secrets.yaml.example  # Example Secret manifests (3-tier auth secrets)
        |       |-- 03-default-events.stream.yaml # DEFAULT_STREAM JetStream stream (replicas: 3)
        |       `-- 04-default-worker.consumer.yaml # default-consumer durable pull consumer
        `-- nats-surveyor/
            `-- dev-values/
                `-- nats-surveyor-values.yaml     # NATS Surveyor Prometheus exporter ($SYS metrics)
    `-- util/
        `-- Dockerfile                            # nats-box utility image with baked scripts/
```

> **Self-Contained Chart Note**: All three upstream Helm charts are vendored as immutable `.tgz` archives under `deploy/k8s/charts/` (no external Helm repo access required). Keep all environment customizations inside `dev-values/`.

---

## Components & Pinned Versions

| Component | Helm Chart | Chart Version | Pinned Image / Tool | Role |
| --- | --- | --- | --- | --- |
| NATS Cluster | `nats/nats` | `2.15.3` | `nats:2.15.3-alpine` | 3-node StatefulSet (`nats-[0..2]`) with JetStream (`R=3`) |
| Config Reloader | `nats/nats` (sidecar) | `2.15.3` | `natsio/nats-server-config-reloader:0.25.0` | Live config reload (`SIGHUP`) inside each `nats-*` pod |
| NACK Controller | `nats/nack` | `0.36.0` | `natsio/jetstream-controller:0.25.0` | Namespace-scoped controller reconciling `Account`/`Stream`/`Consumer` CRDs |
| NATS Surveyor | `nats/surveyor` | `0.20.12` | `natsio/nats-surveyor:0.9.13` | Prometheus `/metrics` exporter polling `$SYS` on `HTTP:7777` |
| NATS CLI | -- | -- | `nats` `0.5.1` | Operator CLI (`nats-<username>-ctx` context convention) |

---

## Baseline Cluster & Sizing Overview

- **Compute**: Minimum **3 worker nodes** (`2 vCPU`, `8 GB RAM` per node). `podAntiAffinity` in [deploy/k8s/nats/dev-values/nats-values.yaml](deploy/k8s/nats/dev-values/nats-values.yaml) enforces `1` NATS broker pod per node (`500m`/`1Gi` request, `1500m`/`4Gi` limit, `GOMEMLIMIT: "3200MiB"`), reserving `~500m` CPU and `~4 GB` for OS, `kubelet`, `reloader`, and Linux Page Cache (helpers can co-locate on untainted broker nodes; verify placement and capacity).
- **Managed Environment Readiness**: Complete the [Deployment Acceptance](docs/deployment.md#managed-environment-acceptance) checks for three distinct AZs, placement, CSI/PVC capacity, private network rules and internal LB/Ingress before granting access.
- **Storage**: `300Gi` PersistentVolumeClaim per NATS pod (`900Gi` total) with `fileStore.maxSize: 210Gi` per node and `DEFAULT` account `max_file: << 180GB >>` (`60GB` per node at `R=3`). `storageClassName` is empty (`""`) by default to inherit the cluster default StorageClass (override for `"gp3"` on EKS or `"premium-rwo"` on GKE in approved environment values). The current account allocation ceiling is 178Gi per broker. A full 300 msgs/s / 72h workload needs larger storage; see [Capacity Estimation](docs/resources.md#13-storage-admission-budget).
- **Client & Metrics Exposure**:
  - `nats-svc` defaults to `ClusterIP:4222` with `config.cluster.noAdvertise: true` so clients never attempt unreachable internal pod IPs (layer [deploy/k8s/nats/dev-values/nats-lb-values.yaml](deploy/k8s/nats/dev-values/nats-lb-values.yaml) with cloud internal LB annotations for L4 `TCP:4222` passthrough).
  - HTTP monitoring (`TCP:8222`) stays internal to the cluster.
  - `nats-surveyor` exposes `/metrics` on `ClusterIP:7777` (layer [deploy/k8s/manifests/nats-surveyor-ingress.yaml](deploy/k8s/manifests/nats-surveyor-ingress.yaml) for `networking.k8s.io/v1` Ingress exposure).

---

## AuthN/AuthZ & Default Resource Model

Passwords are kept out of Helm values and injected from Kubernetes Secrets (`nats-auth-secret` for NATS + Surveyor; `default-platform-auth` for NACK `Account` reconciliation; `default-app-auth` for workloads -- see [deploy/k8s/nack/defaults/02-auth-secrets.yaml.example](deploy/k8s/nack/defaults/02-auth-secrets.yaml.example)).

- **`$SYS` Account (`sys-user`)**: Cluster diagnostics, Raft/JetStream meta operations (`$JS.API.META.>`, `$JS.API.SERVER.>`), and NATS Surveyor `$SYS` polling.
- **`DEFAULT` Account**: Bounded tenant quota (`max_streams: 10`, `max_consumers: 50` per-stream ceiling; aggregate Consumer commitments are reviewed manually) shared by two roles:
  - `default-platform-user`: Tenant JetStream control plane (`$JS.API.STREAM.>`, `$JS.API.CONSUMER.>`, `$JS.API.ACCOUNT.>`, `$JS.API.INFO`), explicitly denying `$JS.API.ACCOUNT.PURGE`, `$JS.API.STREAM.MSG.DELETE.>`, `$JS.API.META.>`, `$JS.API.SERVER.>`, and `$SYS.>`. Used by NACK via [deploy/k8s/nack/defaults/01-default.account.yaml](deploy/k8s/nack/defaults/01-default.account.yaml).
  - `default-app-user`: Disposable baseline identity scoped to `default.>`, `DEFAULT_STREAM`, and durable pull worker `default-consumer`, with `_INBOX.>` request/reply permissions and the approved whole-Stream message-get smoke test. Tenant user profiles require approved capability and inbox scope ([User Standards](docs/platform-guides/user.md)).
- **Default Reference CRDs**: [deploy/k8s/nack/defaults/03-default-events.stream.yaml](deploy/k8s/nack/defaults/03-default-events.stream.yaml) (`DEFAULT_STREAM`, `replicas: 3`, `default.*`) and [deploy/k8s/nack/defaults/04-default-worker.consumer.yaml](deploy/k8s/nack/defaults/04-default-worker.consumer.yaml) (`default-consumer`, `default.events`) serve as both initial smoke-test resources and templates for onboarding new tenants (`deploy/k8s/nack/tenants/<account>/`).


## SRE Handoff

Follow the [Installation Guide](docs/installation.md) and its [acceptance checklist](docs/installation.md#day-0-acceptance-checklist), then the [Operations Guides](docs/operations/overview.md) and [Platform Guides](docs/platform-guides/overview.md). The platform and application verification scripts require `NATS_VERIFY_DISPOSABLE=1` on an approved fresh/isolated test environment with disposable DEFAULT resources. Rebuild and publish the utility image from `deploy/util/Dockerfile` with an immutable updated tag (example `0.5.1-r1`) or digest before using the scripts. The application script requires `jq` to verify PubAck, duplicate sequence and actual ACK progress.

For hosts without the NATS CLI, the [TCP developer readiness script](scripts/verify-tcp-access.sh) runs nine checks using shell and netcat. See [TCP sanity usage](docs/installation.md#basic-tcp-sanity-without-the-nats-cli).
