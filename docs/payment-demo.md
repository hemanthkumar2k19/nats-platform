# Payment messaging demo (PoV)

The payment service accepts a payment request over HTTP and submits it for asynchronous processing. The payment worker logs simulated processing. Both paths use the application account credentials.

| Endpoint | Subject | Delivery |
| --- | --- | --- |
| POST /api/v1/payment | default.payment.request | Core publish and live subscription |
| POST /api/v1/payment/js | default.events | JetStream publish, durable pull consumption and explicit ACK |

The HTTP response uses status 202 and paymentStatus pending. The JetStream response also includes the stream and sequence from the PubAck. Core flush confirms a server round trip, without a delivery or persistence acknowledgement. The worker logs successful simulated processing and sends an ACK only for valid JetStream payment requests. Invalid messages remain unacknowledged and follow the provisioned consumer's redelivery policy.

## Prerequisites

- Use the disposable DEFAULT account and application credentials in both environments.
- DEFAULT_STREAM captures default.* with file storage, limits retention, discard old, 72h, 10,000 messages, and 256 MiB limits.
- default-consumer is a durable pull consumer filtered to default.events, with deliver all, explicit ACK, 30s ACK wait, and 5 delivery attempts.
- The Core subject default.payment.request has three tokens, so the default.* stream does not capture it. Both subjects are permitted by the default.> grant.
- Use a consumer with no unrelated application traffic or pending messages.

For local resources, follow the [local setup](../README.md). Development uses the provisioned resources directly. Account membership comes from the server's user-to-account mapping. The applications send the username and password via NATS authentication.

The service and worker define subject, stream, and consumer constants in their respective main.go files. Update both entry points if these resources change.

## Manual validation

From the repository root, load the local server credentials in each application terminal and run:

```sh
set -a
. deploy/local/.env
set +a
export NATS_SERVERS=nats://127.0.0.1:4222
export NATS_AUTH_METHOD=user_password
cd services
```

For development, supply NATS_SERVERS and NATS_DEFAULT_APP_PASSWORD from the environment in place of the local settings. Username and authentication method default to default-app-user and user_password. The legacy NATS_AUTH_PASSWORD variable is accepted when NATS_DEFAULT_APP_PASSWORD is empty or absent. See services/.env.example for connection options.

Build and start the worker:

```sh
go build ./...
go run ./cmd/payment-worker
```

Start the publisher in another terminal:

```sh
go run ./cmd/payment-service
```

Submit a Core payment with the worker online:

```sh
curl -isS -X POST http://localhost:8080/api/v1/payment \
  -H 'Content-Type: application/json' \
  -d '{"correlationId":"pay-001","operation":"authorize","data":{"orderId":"ord-001","amount":25,"currency":"USD"}}'
```

Submit a JetStream payment:

```sh
curl -isS -X POST http://localhost:8080/api/v1/payment/js \
  -H 'Content-Type: application/json' \
  -d '{"correlationId":"pay-002","operation":"authorize","data":{"orderId":"ord-002","amount":25,"currency":"USD"}}'
```

Expect HTTP 202 with a pending payment, and stream and sequence on the JetStream response. Check the worker logs for the matching correlation IDs and the JetStream ACK. Using the application endpoint and credentials, inspect the consumer to verify its ACK floor reaches that sequence:

```sh
NATS_PASSWORD="$NATS_DEFAULT_APP_PASSWORD" nats --no-context \
  --server "$NATS_SERVERS" --user "${NATS_AUTH_USER:-default-app-user}" consumer info DEFAULT_STREAM default-consumer
```

Repeat the JetStream request with the worker stopped, then restart it to observe durable delivery. Stop both services with SIGINT to verify graceful shutdown. A malformed or incomplete payment request should return HTTP 400.

Payment execution and idempotency are simulated/deferred. The existing stream and consumer policies determine actual retention and redelivery behavior. The demo deliberately uses a floating-point amount from the existing request model; real payment processing requires monetary precision and durable business state.
