# Client Setup Guide

Common application integration contract for KIND and shared Dev (`nats:2.15.3-alpine`, NACK `0.25.0`). Use the same SDK code in both environments with environment-specific configuration.

---

## 1. Approved SDK Versions (Aligned to NATS Server `2.15.3`)

| Language | Runtime | Pinned SDK | Plaintext Phase 1 Note |
| --- | --- | --- | --- |
| **Go** | Go toolchain supported by the pinned module | `github.com/nats-io/nats.go` `v1.55.0` | **Important (`>= v1.54.0`):** Omit `TLSConfig` / `RootCAsCB`; supplying any TLS config forces TLS and fails plaintext `nats://`. |
| **Java** | Java `17+` | `io.nats:jnats` `2.27.0` | **Important (`>= 2.27.0`):** Omit `sslContext` / `tlsFirst`; supplying an SSL context enforces TLS + hostname verification. |
| **Python** | Python `3.8+` | `nats-py` `2.17.0` | Install plain `nats-py==2.17.0` (no `[nkeys]` extra needed in Phase 1; includes pull-fetch disconnect fixes). |

```bash
# Go
go get github.com/nats-io/nats.go@v1.55.0

# Python
pip install nats-py==2.17.0
```

```xml
<!-- Java (Maven) -->
<dependency>
    <groupId>io.nats</groupId>
    <artifactId>jnats</artifactId>
    <version>2.27.0</version>
</dependency>
```

---

## 2. Endpoints & Authentication Contract

| Configuration | KIND DEFAULT | Shared Dev |
| --- | --- | --- |
| `NATS_SERVERS` | `nats://127.0.0.1:4222` from host | `nats://nats-svc.nats.svc.cluster.local:4222` from pods, or approved internal NLB |
| `NATS_AUTH_USER` / `NATS_AUTH_PASSWORD` | Local `default-app-auth` Secret | Approved DEFAULT or service-specific workload Secret |
| `NATS_CORE_SUBJECT` | `default.verify.ping` | Approved concrete Core subject |
| `NATS_EVENT_SUBJECT` | `default.events` | Approved JetStream publish subject |
| `NATS_STREAM_NAME` | `DEFAULT_STREAM` | Assigned Stream name |
| `NATS_CONSUMER_NAME` | `default-consumer` | Assigned durable name |
| `NATS_INBOX_PREFIX` | `_INBOX` | Approved concrete reply inbox prefix (DEFAULT: `_INBOX`) |
| `NATS_CLIENT_NAME` | Service/instance identifier | Service/pod identifier |

For pods in either cluster, use the Service DNS with the actual cluster domain. KIND and shared Dev both have three brokers, R=3 Streams and `noAdvertise: true`. The Service or NLB selects a backend on reconnect. KIND has smaller storage and compute limits. Standalone local tests use the loopback endpoint, R=1 fixtures and omit the SDK username/password options.

### DEFAULT resource and permission profile

| Provisioned resource | Application contract |
| --- | --- |
| Account `DEFAULT` (`default-account` CR) | `sys-user` handles system operations; `default-platform-user` manages tenant resources via NACK; application uses only `default-app-user` |
| Stream `DEFAULT_STREAM` (`default-stream` CR) | `default.*`; file, R=3, limits retention, discard old; 72h / 10,000 messages / 256MiB |
| Consumer `default-consumer` | Named durable pull on `DEFAULT_STREAM`; filter `default.events`; deliver all, explicit ACK, 30s ACK wait, 5 total delivery attempts |
| Publish/subscribe | `default.>` and `_INBOX.>` (sandbox); Core test subject `default.verify.ping` is outside `default.*` |
| Stream APIs | `$JS.API.STREAM.INFO.DEFAULT_STREAM`, `$JS.API.STREAM.MSG.GET.DEFAULT_STREAM` |
| Consumer APIs | `$JS.API.CONSUMER.INFO.DEFAULT_STREAM.default-consumer`, `$JS.API.CONSUMER.MSG.NEXT.DEFAULT_STREAM.default-consumer`, `$JS.ACK.DEFAULT_STREAM.default-consumer.>` |

Admin APIs, resource discovery, foreign subjects and `$SYS.>` are denied to application users. DEFAULT permits whole-Stream message-get for commissioning. Direct reads are disabled. Ongoing services use their assigned Account, subjects, named bindings and approved point-read permissions. NACK manages resources under the Platform User. Application startup binds to existing resources after SRE confirms readiness.

### Phase 1 Authentication & Secret Mounting

