# Enterprise Messaging Platform

## Payment demo prerequisites

| Resource | DEV | Local |
| --- | --- | --- |
| Account | DEFAULT | Same |
| User | default-app-user | Same |
| Stream / subjects | DEFAULT_STREAM / default.* | Same |
| Core subject | default.payment.request | Same |
| JetStream subject | default.events | Same |
| Consumer | default-consumer, filter default.events | Same |
| Stream | File, limits, discard old, 72h, 10,000 messages, 256 MiB | Same |
| Replicas | 3 | 1 |
| Account JetStream quota | 0 memory, 180 GB file, 10 streams, 50 consumers | Same |
| Consumer policy | Pull, deliver all, explicit ACK, 30s ACK wait, 5 deliveries | Same |

DEV already has these resources provisioned. The following steps are for local functional testing.

## Local setup

Copy [the environment template](deploy/local/.env.example) to `deploy/local/.env` and fill in the three local passwords. The [NATS configuration](deploy/local/nats.conf) uses these usernames and passwords, with the DEV account quotas and permissions.

```sh
cp deploy/local/.env.example deploy/local/.env
```

### 1. Start NATS

```sh
set -a
. deploy/local/.env
set +a
nats-server -t -c deploy/local/nats.conf
nats-server -c deploy/local/nats.conf
```

### 2. Create the stream and consumer

In another terminal, use the platform user to provision resources:

```sh
set -a
. deploy/local/.env
set +a
export NATS_URL=nats://127.0.0.1:4222
export NATS_USER="$NATS_DEFAULT_PLATFORM_USER"
export NATS_PASSWORD="$NATS_DEFAULT_PLATFORM_PASSWORD"

nats --no-context stream add DEFAULT_STREAM \
  --subjects 'default.*' --storage file --retention limits --discard old \
  --replicas 1 --max-age 72h --max-msgs 10000 --max-bytes 268435456 --defaults

nats --no-context consumer add DEFAULT_STREAM default-consumer \
  --filter default.events --pull --deliver all --ack explicit \
  --wait 30s --max-deliver 5 --defaults
```

Verify access as the application user:

```sh
export NATS_USER="$NATS_AUTH_USER"
export NATS_PASSWORD="$NATS_DEFAULT_APP_PASSWORD"
nats --no-context stream info DEFAULT_STREAM
nats --no-context consumer info DEFAULT_STREAM default-consumer
```

### 3. Start the applications

See [Payment messaging demo](docs/payment-demo.md) for the application startup and HTTP requests.

## Kubernetes deployment

See [Payment demo deployment](deploy/README.md) for local binary builds, runtime images, and Kubernetes manifests.
