# Troubleshooting

Symptoms you are likely to hit while building or running the builder, and what actually causes them. Each entry names the exact message to look for, because the message is usually the fastest way to find the entry.

If your problem is not here, the issue templates on the repository will get it in front of the maintainer faster than a discussion thread.

## Build and install

### `Could not find directory of OpenSSL installation`

`openssl-sys` builds through `native-tls`, which `reqwest` and `sentry` pull in, so the backend needs OpenSSL development headers even when you are not using TLS yourself.

```bash
# Debian / Ubuntu
sudo apt-get install libssl-dev pkg-config
# Fedora
sudo dnf install openssl-devel pkgconf-pkg-config
# macOS
brew install openssl pkgconf
```

### `package ... requires rustc 1.89` (or a newer number)

`backend/Cargo.toml` declares `rust-version`, and one of the dependencies moves faster than an old toolchain. Update the toolchain rather than lowering the pin:

```bash
rustup update stable
```

The Docker image pins its Rust version in the `backend-builder` stage of the `Dockerfile`; if a dependency raises its minimum, that pin moves with it.

### The backend build is killed, or the machine swaps for minutes

The default feature set includes `video-export`, which pulls in a headless browser. On a machine with 2 GB of memory the default build can be killed by the OOM killer. Build the builder-only configuration, which is the same one the deployment uses:

```bash
cd backend
cargo check --no-default-features --features builder-runtime
```

If you still run out of memory, `CARGO_BUILD_JOBS=1` keeps one rustc process at a time.

### `npm ci` fails with `can only install packages when your package.json and package-lock.json are in sync`

The lockfile is out of date, or your npm wrote a different lockfile format. CI pins npm 11.6.2. Fix the lockfile locally and commit both files:

```bash
npm install -g npm@11.6.2
npm install
git add package.json package-lock.json
```

### `npm run res:build` fails on a warning

ReScript warnings are errors in this repository (`"warnings": {"error": "+A"}` in `rescript.json`). The compiler output names the warning number; fix the code rather than adding an exception.

### `cargo fmt --check` fails

```bash
npm run format     # ReScript and Rust
```

CI checks formatting before it runs the tests, so this is the first thing a pull request trips over.

## Tests

### A test needs a browser and Playwright has none

```bash
npx playwright install chromium
```

`npm test` does not need a browser. The runtime budget suite (`npm run budget:ci`) does, and it is off in CI by default.

### `cargo test --no-default-features --features builder-runtime` fails to compile a test target

The transcode benchmark needs `video-export` and is gated with `required-features`, so it is skipped rather than compiled in that configuration. If another target fails the same way, it needs the same gate in `backend/Cargo.toml`.

### A video test fails with a missing `ffmpeg`

```bash
sudo apt-get install ffmpeg     # Debian / Ubuntu
brew install ffmpeg             # macOS
```

The export path and the tests that exercise it shell out to `ffmpeg`.

## Running the app

### `npm run start` refuses to switch branches

The stable launcher (`scripts/start-local-builder.mjs`) targets `main` and stops when the worktree is dirty, because switching would put your uncommitted work at risk. Commit or stash first, or run the dev stack (`npm run dev`) while you work on a branch.

### The port is already in use

The first-run setup writes `config/builder.runtime.toml` with `port = 8080` and picks the next free port if that one is taken. If you edited the file yourself, change `[server] port` (and `[public] base_url` to match).

### The app loads but every API call fails

Check the backend is the one serving the request. In the single-server setup the frontend and API share one origin; in the dev stack the frontend proxies to the backend on 8080, and `npm run dev:frontend` waits for that port before it starts. `npm run dev` starts both.

## Runtime and health

### `/health` answers but `/api/health` returns 503 `degraded`

`/health` is a liveness check: it does not touch the database or the disk, so it stays green when the process is alive but something underneath is broken. `/api/health` is the readiness check. Its `disk` section names the directory that failed (`data` or `cache`) and the error kind, and its `db` section says whether the probe query ran. A 503 here means the database file or the cache directory is not writable by the user the process runs as.

In the container the app runs as uid 10001; a bind-mounted `data/` directory owned by another user produces exactly this.

### The database is locked, or `database.db-wal` keeps growing

The database runs in WAL mode. Long-running readers and a crashed process leave `-wal` and `-shm` files behind. Do not delete them by hand: [backup-restore.md](../operations/backup-restore.md) covers a consistent backup, restore and what an upgrade does to the data.

## Docker

### The image build fails on a `COPY` of a file that exists in your working tree

The build context only contains files git tracks, minus `.dockerignore`. Two files in this repository are generated and ignored, so they are not in the context: `lib/` (ReScript output) and `dist/`. If the Dockerfile needs something new, it has to be a tracked file.

The image build is its own workflow (`.github/workflows/docker.yml`) and only runs on `main` or on manual dispatch, so a broken Dockerfile shows up there and not in the pull request checks. Run it before you merge a change to the `Dockerfile`, `.dockerignore` or a build input.
