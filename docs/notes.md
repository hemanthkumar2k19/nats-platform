# Notes

## Storage Class Recommendations

NATS JetStream uses Raft replication across pods and requires low-latency block storage for file store persistent volumes. Shared network filesystems such as EFS or NFS should be avoided for JetStream storage.

| Platform and Storage Class | Reason |
| :--- | :--- |
| EKS with `gp3` | Provides a baseline of 3,000 IOPS and 125 MB per second regardless of volume size at a lower cost, whereas `gp2` ties IOPS to volume size and throttles small volumes. Use `io2` only when workloads need higher provisioned IOPS. |
| GKE with `premium-rwo` | Uses SSD block storage with higher IOPS per GiB and lower write latency for JetStream Raft writes compared to `standard` or `standard-rwo`. Use `hyperdisk-balanced` on supported nodes for higher throughput. |



## NACK Options

```yaml
# ------------------------------------------------------------------------------
# Reference: jetstream-controller CLI Flags (v0.25.0)
# Source: kubectl exec deploy/nack -- /jetstream-controller --help
# Pass any of these under jetstream.additionalArgs (e.g. ["--sync-interval=15s"])
# ------------------------------------------------------------------------------
# Controller & Reconciliation Flags:
#   -control-loop                 Experimental: Run controller with a full reconciliation control loop
#   -sync-interval duration       Interval to perform scheduled reconcile (default 1m0s)
#   -cleanup-period duration      Period to run object cleanup (default 30s)
#   -crd-connect                  Make NATS connections from CRD config, not global config (ignored in control-loop)
#   -namespace string             Restrict to a namespace
#   -read-only                    Starts the controller without causing changes to the NATS resources
#   -health-probe-bind-address    Probe endpoint bind address (default ":8081")
#   -kubeconfig string            Path to kubeconfig (only required if out-of-cluster)
#   -version                      Print the version and exit
#
# NATS Connection & Security Flags:
#   -s string                     NATS Server URL
#   -creds string                 NATS Credentials
#   -nkey string                  NATS NKey
#   -cache-dir string             Directory to store cached credential and TLS files
#   -tlsca string                 NATS TLS certificate authority chain
#   -tlscert string               NATS TLS public certificate
#   -tlskey string                NATS TLS private key
#   -tlsfirst                     Force explicit TLS without waiting for Server INFO
#
# Logging Flags (klog):
#   -v value                      Log level verbosity
#   -vmodule value                Comma-separated list of pattern=N settings for file-filtered logging
#   -logtostderr                  Log to stderr instead of files (default true)
#   -alsologtostderr              Log to stderr as well as files
#   -stderrthreshold value        Log threshold for stderr (default 2)
#   -legacy_stderr_threshold_behavior  Honor/ignore stderrthreshold when logtostderr=true (default true)
#   -log_dir string               Write log files in this directory
#   -log_file string              Use this log file
#   -log_file_max_size uint       Max log file size in MB, 0 = unlimited (default 1800)
#   -log_backtrace_at value       Emit stack trace at file:N
#   -add_dir_header               Add file directory to log message header
#   -one_output                   Write logs only to their native severity level
#   -skip_headers                 Avoid header prefixes in log messages
#   -skip_log_headers             Avoid headers when opening log files
```

## Surveyor Metrics

*(Historical Prometheus `/metrics` capture from a local Dev run. The `DEFAULT_STREAM` / `default-consumer` labels match the current defaults; numeric capacity, server IDs and runtime measurements belong to that earlier run. Validate deployed metric names and labels before enabling alerts.)*

