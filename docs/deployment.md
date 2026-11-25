# NATS Deployment

1. Helmcharts - https://github.com/nats-io/k8s
2. NACK - https://github.com/nats-io/nack

---

# Deployment Architecture of Helmcharts

```mermaid
flowchart TD
    subgraph External["External / Host Network"]
        Client["nats CLI / App Client"]
    end

    subgraph K8s_Services["Kubernetes Services Layer"]
        ClientSvc["Service: nats (NodePort / ClusterIP) - Port: 4222, 8222"]
        HeadlessSvc["Service: nats-headless (Headless) - ClusterIP: None - Port: 6222"]
    end

    subgraph StatefulSet["StatefulSet: nats (Replicas: 3)"]
        subgraph Pod0["Pod: nats-0 (Node: worker3)"]
            C0["Container: nats (:4222, :6222, :8222)"]
            R0["Sidecar: reloader"]
        end
        subgraph Pod1["Pod: nats-1 (Node: worker)"]
            C1["Container: nats (:4222, :6222, :8222)"]
            R1["Sidecar: reloader"]
        end
        subgraph Pod2["Pod: nats-2 (Node: worker2)"]
            C2["Container: nats (:4222, :6222, :8222)"]
            R2["Sidecar: reloader"]
        end
    end

    subgraph Storage["Persistent Storage Layer (JetStream R3 + Resolver)"]
        PVC0["PVC: nats-js-nats-0 (/data/jetstream)"]
        PVC1["PVC: nats-js-nats-1 (/data/jetstream)"]
        PVC2["PVC: nats-js-nats-2 (/data/jetstream)"]
        RVC0["PVC: nats-resolver-nats-0 (/data/resolver)"]
        RVC1["PVC: nats-resolver-nats-1 (/data/resolver)"]
        RVC2["PVC: nats-resolver-nats-2 (/data/resolver)"]
    end

    Client -->|TCP :4222| ClientSvc
    ClientSvc -->|Load Balanced| C0
    ClientSvc -->|Load Balanced| C1
    ClientSvc -->|Load Balanced| C2

    C0 <-->|Route Mesh :6222 via nats-headless| C1
    C1 <-->|Route Mesh :6222 via nats-headless| C2
    C2 <-->|Route Mesh :6222 via nats-headless| C0

    C0 --- PVC0
    C1 --- PVC1
    C2 --- PVC2
    C0 --- RVC0
    C1 --- RVC1
    C2 --- RVC2
```

---

## Kubernetes Object Inventory

| Kubernetes Object | Resource Name | Purpose | Networking / Protocol |
|---|---|---|---|
| StatefulSet | nats | Manages 3 NATS server pods and volume claims | Host pod placement via anti-affinity |
| Service (Client) | nats | Client entrypoint (NodePort or ClusterIP) | TCP 4222 (Client), HTTP 8222 (Monitor) |
| Service (Headless) | nats-headless | Internal pod-to-pod discovery (ClusterIP: None) | TCP 6222 (Cluster Routes) |
| PersistentVolumeClaim | nats-js-nats-[0..2] | Dedicated disk storage for JetStream WAL | Mounted at /data/jetstream (2Gi) |
| PersistentVolumeClaim | nats-resolver-nats-[0..2] | Persistent JWT store for FULL Account Resolver | Mounted at /data/resolver (1Gi) |
| ConfigMap | nats-config | Central nats.conf configuration file | Mounted at /etc/nats-config/nats.conf |
| ServiceAccount | nats | Pod identity with RBAC read permissions | Used by config-reloader sidecar |
| PodDisruptionBudget | nats | High-availability eviction protection | Enforces quorum (e.g. minAvailable: 2) |
