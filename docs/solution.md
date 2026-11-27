# Solution Architecture

## Responsibility Split Matrix

| Component / Area | Platform Team | App Team | Responsibility Scope |
|---|---|---|---|
| NATS Cluster | Owns | Consumes | Cluster topology, node HA, route mesh, networking |
| Multi-Tenancy (Accounts/Users) | Owns | Consumes | Account partitioning, user credentials, NKeys |
| AuthN and AuthZ | Owns | Consumes | Subject-level permissions, ACLs, auth tokens |
| Cross-Account Data Sharing (Imports / Exports) | Owns | Request / Consumes | Platform governs/configures export/import contracts across accounts; App declares exposed/consumed subjects |
| Account Quotas & Noisy-Neighbor Guardrails | Owns | Request / Adheres | Platform sets per-account limits (`max_mem_store`, `max_file_store`, `max_connections`, `max_payload`, `max_streams`, `max_consumers`); App sizes within budgets |
| Streams (JetStream) | Lifecycle Management | Request / Consumes | Platform sizes/provisions; App defines retention |
| Consumers (JetStream) | Lifecycle Management | Request / Consumes | Platform tracks resources; App sets ack/delivery |
| Subject Naming Standards | Governance | Adherence | Standard conventions, hierarchy and prefix rules |
| Application Subjects | Guidance | Owns | Domain-level subjects, wildcard routing design |
| Publishers and Subscriptions | None | Owns | Client SDK integration, connection pooling, logic |
| Message Schema | None | Owns | Payload schema definition, evolution, serialization |
| Storage & Capacity Infra | Owns | Consumes | NVMe/SSD provisioning, disk IOPS, host limits |
| Upgrades & Patching | Owns | Informed | Zero-downtime rolling upgrades, security patches |
| Monitoring & Alerting | Owns | Consumes | Server probes (/healthz, /varz), Prometheus metrics |


## Accounts

**One Account per Application**
- Ownership: Clear
- Secruity: Strong Isolation
- Onboarding: Simple
- Troubleshooting: Easier
- Governance: Account Level Management


## K8s vs VM Deployment

| Evaluation Criteria | Kubernetes (K8s) | Virtual Machines (VM) |
|---|---|---|
| Initial Deployment Simplicity | Medium | High |
| Operational Simplicity | Medium | High |
| GitOps Readiness | Excellent | Good |
| Infra as Code (Terraform) | Excellent | Excellent |
| Configuration Drift Control | Excellent | Moderate |
| Upgrade Automation | Excellent | Moderate |
| OS Patching Effort | Shared with K8s Platform | Managed |
| Certificate Rotation | Strong Automation | Manual / Semi-Automatic |
| Horizontal Scaling | Excellent | Moderate |
| Disaster Recovery (DR) | Excellent | Moderate |
| Long Term Scaling | Excellent | Moderate |
| NATS Resource Management and Governance | Excellent (NACK) | Moderate (CLI / Config) |
| Future Self-Service | Excellent | Limited |
| Multi-Tenancy Readiness | Excellent | Moderate |
| Self-Healing | Excellent | Limited |


## Routes

### What are Routes in NATS Cluster used for?
1. Subject Interest Graph Sharing
2. JetStream Raft Consensus & Data Replication
3. Gossip Auto-Discovery


### Routes Management in VM based Deployments?
1. Static IPs
2. Seed Node - Gossip Pattern
3. Internal Private DNS

Reference: https://docs.nats.io/learn/clustering/forming-a-cluster

## Node Lifecycle Management

### 1. Scaling Nodes
- Add/remove nodes
- rebalancing/step-down leaders of raft groups

### 2. Rolling Upgrade
- version upgrades and patches
- vertical resizing 
- enabling jetstream

### 3. Hot Reload In place
- AuthN and AuthZ changes
- Account changes
- Cert rotation
- log configuration changes
- operation params tuning

