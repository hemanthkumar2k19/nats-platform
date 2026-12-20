# NATS Local Setup Guide

Local development options aligned with the Phase 1 cluster (`nats:2.15.3-alpine`) and repository manifests ([deploy/local/](../../deploy/local/local_setup.md)).

---

## 1. Choose Your Local Workflow

| Aspect | Option A: Standalone Sandbox (Fast Loop) | Option B: 4-Node KIND Cluster (Cluster & RBAC Parity) |
| --- | --- | --- |
| **Best For** | Daily coding, unit tests, SDK integration loops | Testing base Helm values with local resource overrides, 3-tier SBAC, NACK CRDs and `R=3` broker failover |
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
docker run -d --name nats-dev -p 127.0.0.1:4222:4222 -p 127.0.0.1:8222:8222 nats:2.15.3-alpine -js -m 8222

# Stop & clean up
docker rm -f nats-dev
```

```bash
# Alternative: native binary (macOS Homebrew: brew install nats-server)
nats-server -js -a 127.0.0.1 -m 8222
```

Quick health and CLI check (optional `nats` CLI `0.5.1`):

```bash
curl -s http://127.0.0.1:8222/jsz | head -n 15
nats --server nats://127.0.0.1:4222 stream add DEFAULT_STREAM --subjects="default.*" --storage=file --retention=limits --discard=old --replicas=1 --max-age=72h --max-msgs=10000 --max-bytes=268435456 --defaults
nats --server nats://127.0.0.1:4222 consumer add DEFAULT_STREAM default-consumer --pull --deliver=all --ack=explicit --filter="default.events" --max-deliver=5 --defaults
```

---

The standalone sandbox is unauthenticated and uses one replica; keep it isolated to local development. Use only synthetic test data. Use the pinned native binary if choosing the native workflow. Provision test fixtures before starting the application, and use the same named Stream and Consumer bindings as KIND. For local unauthenticated clients omit username/password options instead of supplying production credentials.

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

KIND uses a smaller storage and compute budget, local NodePorts and a single local Docker host. It validates broker failover and ACL behavior without reproducing managed-cloud AZ, EBS or NLB behavior. Before starting the app, confirm SRE-style setup has completed and all default CRs report Ready. Use the local default credentials only for this cluster.

### Local acceptance checks

- Publish on `default.events` using the approved app identity; confirm JetStream PubAck and pull/ACK using `DEFAULT_STREAM` / `default-consumer`. Use a dedicated test run and synthetic messages.
- Confirm denied administrative calls and foreign subjects using the application identity in KIND.
- Exercise one broker restart via the linked local setup, then verify reconnect, delivery progress, duplicate handling and synchronized replicas before further maintenance.
- Test an unavailable endpoint, missing durable or invalid credential and verify the application becomes unready without creating resources.
- Stop the application and verify in-flight processing/drain behavior; unset local credentials after testing.

Next: configure your SDK connection options per [Client Setup Guide](client-setup.md) and durable pull consumer binding per [Consumer Guide](consumer-guide.md).
