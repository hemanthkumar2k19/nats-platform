# NATS JetStream Observability & Metrics Onboarding Guide

Formal onboarding specification for the Enterprise Observability Platform team to scrape and monitor metrics for the **NATS JetStream** Dev environment. Formatted for Confluence import.

---

## 1. Overview

NATS telemetry is exposed through a single **Prometheus pull endpoint** (`HTTP`/`HTTPS` `/metrics`) managed alongside the NATS cluster.

- **Pull-Only Integration**: The Enterprise Observability Platform scrapes metrics from one endpoint (`1` target aggregates telemetry for all `3` NATS brokers).
- **No NATS Credentials Needed**: The endpoint serves read-only Prometheus text metrics with no NATS authentication required by the scraper.
- **Firewall Onboarding**: SRE exposes the endpoint outside the cluster; the Observability team uses Section 3 to raise the firewall rule from scraper subnets once the destination IP/FQDN is assigned (`TBD`).

---

## 2. Metrics Source & Scrape Behavior

| Attribute | Value / Setting | Notes |
| --- | --- | --- |
| **Metrics Endpoint** | `http(s)://<TBD-BY-SRE>:<7777-or-443>/metrics` | Single endpoint aggregating all `3` NATS brokers (`server_name="nats-0\|1\|2"`). |
| **Format** | Prometheus / OpenMetrics text | Standard pull scrape format. |
| **Deduplication** | Enabled at source | Stream and consumer totals are collected from Raft leaders only to avoid duplicate counts. |
| **Recommended Scrape Interval** | `30s` (or `15s` minimum) | Balanced resolution for Dev troubleshooting without unnecessary poll load. |
| **Recommended Scrape Timeout** | `10s` | Allows sufficient time for the exporter to survey all 3 brokers per scrape. |

---

## 3. Connectivity, Firewall & Verification

### 3.1 Firewall / Network Policy Requirement

| Direction | Source | Destination | Port / Proto | Endpoint Path | Auth | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| **Outbound (from Scraper)** -> **Inbound (to NATS)** | Enterprise Observability Scraper Subnets | `TBD` *(Endpoint IP / DNS provided by SRE)* | `TCP:7777` (`HTTP`) or `TCP:443` (`HTTPS`) | `/metrics` | None | Raise firewall rule once SRE confirms destination IP/FQDN and HTTP vs HTTPS port. |

### 3.2 Prometheus Scrape Config & Verification

```yaml
scrape_configs:
  - job_name: "nats-jetstream-dev"
    metrics_path: /metrics
    scrape_interval: 30s
    scrape_timeout: 10s
    scheme: http # Change to https if SRE exposes TLS on 443
    static_configs:
      - targets:
          - "<TBD-BY-SRE>:7777" # Or :443 if HTTPS
```

Quick connectivity check from the observability collector subnet once firewall access is open:
```bash
curl -s http://<TBD-BY-SRE>:7777/metrics | grep -E "^(nats_up|nats_survey_surveyed_count)"
```

---

## 4. Recommended Metrics to Collect

