# NATS + NACK Deployment Architecture

1. Helm Charts (`nats/nats`, `nats/nack`): https://github.com/nats-io/k8s and https://github.com/nats-io/nack
2. Step-by-step setup and verification commands: [README.md](../README.md)

---

## End-to-End Architecture

```mermaid
flowchart TD
    subgraph Host["Host Machine (Mac) + KIND Port Mappings"]
        NscCLI["nsc CLI (LOCAL_POC keystore + push/revocations)"]
        NatsCLI["nats CLI (sys-admin + orders-app .creds contexts)"]
        KindCP["KIND control-plane (127.0.0.1:4222 -> 30222, :8222 -> 30822)"]
    end

    subgraph K8s_Config["Configuration, Auth & CRDs"]
        NatsCM["ConfigMap: nats-config (nats-values.yaml + nats-jwt-values.yaml)"]
        CredsSec["Secret: orders-client-creds (orders-client.creds)"]
        CRDs["NACK CRDs: Account (ecommerce-account) -> Stream (orders-stream) -> Consumer (order-processor)"]
    end

    subgraph NACK_Layer["GitOps Controller (nats/nack)"]
        NackDep["Deployment: nack (jetstream-controller:0.25.0, --control-loop, --sync-interval=15s)"]
    end

    subgraph K8s_Services["Kubernetes Services"]
        ClientSvc["Service: nats (NodePort :4222 -> 30222, :8222 -> 30822)"]
        HeadlessSvc["Service: nats-headless (ClusterIP: None, :6222)"]
    end

    subgraph StatefulSet["StatefulSet: nats (Replicas: 3, 1 pod per KIND worker via podAntiAffinity)"]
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

    subgraph Storage["Persistent Storage (6 PVCs, StorageClass: standard)"]
        PVC0["nats-js-nats-0 (2Gi, /data)"]
        PVC1["nats-js-nats-1 (2Gi, /data)"]
        PVC2["nats-js-nats-2 (2Gi, /data)"]
        RVC0["nats-resolver-nats-0 (1Gi, /data/resolver)"]
        RVC1["nats-resolver-nats-1 (1Gi, /data/resolver)"]
        RVC2["nats-resolver-nats-2 (1Gi, /data/resolver)"]
    end

    NscCLI -->|"$SYS.REQ.CLAIMS.UPDATE via :4222"| KindCP
    NatsCLI -->|"TCP :4222 / HTTP :8222"| KindCP
    KindCP -->|"NodePort :30222 / :30822"| ClientSvc

    CRDs -->|"Watches v1beta2 CRDs"| NackDep
    CredsSec -->|"Mounted .creds"| NackDep
    NackDep -->|"nats://nats:4222 ($JS.API.>)"| ClientSvc

    ClientSvc --> C0
    ClientSvc --> C1
    ClientSvc --> C2

    NatsCM -.->|"Mounted /etc/nats-config/nats.conf"| Pod0
    NatsCM -.->|"Mounted /etc/nats-config/nats.conf"| Pod1
    NatsCM -.->|"Mounted /etc/nats-config/nats.conf"| Pod2

    C0 <-->|"Route Mesh + R3 Raft + Resolver Sync (:6222 via nats-headless)"| C1
    C1 <-->|"Route Mesh + R3 Raft + Resolver Sync (:6222 via nats-headless)"| C2
    C2 <-->|"Route Mesh + R3 Raft + Resolver Sync (:6222 via nats-headless)"| C0

    C0 --- PVC0
    C1 --- PVC1
    C2 --- PVC2
    C0 --- RVC0
    C1 --- RVC1
    C2 --- RVC2
```

---

## Kubernetes Object Inventory

