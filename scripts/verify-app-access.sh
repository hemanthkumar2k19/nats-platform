#!/bin/sh
# ==============================================================================
# verify-app-access.sh - Smoke + least-privilege RBAC test for default-app-user
#
# Matches deploy/k8s/nats/dev-values/nats-values.yaml:
#   Account:  DEFAULT
#   User:     default-app-user
#   Secret:   NATS_DEFAULT_APP_PASSWORD (nats-auth-secret[app-password])
#   Stream:   DEFAULT_STREAM
#   Consumer: default-consumer
#
# Ordered Diagnostics (fail-fast on lower-layer issues):
#   Pre-Flight: Tooling/Creds -> TCP Reachability -> AuthN (RTT) -> Stream & Consumer Ready
#   Smoke Test: Core Req/Reply -> JS Publish -> Dedup Publish -> Msg Get -> Pull + ACK
#   Guardrails: Denied Admin/Meta/Server/$SYS/Foreign-Subject checks
#
# Prerequisites:
#   DEFAULT_STREAM and default-consumer must exist (applied via NACK CRDs in
#   deploy/k8s/nack/defaults/ or ./scripts/enable-app-access.sh provision).
#
# Usage:
#   NATS_DEFAULT_APP_PASSWORD=<pwd> ./scripts/verify-app-access.sh
# ==============================================================================
set -eu

DEFAULT_HOST="${NATS_CLIENT_NLB:-127.0.0.1}"
SERVER="${NATS_SERVER:-nats://${DEFAULT_HOST}:4222}"
USER_NAME="default-app-user"
SECRET_NAME="${NATS_AUTH_SECRET:-nats-auth-secret}"
SECRET_NS="${NATS_NAMESPACE:-nats}"
ENV_VAR_NAME="NATS_DEFAULT_APP_PASSWORD"
SECRET_KEY="app-password"

STREAM_NAME="${NATS_STREAM_NAME:-DEFAULT_STREAM}"
CONSUMER_NAME="${NATS_CONSUMER_NAME:-default-consumer}"
EVENT_SUBJECT="${NATS_EVENT_SUBJECT:-default.events}"

CTX_NAME="verify-app-ctx-$$"
REPLY_PID=""
PASSED=0
FAILED=0

cleanup() {
  if [ -n "$REPLY_PID" ]; then
    kill "$REPLY_PID" >/dev/null 2>&1 || true
  fi
  nats context rm "$CTX_NAME" -f >/dev/null 2>&1 || true
}
trap cleanup EXIT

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
  local val="${NATS_DEFAULT_APP_PASSWORD:-}"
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

run_allowed() {
  local label="$1"
  shift
  printf "  %-60s " "$label"
  local out
  if out="$("$@" 2>&1)"; then
    echo "[PASS]"
    PASSED=$((PASSED + 1))
  else
    echo "[FAIL] (Expected allow)"
    echo "    -> $out"
    FAILED=$((FAILED + 1))
  fi
}

run_smoke_required() {
  local label="$1"
  local hint="$2"
  shift 2
  printf "  %-60s " "$label"
  local out
  if out="$("$@" 2>&1)"; then
    echo "[PASS]"
    PASSED=$((PASSED + 1))
  else
    echo "[FAIL] (Smoke step blocked; aborting downstream checks)"
    echo "    -> $out"
    echo "       Hint: $hint"
    FAILED=$((FAILED + 1))
    exit 1
  fi
}

run_denied() {
  local label="$1"
  shift
  printf "  %-60s " "$label"
  local out rc=0
  out="$("$@" 2>&1)" || rc=$?
  # Some nats CLI subcommands (e.g. req, server ping) log async server
  # Permissions Violation errors while still exiting 0 after timeout.
  if echo "$out" | grep -qiE "Permissions Violation|authorization violation|not authorized"; then
    echo "[PASS] (Blocked)"
    PASSED=$((PASSED + 1))
  elif [ "$rc" -eq 0 ]; then
    echo "[FAIL] (Expected deny, succeeded!)"
    echo "    -> $out"
    FAILED=$((FAILED + 1))
  else
    echo "[FAIL] (Unexpected non-auth error)"
    echo "    -> $out"
    FAILED=$((FAILED + 1))
  fi
}

echo "========================================================================"
echo " DEFAULT Account App Smoke + RBAC Verification (${USER_NAME})"
echo " Server: ${SERVER} | Stream: ${STREAM_NAME} | Consumer: ${CONSUMER_NAME}"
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
  --description="Temporary context for verify-app-access.sh" >/dev/null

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

if ! STREAM_OUT="$(nats --context="$CTX_NAME" stream info "$STREAM_NAME" --timeout=4s 2>&1)"; then
  echo "  [FAIL] Layer 3 (JetStream Stream): ${STREAM_NAME} unavailable or unreachable." >&2
  echo "         -> $STREAM_OUT" >&2
  echo "         Hint: Apply deploy/k8s/nack/defaults/ or run ./scripts/enable-app-access.sh provision." >&2
  exit 1
fi
if ! CONS_OUT="$(nats --context="$CTX_NAME" consumer info "$STREAM_NAME" "$CONSUMER_NAME" --timeout=4s 2>&1)"; then
  echo "  [FAIL] Layer 3 (JetStream Consumer): ${CONSUMER_NAME} unavailable on ${STREAM_NAME}." >&2
  echo "         -> $CONS_OUT" >&2
  echo "         Hint: Apply deploy/k8s/nack/defaults/04-default-worker.consumer.yaml or run ./scripts/enable-app-access.sh provision." >&2
  exit 1
