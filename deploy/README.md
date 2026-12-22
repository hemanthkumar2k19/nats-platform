# Payment demo deployment

## 1. Build the binaries locally

From the repository root, use the Go toolchain specified in `services/go.mod`. Set the target architecture to match the Kubernetes nodes (`amd64` or `arm64`).

```sh
export TARGETARCH=amd64
mkdir -p deploy/bin
(
  cd services
  CGO_ENABLED=0 GOOS=linux GOARCH="$TARGETARCH" go build -trimpath -o ../deploy/bin/payment-service ./cmd/payment-service
  CGO_ENABLED=0 GOOS=linux GOARCH="$TARGETARCH" go build -trimpath -o ../deploy/bin/payment-worker ./cmd/payment-worker
)
```

## 2. Build and push the runtime images

Replace `registry.example.com/emp` with your image repository in both the commands and [deployment.yaml](k8s/deployment.yaml). The single-stage Dockerfile uses the official Alpine-based Go 1.27 image, adds curl, and copies the prebuilt Linux binary. Both tools are available for in-pod testing. The build context is `deploy/bin`, containing only local binaries. The deployments provide writable temporary storage for Go tooling.

```sh
export IMAGE_REPO=registry.example.com/emp

docker build --platform "linux/$TARGETARCH" -f deploy/Dockerfile \
  --build-arg BINARY=payment-service -t "$IMAGE_REPO/payment-service:demo" deploy/bin
docker build --platform "linux/$TARGETARCH" -f deploy/Dockerfile \
  --build-arg BINARY=payment-worker -t "$IMAGE_REPO/payment-worker:demo" deploy/bin

docker push "$IMAGE_REPO/payment-service:demo"
docker push "$IMAGE_REPO/payment-worker:demo"
```

## 3. Deploy to the existing Kubernetes cluster

The manifest assumes:

- The `DEFAULT_STREAM` and `default-consumer` are already provisioned in the DEFAULT account.
- Both deployments run in the `nats` namespace, where the existing `nats-auth-secret` Secret has the `app-password` key.
- The NATS client endpoint is `nats://nats:4222`. Update `NATS_SERVERS` in the ConfigMap if the cluster endpoint differs.
- The cluster can pull images from the selected registry. Configure the existing namespace's image-pull access if required.

The payment service exposes its HTTP API through a ClusterIP Service on port 8080; the worker connects directly to NATS. The worker uses one replica with Recreate updates to avoid overlapping Core subscriptions. The termination grace periods accommodate application shutdown and the default 30-second NATS drain timeout.

```sh
kubectl -n nats apply -f deploy/k8s/deployment.yaml
kubectl -n nats rollout status deployment/payment-service
kubectl -n nats rollout status deployment/payment-worker
kubectl -n nats port-forward svc/payment-service 8080:8080
```

With port-forwarding running in a separate terminal, wait for the `Payment worker ready` log, then run the HTTP requests from [the payment demo](../docs/payment-demo.md). Inspect both service logs:

```sh
kubectl -n nats logs deployment/payment-service
kubectl -n nats logs deployment/payment-worker
```

Verify that Go and curl are available in a running pod:

```sh
kubectl -n nats exec deployment/payment-worker -- go version
kubectl -n nats exec deployment/payment-worker -- curl --version
```