> References: 
https://docs.nats.io/reference/config/

## Hot Reload: Supported (Yes)

| Focus Area | Configuration Property | Caveats & Operational Behavior |
|---|---|---|
| **Servers** | `server_name` | Updates server identity in cluster and monitoring reports |
| **Servers** | `server_tags` | In-memory tags updated immediately for stream placement |
| **Clients** | `max_connections` | If lowered below active count, excess connections dropped |
| **Clients** | `max_payload` | Applied immediately to subsequent incoming messages |
| **Clients** | `max_control_line` | Applied immediately to command buffers |
| **Clients** | `ping_interval` / `ping_max` | Applies to subsequent ping timer cycles on live sockets |
| **Clients** | `write_deadline` | Applied to subsequent TCP socket write deadlines |
| **Raft / Cluster** | `cluster.name` | Name must match across all connected peer servers |
| **Raft / Cluster** | `cluster.routes` | Can add/remove route URLs; automatically dials new routes |
| **Raft / Cluster** | `cluster.tls` | Refreshes TLS certs for route mesh; live routes stay open |
| **Raft / Cluster** | `jetstream` (enable/disable) | Enabling starts engine; disabling cleans metadata controller |
| **Raft / Cluster** | `jetstream.max_mem_store` | Dynamic memory quota; if lowered below usage, allocs fail |
| **Raft / Cluster** | `jetstream.max_file_store` | Dynamic disk quota for WAL storage |
| **Raft / Cluster** | `jetstream.sync_interval` | Adjusts periodic fsync frequency on disk streams |
| **Security** | `tls.cert_file` / `key_file` | Zero downtime; live sessions stay, new sessions get new cert |
| **Security** | `tls.ca_file` / `verify` | Reloads CA bundle and client verification requirements |
| **Security** | `authorization.token` | Clients holding old token are immediately disconnected |
| **Security** | `authorization.users` (NKeys) | Added/updated users take effect; removed users disconnected |
| **Security** | `authorization.permissions` | Applied in-memory to live sockets; next disallowed pub/sub blocked |
| **Security** | `accounts` (Multi-Tenancy) | Account maps, imports, and exports update in memory |

---

## Hot Reload: Not Supported (Requires Rolling Restart)

| Focus Area | Configuration Property | Reason & Caveats |
|---|---|---|
| **Servers** | `listen` / `port` / `host` | Core client listener cannot change dynamically; fails reload |
| **Servers** | `client_advertise` | Advertised host to clients cannot change dynamically |
| **Clients** | `max_subscriptions` | Changing this will explicitly fail the reload attempt |
| **Raft / Cluster** | `cluster.listen` / `port` | Route mesh listening port cannot be changed; fails reload |
| **Raft / Cluster** | `jetstream.store_dir` | Cannot change path on active JetStream; fails reload |
| **Raft / Cluster** | `jetstream.domain` | Domain identity cannot be changed dynamically |
| **Security** | `authorization.auth_callout` | Enabling or modifying callout service requires restart |


## Horizontal Scaling of NATS Cluster

### Managed K8s Platforms - GKE, EKS and OCP

**Scaling Up**
* Planned odd-count scaling only: ensure Node Autoscaler or multi-AZ worker pools can add nodes across every availability zone matching pod anti-affinity or topology spread rules.
* Increase NATS cluster replicas via Helm so new pods join the route mesh, enter the JetStream Meta Raft group, and attach zonal network storage; optionally adjust stream replication or placement tags.

**Scaling Down**
* Never use reactive HPA on NATS brokers; keep PodDisruptionBudget, Lame Duck Mode, and zonal network storage enabled so Node Autoscaler drains never break quorum or drop clients.
* For permanent broker shrink, evacuate stream replicas off retiring pods while live, lower cluster replicas via Helm so Lame Duck drains traffic and transfers leadership, then remove dead peers from JetStream metadata and clean up leftover PVCs.