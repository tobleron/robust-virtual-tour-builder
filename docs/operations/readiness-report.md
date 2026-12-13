# Readiness Report

**Date:** December 6, 2026
**Scope:** one week of hardening, December 1 to December 6, against the goals in [docs/ENTERPRISE_PLAN.md](../ENTERPRISE_PLAN.md).
**Question this answers:** can a company adopt, audit and operate this builder with confidence? Where it cannot yet, what is missing?

## Summary

The repo now has the things a reviewer looks for first: a security policy and a private reporting path, dependency audits, format and lint gates in CI, a container that runs as a non-root user and builds in CI, a backup and restore procedure, contributor documentation, and release mechanics that are written down rather than remembered.

It is not yet a finished enterprise product, and this report says where. The honest gaps are test coverage depth (26.8% of backend lines), 3 Rust advisories that all wait on an upstream release, a performance gate that runs after a merge and only catches a large regression on hosted hardware, and no monitoring or alerting story beyond Sentry being wired into the code.

## What is in place

| Area | State | Where |
|---|---|---|
| Security policy | Private vulnerability reporting through GitHub, supported-version statement, scope | `SECURITY.md` |
| Dependency security | CI fails on a high-severity npm production advisory; a scheduled workflow reports Rust and npm advisories weekly. After the December 10 dependency work, `cargo audit` reports 3 vulnerabilities, down from 22 | `.github/workflows/ci.yml`, `.github/workflows/audit.yml` |
| Quality gates | `cargo fmt --check`, clippy with `-D warnings` on the default feature set, ReScript warnings as errors, full test suite, bundle budgets, and a release guard that blocks dev-only auth markers from production-bound code | `.github/workflows/ci.yml`, `scripts/guard-main-release.sh` |
| Tests | 202 frontend test files (vitest), 94 + 95 backend unit tests, 5 integration test binaries | `npm test` |
| Runtime budgets | Playwright suite on `main` under the `ci` preset: rapid navigation p95 1036 ms, 118 long tasks, memory growth 1.0; bulk upload 91 s; long simulation 6 distinct scenes, 77 long tasks. Metrics artifact kept | `.github/workflows/budgets.yml` |
| Coverage | Reported on `main` with a floor that fails the run: backend 112 files, 3599 of 13423 lines (26.8%, floor 26), frontend 54.72% lines and 41.18% branches (floors 54 and 41). lcov artifacts kept | `.github/workflows/coverage.yml`, `vitest.config.mjs` |
| Container | Non-root (uid 10001), `ffmpeg` present, healthcheck on `/health`, pinned Rust toolchain. Published public to GHCR on every push to `main`, tagged by version and commit, with a provenance attestation and an SBOM | `Dockerfile`, `.github/workflows/docker.yml`, `docs/operations/container-image.md` |
| Operations | WAL-safe backup, restore and upgrade procedure; readiness versus liveness endpoints documented; a container deployment guide with compose file, and a monitoring and incident response page | `docs/operations/`, `docker-compose.yml` |
| Onboarding | Requirements, the exact CI commands, branch and review rules, PR template, troubleshooting guide | `CONTRIBUTING.md`, `docs/guides/` |
| Capture baseline | Tested with the Insta360 X3; newer models give equivalent or better source images. Input is a stitched equirectangular JPG, output is WebP at 4K, 2K and HD | README, `backend/src/api/media/` |
| Release mechanics | Version source of truth, prefix-to-bump table, the commands that cut a release | `docs/guides/release.md` |
| Repo settings | Branch protection on `main` requires the `Build and Test` check; force-push and branch deletion disabled; Dependabot alerts, security updates and secret scanning on | GitHub settings |

## What is not in place

