# Consumer Guide (Platform Standards)

Platform-enforced and recommended patterns for consuming JetStream messages in Phase 1. Consumers are SRE-provisioned declaratively via NACK CRDs ([Consumer Intake](onboarding/consumer-intake.md)) -- **application code binds only to existing named resources**. Use the shared [Resource Lifecycle](../platform-guides/resource.md) and [Consumer Standards](../platform-guides/consumer.md) when requesting or changing delivery settings.

---

## 1. Platform Standard vs Blocked Patterns

| Area | Platform Recommended / Enforced Standard | Blocked / Anti-Pattern (Do Not Use) |
| --- | --- | --- |
| **Provisioning Lifecycle** | SRE provisions via `CON-01`; app binds by env vars (`NATS_STREAM_NAME`, `NATS_CONSUMER_NAME`) | `CreateConsumer`, `CreateOrUpdateConsumer`, `OrderedConsumer`, `StreamNames`, `ConsumerNames` (**denied by RBAC**) |
| **Delivery Model** | **Durable Pull Consumer ONLY** (`deliverSubject: ""`) | Push consumers, runtime Ephemeral consumers, SDK OrderedConsumer |
| **Worker Scaling** | `1` shared durable consumer per worker pool across all K8s pod replicas | Creating per-pod, UUID, or timestamp-suffixed consumers |
| **Pull Mode** | Continuous `Consume()` (long-running services) or bounded `Fetch(batch, maxWait)` (batch/cron) | Calling `ConsumerInfo()` inside every pull loop or unbounded fetches |
| **Ack Policy** | **`AckExplicit` ONLY** (`Ack()`, `Nak()`, `InProgress()`, `Term()`) | `AckNone`, `AckAll` |
| **Concurrency & Ordering** | Bounded `maxAckPending` (`<= 1,000`); set `maxAckPending: 1` + `1` active worker only for strict ordering | High unacked buffers starving pod RAM or expecting ordering across parallel workers |
| **Retries & Poison Pills** | Finite `maxDeliver` (`3 - 10`); idempotent handlers; Record permanent failures and alert before `Term()` | Infinite retries (`-1`) or assuming automated DLQ |

> [!CAUTION]
> **No Automated DLQ in Phase 1:** When a message reaches `maxDeliver`, JetStream stops delivering it to your consumer and emits an advisory (`$JS.EVENT.ADVISORY.CONSUMER.MAX_DELIVERIES.>`), with **no automatic dead-letter queue**. An exhausted or terminated message is no longer delivered to that Consumer; retained data still depends on Stream retention and limits. Record permanent failures (event ID, Stream sequence, error category), alert and terminate only after the approved failure handling succeeds. If recording fails, leave the message unacknowledged or retry safely. SRE can inspect advisories; Application Users are not granted system/advisory access by default.

---

## 2. Ack Signals & ACL Binding Summary

| Signal | Use When | AckWait Behavior |
| --- | --- | --- |
| `Ack()` | Processing succeeded and downstream state is committed | Marks message complete |
| `Nak()` | Transient failure (DB timeout, downstream 5xx); safe to retry | Immediate redelivery unless using SDK delayed NAK |
| `InProgress()` | Valid long job needs more time than `ackWait` (default `30s`) | Extends the active acknowledgment deadline; send before the effective timeout |
| `Term()` | Corrupt payload, schema mismatch, or unrecoverable business error | Stops further redelivery for this Consumer |

- **ACK timeout vs backoff:** `backoff` overrides `ackWait` and controls redelivery on ACK timeout. Plain NAK bypasses this schedule; use a delayed NAK for transient failures when immediate retry would overload a dependency. `maxDeliver` counts total delivery attempts.
- **Retention:** Limits retention keeps messages independently of ACKs until limits are reached. Workqueue removes acknowledged work and requires disjoint Consumer filters, explicit ACKs and delivery policy `all`. Interest retention requires matching Consumers before publishing if messages must be retained. For replacement or retirement, agree cursor/replay and backlog impact with SRE before deleting a Consumer.
- **Required ACLs (Provisioned via `CON-01` + `USR-01/02`):** `$JS.API.CONSUMER.MSG.NEXT.<STREAM>.<CONSUMER>`, `$JS.ACK.<STREAM>.<CONSUMER>.>`, and `$JS.API.CONSUMER.INFO.<STREAM>.<CONSUMER>`.
- **Direct Point Reads:** Require explicit approval in `USR-01/02` (`F8`) and Stream `allowDirect: true` (`STR-01/02`). Use the approved exact Stream API or subject-scoped last-by-subject API. Stream-wide message-get permissions may read messages outside your Consumer's filter. See [User Standards](../platform-guides/user.md).

---

## 3. Short Platform-Compliant Consumer Snippets

These fragments assume a ready connection, configured Stream and Consumer names, and application-provided processing and failure recording functions. `handleMessage` / `handle_message` must be idempotent and commit durable business effects before returning success. Permanent-error handling must record the failure before termination. Treat ACK errors as uncertain outcomes and allow safe redelivery instead of repeating business effects blindly.

### Go (`nats.go` `v1.55.0`)

