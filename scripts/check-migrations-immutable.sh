#!/usr/bin/env bash
# Guard against modifying or deleting already-published Supabase migrations.
# Supabase CLI tracks migrations by 14-digit version prefix only; edits to
# already-applied files are silently ignored by `supabase db push`.
#
# Usage:
#   bash scripts/check-migrations-immutable.sh                    # compare origin/main...HEAD
#   bash scripts/check-migrations-immutable.sh --base main        # compare main...HEAD
#   bash scripts/check-migrations-immutable.sh --staged           # pre-commit check on staged files
#
# Escape hatch (emergency fresh-reset ordering fixes only):
#   ALLOW_MIGRATION_EDIT=1 bash scripts/check-migrations-immutable.sh

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [[ "${ALLOW_MIGRATION_EDIT:-0}" == "1" ]]; then
  echo "Warning: ALLOW_MIGRATION_EDIT=1 set — skipping immutable migration guard." >&2
  exit 0
fi

MODE="range"
BASE_REF=""
INCLUDE_WORKTREE=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --staged)
      MODE="staged"
      shift
      ;;
    --include-worktree)
      INCLUDE_WORKTREE=true
      shift
      ;;
    --base)
      BASE_REF="${2:-}"
      if [[ -z "$BASE_REF" ]]; then
        echo "Error: --base requires a git ref." >&2
        exit 2
      fi
      shift 2
      ;;
    -h|--help)
      sed -n '2,12p' "$0"
      exit 0
      ;;
    --)
      shift
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 2
      ;;
  esac
done

resolve_base_ref() {
  if [[ -n "$BASE_REF" ]]; then
    if git rev-parse --verify --quiet "$BASE_REF" >/dev/null; then
      printf '%s' "$BASE_REF"
      return 0
    fi
    echo "Error: base ref '$BASE_REF' not found." >&2
    exit 2
  fi

  if git rev-parse --verify --quiet origin/main >/dev/null; then
    printf '%s' "origin/main"
  elif git rev-parse --verify --quiet main >/dev/null; then
    printf '%s' "main"
  else
    printf '%s' ""
  fi
}

filter_top_level_migrations() {
  # Only top-level supabase/migrations/*.sql (ignore _legacy/ and non-sql files)
  awk '$2 ~ /^supabase\/migrations\/[^\/]+\.sql$/ { print $0 }'
}

BASE="$(resolve_base_ref)"

if [[ "$MODE" == "staged" ]]; then
  STAGED_MD="$(git diff --cached --name-status --diff-filter=MD -- 'supabase/migrations/*.sql' | filter_top_level_migrations || true)"
  if [[ -z "$STAGED_MD" ]]; then
    exit 0
  fi

  PUBLISHED_VIOLATIONS=""
  UNPUBLISHED_WARNINGS=""

  while IFS=$'\t' read -r status file; do
    [[ -z "$file" ]] && continue
    if [[ -n "$BASE" ]] && git cat-file -e "${BASE}:${file}" 2>/dev/null; then
      PUBLISHED_VIOLATIONS+="${status}	${file}"$'\n'
    else
      UNPUBLISHED_WARNINGS+="${status}	${file}"$'\n'
    fi
  done <<< "$STAGED_MD"

  if [[ -n "$UNPUBLISHED_WARNINGS" ]]; then
    echo "Warning: modifying/deleting unmerged migration file(s) (not yet on ${BASE:-main}):" >&2
    printf '%s' "$UNPUBLISHED_WARNINGS" | sed 's/^/  /' >&2
    echo "If already applied locally via backend:local, create a new forward migration instead." >&2
  fi

  if [[ -n "$PUBLISHED_VIOLATIONS" ]]; then
    cat >&2 <<EOF

ERROR: Already-published migration file(s) were modified or deleted!
Supabase tracks migrations by filename version only — edits to existing files
on ${BASE} will be SILENTLY IGNORED when deploying to production.

Offending file(s):
$(printf '%s' "$PUBLISHED_VIOLATIONS" | sed 's/^/  /')

How to fix:
  1. Restore the published file(s):
     git checkout ${BASE} -- <file>
  2. Put your new SQL changes in a new forward migration:
     pnpm run backend:new-migration -- <descriptive_name>

(Emergency bypass for fresh-reset fixes only: ALLOW_MIGRATION_EDIT=1 git commit ...)
EOF
    exit 1
  fi

  exit 0
fi

# Range mode: compare BASE...HEAD
if [[ -z "$BASE" ]]; then
  echo "Warning: neither origin/main nor main ref found — skipping immutable migration check." >&2
  exit 0
fi

VIOLATIONS="$(git diff --name-status --diff-filter=MD "${BASE}...HEAD" -- 'supabase/migrations/*.sql' | filter_top_level_migrations || true)"

if [[ "${INCLUDE_WORKTREE}" == true ]]; then
  WT_MD="$(git diff --name-status --diff-filter=MD HEAD -- 'supabase/migrations/*.sql' | filter_top_level_migrations || true)"
  if [[ -n "$WT_MD" ]]; then
    while IFS=$'\t' read -r status file; do
      [[ -z "$file" ]] && continue
      if git cat-file -e "${BASE}:${file}" 2>/dev/null; then
        VIOLATIONS="${VIOLATIONS:+${VIOLATIONS}$'\n'}${status}	${file}"
      fi
    done <<< "$WT_MD"
  fi
fi

# Deduplicate if a file was edited both in branch history and working tree
if [[ -n "$VIOLATIONS" ]]; then
  VIOLATIONS="$(printf '%s\n' "$VIOLATIONS" | awk '!seen[$0]++')"
fi

if [[ -n "$VIOLATIONS" ]]; then
  cat >&2 <<EOF

ERROR: Published migration file(s) from ${BASE} were modified or deleted in HEAD!
Supabase tracks migrations by filename version only — edits to existing files
will be SILENTLY IGNORED by \`supabase db push\` during production deploy.

Offending file(s):
$(printf '%s\n' "$VIOLATIONS" | sed 's/^/  /')

How to fix:
  1. Restore the original file(s) from ${BASE}:
     git checkout ${BASE} -- <file>
  2. Move the new changes into a new forward migration:
     pnpm run backend:new-migration -- <descriptive_name>
  3. Apply locally (pnpm run backend:local) and commit before deploying.

(Emergency bypass for intentional fresh-reset fixes only: ALLOW_MIGRATION_EDIT=1)
EOF
  exit 1
fi

echo "Immutable migration check passed (no migrations from ${BASE} modified or deleted)."
