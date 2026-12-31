# Backup, restore and upgrade

What to back up, how to take a consistent copy of the SQLite database while the
server is running, how to restore, and what an upgrade actually does to your
data.

The server is a single Rust process with a SQLite database and a storage
directory. There is no separate database server, so a backup is a file copy plus
a SQLite-aware copy of one database file.

## What holds state

| Path (relative to the backend working directory) | Contents | Needed for restore |
|---|---|---|
| `data/database.db` (+ `-wal`, `-shm`) | Users, sessions, projects metadata, quota counters, auth events | Yes |
| `data/storage/` | Uploaded images and project files, one directory per user | Yes |
| `../cache/geocoding.json` | Geocoding cache, rebuilt on demand | No |
| `../logs/` | Application logs | No |
| `data/secrets/` | `JWT_SECRET` and `SESSION_KEY`, generated on first boot, mode 0600 | Yes, and store it separately from the backups |
| `.env` / environment | API keys and `DATABASE_URL`; `JWT_SECRET` and `SESSION_KEY` only if you set them yourself | Yes, and store it separately from the backups |

Losing `data/storage/` leaves projects that load but have no images. Losing
`data/secrets/` makes every session cookie invalid and, with a different
`JWT_SECRET`, logs every user out. Restoring the database without the secrets is
a refusal to start rather than a silent logout: the server stops and says the
combination looks like a restore without the keys. Restore `data/secrets/` with
the database, or set `VTB_REGENERATE_SECRETS=1` to accept new ones and log
everyone out once.

Never commit `.env` or a database copy to the repository. The database contains
password hashes and session data.

## Taking a backup while the server runs

The database runs in WAL mode, so copying `data/database.db` on its own can miss
committed transactions that are still in the `-wal` file. Use SQLite's own
backup, which produces a consistent single file:

```bash
stamp=$(date +%Y%m%d-%H%M%S)
mkdir -p /backup/$stamp

sqlite3 data/database.db ".backup '/backup/$stamp/database.db'"

# Uploads and project files. Copy, do not move: the server is still writing.
rsync -a data/storage/ /backup/$stamp/storage/

# Config, stored apart from the data backup in real deployments.
cp .env /backup/$stamp/env.backup
```

`VACUUM INTO` does the same thing and also compacts the copy:

```bash
sqlite3 data/database.db "VACUUM INTO '/backup/$stamp/database.db'"
```

Check the copy before trusting it:

```bash
sqlite3 /backup/$stamp/database.db "PRAGMA integrity_check;"
# expect: ok
```

A backup that has never been restored is a guess. Restore one into a scratch
directory at least once a quarter and start the server against it.

## Cold backup

If you can stop the service, a plain copy is enough and there is no WAL to
worry about:

```bash
systemctl stop robust-vtb      # or: docker compose stop backend
cp -a data/ /backup/cold-$(date +%F)/
systemctl start robust-vtb
```

## Restore

1. Stop the service. Do not restore under a running process.
2. Move the current data aside, do not delete it. If the restore is wrong, this
   is the only way back.
   ```bash
   mv data /var/tmp/data.before-restore-$(date +%F)
   ```
3. Copy the backup into place, keeping ownership that the service user can read
   and write (`app`, uid 10001, in the container image):
   ```bash
   mkdir -p data
   cp /backup/$stamp/database.db data/database.db
   cp -a /backup/$stamp/storage data/storage
   chown -R 10001:10001 data
   ```
4. Put the matching `.env` back in place.
5. Start the service. Startup applies any migrations the backup has not seen
   yet, then serves.
6. Verify: `curl -fsS http://127.0.0.1:8080/api/health` returns `status: ok`,
   and a known project loads with its images.

## Upgrade

The server applies migrations from `backend/migrations/` at startup
(`sqlx::migrate!` in `backend/src/services/database.rs`). Migrations are
forward-only: there is no down migration, and an older binary started against a
newer database is not supported.

That gives a fixed procedure:

1. Back up first, as above, and check the copy.
2. Deploy the new version. On start it applies pending migrations, then serves.
3. Verify with `/api/health` and by opening a project.
4. To roll back: stop, restore the pre-upgrade backup, deploy the previous
   version. Rolling back the binary alone is not enough once a migration ran.

Read `backend/migrations/` for the migrations a release adds. A migration that
rewrites a table takes as long as the table is big; on a large database plan for
startup to be slow on the first boot after the upgrade.

## Running in the container

The image runs as a non-root user and writes to three directories, which must be
volumes or bind mounts if the container is replaced:

| Container path | Contents |
|---|---|
| `/app/backend/data` | Database and uploads |
| `/app/cache` | Geocoding cache |
| `/app/logs` | Logs |

```bash
docker run -d --name robust-vtb \
  -p 8080:8080 \
  --env-file .env \
  -v /srv/rvtb/data:/app/backend/data \
  -v /srv/rvtb/cache:/app/cache \
  -v /srv/rvtb/logs:/app/logs \
  robust-virtual-tour-builder:latest
```

Without those mounts, a new container starts with an empty database. The image
declares a healthcheck on `/health`; `docker ps` shows `healthy` or
`unhealthy` for it, and `/api/health` is the deeper check that includes the
database and disk probes.

The image does not ship the `sqlite3` command line tool. With the bind mount
above, back up from the host against the same file:

```bash
sqlite3 /srv/rvtb/data/database.db ".backup '/backup/database-$(date +%F).db'"
rsync -a /srv/rvtb/data/storage/ /backup/storage-$(date +%F)/
```

If you use a named volume instead of a bind mount, either run the backup from a
throwaway container that has `sqlite3` and the volume mounted, or switch to a
bind mount so the host can take the backup directly.
