#!/bin/sh
# ==============================================================================
# enable-app-access.sh - Pre-flight, provision, and smoke-verify DEFAULT JetStream
#
# Primary Kubernetes NACK CRD provisioning path uses CRDs in:
#   deploy/k8s/nack/defaults/03-default-events.stream.yaml   (DEFAULT_STREAM)
#   deploy/k8s/nack/defaults/04-default-worker.consumer.yaml (default-consumer)
#
# Use this CLI script only for manual or local smoke-test provisioning when
# NACK CRDs are not applied. Runs fail-fast pre-flight checks (tooling -> TCP
# reachability -> AuthN handshake -> JetStream API readiness) before touching
# stream or consumer state.
#
# Usage:
#   NATS_DEFAULT_PLATFORM_PASSWORD=<pwd> ./scripts/enable-app-access.sh [provision|status|cleanup]
#   NATS_SERVER=nats://127.0.0.1:4222 NATS_REPLICAS=3 ./scripts/enable-app-access.sh provision
# ==============================================================================
set -eu

DEFAULT_HOST="${NATS_CLIENT_NLB:-127.0.0.1}"
SERVER="${NATS_SERVER:-nats://${DEFAULT_HOST}:4222}"
USER_NAME="default-platform-user"
SECRET_NAME="${NATS_AUTH_SECRET:-nats-auth-secret}"
SECRET_NS="${NATS_NAMESPACE:-nats}"
ENV_VAR_NAME="NATS_DEFAULT_PLATFORM_PASSWORD"
SECRET_KEY="platform-password"
REPLICAS="${NATS_REPLICAS:-3}"

STREAM_NAME="DEFAULT_STREAM"
STREAM_SUBJECTS="default.*"
CONSUMER_NAME="default-consumer"
CONSUMER_FILTER="default.events"

CTX_NAME="provision-default-ctx-$$"
ACTION="${1:-provision}"

cleanup_ctx() {
  nats context rm "$CTX_NAME" -f >/dev/null 2>&1 || true
}
trap cleanup_ctx EXIT

parse_endpoint() {
  local raw="${SERVER%%,*}"
  raw="${raw#nats://}"
  raw="${raw#tls://}"
  raw="${raw#ws://}"
  raw="${raw#wss://}"
  raw="${raw%%/*}"
  local host="${raw%:*}"
  local port="${raw##*:}"
  if [ "$host" = "$raw" ] || [ -z "$port" ]; then
    port="4222"
  fi
  printf '%s %s' "$host" "$port"
}

check_tcp() {
  local host="$1"
  local port="$2"
  if command -v nc >/dev/null 2>&1; then
    nc -z -w 3 "$host" "$port" >/dev/null 2>&1
    return $?
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c "import socket, sys; socket.create_connection((sys.argv[1], int(sys.argv[2])), timeout=3).close()" "$host" "$port" >/dev/null 2>&1
    return $?
  fi
  return 0
}

resolve_password() {
  local val="${NATS_DEFAULT_PLATFORM_PASSWORD:-}"
  if [ -z "$val" ] && command -v kubectl >/dev/null 2>&1; then
    val="$(kubectl -n "$SECRET_NS" get secret "$SECRET_NAME" \
      -o "jsonpath={.data['${SECRET_KEY}']}" 2>/dev/null | base64 -d 2>/dev/null || true)"
  fi
  if [ -z "$val" ]; then
    echo "[FAIL] Layer 0 (Credentials): ${ENV_VAR_NAME} is not set and could not be read from Secret ${SECRET_NS}/${SECRET_NAME} (key: ${SECRET_KEY})." >&2
    echo "       Hint: Export ${ENV_VAR_NAME} or configure kubectl context access." >&2
    exit 1
  fi
  printf '%s' "$val"
}

case "$ACTION" in
  provision|status|cleanup) ;;
  *)
    echo "Usage: $0 [provision|status|cleanup]" >&2
    exit 1
    ;;
esac

echo "========================================================================"
echo " DEFAULT Account JetStream Helper (${USER_NAME} @ ${SERVER})"
echo " Action: ${ACTION}"
echo "========================================================================"

echo ""
echo "[Pre-Flight] Layered Readiness Checks (fail-fast)"

if ! command -v nats >/dev/null 2>&1; then
  echo "  [FAIL] Layer 0 (Tooling): nats CLI not found in PATH." >&2
  exit 1
fi
PASSWORD="$(resolve_password)"
echo "  [PASS] Layer 0 (Tooling & Credentials): nats CLI + password resolved"

HOST_PORT="$(parse_endpoint)"
HOST="${HOST_PORT% *}"
PORT="${HOST_PORT#* }"
if ! check_tcp "$HOST" "$PORT"; then
  echo "  [FAIL] Layer 1 (Network): TCP connection to ${HOST}:${PORT} failed." >&2
  echo "         Hint: Verify kubectl port-forward, NodePort/LB endpoint, firewall, or DNS." >&2
  exit 1
