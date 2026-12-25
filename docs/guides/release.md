# Release Process and Versioning

This repository follows [Semantic Versioning](https://semver.org/) and keeps a [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) file. This page covers what the scripts do, so a release is a sequence of commands rather than a judgement call.

## Branches: `main` and `stable`

`main` is the development branch. Work lands there continuously and a bad merge can leave it red for a few hours. Nothing is promised about `main`.

`stable` is the branch releases are cut from. It changes only through a pull request, and only when three checks are green on that pull request: Build and Test, Backend coverage, Frontend coverage. Direct pushes are off, force pushes are off, and the branch cannot be deleted. A commit on `stable` is a commit somebody looked at and decided was fit to ship.

`stable` started as an exact copy of a commit on `main`, `fadd0181`, without a rebase and with no separate history: it shares `main`'s commits and only moves forward.

What that first commit actually proves, stated plainly so nobody later reads more into it than is there: it is the newest commit on `main` where Build and Test, Backend coverage and Frontend coverage were all green (Coverage run 51586924978, 24 December 2026). The browser shard checks are not required on `stable` yet. They have never all passed on `main` in their current split, so requiring them would block every change; they become required once the suite goes green. Read the first entry on `stable` as "three gates green", not as "fully proven".

### Getting a fix onto `stable`

1. Fix it on `main` first. `main` is where the tests, the audit and the stress work happen.
2. Let it sit on `main` long enough for CI to pass and for anything it broke to show up.
3. Open a pull request into `stable` from `main`, or from a branch cut off `main` when only part of the work should ship. Say what breaks for a user if the fix is missing, and what the risk of the change is.
4. Merge only when the three required checks are green on the pull request.

Rebase and force-push onto `stable` are not allowed. The branch's history is the record of what shipped.

### Release cadence

A release is a tag on `stable`, not a tag on `main`. Patch releases (5.5.1, 5.5.2) carry bug and security fixes. Minor releases (5.5.0, 5.6.0) carry new work that has been through `main`. Nothing reaches `stable` in the same hour it reaches `main`.

The steps below are unchanged. When the release is cut, run them on `stable` rather than on `main`.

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

- CI is green on the commit you are tagging: formatting, clippy, the full test suite, the builder-only build, the production frontend build and the bundle budgets all ran. On `stable` that is enforced by branch protection rather than by memory.
- The image build passed. It is a separate workflow (`.github/workflows/docker.yml`) that builds on pull requests and publishes to GHCR from `main`.
- `scripts/guard-main-release.sh` passed. It runs in CI on `main` and fails the build if development-only authentication markers (`ALLOW_DEV_AUTH_BOOTSTRAP`, `DEV_AUTH_*`, `/api/auth/dev-login` and friends) reach production-bound code.
- The `README.md` metadata block matches `package.json`; nothing regenerates it.

## What a release does not touch

`LICENSE`, `LICENSE_COMMERCIAL` and the donation addresses in `SPONSORS.md` are not part of a version bump and do not change without the maintainer's explicit decision.
