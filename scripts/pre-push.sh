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

# A change that touches state identity, persistence or the save path has to run
# the save specs, not just the specs that name the feature it changed. This gate
# exists because a name-field fix once passed the tour-name spec and the
# room-name specs while quietly stopping saves on loaded projects: the outage
# spec found it, and nothing else would have.
echo "pre-push: save-path specs (gated on changed files)"
BASE_REF=$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)
if [ -n "$BASE_REF" ]; then
  BASE=$(git merge-base HEAD "$BASE_REF" 2>/dev/null || echo HEAD~1)
else
  BASE=HEAD~1
fi
CHANGED=$(git diff --name-only "$BASE"..HEAD 2>/dev/null || true)
if printf '%s\n' "$CHANGED" | grep -qE 'src/(utils/(PersistenceLayer|SaveStatus|DraftRecord|PendingDraftRestore|ServerVersion|ProjectContentSignature)|core/(StateSnapshot|AppEffects|AppContextSlices)|components/Sidebar/|systems/.*[Ss]ave)'; then
  echo "pre-push: save/persistence files changed, running the save specs"
  npx playwright test tests/e2e/save-outage.spec.ts tests/e2e/save-intent-in-flight.spec.ts --reporter=line > /tmp/pre-push-save.log 2>&1 || {
    grep -aE "passed|failed|Error:|Expected|Received" /tmp/pre-push-save.log | head -20 >&2
    fail "save-path specs failed (full log: /tmp/pre-push-save.log)"
  }
else
  echo "pre-push: no save/persistence files changed, skipping the save specs"
fi

echo "pre-push: ok"
