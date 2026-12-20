#!/bin/sh
# ==============================================================================
# verify-platform-access.sh - Smoke + RBAC test for default-platform-user
#
# Matches deploy/k8s/nats/dev-values/nats-values.yaml:
#   Account: DEFAULT
#   User:    default-platform-user
#   Secret:  NATS_DEFAULT_PLATFORM_PASSWORD (nats-auth-secret[platform-password])
#
# Ordered Diagnostics (fail-fast on lower-layer issues):
#   Pre-Flight: Tooling/Creds -> TCP Reachability -> AuthN (RTT) -> JS Account API
#   Smoke Test: Temp Stream Create -> Info -> Edit -> Publish -> Msg Get -> Consumer Create/Info
#   Guardrails: Denied APIs ($JS.API.ACCOUNT.PURGE, MSG.DELETE, META, SERVER, $SYS, orders.>)
#   Cleanup:    Purge & delete isolated temp stream (DEFAULT_STREAM left untouched)
#
# Usage:
#   Use only an approved disposable DEFAULT account and test cluster.
#   NATS_VERIFY_DISPOSABLE=1 NATS_DEFAULT_PLATFORM_PASSWORD=<pwd> ./scripts/verify-platform-access.sh
# ==============================================================================
set -eu

if [ "${NATS_VERIFY_DISPOSABLE:-0}" != 1 ]; then
  echo '[FAIL] Confirm an approved disposable DEFAULT test environment with NATS_VERIFY_DISPOSABLE=1.' >&2
  exit 1
fi

DEFAULT_HOST="${NATS_CLIENT_NLB:-127.0.0.1}"
SERVER="${NATS_SERVER:-nats://${DEFAULT_HOST}:4222}"
USER_NAME="default-platform-user"
SECRET_NAME="${NATS_AUTH_SECRET:-nats-auth-secret}"
SECRET_NS="${NATS_NAMESPACE:-nats}"
ENV_VAR_NAME="NATS_DEFAULT_PLATFORM_PASSWORD"
SECRET_KEY="platform-password"
REPLICAS="${NATS_REPLICAS:-3}"

TEST_ID="$(date +%s)-$$"
TEST_STREAM="PLATFORM_VERIFY_${TEST_ID}"
TEST_SUBJECT="default.platform-verify.${TEST_ID}"
TEST_CONSUMER="platform-verify-consumer"
STREAM_CREATED=0

CTX_NAME="verify-platform-ctx-$$"
PASSED=0
FAILED=0

