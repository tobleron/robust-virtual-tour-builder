# Developer Guide

This repository uses a dual-reader model: `README.md` is now exclusively for end-users, while this `DEVELOPERS_README.md` is the reference for contributors and maintainers working on the code.

If you are here to make a change rather than to read about the code, start with [CONTRIBUTING.md](CONTRIBUTING.md): it has the requirements, the commands CI runs, and the branch and review rules.

## Before You Touch Code
1. Read `MAP.md` and `DATA_FLOW.md` to understand the topology and primary data flows.
2. Read the area you are about to change. The frontend is ReScript and the backend is Rust; match the conventions already in the module you are editing rather than introducing a new style.
3. Run the build and the tests for the area you touched before you open a pull request.

## Local Setup (Stable Builder Mode)
Run the bundled setup that installs prerequisites, generates runtime files, builds the release assets, and launches the single-server local builder.

macOS / Linux:

```bash
./scripts/setup-local-builder.sh
```

Windows PowerShell:

```powershell
./scripts/setup-local-builder.ps1
```

The script:
- validates tools (`node`, `npm`, `rustup/cargo`, `ffmpeg`, `git`)
- generates `config/builder.runtime.toml` and `backend/.env.local-builder` with safe defaults, including freshly generated secrets if the file does not exist yet
- builds frontend/backend for release and preserves `backend/target`
- starts the server that hosts both UI and API on one origin
- auto-selects the next free local port if the configured local port is already in use

Once the first-run setup completes, use:

```bash
npm run start
```

`npm run start` targets the `main` branch, refuses to switch if the worktree is dirty, and keeps incremental release builds intact.

If you need the hot-reloading dev stack instead, create the backend environment file once (it is gitignored), then use the legacy commands:

```bash
cp backend/.env.example backend/.env   # then set JWT_SECRET and SESSION_KEY in it
npm run dev
npm run dev:frontend
npm run dev:backend
npm run res:watch
npm run sw:watch
```

The dev stack exposes frontend assets on `http://localhost:3000` and proxies backend requests.

## Testing & Quality
- `npm test` (frontend + backend) runs the full suite.
- `npm run test:frontend` runs Vitest.
- `npm run test:watch` / `npm run test:ui` provide interactive Vitest sessions.
- `npm run build` produces the release bundles.
- `cd backend && cargo test` covers backend unit tests.
- Commit in one branch-aware commit at a time, with a message that says what changed.

## Stability Notes
- `main` carries the production-ready, local-first builder runtime with guards against dev-only shortcuts.
- Release guard scripts are accessible under `scripts/guard-main-release.sh`.
- Keep new commits tidy: do not commit generated files like `dist/`, `backend/target/`, or `cache/`.

## Additional Resources
- [MAP.md](MAP.md) & [DATA_FLOW.md](DATA_FLOW.md)
- [docs/architecture/overview.md](docs/architecture/overview.md) for the system shape
- [docs/operations/local-builder-setup.md](docs/operations/local-builder-setup.md) for setup/runtimes
- [docs/operations/deployment.md](docs/operations/deployment.md) for VPS hosting
- [docs/guides/troubleshooting.md](docs/guides/troubleshooting.md) when the build, the tests or the container misbehave
