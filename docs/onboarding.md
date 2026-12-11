# Application Onboarding & Platform Review Guide

Phase 1 onboarding workflow (`Application Onboarding = Jira`, `Platform Validations = Manual Review`, `Self Service = Not Available`, `GitOps = N/A`). Application Teams submit a Jira ticket using **Section 1**, Platform Team validates and provisions manually using **Sections 2 and 3**, and Platform hands back connection details using **Section 4**.

---

## 1. Jira Request Intake Template (App Team Fills)

Include every field below when raising a NATS onboarding Jira ticket to the Platform Team:

| Request Field | What to Provide | Example |
| --- | --- | --- |
| **Team / Account Name** | Existing account (`DEFAULT`) or new tenant account request | `DEFAULT` (or `PAYMENTS`) |
| **Application / Service Name** | Lowercase kebab-case service slug | `order-worker` |
| **Kubernetes Workload Namespace** | Cluster namespace where app pods run (for Secret delivery) | `orders-dev` |
| **Publish Subjects** | Exact subject pattern(s) app will publish to | `payments.orders.created` |
| **Subscribe / Pull Subjects** | Exact subject pattern(s) app will consume | `payments.orders.*` |
| **Expected Traffic & Payload** | Avg TPS, Peak TPS, Avg payload size, Max payload size (`<= 1MB`) | `50` avg / `150` peak TPS, `2 KiB` avg / `8 KiB` max |
| **Stream Requirements** | Existing or new stream name, retention (`limits` / `workqueue`), `maxAge`, `maxBytes`, `maxMsgs` | `PAYMENTS_ORDERS`, `limits`, `72h`, `1GiB`, `50000` |
| **Durable Worker Settings** | Filter subject, `deliverPolicy` (`all`/`new`/`last`), `ackWait`, `maxDeliver` (`3 - 10`) | `payments.orders.created`, `all`, `30s`, `5` |
| **Data Classification Check** | Confirm payload conforms to Phase 1 plaintext VPC boundary (`no raw PII/PCI` unless app-encrypted) | Confirmed (`JSON events, non-PII`) |

---

## 2. Platform Team Manual Review Checklist (Pre-Approval Gate)

Verify every item below manually against [Platform Guides](platform-guides/overview.md) **before** approving the Jira ticket:

1. **Subject Hierarchy (`account.md` Section 5)**:
   - Lowercase `kebab-case` only (`[a-z0-9-]`), `2 - 5` tokens (`<= 8` max).
   - No `$` or `_` prefixes; no UUIDs, timestamps, or entity IDs embedded in subject tokens.
   - Disjoint from existing streams in the same account (avoid overlapping-subject errors).
2. **Cluster & Account Capacity (`account.md` Section 2 & `stream.md` Section 2)**:
   - Account sums satisfy `sum(max_file / 3) <= 178Gi` (`85%` of `210Gi` `fileStore.maxSize`).
   - New stream `maxBytes * 3` (`R=3`) fits inside remaining account `max_file`, with `max_memory: 0` and both `maxBytes` and `maxAge` explicitly bounded.
   - Total `max_consumers * 10.4 MB <= 75% GOMEMLIMIT` (`2,400 MiB`).
3. **Consumer Safety (`consumer.md` Section 2)**:
   - Durable **pull** consumer only (`deliverSubject: ""`), explicit `ackPolicy`, finite `maxDeliver` (`3 - 10`), and bounded `maxAckPending` (`<= 1,000`).
   - One shared durable consumer per worker microservice pool (not per pod).
4. **Least-Privilege AuthN / AuthZ (`user.md`)**:
   - Dedicated `<service>-app-user` (never share `platform-user` or `sys-user` with apps, never grant wildcard `>`).
   - App `deny` block includes all `$JS.API.STREAM.CREATE.>`, `CONSUMER.CREATE.>`, `META.>`, `SERVER.>`, `ACCOUNT.>`, and `$SYS.>` subjects.

---

## 3. Platform Team Manual Fulfillment Steps

Execute manually from the repository root (`GitOps = N/A`) in strict dependency order:

1. **If onboarding a new Tenant Account**: Follow [Account Create](operations/account.md#21-create) (`nats-values.yaml` quota shell).
2. **Create User Credentials & RBAC**: Follow [User Create](operations/user.md#21-create) (`nats-auth-secret` + `<service>-app-auth` Secret + `nats-values.yaml` ACLs + `helm upgrade nats`).
3. **If onboarding a new Account CRD**: Apply `account/<account>` CR (`READY=True`).
4. **Create Stream**: Follow [Stream Create](operations/stream.md#21-create) (`deploy/k8s/nack/tenants/<account>/streams/<stream>.yaml`).
5. **Create Durable Worker Consumer**: Follow [Consumer Create](operations/consumer.md#21-create) (`deploy/k8s/nack/tenants/<account>/consumers/<consumer>.yaml`).
6. **Smoke Verify Access**: Run [verify-platform-access.sh](../scripts/verify-platform-access.sh) and test `<service>-app-user` publish/pull before closing the Jira ticket.

---

## 4. App Team Handoff & Mandatory SDK Contract

After provisioning passes, Platform Team replies on the Jira ticket with:

- **NATS Endpoint**: `nats://${NATS_CLIENT_NLB}:4222` (or `nats://nats-svc.nats.svc.cluster.local:4222` inside the same cluster)
- **Credentials**: Username (`<service>-app-user`) and password handoff via `<service>-app-auth` Secret
- **Assigned Resources**: Account (`<ACCOUNT>`), Stream (`<STREAM>`), Durable Worker (`<CONSUMER>`), Approved Publish/Subscribe Subjects

**Mandatory App Team SDK Rules (Phase 1 SBAC Enforced)**:

- Connect using plaintext `nats://` inside the VPC with static username/password.
- Never attempt `StreamCreate`, `ConsumerCreate`, ephemeral consumers, or `OrderedConsumer` at runtime (`Permissions Violation` blocked by ACLs).
- Configure `<STREAM>` and `<CONSUMER>` names explicitly in app config (never rely on stream/consumer name discovery APIs).
- Use durable pull consumption with explicit `Ack()` / `Nak()`, handle reconnects gracefully during single-broker restarts (`LDM`), and never put high-cardinality IDs into subject strings.