- **Static Username/Password Only:** TLS/mTLS, Tokens, NKeys, and `.creds` JWT files are disabled/deferred in Phase 1.
- **Kubernetes Secrets:** For approved DEFAULT tests, use the `default-app-auth` Secret copied from namespace `nats` to your workload namespace. For onboarded users, SRE delivers `<service>-app-auth` in the approved namespace (`USR-01 F4`). Both use keys `user` and `password`.
- **External Workloads:** Agree the approved secure credential delivery and rotation mechanism with SRE for services running outside Kubernetes.
- **Reply Inboxes:** Set `NATS_INBOX_PREFIX` to the approved concrete prefix without wildcards or a trailing dot. The ACL must allow subscription to `<prefix>.>` for request replies, PubAcks and pulls. Responders need scoped requester inbox publish permissions. DEFAULT uses `_INBOX.>` for smoke tests. Use separate Accounts for confidentiality between teams.
- **Password Rotation (`USR-03`):** Because Phase 1 injects broker passwords via StatefulSet env vars, rotating a password requires SRE to patch Secrets + roll `sts/nats`, followed by restarting affected workload pods to pick up the updated Secret. Agree the reconnect/outage window with SRE and stop affected workloads if required. Resume after SRE confirms broker convergence. Verify new login and application behavior; SRE verifies old credential rejection.

---

Example workload container configuration for the DEFAULT profile (replace with handed-off values for ongoing services):

```yaml
env:
  - name: NATS_SERVERS
    value: "nats://nats-svc.nats.svc.cluster.local:4222"
  - name: NATS_AUTH_USER
    valueFrom:
      secretKeyRef:
        name: default-app-auth
        key: user
  - name: NATS_AUTH_PASSWORD
    valueFrom:
      secretKeyRef:
        name: default-app-auth
        key: password
  - name: NATS_CLIENT_NAME
    valueFrom:
      fieldRef:
        fieldPath: metadata.name
  - name: NATS_INBOX_PREFIX
    value: "_INBOX"
  - name: NATS_CORE_SUBJECT
    value: default.verify.ping
  - name: NATS_EVENT_SUBJECT
    value: default.events
  - name: NATS_STREAM_NAME
    value: DEFAULT_STREAM
  - name: NATS_CONSUMER_NAME
    value: default-consumer
```

Set only the resource identifiers and subjects required by the service. For authenticated environments, validate required configuration before connecting; keep credentials out of source, tickets and logs.

## 3. Platform Client Requirements & Recommended Options

| Option / Env Var | Requirement | Phase 1 Value | Why Platform Requires / Recommends This |
| --- | --- | --- | --- |
| `Servers` (`NATS_SERVERS`) | **Required** | Single NLB / `nats-svc` `:4222` URL | Matches `noAdvertise: true`; avoids unreachable pod IPs |
| `User` / `Password` (`NATS_AUTH_*`) | **Required on shared clusters** | Workload Secret (`user`, `password`) | Only supported Phase 1 AuthN mechanism |
| `TLS` | **Required Off** | Disabled (plaintext `nats://`) | Plaintext VPC boundary in Phase 1 (app-encrypt any PII/PCI) |
| `AllowReconnect` | **Required** | `true` | Required for LDM and staged broker maintenance; verify application recovery |
| `MaxReconnect` | **Recommended** | `-1` (unlimited) | Keeps reconnect attempts running after transient disconnects; authentication failures may still require intervention |
| `ReconnectWait` | **Recommended** | `2s` (add jitter if SDK does not provide it) | Avoids thundering-herd reconnect storms when a broker restarts |
| `RetryOnFailedConnect` | **Recommended** | `true` | Use the SDK-specific initial-connect retry or bounded application retry with backoff |
| `ConnectTimeout` | **Recommended** | `2s - 5s` | Fast connection establishment; broker write deadline is a separate setting |
| `PingInterval` / `MaxPingsOut` | **Recommended** | `30s` / `3` | Detects half-open NLB TCP flows faster than broker default `ping_interval: 2m` |
| `Name` (`NATS_CLIENT_NAME`) | **Recommended** | `<service>-<pod-or-env>` | Identifies your service in broker logs and `$SYS` connection diagnostics |
| `Drain()` / `DrainTimeout` | **Required** | 25s drain timeout within the agreed shutdown budget | Stop new work, complete bounded in-flight processing, then drain and wait; allow sufficient pod termination grace |
| **Connection Singleton & Limits** | **Required** | `1` shared `Conn` per pod; `<= 1 MB` payload | Prevents socket churn and respects broker defaults `max_payload: 1MB` / `max_pending: 64MB` |

---

