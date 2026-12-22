# AGENTS.md

## Purpose

This repository is the engineering and innovation workspace for the Enterprise Messaging Platform (EMP), with NATS as its foundational messaging technology.

It supports research, experimentation, capability engineering, reference implementations, and progressive development of enterprise messaging solutions.

Capabilities may evolve through four stages:

- **PoV:** Establish technical feasibility and value.
- **Proposal:** Establish design, trade-offs, and enterprise applicability.
- **MVP:** Deliver a functional capability within a defined scope.
- **Production:** Deliver a reliable, secure, and operationally maintainable capability.

Maintain production-oriented engineering quality across all stages without prematurely implementing production requirements.

## Engineering Principles

Prioritize:

1. Technical and semantic correctness.
2. Fitness for the intended use case.
3. Alignment with official technology recommendations.
4. Idiomatic and resource-efficient implementation.
5. Reliability, security, and operational suitability.
6. Simplicity and maintainability.
7. Minimal and justified dependencies and abstractions.

Prefer the simplest design that satisfies functional and non-functional requirements. Avoid premature optimization, over-engineering, and known inefficient patterns.

## Technical Grounding

Use authoritative technical references:

- Official NATS documentation: https://docs.nats.io/
- Official NATS SDKs, source code, and examples.
- NATS Architecture and Design Records (ADRs).
- Synadia technical documentation, engineering blogs, and recommended patterns.
- Official language documentation and established engineering practices.

Verify APIs, configuration, and capabilities against applicable server and SDK versions.

Do not assume or invent technology behavior. Identify unverified assumptions, version-specific limitations, and deviations from established recommendations.

## Design and Implementation

Before modifying code:

1. Understand the requirement, use case, and expected outcome.
2. Inspect relevant implementation, configuration, and conventions.
3. Identify the capability and intended maturity stage.
4. Evaluate relevant alternatives and prepare an implementation plan.
5. Implement the smallest complete solution.

Establish low-level design (LLD) for significant capabilities, considering:

- Component responsibilities, boundaries, APIs, and contracts.
- Messaging patterns, message flows, and resource ownership.
- Concurrency, resource lifecycle, and performance.
- Failure scenarios, recovery, and delivery guarantees.
- Security, observability, and operational requirements.
- Integration and backward compatibility.

Scale design depth according to complexity and risk. Document significant decisions, assumptions, trade-offs, and deferred requirements.

## NATS Engineering Standards

### Messaging and SDK Usage

- Preserve the distinct semantics of Core NATS, Request/Reply, Queue Groups, JetStream, Work Queues, Consumers, KV, and Object Store.
- Select messaging patterns based on use-case requirements.
- Prefer official SDKs and recommended APIs for the applicable versions.
- Follow recommended connection, reconnection, publishing, subscription, consumption, and shutdown practices.
- Prefer native capabilities over custom implementations where sufficient.
- Do not unnecessarily abstract or hide NATS behavior.
- Distinguish messaging guarantees from application processing guarantees and business side effects.

### Subjects

- Use stable, hierarchical names aligned with applicable enterprise standards.
- Consider cardinality, wildcard filtering, ownership, authorization, and compatibility.
- Establish subject purpose, message contracts, publishers, subscribers, and associated JetStream resources.

### Streams and Consumers

Explicitly select relevant configuration based on the use case:

- Retention, storage, replication, and resource limits.
- Subject capture and consumer filtering.
- Consumer type, durability, and lifecycle.
- Acknowledgement, delivery, and replay policies.
- Ordering, deduplication, redelivery, backoff, and delivery limits.
- Flow control and dead-letter handling.

Justify non-default configuration. Do not configure options merely because they exist.

Respect applicable platform governance and distinguish resource provisioning from application resource usage.

## Code Engineering Standards

Write idiomatic, efficient, readable, and maintainable code.

For Go implementations:

- Follow standard Go conventions and established engineering practices.
- Prefer the standard library and official SDKs.
- Use focused functions, explicit control flow, and clear package responsibilities.
- Introduce interfaces and abstractions only where justified.
- Handle errors explicitly and preserve useful context.
- Propagate context, cancellation, and deadlines appropriately.
- Manage goroutines, concurrency, and shared state safely.
- Ensure resource cleanup and graceful shutdown.
- Avoid unnecessary allocations, copying, serialization, and network operations.
- Avoid unbounded concurrency, queues, retries, and resource consumption.

Apply equivalent idiomatic practices to other implementation languages.