```go
js, err := jetstream.New(nc)
if err != nil {
    log.Fatalf("jetstream setup failed: %v", err)
}
ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
cons, err := js.Consumer(ctx, os.Getenv("NATS_STREAM_NAME"), os.Getenv("NATS_CONSUMER_NAME"))
cancel()
if err != nil {
    log.Fatalf("consumer bind failed: %v", err)
}
cc, err := cons.Consume(func(msg jetstream.Msg) {
    processingErr := handleMessage(msg.Data())
    var ackErr error
    switch {
    case processingErr == nil:
        ackCtx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
        ackErr = msg.DoubleAck(ackCtx)
        cancel()
    case isPermanent(processingErr):
        if err := recordPermanentFailure(msg, processingErr); err != nil {
            log.Printf("failure recording failed: %v", err)
            return // Leave unacknowledged for redelivery.
        }
        ackErr = msg.Term()
    default:
        log.Printf("retryable processing error: %v", processingErr)
        ackErr = msg.NakWithDelay(2 * time.Second)
    }
    if ackErr != nil {
        log.Printf("ack outcome uncertain: %v", ackErr)
    }
}, jetstream.ConsumeErrHandler(func(_ jetstream.ConsumeContext, err error) {
    log.Printf("consumer error: %v", err)
}))
if err != nil {
    log.Fatalf("consumer start failed: %v", err)
}
// On SIGTERM: cc.Drain(), wait for cc.Closed() and in-flight work
// within the shutdown deadline, then drain nc and wait for closure.
```

### Java (`jnats` `2.27.0`)

```java
JetStream js = nc.jetStream();
ConsumerContext cons = js.getConsumerContext(
    System.getenv("NATS_STREAM_NAME"), System.getenv("NATS_CONSUMER_NAME"));

MessageConsumer worker = cons.consume(msg -> {
    try {
        handleMessage(msg.getData());
    } catch (PermanentException e) {
        try {
            recordPermanentFailure(msg, e);
            msg.term();
        } catch (Exception failure) {
            log.error("failure handling or termination failed", failure);
        }
        return;
    } catch (Exception e) {
        log.warn("retryable processing error", e);
        try {
            msg.nakWithDelay(Duration.ofSeconds(2));
        } catch (Exception failure) {
            log.warn("NAK outcome uncertain", failure);
        }
        return;
    }
    try {
        msg.ackSync(Duration.ofSeconds(2));
    } catch (InterruptedException e) {
        Thread.currentThread().interrupt();
        log.warn("ACK interrupted", e);
    } catch (Exception e) {
        log.warn("ACK outcome uncertain", e);
    }
});
// Handle bind/start exceptions before marking the service ready.
// On SIGTERM: worker.stop(), wait for handlers, worker.close(), then
// wait for nc.drain(Duration.ofSeconds(25)).get(25, TimeUnit.SECONDS).
```

### Python (`nats-py` `2.17.0`)

```python
js = nc.jetstream()
stream_name = os.environ["NATS_STREAM_NAME"]
consumer_name = os.environ["NATS_CONSUMER_NAME"]
# Check existence once at startup, then bind without creating resources.
await js.consumer_info(stream_name, consumer_name)
sub = await js.pull_subscribe_bind(stream=stream_name, durable=consumer_name)
while running:
    try:
        msgs = await sub.fetch(batch=10, timeout=2.0)
    except nats.errors.TimeoutError:
        continue
    for msg in msgs:
        try:
            await handle_message(msg.data)
        except PermanentError as err:
            try:
                await record_permanent_failure(msg, err)
                await msg.term()
            except Exception:
                logging.exception("failure handling or termination failed")
            continue
        except Exception:
            logging.exception("retryable processing error")
            try:
                await msg.nak(delay=2)
            except Exception:
                logging.exception("NAK outcome uncertain")
            continue
        try:
            await msg.ack_sync(timeout=2)
        except Exception:
            logging.exception("ACK outcome uncertain")
# On SIGTERM: stop scheduling fetches, finish bounded in-flight work,
# unsubscribe this binding, then await nc.drain().
```


## 4. Processing and Shutdown Checklist

- Bound fetch sizes and concurrency against the agreed `maxAckPending` across the whole worker pool. Batch size must fit the processing deadline, including time messages wait within a batch. For long-running handlers send `InProgress` periodically before the effective ACK deadline; stop heartbeats when processing finishes.
- Track stable event IDs, persist idempotency with business effects where feasible, and ACK only after success. ACK confirmation reduces uncertainty but does not make downstream side effects exactly-once.
- For transient failures, use bounded delayed retries. On exhausted attempts, report the affected event/sequence and request SRE-assisted investigation or approved replay. No application-side Consumer reset or automatic DLQ is available.
- On disconnect or terminal pull errors, stop accepting new work, update readiness, and resume binding/pulling only when connectivity and the same durable are available. Escalate missing resources or denied APIs to SRE.
- On shutdown, stop new pulls, wait for in-flight processing within the application's termination deadline, send ACKs for committed work, then drain the connection. Unfinished/unacknowledged messages can be redelivered. Do not delete the durable when stopping a worker.
- Monitor processing latency, retry/termination counts, acknowledgment errors, disconnects and last successful processing. Avoid logging credentials or sensitive payloads. Coordinate lag and exhaustion alerts with SRE.

References: [Consumer configuration](https://github.com/nats-io/nats.docs/blob/master/nats-concepts/jetstream/consumers.md), [Go JetStream API](https://pkg.go.dev/github.com/nats-io/nats.go/jetstream), [Java client API](https://github.com/nats-io/nats.java), [Python client API](https://nats-io.github.io/nats.py/modules.html).
