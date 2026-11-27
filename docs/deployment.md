# NATS + NACK Deployment Architecture

1. Helm Charts (`nats/nats`, `nats/nack`): https://github.com/nats-io/k8s and https://github.com/nats-io/nack
2. Standard Kubernetes deployment runbook (SRE & Platform Teams): [README.md](../README.md)
3. Local KIND cluster bridging guide: [deploy/local/local_setup.md](../deploy/local/local_setup.md)
4. Cloud StorageClass recommendations: [docs/notes.md](notes.md)

---

## End-to-End Architecture

```mermaid
flowchart TD
    subgraph Client_Access["Operator / Client Entry (Kubernetes Service or Local KIND)"]
        NatsCLI["nats CLI (nats-admin + nats-orders user/password contexts)"]
        Entry["port-forward / Cluster Service (or KIND 127.0.0.1:4222 -> 30222, :8222 -> 30822)"]
    end

    subgraph K8s_Config["Configuration, Auth Secrets & CRDs"]
        NatsCM["ConfigMap: nats-config (static nats.conf: $SYS + ECOMMERCE accounts)"]
        ServerAuthSec["Secret: nats-auth-secret (sys-password, orders-password)"]
        ClientAuthSec["Secret: orders-client-auth (user, password)"]
        CRDs["NACK CRDs: Account (ecommerce-account) -> Stream (orders-stream) -> Consumer (order-processor)"]
    end

    subgraph NACK_Layer["GitOps Controller (nats/nack)"]
        NackDep["Deployment: nack (jetstream-controller:0.25.0, -crd-connect, --control-loop, --sync-interval=15s)"]
    end

    subgraph K8s_Services["Kubernetes Services"]
        ClientSvc["Service: nats (NodePort :4222 -> 30222, :8222 -> 30822; ClusterIP/LB in cloud)"]
        HeadlessSvc["Service: nats-headless (ClusterIP: None, :6222)"]
    end

    subgraph StatefulSet["StatefulSet: nats (Replicas: 3, max 1 pod per node via podAntiAffinity)"]
        subgraph Pod0["Pod: nats-0 (Worker Node 1)"]
            C0["nats:2.15.3-alpine (:4222, :6222, :8222)"]
            R0["Sidecar: reloader:0.25.0"]
        end
        subgraph Pod1["Pod: nats-1 (Worker Node 2)"]
            C1["nats:2.15.3-alpine (:4222, :6222, :8222)"]
            R1["Sidecar: reloader:0.25.0"]
        end
        subgraph Pod2["Pod: nats-2 (Worker Node 3)"]
            C2["nats:2.15.3-alpine (:4222, :6222, :8222)"]
            R2["Sidecar: reloader:0.25.0"]
        end
    end

    subgraph Storage["Persistent Storage (3 PVCs, StorageClass: standard or cloud RWO)"]
        PVC0["nats-js-nats-0 (2Gi, /data)"]
        PVC1["nats-js-nats-1 (2Gi, /data)"]
        PVC2["nats-js-nats-2 (2Gi, /data)"]
    end

    NatsCLI -->|"TCP :4222 / HTTP :8222"| Entry
    Entry -->|"Client & Monitor traffic"| ClientSvc

    CRDs -->|"Watches v1beta2 CRDs"| NackDep
    ClientAuthSec -->|"Reads user/password via Account CR"| NackDep
    NackDep -->|"nats://nats:4222 ($JS.API.>)"| ClientSvc

    ClientSvc --> C0
    ClientSvc --> C1
    ClientSvc --> C2

    ServerAuthSec -.->|"container.env ($NATS_SYS_PASSWORD, $NATS_ORDERS_PASSWORD)"| Pod0
    ServerAuthSec -.->|"container.env ($NATS_SYS_PASSWORD, $NATS_ORDERS_PASSWORD)"| Pod1
    ServerAuthSec -.->|"container.env ($NATS_SYS_PASSWORD, $NATS_ORDERS_PASSWORD)"| Pod2

    NatsCM -.->|"Mounted /etc/nats-config/nats.conf"| Pod0
    NatsCM -.->|"Mounted /etc/nats-config/nats.conf"| Pod1
    NatsCM -.->|"Mounted /etc/nats-config/nats.conf"| Pod2

    C0 <-->|"Route Mesh + R3 Raft (:6222 via nats-headless)"| C1
    C1 <-->|"Route Mesh + R3 Raft (:6222 via nats-headless)"| C2
    C2 <-->|"Route Mesh + R3 Raft (:6222 via nats-headless)"| C0

    C0 --- PVC0
    C1 --- PVC1
    C2 --- PVC2
```

---

## Kubernetes Object Inventory

