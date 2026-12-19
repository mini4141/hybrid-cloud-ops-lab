# SLO report: postgresql DR drill (local)

- Primary host destroyed: 2026-12-19 14:17:59 UTC
- Last acknowledged heartbeat before: id 3957 at 2026-12-19 14:17:59 UTC
- Newest heartbeat in the restored database: id 3953 at 2026-12-19 14:17:55 UTC
- First successful write after restore: id 3966 at 2026-12-19 14:21:18 UTC
- Acknowledged rows lost: 4

| Measure | Measured | Objective | Result |
|---|---|---|---|
| RPO | 4.0 s | 30 s | PASS |
| RTO | 198.9 s | 600 s | PASS |

## Objectives in slo/

| Data store | Availability target | RPO target | RTO target |
|---|---|---|---|
| minio | 99.9 % | 300 s | 1800 s |
| postgresql | 99.9 % | 30 s | 600 s |
| valkey | 99.5 % | 300 s | 600 s |
