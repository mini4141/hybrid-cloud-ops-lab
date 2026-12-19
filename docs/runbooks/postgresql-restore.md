# Runbook: PostgreSQL primary lost

**Objective:** `slo/postgresql.yaml` (RPO 30 s, RTO 600 s).

1. Confirm the loss: `pg_up` is 0 in Grafana ("DR drill" dashboard), the heartbeat panel shows failed writes.
2. Rebuild the host: locally `docker compose up -d pg-primary`; in AWS `lxc launch ubuntu:24.04 pg-primary`.
3. Run Ansible for that host only: `ansible-playbook -i inventories/<env> site.yml --limit pg-primary`.
   The `postgresql` role sees an empty host with backups in the repository and runs
   `pgbackrest --stanza=main --delta --type=default restore` (latest backup + WAL replay to the end of the archive),
   then waits until `pg_is_in_recovery()` is false.
4. Check: `select max(ts) from heartbeat` (data up to the last archived WAL segment), heartbeat writes succeed.
5. Reseed the replica on the new timeline: `--limit pg-replica -e pg_reseed=true`.
6. Take a new full backup when convenient: `pgbackrest --stanza=main --type=full backup`.

If repo1 is unavailable (site loss), add `--repo=2` to restore from the cross-region copy.
`scripts/dr-drill.sh` (local) and `scripts/host/dr-drill.sh` (AWS) run steps 2-5 and measure RPO/RTO.
