# NATS + NACK Deployment Architecture

1. Helm Charts (`nats/nats`, `nats/surveyor`, `nats/nack`): https://github.com/nats-io/k8s and https://github.com/nats-io/nack
2. Standard Kubernetes deployment runbook (SRE & Platform Teams): [README.md](../README.md)
3. Local KIND cluster setup guide: [deploy/local/local_setup.md](../deploy/local/local_setup.md)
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

    subgraph Observability_Layer["Observability (nats/surveyor, optional)"]
        SurveyorDep["Deployment: nats-surveyor (nats-surveyor:0.9.13, expectedServers=3, :7777/metrics)"]
        SurveyorSvc["Service: nats-surveyor (ClusterIP :7777)"]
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

    ServerAuthSec -.->|"sys-password env (platform-admin)"| SurveyorDep
    SurveyorDep -->|"nats://nats:4222 ($SYS pings, jsz=all, raftz)"| ClientSvc
    SurveyorSvc --> SurveyorDep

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

| Kubernetes Object | Resource Name | Purpose | Notes |
| --- | --- | --- | --- |
| StatefulSet | nats | Runs 3 NATS broker pods with config reloader sidecars | Replicas 3, max 1 pod per node via podAntiAffinity, LDM preStop 10s + 30s, termination grace 60s. |
| Service | nats | Client and monitoring entrypoint | NodePort 4222 to 30222 and 8222 to 30822 by default for KIND; use ClusterIP or LB in cloud. |
| Service | nats-headless | Internal pod DNS and cluster peer discovery | ClusterIP None; exposes ports 4222, 8222, and 6222 for routes and Raft; publishes unready pods. |
| ConfigMap | nats-config | Stores generated static nats.conf | Mounted at /etc/nats-config/nats.conf; defines $SYS and ECOMMERCE accounts using env var passwords. |
| PersistentVolumeClaim | nats-js-nats-0, nats-js-nats-1, nats-js-nats-2 | Durable JetStream FileStore WAL and R3 replicas | Created via volumeClaimTemplates (2Gi, standard by default, gp3/premium-rwo in cloud, mounted at /data). |
| PodDisruptionBudget | nats | Protects Raft quorum during voluntary node drains | Created by chart default with maxUnavailable 1; NATS chart creates no ServiceAccount (uses namespace default). |
| Secret | nats-auth-secret | Holds server account passwords (sys-password, orders-password) | Created out-of-band; injected via container.env into NATS pods and NATS_SURVEYOR_PASSWORD into Surveyor. |
| Deployment | nack | Reconciles JetStream CRDs into NATS via $JS.API.> | 1 replica (container jsc 0.25.0); runs -crd-connect, --control-loop, and --sync-interval=15s. |
| ServiceAccount | jetstream-controller | Kubernetes identity for the NACK controller pod | Created by NACK chart in namespace nats; bound to deployment nack. |
| ClusterRole | jetstream-controller-cluster-role | Grants watch and reconcile permissions for NACK | Allows events, secret reads, and CRUD on jetstream.nats.io resources and statuses. |
| ClusterRoleBinding | jetstream-controller-cluster-role-binding | Binds NACK ServiceAccount to its ClusterRole | Grants cluster-scoped CRD reconciliation across namespaces unless namespaced mode is enabled. |
| CustomResourceDefinition | accounts, streams, consumers, keyvalues, objectstores, streamtemplates (.jetstream.nats.io) | Defines JetStream v1beta2 Kubernetes APIs | Installed from NACK chart crds directory (visible with helm template --include-crds or kubectl get crd). |
| Secret | orders-client-auth | Holds ECOMMERCE username and password | Created out-of-band; referenced by Account CR ecommerce-account via spec.user. |
| Account | ecommerce-account | Connection profile for NACK JetStream resources | Targets nats://nats:4222 using orders-client-auth Secret; must be Ready before Stream and Consumer. |
| Stream | orders-stream | Declarative ORDERS stream (subjects orders.*) | File storage, replicas 3, maxAge 72h, maxMsgs 10000, discard old. |
| Consumer | order-processor | Declarative pull consumer on ORDERS (orders.created) | Explicit ack, ackWait 30s, maxDeliver 5. |
| Deployment | nats-surveyor | Optional Prometheus exporter polling 3 NATS brokers | 1 replica (0.9.13); polls $SYS as platform-admin for accounts, raftz, and jsz=all on port 7777. |
| Service | nats-surveyor | Exposes Surveyor /metrics and /healthz endpoints | ClusterIP on port 7777; ServiceMonitor and Ingress remain disabled by default. |
| ServiceAccount | nats-surveyor | Default Kubernetes identity for the Surveyor pod | Created by chart default (serviceAccount.create: true); no Role or ClusterRole attached. |

Disabled chart defaults not created in this setup: nats-box Deployment, nats-box-contexts Secret, and promExporter sidecar in nats/nats; jetstream advisory ConfigMap and ServiceMonitor in nats/surveyor.


---

## Container Images Required

| Component | Image | Notes |
|---|---|---|
| NATS Server | `nats:2.15.3-alpine` | Primary broker container in `nats-[0..2]` |
| Config Reloader | `natsio/nats-server-config-reloader:0.25.0` | Sidecar container in `nats-[0..2]` |
| NACK Controller | `natsio/jetstream-controller:0.25.0` | Controller container in `deploy/nack` |
| NATS Surveyor | `natsio/nats-surveyor:0.9.13` | Optional metrics exporter in `deploy/nats-surveyor` |
| KIND Nodes (Local setup) | `kindest/node` | Pulled automatically by `kind create cluster` |
