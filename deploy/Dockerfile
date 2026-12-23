# Build locally from the repository root using the Go version in services/go.mod.
# TARGETARCH must match the Kubernetes node architecture (amd64 or arm64).
# Cross-platform image builds require emulation for the apk RUN instruction.
#
# export TARGETARCH=amd64
# mkdir -p deploy/bin
# (
#   cd services
#   CGO_ENABLED=0 GOOS=linux GOARCH="$TARGETARCH" go build -trimpath -o ../deploy/bin/payment-service ./cmd/payment-service
#   CGO_ENABLED=0 GOOS=linux GOARCH="$TARGETARCH" go build -trimpath -o ../deploy/bin/payment-worker ./cmd/payment-worker
# )
#
# Replace IMAGE_REPO and both image references in deploy/k8s/deployment.yaml.
# export IMAGE_REPO=registry.example.com/emp
# podman build --platform "linux/$TARGETARCH" -f deploy/Dockerfile --build-arg BINARY=payment-service -t "$IMAGE_REPO/payment-service:demo" deploy/bin
# podman build --platform "linux/$TARGETARCH" -f deploy/Dockerfile --build-arg BINARY=payment-worker -t "$IMAGE_REPO/payment-worker:demo" deploy/bin
# podman push "$IMAGE_REPO/payment-service:demo"
# podman push "$IMAGE_REPO/payment-worker:demo"

FROM docker.io/library/golang:1.27-alpine

RUN apk add --no-cache curl

ARG BINARY
ENV HOME=/tmp GOPATH=/tmp/go GOCACHE=/tmp/go-cache
WORKDIR /app
COPY --chmod=0555 ${BINARY} /app/payment
USER 65532:65532
ENTRYPOINT ["/app/payment"]
