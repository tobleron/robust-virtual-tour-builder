#!/bin/bash
set -euo pipefail

BRANCH="${1:-$(git branch --show-current)}"

if [ "$BRANCH" != "main" ]; then
  exit 0
fi

echo "🔒 Running main-branch release guard..."

SEARCH_ROOTS=("backend/src" "src" "public")
MARKERS=(
  "ALLOW_DEV_AUTH_BOOTSTRAP"
  "DEV_AUTH_EMAIL"
  "DEV_AUTH_USERNAME"
  "DEV_AUTH_NAME"
  "DEV_AUTH_PASSWORD"
  "/api/auth/dev-login"
  "data-auth-dev-login"
  "Use Dev Account"
  "dev_bootstrap_login"
  "pub async fn dev_signin"
)

# ripgrep is not installed on every runner. Without a fallback the search
# below returns nothing and the guard passes without looking, which is worse
# than not having it: it reads as a check that ran.
if command -v rg >/dev/null 2>&1; then
  search() { rg -n -F --glob '!**/*.md' --glob '!**/*.sql' "$1" "${SEARCH_ROOTS[@]}" || true; }
elif command -v grep >/dev/null 2>&1; then
  search() { grep -rnF --exclude='*.md' --exclude='*.sql' -- "$1" "${SEARCH_ROOTS[@]}" || true; }
else
  echo "::error::Neither rg nor grep is available; the release guard cannot run."
  exit 2
fi

violations=""
for marker in "${MARKERS[@]}"; do
  match=$(search "$marker")
  if [ -n "$match" ]; then
    violations="${violations}\n[marker] ${marker}\n${match}\n"
  fi
done

if [ -n "$violations" ]; then
  echo "❌ Main release guard blocked production-bound code."
  echo "   Dev-only authentication/bootstrap markers are present on 'main'."
  printf "%b" "$violations"
  echo
  echo "Required action:"
  echo "1. Keep dev-only auth/bootstrap work on development."
  echo "2. Promote only production-safe commits to main."
  echo "3. Do not mix dev-login shortcuts with production feature commits."
  exit 1
fi

echo "✅ Main release guard passed."
