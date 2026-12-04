# One-week plan: enterprise-grade readiness

Started: December 1, 2026. Owner: repo maintainer. Work is done as small PRs into `main`, merged only after local tests and green CI.

"Enterprise grade" here means a company can adopt, audit and operate the builder with confidence. It does not mean new features. The goals are measurable, and each day ends with a short result in this file's log.

## Ground rules
- Builder behavior stays unchanged unless a bug is fixed, and every fix gets a test.
- No license or donation-address changes without the owner's decision.
- Nothing is claimed that has not been verified (tests, CI, or a command run).

## Day-by-day goals

| Day | Date | Theme | Goals | Done when |
|---|---|---|---|---|
| 1 | Dec 2 | Security baseline | Add SECURITY.md (reporting path, supported versions). Add CI dependency audits (`npm audit`, `cargo audit`) as non-blocking reports. Review auth, session, rate-limit and upload-size defaults against docs/security. | SECURITY.md merged. Audit results listed with a triage of real issues. |
| 2 | Dec 3 | Upload and processing | Audit upload, image processing and error paths (UploadProcessor, backend media routes). Fix bugs found with tests. Check limits and bad-input handling (corrupt, huge, wrong-format files). | Each fix has a failing-then-passing test. Bad input never crashes the server. |
| 3 | Dec 4 | Project save and load | Audit project save/load, import/export, JSON parsing and schema versioning. Add a project-file version check with a clear error for unknown versions. Round-trip tests. | Round-trip test passes. Old project files still load. |
| 4 | Dec 5 | Quality gates in CI | Add lint/format checks (rustfmt, clippy, ReScript warnings) as CI steps, fixing the existing findings in small PRs. Add a coverage report. Branch protection recommendation written for the owner. | CI shows format, lint and tests. No new warnings allowed. |
| 5 | Dec 6 | Operations | Health and readiness endpoint check. Structured logging review (no secrets, no file paths of users). Backup and restore procedure for the SQLite database. Docker image review (non-root user, pinned versions, healthcheck). | docs/operations has a backup/restore and upgrade guide. Docker image builds in CI. |
| 6 | Dec 7 | Documentation and onboarding | CONTRIBUTING.md, PR template, architecture overview refresh, fresh-clone install test on a clean machine, troubleshooting guide. Release process and versioning notes in CHANGELOG. | A new contributor can install, test and open a PR from the docs alone. |
| 7 | Dec 8 | Release and review | Tag a release candidate with release notes. Re-run all audits. Write a readiness report: what is done, what is not, and known risks. List open decisions for the owner. | Release candidate tagged. Readiness report committed. |

## Decisions the owner may need to make
- None open. Branch protection, private vulnerability reporting, Dependabot alerts and security updates, and secret scanning were turned on in GitHub on Dec 1.
- License questions raised by companies (LICENSE_COMMERCIAL) are not touched by this plan.

## Daily log
- Dec 1: Portal removed from the repo (#228 to #230). CI now also checks the builder-only build (#226). This plan added.
- Dec 2 (day 1): SECURITY.md added. CI now fails on high-severity npm production advisories. `npm audit` found 2 high advisories in exifreader (denial of service on crafted images); fixed by upgrading to 4.57.
- Dec 2 (day 2, started): image uploads now cap the small multipart fields at 1MB (#265; before, only the file field was limited). About 30 Dependabot dependency updates merged after CI, including actions/checkout 7 and setup-node 7; main CI stays green. Held for manual review: reqwest 0.11 to 0.12 (#236), prometheus 0.14 (#240) and rust-toolchain action 2 (#234), whose CI failed in the full test step.
- Dec 3 (day 3): importing a project archive is now limited in unpacked size, entry count and project.json size (zip bomb guard, #274). Saved projects now carry a schemaVersion; a project from a newer format is rejected with a clear message, and older files without the field still load.
- Dec 3 (day 4): CI now checks Rust formatting (#276) and clippy (#277, which also cleared the 37 findings it reported). ReScript warnings were already errors (`"warnings": {"error": "+A"}`), so `npm run res:build` in CI covers them; nothing to add. Clippy runs blocking on the default feature set, the same build CI tests; its first pass over that surface found 5 more findings in the video-export code, cleared in #280, which left a single clippy step instead of two. While doing this, the critical Dependabot advisory on `zip` (CVSS 9.9, parser differential on untrusted archives) was fixed by moving to zip 9.9 with only the deflate codec, and `rustls-webpki` 0.103.x went to 0.103.17 (#278). Coverage reporting is deferred: it needs a new dev dependency and a full test run, and it is worth doing together with the day-6 fresh-clone test.
- Dec 4 (day 5): the container now runs as a non-root user (uid 10001) with a healthcheck on `/health`, the cheap liveness route, and the image is built in CI by a separate Docker workflow on main (#282). That build immediately found two things Build and Test could not see: the Dockerfile copied the gitignored `lib/` directory, so it could not build from a clean checkout at all (#285), and it pinned Rust 1.88 while `zip` 9.9 needs 1.89 (#286, and `backend/Cargo.toml` now declares `rust-version`). Operators got a backup, restore and upgrade guide for the WAL-mode SQLite database (#283). A logging review removed two leaks: the missing-`RESEND_API_KEY` fallback wrote password reset and verification links to the log before raising the production error, and file serving logged absolute user paths (#284). Open finding for day 6: `/api/health` returns the absolute cache and database directories in its JSON and the sidebar health panel renders them; closing that needs a matching frontend change.
