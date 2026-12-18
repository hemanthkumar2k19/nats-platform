# NATS Local Setup Guide

Local development options aligned with the Phase 1 cluster (`nats:2.15.3-alpine`) and repository manifests ([deploy/local/](../../deploy/local/local_setup.md)).

---

## 1. Choose Your Local Workflow

| Aspect | Option A: Standalone Sandbox (Fast Loop) | Option B: 4-Node KIND Cluster (Cluster & RBAC Parity) |
| --- | --- | --- |
| **Best For** | Daily coding, unit tests, SDK integration loops | Testing exact Helm values, 3-tier SBAC permissions, NACK CRDs, and `R=3` failover |
| **Runtime Needed** | Docker/Podman or local `nats-server` binary | Docker/Podman, `kind`, `kubectl`, `helm`, `nats` CLI `0.5.1` |
| **Endpoint** | `nats://127.0.0.1:4222` (monitor `:8222`) | `nats://127.0.0.1:4222` via `NodePort 30222` (monitor `:8222` via `30822`) |
| **AuthN / AuthZ** | None (unauthenticated; allows all JetStream calls) | 3-tier SBAC enabled (`default-app-user` from Secret `default-app-auth`) |
| **Streams & Consumers** | Auto-created by test fixtures if needed | Pre-provisioned declaratively by NACK (`DEFAULT_STREAM`, `default-consumer`) |
| **Setup Guide** | Section 2 below (`~1` min) | [deploy/local/local_setup.md](../../deploy/local/local_setup.md) (`~5` min) |

> [!WARNING]
> **Prevent Dev/Prod Surprises:** Option A (`nats-server -js`) allows `CreateStream` and `CreateConsumer` calls, whereas shared Dev/Prod clusters (and Option B KIND) **block all app-side DDL with `Permissions Violation`**. Keep any local Stream/Consumer creation strictly inside local test fixtures, never in service startup code.

---

## 2. Option A: Fast Standalone Sandbox

Run the pinned server version locally with JetStream enabled:

```bash
# Container workflow (Podman or Docker)
docker run -d --name nats-dev -p 4222:4222 -p 8222:8222 nats:2.15.3-alpine -js -m 8222

# Stop & clean up
docker rm -f nats-dev
```

```bash
# Alternative: native binary (macOS Homebrew: brew install nats-server)
nats-server -js -m 8222
```

Quick health and CLI check (optional `nats` CLI `0.5.1`):

```bash
curl -s http://127.0.0.1:8222/jsz | head -n 15
nats --server nats://127.0.0.1:4222 stream add DEFAULT_STREAM --subjects="default.*" --storage=file --retention=limits --discard=old --defaults
nats --server nats://127.0.0.1:4222 consumer add DEFAULT_STREAM default-consumer --pull --deliver=all --ack=explicit --filter="default.events" --max-deliver=5 --defaults
```

---

## 3. Option B: Full KIND Parity (`R=3` & RBAC)

When you want to validate your service against the real **3-node cluster, NACK CRDs, and `default-app-user` least-privilege ACLs**, follow [deploy/local/local_setup.md](../../deploy/local/local_setup.md).

Once running, connect your app locally using the provisioned `default-app-user` credentials:

```bash
export NATS_SERVERS="nats://127.0.0.1:4222"
export NATS_AUTH_USER="default-app-user"
export NATS_AUTH_PASSWORD=$(kubectl get secret default-app-auth -n nats -o jsonpath='{.data.password}' | base64 -d)
export NATS_STREAM_NAME="DEFAULT_STREAM"
export NATS_CONSUMER_NAME="default-consumer"
```

Next: configure your SDK connection options per [Client Setup Guide](client-setup.md) and durable pull consumer binding per [Consumer Guide](consumer-guide.md).