fi
echo "  [PASS] Layer 3 (Prerequisites): ${STREAM_NAME} and ${CONSUMER_NAME} ready"
PASSED=$((PASSED + 3))

echo ""
echo "[Section 1] Data-Plane End-to-End Smoke Test (Allowed Operations)"
# Verify core NATS subscribe (default.>) + _INBOX.> reply round-trip.
nats --context="$CTX_NAME" reply "default.verify.ping" "pong" --count=1 >/dev/null 2>&1 &
REPLY_PID=$!
sleep 1
run_smoke_required "1. Core request/reply on default.verify.ping" \
  "Check default.> publish/subscribe and _INBOX.> permissions." \
  nats --context="$CTX_NAME" req "default.verify.ping" "ping" --timeout 2s
wait "$REPLY_PID" 2>/dev/null || true
REPLY_PID=""

run_smoke_required "2. Publish JetStream event to ${EVENT_SUBJECT}" \
  "Check default.> publish ACL and ${STREAM_NAME} Raft leader availability." \
  nats --context="$CTX_NAME" pub "$EVENT_SUBJECT" '{"event":"verify-app-access"}'
run_allowed "3. Publish deduplicated event (Nats-Msg-Id)" \
  nats --context="$CTX_NAME" pub "$EVENT_SUBJECT" '{"event":"verify-dedup"}' \
    -H "Nats-Msg-Id:app-verify-dedup-$$"
run_allowed "4. Fetch last message (${STREAM_NAME}.MSG.GET)" \
  nats --context="$CTX_NAME" req "\$JS.API.STREAM.MSG.GET.${STREAM_NAME}" \
    "{\"last_by_subj\":\"${EVENT_SUBJECT}\"}" --timeout 2s
run_smoke_required "5. Pull + explicit ACK from ${CONSUMER_NAME}" \
  "Check \$JS.API.CONSUMER.MSG.NEXT and \$JS.ACK.${STREAM_NAME}.${CONSUMER_NAME}.> ACLs." \
  nats --context="$CTX_NAME" consumer next "$STREAM_NAME" "$CONSUMER_NAME" --ack --count 1

echo ""
echo "[Section 2] Denied Guardrail Operations (RBAC Verification)"
run_denied "6. Account info (\$JS.API.INFO / ACCOUNT)" \
  nats --context="$CTX_NAME" account info
run_denied "7. List streams (\$JS.API.STREAM.LIST)" \
  nats --context="$CTX_NAME" stream ls
run_denied "8. Create stream (\$JS.API.STREAM.CREATE.>)" \
  nats --context="$CTX_NAME" stream add APP_ROGUE_STREAM \
    --subjects="default.rogue.*" --storage=file --replicas=1 --defaults
run_denied "9. Update stream (\$JS.API.STREAM.UPDATE.>)" \
  nats --context="$CTX_NAME" stream edit "$STREAM_NAME" --max-msgs=100 -f
run_denied "10. Purge stream (\$JS.API.STREAM.PURGE.>)" \
  nats --context="$CTX_NAME" stream purge "$STREAM_NAME" -f
run_denied "11. Delete single message (\$JS.API.STREAM.MSG.DELETE.>)" \
  nats --context="$CTX_NAME" stream rmm "$STREAM_NAME" 1 -f
run_denied "12. Delete stream (\$JS.API.STREAM.DELETE.>)" \
  nats --context="$CTX_NAME" stream rm "$STREAM_NAME" -f
run_denied "13. Create consumer (\$JS.API.CONSUMER.CREATE.>)" \
  nats --context="$CTX_NAME" consumer add "$STREAM_NAME" rogue-consumer \
    --pull --deliver=all --ack=explicit --defaults
run_denied "14. List consumers (\$JS.API.CONSUMER.LIST.>)" \
  nats --context="$CTX_NAME" consumer ls "$STREAM_NAME"
run_denied "15. Delete consumer (\$JS.API.CONSUMER.DELETE.>)" \
  nats --context="$CTX_NAME" consumer rm "$STREAM_NAME" "$CONSUMER_NAME" -f
run_denied "16. Stream leader stepdown (\$JS.API.*.LEADER.STEPDOWN.>)" \
  nats --context="$CTX_NAME" req "\$JS.API.STREAM.LEADER.STEPDOWN.${STREAM_NAME}" '' --timeout 2s
run_denied "17. Cluster meta stepdown (\$JS.API.META.>)" \
  nats --context="$CTX_NAME" req '$JS.API.META.LEADER.STEPDOWN' '' --timeout 2s
run_denied "18. Server admin API (\$JS.API.SERVER.>)" \
  nats --context="$CTX_NAME" req '$JS.API.SERVER.PING' '' --timeout 2s
run_denied "19. System account ping (\$SYS.>)" \
  nats --context="$CTX_NAME" server ping
run_denied "20. Publish outside default.> (orders.created)" \
  nats --context="$CTX_NAME" pub "orders.created" "blocked-subject"

echo ""
echo "========================================================================"
echo " SUMMARY: Passed=${PASSED} | Failed=${FAILED}"
echo "========================================================================"

if [ "$FAILED" -gt 0 ]; then
  exit 1
fi
