# Runbook: MinIO host lost

**Objective:** `slo/minio.yaml` (RPO 300 s, RTO 1800 s). `fleet-mirror.timer` syncs the buckets to the mirror target
(locally `fleet:fleet-mirror/`, in AWS `s3://<dr-bucket>/minio-mirror/` in ap-southeast-1).

1. Rebuild the host and run Ansible `--limit minio` (creates the buckets).
2. Copy back: `rclone sync mirror:<bucket>/minio-mirror/valkey-backups fleet:valkey-backups`.
3. pgBackRest repositories are not mirrored this way: they are written to two repositories by pgBackRest itself.
