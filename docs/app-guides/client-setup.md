# Client Setup Guide

Platform endpoints, authentication, SDK versions, and application connection requirements for services connecting to the Phase 1 NATS cluster (`nats:2.15.3-alpine`).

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

### Approved Connection URLs

| Workload Location | `NATS_SERVERS` Value | Notes |
| --- | --- | --- |
| Outside Kubernetes cluster (private App VPC subnet) | `nats://<nats-client-nlb>:4222` | Internal L4 NLB endpoint provided by SRE in `USR-01` handoff |
| Same K8s cluster (cross-namespace) | `nats://nats-svc.nats.svc.cluster.local:4222` | Internal ClusterIP Service |
| Local laptop testing | `nats://127.0.0.1:4222` | See [Local Setup Guide](local-setup.md) |

- **`noAdvertise: true` Is Active:** Brokers do not advertise internal pod IPs. Configure only the single NLB or Service DNS URL above; the Service or NLB selects an available backend on reconnect. In-flight operations can fail or have an uncertain outcome; applications must handle timeouts and retries.

### Phase 1 Authentication & Secret Mounting

- **Static Username/Password Only:** TLS/mTLS, Tokens, NKeys, and `.creds` JWT files are disabled/deferred in Phase 1.
- **Kubernetes Secret Mount:** SRE provisions Secret `<service>-app-auth` (`keys: user, password`) directly in your workload namespace (`USR-01 F4`). Inject both via `env.valueFrom.secretKeyRef` into `NATS_AUTH_USER` and `NATS_AUTH_PASSWORD`.
- **Reply Inboxes:** Use the inbox prefix agreed with SRE if your SDK supports configurable inbox prefixes. The prefix and the broker subscribe ACL must match; responders need approved requester inbox publish permissions. DEFAULT uses `_INBOX.>` for smoke tests. For confidentiality between teams, use separate Accounts as described in [User Standards](../platform-guides/user.md).
- **Password Rotation (`USR-03`):** Because Phase 1 injects broker passwords via StatefulSet env vars, rotating a password requires SRE to patch Secrets + roll `sts/nats`, followed by restarting affected workload pods to pick up the updated Secret. Agree the reconnect/outage window with SRE and stop affected workloads if required. Resume after SRE confirms broker convergence. Verify new login and application behavior; SRE verifies old credential rejection.

---

Example workload container configuration (use the actual handoff values and namespace):

```yaml
env:
  - name: NATS_SERVERS
    value: "nats://nats-svc.nats.svc.cluster.local:4222"
  - name: NATS_AUTH_USER
    valueFrom:
      secretKeyRef:
        name: order-worker-app-auth
        key: user
  - name: NATS_AUTH_PASSWORD
    valueFrom:
      secretKeyRef:
        name: order-worker-app-auth
        key: password
  - name: NATS_STREAM_NAME
    value: PAYMENTS_ORDERS
  - name: NATS_CONSUMER_NAME
    value: order-worker-fulfillment
```

The last two entries apply to a consuming workload. Do not put credentials in source code, request tickets or logs.

## 3. Platform Client Requirements & Recommended Options

| Option / Env Var | Requirement | Phase 1 Value | Why Platform Requires / Recommends This |
| --- | --- | --- | --- |
| `Servers` (`NATS_SERVERS`) | **Required** | Single NLB / `nats-svc` `:4222` URL | Matches `noAdvertise: true`; avoids unreachable pod IPs |
| `User` / `Password` (`NATS_AUTH_*`) | **Required** | From Secret `<service>-app-auth` | Only supported Phase 1 AuthN mechanism |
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

These are fragments for a service with imports, configuration and shutdown hooks supplied by the application. Validate the runtime against the pinned SDK's published module/build metadata. SDK options differ by language.

### Go (`nats.go` `v1.55.0`)

```go
opts := []nats.Option{
	nats.Name(os.Getenv("NATS_CLIENT_NAME")),
	nats.UserInfo(os.Getenv("NATS_AUTH_USER"), os.Getenv("NATS_AUTH_PASSWORD")),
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

Use approved concrete subjects. The following Go fragments assume `nc` is ready, `subject` is approved and `payload` is within the server and Stream limits.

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
ack, err := js.Publish(ctx, subject, payload, jetstream.WithMsgID(eventID))
if err != nil {
    return err
}
log.Printf("accepted stream=%s sequence=%d", ack.Stream, ack.Sequence)
return nil
```

The event ID must identify the same logical message across retries; deduplication is limited to the configured Stream window. A PubAck confirms persistence acceptance, not downstream processing. For Core request/reply, use a finite request timeout, handle no responders and retry only when the operation is safe to repeat. A responder needs its approved subscription and reply publish permission. Never discover or create Streams/Consumers at application startup.

## 6. Application Connectivity Troubleshooting

| Symptom | Application action |
| --- | --- |
| Connection timeout or disconnect | Check the handed-off endpoint and network reachability; mark unready, use bounded retries and report repeated failures to SRE. |
| Authorization Violation | Verify workload Secret reference and refresh after rotation; report authentication failure without exposing the credential. |
| Permissions Violation | Check the exact subject or Stream/Consumer pair against the approved bindings. Submit USR-02 if access must change. |
| Missing Stream/Consumer | Verify assigned identifiers with SRE and wait for resource readiness; do not create replacements from the app. |
| Publish/request timeout | Treat outcome as uncertain, check idempotency and use bounded retries; report sustained failures. |

References: [Go client API](https://pkg.go.dev/github.com/nats-io/nats.go), [Java client API](https://github.com/nats-io/nats.java), [Python client API](https://nats-io.github.io/nats.py/modules.html).

Next: configure your durable pull consumption rules via [Consumer Guide](consumer-guide.md).
