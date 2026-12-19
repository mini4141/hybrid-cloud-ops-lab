# SLO report: postgresql DR drill (aws)

- Primary host destroyed: 2026-12-19 15:38:33 UTC
- Last acknowledged heartbeat before: id 51 at 2026-12-19 15:38:32 UTC
- Newest heartbeat in the restored database: id 42 at 2026-12-19 15:38:23 UTC
- First successful write after restore: id 67 at 2026-12-19 15:40:10 UTC
- Acknowledged rows lost: 9

| Measure | Measured | Objective | Result |
|---|---|---|---|
| RPO | 9.0 s | 30 s | PASS |
| RTO | 97.3 s | 600 s | PASS |

## Objectives in slo/

| Data store | Availability target | RPO target | RTO target |
|---|---|---|---|
| minio | 99.9 % | 300 s | 1800 s |
| postgresql | 99.9 % | 30 s | 600 s |
| valkey | 99.5 % | 300 s | 600 s |