Remove redundant or obsolete code directly related to the change. Comments should explain non-obvious behavior, decisions, and constraints rather than restating code.

## Performance and Reliability

Design for the expected workload and operational requirements.

Consider where applicable:

- CPU, memory, throughput, and latency.
- Connection reuse, batching, and asynchronous operations.
- Worker management, buffering, flow control, and backpressure.
- Connection loss, timeouts, and partial failures.
- Duplicate processing, idempotency, retry, and redelivery.
- State consistency, recovery, and resource cleanup.

Use bounded and intentional recovery mechanisms.

Do not introduce speculative optimizations or claim performance improvements without evidence.

## Security and Observability

- Never hardcode credentials, secrets, or private keys.
- Prefer least-privilege access and secure configuration.
- Avoid unnecessary exposure of administrative and monitoring interfaces.
- Make significant application and messaging behavior observable through appropriate logs, metrics, and traces.
- Capture meaningful connection, publishing, consumption, processing, acknowledgement, redelivery, and failure events.
- Avoid excessive instrumentation and sensitive data exposure.
- Clearly distinguish development-only configurations and deferred controls from production recommendations.

## Configuration and Deployment

Keep configuration explicit, minimal, and consistent with application behavior.

Prefer environment-based application configuration and technology-native configuration mechanisms.

Deployment artifacts and CLI/SDK examples must be valid, reproducible, and appropriate to the intended environment.

Clearly distinguish local, experimental, and production configurations.

## Research and Capability Engineering

Every significant capability should establish:

- Problem statement and application use case.
- Selected design, rationale, and message flow.
- Configuration and expected success/failure behavior.
- Verification approach and expected outcomes.
- Operational implications, limitations, and enterprise applicability.

Distinguish native technology capabilities, recommended usage patterns, custom platform capabilities, and experimental solutions.

Maintain sound design and code quality regardless of maturity. Avoid shortcuts that prevent progression to production.

Do not claim production readiness without sufficient validation and evidence.

## Scope and Compatibility

- Implement only the requested capability and maturity requirements.
- Do not introduce unrelated changes to architecture, dependencies, APIs, infrastructure, repository structure, or conventions.
- Inspect existing usages before modifying contracts, subjects, NATS resources, or application behavior.
- Prefer backward-compatible changes and document intentional breaking changes.
- Identify unrelated issues separately.
- Seek clarification when unresolved requirements materially affect correctness, design, compatibility, or security.

## Documentation and Changelog

Keep relevant documentation consistent with implementation changes. Create capability-specific designs, research notes, and decision records when required.

Maintain `docs/CHANGELOG.md` using reverse-chronological date entries in `YYYY-MM-DD` format.

Use applicable standard categories: Added, Changed, Fixed, Removed, Deprecated, Security.

Record meaningful changes as concise, single-line entries. Include rationale only when significant.

Example:

    ## 2026-12-22
    ### Added
    - JetStream sequence-based replay capability.

    ### Changed
    - Reused NATS connections across publisher operations.

Do not record formatting-only or trivial changes.

## Testing and Validation

Automated test implementation is outside the default scope. Create or modify tests and test infrastructure only when explicitly requested.

Review every implementation for:

- Technical and SDK correctness.
- Code quality and resource efficiency.
- Error handling, concurrency, and resource lifecycle.
- Messaging semantics and configuration consistency.
- Security, compatibility, and unintended changes.

Distinguish static review from executed validation. Do not claim successful compilation, testing, runtime behavior, or performance without evidence.

Provide manual validation commands when execution is restricted.

## Command Restrictions

File, directory, source code, configuration, and documentation inspection is permitted.

Do not execute Go, Git, npm/pnpm/yarn/bun, package-manager, dependency-management, or repository-operation commands unless explicitly authorized.

Do not start or stop infrastructure, containers, or application processes unless explicitly authorized.

Provide restricted commands as manual execution instructions when required.

## ASCII-Only

Use ASCII characters in authored code, comments, logs, errors, configuration, examples, test data, and documentation.

Preserve external data and protocol content where required.

## Completion Requirements

For every implementation change:

- Summarize changes and significant technical decisions.
- Report validation performed and its results.
- Provide required manual validation commands.
- Identify assumptions, limitations, and deferred requirements.
- Update relevant documentation and the changelog.

## Final Standard

Build technically sound, efficient, maintainable, and use-case-driven enterprise messaging capabilities that can evolve from innovation into production.

Do not optimize for demonstration code that merely works. Optimize for sound engineering appropriate to the intended capability and maturity stage.