1. **Coverage depth.** 26.8% of backend lines and 54.7% of frontend lines. Both now have a floor in the coverage workflow (26% backend lines, 54% frontend lines and 41% branches), so a drop fails the run, but the floors only hold the line: they do not raise it. The upload, import and export paths, which are where a crafted input would land, are still the least covered.
2. **3 Rust advisories are open, and each one waits on an upstream release.** The 5.4.0 batch cleared 13 of the 22 by upgrading the actix stack, `jsonwebtoken`, `reqwest` and `oauth2`, and the December 10 work cleared five more. What is left is listed in the audit section: `h2` 0.3 needs `actix-http` to move to `h2` 0.4, `cookie` 0.16 arrives through `actix-web` itself and waits on an actix-web release, and `rkyv` needs 0.8, which is an API change rather than a lock refresh. Ten warnings remain for unmaintained or yanked crates in transitive positions, none of which has a fixed upgrade.
3. **The runtime gate is coarse.** The budget suite runs on `main` after a merge, not on pull requests, and it runs under the `ci` preset because a hosted runner draws WebGL in software: the first measured run showed 118 long tasks where the same suite allows 25 on a machine with a real GPU. On that hardware the gate catches a regression of roughly a doubling, not a subtle one, and nothing here measures the app on real hardware.
4. **Monitoring is documented, not wired.** [monitoring.md](./monitoring.md) now says which signals exist (`/health`, `/api/health`, `/metrics`, Sentry, the three log files), what to alert on, and what to check first for each common failure. Nothing watches those signals: there is no uptime monitor, no alert routing and no dashboard, so a failure still waits for a person to notice. The log files are appended without rotation, which is a disk risk on a busy instance.
5. **The image runs on one host, and that is as far as the deployment story goes.** `ghcr.io/tobleron/robust-virtual-tour-builder` is public, tagged by version and commit, with a signed provenance attestation and an SBOM. `docker-compose.yml` plus [container-deployment.md](./container-deployment.md) cover a single host: the two required secrets, the three volumes, the upgrade and the rollback. There is no chart, no orchestrator manifest, and no automated upgrade.
6. **Branch protection is minimal by design.** `Build and Test` is required, but a branch need not be up to date and no review is required. That fits a single maintainer; it would not satisfy a team that requires review.
7. **No Node version contract.** `package.json` has no `engines` field, and CI pins Node 20 while a fresh clone on Node 22 works. Contributors can land on any version without a warning.
8. **Portal migrations remain.** The unfinished portal was removed, but its SQL migrations stay because they are already applied on existing installs. That is deliberate and still a piece of surface area to explain.

## Dependency audit, first run

The audit workflow ran for the first time on December 6, 2026. Until then nothing in the repo checked the Rust advisory database, so these are not new problems, only newly visible ones.

`cargo audit` against `backend/Cargo.lock` (659 crates): **22 vulnerabilities** and 13 warnings (unmaintained, unsound, yanked). The run after the 5.4.0 upgrades reports **8 vulnerabilities** and 9 warnings.

The table below is the first run, kept as the record of what the pipeline saw when it was turned on. The list after the upgrades follows it.

| Crate | Version | Advisory | Fix | Reachability |
|---|---|---|---|---|
| `actix-web` | 4.12.1 | RUSTSEC-2026-0447, compressed request bodies exhaust memory before extractor limits | >= 4.18.2 | The HTTP entry point; a request body is attacker-controlled |
| `libsqlite3-sys` | 0.30.1 | RUSTSEC-2026-0459, bundled SQLite CVE | >= 0.39.0 | The database layer; needs a `sqlx` upgrade |
| `rustls` | 0.21.12, 0.23.36 | RUSTSEC-2026-0346/0348/0349/0285 | >= 0.23.46 | 0.21 arrives through `reqwest` 0.11 |
| `rustls-webpki` | 0.101.7 | RUSTSEC-2026-0098/0099/0104/0382 | >= 0.103.16 | Same chain: `reqwest` 0.11 |
| `rsa` | 0.9.10 | RUSTSEC-2023-0071, Marvin attack | >= 0.10.0 | `jsonwebtoken` 9 |
| `actix-files` | 0.6.10 | RUSTSEC-2026-0443, hidden file disclosure through Windows short names | >= 0.7.4 | Windows hosts only |
| `h2` | 0.3.27 | RUSTSEC-2026-0258, unbounded empty DATA frames | >= 0.4.16 | Arrives with the HTTP stack |
| `tokio` | 1.49.0 | RUSTSEC-2026-0386, `AsyncFd` I/O safety | >= 1.51.6 | Only if `AsyncFd` is used |
| `rand` | 0.8.5, 0.9.2 | RUSTSEC-2026-0097, unsound with a custom logger | >= 0.9.3 / 0.8.6 | Needs a custom `log` logger to matter |
| `crossbeam-epoch`, `event-listener`, `rkyv`, `protobuf`, `cookie`, `webpki-roots`, `webpki-root-certs` | | pointer/recursion/root-store issues | patch or minor bumps | Mostly transitive, none on a path this app exercises directly |

The pattern is clear: three upgrades that were already open as pull requests (`reqwest` 0.12, `jsonwebtoken` 10, and the actix stack) removed most of this list. 5.4.0 took all three.

### After the December 10 dependency work

`cargo audit` against `backend/Cargo.lock`: **3 vulnerabilities**, down from 22 in the first run and 8 after the 5.4.0 batch. Two warnings remain, both unmaintained crates in transitive positions (`chrono`, `paste`), with no fixed upgrade available.

