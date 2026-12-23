# Enterprise Messaging Platform

## Payment demo prerequisites

| Resource | Value |
| --- | --- |
| Account | DEFAULT |
| User | default-app-user |
| Stream / subjects | DEFAULT_STREAM / default.* |
| Core subject | default.payment.request |
| JetStream subject | default.events |
| Consumer | default-consumer, filter default.events |
| Stream | File, limits, discard old, 72h, 10,000 messages, 256 MiB |
| Replicas | 3 |
| Account JetStream quota | 0 memory, 180 GB file, 10 streams, 50 consumers |
| Consumer policy | Pull, deliver all, explicit ACK, 30s ACK wait, 5 deliveries |

The demo connects to an existing NATS deployment with these resources provisioned. Supply the NATS endpoint and application credentials through the environment.

See [Payment messaging demo](docs/payment-demo.md) for application startup and HTTP verification.

## Kubernetes deployment

See [Payment demo deployment](deploy/README.md) for local binary builds, runtime images, and Kubernetes manifests.
