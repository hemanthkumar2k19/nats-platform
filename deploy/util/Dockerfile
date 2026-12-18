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
#        (On corporate TLS networks, enable Docker Desktop's "Use containerd for
#         pulling and storing images" instead of buildx create so BuildKit inherits
#         your Mac's trusted corporate/Quay CAs.)
#        docker buildx build --platform linux/amd64,linux/arm64 -f deploy/util/Dockerfile -t <registry>/nats-util:0.5.1 --push .
#
#   4. Promote a newer NATS CLI tag or use an internal mirror:
#        --build-arg NATS_CLI_VERSION=0.5.2
#        --build-arg NATS_CLI_BASE_URL=https://<internal-mirror>/natscli
FROM alpine:3.21

ARG TARGETARCH
ARG NATS_CLI_VERSION=0.5.1
ARG NATS_CLI_BASE_URL=https://github.com/nats-io/natscli/releases/download

RUN apk add --no-cache bash netcat-openbsd ca-certificates curl jq unzip \
    && ARCH="${TARGETARCH:-$(uname -m | sed 's/x86_64/amd64/;s/aarch64/arm64/')}" \
    && curl -fsSL "${NATS_CLI_BASE_URL}/v${NATS_CLI_VERSION}/nats-${NATS_CLI_VERSION}-linux-${ARCH}.zip" -o /tmp/nats.zip \
    && unzip -q /tmp/nats.zip -d /tmp/nats-extract \
    && install -m 0755 "$(find /tmp/nats-extract -name nats -type f | head -n 1)" /usr/local/bin/nats \
    && apk del --no-cache unzip \
    && rm -rf /tmp/nats.zip /tmp/nats-extract \
    && addgroup -g 1000 -S nats \
    && adduser -u 1000 -S -G nats -h /home/nats nats

COPY --chmod=0755 scripts/ /scripts/

# Writable /tmp allows nats context save/rm under readOnlyRootFilesystem.
ENV HOME=/tmp \
    XDG_CONFIG_HOME=/tmp \
    PATH="/scripts:${PATH}"

WORKDIR /scripts
USER 1000
CMD ["sh", "-c", "trap 'exit 0' TERM INT; while :; do sleep 3600 & wait $!; done"]