```text
# HELP nats_consumer_ack_floor_consumer_seq Number of ack floor consumer seq from a consumer
# TYPE nats_consumer_ack_floor_consumer_seq gauge
nats_consumer_ack_floor_consumer_seq{account="DEFAULT",account_name="DEFAULT",cluster_name="nats",consumer_leader="nats-2",consumer_name="default-consumer",raft_group="C-R3F-Ls56LEuI",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",stream="DEFAULT_STREAM",stream_leader="nats-2"} 0
# HELP nats_consumer_ack_floor_stream_seq Number of ack floor stream seq from a consumer
# TYPE nats_consumer_ack_floor_stream_seq gauge
nats_consumer_ack_floor_stream_seq{account="DEFAULT",account_name="DEFAULT",cluster_name="nats",consumer_leader="nats-2",consumer_name="default-consumer",raft_group="C-R3F-Ls56LEuI",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",stream="DEFAULT_STREAM",stream_leader="nats-2"} 0
# HELP nats_consumer_delivered_consumer_seq Latest consumer sequence number of a stream consumer
# TYPE nats_consumer_delivered_consumer_seq gauge
nats_consumer_delivered_consumer_seq{account="DEFAULT",account_name="DEFAULT",cluster_name="nats",consumer_leader="nats-2",consumer_name="default-consumer",raft_group="C-R3F-Ls56LEuI",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",stream="DEFAULT_STREAM",stream_leader="nats-2"} 0
# HELP nats_consumer_delivered_stream_seq Latest stream sequence number of a stream
# TYPE nats_consumer_delivered_stream_seq gauge
nats_consumer_delivered_stream_seq{account="DEFAULT",account_name="DEFAULT",cluster_name="nats",consumer_leader="nats-2",consumer_name="default-consumer",raft_group="C-R3F-Ls56LEuI",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",stream="DEFAULT_STREAM",stream_leader="nats-2"} 0
# HELP nats_consumer_num_ack_pending Number of pending acks from a consumer
# TYPE nats_consumer_num_ack_pending gauge
nats_consumer_num_ack_pending{account="DEFAULT",account_name="DEFAULT",cluster_name="nats",consumer_leader="nats-2",consumer_name="default-consumer",raft_group="C-R3F-Ls56LEuI",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",stream="DEFAULT_STREAM",stream_leader="nats-2"} 0
# HELP nats_consumer_num_pending Number of pending messages from a consumer
# TYPE nats_consumer_num_pending gauge
nats_consumer_num_pending{account="DEFAULT",account_name="DEFAULT",cluster_name="nats",consumer_leader="nats-2",consumer_name="default-consumer",raft_group="C-R3F-Ls56LEuI",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",stream="DEFAULT_STREAM",stream_leader="nats-2"} 0
# HELP nats_consumer_num_redelivered Number of redelivered messages from a consumer
# TYPE nats_consumer_num_redelivered gauge
nats_consumer_num_redelivered{account="DEFAULT",account_name="DEFAULT",cluster_name="nats",consumer_leader="nats-2",consumer_name="default-consumer",raft_group="C-R3F-Ls56LEuI",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",stream="DEFAULT_STREAM",stream_leader="nats-2"} 0
# HELP nats_consumer_num_waiting Number of inflight fetch requests from a pull consumer
# TYPE nats_consumer_num_waiting gauge
nats_consumer_num_waiting{account="DEFAULT",account_name="DEFAULT",cluster_name="nats",consumer_leader="nats-2",consumer_name="default-consumer",raft_group="C-R3F-Ls56LEuI",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",stream="DEFAULT_STREAM",stream_leader="nats-2"} 0
# HELP nats_core_account_bytes_recv The number of bytes received on this account across all connections
# TYPE nats_core_account_bytes_recv counter
nats_core_account_bytes_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_bytes_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_bytes_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_bytes_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 295485
nats_core_account_bytes_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 300520
nats_core_account_bytes_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 287505
nats_core_account_bytes_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 84
nats_core_account_bytes_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 802
nats_core_account_bytes_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 785
# HELP nats_core_account_bytes_sent The number of bytes sent on this account across all connections
# TYPE nats_core_account_bytes_sent counter
nats_core_account_bytes_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_bytes_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_bytes_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_bytes_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 274906
nats_core_account_bytes_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 327615
nats_core_account_bytes_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 296298
nats_core_account_bytes_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 7989
nats_core_account_bytes_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 20726
nats_core_account_bytes_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 12730
# HELP nats_core_account_client_bytes_recv The number of bytes received on this account via a client connection
# TYPE nats_core_account_client_bytes_recv counter
nats_core_account_client_bytes_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_client_bytes_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_client_bytes_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_client_bytes_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_client_bytes_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 183
nats_core_account_client_bytes_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_client_bytes_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 48
nats_core_account_client_bytes_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 769
nats_core_account_client_bytes_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 785
# HELP nats_core_account_client_bytes_sent The number of bytes sent on this account via a client connection
# TYPE nats_core_account_client_bytes_sent counter
nats_core_account_client_bytes_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_client_bytes_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_client_bytes_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_client_bytes_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_client_bytes_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 15492
nats_core_account_client_bytes_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_client_bytes_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 7956
nats_core_account_client_bytes_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 20690
nats_core_account_client_bytes_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 12580
# HELP nats_core_account_client_msgs_recv The number of messages received on this account via a client connection
# TYPE nats_core_account_client_msgs_recv counter
nats_core_account_client_msgs_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_client_msgs_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_client_msgs_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_client_msgs_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_client_msgs_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 4
nats_core_account_client_msgs_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_client_msgs_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 15
nats_core_account_client_msgs_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 24
nats_core_account_client_msgs_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 22
# HELP nats_core_account_client_msgs_sent The number of messages sent on this account via a client connection
# TYPE nats_core_account_client_msgs_sent counter
nats_core_account_client_msgs_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_client_msgs_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_client_msgs_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_client_msgs_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_client_msgs_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 9
nats_core_account_client_msgs_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_client_msgs_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 15
nats_core_account_client_msgs_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 23
nats_core_account_client_msgs_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 20
# HELP nats_core_account_conn_count The number of client connections to this account
# TYPE nats_core_account_conn_count gauge
nats_core_account_conn_count{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_conn_count{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_conn_count{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_conn_count{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_conn_count{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1
nats_core_account_conn_count{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_conn_count{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 1
nats_core_account_conn_count{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_conn_count{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_account_count The number of accounts detected
# TYPE nats_core_account_count gauge
nats_core_account_count 3
# HELP nats_core_account_gateway_bytes_recv The number of bytes received on this account via a gateway connection
# TYPE nats_core_account_gateway_bytes_recv counter
nats_core_account_gateway_bytes_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_gateway_bytes_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_gateway_bytes_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_gateway_bytes_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_gateway_bytes_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_gateway_bytes_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_gateway_bytes_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_gateway_bytes_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_gateway_bytes_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_account_gateway_bytes_sent The number of bytes sent on this account via a gateway connection
# TYPE nats_core_account_gateway_bytes_sent counter
nats_core_account_gateway_bytes_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_gateway_bytes_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_gateway_bytes_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_gateway_bytes_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_gateway_bytes_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_gateway_bytes_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_gateway_bytes_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_gateway_bytes_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_gateway_bytes_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_account_gateway_msgs_recv The number of messages received on this account via a gateway connection
# TYPE nats_core_account_gateway_msgs_recv counter
nats_core_account_gateway_msgs_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_gateway_msgs_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_gateway_msgs_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_gateway_msgs_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_gateway_msgs_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_gateway_msgs_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_gateway_msgs_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_gateway_msgs_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_gateway_msgs_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_account_gateway_msgs_sent The number of messages sent on this account via a gateway connection
# TYPE nats_core_account_gateway_msgs_sent counter
nats_core_account_gateway_msgs_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_gateway_msgs_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_gateway_msgs_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_gateway_msgs_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_gateway_msgs_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_gateway_msgs_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_gateway_msgs_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_gateway_msgs_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_gateway_msgs_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_account_jetstream_consumer_count The number of consumers per stream for this account
# TYPE nats_core_account_jetstream_consumer_count gauge
nats_core_account_jetstream_consumer_count{account="DEFAULT",account_name="DEFAULT",raft_group="S-R3F-m6laGxRv",stream="DEFAULT_STREAM"} 1
# HELP nats_core_account_jetstream_enabled Whether JetStream is enabled or not for this account
# TYPE nats_core_account_jetstream_enabled gauge
nats_core_account_jetstream_enabled{account="$G",account_name="$G"} 0
nats_core_account_jetstream_enabled{account="$SYS",account_name="$SYS"} 0
nats_core_account_jetstream_enabled{account="DEFAULT",account_name="DEFAULT"} 1
# HELP nats_core_account_jetstream_memory_reserved The number of bytes reserved by JetStream memory
# TYPE nats_core_account_jetstream_memory_reserved gauge
nats_core_account_jetstream_memory_reserved{account="$G",account_name="$G"} 0
nats_core_account_jetstream_memory_reserved{account="$SYS",account_name="$SYS"} 0
nats_core_account_jetstream_memory_reserved{account="DEFAULT",account_name="DEFAULT"} 0
# HELP nats_core_account_jetstream_memory_used The number of bytes used by JetStream memory
# TYPE nats_core_account_jetstream_memory_used gauge
nats_core_account_jetstream_memory_used{account="$G",account_name="$G"} 0
nats_core_account_jetstream_memory_used{account="$SYS",account_name="$SYS"} 0
nats_core_account_jetstream_memory_used{account="DEFAULT",account_name="DEFAULT"} 0
# HELP nats_core_account_jetstream_replica_count The number of replicas per stream for this account
# TYPE nats_core_account_jetstream_replica_count gauge
nats_core_account_jetstream_replica_count{account="DEFAULT",account_name="DEFAULT",raft_group="S-R3F-m6laGxRv",stream="DEFAULT_STREAM"} 3
# HELP nats_core_account_jetstream_storage_reserved The number of bytes reserved by JetStream storage
# TYPE nats_core_account_jetstream_storage_reserved gauge
nats_core_account_jetstream_storage_reserved{account="$G",account_name="$G"} 0
nats_core_account_jetstream_storage_reserved{account="$SYS",account_name="$SYS"} 0
nats_core_account_jetstream_storage_reserved{account="DEFAULT",account_name="DEFAULT"} 1.610612736e+09
# HELP nats_core_account_jetstream_storage_used The number of bytes used by JetStream storage
# TYPE nats_core_account_jetstream_storage_used gauge
nats_core_account_jetstream_storage_used{account="$G",account_name="$G"} 0
nats_core_account_jetstream_storage_used{account="$SYS",account_name="$SYS"} 0
nats_core_account_jetstream_storage_used{account="DEFAULT",account_name="DEFAULT"} 0
# HELP nats_core_account_jetstream_stream_count The number of streams in this account
# TYPE nats_core_account_jetstream_stream_count gauge
nats_core_account_jetstream_stream_count{account="$G",account_name="$G"} 0
nats_core_account_jetstream_stream_count{account="$SYS",account_name="$SYS"} 0
nats_core_account_jetstream_stream_count{account="DEFAULT",account_name="DEFAULT"} 1
# HELP nats_core_account_jetstream_tiered_storage_reserved The number of bytes reserved by JetStream storage tier
# TYPE nats_core_account_jetstream_tiered_storage_reserved gauge
nats_core_account_jetstream_tiered_storage_reserved{account="DEFAULT",account_name="DEFAULT",tier="R3"} 2.68435456e+08
# HELP nats_core_account_jetstream_tiered_storage_used The number of bytes used by JetStream storage tier
# TYPE nats_core_account_jetstream_tiered_storage_used gauge
nats_core_account_jetstream_tiered_storage_used{account="DEFAULT",account_name="DEFAULT",tier="R3"} 0
# HELP nats_core_account_leaf_bytes_recv The number of bytes received on this account via a leafnode connection
# TYPE nats_core_account_leaf_bytes_recv counter
nats_core_account_leaf_bytes_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_leaf_bytes_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_leaf_bytes_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_leaf_bytes_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_leaf_bytes_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_leaf_bytes_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_leaf_bytes_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_leaf_bytes_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_leaf_bytes_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_account_leaf_bytes_sent The number of bytes sent on this account via a leafnode connection
# TYPE nats_core_account_leaf_bytes_sent counter
nats_core_account_leaf_bytes_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_leaf_bytes_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_leaf_bytes_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_leaf_bytes_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_leaf_bytes_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_leaf_bytes_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_leaf_bytes_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_leaf_bytes_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_leaf_bytes_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_account_leaf_count The number of leafnode connections to this account
# TYPE nats_core_account_leaf_count gauge
nats_core_account_leaf_count{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_leaf_count{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_leaf_count{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_leaf_count{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_leaf_count{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_leaf_count{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_leaf_count{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_leaf_count{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_leaf_count{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_account_leaf_msgs_recv The number of messages received on this account via a leafnode connection
# TYPE nats_core_account_leaf_msgs_recv counter
nats_core_account_leaf_msgs_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_leaf_msgs_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_leaf_msgs_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_leaf_msgs_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_leaf_msgs_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_leaf_msgs_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_leaf_msgs_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_leaf_msgs_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_leaf_msgs_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_account_leaf_msgs_sent The number of messages sent on this account via a leafnode connection
# TYPE nats_core_account_leaf_msgs_sent counter
nats_core_account_leaf_msgs_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_leaf_msgs_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_leaf_msgs_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_leaf_msgs_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_leaf_msgs_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_leaf_msgs_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_leaf_msgs_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_leaf_msgs_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_leaf_msgs_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_account_msgs_recv The number of messages received on this account across all connections
# TYPE nats_core_account_msgs_recv counter
nats_core_account_msgs_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_msgs_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_msgs_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_msgs_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 1230
nats_core_account_msgs_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1371
nats_core_account_msgs_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 1339
nats_core_account_msgs_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 17
nats_core_account_msgs_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 25
nats_core_account_msgs_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 22
# HELP nats_core_account_msgs_sent The number of messages sent on this account across all connections
# TYPE nats_core_account_msgs_sent counter
nats_core_account_msgs_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_msgs_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_msgs_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_msgs_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 1187
nats_core_account_msgs_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1411
nats_core_account_msgs_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 1347
nats_core_account_msgs_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 16
nats_core_account_msgs_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 25
nats_core_account_msgs_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 22
# HELP nats_core_account_route_bytes_recv The number of bytes received on this account via a route connection
# TYPE nats_core_account_route_bytes_recv counter
nats_core_account_route_bytes_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_route_bytes_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_route_bytes_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_route_bytes_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 295485
nats_core_account_route_bytes_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 300337
nats_core_account_route_bytes_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 287505
nats_core_account_route_bytes_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 36
nats_core_account_route_bytes_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 33
nats_core_account_route_bytes_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_account_route_bytes_sent The number of bytes sent on this account via a route connection
# TYPE nats_core_account_route_bytes_sent counter
nats_core_account_route_bytes_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_route_bytes_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_route_bytes_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_route_bytes_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 274906
nats_core_account_route_bytes_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 312123
nats_core_account_route_bytes_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 296298
nats_core_account_route_bytes_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 33
nats_core_account_route_bytes_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 36
nats_core_account_route_bytes_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 150
# HELP nats_core_account_route_msgs_recv The number of messages received on this account via a route connection
# TYPE nats_core_account_route_msgs_recv counter
nats_core_account_route_msgs_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_route_msgs_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_route_msgs_recv{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_route_msgs_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 1230
nats_core_account_route_msgs_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1367
nats_core_account_route_msgs_recv{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 1339
nats_core_account_route_msgs_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 2
nats_core_account_route_msgs_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1
nats_core_account_route_msgs_recv{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_account_route_msgs_sent The number of messages sent on this account via a route connection
# TYPE nats_core_account_route_msgs_sent counter
nats_core_account_route_msgs_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_route_msgs_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_route_msgs_sent{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_route_msgs_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 1187
nats_core_account_route_msgs_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1402
nats_core_account_route_msgs_sent{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 1347
nats_core_account_route_msgs_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 1
nats_core_account_route_msgs_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 2
nats_core_account_route_msgs_sent{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 2
# HELP nats_core_account_slow_consumer_count The number of slow consumers detected in this account
# TYPE nats_core_account_slow_consumer_count gauge
nats_core_account_slow_consumer_count{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_slow_consumer_count{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_slow_consumer_count{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_slow_consumer_count{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_slow_consumer_count{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_slow_consumer_count{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_slow_consumer_count{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_slow_consumer_count{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_slow_consumer_count{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_account_sub_count The number of subscriptions on this account
# TYPE nats_core_account_sub_count gauge
nats_core_account_sub_count{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 5
nats_core_account_sub_count{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 5
nats_core_account_sub_count{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 5
nats_core_account_sub_count{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 235
nats_core_account_sub_count{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 235
nats_core_account_sub_count{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 235
nats_core_account_sub_count{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 11
nats_core_account_sub_count{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 11
nats_core_account_sub_count{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 11
# HELP nats_core_account_total_conn_count The combined current number of client and leafnode connections to this account
# TYPE nats_core_account_total_conn_count gauge
nats_core_account_total_conn_count{account="$G",account_name="$G",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_total_conn_count{account="$G",account_name="$G",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_total_conn_count{account="$G",account_name="$G",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_total_conn_count{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_account_total_conn_count{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1
nats_core_account_total_conn_count{account="$SYS",account_name="$SYS",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
nats_core_account_total_conn_count{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 1
nats_core_account_total_conn_count{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_account_total_conn_count{account="DEFAULT",account_name="DEFAULT",server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_active_account_count Number of active accounts gauge
# TYPE nats_core_active_account_count gauge
nats_core_active_account_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 2
nats_core_active_account_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 2
nats_core_active_account_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 2
# HELP nats_core_connection_count Current number of client connections gauge
# TYPE nats_core_connection_count gauge
nats_core_connection_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 1
nats_core_connection_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1
nats_core_connection_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_core_count Machine cores gauge
# TYPE nats_core_core_count gauge
nats_core_core_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 6
nats_core_core_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 6
nats_core_core_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 6
# HELP nats_core_cpu_percentage Server cpu utilization gauge
# TYPE nats_core_cpu_percentage gauge
nats_core_cpu_percentage{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_cpu_percentage{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_cpu_percentage{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 1
# HELP nats_core_gateway_count Number of active gateways gauge
# TYPE nats_core_gateway_count gauge
nats_core_gateway_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_gateway_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_gateway_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_go_memlimit_bytes Server GOMEMLIMIT gauge (0 if not set)
# TYPE nats_core_go_memlimit_bytes gauge
nats_core_go_memlimit_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 4.194304e+08
nats_core_go_memlimit_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 4.194304e+08
nats_core_go_memlimit_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 4.194304e+08
# HELP nats_core_gomaxprocs Server GOMAXPROCS gauge (maximum number of threads to use for running goroutines at once)
# TYPE nats_core_gomaxprocs gauge
nats_core_gomaxprocs{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 2
nats_core_gomaxprocs{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 2
nats_core_gomaxprocs{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 2
# HELP nats_core_info General Server information Summary gauge
# TYPE nats_core_info gauge
nats_core_info{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_version="2.15.3"} 1
nats_core_info{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_version="2.15.3"} 1
nats_core_info{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_version="2.15.3"} 1
# HELP nats_core_jetstream_accounts Number of NATS Accounts present on a Jetstream server
# TYPE nats_core_jetstream_accounts gauge
nats_core_jetstream_accounts{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 1
nats_core_jetstream_accounts{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1
nats_core_jetstream_accounts{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 1
# HELP nats_core_jetstream_api_errors Number of Jetstream API Errors. Value is 0 when server starts
# TYPE nats_core_jetstream_api_errors counter
nats_core_jetstream_api_errors{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_jetstream_api_errors{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 16
nats_core_jetstream_api_errors{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_jetstream_api_pending Number of Jetstream API in the queue waiting to be processed
# TYPE nats_core_jetstream_api_pending gauge
nats_core_jetstream_api_pending{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_jetstream_api_pending{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_jetstream_api_pending{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_jetstream_api_requests Number of Jetstream API Requests processed. Value is 0 when server starts
# TYPE nats_core_jetstream_api_requests counter
nats_core_jetstream_api_requests{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 12
nats_core_jetstream_api_requests{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 23
nats_core_jetstream_api_requests{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 22
# HELP nats_core_jetstream_cluster_raft_group_info Provides metadata about a RAFT Group
# TYPE nats_core_jetstream_cluster_raft_group_info gauge
nats_core_jetstream_cluster_raft_group_info{cluster_name="_meta_",jetstream_domain="Default",leader="nats-0",raft_group="_meta_",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 1
nats_core_jetstream_cluster_raft_group_info{cluster_name="_meta_",jetstream_domain="Default",leader="nats-0",raft_group="_meta_",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 1
nats_core_jetstream_cluster_raft_group_info{cluster_name="nats",jetstream_domain="Default",leader="nats-0",raft_group="_meta_",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1
# HELP nats_core_jetstream_cluster_raft_group_leader 1 if this server is leader of raft group, 0 otherwise
# TYPE nats_core_jetstream_cluster_raft_group_leader gauge
nats_core_jetstream_cluster_raft_group_leader{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_jetstream_cluster_raft_group_leader{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1
nats_core_jetstream_cluster_raft_group_leader{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_jetstream_cluster_raft_group_replica_peer_active Jetstream RAFT Group Peer last Active time. Very large values may imply raft is stalled
# TYPE nats_core_jetstream_cluster_raft_group_replica_peer_active gauge
nats_core_jetstream_cluster_raft_group_replica_peer_active{cluster_name="nats",peer="nats-1",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 3.56967516e+08
nats_core_jetstream_cluster_raft_group_replica_peer_active{cluster_name="nats",peer="nats-2",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 3.56960099e+08
# HELP nats_core_jetstream_cluster_raft_group_replica_peer_current Jetstream RAFT Group Peer is current: 1 or not: 0
# TYPE nats_core_jetstream_cluster_raft_group_replica_peer_current gauge
nats_core_jetstream_cluster_raft_group_replica_peer_current{cluster_name="nats",peer="nats-1",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1
nats_core_jetstream_cluster_raft_group_replica_peer_current{cluster_name="nats",peer="nats-2",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1
# HELP nats_core_jetstream_cluster_raft_group_replica_peer_offline Jetstream RAFT Group Peer is offline: 1 or online: 0
# TYPE nats_core_jetstream_cluster_raft_group_replica_peer_offline gauge
nats_core_jetstream_cluster_raft_group_replica_peer_offline{cluster_name="nats",peer="nats-1",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_jetstream_cluster_raft_group_replica_peer_offline{cluster_name="nats",peer="nats-2",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
# HELP nats_core_jetstream_cluster_raft_group_replicas Info about replicas from leaders perspective
# TYPE nats_core_jetstream_cluster_raft_group_replicas gauge
nats_core_jetstream_cluster_raft_group_replicas{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_jetstream_cluster_raft_group_replicas{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 2
nats_core_jetstream_cluster_raft_group_replicas{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_jetstream_cluster_raft_group_size Number of peers in a RAFT group
# TYPE nats_core_jetstream_cluster_raft_group_size gauge
nats_core_jetstream_cluster_raft_group_size{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 3
nats_core_jetstream_cluster_raft_group_size{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 3
nats_core_jetstream_cluster_raft_group_size{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 3
# HELP nats_core_jetstream_enabled 1 if Jetstream is enabled, 0 otherwise.  A gauge.
# TYPE nats_core_jetstream_enabled gauge
nats_core_jetstream_enabled{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 1
nats_core_jetstream_enabled{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1
nats_core_jetstream_enabled{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 1
# HELP nats_core_jetstream_filestore_reserved_bytes Account Reservations of jetstream filesystem storage in bytes
# TYPE nats_core_jetstream_filestore_reserved_bytes gauge
nats_core_jetstream_filestore_reserved_bytes{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 2.68435456e+08
nats_core_jetstream_filestore_reserved_bytes{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 2.68435456e+08
nats_core_jetstream_filestore_reserved_bytes{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 2.68435456e+08
# HELP nats_core_jetstream_filestore_size_bytes Capacity of jetstream filesystem storage in bytes
# TYPE nats_core_jetstream_filestore_size_bytes gauge
nats_core_jetstream_filestore_size_bytes{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 1.073741824e+09
nats_core_jetstream_filestore_size_bytes{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1.073741824e+09
nats_core_jetstream_filestore_size_bytes{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 1.073741824e+09
# HELP nats_core_jetstream_filestore_used_bytes Consumption of jetstream filesystem storage in bytes
# TYPE nats_core_jetstream_filestore_used_bytes gauge
nats_core_jetstream_filestore_used_bytes{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_jetstream_filestore_used_bytes{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_jetstream_filestore_used_bytes{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_jetstream_ha_assets Number of HA (R>1) assets used by NATS
# TYPE nats_core_jetstream_ha_assets gauge
nats_core_jetstream_ha_assets{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 3
nats_core_jetstream_ha_assets{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 3
nats_core_jetstream_ha_assets{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 3
# HELP nats_core_jetstream_info  Always 1. Contains metadata for cross-reference from other time-series
# TYPE nats_core_jetstream_info gauge
nats_core_jetstream_info{server_cluster="nats",server_domain="Default",server_host="0.0.0.0",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_jetstream="true",server_name="nats-1",server_version="2.15.3"} 1
nats_core_jetstream_info{server_cluster="nats",server_domain="Default",server_host="0.0.0.0",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_jetstream="true",server_name="nats-0",server_version="2.15.3"} 1
nats_core_jetstream_info{server_cluster="nats",server_domain="Default",server_host="0.0.0.0",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_jetstream="true",server_name="nats-2",server_version="2.15.3"} 1
# HELP nats_core_jetstream_memstore_reserved_bytes Account Reservations of  jetstream in-memory store in bytes
# TYPE nats_core_jetstream_memstore_reserved_bytes gauge
nats_core_jetstream_memstore_reserved_bytes{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_jetstream_memstore_reserved_bytes{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_jetstream_memstore_reserved_bytes{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_jetstream_memstore_size_bytes Capacity of jetstream in-memory store in bytes
# TYPE nats_core_jetstream_memstore_size_bytes gauge
nats_core_jetstream_memstore_size_bytes{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_jetstream_memstore_size_bytes{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_jetstream_memstore_size_bytes{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_jetstream_memstore_used_bytes Consumption of jetstream in-memory store in bytes
# TYPE nats_core_jetstream_memstore_used_bytes gauge
nats_core_jetstream_memstore_used_bytes{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_jetstream_memstore_used_bytes{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_jetstream_memstore_used_bytes{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_jetstream_meta_snapshot_last_duration_seconds Duration of the last meta snapshot in seconds
# TYPE nats_core_jetstream_meta_snapshot_last_duration_seconds gauge
nats_core_jetstream_meta_snapshot_last_duration_seconds{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 4.7625e-05
nats_core_jetstream_meta_snapshot_last_duration_seconds{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 5.0458e-05
nats_core_jetstream_meta_snapshot_last_duration_seconds{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 5.0917e-05
# HELP nats_core_jetstream_meta_snapshot_last_timestamp_seconds Timestamp of the last meta snapshot as Unix epoch in seconds
# TYPE nats_core_jetstream_meta_snapshot_last_timestamp_seconds gauge
nats_core_jetstream_meta_snapshot_last_timestamp_seconds{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 1.796293236e+09
nats_core_jetstream_meta_snapshot_last_timestamp_seconds{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1.796293235e+09
nats_core_jetstream_meta_snapshot_last_timestamp_seconds{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 1.796293237e+09
# HELP nats_core_jetstream_meta_snapshot_pending_bytes Size in bytes of pending entries awaiting meta snapshot
# TYPE nats_core_jetstream_meta_snapshot_pending_bytes gauge
nats_core_jetstream_meta_snapshot_pending_bytes{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_jetstream_meta_snapshot_pending_bytes{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_jetstream_meta_snapshot_pending_bytes{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_jetstream_meta_snapshot_pending_entries Number of pending entries awaiting meta snapshot
# TYPE nats_core_jetstream_meta_snapshot_pending_entries gauge
nats_core_jetstream_meta_snapshot_pending_entries{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_jetstream_meta_snapshot_pending_entries{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_jetstream_meta_snapshot_pending_entries{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_jetstream_server_jetstream_disabled JetStream disabled or not
# TYPE nats_core_jetstream_server_jetstream_disabled gauge
nats_core_jetstream_server_jetstream_disabled{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_jetstream_server_jetstream_disabled{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_jetstream_server_jetstream_disabled{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_jetstream_server_max_memory JetStream Max Memory
# TYPE nats_core_jetstream_server_max_memory gauge
nats_core_jetstream_server_max_memory{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_jetstream_server_max_memory{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_jetstream_server_max_memory{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_jetstream_server_max_storage JetStream Max Storage
# TYPE nats_core_jetstream_server_max_storage gauge
nats_core_jetstream_server_max_storage{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 1.073741824e+09
nats_core_jetstream_server_max_storage{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1.073741824e+09
nats_core_jetstream_server_max_storage{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 1.073741824e+09
# HELP nats_core_jetstream_server_total_consumer_leaders Number of consumer leaders on this server (sum across servers gives total consumer count)
# TYPE nats_core_jetstream_server_total_consumer_leaders gauge
nats_core_jetstream_server_total_consumer_leaders{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_jetstream_server_total_consumer_leaders{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_jetstream_server_total_consumer_leaders{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 1
# HELP nats_core_jetstream_server_total_consumers Number of consumer replicas on this server (includes R1 consumers)
# TYPE nats_core_jetstream_server_total_consumers gauge
nats_core_jetstream_server_total_consumers{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 1
nats_core_jetstream_server_total_consumers{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1
nats_core_jetstream_server_total_consumers{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 1
# HELP nats_core_jetstream_server_total_message_bytes Total number of bytes stored in JetStream
# TYPE nats_core_jetstream_server_total_message_bytes gauge
nats_core_jetstream_server_total_message_bytes{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_jetstream_server_total_message_bytes{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_jetstream_server_total_message_bytes{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_jetstream_server_total_messages Total number of stored messages in JetStream
# TYPE nats_core_jetstream_server_total_messages gauge
nats_core_jetstream_server_total_messages{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_jetstream_server_total_messages{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_jetstream_server_total_messages{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_jetstream_server_total_stream_leaders Number of stream leaders on this server (sum across servers gives total stream count)
# TYPE nats_core_jetstream_server_total_stream_leaders gauge
nats_core_jetstream_server_total_stream_leaders{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_jetstream_server_total_stream_leaders{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_jetstream_server_total_stream_leaders{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 1
# HELP nats_core_jetstream_server_total_streams Number of stream replicas on this server (includes R1 streams)
# TYPE nats_core_jetstream_server_total_streams gauge
nats_core_jetstream_server_total_streams{cluster_name="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 1
nats_core_jetstream_server_total_streams{cluster_name="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1
nats_core_jetstream_server_total_streams{cluster_name="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 1
# HELP nats_core_mem_bytes Server memory gauge
# TYPE nats_core_mem_bytes gauge
nats_core_mem_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 2.1880832e+07
nats_core_mem_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 2.2409216e+07
nats_core_mem_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 2.1884928e+07
# HELP nats_core_raftz_meta_applied Highest applied log entry index of the meta Raft group
# TYPE nats_core_raftz_meta_applied gauge
nats_core_raftz_meta_applied{cluster_name="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_id="nats",server_name="nats-1"} 8
nats_core_raftz_meta_applied{cluster_name="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_id="nats",server_name="nats-0"} 8
nats_core_raftz_meta_applied{cluster_name="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_id="nats",server_name="nats-2"} 8
# HELP nats_core_raftz_meta_committed Highest committed log entry index of the meta Raft group
# TYPE nats_core_raftz_meta_committed gauge
nats_core_raftz_meta_committed{cluster_name="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_id="nats",server_name="nats-1"} 8
nats_core_raftz_meta_committed{cluster_name="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_id="nats",server_name="nats-0"} 8
nats_core_raftz_meta_committed{cluster_name="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_id="nats",server_name="nats-2"} 8
# HELP nats_core_raftz_meta_pindex Log entry index at last snapshot of the meta Raft group
# TYPE nats_core_raftz_meta_pindex gauge
nats_core_raftz_meta_pindex{cluster_name="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_id="nats",server_name="nats-1"} 8
nats_core_raftz_meta_pindex{cluster_name="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_id="nats",server_name="nats-0"} 8
nats_core_raftz_meta_pindex{cluster_name="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_id="nats",server_name="nats-2"} 8
# HELP nats_core_recv_bytes Number of bytes received by the server from all connections including clients, routes, gateways and leafnodes counter
# TYPE nats_core_recv_bytes counter
nats_core_recv_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 295425
nats_core_recv_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 295336
nats_core_recv_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 288146
# HELP nats_core_recv_from_client_bytes_total Number of bytes received by the server from client connections (excludes routes, gateways, leafnodes) counter
# TYPE nats_core_recv_from_client_bytes_total counter
nats_core_recv_from_client_bytes_total{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 48
nats_core_recv_from_client_bytes_total{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 808
nats_core_recv_from_client_bytes_total{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 785
# HELP nats_core_recv_from_client_msgs_total Number of messages received by the server from client connections (excludes routes, gateways, leafnodes) counter
# TYPE nats_core_recv_from_client_msgs_total counter
nats_core_recv_from_client_msgs_total{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 15
nats_core_recv_from_client_msgs_total{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 26
nats_core_recv_from_client_msgs_total{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 22
# HELP nats_core_recv_msgs_count Number of messages received by the server from all connections including clients, routes, gateways and leafnodes counter
# TYPE nats_core_recv_msgs_count counter
nats_core_recv_msgs_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 1245
nats_core_recv_msgs_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1390
nats_core_recv_msgs_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 1359
# HELP nats_core_route_count Number of active routes gauge
# TYPE nats_core_route_count gauge
nats_core_route_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 8
nats_core_route_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 8
nats_core_route_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 8
# HELP nats_core_route_pending_bytes Number of bytes pending in the route gauge
# TYPE nats_core_route_pending_bytes gauge
nats_core_route_pending_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-0",server_route_name_id="10"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-0",server_route_name_id="11"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-0",server_route_name_id="12"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-0",server_route_name_id="9"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-2",server_route_name_id="13"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-2",server_route_name_id="14"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-2",server_route_name_id="15"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-2",server_route_name_id="16"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-1",server_route_name_id="10"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-1",server_route_name_id="11"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-1",server_route_name_id="12"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-1",server_route_name_id="9"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-2",server_route_name_id="13"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-2",server_route_name_id="14"} 131
nats_core_route_pending_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-2",server_route_name_id="15"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-2",server_route_name_id="16"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-0",server_route_name_id="10"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-0",server_route_name_id="14"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-0",server_route_name_id="17"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-0",server_route_name_id="9"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-1",server_route_name_id="11"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-1",server_route_name_id="12"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-1",server_route_name_id="13"} 0
nats_core_route_pending_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-1",server_route_name_id="15"} 0
# HELP nats_core_route_recv_bytes Number of bytes received over the route counter
# TYPE nats_core_route_recv_bytes counter
nats_core_route_recv_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-0",server_route_name_id="10"} 0
nats_core_route_recv_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-0",server_route_name_id="11"} 36
nats_core_route_recv_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-0",server_route_name_id="12"} 0
nats_core_route_recv_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-0",server_route_name_id="9"} 154451
nats_core_route_recv_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-2",server_route_name_id="13"} 0
nats_core_route_recv_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-2",server_route_name_id="14"} 0
nats_core_route_recv_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-2",server_route_name_id="15"} 140890
nats_core_route_recv_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-2",server_route_name_id="16"} 0
nats_core_route_recv_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-1",server_route_name_id="10"} 0
nats_core_route_recv_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-1",server_route_name_id="11"} 33
nats_core_route_recv_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-1",server_route_name_id="12"} 0
nats_core_route_recv_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-1",server_route_name_id="9"} 142011
nats_core_route_recv_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-2",server_route_name_id="13"} 0
nats_core_route_recv_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-2",server_route_name_id="14"} 152484
nats_core_route_recv_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-2",server_route_name_id="15"} 0
nats_core_route_recv_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-2",server_route_name_id="16"} 0
nats_core_route_recv_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-0",server_route_name_id="10"} 157384
nats_core_route_recv_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-0",server_route_name_id="14"} 0
nats_core_route_recv_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-0",server_route_name_id="17"} 0
nats_core_route_recv_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-0",server_route_name_id="9"} 0
nats_core_route_recv_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-1",server_route_name_id="11"} 0
nats_core_route_recv_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-1",server_route_name_id="12"} 129977
nats_core_route_recv_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-1",server_route_name_id="13"} 0
nats_core_route_recv_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-1",server_route_name_id="15"} 0
# HELP nats_core_route_recv_msg_count Number of messages received over the route counter
# TYPE nats_core_route_recv_msg_count counter
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-0",server_route_name_id="10"} 0
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-0",server_route_name_id="11"} 2
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-0",server_route_name_id="12"} 0
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-0",server_route_name_id="9"} 635
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-2",server_route_name_id="13"} 0
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-2",server_route_name_id="14"} 0
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-2",server_route_name_id="15"} 593
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-2",server_route_name_id="16"} 0
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-1",server_route_name_id="10"} 0
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-1",server_route_name_id="11"} 1
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-1",server_route_name_id="12"} 0
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-1",server_route_name_id="9"} 611
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-2",server_route_name_id="13"} 0
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-2",server_route_name_id="14"} 752
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-2",server_route_name_id="15"} 0
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-2",server_route_name_id="16"} 0
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-0",server_route_name_id="10"} 763
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-0",server_route_name_id="14"} 0
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-0",server_route_name_id="17"} 0
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-0",server_route_name_id="9"} 0
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-1",server_route_name_id="11"} 0
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-1",server_route_name_id="12"} 574
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-1",server_route_name_id="13"} 0
nats_core_route_recv_msg_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-1",server_route_name_id="15"} 0
# HELP nats_core_route_sent_bytes Number of bytes sent over the route counter
# TYPE nats_core_route_sent_bytes counter
nats_core_route_sent_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-0",server_route_name_id="10"} 0
nats_core_route_sent_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-0",server_route_name_id="11"} 33
nats_core_route_sent_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-0",server_route_name_id="12"} 0
nats_core_route_sent_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-0",server_route_name_id="9"} 142011
nats_core_route_sent_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-2",server_route_name_id="13"} 0
nats_core_route_sent_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-2",server_route_name_id="14"} 0
nats_core_route_sent_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-2",server_route_name_id="15"} 129977
nats_core_route_sent_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-2",server_route_name_id="16"} 0
nats_core_route_sent_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-1",server_route_name_id="10"} 0
nats_core_route_sent_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-1",server_route_name_id="11"} 36
nats_core_route_sent_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-1",server_route_name_id="12"} 0
nats_core_route_sent_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-1",server_route_name_id="9"} 154451
nats_core_route_sent_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-2",server_route_name_id="13"} 0
nats_core_route_sent_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-2",server_route_name_id="14"} 157384
nats_core_route_sent_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-2",server_route_name_id="15"} 0
nats_core_route_sent_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-2",server_route_name_id="16"} 0
nats_core_route_sent_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-0",server_route_name_id="10"} 152484
nats_core_route_sent_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-0",server_route_name_id="14"} 0
nats_core_route_sent_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-0",server_route_name_id="17"} 0
nats_core_route_sent_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-0",server_route_name_id="9"} 0
nats_core_route_sent_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-1",server_route_name_id="11"} 0
nats_core_route_sent_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-1",server_route_name_id="12"} 140890
nats_core_route_sent_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-1",server_route_name_id="13"} 0
nats_core_route_sent_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-1",server_route_name_id="15"} 0
# HELP nats_core_route_sent_msg_count Number of messages sent over the route counter
# TYPE nats_core_route_sent_msg_count counter
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-0",server_route_name_id="10"} 0
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-0",server_route_name_id="11"} 1
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-0",server_route_name_id="12"} 0
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-0",server_route_name_id="9"} 611
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-2",server_route_name_id="13"} 0
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-2",server_route_name_id="14"} 0
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-2",server_route_name_id="15"} 574
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1",server_route_name="nats-2",server_route_name_id="16"} 0
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-1",server_route_name_id="10"} 0
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-1",server_route_name_id="11"} 2
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-1",server_route_name_id="12"} 0
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-1",server_route_name_id="9"} 635
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-2",server_route_name_id="13"} 0
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-2",server_route_name_id="14"} 763
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-2",server_route_name_id="15"} 0
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0",server_route_name="nats-2",server_route_name_id="16"} 0
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-0",server_route_name_id="10"} 752
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-0",server_route_name_id="14"} 0
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-0",server_route_name_id="17"} 0
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-0",server_route_name_id="9"} 0
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-1",server_route_name_id="11"} 0
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-1",server_route_name_id="12"} 593
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-1",server_route_name_id="13"} 0
nats_core_route_sent_msg_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",server_route_name="nats-1",server_route_name_id="15"} 0
# HELP nats_core_rtt_nanoseconds RTT in nanoseconds gauge
# TYPE nats_core_rtt_nanoseconds gauge
nats_core_rtt_nanoseconds{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 2.868627e+06
nats_core_rtt_nanoseconds{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 2.724919e+06
nats_core_rtt_nanoseconds{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 4.27417e+06
# HELP nats_core_sent_bytes Number of bytes sent by the server to all connections including clients, routes, gateways and leafnodes counter
# TYPE nats_core_sent_bytes counter
nats_core_sent_bytes{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 279977
nats_core_sent_bytes{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 339083
nats_core_sent_bytes{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 305954
# HELP nats_core_sent_msgs_count Number of messages sent by the server to all connections including clients, routes, gateways and leafnodes counter
# TYPE nats_core_sent_msgs_count counter
nats_core_sent_msgs_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 1201
nats_core_sent_msgs_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1426
nats_core_sent_msgs_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 1365
# HELP nats_core_sent_to_client_bytes_total Number of bytes sent by the server to client connections (excludes routes, gateways, leafnodes) counter
# TYPE nats_core_sent_to_client_bytes_total counter
nats_core_sent_to_client_bytes_total{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 7956
nats_core_sent_to_client_bytes_total{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 27212
nats_core_sent_to_client_bytes_total{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 12580
# HELP nats_core_sent_to_client_msgs_total Number of messages sent by the server to client connections (excludes routes, gateways, leafnodes) counter
# TYPE nats_core_sent_to_client_msgs_total counter
nats_core_sent_to_client_msgs_total{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 15
nats_core_sent_to_client_msgs_total{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 26
nats_core_sent_to_client_msgs_total{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 20
# HELP nats_core_slow_consumer_count Number of slow consumers gauge
# TYPE nats_core_slow_consumer_count gauge
nats_core_slow_consumer_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 0
nats_core_slow_consumer_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 0
nats_core_slow_consumer_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 0
# HELP nats_core_start_time Server start time gauge
# TYPE nats_core_start_time gauge
nats_core_start_time{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 1.7962929965913352e+18
nats_core_start_time{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 1.796292995578129e+18
nats_core_start_time{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 1.796292997592397e+18
# HELP nats_core_subs_count Current number of subscriptions gauge
# TYPE nats_core_subs_count gauge
nats_core_subs_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 250
nats_core_subs_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 250
nats_core_subs_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 250
# HELP nats_core_total_connection_count Total number of client connections serviced counter
# TYPE nats_core_total_connection_count counter
nats_core_total_connection_count{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 9
nats_core_total_connection_count{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 15
nats_core_total_connection_count{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 10
# HELP nats_core_uptime Server uptime gauge
# TYPE nats_core_uptime gauge
nats_core_uptime{server_cluster="nats",server_id="NBONRQFKIWC3SQB247PUSQ2JKU6QRQOHVLJJHVMVLKPAT5U6OYMS246T",server_name="nats-1"} 295.21665269
nats_core_uptime{server_cluster="nats",server_id="NCJZR4VIBP2KK5RRPQJWJDNQZHZIJRGPY4HWZKZDMG7FD6ZI5DAQMR32",server_name="nats-0"} 296.229645117
nats_core_uptime{server_cluster="nats",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2"} 294.215774946
# HELP nats_jetstream_advisory_count Number of JetStream Advisory listeners that are running
# TYPE nats_jetstream_advisory_count gauge
nats_jetstream_advisory_count 0
# HELP nats_latency_observations_count Number of Service Latency listeners that are running
# TYPE nats_latency_observations_count gauge
nats_latency_observations_count 0
# HELP nats_stream_consumer_count Total number of consumers from a stream
# TYPE nats_stream_consumer_count gauge
nats_stream_consumer_count{account="DEFAULT",account_name="DEFAULT",cluster_name="nats",raft_group="S-R3F-m6laGxRv",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",stream="DEFAULT_STREAM",stream_leader="nats-2"} 1
# HELP nats_stream_first_seq First sequence from a stream
# TYPE nats_stream_first_seq gauge
nats_stream_first_seq{account="DEFAULT",account_name="DEFAULT",cluster_name="nats",raft_group="S-R3F-m6laGxRv",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",stream="DEFAULT_STREAM",stream_leader="nats-2"} 0
# HELP nats_stream_last_seq Last sequence from a stream
# TYPE nats_stream_last_seq gauge
nats_stream_last_seq{account="DEFAULT",account_name="DEFAULT",cluster_name="nats",raft_group="S-R3F-m6laGxRv",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",stream="DEFAULT_STREAM",stream_leader="nats-2"} 0
# HELP nats_stream_subject_count Total number of subjects in a stream
# TYPE nats_stream_subject_count gauge
nats_stream_subject_count{account="DEFAULT",account_name="DEFAULT",cluster_name="nats",raft_group="S-R3F-m6laGxRv",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",stream="DEFAULT_STREAM",stream_leader="nats-2"} 0
# HELP nats_stream_total_bytes Total stored bytes from a stream
# TYPE nats_stream_total_bytes gauge
nats_stream_total_bytes{account="DEFAULT",account_name="DEFAULT",cluster_name="nats",raft_group="S-R3F-m6laGxRv",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",stream="DEFAULT_STREAM",stream_leader="nats-2"} 0
# HELP nats_stream_total_messages Total number of messages from a stream
# TYPE nats_stream_total_messages gauge
nats_stream_total_messages{account="DEFAULT",account_name="DEFAULT",cluster_name="nats",raft_group="S-R3F-m6laGxRv",server_id="NCO2J3GFAQV66UPJFGOMWMQWRSRZSSPFELYQ6UNZMH6QK2GBZ4WUSZ35",server_name="nats-2",stream="DEFAULT_STREAM",stream_leader="nats-2"} 0
# HELP nats_survey_duration_seconds Time it took to gather the surveyed data histogram
# TYPE nats_survey_duration_seconds summary
nats_survey_duration_seconds_sum 0.015821846
nats_survey_duration_seconds_count 1
# HELP nats_survey_expected_count Number of remote hosts expected to responded gauge
# TYPE nats_survey_expected_count gauge
nats_survey_expected_count 3
# HELP nats_survey_surveyed_count Number of remote hosts successfully surveyed gauge
# TYPE nats_survey_surveyed_count gauge
nats_survey_surveyed_count 3
# HELP nats_up 1 if connected to NATS, 0 otherwise.  A gauge.
# TYPE nats_up gauge
nats_up 1
# HELP promhttp_metric_handler_requests_in_flight Current number of scrapes being served.
# TYPE promhttp_metric_handler_requests_in_flight gauge
promhttp_metric_handler_requests_in_flight 1
# HELP promhttp_metric_handler_requests_total Total number of scrapes by HTTP status code.
# TYPE promhttp_metric_handler_requests_total counter
promhttp_metric_handler_requests_total{code="200"} 0
promhttp_metric_handler_requests_total{code="500"} 0
promhttp_metric_handler_requests_total{code="503"} 0
```