| Component | Kubernetes Object | Resource Name | Purpose | Networking / Mount / Key Settings |
|---|---|---|---|---|
| NATS Cluster | StatefulSet | `nats` | Runs 3 NATS broker pods (`nats` + `reloader`; `promExporter` & `natsBox` disabled) | 1 pod per worker via `podAntiAffinity`; LDM `10s` + `30s`, `terminationGracePeriodSeconds: 60` |
| NATS Cluster | Service (Client) | `nats` | Client & monitor entrypoint (`NodePort`) | TCP `4222 -> 30222` (Client), HTTP `8222 -> 30822` (Monitor) |
| NATS Cluster | Service (Headless) | `nats-headless` | Internal pod DNS & peer discovery (`ClusterIP: None`) | TCP `6222` (Cluster Routes, JetStream Raft, Resolver gossip) |
| NATS Cluster | PersistentVolumeClaim | `nats-js-nats-[0..2]` | Durable JetStream FileStore WAL & R3 replicas | `2Gi` (`standard`), mounted at `/data`, `maxSize: 1Gi` |
| NATS Cluster | PersistentVolumeClaim | `nats-resolver-nats-[0..2]` | Durable `FULL` Account Resolver JWT store | `1Gi` (`standard`), mounted at `/data/resolver`, `interval: 2m`, `allow_delete: true` |
| NATS Cluster | ConfigMap | `nats-config` | Generated `nats.conf` merging base + Operator JWT values | Mounted at `/etc/nats-config/nats.conf` (`operator`, `system_account`, `resolver_preload`) |
| NATS Cluster | ServiceAccount / PDB | `nats` | Reloader RBAC identity + eviction quorum protection | PDB enabled by chart default; RBAC reads `nats-config` |
| NACK Controller | Deployment | `nack` | Reconciles JetStream CRDs into NATS via `$JS.API.>` | `1` replica; `--control-loop`, `--sync-interval=15s`, connects to `nats://nats:4222` |
| NACK Auth | Secret | `orders-client-creds` | Holds `orders-client.creds` (`ECOMMERCE` User JWT + `SU` seed) | Created manually from gitignored `deploy/k8s/creds/orders-client.creds` |
| NACK RBAC | ServiceAccount / ClusterRole | `nack` | Grants watch/status access to Secrets and `jetstream.nats.io` CRDs | Includes `accounts`, `streams`, `consumers`, `keyvalues`, `objectstores` |
| NACK CRDs | Account / Stream / Consumer | `ecommerce-account`, `orders-stream`, `order-processor` | Declarative GitOps definitions (`jetstream.nats.io/v1beta2`) | Applied in order (`Account -> Stream [Ready] -> Consumer`) |

---

## Repository File Mapping

| File | Tracked in Git | Role |
|---|---|---|
| [deploy/k8s/kind-config.yaml](../deploy/k8s/kind-config.yaml) | Yes | 4-node KIND topology (`1` control-plane + `3` workers) and host port mappings (`4222`, `8222`) |
| [deploy/k8s/nats-values.yaml](../deploy/k8s/nats-values.yaml) | Yes | Base `nats/nats` Helm values (cluster mesh, R3 JetStream, `FULL` resolver, LDM, anti-affinity) |
| `deploy/k8s/nats-jwt-values.yaml` | No (gitignored) | Public `nsc` bootstrap override (`operator` JWT, `system_account`, `resolver_preload` for `SYS`) |
| `deploy/k8s/creds/*.creds` | No (gitignored) | Exported per-user `.creds` (`platform-admin.creds`, `orders-client.creds`) containing User JWT + `SU` seed |
| [deploy/k8s/nack/nack-values.yaml](../deploy/k8s/nack/nack-values.yaml) | Yes | `nats/nack` Helm values (`controlLoop`, `--sync-interval=15s`, `orders-client-creds` binding) |
| [deploy/k8s/samples/01-account.yaml](../deploy/k8s/samples/01-account.yaml) | Yes | `Account` CRD binding `ECOMMERCE` to `orders-client-creds` |
| [deploy/k8s/samples/02-user-secret.yaml.example](../deploy/k8s/samples/02-user-secret.yaml.example) | Yes | Reference `Secret` blueprint showing expected `orders-client-creds` structure |
| [deploy/k8s/samples/03-stream.yaml](../deploy/k8s/samples/03-stream.yaml) | Yes | `Stream` CRD (`ORDERS`, `orders.*`, `replicas: 3`, `file`) |
| [deploy/k8s/samples/04-consumer.yaml](../deploy/k8s/samples/04-consumer.yaml) | Yes | `Consumer` CRD (`order-processor`, `explicit`, `orders.created`) |

---

## Container Images Required

| Component | Image | Notes |
|---|---|---|
| NATS Server | `nats:2.15.3-alpine` | Primary broker container in `nats-[0..2]` |
| Config Reloader | `natsio/nats-server-config-reloader:0.25.0` | Sidecar container in `nats-[0..2]` |
| NACK Controller | `natsio/jetstream-controller:0.25.0` | Controller container in `deploy/nack` |
| KIND Nodes (Host setup) | `kindest/node` | Pulled automatically by `kind create cluster` |
