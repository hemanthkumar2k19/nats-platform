# Client Setup Guide

Platform-enforced endpoints, authentication, SDK versions, and connection options for services connecting to the Phase 1 NATS cluster (`nats:2.15.3-alpine`).

---

## 1. Approved SDK Versions (Aligned to NATS Server `2.15.3`)

| Language | Runtime | Pinned SDK | Plaintext Phase 1 Note |
| --- | --- | --- | --- |
| **Go** | Go `1.22+` | `github.com/nats-io/nats.go` `v1.55.0` | **Important (`>= v1.54.0`):** Omit `TLSConfig` / `RootCAsCB`; supplying any TLS config forces TLS and fails plaintext `nats://`. |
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
| External to NATS cluster (App VPC subnet) | `nats://<nats-client-nlb>:4222` | Internal L4 NLB endpoint provided by SRE in `USR-01` handoff |
| Same K8s cluster (cross-namespace) | `nats://nats-svc.nats.svc.cluster.local:4222` | Internal ClusterIP Service |
| Local laptop testing | `nats://127.0.0.1:4222` | See [Local Setup Guide](local-setup.md) |

- **`noAdvertise: true` Is Active:** Brokers do not advertise internal pod IPs. Configure only the single NLB or Service DNS URL above; server failover happens transparently behind the load balancer.

### Phase 1 Authentication & Secret Mounting

- **Static Username/Password Only:** TLS/mTLS, Tokens, NKeys, and `.creds` JWT files are disabled/deferred in Phase 1.
- **Kubernetes Secret Mount:** SRE provisions Secret `<service>-app-auth` (`keys: user, password`) directly in your workload namespace (`USR-01 F4`). Inject both via `env.valueFrom.secretKeyRef` into `NATS_AUTH_USER` and `NATS_AUTH_PASSWORD`.
- **Password Rotation (`USR-03`):** Because Phase 1 injects broker passwords via StatefulSet env vars, rotating a password requires SRE to patch Secrets + roll `sts/nats`, followed by restarting your workload pods to pick up the updated Secret.

---

## 3. Platform-Enforced & Recommended Client Options

| Option / Env Var | Requirement | Phase 1 Value | Why Platform Requires / Recommends This |
| --- | --- | --- | --- |
| `Servers` (`NATS_SERVERS`) | **Enforced** | Single NLB / `nats-svc` `:4222` URL | Matches `noAdvertise: true`; avoids unreachable pod IPs |
| `User` / `Password` (`NATS_AUTH_*`) | **Enforced** | From Secret `<service>-app-auth` | Only supported Phase 1 AuthN mechanism |
| `TLS` | **Enforced Off** | Disabled (plaintext `nats://`) | Plaintext VPC boundary in Phase 1 (app-encrypt any PII/PCI) |
| `AllowReconnect` | **Enforced** | `true` | Mandatory to survive LDM (`10s+30s`) & `maxUnavailable: 1` rolling restarts |
| `MaxReconnect` | **Recommended** | `-1` (unlimited) | Prevents pods exiting during planned cluster upgrades or NLB blips |
| `ReconnectWait` | **Recommended** | `2s` (+ SDK built-in jitter) | Avoids thundering-herd reconnect storms when a broker restarts |
| `RetryOnFailedConnect` | **Recommended** | `true` | Prevents boot crash if NATS/NLB has brief startup latency |
| `ConnectTimeout` | **Recommended** | `2s - 5s` | Fast dial timeout (`server write_deadline: 10s`) |
| `PingInterval` / `MaxPingsOut` | **Recommended** | `30s` / `3` | Detects half-open NLB TCP flows faster than broker `ping_interval: 2m` |
| `Name` (`NATS_CLIENT_NAME`) | **Recommended** | `<service>-<pod-or-env>` | Identifies your service in broker logs and `$SYS` connection diagnostics |
| `Drain()` / `DrainTimeout` | **Enforced** | `Drain(25s)` on `SIGTERM` | Flushes outbound publishes & ACKs before K8s `SIGKILL` (never abrupt `Close()`) |
| **Connection Singleton & Limits** | **Enforced** | `1` shared `Conn` per pod; `<= 1 MB` payload | Prevents socket churn and respects `max_payload: 1MB` / `max_pending: 64MB` |

---

## 4. Short Production Connection Snippets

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
	nats.ReconnectHandler(func(nc *nats.Conn) { log.Printf("nats reconnected: %s", nc.ConnectedUrl()) }),
	nats.ErrorHandler(func(_ *nats.Conn, s *nats.Subscription, err error) { log.Printf("nats async err: %v", err) }),
}
nc, err := nats.Connect(os.Getenv("NATS_SERVERS"), opts...)
// On SIGTERM: nc.Drain()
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
    .errorListener(new ErrorListener() { /* log errors & slowConsumer */ })
    .build();
Connection nc = Nats.connect(opts);
// On SIGTERM: nc.drain(Duration.ofSeconds(25));
```

### Python (`nats-py` `2.17.0`)

```python
async def on_disconnect():
    logging.warning("nats disconnected")

async def on_reconnect():
    logging.info("nats reconnected")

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
    disconnected_cb=on_disconnect,
    reconnected_cb=on_reconnect,
    error_cb=on_error,
)
# On SIGTERM: await nc.drain()
```

Next: configure your durable pull consumption rules via [Consumer Guide](consumer-guide.md).
