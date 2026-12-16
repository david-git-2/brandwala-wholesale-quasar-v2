#!/usr/bin/env bash
set -euo pipefail

# Usage:
#   pnpm run frontend:prod
#   pnpm run frontend:prod -- tradeflowbd
#   DEPLOY_VERBOSE=true pnpm run frontend:prod

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

# shellcheck source=scripts/lib/deploy-ui.sh
source "${ROOT_DIR}/scripts/lib/deploy-ui.sh"

PAGES_DEPLOY_BRANCH="${CF_PAGES_DEPLOY_BRANCH:-main}"

if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  CURRENT_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
  if [[ "${CURRENT_BRANCH}" != "${PAGES_DEPLOY_BRANCH}" ]]; then
    deploy_log "Error: production frontend deploy must run on git branch '${PAGES_DEPLOY_BRANCH}' (current: ${CURRENT_BRANCH})."
    deploy_log "  git checkout ${PAGES_DEPLOY_BRANCH} && git pull"
    deploy_log "  pnpm run frontend:prod"
    exit 1
  fi
fi

TEMP_LOGS=()
WRANGLER_DEPLOY_LOG="$(mktemp)"
TEMP_LOGS+=("${WRANGLER_DEPLOY_LOG}")

cleanup_frontend_logs() {
  for f in "${TEMP_LOGS[@]:-}"; do
    [[ -n "${f}" && -f "${f}" ]] && rm -f "${f}"
  done
}
trap cleanup_frontend_logs EXIT

wrangler_cmd() {
  if [[ -x "${ROOT_DIR}/node_modules/.bin/wrangler" ]]; then
    "${ROOT_DIR}/node_modules/.bin/wrangler" "$@"
  elif [[ -n "${WRANGLER_VERSION:-}" ]]; then
    npx -y "wrangler@${WRANGLER_VERSION}" "$@"
  else
    pnpm exec wrangler "$@"
  fi
}

install_deps() {
  pnpm install --frozen-lockfile || pnpm install
}

check_cloudflare_auth() {
  if [[ "${CF_FORCE_WRANGLER_LOGIN:-}" == "true" ]]; then
    wrangler_cmd login
    return 0
  fi

  local has_token=0
  if [[ -n "${CLOUDFLARE_API_TOKEN:-}" || -n "${CF_API_TOKEN:-}" ]]; then
    has_token=1
  fi
  if [[ "${has_token}" -eq 1 && -n "${CLOUDFLARE_ACCOUNT_ID:-}" ]]; then
    return 0
  fi

  local whoami_timeout="${CF_WRANGLER_WHOAMI_TIMEOUT_SECONDS:-90}"
  set +e
  local whoami_tmp
  whoami_tmp="$(mktemp)"
  ( wrangler_cmd whoami >"${whoami_tmp}" 2>&1 ) &
  local whoami_pid=$!
  local waited=0
  while kill -0 "${whoami_pid}" 2>/dev/null && [[ "${waited}" -lt "${whoami_timeout}" ]]; do
    sleep 1
    waited=$((waited + 1))
  done
  local whoami_code
  if kill -0 "${whoami_pid}" 2>/dev/null; then
    echo "Error: wrangler whoami did not finish within ${whoami_timeout}s (network, DNS, or Cloudflare API)."
    kill "${whoami_pid}" 2>/dev/null || true
    wait "${whoami_pid}" 2>/dev/null || true
    whoami_code=124
  else
    wait "${whoami_pid}"
    whoami_code=$?
  fi
  if [[ -s "${whoami_tmp}" ]]; then
    cat "${whoami_tmp}"
  fi
  rm -f "${whoami_tmp}"
  set -e

  if [[ "${whoami_code}" -eq 0 ]]; then
    return 0
  fi

  if [[ "${whoami_code}" -eq 124 ]]; then
    echo "Tip: try again on a stable network, or set CLOUDFLARE_API_TOKEN and retry."
    return 1
  fi

  if [[ -n "${CLOUDFLARE_API_TOKEN:-}" || -n "${CF_API_TOKEN:-}" ]]; then
    echo "Error: an API token is set but wrangler whoami failed (exit ${whoami_code})."
    echo "  Add CLOUDFLARE_ACCOUNT_ID to web/.env.profile.prod or give the token Account -> Account Settings -> Read."
    return 1
  fi

  if [[ -t 1 ]]; then
    wrangler_cmd login
    return 0
  fi

  echo "Error: Cloudflare CLI is not logged in and this is not an interactive terminal."
  echo "  Run once in Terminal: wrangler login, or set CLOUDFLARE_API_TOKEN in web/.env.profile.prod."
  return 1
}

