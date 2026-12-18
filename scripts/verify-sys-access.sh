#!/bin/sh
# ==============================================================================
# verify-sys-access.sh - Smoke + RBAC test for sys-user ($SYS account)
#
# Matches deploy/k8s/nats/dev-values/nats-values.yaml:
#   Account: $SYS
#   User:    sys-user
#   Secret:  NATS_SYS_PASSWORD (nats-auth-secret[sys-password])
#
# Ordered Diagnostics (fail-fast on lower-layer issues):
#   Pre-Flight: Tooling/Creds -> TCP Reachability -> NATS AuthN (RTT) -> $SYS Ping
#   Smoke Test: Cluster Server List -> JetStream Cluster State -> Accounts/Conns
#   Isolation:  Confirm $SYS has no JetStream tenant stream plane
#
# Usage:
#   NATS_SYS_PASSWORD=<pwd> ./scripts/verify-sys-access.sh
#   NATS_SERVER=nats://127.0.0.1:4222 ./scripts/verify-sys-access.sh
# ==============================================================================
set -eu

DEFAULT_HOST="${NATS_CLIENT_NLB:-127.0.0.1}"
SERVER="${NATS_SERVER:-nats://${DEFAULT_HOST}:4222}"
USER_NAME="sys-user"
SECRET_NAME="${NATS_AUTH_SECRET:-nats-auth-secret}"
SECRET_NS="${NATS_NAMESPACE:-nats}"
ENV_VAR_NAME="NATS_SYS_PASSWORD"
SECRET_KEY="sys-password"

CTX_NAME="verify-sys-ctx-$$"
PASSED=0
FAILED=0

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
  local val="${NATS_SYS_PASSWORD:-}"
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

run_check() {
  local label="$1"
  shift
  printf "  %-60s " "$label"
  local out
  if out="$("$@" 2>&1)"; then
    echo "[PASS]"
    PASSED=$((PASSED + 1))
  else
    echo "[FAIL]"
    echo "    -> $out"
    FAILED=$((FAILED + 1))
  fi
}

run_expected_isolation() {
  local label="$1"
  shift
  printf "  %-60s " "$label"
  local out rc=0
  out="$("$@" 2>&1)" || rc=$?
  if echo "$out" | grep -qiE "JetStream not enabled|Permissions Violation|authorization violation|not authorized"; then
    echo "[PASS] (Isolated)"
    PASSED=$((PASSED + 1))
  elif [ "$rc" -eq 0 ]; then
    echo "[FAIL] (Expected \$SYS JetStream isolation, succeeded!)"
    echo "    -> $out"
    FAILED=$((FAILED + 1))
  else
    echo "[FAIL] (Unexpected error instead of JetStream isolation)"
    echo "    -> $out"
    FAILED=$((FAILED + 1))
  fi
}

echo "========================================================================"
echo " NATS \$SYS Smoke + RBAC Verification (${USER_NAME} @ ${SERVER})"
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
  --description="Temporary context for verify-sys-access.sh" >/dev/null

if ! RTT_OUT="$(nats --context="$CTX_NAME" rtt 1 --timeout=3s 2>&1)"; then
  echo "  [FAIL] Layer 2 (AuthN/Protocol): Failed NATS handshake for ${USER_NAME}." >&2
  echo "         -> $RTT_OUT" >&2
  if echo "$RTT_OUT" | grep -qiE "Authorization Violation|authentication"; then
    echo "         Hint: Verify ${ENV_VAR_NAME} matches Secret ${SECRET_NS}/${SECRET_NAME} (${SECRET_KEY})." >&2
  else
    echo "         Hint: Check TLS configuration or NATS pod readiness (kubectl get pods -n ${SECRET_NS})." >&2
  fi
  exit 1
fi
echo "  [PASS] Layer 2 (AuthN/Protocol): Connected and authenticated as ${USER_NAME}"

if ! PING_OUT="$(nats --context="$CTX_NAME" server ping --timeout=4s 2>&1)"; then
  echo "  [FAIL] Layer 3 (\$SYS Control Plane): server ping failed." >&2
  echo "         -> $PING_OUT" >&2
  echo "         Hint: Verify system_account: \$SYS is configured and sys-user belongs to \$SYS." >&2
  exit 1
fi
echo "  [PASS] Layer 3 (\$SYS Control Plane): \$SYS.REQ.SERVER.PING responded"
PASSED=$((PASSED + 3))

echo ""
echo "[Section 1] Cluster & JetStream Diagnostics (Smoke Checks)"
run_check "1. List servers in cluster" \
  nats --context="$CTX_NAME" server ls
run_check "2. Report JetStream cluster & Raft meta state" \
  nats --context="$CTX_NAME" server report jetstream
run_check "3. Report accounts summary" \
  nats --context="$CTX_NAME" server report accounts
run_check "4. Report active client connections" \
  nats --context="$CTX_NAME" server report connections

echo ""
echo "[Section 2] \$SYS Account Isolation Check"
run_expected_isolation "5. Verify \$SYS has no tenant JetStream streams" \
  nats --context="$CTX_NAME" stream ls

echo ""
echo "========================================================================"
echo " SUMMARY: Passed=${PASSED} | Failed=${FAILED}"
echo "========================================================================"

if [ "$FAILED" -gt 0 ]; then
  exit 1
fi
