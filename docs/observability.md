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

Quick connectivity check from the observability collector subnet once firewall access is open (use the approved HTTPS scheme and listener port if configured):
```bash
curl -s http://<TBD-BY-SRE>:7777/metrics | grep -E "^(nats_up|nats_survey_surveyed_count)"
```

---

## 4. Recommended Metrics to Collect

Collect the curated Dev troubleshooting metric set below (metric names from a historical exporter capture in [notes.md](notes.md#surveyor-metrics); validate labels and availability on the deployed versions) to catch cluster partitions, broker crashes, storage saturation, slow consumers, Raft lag, and consumer delivery bottlenecks early:

| Category | Exact Metric Name | Type | Troubleshooting Purpose |
| --- | --- | --- | --- |
| **Availability & Survey** | `up` | Gauge (Prometheus generated) | Scrape endpoint reachable and valid; alert when zero or target series missing. |
| | `nats_up` | Gauge | `1` when the exporter is connected to NATS; `0` indicates loss of its NATS connection. |
| | `nats_survey_expected_count` | Gauge | Expected broker count (`3`); baseline for availability checks. |
| | `nats_survey_surveyed_count` | Gauge | Brokers responding to survey (`< 3` means a broker is down or unreachable). |
| | `nats_survey_duration_seconds` | Summary | Exporter poll latency across all 3 brokers; spikes show control-plane stress. |
| **Broker Health, CPU & RAM** | `nats_core_uptime` | Gauge | Broker uptime in seconds; sudden drops reveal silent pod crashes/restarts. |
| | `nats_core_cpu_percentage` | Gauge | Per-broker CPU utilization across `nats-[0..2]`. |
| | `nats_core_mem_bytes` | Gauge | Resident memory per broker (detects leaks, dedup bloat, or leader memory skew). |
| | `nats_core_go_memlimit_bytes` | Gauge | Configured Go GC soft ceiling (`GOMEMLIMIT`) for ratio alerting. |
| **Connections, Mesh & Traffic** | `nats_core_route_count` | Gauge | Active inter-broker route count; compare with the verified topology baseline and broker survey count since pooled routes affect counts. |
| | `nats_core_route_pending_bytes` | Gauge | Bytes queued on inter-broker routes (sustained `> 0` signals network backpressure). |
| | `nats_core_rtt_nanoseconds` | Gauge | Network RTT to each broker (spots cross-AZ or host network degradation). |
| | `nats_core_connection_count` | Gauge | Active client sockets per broker (detects connection leaks or reconnect storms). |
| | `nats_core_subs_count` | Gauge | Active subscriptions per broker (detects leaked or missing app subscribers). |
| | `nats_core_slow_consumer_count` | Gauge | Slow consumers throttled/dropped by NATS (`> 0` indicates client cannot keep up). |
| | `nats_core_recv_from_client_msgs_total` | Counter | Client publish message rate (`rate()`) per broker. |
| | `nats_core_sent_to_client_msgs_total` | Counter | Client delivery message rate (`rate()`) per broker. |
| | `nats_core_recv_from_client_bytes_total` | Counter | Client publish throughput (`B/s`) per broker. |
| | `nats_core_sent_to_client_bytes_total` | Counter | Client delivery throughput (`B/s`) per broker. |
| **JetStream Store & API** | `nats_core_jetstream_filestore_used_bytes` | Gauge | JetStream-reported file store usage per broker; physical PVC consumption also includes other on-disk overhead. |
| | `nats_core_jetstream_filestore_size_bytes` | Gauge | Configured JetStream storage limit per broker (210Gi current Dev). |
| | `nats_core_jetstream_api_errors` | Counter | Failed JetStream API requests; correlate with broker and application authorization logs and controller errors. |
| | `nats_core_jetstream_api_pending` | Gauge | Queued `$JS.API.>` requests awaiting handling (detects JetStream control-plane saturation). |
| | `nats_core_account_jetstream_storage_used` | Gauge | Per-account (`DEFAULT`) storage used vs account quota. |
| | `nats_core_account_conn_count` | Gauge | Active client connections per NATS account. |
| **Kubernetes Storage & Workload** | `kubelet_volume_stats_used_bytes`, `kubelet_volume_stats_capacity_bytes` | Gauges | Actual physical PVC usage; supplied by kubelet/CSI metrics, not Surveyor. Confirm all three claims monitored or use approved CSI/filesystem equivalents. |
| | `kube_pod_container_status_restarts_total` | Counter | Actual broker/container restarts from kube-state-metrics; complement server uptime. |
| | `container_memory_working_set_bytes` | Gauge | Container memory pressure against Kubernetes memory limit; supplied by kubelet/cAdvisor. |
| **Raft Quorum Health** | `nats_core_jetstream_cluster_raft_group_leader` | Gauge | `1` on Raft group leader; detects missing leaders or frequent leader elections. |
| | `nats_core_jetstream_cluster_raft_group_replica_peer_offline` | Gauge | `1` if any Raft replica peer is offline (degraded `R=3` quorum). |
| | `nats_core_jetstream_cluster_raft_group_replica_peer_current` | Gauge | `1` when replica is caught up; `0` detects lagging replication. |
| **Streams & Consumers** | `nats_stream_total_bytes` | Gauge | Stored bytes per stream (`DEFAULT_STREAM`, etc.). |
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
| **Exporter / Scrape Unavailable** | `up{job="nats-jetstream-dev"} == 0` or `absent(up{job="nats-jetstream-dev"})` for `2m` | Critical | Scrape coverage lost; inspect Surveyor, Service/Ingress and firewall. |
| **NATS Cluster Unreachable / Partial Outage** | `nats_up == 0` or `nats_survey_surveyed_count < nats_survey_expected_count` for `5m`; also alert on absent expected NATS series when scrape is up | Critical | One or more brokers are unavailable or survey responses are missing. Escalate to SRE. |
| **Cluster Route or Raft Quorum Degraded** | Sustained route count below verified baseline, `nats_core_jetstream_cluster_raft_group_replica_peer_offline == 1`, or replica `current == 0` for `5m`; verify one elected meta leader and Stream/Consumer health | Critical | Broker mesh or replication degraded; quorum at risk. |
| **JetStream Store Saturation** | `nats_core_jetstream_filestore_used_bytes / nats_core_jetstream_filestore_size_bytes > 0.80` (`> 0.90` Critical) | Warning / Critical | Store limit approaching; inspect account/Stream quotas and retention. |
| **Physical PVC Saturation** | `kubelet_volume_stats_used_bytes / kubelet_volume_stats_capacity_bytes > 0.80` (`> 0.85` Critical), scoped to broker PVCs | Warning / Critical | WAL/compaction and stored messages consuming physical disk. Check CSI and volume expansion. |
| **Broker Memory Pressure / Frequent Restarts** | container working set > 85% of configured container memory limit for `10m`, or `increase(kube_pod_container_status_restarts_total[15m]) > 0`; use `resets(nats_core_uptime[15m]) > 0` as a supplementary server-restart signal | Warning | Approaching `OOMKill` ceiling or broker experiencing repeated restarts. |
| **NATS Processing / Delivery Issues** | `nats_core_slow_consumer_count > 0`, `increase(nats_core_jetstream_api_errors[5m]) > 0`, or sustained positive Consumer backlog, ACK pending near approved limit or redelivery gauge above workload threshold | Warning | Slow/stalled app consumers, failed `$JS.API.>` calls, or broken ACK processing. |


## 6. Monitoring Acceptance & Incident Routing

For each environment, confirm endpoint DNS, listener scheme/port, scrape `up`, the three expected broker labels, account and Stream/Consumer labels, actual PVC metrics and alert delivery. Scope Prometheus rules by job/cluster, broker, PVC, or account/Stream/Consumer as appropriate; confirm metric vector labels before joining or aggregating. Set backlog and ACK thresholds per workload contract. Distinguish sustained error/redelivery conditions from expected smoke tests and planned maintenance. Test missing-series alerts and notification routing. Observability owns rules and scrape targets, SRE owns broker/JetStream incidents, and Application Teams own processing failures. Use [Incident Triage](operations/troubleshooting.md) for diagnosis and escalation.
