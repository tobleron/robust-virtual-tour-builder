# Running the container

The image is published to GitHub Container Registry on every push to `main` and on every release tag. This page is the operator path: what to set, what to back up, and how to upgrade.

For tags, digests and how to verify the provenance attestation, see [container-image.md](./container-image.md). For the database, see [backup-restore.md](./backup-restore.md). For a Cloudflare Tunnel in front of it, see [deployment.md](./deployment.md).

## Start it

```bash
printf 'JWT_SECRET=%s\nSESSION_KEY=%s\n' "$(openssl rand -hex 32)" "$(openssl rand -hex 32)" > .env
docker compose up -d
```

Then open `http://localhost:8080`. A fresh install has no owner yet, so every page redirects to `/setup`, where you create the first account. That account is the owner of the instance.

The compose file pins nothing by default: it follows `latest`. Set `VTB_VERSION=v5.4.1` in `.env` to hold a release, or replace `image:` with a digest reference to pin exactly.

## What has to be set

| Variable | Required | Notes |
|---|---|---|
| `JWT_SECRET` | yes | 64 bytes or more. The server refuses to start in production without it |
| `SESSION_KEY` | yes | 64 bytes or more. Same |
| `SENTRY_DSN` | no | Turns on error and panic reporting |
| `RESEND_API_KEY` | no | Without it, password reset and verification email is not sent, and the failure is logged instead of a link |
| `EMAIL_FROM` | no | Sender address for that email |
| `CORS_ALLOWED_ORIGINS` | no | Comma separated. Only needed when the frontend is served from another origin |
| `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` | no | Only for Google sign-in |
| `PORT` | no | 8080 inside the image. Change the published port with `VTB_PORT` instead |

Everything else has a working default inside the image: the database at `data/database.db`, media under `data/storage`, temp files under `/tmp/vt_backend`, the geocoding cache at `../cache`, and logs in `../logs`.

## What holds state

| Path in the container | Contents | Back it up |
|---|---|---|
| `/app/backend/data` | `database.db` (WAL mode) and `storage/` with uploaded media | Yes. This is the instance |
| `/app/cache` | Geocoding cache, rebuilt on demand | No |
| `/app/logs` | `diagnostic.log`, `error.log`, `telemetry.log` | Only if you need the history |

The compose file uses named volumes. To keep the data on a host path instead, replace the volume with a bind mount and make it writable by uid 10001, which is the user the container runs as:

```yaml
    volumes:
      - ./data:/app/backend/data
```

```bash
mkdir -p data && sudo chown 10001:10001 data
```

## Upgrading

1. Read the release notes for the version you are moving to.
2. If it is a major or minor release, take a backup first: `docker compose exec builder sqlite3 /app/backend/data/database.db ".backup /app/backend/data/backup.db"`, then copy it out.
3. `docker compose pull && docker compose up -d`
4. Watch it come up: `docker compose ps` should show `healthy`, and `curl -fsS localhost:8080/api/health` should answer.

Migrations run at startup and are forward only. That means a rollback to the previous image is safe only if the newer version did not migrate the database. If it did, restore the backup you took in step 2 and then run the older image. This is the reason step 2 exists for major and minor releases.

## Health and metrics

| Endpoint | What it tells you | Use it for |
|---|---|---|
| `/health` | The process answers. Touches neither the database nor the disk | Container healthcheck and liveness probes |
| `/api/health` | Readiness: database, disk, cache hit rates, session count | Readiness probes and alerting |
| `/metrics` | Prometheus exposition | Scraping from inside your network only |

`/metrics` has no authentication. Do not expose the container port directly to the internet; put a reverse proxy in front of it and let the proxy pass only what you mean to publish.

## Logs

The server writes three files into `LOG_DIR`: `diagnostic.log`, `error.log` and `telemetry.log`. They are opened once and appended to, with no rotation, so their size grows with traffic. Rotate them from outside the container, for example with logrotate against the volume, or ship them and truncate.

```bash
docker compose logs --tail=200 builder     # stdout, which carries the startup log
docker compose exec builder tail -n 100 /app/logs/error.log
```

## Troubleshooting

| Symptom | Cause |
|---|---|
| Container exits at once, log says `JWT_SECRET must be set in production` | `JWT_SECRET` is missing or shorter than the minimum |
| Every page redirects to `/setup` | No owner account exists yet. Create one, or point the container at an existing data volume |
| `permission denied` writing to `data` | A bind mount owned by root. `chown 10001:10001` it |
| Health shows unhealthy but the app works | The healthcheck hits `/health` on the container's own port. If you changed `PORT` inside the image, the check follows it |
