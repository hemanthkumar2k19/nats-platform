#!/bin/sh
# NATS developer readiness checks over plaintext TCP (no NATS CLI, jq or Python).
# Required: nc and standard POSIX shell utilities (awk, dd, mkfifo, etc.).
# From the approved Kubernetes context, export the two passwords from
# Secret nats/nats-auth-secret (base64-decoded). Each maps to one NATS user.
# sys-user                 -> sys-password:
# export NATS_SYS_PASSWORD="$(kubectl -n nats get secret nats-auth-secret -o jsonpath='{.data.sys-password}' | base64 -d)"
# default-app-user         -> app-password:
# export NATS_DEFAULT_APP_PASSWORD="$(kubectl -n nats get secret nats-auth-secret -o jsonpath='{.data.app-password}' | base64 -d)"
# Run the exports in the same shell as the script. If kubectl is unavailable
# on the test host, obtain the values through approved credential delivery.
# When variables are unset, the script can also read the Secret via kubectl.
# Run only against an approved disposable DEFAULT sandbox.
set -eu
set -f
export LC_ALL=C

SERVER="${NATS_SERVER:-nats://${NATS_CLIENT_NLB:-127.0.0.1}:4222}"
STREAM="${NATS_STREAM_NAME:-DEFAULT_STREAM}"
CONSUMER="${NATS_CONSUMER_NAME:-default-consumer}"
EVENT_SUBJECT="${NATS_EVENT_SUBJECT:-default.events}"
REPLICAS="${NATS_REPLICAS:-3}"
TIMEOUT="${NATS_TCP_TIMEOUT:-30}"
PULL_EXPIRY_SECONDS=5
SECRET_NS="${NATS_NAMESPACE:-nats}"
SECRET_NAME="${NATS_AUTH_SECRET:-nats-auth-secret}"
PASSED=0
CHECK="Pre-flight"
NC_PID=""
WATCHDOG_PID=""
WORK_DIR=""
PULL_IN_FLIGHT=0
EVENT_UNCONFIRMED=0
CR=$(printf '\r')

fail() {
    printf '[FAIL] %s: %s (passed %s/9)\n' "$CHECK" "$1" "$PASSED" >&2
    exit 1
}

pass() {
    PASSED=$((PASSED + 1))
    printf '[PASS] %s\n' "$CHECK"
}

close_connection() {
    if [ -n "$WATCHDOG_PID" ]; then
        kill "$WATCHDOG_PID" 2>/dev/null || true
        wait "$WATCHDOG_PID" 2>/dev/null || true
        WATCHDOG_PID=""
    fi
    if [ -n "$NC_PID" ]; then
        kill "$NC_PID" 2>/dev/null || true
        wait "$NC_PID" 2>/dev/null || true
        NC_PID=""
        exec 3>&- 4<&-
    fi
}

cleanup() {
    close_connection
    if [ -n "$WORK_DIR" ]; then
        rm -f "$WORK_DIR/input" "$WORK_DIR/output"
        rmdir "$WORK_DIR"
    fi
    if [ "$PULL_IN_FLIGHT" = 1 ]; then
        printf '[INFO] Waiting %ss for the unfinished test pull to expire.\n' "$PULL_EXPIRY_SECONDS" >&2
        sleep "$PULL_EXPIRY_SECONDS"
    fi
    if [ "$EVENT_UNCONFIRMED" = 1 ]; then
        printf '[INFO] Synthetic event %s may remain on %s with ACK unconfirmed.\n' "$TEST_ID" "$STREAM" >&2
    fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
trap 'fail "TCP connection closed while sending a request."' PIPE

[ "${NATS_VERIFY_DISPOSABLE:-0}" = 1 ] || fail 'Set NATS_VERIFY_DISPOSABLE=1 only for an approved disposable DEFAULT test environment.'
for tool in nc awk dd mkfifo mktemp; do
    command -v "$tool" >/dev/null 2>&1 || fail "Required tool unavailable: $tool"
done
case "$SERVER" in
    nats://*) ENDPOINT=${SERVER#nats://} ;;
    *) fail 'Use a plaintext nats://host:port endpoint.' ;;
