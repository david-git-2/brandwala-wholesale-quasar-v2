#!/usr/bin/env bash
# Read-only drift audit: compare live linked production schema against the
# repo's supabase/migrations/ chain (replayed in a temporary shadow DB).
#
# Direction: --from linked --to migrations
# Output shows DDL changes that exist in supabase/migrations/ but are missing
# or different on production (e.g., from past edits to already-applied files).
#
# NOTE:
# - Never modifies production and never resets your local database.
# - Detects DDL drift only (tables, columns, RPCs, triggers, views, RLS, indexes).
#   Does NOT detect DML drift (seed rows, INSERT/UPDATE backfills).
# - Review output carefully before turning any real missing changes into a
#   new forward migration (`pnpm run backend:new-migration -- <name>`).
#
# Usage:
#   pnpm run backend:drift-check
#   pnpm run backend:drift-check -- --save
#   pnpm run backend:drift-check -- --schema public
#   pnpm run backend:drift-check -- --fail-on-drift

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

SCHEMAS="public,money_kernel"
SAVE_FILE=false
FAIL_ON_DRIFT=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --schema|-s)
      SCHEMAS="${2:-}"
      if [[ -z "$SCHEMAS" ]]; then
        echo "Error: --schema requires a comma-separated schema list." >&2
        exit 2
      fi
      shift 2
      ;;
    --save)
      SAVE_FILE=true
      shift
      ;;
    --fail-on-drift)
      FAIL_ON_DRIFT=true
      shift
      ;;
    -h|--help)
      sed -n '2,22p' "$0"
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

supabase_cmd() {
  if [[ -x "${ROOT_DIR}/node_modules/.bin/supabase" ]]; then
    "${ROOT_DIR}/node_modules/.bin/supabase" "$@"
  else
    pnpm exec supabase "$@"
  fi
}

if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
  echo "Error: Docker must be running so Supabase CLI can build a temporary shadow DB." >&2
  exit 1
fi

# shellcheck source=scripts/load-supabase-deploy-env.sh
source "${ROOT_DIR}/scripts/load-supabase-deploy-env.sh"

if [[ -z "${SUPABASE_ACCESS_TOKEN:-}" ]]; then
  echo "Error: set SUPABASE_ACCESS_TOKEN in web/.env.profile.prod." >&2
  exit 1
fi
export SUPABASE_ACCESS_TOKEN

if [[ "${SUPABASE_SKIP_LINK:-0}" != "1" ]]; then
  if [[ -n "${SUPABASE_PROJECT_REF:-}" ]]; then
    supabase_cmd link --project-ref "${SUPABASE_PROJECT_REF}" >/dev/null
  elif [[ ! -f "${ROOT_DIR}/supabase/.temp/project-ref" ]]; then
    echo "Error: set SUPABASE_PROJECT_REF in web/.env.profile.prod or run pnpm run backend:link once." >&2
    exit 1
  fi
fi

mkdir -p "${ROOT_DIR}/supabase/.temp"
STAMP="$(date '+%Y%m%d_%H%M%S')"
OUT_FILE="${ROOT_DIR}/supabase/.temp/prod-drift-${STAMP}.sql"

echo "Comparing live production (linked) -> repo migrations (schemas: ${SCHEMAS})..."
echo "(Read-only: uses a temporary shadow DB; production and local DB are untouched.)"
echo ""

supabase_cmd db diff \
  --from linked \
  --to migrations \
  --schema "${SCHEMAS}" \
  --use-pg-delta \
  --output "${OUT_FILE}"

# Strip blank lines / SQL comments to check if any real statements exist
NON_EMPTY="$(grep -Ev '^[[:space:]]*(--|$)' "${OUT_FILE}" || true)"

if [[ -z "${NON_EMPTY}" ]]; then
  rm -f "${OUT_FILE}"
  echo "No DDL drift detected between linked production and supabase/migrations/."
  exit 0
fi

echo "══════════════════════════════════════════════════════════════"
echo "  DRIFT DETECTED: production differs from supabase/migrations/"
echo "══════════════════════════════════════════════════════════════"

if [[ "${SAVE_FILE}" == true ]]; then
  echo "Saved review SQL to: ${OUT_FILE}"
  echo ""
  echo "First 80 lines:"
  head -n 80 "${OUT_FILE}"
else
  cat "${OUT_FILE}"
  rm -f "${OUT_FILE}"
fi

echo ""
echo "Next steps (do NOT apply raw diff blindly):"
echo "  1. Inspect the SQL above for real missing RPCs/columns/policies vs benign noise."
echo "  2. Copy only the intended forward DDL into a new migration:"
echo "     pnpm run backend:new-migration -- fix_prod_drift"
echo "  3. Test locally with \`pnpm run backend:local\` before deploying."

if [[ "${FAIL_ON_DRIFT}" == true ]]; then
  exit 1
fi
