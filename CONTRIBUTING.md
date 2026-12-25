# Contributing

Thanks for taking a look at Robust Virtual Tour Builder. This file is the short path from a fresh clone to a merged pull request. The deeper material (topology, data flow, coding standards) lives in [DEVELOPERS_README.md](DEVELOPERS_README.md) and [docs/INDEX.md](docs/INDEX.md).

## What kind of change is welcome

- Bug fixes, especially ones with a test that fails before the fix.
- Tests, documentation, and setup improvements.
- Small, self-contained improvements to existing behavior.

Open an issue first for anything larger: new features, changes to the project file format, changes that touch the export pipeline, or anything that changes what an existing tour looks like. It is cheaper to agree on the shape before the code exists.

Two things are off limits in a pull request:

- The license files (`LICENSE`, `LICENSE_COMMERCIAL`) and the commercial terms.
- The donation addresses in [SPONSORS.md](SPONSORS.md).

Those are the maintainer's decision, not a contribution.

## Requirements

| Tool | Version | Notes |
|---|---|---|
| Node.js | 20.x | CI uses 20 |
| npm | 11.6.2 | CI pins this exact version |
| Rust | 1.94 or newer | `backend/Cargo.toml` declares `rust-version`; the crate uses edition 2024 |
| ffmpeg | any recent | video export and the backend tests |
| OpenSSL headers | any supported release | `openssl-sys` builds through `native-tls`; without the headers the backend fails at `Could not find directory of OpenSSL installation` |
| pkg-config | any recent | OpenSSL discovery |
| git | any recent | |

Install the system packages first: `libssl-dev` and `pkg-config` on Debian or Ubuntu (`apt-get install libssl-dev pkg-config`), `openssl-devel` and `pkgconf-pkg-config` on Fedora (`dnf install openssl-devel pkgconf-pkg-config`), `openssl` and `pkgconf` through Homebrew on macOS.

Docker is optional. The image builds in CI; you do not need it locally to contribute.

## Setup

```bash
git clone https://github.com/tobleron/robust-virtual-tour-builder.git
cd robust-virtual-tour-builder
npm ci
npm run res:build
```

`npm ci` (not `npm install`) is what CI runs, and it fails if `package.json` and `package-lock.json` disagree, so commit both together.

To run the app rather than just build it:

```bash
./scripts/setup-local-builder.sh   # first run: prerequisites, config, release build, start
npm run start                      # later runs
```

For hot reloading during development:

```bash
npm run dev
```

`npm run dev` starts ReScript, the service worker sync, the backend and the frontend together. `npm run dev:frontend`, `npm run dev:backend`, `npm run res:watch` run them one at a time.

## Test before you push

CI runs these in this order on every pull request. Running them locally first saves a round trip:

```bash
cargo fmt --manifest-path backend/Cargo.toml --check
cargo clippy --manifest-path backend/Cargo.toml --lib --bins -- -D warnings
npm run res:build
npm test
cargo check --manifest-path backend/Cargo.toml --no-default-features --features builder-runtime
npm audit --omit=dev --audit-level=high
npm run build
npm run budget:bundle
```

`npm test` is `npm run test:all`: the ReScript build, the frontend tests, and `cargo test`. Two shortcuts:

- `npm run test:frontend` runs only the frontend suite.
- `cd backend && cargo test` runs only the Rust tests.

The runtime budget suite (Playwright, `npm run budget:ci`) is off in CI by default because it is slow; run it when you touch the viewer, the export path or anything that changes bundle size.

The `video-export` feature is on by default, so a plain `cargo test` builds the whole crate. On a small machine (2 GB is not enough for the default build) use the builder-only configuration instead: `cargo check --no-default-features --features builder-runtime`.

If a test needs a browser, `npm run test:e2e` uses Playwright; install Chromium once with `npx playwright install chromium`.

## Style

- ReScript: `npm run rs:fmt` (also `npm run format` for both languages). ReScript warnings are errors in this repo (`"warnings": {"error": "+A"}`), so a warning fails the build rather than scrolling past.
- Rust: `cargo fmt`, and clippy must be clean with `-D warnings`. Do not silence a lint with `#[allow(...)]` unless the lint is genuinely wrong here, and say why in a comment.
- No stray `console.log` in shipped code; `npm run lint:rescript-console` checks.
- JSON handling follows the repo's combinators standard; `npm run lint:rescript-json-standards` checks.

## Branches, commits and pull requests

- Branch from `main`. `main` is the development branch; there is no long-lived development branch.
- `stable` is the release branch. It takes changes only through a pull request and only when the three required checks are green. Do not push to it directly, do not force-push it, do not delete it. See [docs/guides/release.md](docs/guides/release.md) for what `stable` promises and how a fix gets there.
- Keep pull requests small and single-purpose. A bug fix and a refactor in one PR is two PRs.
- Commit messages use a prefix that says what kind of change it is: `feat:`, `fix:`, `docs:`, `test:`, `chore:`, `ops:`. The subject is imperative and short; the body explains why, not what.
- Fill in the pull request template. The "how was this tested" section is the one reviewers read first.
- CI must be green before merge. Merges are squash merges, so the PR title becomes the commit subject on `main`: write it as a commit message.
- Do not force-push to `main` or `stable`, and do not delete branches you did not create.

## Documentation

- Docs live under `docs/`, indexed by [docs/INDEX.md](docs/INDEX.md). If you add a page, add it to the index in the same PR.
- If your change alters a documented behavior, a command, an endpoint or a config key, update the doc in the same PR. A stale doc is a bug report waiting to happen.
- User-facing changes get an entry under `## [Unreleased]` in [CHANGELOG.md](CHANGELOG.md), following Keep a Changelog.

## Reporting a security problem

Do not open a public issue. [SECURITY.md](SECURITY.md) has the private reporting path and the supported versions.

## Licensing of contributions

Contributions are accepted under the repository's AGPL v3 terms (see [LICENSE](LICENSE)). If you are contributing on behalf of a company that needs different terms, or you are working on a commercial integration, talk to the maintainer first: `arto.eg@gmail.com`.
