# Local Kubernetes Setup (KIND)

This guide bridges the standard NATS and NACK Kubernetes deployment in [README.md](../../README.md) to a local **KIND** (Kubernetes in Docker) cluster on your workstation.

---

## Prerequisites

- Running container runtime (**Docker** or **Podman**)
- `kind`
- `kubectl`
- `helm` (v3+)
- `nats` CLI

Example install on macOS:

```bash
brew install kind kubectl helm nats-io/nats-tools/nats
```

---

## 1. Create the 4-Node KIND Cluster

[deploy/local/kind-config.yaml](kind-config.yaml) provisions:
- **1 control-plane node** mapping `127.0.0.1:4222 -> NodePort 30222` (NATS client) and `127.0.0.1:8222 -> NodePort 30822` (NATS HTTP monitor).
- **3 worker nodes** so `podAntiAffinity` in [deploy/k8s/nats-values.yaml](../k8s/nats-values.yaml) schedules one NATS pod per node (`nats-0`, `nats-1`, `nats-2`) and supports true 3-node JetStream Raft testing.

Create the cluster (cluster name `nats-local` is defined in `kind-config.yaml`):

```bash
kind create cluster --config deploy/local/kind-config.yaml
kubectl get nodes -o wide
```

---

## 2. Run the Standard NATS & NACK Deployment

From the repository root, run Sections **1 through 3** of [README.md](../../README.md) against your `kind-nats-local` kubeconfig context:

1. Create namespace `nats`, `nats-auth-secret`, and `orders-client-auth`.
2. Deploy `nats/nats` using `deploy/k8s/nats-values.yaml`.
   - `storageClassName: "standard"` matches KIND's default `local-path` StorageClass out of the box (no override needed).
   - `service.merge.spec.type: NodePort` (`30222` and `30822`) already aligns with `deploy/local/kind-config.yaml`.
3. Deploy `nats/nack` using `deploy/k8s/nack/nack-values.yaml` and apply `01-account.yaml`, `03-stream.yaml`, and `04-consumer.yaml`.

---

## 3. Connect from Your Host Machine

Because KIND forwards `4222` and `8222` directly to `127.0.0.1`, you do **not** need `kubectl port-forward` locally.

Save host `nats` CLI contexts using the same password variables exported during secret creation:

```bash
nats context save nats-admin \
  --server="nats://127.0.0.1:4222" \
  --user="platform-admin" \
  --password="${NATS_SYS_PASSWORD}"

nats context save nats-orders \
  --server="nats://127.0.0.1:4222" \
  --user="orders-client" \
  --password="${NATS_ORDERS_PASSWORD}"
```

Check the HTTP monitoring endpoint from your host:

```bash
curl -s http://127.0.0.1:8222/varz | head -n 20
```

Continue with the verification checks (`server ls`, `stream info`, AuthN/AuthZ tests, and pod failover) in Section **4** of [README.md](../../README.md).

---

## 4. Local KIND Teardown

Remove temporary `nats` CLI contexts and delete the local KIND cluster:

```bash
nats context rm nats-admin -f
nats context rm nats-orders -f
kind delete cluster --name nats-local
```
