# NATS + NACK Deployment Architecture

1. Helm Charts (`nats/nats`, `nats/surveyor`, `nats/nack`): https://github.com/nats-io/k8s and https://github.com/nats-io/nack
2. Standard Kubernetes deployment runbook (SRE & Platform Teams): [README.md](../README.md)
3. Local KIND cluster setup guide: [deploy/local/local_setup.md](../deploy/local/local_setup.md)
4. Cloud StorageClass recommendations and sizing/limit guidelines: [docs/notes.md](notes.md) and [docs/guidelines.md](guidelines.md)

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
        NackDep["Deployment: nack (jetstream-controller:0.25.0, -crd-connect, --control-loop, --namespace=nats)"]
    end

    subgraph Observability_Layer["Observability (nats/surveyor, optional)"]
        SurveyorDep["Deployment: nats-surveyor (nats-surveyor:0.9.13, expectedServers=3, :7777/metrics)"]
        SurveyorSvc["Service: nats-surveyor (ClusterIP :7777)"]
    end

    subgraph K8s_Services["Kubernetes Services"]
        ClientSvc["Service: nats (ClusterIP :4222/:8222 default; NodePort :30222/:30822 on KIND)"]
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

    subgraph Storage["Persistent Storage (3 PVCs, 100Gi cloud default or 2Gi standard on KIND)"]
        PVC0["nats-js-nats-0 (/data)"]
        PVC1["nats-js-nats-1 (/data)"]
        PVC2["nats-js-nats-2 (/data)"]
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
| StatefulSet | nats | Runs 3 NATS broker pods with config reloader sidecars | Replicas 3, max 1 pod per node via podAntiAffinity, LDM preStop 10s + 30s, termination grace 60s, CPU 1000m/3000m, RAM 4Gi/12Gi, GOMEMLIMIT 9600MiB (scaled down on KIND). |
| Service | nats | Client and monitoring entrypoint | ClusterIP by default for Managed K8s; NodePort 4222 to 30222 and 8222 to 30822 via deploy/local/nats-local-values.yaml for KIND. |
| Service | nats-headless | Internal pod DNS and cluster peer discovery | ClusterIP None; exposes ports 4222, 8222, and 6222 for routes and Raft; publishes unready pods. |
| ConfigMap | nats-config | Stores generated static nats.conf | Mounted at /etc/nats-config/nats.conf; defines $SYS and bounded ECOMMERCE quotas (max_file 90GB, 1536MB on KIND) using env var passwords. |
| PersistentVolumeClaim | nats-js-nats-0, nats-js-nats-1, nats-js-nats-2 | Durable JetStream FileStore WAL and R3 replicas | Provisioned from separate PV quota (separate from 100GiB node OS disk): 100Gi, cluster default or gp3/premium-rwo, maxSize 70Gi; 2Gi standard / 1Gi maxSize on KIND, mounted at /data. |
| PodDisruptionBudget | nats | Protects Raft quorum during voluntary node drains | Created by chart default with maxUnavailable 1; NATS chart creates no ServiceAccount (uses namespace default). |
| Secret | nats-auth-secret | Holds server account passwords (sys-password, orders-password) | Created out-of-band; injected via container.env into NATS pods and NATS_SURVEYOR_PASSWORD into Surveyor. |
| Deployment | nack | Reconciles JetStream CRDs into NATS via $JS.API.> | 1 replica (container jsc 0.25.0); runs -crd-connect, --control-loop, --namespace=nats, and --sync-interval=15s; 50m/64Mi -> 200m/128Mi, no pod affinity (shares node headroom). |
| ServiceAccount | jetstream-controller | Kubernetes identity for the NACK controller pod | Created by NACK chart in namespace nats; bound to deployment nack. |
| Role | jetstream-controller-role | Grants namespace-scoped watch and reconcile permissions for NACK | Allows events, secret reads, and CRUD on jetstream.nats.io resources and statuses inside namespace nats (namespaced: true). |
| RoleBinding | jetstream-controller-role-binding | Binds NACK ServiceAccount to its Role | Scoped to namespace nats so no cluster-wide ClusterRole permissions are required. |
| CustomResourceDefinition | accounts, streams, consumers, keyvalues, objectstores, streamtemplates (.jetstream.nats.io) | Defines JetStream v1beta2 Kubernetes APIs | Installed from NACK chart crds directory (visible with helm template --include-crds or kubectl get crd). |
| Secret | orders-client-auth | Holds ECOMMERCE username and password | Created out-of-band; referenced by Account CR ecommerce-account via spec.user. |
| Account | ecommerce-account | Connection profile for NACK JetStream resources | Targets nats://nats:4222 using orders-client-auth Secret; must be Ready before Stream and Consumer. |
| Stream | orders-stream | Declarative ORDERS stream (subjects orders.*) | File storage, replicas 3, maxBytes 268435456 (256MiB), maxAge 72h, maxMsgs 10000, discard old. |
| Consumer | order-processor | Declarative pull consumer on ORDERS (orders.created) | Explicit ack, ackWait 30s, maxDeliver 5. |
| Deployment | nats-surveyor | Optional Prometheus exporter polling 3 NATS brokers | 1 replica (0.9.13); polls $SYS as platform-admin for accounts, raftz, and jsz=all on port 7777; 50m/64Mi -> 200m/128Mi, no pod affinity (shares node headroom). |
| Service | nats-surveyor | Exposes Surveyor /metrics and /healthz endpoints | ClusterIP on port 7777; ServiceMonitor and Ingress remain disabled by default. |
| ServiceAccount | nats-surveyor | Default Kubernetes identity for the Surveyor pod | Created by chart default (serviceAccount.create: true); no Role or ClusterRole attached. |

Disabled chart defaults not created in this setup: nats-box Deployment, nats-box-contexts Secret, and promExporter sidecar in nats/nats; jetstream advisory ConfigMap and ServiceMonitor in nats/surveyor.


---

## Versions

Pinned Helm charts, container images, and CLI versions required for this deployment:

| Component | Type | Artifact | Pinned Version | Notes |
| --- | --- | --- | --- | --- |
| NATS Cluster | Helm Chart | `nats/nats` | `2.15.3` | Deploys 3-node NATS StatefulSet and services |
| NATS Server | Image | `nats:2.15.3-alpine` | `2.15.3` | Primary broker container in `nats-[0..2]` |
| Config Reloader | Image | `natsio/nats-server-config-reloader:0.25.0` | `0.25.0` | Sidecar container in `nats-[0..2]` |
| NACK Controller | Helm Chart | `nats/nack` | `0.36.0` | Installs JetStream CRDs and NACK Deployment |
| NACK Controller | Image | `natsio/jetstream-controller:0.25.0` | `0.25.0` | Controller container in `deploy/nack` |
| NATS Surveyor | Helm Chart | `nats/surveyor` | `0.20.12` | Optional cluster Prometheus exporter |
| NATS Surveyor | Image | `natsio/nats-surveyor:0.9.13` | `0.9.13` | Exporter container in `deploy/nats-surveyor` |
| NATS CLI | CLI | `nats` | `0.5.1` | Operator verification and `nats context` commands |
