# Lightweight in-cluster NATS CLI + Bash validation utility container.
# Note: Build from repository root so scripts/ is copied into /scripts/.
#
# Build Guide (arm64 vs amd64):
#   1. Local Apple Silicon Mac (arm64 - e.g. local KIND):
#        docker build --platform linux/arm64 -f deploy/util/Dockerfile -t <registry>/nats-util:0.5.1 .
#
#   2. AWS EKS / x86_64 Linux (amd64):
#        docker buildx build --platform linux/amd64 -f deploy/util/Dockerfile -t <registry>/nats-util:0.5.1 --push .
#
#   3. Multi-arch manifest (both amd64 + arm64 in Quay/ECR):
#        docker buildx create --name multiarch --use   # once per machine
#        docker buildx build --platform linux/amd64,linux/arm64 -f deploy/util/Dockerfile -t <registry>/nats-util:0.5.1 --push .
#
#   4. Promote a newer NATS CLI tag:
#        add --build-arg NATS_CLI_VERSION=v0.5.2
FROM golang:alpine AS builder
ARG NATS_CLI_VERSION=v0.5.1
RUN CGO_ENABLED=0 go install github.com/nats-io/natscli/nats@${NATS_CLI_VERSION}

FROM alpine:3.21
RUN apk add --no-cache bash netcat-openbsd ca-certificates curl jq \
    && addgroup -g 1000 -S nats \
    && adduser -u 1000 -S -G nats -h /home/nats nats

COPY --from=builder /go/bin/nats /usr/local/bin/nats
COPY --chmod=0755 scripts/ /scripts/

# Writable /tmp allows nats context save/rm under readOnlyRootFilesystem.
ENV HOME=/tmp \
    XDG_CONFIG_HOME=/tmp \
    PATH="/scripts:${PATH}"

WORKDIR /scripts
USER 1000
CMD ["sh", "-c", "trap 'exit 0' TERM INT; while :; do sleep 3600 & wait $!; done"]