fi
echo "  [PASS] Layer 1 (Network): TCP ${HOST}:${PORT} reachable"

nats context save "$CTX_NAME" \
  --server="$SERVER" \
  --user="$USER_NAME" \
  --password="$PASSWORD" \
  --description="Temporary context for enable-app-access.sh" >/dev/null

if ! RTT_OUT="$(nats --context="$CTX_NAME" rtt 1 --timeout=3s 2>&1)"; then
  echo "  [FAIL] Layer 2 (AuthN/Protocol): Failed NATS handshake for ${USER_NAME}." >&2
  echo "         -> $RTT_OUT" >&2
  if echo "$RTT_OUT" | grep -qiE "Authorization Violation|authentication"; then
    echo "         Hint: Verify ${ENV_VAR_NAME} matches Secret ${SECRET_NS}/${SECRET_NAME} (${SECRET_KEY})." >&2
  else
    echo "         Hint: Check TLS settings or pod readiness (kubectl get pods -n ${SECRET_NS})." >&2
  fi
  exit 1
fi
echo "  [PASS] Layer 2 (AuthN/Protocol): Connected and authenticated as ${USER_NAME}"

if ! JS_OUT="$(nats --context="$CTX_NAME" account info --timeout=4s 2>&1)"; then
  echo "  [FAIL] Layer 3 (JetStream Readiness): account info failed (server reachable, JetStream unresponsive or denied)." >&2
  echo "         -> $JS_OUT" >&2
  echo "         Hint: Check JetStream enabled status, Raft meta quorum, and NATS server logs." >&2
  exit 1
fi
echo "  [PASS] Layer 3 (JetStream Readiness): JetStream API healthy for DEFAULT account"

echo ""
if [ "$ACTION" = "cleanup" ]; then
  echo "[Cleanup] Removing ${CONSUMER_NAME} and ${STREAM_NAME}..."
  nats --context="$CTX_NAME" consumer rm "$STREAM_NAME" "$CONSUMER_NAME" -f >/dev/null 2>&1 || true
  nats --context="$CTX_NAME" stream rm "$STREAM_NAME" -f >/dev/null 2>&1 || true
  echo "Cleanup complete."
  exit 0
fi

if [ "$ACTION" = "status" ]; then
  echo "[Status] Stream ${STREAM_NAME}:"
  nats --context="$CTX_NAME" stream info "$STREAM_NAME"
  echo ""
  echo "[Status] Consumer ${CONSUMER_NAME}:"
  nats --context="$CTX_NAME" consumer info "$STREAM_NAME" "$CONSUMER_NAME"
  exit 0
fi

echo "[Provision] Step 1/2: Ensuring stream ${STREAM_NAME} (subjects: ${STREAM_SUBJECTS}, replicas: ${REPLICAS})..."
if nats --context="$CTX_NAME" stream info "$STREAM_NAME" >/dev/null 2>&1; then
  echo "            ${STREAM_NAME} already exists (skipping create)."
else
  if ! OUT="$(nats --context="$CTX_NAME" stream add "$STREAM_NAME" \
    --subjects="$STREAM_SUBJECTS" \
    --storage=file \
    --replicas="$REPLICAS" \
    --retention=limits \
    --max-age=72h \
    --max-msgs=10000 \
    --max-bytes=256MiB \
    --discard=old \
    --no-allow-rollup \
    --no-deny-delete \
    --no-deny-purge \
    --defaults 2>&1)"; then
    echo "  [FAIL] Failed to create ${STREAM_NAME}: $OUT" >&2
    echo "         Hint: If cluster has fewer than ${REPLICAS} nodes, set NATS_REPLICAS=1 or check Raft quorum." >&2
    exit 1
  fi
  echo "            Created ${STREAM_NAME}."
fi

echo "[Provision] Step 2/2: Ensuring durable pull consumer ${CONSUMER_NAME} (filter: ${CONSUMER_FILTER})..."
if nats --context="$CTX_NAME" consumer info "$STREAM_NAME" "$CONSUMER_NAME" >/dev/null 2>&1; then
  echo "            ${CONSUMER_NAME} already exists (skipping create)."
else
  if ! OUT="$(nats --context="$CTX_NAME" consumer add "$STREAM_NAME" "$CONSUMER_NAME" \
    --pull \
    --filter="$CONSUMER_FILTER" \
    --deliver=all \
    --ack=explicit \
    --wait=30s \
    --max-deliver=5 \
    --replay=instant \
    --defaults 2>&1)"; then
    echo "  [FAIL] Failed to create ${CONSUMER_NAME}: $OUT" >&2
    exit 1
  fi
  echo "            Created durable pull consumer ${CONSUMER_NAME}."
fi

echo ""
echo "========================================================================"
echo " DEFAULT account resources are ready for ${USER_NAME} / default-app-user."
echo " Next: Run ./scripts/verify-app-access.sh for data-plane Smoke + RBAC checks."
echo "========================================================================"