esac
case "$ENDPOINT" in
    *[!a-zA-Z0-9.:-]*|*:*:*) fail 'Use a single DNS name or IPv4 endpoint.' ;;
esac
HOST=${ENDPOINT%%:*}
PORT=4222
case "$ENDPOINT" in *:*) PORT=${ENDPOINT#*:} ;; esac
[ -n "$HOST" ] || fail 'Missing host.'
for value in "$PORT" "$REPLICAS" "$TIMEOUT"; do
    case "$value" in ''|*[!0-9]*) fail 'Port, replica count and timeout must be positive integers.' ;; esac
    [ "$value" -gt 0 ] 2>/dev/null || fail 'Port, replica count and timeout must be positive integers.'
done
[ "$PORT" -le 65535 ] || fail 'Invalid TCP port.'
for value in "$STREAM" "$CONSUMER"; do
    case "$value" in ''|*[!a-zA-Z0-9_-]*) fail 'Invalid Stream or Consumer name.' ;; esac
done
case "$EVENT_SUBJECT" in
    ''|*[!a-zA-Z0-9_.-]*|.*|*.|*..*) fail 'Use a concrete event subject.' ;;
esac

resolve_password() {
    password=$1
    if [ -z "$password" ] && command -v kubectl >/dev/null 2>&1; then
        password=$(kubectl -n "$SECRET_NS" get secret "$SECRET_NAME" \
            -o "jsonpath={.data['$2']}" 2>/dev/null | base64 -d 2>/dev/null || true)
    fi
    [ -n "$password" ] || fail "Missing credential for $2. Export the corresponding password variable."
    printf '%s' "$password"
}

SYS_PASSWORD=$(resolve_password "${NATS_SYS_PASSWORD:-}" sys-password)
APP_PASSWORD=$(resolve_password "${NATS_DEFAULT_APP_PASSWORD:-}" app-password)
WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/nats-tcp.XXXXXXXX")
mkfifo "$WORK_DIR/input" "$WORK_DIR/output"
TEST_ID="$(date +%s)-$$-${WORK_DIR##*.}"
INBOX="_INBOX.tcp-verify.$TEST_ID"

# Read complete payloads by their advertised byte count, including any CRLFs.
read_bytes() {
    frame_byte_count=$1
    case "$frame_byte_count" in ''|*[!0-9]*) fail 'Invalid protocol frame length.' ;; esac
    [ "$frame_byte_count" -le 10485760 ] || fail 'Unexpectedly large response frame.'
    bytes=$(dd bs=1 count="$frame_byte_count" <&4 2>/dev/null && printf '.') || fail 'Truncated response.'
    bytes=${bytes%.}
    [ "${#bytes}" -eq "$frame_byte_count" ] || fail 'Truncated response.'
}

# Handle server PINGs and INFO updates while waiting for the next useful frame.
read_frame() {
    while IFS= read -r line <&4; do
        case "$line" in *"$CR") line=${line%"$CR"} ;; *) fail 'Invalid protocol line ending.' ;; esac
        case "$line" in
            PING) printf 'PONG\r\n' >&3 ;;
            INFO\ *|+OK) continue ;;
            PONG) FRAME=PONG; return ;;
            -ERR\ *'Permissions Violation'*) fail 'Broker denied subject access.' ;;
            -ERR\ *'Authorization Violation'*) fail 'Broker rejected authentication.' ;;
            -ERR\ *) fail 'Broker returned a protocol error.' ;;
            MSG\ *|HMSG\ *)
                set -- $line
                FRAME=$1
                FRAME_SUBJECT=$2
                FRAME_SID=$3
                shift 3
                FRAME_REPLY=""
                FRAME_HEADERS=""
                case "$FRAME:$#" in
                    MSG:2|HMSG:3) FRAME_REPLY=$1; shift ;;
                esac
                case "$FRAME:$#" in
                    MSG:1) length=$1 ;;
                    HMSG:2)
                        case "$1:$2" in *[!0-9:]*|:*) fail 'Invalid header frame length.' ;; esac
                        [ "$1" -le "$2" ] || fail 'Invalid header frame length.'
                        length=$(($2 - $1))
                        read_bytes "$1"
                        FRAME_HEADERS=$bytes ;;
                    *) fail 'Invalid message frame.' ;;
                esac
                read_bytes "$length"
                FRAME_PAYLOAD=$bytes
                IFS= read -r ending <&4 && [ "$ending" = "$CR" ] || fail 'Invalid payload terminator.'
                return ;;
            *) fail 'Unexpected NATS protocol response.' ;;
        esac
    done
    fail 'Connection closed or TCP timeout. Check endpoint, credentials and broker health.'
}

