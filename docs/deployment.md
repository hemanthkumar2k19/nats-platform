# NATS + NACK Deployment Architecture

1. Helm Charts (`nats`, `nack`, `nats-surveyor` -- vendored offline under `deploy/k8s/charts/*.tgz` from `https://github.com/nats-io/k8s` and `https://github.com/nats-io/nack`)
2. Repository structure & baseline YAML overview: [README.md](../README.md)
3. Phase 1 scope matrix & app onboarding: [Phase 1 vs Phase 2 Scope](scope.md) and [Application Onboarding](app-guides/developer-communication.md#4-application-onboarding)
4. SRE Day-0 install, Day-2 operations, and platform design standards: [Installation Guide](installation.md), [Operations Overview](operations/overview.md), and [Platform Guides Overview](platform-guides/overview.md)
5. Local KIND testing & full YAML validation: [deploy/local/local_setup.md](../deploy/local/local_setup.md)
6. Cloud StorageClass recommendations and sizing/limit standards: [docs/notes.md](notes.md), [docs/resources.md](resources.md), and [Platform Guides Overview](platform-guides/overview.md)

---

## End-to-End Architecture

```mermaid
flowchart TD
    subgraph Client_Access["Operator / Client Entry (Kubernetes Service or Local KIND)"]
        NatsCLI["nats CLI (nats-sys-user-ctx, nats-default-platform-user-ctx, nats-default-app-user-ctx contexts)"]
        Entry["port-forward / Cluster Service (or KIND 127.0.0.1:4222 -> 30222, :8222 -> 30822)"]
    end

    subgraph K8s_Config["Configuration, Auth Secrets & CRDs"]
        NatsCM["ConfigMap: nats-config (static nats.conf: $SYS + DEFAULT accounts)"]
        ServerAuthSec["Secret: nats-auth-secret (sys-password, platform-password, app-password)"]
        ClientAuthSec["Secret: default-platform-auth (default-platform-user, password)"]
        CRDs["NACK CRDs: Account (default-account) -> Stream (default-stream) -> Consumer (default-consumer)"]
    end

    subgraph NACK_Layer["CRD Controller (nats/nack)"]
        NackDep["Deployment: nack (jetstream-controller:0.25.0, --control-loop, --namespace=nats)"]
    end

    subgraph Observability_Layer["Observability (nats/surveyor, required for monitored Dev)"]
        SurveyorDep["Deployment: nats-surveyor (nats-surveyor:0.9.13, expectedServers=3, :7777/metrics)"]
        SurveyorSvc["Service: nats-surveyor (ClusterIP :7777)"]
    end

    subgraph K8s_Services["Kubernetes Services"]
        ClientSvc["Service: nats-svc (ClusterIP :4222 default; NodePort :30222/:30822 on KIND)"]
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

    subgraph Storage["Persistent Storage (3 PVCs, 300Gi cloud default or 2Gi standard on KIND)"]
        PVC0["nats-js-nats-0 (/data)"]
        PVC1["nats-js-nats-1 (/data)"]
        PVC2["nats-js-nats-2 (/data)"]
    end

    NatsCLI -->|"TCP :4222 / HTTP :8222"| Entry
    Entry -->|"Client & Monitor traffic"| ClientSvc

    CRDs -->|"Watches v1beta2 CRDs"| NackDep
    ClientAuthSec -->|"Reads user/password via Account CR"| NackDep
    NackDep -->|"nats://nats-svc:4222 ($JS.API.>)"| ClientSvc

    ServerAuthSec -.->|"sys-password env (sys-user)"| SurveyorDep
    SurveyorDep -->|"nats://nats-svc:4222 ($SYS pings, jsz=all, raftz)"| ClientSvc
    SurveyorSvc --> SurveyorDep

    ClientSvc --> C0
    ClientSvc --> C1
    ClientSvc --> C2

    ServerAuthSec -.->|"container.env ($NATS_SYS_PASSWORD, $NATS_DEFAULT_PLATFORM_PASSWORD, $NATS_DEFAULT_APP_PASSWORD)"| Pod0
    ServerAuthSec -.->|"container.env ($NATS_SYS_PASSWORD, $NATS_DEFAULT_PLATFORM_PASSWORD, $NATS_DEFAULT_APP_PASSWORD)"| Pod1
    ServerAuthSec -.->|"container.env ($NATS_SYS_PASSWORD, $NATS_DEFAULT_PLATFORM_PASSWORD, $NATS_DEFAULT_APP_PASSWORD)"| Pod2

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
| StatefulSet | nats | Runs 3 NATS broker pods with config reloader sidecars | Replicas 3, max 1 pod per node via podAntiAffinity, LDM preStop 10s + 30s, termination grace 60s, CPU 500m/1500m, RAM 1Gi/4Gi, GOMEMLIMIT 3200MiB (scaled down on KIND). |
| Service | nats-svc | Client service entrypoint (plus KIND monitor NodePort) | ClusterIP :4222 by default for Managed K8s (`service.name: "nats-svc"`, `ports.monitor.enabled: false`); optional L4 TCP:4222 LoadBalancer via deploy/k8s/nats/dev-values/nats-lb-values.yaml; NodePort 4222 to 30222 and 8222 to 30822 via deploy/local/nats-local-values.yaml for KIND. |
| Service | nats-headless | Internal pod DNS and cluster peer discovery | ClusterIP None; exposes ports 4222, 8222, and 6222 for routes and Raft; publishes unready pods. |
| ConfigMap | nats-config | Stores generated static nats.conf | Mounted at /etc/nats-config/nats.conf; defines $SYS and bounded DEFAULT quotas (max_file 180GB, 1536MB on KIND) with 3-tier SBAC users via env var passwords. |
| PersistentVolumeClaim | nats-js-nats-0, nats-js-nats-1, nats-js-nats-2 | Durable JetStream FileStore WAL and R3 replicas | Provisioned from separate PV quota (separate from 100GiB node OS disk): 300Gi, cluster default or gp3/premium-rwo, maxSize 210Gi; 2Gi standard / 1Gi maxSize on KIND, mounted at /data. |
| PodDisruptionBudget | nats | Protects Raft quorum during voluntary node drains | Explicitly enabled (`podDisruptionBudget.enabled: true`, `maxUnavailable 1`); `serviceAccount.enabled: false` (uses namespace default). |
| Secret | nats-auth-secret | Holds server account passwords (sys-password, platform-password, app-password) | Created out-of-band; injected via container.env into NATS pods and NATS_SURVEYOR_PASSWORD into Surveyor. |
| Deployment | nack | Reconciles JetStream CRDs into NATS via $JS.API.> | 1 replica (container jsc 0.25.0); runs --control-loop (Account CRD connection hierarchy), --namespace=nats, and --sync-interval=15s; 50m/64Mi -> 200m/128Mi, no pod affinity (shares node headroom). |
| ServiceAccount | jetstream-controller | Kubernetes identity for the NACK controller pod | Created by NACK chart in namespace nats; bound to deployment nack. |
| Role | jetstream-controller-role | Grants namespace-scoped watch and reconcile permissions for NACK | Allows events, secret reads, and CRUD on jetstream.nats.io resources and statuses inside namespace nats (namespaced: true). |
| RoleBinding | jetstream-controller-role-binding | Binds NACK ServiceAccount to its Role | Scoped to namespace nats so no cluster-wide ClusterRole permissions are required. |
| CustomResourceDefinition | accounts, streams, consumers, keyvalues, objectstores, streamtemplates (.jetstream.nats.io) | Defines JetStream v1beta2 Kubernetes APIs | Installed from NACK chart crds directory (visible with helm template --include-crds or kubectl get crd). |
| Secret | default-platform-auth, default-app-auth | Holds DEFAULT Platform User and Application User credentials | Created out-of-band; default-platform-auth is referenced by Account CR default-account via spec.user. |
| Account | default-account | Connection profile for NACK JetStream resources | Targets nats://nats-svc:4222 using default-platform-auth Secret; must be Ready before Stream and Consumer. |
| Stream | default-stream | Declarative DEFAULT_STREAM stream (subjects default.*) | File storage, replicas 3, maxBytes 268435456 (256MiB), maxAge 72h, maxMsgs 10000, discard old. |
| Consumer | default-consumer | Declarative pull worker on DEFAULT_STREAM (default.events) | Explicit ack, ackWait 30s, maxDeliver 5. |
| Deployment | nats-surveyor | Prometheus exporter polling 3 NATS brokers (required for monitored Dev) | 1 replica (0.9.13); polls $SYS as sys-user for accounts, raftz, and jsz=all on port 7777; 50m/64Mi -> 200m/128Mi, no pod affinity (shares node headroom). |
| Service | nats-surveyor | Exposes Surveyor /metrics and /healthz endpoints | ClusterIP on port 7777; chart ServiceMonitor and v1beta1 Ingress remain disabled by default. Apply optional deploy/k8s/manifests/nats-surveyor-ingress.yaml (networking.k8s.io/v1) for external L7 HTTP:7777 scraping. |
| ServiceAccount | nats-surveyor | Kubernetes identity for the Surveyor pod (requires no K8s API access) | Created by chart default (serviceAccount.create: true) with no Role or ClusterRole attached; disabling it (create: false) falls back to namespace default SA with no functional impact, and automountServiceAccountToken: false can be set to skip token mounting. |
| Pod (On-Demand) | nats-util | Temporary in-cluster CLI + Shell test runner (`nats-svc:4222`) | Defined in deploy/k8s/manifests/nats-util-pod.yaml (built from deploy/util/Dockerfile); reads `nats-auth-secret` via env (`automountServiceAccountToken: false`) and runs `./scripts/verify-*.sh` without NLB or jump-host CLI. |

Disabled chart defaults not created in this setup: nats-box Deployment, nats-box-contexts Secret, and promExporter sidecar in nats/nats; jetstream advisory ConfigMap and ServiceMonitor in nats/surveyor.

ServiceAccount behavior across charts: nats/nats creates no ServiceAccount (pods run on namespace default SA); nats/nack creates ServiceAccount jetstream-controller with namespace Role/RoleBinding because NACK watches CRDs and Secrets via the Kubernetes API; nats/surveyor creates ServiceAccount nats-surveyor without any Role because it only talks to NATS over TCP 4222.

---

## Pod Placement Strategy

| Workload | Placement Rule | How It Is Configured | When 1 Worker Node Fails |
| --- | --- | --- | --- |
| NATS Brokers (nats-0, nats-1, nats-2) | 1 NATS pod per worker node; managed environments require three distinct AZs | Hard podAntiAffinity on hostname in nats-values.yaml. SRE supplies an approved zone spread/placement override and nodeSelector/tolerations for a dedicated pool, then verifies actual AZ/PVC placement. | At most 1 broker drops; remaining 2 keep JetStream R=3 quorum. |
| Helpers (nack, nats-surveyor) | Prefer shared worker capacity outside the dedicated broker pool | Tainted dedicated broker nodes exclude helpers without matching tolerations. With untainted nodes, helper co-location is possible; verify available capacity and intended placement. | Singleton helpers can be interrupted and rescheduled if their host fails. Verify reconciliation and scrape recovery. |

---

## Network & Firewall Architecture (Single Namespace: `nats`)

All three Helm releases (`nats`, `nack`, `nats-surveyor`) run inside namespace `nats`. Clients may run in other Kubernetes namespaces or outside the cluster in private subnets. Both Helm Services stay `ClusterIP` by default while external boundary entry uses the named L4/L7 components below.

### Network Components

| Component Name | Type | Listener Port / Proto | Target Kubernetes Service | Config / Manifest Reference | Purpose |
| --- | --- | --- | --- | --- | --- |
| `nats-client-nlb` | Internal L4 Load Balancer (NLB / ILB) | `TCP:4222` | `Service/nats-svc` (`ClusterIP:4222`) -> `nats` pods | `deploy/k8s/nats/dev-values/nats-lb-values.yaml` (or SRE target binding to `ClusterIP`) | Exposes NATS client pub/sub & JetStream API (`8222` kept internal). |
| `nats-surveyor-alb` | Internal L7 Load Balancer (ALB / HTTP Ingress) | Approved internal HTTP/HTTPS listener (e.g., 443 or 7777) | `Service/nats-surveyor` (`ClusterIP:7777`) -> `nats-surveyor` pod | `deploy/k8s/manifests/nats-surveyor-ingress.yaml` | Exposes Prometheus `/metrics` scrape endpoint (ALB health check on `/healthz`). |

### Network Policies & Traffic Matrix

External boundary traffic and intra-cluster access must both be reviewed before handoff. The repository ships no active NetworkPolicy or environment-specific LB/Ingress annotations. SRE and Kubernetes Infrastructure must implement the approved controls in the target environment and verify allowed and blocked paths.

| Scope / Priority | Direction | Source | Destination | Port / Proto | Purpose | SRE Action / Notes |
| --- | --- | --- | --- | --- | --- | --- |
| External Boundary (Primary) | Ingress | App Subnets (External to Cluster) | `nats-client-nlb` | `TCP:4222` | NATS client pub/sub & JetStream API | Allow App Subnets -> `nats-client-nlb` on `TCP:4222`. |
| Cluster Boundary (Primary) | Ingress | `nats-client-nlb` | `Service/nats-svc (ClusterIP:4222) -> nats pods (ns: nats)` | `TCP:4222` | Forward client TCP traffic from NLB to NATS brokers | Allow `nats-client-nlb` -> `Service/nats-svc` (`ClusterIP`) / `nats` pods on `TCP:4222`. |
| External Boundary (Primary) | Ingress | Observability / Metrics Scraper Subnets | `nats-surveyor-alb` | Approved HTTP/HTTPS listener | Prometheus `/metrics` scraping | Allow only approved scraper subnets and the configured listener port. |
| Cluster Boundary (Primary) | Ingress | `nats-surveyor-alb` | `Service/nats-surveyor (ClusterIP:7777) -> nats-surveyor pod (ns: nats)` | `TCP:7777` (HTTP) | Forward `/metrics` & ALB `/healthz` checks to Surveyor | Allow `nats-surveyor-alb` -> `Service/nats-surveyor` (`ClusterIP`) / `nats-surveyor` pod. |
| External Boundary (Restricted) | Blocked | External Subnets / `nats-client-nlb` / `nats-surveyor-alb` | `nats` pods (`ns: nats`) | `TCP:8222` (HTTP) | NATS server monitoring (`/varz`, `/jsz`) | Keep internal only; do not expose via NLB or ALB (`reloader` uses localhost; admins use `kubectl port-forward`). |
| Intra-Cluster | Internal | `nats` pods (`ns: nats`) | `nats` pods (`ns: nats`, `nats-headless`) | `TCP:6222` | NATS broker cluster routes & JetStream R=3 Raft | Pod-to-pod within namespace `nats` (allow if `default-deny` `NetworkPolicy` is active). |
| Intra-Cluster | Internal | `nack` pod (`ns: nats`) | `Service/nats-svc (ClusterIP:4222) -> nats pods (ns: nats)` | `TCP:4222` | Reconcile JetStream CRDs over `$JS.API.>` | Within namespace `nats` (allow if `default-deny` `NetworkPolicy` is active). |
| Intra-Cluster | Internal | `nats-surveyor` pod (`ns: nats`) | `Service/nats-svc (ClusterIP:4222) -> nats pods (ns: nats)` | `TCP:4222` | Poll `$SYS` metrics (`accounts`, `raftz`, `jsz`) | Within namespace `nats` (allow if `default-deny` `NetworkPolicy` is active). |
| Intra-Cluster | Egress | `nack` pod (`ns: nats`) | Kubernetes API Server | `TCP:443` (API port) | Watch `Account`/`Stream`/`Consumer` CRDs & `default-platform-auth` Secret | Required for `nack` only if strict egress `NetworkPolicy` is enforced. |
| Intra-Cluster | Egress | All pods in `ns: nats` (`nats`, `nack`, `nats-surveyor`) | `kube-system` / CoreDNS | `UDP/TCP:53` | Resolve `nats`, `nats-headless`, and peer pod DNS | Standard cluster DNS (allow if strict egress `NetworkPolicy` is enforced). |
| Intra-Cluster | Ingress | Approved app namespaces and operator utility Pods | `nats-svc` / broker Pods | `TCP:4222` | Core NATS and JetStream traffic | Permit approved clients, NACK and Surveyor; restrict direct Pod access to authorized paths. |
| Intra-Cluster | Restricted | Unapproved application namespaces | Broker Pods / headless Service | `TCP:8222`, `TCP:6222` | Monitor and routes | Block app access; allow broker routes, required health probes and approved SRE diagnostics. |
| Cross-Cluster (Not Used) | N/A | Remote NATS Clusters | `nats` pods (`ns: nats`) | `TCP:7222` / `7422` | NATS Gateway / Leafnode federation | Disabled in this deployment; no firewall or LB rules needed. |

Note: `reloader` runs as a sidecar inside each `nats-*` pod, so it communicates over `localhost` with no cross-pod network policy needed.

---

## Managed Environment Acceptance

Before enabling application access, record the target Kubernetes context, namespace, chart versions, ordered values overlays, internal endpoint DNS/ports, StorageClass and capacity allocation. Verify the following with the infrastructure and observability owners:

- Three eligible worker nodes in distinct availability zones, hard hostname anti-affinity, approved zone spread/placement and AZ-compatible PVC binding (prefer `WaitForFirstConsumer` for zonal storage). Ensure replacement capacity exists in each required AZ.
- Requested and allocatable CPU/RAM, block-storage quota, PVC expansion support, PV reclaim policy and node/volume recovery responsibilities.
- Internal load-balancer class, scheme, target type, health checks and approved firewall sources. Do not apply a LoadBalancer or Ingress placeholder with empty internal annotations. Check DNS, healthy targets and connectivity from each approved source network.
- ClusterIP and Pod network controls restrict client and unauthenticated monitoring access. Verify cross-namespace clients, routes, DNS, API access for NACK and probes, and ensure ports 6222/8222 are not exposed to external clients.
- Confirm Surveyor scrape endpoint and alert delivery from the observability environment. Record the approved environment-specific configuration in the deployment change record.

## Versions

Pinned Helm charts, container images, and CLI versions required for this deployment:

| Component | Type | Artifact | Pinned Version | Notes |
| --- | --- | --- | --- | --- |
| NATS Cluster | Helm Chart | `nats/nats` | `2.15.3` | Deploys 3-node NATS StatefulSet and services |
| NATS Server | Image | `nats:2.15.3-alpine` | `2.15.3` | Primary broker container in `nats-[0..2]` |
| Config Reloader | Image | `natsio/nats-server-config-reloader:0.25.0` | `0.25.0` | Sidecar container in `nats-[0..2]` |
| NACK Controller | Helm Chart | `nats/nack` | `0.36.0` | Installs JetStream CRDs and NACK Deployment |
| NACK Controller | Image | `natsio/jetstream-controller:0.25.0` | `0.25.0` | Controller container in `deploy/nack` |
| NATS Surveyor | Helm Chart | `nats/surveyor` | `0.20.12` | Cluster Prometheus exporter |
| NATS Surveyor | Image | `natsio/nats-surveyor:0.9.13` | `0.9.13` | Exporter container in `deploy/nats-surveyor` |
| NATS CLI | CLI | `nats` | `0.5.1` | Operator verification and `nats context` commands |