print_frontend_deploy_success() {
  local version="$1"
  local log_path="$2"
  local dist_files="$3"
  local dist_mb="$4"
  local preview_url=""
  local live_url="${VITE_PRODUCTION_APP_URL:-}"

  if [[ -f "${log_path}" ]]; then
    preview_url="$(grep -Eo 'https://[a-f0-9]+\.[^[:space:]]+\.pages\.dev' "${log_path}" | tail -1 || true)"
    if [[ -z "${preview_url}" ]]; then
      preview_url="$(sed -n 's/.*Take a peek over at \(https\:\/\/[^[:space:]]*\).*/\1/p' "${log_path}" | tail -1 || true)"
    fi
  fi

  echo ""
  echo "══════════════════════════════════════════════════════════════"
  echo "  Frontend deploy succeeded"
  echo "══════════════════════════════════════════════════════════════"
  echo "  Release version    ${version}"
  echo "  Cloudflare project ${PROJECT_NAME}"
  echo "  Bundle             ${dist_files} files (~${dist_mb} MB)"
  if [[ -n "${preview_url}" ]]; then
    echo "  Preview URL        ${preview_url}"
  fi
  if [[ -n "${live_url}" ]]; then
    echo "  Production URL     ${live_url}"
  fi
  if [[ -n "${VITE_SUPABASE_URL:-}" ]]; then
    echo "  Supabase (app)     ${VITE_SUPABASE_URL}"
  fi
  echo ""
  echo "  web/.env is on PRODUCTION. For local Docker again:"
  echo "    pnpm run env:local"
  echo "══════════════════════════════════════════════════════════════"
  echo ""
}

deploy_progress_init 6 "Frontend Production Deploy"

deploy_step "Switch environment to prod" bash "${ROOT_DIR}/scripts/env-switch.sh" prod
TEMP_LOGS+=("${DEPLOY_LAST_LOG}")

if [[ -f web/.env ]]; then
  # shellcheck disable=SC1091
  set -a
  . web/.env
  set +a
fi

PROJECT_NAME="${1:-${CF_PAGES_PROJECT_NAME:-}}"
if [[ -z "${PROJECT_NAME}" ]]; then
  deploy_log "Error: set CF_PAGES_PROJECT_NAME in web/.env.profile.prod (or web/.env) or pass project name as an argument."
  exit 1
fi

RETRY_ATTEMPTS="${CF_PAGES_DEPLOY_RETRIES:-5}"
RETRY_DELAY_BASE_SECONDS="${CF_PAGES_DEPLOY_RETRY_BASE_DELAY_SECONDS:-12}"
WRANGLER_VERSION="${CF_WRANGLER_VERSION:-}"
PAGES_SKIP_CACHING="${CF_PAGES_SKIP_CACHING:-false}"
CLEAN_DIST="${CF_PAGES_CLEAN_DIST:-false}"

rm -rf web/.quasar web/dist

deploy_step "Sync dependencies (pnpm install)" install_deps
TEMP_LOGS+=("${DEPLOY_LAST_LOG}")

deploy_step "Prepare Quasar (.quasar)" pnpm --filter web exec quasar prepare
TEMP_LOGS+=("${DEPLOY_LAST_LOG}")

DEPLOY_VERSION="$(bash "${ROOT_DIR}/scripts/bump-app-release-version.sh")"
export VITE_APP_VERSION="${DEPLOY_VERSION}"

deploy_step "Build production bundle (v${DEPLOY_VERSION})" pnpm --filter web build
TEMP_LOGS+=("${DEPLOY_LAST_LOG}")

