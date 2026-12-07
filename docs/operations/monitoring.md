# Monitoring and incident response

What the application exposes, what to alert on, and what to do first when it misbehaves. The honest limit is at the end: this page describes signals, not a paging system, and nothing in this repository sends an alert yet.

## Signals the application exposes

| Signal | Where | What it means |
|---|---|---|
| Liveness | `GET /health` | The process answers. It does not touch the database or the disk, so a degraded disk does not make the container look dead |
| Readiness | `GET /api/health` | Database reachable, disk writable, plus cache hit rates and session count. Non-200 means do not send traffic here |
| Metrics | `GET /metrics` | Prometheus exposition of request counts, latencies and status codes, under the `vtb_api` namespace. No authentication: scrape it from inside your network only |
| Errors and panics | `SENTRY_DSN` | When set, the backend reports errors and panics through `sentry` and `sentry-tracing`. When unset, they only reach the log |
| Logs | `LOG_DIR`, default `../logs` | `diagnostic.log` (everything), `error.log` (errors only), `telemetry.log` (request telemetry). Appended, never rotated |

## What to alert on

Four signals cover almost everything that goes wrong in practice.

1. **`/health` failing for two checks in a row.** The container is not answering. The image's own healthcheck already flips the container to `unhealthy` after three failures at 30 second intervals; the alert is so a person sees it.
2. **`/api/health` returning non-200.** The process is up but cannot serve: the database is locked, the disk is full or unwritable. This is the alert that fires before users notice, because the readiness route checks the same things a request needs.
3. **Disk on the data volume above 80 percent.** The SQLite database, the uploaded media, and the three unrotated log files all share that volume. A full disk turns into failed uploads and a database that cannot checkpoint its WAL.
4. **Error rate from `/metrics`**, for example a five minute rate of 5xx above a percent of requests. Set the threshold from your own baseline: a single-user instance and a shared one have very different normal.

Two more are worth watching if you run this for other people: p95 latency on `/api/` routes from the metrics histogram, and the session count on `/api/health` dropping to zero while traffic continues, which usually means session storage is not persisting.

## Error tracking with Sentry

1. Create a project of type Rust in Sentry and copy its DSN.
2. Set `SENTRY_DSN` on the container and restart.
3. Send one deliberate error, or wait for the first real one, and confirm it appears with a stack trace.

What is captured: panics, and errors reported through the tracing layer with a level of error or above. What is not: request bodies, uploaded files, and anything the code does not report. The health endpoint reports probe failures, so a disk problem shows up as an event as well as a failed readiness check.

## First response

| What you see | First three things to check |
|---|---|
| Container unhealthy | `docker compose ps`; `docker compose logs --tail=100 builder` for the startup error; `curl -v localhost:8080/api/health` from the host |
| Uploads failing | Free space on the data volume; `/app/logs/error.log` for `IoError` or quota messages; whether `TEMP_DIR` (`/tmp/vt_backend` by default) is writable |
| Database locked | Whether a second process or a backup job holds the file; `sqlite3 data/database.db "PRAGMA wal_checkpoint;"`; long running exports that hold a read transaction |
| High latency | `/metrics` for the slowest route; number of concurrent exports, which are the CPU and disk heavy path; container CPU and memory limits |
| Everything is slow after an upgrade | Roll back to the previous image digest. Migrations are forward only, so if the new version migrated the database, restore the backup first (see [backup-restore.md](./backup-restore.md)) |

Severity, in one line each: an instance that will not start or serves errors to everyone is worth interrupting someone for; one feature failing for some users is worth a ticket; anything cosmetic waits.

## What is not here yet

- **No uptime monitor and no alert routing.** The signals above need something to watch them: an external uptime check on `/health`, a Prometheus scrape plus Alertmanager, or a hosted service. Nothing in this repository does that, and no alert reaches a person today.
- **No dashboards.** The metrics are exposed and the health route returns JSON; neither is rendered anywhere.
- **No log aggregation.** The three log files live on the container's volume and are appended without rotation. Ship them if you need history beyond the volume.
