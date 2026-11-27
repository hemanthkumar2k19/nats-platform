# Notes

## Storage Class Recommendations

NATS JetStream uses Raft replication across pods and requires low-latency block storage for file store persistent volumes. Shared network filesystems such as EFS or NFS should be avoided for JetStream storage.

| Platform and Storage Class | Reason |
| :--- | :--- |
| EKS with `gp3` | Provides a baseline of 3,000 IOPS and 125 MB per second regardless of volume size at a lower cost, whereas `gp2` ties IOPS to volume size and throttles small volumes. Use `io2` only when workloads need higher provisioned IOPS. |
| GKE with `premium-rwo` | Uses SSD block storage with higher IOPS per GiB and lower write latency for JetStream Raft writes compared to `standard` or `standard-rwo`. Use `hyperdisk-balanced` on supported nodes for higher throughput. |