| Component | Kubernetes Object | Resource Name | Purpose | Networking / Mount / Key Settings |
|---|---|---|---|---|
| NATS Cluster | StatefulSet | `nats` | Runs 3 NATS broker pods (`nats` + `reloader`; `promExporter` & `natsBox` disabled) | Max 1 pod per worker via `podAntiAffinity`; LDM `10s` + `30s`, `terminationGracePeriodSeconds: 60` |
| NATS Cluster | Service (Client) | `nats` | Client & monitor entrypoint (`NodePort` by default for KIND; `ClusterIP`/LB in cloud) | TCP `4222 -> 30222` (Client), HTTP `8222 -> 30822` (Monitor) |
| NATS Cluster | Service (Headless) | `nats-headless` | Internal pod DNS & peer discovery (`ClusterIP: None`) | TCP `6222` (Cluster Routes, JetStream R3 Raft replication) |
| NATS Cluster | PersistentVolumeClaim | `nats-js-nats-[0..2]` | Durable JetStream FileStore WAL & R3 replicas | `2Gi` (`standard` default; `gp3`/`premium-rwo` in cloud), mounted at `/data`, `maxSize: 1Gi` |
| NATS Cluster | ConfigMap | `nats-config` | Generated static `nats.conf` | Mounted at `/etc/nats-config/nats.conf` (`system_account: $SYS`, `accounts.ECOMMERCE`, `$NATS_*_PASSWORD` env vars) |
| NATS Auth | Secret | `nats-auth-secret` | Stores server account passwords (`sys-password`, `orders-password`) | Injected into `nats` containers via `container.env` (`secretKeyRef`) |
| NATS Cluster | ServiceAccount / PDB | `nats` | Reloader RBAC identity + eviction quorum protection | PDB enabled by chart default; RBAC reads `nats-config` |
| NACK Controller | Deployment | `nack` | Reconciles JetStream CRDs into NATS via `$JS.API.>` | `1` replica; `-crd-connect`, `--control-loop`, `--sync-interval=15s` |
| NACK Auth | Secret | `orders-client-auth` | Stores `ECOMMERCE` username/password (`user`, `password`) | Referenced by `Account` CRD `spec.user.secret.name` |
| NACK RBAC | ServiceAccount / ClusterRole | `nack` | Grants watch/status access to Secrets and `jetstream.nats.io` CRDs | Includes `accounts`, `streams`, `consumers`, `keyvalues`, `objectstores` |
| NACK CRDs | Account / Stream / Consumer | `ecommerce-account`, `orders-stream`, `order-processor` | Declarative GitOps definitions (`jetstream.nats.io/v1beta2`) | Applied in order (`Account [Ready] -> Stream -> Consumer`) |

---

## Repository File Mapping

| File | Tracked in Git | Role |
|---|---|---|
| [README.md](../README.md) | Yes | Standard Kubernetes deployment runbook for SRE & Platform Teams |
| [deploy/local/kind-config.yaml](../deploy/local/kind-config.yaml) | Yes | 4-node KIND cluster topology (`nats-local`, `1` control-plane + `3` workers, ports `4222`/`8222`) |
| [deploy/local/local_setup.md](../deploy/local/local_setup.md) | Yes | Local KIND bridging instructions (cluster setup, `127.0.0.1` CLI access, teardown) |
| [deploy/k8s/nats-values.yaml](../deploy/k8s/nats-values.yaml) | Yes | Base `nats/nats` Helm values (cluster mesh, R3 JetStream, static `nats.conf` accounts, `container.env`, LDM, anti-affinity) |
| [deploy/k8s/nack/nack-values.yaml](../deploy/k8s/nack/nack-values.yaml) | Yes | `nats/nack` Helm values (`-crd-connect`, `controlLoop`, `--sync-interval=15s`) |
| [deploy/k8s/samples/01-account.yaml](../deploy/k8s/samples/01-account.yaml) | Yes | `Account` CRD binding `ECOMMERCE` (`nats://nats:4222`) to `orders-client-auth` Secret (`spec.user`) |
| [deploy/k8s/samples/02-user-secret.yaml.example](../deploy/k8s/samples/02-user-secret.yaml.example) | Yes | Reference `Secret` blueprint for `nats-auth-secret` and `orders-client-auth` |
| `deploy/k8s/samples/02-user-secret.yaml` | No (gitignored) | Optional local copy of Secret manifests created from `.example` |
| [deploy/k8s/samples/03-stream.yaml](../deploy/k8s/samples/03-stream.yaml) | Yes | `Stream` CRD (`ORDERS`, `orders.*`, `replicas: 3`, `file`) |
| [deploy/k8s/samples/04-consumer.yaml](../deploy/k8s/samples/04-consumer.yaml) | Yes | `Consumer` CRD (`order-processor`, `explicit`, `orders.created`) |
| [docs/notes.md](notes.md) | Yes | Cloud StorageClass recommendations for EKS (`gp3`) and GKE (`premium-rwo`) |

---

## Container Images Required

| Component | Image | Notes |
|---|---|---|
| NATS Server | `nats:2.15.3-alpine` | Primary broker container in `nats-[0..2]` |
| Config Reloader | `natsio/nats-server-config-reloader:0.25.0` | Sidecar container in `nats-[0..2]` |
| NACK Controller | `natsio/jetstream-controller:0.25.0` | Controller container in `deploy/nack` |
| KIND Nodes (Local setup) | `kindest/node` | Pulled automatically by `kind create cluster` |