| Crate | Version | Advisory | Fix | What it needs |
|---|---|---|---|---|
| `h2` | 0.3.27 | RUSTSEC-2026-0258, unbounded empty DATA frames | >= 0.4.16 | `actix-http` 3.22 still depends on `h2` 0.3; nothing to do here until actix moves |
| `cookie` | 0.16.2 | RUSTSEC-2026-0594, nonce reuse after fork | >= 0.18.3 | Arrives through `actix-web` 4.22 itself, not `actix-session`. The advisory is about private cookie nonces repeating in a process that forks; this server does not fork, so the exposure is theoretical until actix-web moves |
| `rkyv` | 0.7.46 | RUSTSEC-2026-0235, archive validation | >= 0.8.17 | Transitive. 0.8 changes the API, so this is a real upgrade and not a lock refresh |

What cleared on December 10: `rsa` and `crypto-bigint` by moving `jsonwebtoken` to 12 and `sqlx` to 0.9, which together stopped `rsa` 0.9 being in the tree at all; `libsqlite3-sys`, `serde_json`, `webpki-roots` and `event-listener` by taking versions the resolver already allowed.

`npm audit`: 0 vulnerabilities in production dependencies and 0 across all dependencies.

### After the 5.4.0 upgrades

| Crate | Version | Advisory | Fix | What it needs |
|---|---|---|---|---|
| `h2` | 0.3.27 | RUSTSEC-2026-0258, unbounded empty DATA frames | >= 0.4.16 | `actix-http` 3.22 still depends on `h2` 0.3; nothing to do here until actix moves |
| `libsqlite3-sys` | 0.30.1 | RUSTSEC-2026-0459, bundled SQLite CVE | >= 0.39.0 | A `sqlx` 0.9 upgrade, which changes the query macros |
| `rsa` | 0.9.10 | RUSTSEC-2023-0071, Marvin attack | >= 0.10.0 | `jsonwebtoken` 10's `rust_crypto` backend pins `rsa` 0.9. This app signs and verifies HS256 only, so RSA is never exercised |
| `crypto-bigint` | 0.5.5 | RUSTSEC-2026-0387, timing variability | >= 0.7.6 | Arrives through `rsa` 0.9 |
| `curve25519-dalek` | 4.1.3 | RUSTSEC-2026-0620, AVX-512 scalar multiplication | >= 5.1.0 | Arrives through `ed25519-dalek` in the same backend |
| `cookie` | 0.16.2 | RUSTSEC-2026-0594, nonce reuse after fork | >= 0.18.3 | Arrives through `actix-web` 4.21 itself, not `actix-session`, so it waits on actix-web |
| `rkyv` | 0.7.46 | RUSTSEC-2026-0235, archive validation | >= 0.8.17 | Transitive; a patch bump nobody has taken |

`npm audit` after the upgrade: 0 production vulnerabilities; the 5 in the `vitest` development chain are unchanged.

`npm audit` on the same run: **0 vulnerabilities** in production dependencies, 5 (4 moderate, 1 high) across all dependencies, all in the `vitest` and `picomatch` development chain.

What this changes: the "dependency security" row above is honest about the pipeline, not about the result. The pipeline now sees the problem; the upgrades that fix it are the next body of work.

## Known risks

- **A regression in the export pipeline is invisible until someone exports.** The export path has unit tests around its inputs and budgets, but the end-to-end render is only covered by the budget suite, which runs after a merge on `main` and against the coarse `ci` thresholds described above.
- **The audit workflows are reports.** A new advisory against a dependency nobody is upgrading will show up in a log and nowhere else; nothing opens an issue or notifies a person yet.
- **The public health endpoint.** `/api/health` no longer discloses host paths, but it still answers without a session and still reports cache hit rates and session counts. That is a deliberate trade for operator visibility; it is worth a second look before exposing an instance publicly.
- **Two hotspot menus, one of them dead code.** Hovering a hotspot opens a drawer that carries the editing controls: delete, target scene number, the auto-forward chevron, move and label (`src/components/PreviewArrow.res`). A second, text-labelled menu exists (`src/components/HotspotActionMenu.res`, mounted by `src/components/HotspotMenuLayer.res`) but only renders when `EventBus.OpenHotspotMenu` is dispatched, and nothing in `src/` dispatches it. Wiring the dispatch back makes it mount and it places itself above the top of the window (measured at y = -160 with the hotspot in the middle of the viewer), so it stays unreachable. It is left in place rather than deleted because whether it was meant to replace the drawer is a product decision.
- **`main` is the adopter path.** With branch protection requiring only a green check, a merge to `main` is a release-grade event that one green run gates.

## Decisions for the owner

