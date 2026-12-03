# Local KIND Cluster Setup

Instructions for standing up and tearing down a local 4-node **KIND** (Kubernetes in Docker) cluster for local Kubernetes testing. Once the cluster is up, follow [README.md](../../README.md) for all NATS deployment, verification, and NATS teardown steps.

---

## Prerequisites

- Running container runtime (**Docker** or **Podman**)
- `kind`
- `kubectl`

Example install on macOS:

```bash
brew install kind kubectl
```

---

## 1. Create the 4-Node KIND Cluster

[deploy/local/kind-config.yaml](kind-config.yaml) defines cluster `nats-local` with:
- **1 control-plane node** exposing host ports `127.0.0.1:4222 -> NodePort 30222` and `127.0.0.1:8222 -> NodePort 30822`.
- **3 worker nodes** (`standard` local-path StorageClass) for multi-node scheduling.

Create the cluster and verify nodes and StorageClass:

```bash
kind create cluster --config deploy/local/kind-config.yaml
kubectl get nodes -o wide
kubectl get storageclass
```

---

## 2. Next Step: Deploy NATS

With the `kind-nats-local` kubeconfig context active, follow [README.md](../../README.md) from Section **1** onward to deploy and verify NATS. When installing `nats/nats` in Section 2, add `-f deploy/local/nats-local-values.yaml` ([nats-local-values.yaml](nats-local-values.yaml)) to apply KIND's `"standard"` StorageClass and `NodePort` (`30222`/`30822`) mappings.

---

## 3. Delete the KIND Cluster

When finished with local testing, delete the KIND cluster:

```bash
kind delete cluster --name nats-local
```
