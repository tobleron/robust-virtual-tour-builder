#!/usr/bin/env bash
# Cheap gates, in the order they fail cheapest. Every one of these has, at some
# point today, been green in the harness that happened to be open and red in the
# other: a Rescript warning that is an error in CI, a unit-test mock missing an
# export a new function needed. Run this before a push rather than remembering.
#
# Install once per clone:
#   cp scripts/pre-push.sh .git/hooks/pre-push && chmod +x .git/hooks/pre-push
set -u
fail() { printf '\npre-push: %s\n' "$1" >&2; exit 1; }

echo "pre-push: clean ReScript build"
rm -rf lib/bs
npx rescript build > /tmp/pre-push-res.log 2>&1 || {
  tail -30 /tmp/pre-push-res.log >&2
  fail "ReScript build failed (full log: /tmp/pre-push-res.log)"
}

echo "pre-push: unit tests"
npx vitest run tests/unit > /tmp/pre-push-vitest.log 2>&1 || {
  grep -aE "×|Error:|failed" /tmp/pre-push-vitest.log | head -20 >&2
  fail "unit tests failed (full log: /tmp/pre-push-vitest.log)"
}

echo "pre-push: ok"