Collect the curated Dev troubleshooting metric set below (verified against live exporter output in [notes.md](notes.md#L60)) to catch cluster partitions, broker crashes, storage saturation, slow consumers, Raft lag, and consumer delivery bottlenecks early:

| Category | Exact Metric Name | Type | Troubleshooting Purpose |
| --- | --- | --- | --- |
| **Availability & Survey** | `nats_up` | Gauge | `1` when exporter reaches NATS; `0` indicates complete connectivity outage. |
| | `nats_survey_expected_count` | Gauge | Expected broker count (`3`); baseline for availability checks. |
| | `nats_survey_surveyed_count` | Gauge | Brokers responding to survey (`< 3` means a broker is down or unreachable). |
| | `nats_survey_duration_seconds` | Summary | Exporter poll latency across all 3 brokers; spikes show control-plane stress. |
| **Broker Health, CPU & RAM** | `nats_core_uptime` | Gauge | Broker uptime in seconds; sudden drops reveal silent pod crashes/restarts. |
| | `nats_core_cpu_percentage` | Gauge | Per-broker CPU utilization across `nats-[0..2]`. |
| | `nats_core_mem_bytes` | Gauge | Resident memory per broker (detects leaks, dedup bloat, or leader memory skew). |
| | `nats_core_go_memlimit_bytes` | Gauge | Configured Go GC soft ceiling (`GOMEMLIMIT`) for ratio alerting. |
| **Connections, Mesh & Traffic** | `nats_core_route_count` | Gauge | Active inter-broker cluster routes (`< 2` on a 3-node cluster indicates split/mesh failure). |
| | `nats_core_route_pending_bytes` | Gauge | Bytes queued on inter-broker routes (sustained `> 0` signals network backpressure). |
| | `nats_core_rtt_nanoseconds` | Gauge | Network RTT to each broker (spots cross-AZ or host network degradation). |
| | `nats_core_connection_count` | Gauge | Active client sockets per broker (detects connection leaks or reconnect storms). |
| | `nats_core_subs_count` | Gauge | Active subscriptions per broker (detects leaked or missing app subscribers). |
| | `nats_core_slow_consumer_count` | Gauge | Slow consumers throttled/dropped by NATS (`> 0` indicates client cannot keep up). |
| | `nats_core_recv_from_client_msgs_total` | Counter | Client publish message rate (`rate()`) per broker. |
| | `nats_core_sent_to_client_msgs_total` | Counter | Client delivery message rate (`rate()`) per broker. |
| | `nats_core_recv_from_client_bytes_total` | Counter | Client publish throughput (`B/s`) per broker. |
| | `nats_core_sent_to_client_bytes_total` | Counter | Client delivery throughput (`B/s`) per broker. |
| **JetStream Store & API** | `nats_core_jetstream_filestore_used_bytes` | Gauge | Actual JetStream disk bytes consumed per broker. |
| | `nats_core_jetstream_filestore_size_bytes` | Gauge | Configured JetStream storage limit per broker. |
| | `nats_core_jetstream_api_errors` | Counter | Failed `$JS.API.>` calls (surfaces permission errors, bad stream configs, or controller errors). |
| | `nats_core_jetstream_api_pending` | Gauge | Queued `$JS.API.>` requests awaiting handling (detects JetStream control-plane saturation). |
| | `nats_core_account_jetstream_storage_used` | Gauge | Per-account (`DEFAULT`) storage used vs account quota. |
| | `nats_core_account_conn_count` | Gauge | Active client connections per NATS account. |
| **Raft Quorum Health** | `nats_core_jetstream_cluster_raft_group_leader` | Gauge | `1` on Raft group leader; detects missing leaders or frequent leader elections. |
| | `nats_core_jetstream_cluster_raft_group_replica_peer_offline` | Gauge | `1` if any Raft replica peer is offline (degraded `R=3` quorum). |
| | `nats_core_jetstream_cluster_raft_group_replica_peer_current` | Gauge | `1` when replica is caught up; `0` detects lagging replication. |
| **Streams & Consumers** | `nats_stream_total_bytes` | Gauge | Stored bytes per stream (`DEFAULT_EVENTS`, etc.). |
| | `nats_stream_total_messages` | Gauge | Stored message count per stream. |
| | `nats_stream_consumer_count` | Gauge | Active consumers attached per stream. |
| | `nats_consumer_num_pending` | Gauge | Backlog messages waiting to be consumed (detects stopped or under-scaled apps). |
| | `nats_consumer_num_ack_pending` | Gauge | In-flight unacknowledged messages (detects stuck/hanging app consumers). |
| | `nats_consumer_num_redelivered` | Gauge | Message redeliveries (`ackWait` expiries / processing errors in app consumers). |
| | `nats_consumer_num_waiting` | Gauge | Active pull wait requests (drops to `0` if pull consumers disconnect). |

---

## 5. Nominal Alert Thresholds (Operational Health Focus)

Focused on catching actual NATS operational failures or unhealthy trends without Dev noise:

| Alert Condition | Suggested Threshold / Signal | Severity | Operational Meaning |
| --- | --- | --- | --- |
| **NATS Cluster Unreachable / Partial Outage** | `nats_up == 0` or `nats_survey_surveyed_count < nats_survey_expected_count` for `5m` | Critical | One or more brokers are down or network-partitioned. Escalate to SRE/Platform team. |
| **Cluster Route or Raft Quorum Degraded** | `nats_core_route_count < 2` or `nats_core_jetstream_cluster_raft_group_replica_peer_offline == 1` for `5m` | Critical | Broker mesh split or JetStream `R=3` replica offline; quorum at risk. |
| **JetStream Disk Saturation** | `nats_core_jetstream_filestore_used_bytes / nats_core_jetstream_filestore_size_bytes > 0.80` (`> 0.90` Critical) | Warning / Critical | Stream retention/quotas filling disk; nearing `ENOSPC` / write rejection. |
| **Broker Memory Pressure / Frequent Restarts** | `nats_core_mem_bytes / nats_core_go_memlimit_bytes > 0.85` for `10m`, or `changes(nats_core_uptime[15m])` / drop to near `0` | Warning | Approaching `OOMKill` ceiling or broker experiencing repeated restarts. |
| **NATS Processing / Delivery Issues** | `nats_core_slow_consumer_count > 0`, `increase(nats_core_jetstream_api_errors[5m]) > 0`, or sustained rise in `nats_consumer_num_redelivered` | Warning | Slow/stalled app consumers, failed `$JS.API.>` calls, or broken ACK processing. |
