# Payment demo deployment

- [Dockerfile](Dockerfile) contains local Go binary build and Podman image build/push commands.
- [Kubernetes manifest](k8s/deployment.yaml) contains deployment and validation commands for the existing cluster.
- [Payment demo](../docs/payment-demo.md) contains the HTTP verification requests.

The runtime images include Go and curl. Both services receive NATS configuration directly through environment variables, including the existing application Secret. Temporary files use the ephemeral container filesystem.