1. **Release.** A release candidate is tagged from `main` as `v5.4.0-rc.1` with the notes in `CHANGELOG.md`. Promoting it to `v5.4.0` is a decision, not a formality: it is what adopters on `main` will be told is current, and the version in `package.json` moves at that point.
2. **Publish the image.** Building in CI is done; publishing to a registry (GHCR or elsewhere) needs a decision about visibility and supply chain.
3. **Tighten branch protection.** Requiring an up-to-date branch and, if anyone else ever contributes, a review.
4. **Coverage targets.** Whether to add a frontend measurement and a floor for the backend, and which number the floor should be.
5. **Runtime budgets in CI.** Turning them on costs CI minutes and catches viewer regressions; leaving them off keeps merges fast.
6. **Portal migrations.** Whether to keep carrying them indefinitely or write a short note on retiring them.
7. **Licensing.** Commercial terms are untouched by this plan and any question about them is the owner's.
8. **Hotspot menu.** There are two: the drawer that opens on hover and carries the controls today, and a text-labelled menu that nothing opens and that cannot be positioned correctly as things stand. Keeping one, or finishing the other, is a product decision.

## Decisions applied

On December 6, 2026 the owner answered the list above with "do as recommended". What that meant in practice:

| Decision | What was done |
|---|---|
| Branch protection | `main` now requires the branch to be up to date with `main` before merging, in addition to the `Build and Test` check. Reviews stay off: with a single maintainer, a required approval would block the owner's own pull requests. Force-push and branch deletion stay disabled. |
| Coverage | The frontend suite reports coverage in the coverage workflow. Both sides now have a floor a little under the measured number (26% backend lines, 54% frontend lines, 41% branches): the numbers were given a few runs to settle first, and the floors are there to stop a slide rather than to set a target. |
| Runtime budgets | They run on `main` in their own workflow, after a merge, not on pull requests. The suite needed three environment fixes before it measured anything: the workflow is pinned to `ubuntu-24.04` (Playwright does not support 26.04), the backend is built before the suite starts (the dev server was timing out), and the e2e global setup creates the local owner account (a fresh install redirects every page to `/setup`). First measured run on `main`: rapid navigation p95 1036 ms against 2000, 118 long tasks against 150, memory growth 1.0 against 3.0, bulk upload 91 s against 180 s, long simulation 6 distinct scenes against a minimum of 2. |
| Portal migrations | Documented in [legacy-portal-migrations.md](./legacy-portal-migrations.md), with the condition for retiring them and the three things a safe retirement needs. |
| Release | **Held for the owner.** Promoting `v5.4.0-rc.1` to a full release changes what adopters are told is current, and that is his call, not a maintenance step. |
| Publish the image | **Held for the owner.** Publishing outside the repo is beyond the access granted for this work. |
| Licensing | **Held for the owner.** The plan does not touch license terms. |

## Verification log

- `main` at `9cc32d50`: CI green, 7 minutes 47 seconds, bundle budget passed, npm production audit clean (run 47456712751).
- Docker image build on `main` green after three Dockerfile fixes (run 47243084263).
- Coverage workflow on `main` green, artifact `backend-coverage` uploaded (run 47456726532). Frontend side: 202 files, 1039 tests, 54.72% lines and 41.18% branches; backend 112 files, 3599 of 13423 lines (26.8%).
- Budget workflow on `main` at `250333f9` green, 3 tests in 3.3 minutes, `[budget][runtime][PASS]` (run 47636109028).
- Audit workflow after the 5.4.0 upgrades and the `webpki-root-certs` patch: 8 vulnerabilities, 9 warnings (run 47657773470).
- Audit workflow on `main` at `3e3978b9` after the December 10 dependency work: 3 vulnerabilities, 10 warnings (run 48446540427). npm: 0 production, 1 moderate in the development chain.
- Audit workflow on `main` at `9934d437` after the December 11 work: 3 vulnerabilities, 2 warnings (run 48683819784). npm: 0 vulnerabilities at every level, the first clean run.
- Image published to `ghcr.io/tobleron/robust-virtual-tour-builder`, public, tagged `latest`, `v5.4.0` and `sha-b83e7a4`.
- `v5.4.0` released on December 6, 2026: https://github.com/tobleron/robust-virtual-tour-builder/releases/tag/v5.4.0
- Fresh clone on Node 22 with npm 10.9.9: `npm ci`, `npm run res:build` and `npm run build` succeeded with no extra steps; the backend build needs OpenSSL development headers, now listed in `CONTRIBUTING.md`.
- Local: backend unit tests for the health response and the path-label helper pass; clippy clean with `--no-default-features --features builder-runtime`.