expect_pong() {
    read_frame
    [ "$FRAME" = PONG ] || fail 'Expected PONG; server rejected the request or returned an unexpected frame.'
}

connect_user() {
    close_connection
    # Encode credentials without putting passwords in command arguments or logs.
    connect_json=$(TCP_USER="$1" TCP_PASSWORD="$2" awk 'BEGIN {
        printf "{\"verbose\":false,\"pedantic\":true,\"echo\":true,\"protocol\":1,\"headers\":true,\"no_responders\":true,\"user\":%s,\"pass\":%s}", quote(ENVIRON["TCP_USER"]), quote(ENVIRON["TCP_PASSWORD"])
    }
    function quote(s, i,c,out) {
        out="\""
        for (i=1;i<=length(s);i++) {
            c=substr(s,i,1)
            if (c=="\\" || c=="\"") out=out "\\" c
            else if (c=="\n") out=out "\\n"
            else if (c=="\r") out=out "\\r"
            else if (c=="\t") out=out "\\t"
            else if (c=="\b") out=out "\\b"
            else if (c=="\f") out=out "\\f"
            else if (c ~ /[[:cntrl:]]/) exit 1
            else out=out c
        }
        return out "\""
    }') || fail 'Credential contains an unsupported control character.'
    nc "$HOST" "$PORT" <"$WORK_DIR/input" >"$WORK_DIR/output" 2>/dev/null &
    NC_PID=$!
    exec 3>"$WORK_DIR/input" 4<"$WORK_DIR/output"
    # Bound each role's entire session even on nc variants without idle timeouts.
    (
        exec 3>&- 4<&-
        sleep "$TIMEOUT" &
        sleep_pid=$!
        trap 'kill "$sleep_pid" 2>/dev/null || true; exit 0' TERM
        wait "$sleep_pid" || exit 0
        kill "$NC_PID" 2>/dev/null || true
    ) >/dev/null 2>&1 &
    WATCHDOG_PID=$!
    IFS= read -r greeting <&4 || fail 'No NATS greeting.'
    case "$greeting" in INFO\ *"$CR") ;; *) fail 'Expected NATS INFO greeting.' ;; esac
    printf 'CONNECT %s\r\nPING\r\n' "$connect_json" >&3
    unset connect_json
    expect_pong
    SID=0
    pass
}

start_request() {
    SID=$((SID + 1))
    REQUEST_SID=$SID
    REQUEST_INBOX="$INBOX.$SID"
    printf 'SUB %s %s\r\nUNSUB %s %s\r\n' "$REQUEST_INBOX" "$SID" "$SID" "$3" >&3
    printf 'PUB %s %s %s\r\n%s\r\n' "$1" "$REQUEST_INBOX" "${#2}" "$2" >&3
}

read_reply() {
    read_frame
    case "$FRAME" in MSG|HMSG) ;; *) fail 'Expected a request reply.' ;; esac
    [ "$FRAME_SID" = "$REQUEST_SID" ] || fail 'Unexpected reply subscription.'
    case "$FRAME_HEADERS" in 'NATS/1.0 '[345]*) fail 'Server returned a request status error.' ;; esac
    [ "$FRAME_SUBJECT" = "${1:-$REQUEST_INBOX}" ] || fail 'Unexpected reply subject.'
}

