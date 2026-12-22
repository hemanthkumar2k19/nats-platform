# Sync over Async

The caller expects synchronous request-response behavior, while the underlying communication and processing are asynchronous.

```mermaid
sequenceDiagram
    participant A as Caller
    participant N as NATS
    participant B as Processing Service

    A->>N: Publish Request
    Note over A: Wait for response
    N->>B: Deliver Request
    B->>B: Process
    B->>N: Publish Response
    N->>A: Deliver Response
    Note over A: Continue execution
```

## Enterprise use cases
Use case	Example
Inter-service communication	Order service requests inventory availability.
Distributed transactions	Transaction orchestrator waits for payment authorization.
Legacy system integration	Synchronous REST API interacts with an asynchronous backend.
Distributed processing	Document service submits an extraction request and waits for the result.
Platform operations	Admin service requests resource provisioning and waits for confirmation.