#!/usr/bin/env bash
set -euo pipefail

# Usage:
#   pnpm prod
#   pnpm prod "fix: my commit message"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

START_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
if [[ "${START_BRANCH}" == "HEAD" ]]; then
  echo "Error: detached HEAD is not supported. Checkout a branch (e.g. develop) first." >&2
  exit 1
fi

COMMIT_MSG="${*:-chore: release to prod $(date '+%Y-%m-%d %H:%M')}"

echo "==> [0/5] Checking migration immutability against origin/main..."
git fetch origin main --quiet
bash "${ROOT_DIR}/scripts/check-migrations-immutable.sh" --base origin/main --include-worktree

echo "==> [1/5] Committing and pushing current branch (${START_BRANCH})..."
git add -A
if ! git diff --cached --quiet; then
  git commit -m "${COMMIT_MSG}"
else
  echo "No local changes to commit on ${START_BRANCH}."
fi
git push origin "${START_BRANCH}"

echo "==> [2/5] Updating main and merging develop into main..."
git checkout main
git pull --ff-only origin main
git merge --no-edit develop

echo "==> [3/5] Pushing main to origin..."
git push origin main

echo "==> [4/5] Deploying backend to production (pnpm backend:prod)..."
pnpm run backend:prod

echo "==> [5/5] Deploying frontend to production (pnpm frontend:prod)..."
pnpm run frontend:prod

if [[ "${START_BRANCH}" != "main" ]]; then
  echo "==> Returning to ${START_BRANCH}..."
  git checkout "${START_BRANCH}"
fi

echo "==> Production release complete."
