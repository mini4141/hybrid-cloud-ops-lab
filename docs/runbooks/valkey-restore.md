# Runbook: Valkey data lost

**Objective:** `slo/valkey.yaml` (RPO 300 s, RTO 600 s). Snapshots: `valkey-backup.timer` every 5 minutes copies
`dump.rdb` to `fleet:valkey-backups/` (MinIO), and the MinIO mirror copies them to the DR target.

1. Rebuild the host and run Ansible `--limit valkey`.
2. `systemctl stop valkey`; copy the newest snapshot: `rclone lsl fleet:valkey-backups | sort -k2,3 | tail -1`, then
   `rclone copyto fleet:valkey-backups/<file> /var/lib/valkey/dump.rdb`; remove `appendonlydir` so the RDB is loaded.
3. `chown valkey: /var/lib/valkey/dump.rdb && systemctl start valkey`; check `valkey-cli DBSIZE` and `GET sample:hits`.
