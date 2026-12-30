#!/usr/bin/env bash
set -euo pipefail

# Usage:
#   pnpm run backend:prod
#   DEPLOY_VERBOSE=true pnpm run backend:prod
#
# Requires SUPABASE_ACCESS_TOKEN (+ SUPABASE_PROJECT_REF) in web/.env.profile.prod.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

# shellcheck source=scripts/lib/deploy-ui.sh
source "${ROOT_DIR}/scripts/lib/deploy-ui.sh"

TEMP_LOGS=()
cleanup_backend_logs() {
  for f in "${TEMP_LOGS[@]:-}"; do
    [[ -n "${f}" && -f "${f}" ]] && rm -f "${f}"
  done
}
trap cleanup_backend_logs EXIT

supabase_cmd() {
  if [[ -x "${ROOT_DIR}/node_modules/.bin/supabase" ]]; then
    "${ROOT_DIR}/node_modules/.bin/supabase" "$@"
  else
    pnpm exec supabase "$@"
  fi
}

link_supabase_project() {
  if [[ -n "${SUPABASE_PROJECT_REF:-}" ]]; then
    supabase_cmd link --project-ref "${SUPABASE_PROJECT_REF}"
  elif [[ -f "${ROOT_DIR}/supabase/.temp/project-ref" ]]; then
    echo "Using linked project: $(cat "${ROOT_DIR}/supabase/.temp/project-ref")"
  else
    echo "Error: set SUPABASE_PROJECT_REF in web/.env.profile.prod or run pnpm run backend:link once."
    return 1
  fi
}

generate_prod_types() {
  mkdir -p web/src/types
  supabase_cmd gen types typescript --linked --schema public > web/src/types/database.types.ts
}

run_post_push_drift_audit() {
  if [[ "${SKIP_DRIFT_CHECK:-0}" == "1" ]]; then
    echo "DRIFT_STATUS=skipped (SKIP_DRIFT_CHECK=1)"
    return 0
  fi
  if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
    echo "DRIFT_STATUS=skipped (Docker not running)"
    return 0
  fi
  local drift_args=(--save)
  if [[ "${DRIFT_FAIL_ON_PROD:-0}" == "1" ]]; then
    drift_args+=(--fail-on-drift)
  fi
  SUPABASE_SKIP_LINK=1 bash "${ROOT_DIR}/scripts/check-prod-drift.sh" "${drift_args[@]}"
}

deploy_progress_init 8 "Backend Production Deploy"

deploy_step "Verify migrations are immutable" bash "${ROOT_DIR}/scripts/check-migrations-immutable.sh"
TEMP_LOGS+=("${DEPLOY_LAST_LOG}")

deploy_step "Run backend tests" node "${ROOT_DIR}/scripts/test-backend.mjs"
TEMP_LOGS+=("${DEPLOY_LAST_LOG}")

deploy_step "Switch environment to prod" bash "${ROOT_DIR}/scripts/env-switch.sh" prod
TEMP_LOGS+=("${DEPLOY_LAST_LOG}")

# shellcheck source=scripts/load-supabase-deploy-env.sh
source "${ROOT_DIR}/scripts/load-supabase-deploy-env.sh"

if [[ -z "${SUPABASE_ACCESS_TOKEN:-}" ]]; then
  deploy_log "Error: set SUPABASE_ACCESS_TOKEN in web/.env.profile.prod (copied to web/.env by env:prod)."
  deploy_log "Create a token: https://supabase.com/dashboard/account/tokens"
  exit 1
fi
export SUPABASE_ACCESS_TOKEN

deploy_step "Link Supabase project" link_supabase_project
TEMP_LOGS+=("${DEPLOY_LAST_LOG}")

PROJECT_REF_DISPLAY="${SUPABASE_PROJECT_REF:-$(cat "${ROOT_DIR}/supabase/.temp/project-ref" 2>/dev/null || echo unknown)}"

deploy_step "Push migrations to production" supabase_cmd db push --linked --include-all
PUSH_LOG="${DEPLOY_LAST_LOG}"
TEMP_LOGS+=("${PUSH_LOG}")

PUSHED_MIGRATIONS=""
if [[ -n "${PUSH_LOG}" && -f "${PUSH_LOG}" ]]; then
  PUSHED_MIGRATIONS="$(grep -E 'Applying migration |Remote database is up to date' "${PUSH_LOG}" || true)"
fi

deploy_step "Audit production schema drift" run_post_push_drift_audit
DRIFT_LOG="${DEPLOY_LAST_LOG}"
TEMP_LOGS+=("${DRIFT_LOG}")

DRIFT_SUMMARY="clean (no DDL drift)"
if [[ -n "${DRIFT_LOG}" && -f "${DRIFT_LOG}" ]]; then
  if grep -q '^DRIFT_STATUS=' "${DRIFT_LOG}"; then
    DRIFT_SUMMARY="$(grep -m1 '^DRIFT_STATUS=' "${DRIFT_LOG}" | cut -d= -f2-)"
  elif grep -q 'DRIFT DETECTED' "${DRIFT_LOG}"; then
    DRIFT_FILE="$(grep -m1 '^Saved review SQL to:' "${DRIFT_LOG}" | sed 's/^Saved review SQL to: *//' || true)"
    DRIFT_SUMMARY="WARNING: drift detected (${DRIFT_FILE:-see log})"
  fi
fi

deploy_step "Regenerate TypeScript types" generate_prod_types
TEMP_LOGS+=("${DEPLOY_LAST_LOG}")

DEPLOY_VERSION="$(bash "${ROOT_DIR}/scripts/bump-app-release-version.sh")"
deploy_step "Record backend release (${DEPLOY_VERSION})" bash "${ROOT_DIR}/scripts/record-app-release.sh" backend "${DEPLOY_VERSION}"
TEMP_LOGS+=("${DEPLOY_LAST_LOG}")

echo ""
echo "══════════════════════════════════════════════════════════════"
echo "  Backend deploy succeeded"
echo "══════════════════════════════════════════════════════════════"
echo "  Release version    ${DEPLOY_VERSION}"
echo "  Supabase project   ${PROJECT_REF_DISPLAY}"
echo "  Drift audit        ${DRIFT_SUMMARY}"
if [[ -n "${PUSHED_MIGRATIONS}" ]]; then
  while IFS= read -r line; do
    echo "  Migration          ${line}"
  done <<< "${PUSHED_MIGRATIONS}"
fi
echo "══════════════════════════════════════════════════════════════"
echo ""
