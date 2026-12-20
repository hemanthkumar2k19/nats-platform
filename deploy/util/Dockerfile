# Lightweight in-cluster NATS CLI validation utility container based on nats-box.
# Note: Build from repository root so scripts/ is copied into /scripts/.
#
# Build Guide (arm64 vs amd64):
#   1. Local Apple Silicon Mac (arm64 - e.g. local KIND):
#        docker build --platform linux/arm64 -f deploy/util/Dockerfile -t <registry>/nats-util:0.5.1-r1 .
#
#   2. AWS EKS / x86_64 Linux (amd64):
#        docker buildx build --platform linux/amd64 -f deploy/util/Dockerfile -t <registry>/nats-util:0.5.1-r1 --push .
#
#   3. Multi-arch manifest (both amd64 + arm64 in Quay/ECR):
#        (Enable Docker Desktop "Use containerd for pulling and storing images"
#         on corporate TLS networks so BuildKit trusts your Mac proxy/Quay CAs.)
#        docker buildx build --platform linux/amd64,linux/arm64 -f deploy/util/Dockerfile -t <registry>/nats-util:0.5.1-r1 --push .
#
#   4. Use a Quay-mirrored nats-box base image (zero external internet downloads):
#        --build-arg NATS_BOX_IMAGE=<quay-registry>/natsio/nats-box:0.20.2
FROM natsio/nats-box:0.20.2

COPY --chmod=0755 scripts/ /scripts/

# Writable /tmp allows nats context save/rm under readOnlyRootFilesystem.
ENV HOME=/tmp \
    XDG_CONFIG_HOME=/tmp \
    PATH="/scripts:${PATH}"

WORKDIR /scripts
USER 1000
ENTRYPOINT []
CMD ["sh", "-c", "trap 'exit 0' TERM INT; while :; do sleep 3600 & wait $!; done"]