cleanup() {
  if [ "$STREAM_CREATED" -eq 1 ]; then
    nats --context="$CTX_NAME" stream rm "$TEST_STREAM" -f >/dev/null 2>&1 || \
      echo "[WARN] Inspect temporary Stream ${TEST_STREAM} for cleanup." >&2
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
  if echo "$out" | grep -qiE 'Permissions Violation|not authorized' &&
    ! echo "$out" | grep -qi 'Authorization Violation'; then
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
echo " DEFAULT Account Platform Smoke + RBAC Verification (${USER_NAME})"
echo " Server: ${SERVER} | Replicas: ${REPLICAS}"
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
  --description="Temporary context for verify-platform-access.sh" >/dev/null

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
  echo "  [FAIL] Layer 3 (JetStream Readiness): account info failed before stream tests." >&2
  echo "         -> $JS_OUT" >&2
  echo "         Hint: Check JetStream enabled in DEFAULT, Raft meta leader, and server logs." >&2
  exit 1
fi
echo "  [PASS] Layer 3 (JetStream Readiness): JetStream API responsive (\$JS.API.INFO)"
PASSED=$((PASSED + 3))

echo ""
echo "[Section 1] Control-Plane Smoke Test (Temp Stream -> Msg -> Consumer)"
run_smoke_required "1. Create temp stream (${TEST_STREAM}, R=${REPLICAS})" \
  "Check RBAC (\$JS.API.STREAM.CREATE.>), JetStream storage quota, or set NATS_REPLICAS=1 on 1-node setups." \
  nats --context="$CTX_NAME" stream add "$TEST_STREAM" \
    --subjects="$TEST_SUBJECT" \
    --storage=file \
    --replicas="$REPLICAS" \
    --retention=limits \
    --max-age=1h \
    --max-msgs=100 \
    --max-bytes=10MiB \
    --discard=old \
    --no-allow-rollup \
    --no-deny-delete \
    --no-deny-purge \
    --defaults
STREAM_CREATED=1
run_allowed "2. Stream info (${TEST_STREAM})" \
  nats --context="$CTX_NAME" stream info "$TEST_STREAM"
run_allowed "3. List streams (\$JS.API.STREAM.LIST)" \
  nats --context="$CTX_NAME" stream ls
run_allowed "4. Update stream config (--max-msgs=200)" \
  nats --context="$CTX_NAME" stream edit "$TEST_STREAM" --max-msgs=200 -f
run_smoke_required "5. Publish smoke payload to ${TEST_SUBJECT}" \
  "Check default.> publish permission or stream Raft write quorum." \
  nats --context="$CTX_NAME" pub "$TEST_SUBJECT" "platform-verify-payload" --jetstream
run_allowed "6. Read stored message (\$JS.API.STREAM.MSG.GET)" \
  nats --context="$CTX_NAME" req "\$JS.API.STREAM.MSG.GET.${TEST_STREAM}" \
    "{\"last_by_subj\":\"${TEST_SUBJECT}\"}" --timeout 2s
run_smoke_required "7. Create durable pull consumer (${TEST_CONSUMER})" \
  "Check \$JS.API.CONSUMER.CREATE.> permission or stream quorum." \
  nats --context="$CTX_NAME" consumer add "$TEST_STREAM" "$TEST_CONSUMER" \
    --pull \
    --filter="$TEST_SUBJECT" \
    --deliver=all \
    --ack=explicit \
    --wait=30s \
    --max-deliver=5 \
    --replay=instant \
    --defaults
run_allowed "8. Consumer info (${TEST_CONSUMER})" \
  nats --context="$CTX_NAME" consumer info "$TEST_STREAM" "$TEST_CONSUMER"
run_allowed "9. List consumers (\$JS.API.CONSUMER.LIST)" \
  nats --context="$CTX_NAME" consumer ls "$TEST_STREAM"

echo ""
echo "[Section 2] Denied Guardrail Operations (RBAC Verification)"
run_denied "10. Account purge (\$JS.API.ACCOUNT.PURGE)" \
  nats --context="$CTX_NAME" req '$JS.API.ACCOUNT.PURGE' '' --timeout 2s
run_denied "11. Single msg delete (\$JS.API.STREAM.MSG.DELETE.>)" \
  nats --context="$CTX_NAME" stream rmm "$TEST_STREAM" 1 -f
run_denied "12. Cluster meta stepdown (\$JS.API.META.>)" \
  nats --context="$CTX_NAME" req '$JS.API.META.LEADER.STEPDOWN' '' --timeout 2s
run_denied "13. Server admin API (\$JS.API.SERVER.>)" \
  nats --context="$CTX_NAME" req '$JS.API.SERVER.PING' '' --timeout 2s
run_denied "14. System account ping (\$SYS.>)" \
  nats --context="$CTX_NAME" server ping
run_denied "15. Publish outside default.> (orders.created)" \
  nats --context="$CTX_NAME" pub "orders.created" "blocked-subject"

echo ""
echo "[Section 3] Cleanup"
run_allowed "16. Purge temp stream (${TEST_STREAM})" \
  nats --context="$CTX_NAME" stream purge "$TEST_STREAM" -f
run_allowed "17. Delete temp consumer (${TEST_CONSUMER})" \
  nats --context="$CTX_NAME" consumer rm "$TEST_STREAM" "$TEST_CONSUMER" -f
run_smoke_required "18. Delete temp stream (${TEST_STREAM})" \
  "Inspect and clean up the temporary Stream if deletion fails." \
  nats --context="$CTX_NAME" stream rm "$TEST_STREAM" -f
STREAM_CREATED=0

echo ""
echo "========================================================================"
echo " SUMMARY: Passed=${PASSED} | Failed=${FAILED}"
echo "========================================================================"

if [ "$FAILED" -gt 0 ]; then
  exit 1
fi
