# Consumer Guide (Platform Standards)

Platform-enforced and recommended patterns for consuming JetStream messages in Phase 1. Consumers are SRE-provisioned declaratively via NACK CRDs ([Consumer Intake](onboarding/consumer-intake.md)) -- **application code binds only ("Get, Do Not Create")**.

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
| **Retries & Poison Pills** | Finite `maxDeliver` (`3 - 10`); idempotent handlers; `Term()` + alert on unrecoverable errors | Infinite retries (`-1`) or assuming automated DLQ |

> [!CAUTION]
> **No Automated DLQ in Phase 1:** When a message reaches `maxDeliver`, JetStream stops delivering it to your consumer and emits an advisory (`$JS.EVENT.ADVISORY.CONSUMER.MAX_DELIVERIES.>`), with **no automatic dead-letter queue**. Always validate/catch poison payloads, call `Term()` on non-retryable failures, and emit error logs/metrics on repeated redeliveries.

---

## 2. Ack Signals & ACL Binding Summary

| Signal | Use When | AckWait Behavior |
| --- | --- | --- |
| `Ack()` | Processing succeeded and downstream state is committed | Marks message complete |
| `Nak()` | Transient failure (DB timeout, downstream 5xx); safe to retry | Triggers redelivery (per Consumer `backoff[]` or immediate) |
| `InProgress()` | Valid long job needs more time than `ackWait` (default `30s`) | Resets `ackWait` timer on broker without redelivering |
| `Term()` | Corrupt payload, schema mismatch, or unrecoverable business error | Stops all redeliveries immediately |

- **Required ACLs (Provisioned via `CON-01` + `USR-01/02`):** `$JS.API.CONSUMER.MSG.NEXT.<STREAM>.<CONSUMER>`, `$JS.ACK.<STREAM>.<CONSUMER>.>`, and `$JS.API.CONSUMER.INFO.<STREAM>.<CONSUMER>`.
- **Direct Point Reads:** `$JS.API.DIRECT.GET.<STREAM>.>` works only when requested in `USR-01/02` (`F8`) **and** `allowDirect: true` is enabled on the Stream (`STR-01/02`).

---

## 3. Short Platform-Compliant Consumer Snippets

### Go (`nats.go` `v1.55.0`)

```go
js, _ := jetstream.New(nc)
cons, err := js.Consumer(ctx, os.Getenv("NATS_STREAM_NAME"), os.Getenv("NATS_CONSUMER_NAME"))
if err != nil {
	log.Fatalf("consumer bind failed: %v", err)
}
cc, err := cons.Consume(func(msg jetstream.Msg) {
	err := handleMessage(msg.Data()) // Must be idempotent; call msg.InProgress() if > AckWait
	switch {
	case err == nil:
		_ = msg.Ack()
	case isPermanent(err):
		log.Printf("poison msg terminated: %v", err)
		_ = msg.Term()
	default:
		_ = msg.Nak()
	}
})
// On SIGTERM: cc.Stop(), then nc.Drain()
```

### Java (`jnats` `2.27.0`)

```java
JetStream js = nc.jetStream();
ConsumerContext cons = js.getConsumerContext(
    System.getenv("NATS_STREAM_NAME"), System.getenv("NATS_CONSUMER_NAME"));

MessageConsumer worker = cons.consume(msg -> {
    try {
        handleMessage(msg.getData()); // Idempotent; call msg.inProgress() if > AckWait
        msg.ack();
    } catch (PermanentException e) {
        log.error("poison msg terminated", e);
        msg.term();
    } catch (Exception e) {
        msg.nak();
    }
});
// On SIGTERM: worker.close(), then nc.drain(Duration.ofSeconds(25));
```

### Python (`nats-py` `2.17.0`)

```python
js = nc.jetstream()
sub = await js.pull_subscribe(
    "", durable=os.environ["NATS_CONSUMER_NAME"], stream=os.environ["NATS_STREAM_NAME"]
)
while running:
    try:
        msgs = await sub.fetch(batch=10, timeout=2.0)
    except nats.errors.TimeoutError:
        continue
    for msg in msgs:
        try:
            await handle_message(msg.data)  # Idempotent; await msg.in_progress() if > AckWait
            await msg.ack()
        except PermanentError as err:
            logging.error("poison msg terminated: %s", err)
            await msg.term()
        except Exception:
            await msg.nak()
```
