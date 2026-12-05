## What changed

<!-- One paragraph. What is different after this PR, for a user or an operator. -->

## Why

<!-- The bug, the issue number, or the reason. Link the issue if there is one. -->

## How this was tested

<!-- Paste the commands you ran and the result. "CI will tell me" is not an answer. -->
- [ ] `npm test` (or the focused subset you ran, and why)
- [ ] `cargo clippy --manifest-path backend/Cargo.toml --lib --bins -- -D warnings`
- [ ] `npm run res:build` / `npm run build` when frontend code changed

## Checklist

- [ ] The change is one thing, not several unrelated things
- [ ] A bug fix has a test that fails without the fix
- [ ] Docs updated if behavior, a command, an endpoint or a config key changed
- [ ] `CHANGELOG.md` has an entry under `[Unreleased]` for user-facing changes
- [ ] No changes to `LICENSE`, `LICENSE_COMMERCIAL` or the donation addresses in `SPONSORS.md`

## Risk and rollback

<!-- What could break, who would notice, and how to undo it. Write "low risk, docs only" when that is true. -->