# Extract scalar fields from the known NATS JSON response schemas.
# Match the complete field name and scalar token, not a substring of a value.
json_field() {
    printf '%s\n' "$1" | awk -v key="$2" '
        { text=text $0 }
        END {
            pattern="\"" key "\"[[:space:]]*:[[:space:]]*"
            if (!match(text, pattern)) exit 1
            rest=substr(text,RSTART+RLENGTH)
            if (!match(rest,/^("([^"\\]|\\.)*"|[0-9]+|true|false|null)[[:space:]]*[,}]/)) exit 1
            value=substr(rest,1,RLENGTH-1)
            sub(/[[:space:]]+$/, "", value)
            print value
        }'
}

require_field() {
    actual=$(json_field "$1" "$2") || fail "Missing response field: $2"
    [ "$actual" = "$3" ] || fail "Unexpected response field: $2"
}

require_success() {
    case "$FRAME_PAYLOAD" in \{*\}) ;; *) fail 'Expected a JSON object response.' ;; esac
    if printf '%s\n' "$FRAME_PAYLOAD" | awk '/"error"[[:space:]]*:[[:space:]]*\{/ { found=1 } END { exit !found }'; then
        fail 'NATS API returned an error.'
    fi
}

request_json() {
    start_request "$1" "$2" 1
    read_reply
    require_success
}

check_servers() {
    start_request "$1" '{}' "$REPLICAS"
    seen=""
    count=0
    while [ "$count" -lt "$REPLICAS" ]; do
        read_reply
        require_success
        server_id=$(json_field "$FRAME_PAYLOAD" id) || fail 'Missing server identity.'
        case "$server_id" in \"?*\") ;; *) fail 'Invalid server identity.' ;; esac
        case " $seen " in *" $server_id "*) fail 'Duplicate server response.' ;; esac
        seen="$seen $server_id"
        if [ "$1" = '$SYS.REQ.SERVER.PING.JSZ' ]; then
            leader=$(json_field "$FRAME_PAYLOAD" leader) || fail 'Missing JetStream meta leader.'
            case "$leader" in \"?*\") ;; *) fail 'JetStream meta leader unavailable.' ;; esac
        fi
        count=$((count + 1))
    done
}

stream_covers_subject() {
    printf '%s\n' "$1" | awk -v subject="$EVENT_SUBJECT" '
        { text=text $0 }
        END {
            if (!match(text, /"subjects"[[:space:]]*:[[:space:]]*\[[^]]*\]/)) exit 1
            patterns=substr(text,RSTART,RLENGTH)
            sub(/^[^[]*\[/,"",patterns)
            subject_count=split(subject,subject_tokens,".")
            while (match(patterns,/"[A-Za-z0-9_.*>-]+"/)) {
                pattern=substr(patterns,RSTART+1,RLENGTH-2)
                patterns=substr(patterns,RSTART+RLENGTH)
                pattern_count=split(pattern,pattern_tokens,".")
                for (i=1;i<=pattern_count && i<=subject_count;i++) {
                    if (pattern_tokens[i]==">" && i==pattern_count) exit 0
                    if (pattern_tokens[i]!="*" && pattern_tokens[i]!=subject_tokens[i]) break
                }
                if (i>pattern_count && pattern_count==subject_count) exit 0
            }
            exit 1
        }'
}

consumer_info() {
    request_json "\$JS.API.CONSUMER.INFO.$STREAM.$CONSUMER" ''
    require_field "$FRAME_PAYLOAD" stream_name "\"$STREAM\""
    require_field "$FRAME_PAYLOAD" name "\"$CONSUMER\""
}

check_consumer_idle() {
    consumer_info
    pending=$(json_field "$FRAME_PAYLOAD" num_pending) || fail 'Missing Consumer response field: num_pending.'
    ack_pending=$(json_field "$FRAME_PAYLOAD" num_ack_pending) || fail 'Missing Consumer response field: num_ack_pending.'
    waiting=$(json_field "$FRAME_PAYLOAD" num_waiting) || fail 'Missing Consumer response field: num_waiting.'
    [ "$pending:$ack_pending:$waiting" = '0:0:0' ] || fail \
        "$STREAM/$CONSUMER is busy (num_pending=$pending, num_ack_pending=$ack_pending, num_waiting=$waiting). Stop test workers, let outstanding pulls expire, and rerun when all counts are zero."
}

printf 'NATS developer readiness: %s (%s expected brokers)\n' "$SERVER" "$REPLICAS"
CHECK='Developer endpoint (System connection)'
connect_user sys-user "$SYS_PASSWORD"
CHECK='Broker and JetStream health'
check_servers '$SYS.REQ.SERVER.PING'
check_servers '$SYS.REQ.SERVER.PING.JSZ'
pass
CHECK='Application authentication'
connect_user default-app-user "$APP_PASSWORD"
CHECK='Application Stream binding'
request_json "\$JS.API.STREAM.INFO.$STREAM" ''
require_field "$FRAME_PAYLOAD" type '"io.nats.jetstream.api.v1.stream_info_response"'
require_field "$FRAME_PAYLOAD" name "\"$STREAM\""
require_field "$FRAME_PAYLOAD" num_replicas "$REPLICAS"
stream_covers_subject "$FRAME_PAYLOAD" || fail 'Event subject is outside the Stream subjects.'
pass
CHECK='Application Consumer binding'
consumer_info
require_field "$FRAME_PAYLOAD" durable_name "\"$CONSUMER\""
require_field "$FRAME_PAYLOAD" filter_subject "\"$EVENT_SUBJECT\""
require_field "$FRAME_PAYLOAD" ack_policy '"explicit"'
deliver_subject=$(json_field "$FRAME_PAYLOAD" deliver_subject || true)
case "$deliver_subject" in ''|'""') ;; *) fail 'Expected a pull Consumer.' ;; esac
pass
CHECK='Test durable is idle'
check_consumer_idle
pass
CHECK='Application JetStream publish'
PAYLOAD="{\"event\":\"verify-tcp-access\",\"id\":\"$TEST_ID\"}"
EVENT_UNCONFIRMED=1
request_json "$EVENT_SUBJECT" "$PAYLOAD"
require_field "$FRAME_PAYLOAD" stream "\"$STREAM\""
SEQ=$(json_field "$FRAME_PAYLOAD" seq) || fail 'Missing PubAck sequence.'
case "$SEQ" in ''|*[!0-9]*) fail 'Invalid PubAck sequence.' ;; esac
[ "$SEQ" -gt 0 ] || fail 'Invalid PubAck sequence.'
pass
CHECK='Application durable pull'
PULL_IN_FLIGHT=1
start_request "\$JS.API.CONSUMER.MSG.NEXT.$STREAM.$CONSUMER" \
    "{\"batch\":1,\"expires\":$((PULL_EXPIRY_SECONDS * 1000000000))}" 1