Keep readiness false until the connection and applicable named resource bindings are ready. During disconnects, pause new work or apply bounded buffering; make readiness reflect inability to serve traffic. Configure timeouts for requests, publishes and pulls. Monitor disconnect/reconnect, async permission errors, slow consumers and terminal connection closure. Connection options are application responsibilities, while the broker enforces authentication, ACLs and payload limits.

## 4. Short Production Connection Snippets

These authenticated fragments apply to both KIND and shared Dev, with imports, validated environment configuration and shutdown hooks supplied by the application. Use the approved inbox prefix in all SDKs. For the unauthenticated standalone sandbox only, omit credential options. Validate runtime compatibility against the pinned SDK's published metadata.

### Go (`nats.go` `v1.55.0`)

```go
opts := []nats.Option{
	nats.Name(os.Getenv("NATS_CLIENT_NAME")),
	nats.UserInfo(os.Getenv("NATS_AUTH_USER"), os.Getenv("NATS_AUTH_PASSWORD")),
	nats.CustomInboxPrefix(os.Getenv("NATS_INBOX_PREFIX")),
	nats.Timeout(5 * time.Second),
	nats.MaxReconnects(-1),
	nats.ReconnectWait(2 * time.Second),
	nats.RetryOnFailedConnect(true),
	nats.PingInterval(30 * time.Second),
	nats.MaxPingsOutstanding(3),
	nats.DrainTimeout(25 * time.Second),
	nats.DisconnectErrHandler(func(_ *nats.Conn, err error) { log.Printf("nats disconnected: %v", err) }),
	nats.ReconnectHandler(func(_ *nats.Conn) { log.Print("nats reconnected") }),
	nats.ClosedHandler(func(_ *nats.Conn) { log.Print("nats connection closed") }),
	nats.ErrorHandler(func(_ *nats.Conn, s *nats.Subscription, err error) { log.Printf("nats async err: %v", err) }),
}
nc, err := nats.Connect(os.Getenv("NATS_SERVERS"), opts...)
if err != nil {
	log.Fatalf("nats connection failed: %v", err)
}
// RetryOnFailedConnect can return while connecting; wait for readiness.
// On SIGTERM: stop producers/workers, call nc.Drain(), check its error,
// then wait for ClosedHandler (bounded by the shutdown deadline).
```

### Java (`jnats` `2.27.0`)

```java
Options opts = Options.builder()
    .server(System.getenv("NATS_SERVERS"))
    .connectionName(System.getenv("NATS_CLIENT_NAME"))
    .userInfo(System.getenv("NATS_AUTH_USER"), System.getenv("NATS_AUTH_PASSWORD"))
    .inboxPrefix(System.getenv("NATS_INBOX_PREFIX"))
    .connectionTimeout(Duration.ofSeconds(5))
    .maxReconnects(-1)
    .reconnectWait(Duration.ofSeconds(2))
    .pingInterval(Duration.ofSeconds(30))
    .maxPingsOut(3)
    .connectionListener((conn, type) -> log.info("nats event: {}", type))
    .errorListener(new ErrorListener() {
        @Override
        public void errorOccurred(Connection conn, String error) {
            log.warn("nats async error: {}", error);
        }
        @Override
        public void exceptionOccurred(Connection conn, Exception error) {
            log.warn("nats client exception", error);
        }
    })
    .build();
Connection nc = Nats.connect(opts);
// Handle initial connect exceptions with bounded retries or fail startup.
// On SIGTERM: stop work, then check the Boolean result of
// nc.drain(Duration.ofSeconds(25)).get(25, TimeUnit.SECONDS).
```

### Python (`nats-py` `2.17.0`)

```python
async def on_disconnect():
    logging.warning("nats disconnected")

async def on_reconnect():
    logging.info("nats reconnected")

async def on_close():
    logging.warning("nats connection closed")

async def on_error(err):
    logging.error("nats async err: %s", err)

nc = await nats.connect(
    servers=[os.environ["NATS_SERVERS"]],
    name=os.environ.get("NATS_CLIENT_NAME", "app-service"),
    user=os.environ["NATS_AUTH_USER"],
    password=os.environ["NATS_AUTH_PASSWORD"],
    inbox_prefix=os.environ["NATS_INBOX_PREFIX"].encode(),
    connect_timeout=5,
    allow_reconnect=True,
    max_reconnect_attempts=-1,
    reconnect_time_wait=2,
    ping_interval=30,
    max_outstanding_pings=3,
    drain_timeout=25,
    closed_cb=on_close,
    disconnected_cb=on_disconnect,
    reconnected_cb=on_reconnect,
    error_cb=on_error,
)
# Handle initial connection failure with bounded retries or fail startup.
# On SIGTERM: stop work, await in-flight handlers, then await nc.drain().
```