if [[ "${CLEAN_DIST}" == "true" ]]; then
  rm -rf web/dist/spa/uk
  rm -f web/dist/spa/*.bak*
  find web/dist/spa -name ".DS_Store" -type f -delete 2>/dev/null || true
fi

if [[ -d web/functions ]]; then
  rm -rf web/dist/spa/functions
  cp -R web/functions web/dist/spa/functions
fi

DIST_FILES="$(find web/dist/spa -type f 2>/dev/null | wc -l | tr -d ' ')"
DIST_MB="$(du -sm web/dist/spa 2>/dev/null | cut -f1)"

deploy_step "Verify Cloudflare auth" check_cloudflare_auth
TEMP_LOGS+=("${DEPLOY_LAST_LOG}")

if [[ -z "${CLOUDFLARE_API_TOKEN:-}" && -z "${CF_API_TOKEN:-}" ]] && ! [[ -t 1 ]]; then
  deploy_log "Error: this shell has no TTY. Wrangler needs CLOUDFLARE_API_TOKEN or CF_API_TOKEN for Pages deploy."
  deploy_log "  Put the token in web/.env.profile.prod, or export it in your shell."
  exit 1
fi

if [[ -n "${CLOUDFLARE_ACCOUNT_ID:-}" ]]; then
  export CLOUDFLARE_ACCOUNT_ID
fi

WRANGLER_DEPLOY_SKIP_CACHING=()
if [[ "${PAGES_SKIP_CACHING}" == "true" ]]; then
  WRANGLER_DEPLOY_SKIP_CACHING=(--skip-caching)
fi

pages_deploy_cmd() {
  if ((${#WRANGLER_DEPLOY_SKIP_CACHING[@]} > 0)); then
    wrangler_cmd pages deploy web/dist/spa --project-name "${PROJECT_NAME}" --branch "${PAGES_DEPLOY_BRANCH}" --commit-dirty=true "${WRANGLER_DEPLOY_SKIP_CACHING[@]}" 2>&1 | tee "${WRANGLER_DEPLOY_LOG}"
  else
    wrangler_cmd pages deploy web/dist/spa --project-name "${PROJECT_NAME}" --branch "${PAGES_DEPLOY_BRANCH}" --commit-dirty=true 2>&1 | tee "${WRANGLER_DEPLOY_LOG}"
  fi
  return "${PIPESTATUS[0]}"
}

attempt=1
while [[ "${attempt}" -le "${RETRY_ATTEMPTS}" ]]; do
  if [[ "${attempt}" -gt 1 ]]; then
    DEPLOY_STEP_CURRENT=$((DEPLOY_STEP_CURRENT - 1))
  fi

  if deploy_step "Upload to Cloudflare Pages (${DIST_FILES} files, ~${DIST_MB} MB, attempt ${attempt}/${RETRY_ATTEMPTS})" pages_deploy_cmd; then
    TEMP_LOGS+=("${DEPLOY_LAST_LOG}")
    if ! bash "${ROOT_DIR}/scripts/record-app-release.sh" frontend "${DEPLOY_VERSION}" >/dev/null 2>&1; then
      deploy_log "Error: deploy succeeded but recording frontend release version failed (check SUPABASE_SECRET_KEY in web/.env.profile.prod)."
      exit 1
    fi
    print_frontend_deploy_success "${DEPLOY_VERSION}" "${WRANGLER_DEPLOY_LOG}" "${DIST_FILES}" "${DIST_MB}"
    exit 0
  fi
  TEMP_LOGS+=("${DEPLOY_LAST_LOG}")

  if [[ -f "${WRANGLER_DEPLOY_LOG}" ]] && grep -q 'non-interactive' "${WRANGLER_DEPLOY_LOG}" 2>/dev/null && grep -q 'CLOUDFLARE_API_TOKEN' "${WRANGLER_DEPLOY_LOG}" 2>/dev/null; then
    deploy_log "Pages deploy cannot succeed without CLOUDFLARE_API_TOKEN in this environment — not retrying."
    exit 1
  fi

  if [[ -f "${WRANGLER_DEPLOY_LOG}" ]] && grep -q 'retrieve account IDs' "${WRANGLER_DEPLOY_LOG}" 2>/dev/null; then
    deploy_log "Wrangler could not resolve account — set CLOUDFLARE_ACCOUNT_ID in web/.env.profile.prod or add Account -> Read to the API token. Not retrying."
    exit 1
  fi

  if [[ "${attempt}" -ge "${RETRY_ATTEMPTS}" ]]; then
    break
  fi

  delay_seconds=$((attempt * RETRY_DELAY_BASE_SECONDS))
  deploy_log "  ↻ Retrying upload in ${delay_seconds}s..."
  sleep "${delay_seconds}"
  attempt=$((attempt + 1))
done

deploy_log "Deploy failed after ${RETRY_ATTEMPTS} attempts."
exit 1