# JetStream delivers on the inbox subscription ID with the original event subject.
read_reply "$EVENT_SUBJECT"
PULL_IN_FLIGHT=0
[ "$FRAME_PAYLOAD" = "$PAYLOAD" ] || fail 'Unexpected pulled payload; it was left unacknowledged.'
case "$FRAME_REPLY" in "\$JS.ACK.$STREAM.$CONSUMER."*) ;; *) fail 'Unexpected JetStream ACK subject.' ;; esac
pass
CHECK='Application ACK completion'
# Confirm the ACK with a request/reply before checking the durable state.
start_request "$FRAME_REPLY" '+ACK' 1
read_reply
ack_confirmed=0
for attempt in 1 2 3 4 5; do
    consumer_info
    floor=$(printf '%s\n' "$FRAME_PAYLOAD" | awk 'match($0,/"ack_floor"[[:space:]]*:[[:space:]]*\{[^}]*\}/) {print substr($0,RSTART,RLENGTH)}')
    acked=$(json_field "$floor" stream_seq) || fail 'Missing ACK floor.'
    case "$acked" in ''|*[!0-9]*) fail 'Invalid ACK floor.' ;; esac
    if [ "$acked" -ge "$SEQ" ] &&
       [ "$(json_field "$FRAME_PAYLOAD" num_pending)" = 0 ] &&
       [ "$(json_field "$FRAME_PAYLOAD" num_ack_pending)" = 0 ] &&
       [ "$(json_field "$FRAME_PAYLOAD" num_waiting)" = 0 ]; then
        ack_confirmed=1
        break
    fi
    sleep 1
done
[ "$ack_confirmed" = 1 ] || fail 'Consumer ACK floor or pending counts did not converge.'
EVENT_UNCONFIRMED=0
pass
close_connection
printf 'SUMMARY: Passed=%s/9. Synthetic message remains subject to Stream retention.\n' "$PASSED"