## 5. Publishing and Request/Reply

Use `NATS_CORE_SUBJECT` for Core messaging and `NATS_EVENT_SUBJECT` for JetStream publishing. The fragments assume a ready connection, approved `subject`, a byte payload within limits and a stable application event ID. Use the approved queue group for competing Core workers. Responders subscribe to the request subject and publish to its reply inbox.

### Go

```go
// Core NATS: flush confirms protocol processing, not subscriber receipt.
if err := nc.Publish(subject, payload); err != nil {
    return err
}
return nc.FlushTimeout(2 * time.Second)
```

```go
// JetStream: check a server PubAck; retry uncertain outcomes with the same event ID.
js, err := jetstream.New(nc)
if err != nil {
    return err
}
ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
defer cancel()
ack, err := js.Publish(ctx, subject, payload,
    jetstream.WithExpectStream(os.Getenv("NATS_STREAM_NAME")), jetstream.WithMsgID(eventID))
if err != nil {
    return err
}
log.Printf("accepted stream=%s sequence=%d", ack.Stream, ack.Sequence)
return nil
```

### Java

```java
// Core publish, with a bounded flush
nc.publish(subject, payload);
nc.flush(Duration.ofSeconds(2));

// JetStream publish, with expected Stream and event ID
PublishOptions pubOpts = PublishOptions.builder()
    .expectedStream(System.getenv("NATS_STREAM_NAME"))
    .messageId(eventId)
    .streamTimeout(Duration.ofSeconds(5))
    .build();
PublishAck ack = nc.jetStream().publish(subject, payload, pubOpts);
```

### Python

```python
# Core publish, with a bounded flush
await nc.publish(subject, payload)
await nc.flush(timeout=2)

# JetStream publish, with expected Stream and event ID
ack = await nc.jetstream().publish(
    subject, payload, timeout=5,
    stream=os.environ["NATS_STREAM_NAME"],
    headers={"Nats-Msg-Id": event_id},
)
```

| Core request/reply | Bounded request (use `NATS_CORE_SUBJECT`) |
| --- | --- |
| Go | `nc.Request(subject, payload, 2*time.Second)` |
| Java | `nc.request(subject, payload, Duration.ofSeconds(2))` |
| Python | `await nc.request(subject, payload, timeout=2)` |

Use a separate responder with approved subscribe and reply publish permissions. Handle timeouts, no responders and exceptions (including a null Java response). Check every publish error and PubAck. Deduplication applies to the same event ID within the Stream window; PubAck confirms broker acceptance. Use bounded retries and idempotency for uncertain outcomes. Never discover or create Streams/Consumers at application startup.

## 6. Integration Acceptance & Troubleshooting

Run the same application acceptance checks on KIND and during approved shared Dev onboarding:

- Authenticate with the application credential; verify expected grants and denied access. Test destructive/admin denials only against isolated absent resources in disposable KIND or coordinate with SRE.
- Confirm Core pub/sub, queue distribution or request/reply as applicable. For JetStream, confirm PubAck, event ID deduplication and named durable pull/ACK. Agree exclusive DEFAULT durable use and verify an empty backlog before test pulls. Use synthetic data.
- In KIND, exercise one broker restart and verify reconnect, delivery progress and idempotency; wait for all replicas to become current before further maintenance. In shared Dev, coordinate failover tests with SRE.
- Verify invalid credentials, unavailable resources and disconnects keep the service unready. Check graceful shutdown and bounded in-flight processing. Stop test workloads and coordinate DEFAULT cleanup and copied Secret removal with SRE.

| Symptom | Application action |
| --- | --- |
| Connection timeout or disconnect | Check the handed-off endpoint and network reachability; mark unready, use bounded retries and report repeated failures to SRE. |
| Authorization Violation | Verify workload Secret reference and refresh after rotation; report authentication failure without exposing the credential. |
| Permissions Violation | Check the exact subject or Stream/Consumer pair against the approved bindings. Submit USR-02 if access must change. |
| Missing Stream/Consumer | Verify assigned identifiers with SRE and wait for resource readiness; do not create replacements from the app. |
| Publish/request timeout | Treat outcome as uncertain, check idempotency and use bounded retries; report sustained failures. |

References: [Go client API](https://pkg.go.dev/github.com/nats-io/nats.go), [Java client API](https://github.com/nats-io/nats.java), [Python client API](https://nats-io.github.io/nats.py/modules.html).

Next, JetStream consuming workloads follow the [Consumer Guide](consumer-guide.md).
