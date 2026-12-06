# Release Process and Versioning

This repository follows [Semantic Versioning](https://semver.org/) and keeps a [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) file. This page covers what the scripts do, so a release is a sequence of commands rather than a judgement call.

## Where the version lives

| File | Field | Written by |
|---|---|---|
| `package.json` | `version`, `buildNumber` | `scripts/bump-version.js` |
| `src/utils/Version.res` | `version`, `buildNumber`, build info | `scripts/update-version.js` |
| `index.html` | `?v=` cache busters on local assets | `scripts/update-version.js` |
| `src/ServiceWorkerMain.res` | `cacheName`, precache asset list | `scripts/sync-sw.cjs` |
| `public/service-worker.js` | bundled worker | `scripts/sync-sw.cjs` (via esbuild) |
| `CHANGELOG.md` | version section | `scripts/update-changelog.js` |
| `README.md` | the `METADATA_START` block | by hand |

`package.json` is the source of truth. `src/utils/Version.res` is generated and says so at the top: never edit it directly.

## How the number moves

`scripts/bump-version.js` reads a conventional commit message and picks the bump:

| Commit prefix | Bump |
|---|---|
| `feat:`, `feat(scope):`, `refactor:`, `perf:` | minor |
| `fix:`, `chore:`, `test:`, `docs:`, `build:`, `ci:`, `merge` | patch |
| `breaking change:` or any `type!:` / `type(scope)!:` | major |
| anything else | no semantic bump; `buildNumber` increments |

A semantic bump resets `buildNumber` to 0, which is what marks a new release cycle. A run with no recognized prefix only increments the build number, so day-to-day work on `main` does not create a release.

## Cutting a release

```bash
# 1. Pick the bump from the release's headline change, or name it explicitly.
node scripts/bump-version.js "feat: add scene duplication"   # or: major | minor | patch

# 2. Propagate the version into the generated files and cache busters.
npm run version-sync

# 3. Write the changelog section for the new version.
node scripts/update-changelog.js "feat: add scene duplication"

# 4. Update the METADATA block in README.md by hand: Version, Build, Release Date.

# 5. Review, commit, tag, push.
git add package.json CHANGELOG.md index.html src/utils/Version.res README.md \
  src/ServiceWorkerMain.res public/service-worker.js
git commit -m "chore(release): v5.4.0"
git tag v5.4.0
git push origin main
git push origin v5.4.0
```

Pushing the tag also builds and publishes the release image, and that is the only thing that produces a `v<version>` image tag. Record the image tag, the commit and the digest in the release notes.

Then create a GitHub release from the tag, using the changelog section as the body. That release is what [SECURITY.md](../../SECURITY.md) refers to as "the latest release on `main`": security fixes go to the newest release, older versions are not patched.

`scripts/update-changelog.js` inserts a `## [x.y.z] - date` section and sorts the entry into Added, Fixed or Changed by commit prefix. Keep `## [Unreleased]` for work that has landed but has no version yet; it is what a reader of `main` sees between releases.

## Before you tag

- CI on `main` is green: formatting, clippy, the full test suite, the builder-only build, the production frontend build and the bundle budgets all ran.
- The image build passed. It is a separate workflow (`.github/workflows/docker.yml`) that builds on pull requests and publishes to GHCR from `main`.
- `scripts/guard-main-release.sh` passed. It runs in CI on `main` and fails the build if development-only authentication markers (`ALLOW_DEV_AUTH_BOOTSTRAP`, `DEV_AUTH_*`, `/api/auth/dev-login` and friends) reach production-bound code.
- The `README.md` metadata block matches `package.json`; nothing regenerates it.

## What a release does not touch

`LICENSE`, `LICENSE_COMMERCIAL` and the donation addresses in `SPONSORS.md` are not part of a version bump and do not change without the maintainer's explicit decision.
