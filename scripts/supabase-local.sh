#!/usr/bin/env bash
# Local Supabase (Docker) helpers. Never runs db push --linked.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

DUMP_DIR="${ROOT_DIR}/supabase/.dumps"
ROLES_FILE="${DUMP_DIR}/roles.sql"
SCHEMA_FILE="${DUMP_DIR}/schema.sql"
DATA_FILE="${DUMP_DIR}/data.sql"
DATA_PUBLIC_FILE="${DUMP_DIR}/data_public.sql"
DATA_MONEY_KERNEL_FILE="${DUMP_DIR}/data_money_kernel.sql"
DATA_AUTH_FILE="${DUMP_DIR}/data_auth.sql"
DATA_COMPAT_FILE="${DUMP_DIR}/data.compat.sql"
COLUMNS_MAP_FILE="${DUMP_DIR}/local_columns.map"
PULL_LOG="${DUMP_DIR}/pull.log"
CHECKS_DROP_FILE="${DUMP_DIR}/unvalidated_checks_drop.sql"
CHECKS_ADD_FILE="${DUMP_DIR}/unvalidated_checks_add.sql"
PULL_STEP=0
PULL_TOTAL=10
CURRENT_STEP_LABEL=""

supabase_cli() {
  if [[ -x "${ROOT_DIR}/node_modules/.bin/supabase" ]]; then
    "${ROOT_DIR}/node_modules/.bin/supabase" "$@"
  else
    pnpm exec supabase "$@"
  fi
}

require_dump_dir() {
  mkdir -p "$DUMP_DIR"
  # Resolve and enforce writes stay under supabase/.dumps
  local resolved
  resolved="$(cd "$DUMP_DIR" && pwd -P)"
  case "$resolved" in
    "${ROOT_DIR}/supabase/.dumps"|"${ROOT_DIR}/supabase/.dumps"/*) ;;
    *)
      echo "Error: dump path escaped supabase/.dumps: $resolved" >&2
      exit 1
      ;;
  esac
}

require_local_running() {
  if ! supabase_cli status >/dev/null 2>&1; then
    echo "Error: local Supabase is not running. Start with: pnpm run backend:start" >&2
    exit 1
  fi
}

require_linked() {
  # shellcheck source=scripts/load-supabase-deploy-env.sh
  source "${ROOT_DIR}/scripts/load-supabase-deploy-env.sh"

  if [[ -f "${ROOT_DIR}/supabase/.temp/project-ref" ]]; then
    return 0
  fi
  echo "Error: no linked project (missing supabase/.temp/project-ref)." >&2
  echo "Set SUPABASE_ACCESS_TOKEN + SUPABASE_PROJECT_REF in web/.env.profile.prod, then pnpm run backend:link" >&2
  exit 1
}

load_root_env() {
  if [[ -f "${ROOT_DIR}/.env" ]]; then
    # shellcheck disable=SC1091
    set -a
    # shellcheck source=/dev/null
    . "${ROOT_DIR}/.env"
    set +a
  fi
}

# Read a KEY=value from a dotenv file (first match). Strips simple quotes.
dotenv_get() {
  local file="$1"
  local key="$2"
  local line val
  [[ -f "$file" ]] || return 1
  line="$(grep -E "^[[:space:]]*${key}=" "$file" | head -1 || true)"
  [[ -n "$line" ]] || return 1
  val="${line#*=}"
  val="${val%$'\r'}"
  if [[ "$val" == \"*\" ]]; then
    val="${val:1:${#val}-2}"
  elif [[ "$val" == \'*\' ]]; then
    val="${val:1:${#val}-2}"
  fi
  [[ -n "$val" ]] || return 1
  printf '%s' "$val"
}

# Local GoTrue needs the same Google OAuth client as prod.
# Fill missing GOOGLE_* from: root .env → profile prod → legacy .env.prod → web/.env
load_google_oauth_env() {
  load_root_env

  local file id secret
  for file in \
    "${ROOT_DIR}/.env" \
    "${ROOT_DIR}/web/.env.profile.prod" \
    "${ROOT_DIR}/web/.env.prod" \
    "${ROOT_DIR}/web/.env"
  do
    if [[ -z "${GOOGLE_CLIENT_ID:-}" ]]; then
      if id="$(dotenv_get "$file" GOOGLE_CLIENT_ID 2>/dev/null)"; then
        case "$id" in
          ''|your_google*|change_me*) ;;
          *) export GOOGLE_CLIENT_ID="$id" ;;
        esac
      fi
    fi
    if [[ -z "${GOOGLE_CLIENT_SECRET:-}" ]]; then
      if secret="$(dotenv_get "$file" GOOGLE_CLIENT_SECRET 2>/dev/null)"; then
        case "$secret" in
          ''|your_google*|change_me*) ;;
          *) export GOOGLE_CLIENT_SECRET="$secret" ;;
        esac
      fi
    fi
  done

  if [[ -z "${GOOGLE_CLIENT_ID:-}" || -z "${GOOGLE_CLIENT_SECRET:-}" ]]; then
    echo "Warning: GOOGLE_CLIENT_ID / GOOGLE_CLIENT_SECRET not found."
    echo "         Add the same values as Supabase Dashboard → Authentication → Google"
    echo "         into web/.env.profile.prod (preferred) or web/.env, then re-run start."
    echo "         Also add redirect URI: http://127.0.0.1:54321/auth/v1/callback"
  else
    echo "Google OAuth client loaded for local Auth (from env profiles)."
  fi
}

local_stack_healthy() {
  supabase_cli status >/dev/null 2>&1
}

cmd_start() {
  load_google_oauth_env

  if local_stack_healthy; then
    echo "Local Supabase is already running."
    supabase_cli status
    echo
    echo "Next: pnpm run backend:env:print  # seed web/.env.profile.local if needed"
    echo "Then: pnpm run env:local && pnpm run dev"
    return 0
  fi

  set +e
  supabase_cli start
  local start_rc=$?
  set -e

  if [[ "$start_rc" -eq 0 ]] || local_stack_healthy; then
    echo
    echo "Local stack is up. Next: pnpm run backend:env:print → web/.env.profile.local; pnpm run env:local"
    return 0
  fi

  # Race: CLI reports "already running" / DB still booting.
  echo "Start reported an error; waiting for DB to become healthy…"
  local i
  for i in 1 2 3 4 5 6 7 8 9 10; do
    sleep 3
    if local_stack_healthy; then
      echo "Stack is healthy now."
      supabase_cli status
      echo
      echo "Local stack is up. Next: pnpm run backend:env:print → web/.env.profile.local; pnpm run env:local"
      return 0
    fi
  done

  echo "Retrying with a soft restart (keeps local data volumes)…"
  supabase_cli stop || true
  supabase_cli start
  echo
  echo "Local stack is up. Next: pnpm run backend:env:print → web/.env.profile.local; pnpm run env:local"
}

cmd_stop() {
  supabase_cli stop
}

cmd_status() {
  supabase_cli status
}

cmd_reset() {
  load_root_env
  echo "Rebuilding local DB from migrations only (no prod data dump)."
  echo "Use this to iterate migration fixes quickly. When green: pnpm run backend:pull-prod-data"
  supabase_cli db reset --local
}

cmd_migrate() {
  require_local_running

  # shellcheck source=scripts/lib/deploy-ui.sh
  source "${ROOT_DIR}/scripts/lib/deploy-ui.sh"

  local temp_logs=()
  cleanup_migrate_logs() {
    for f in "${temp_logs[@]:-}"; do
      [[ -n "${f}" && -f "${f}" ]] && rm -f "${f}"
    done
  }
  trap cleanup_migrate_logs EXIT

  deploy_progress_init 5 "Backend Local"

  deploy_step "Run backend tests" node "${ROOT_DIR}/scripts/test-backend.mjs"
  temp_logs+=("${DEPLOY_LAST_LOG}")

  deploy_step "Apply local migrations" supabase_cli migration up --local --include-all
  local migrate_log="${DEPLOY_LAST_LOG}"
  temp_logs+=("${migrate_log}")

  local applied_migrations=""
  if [[ -n "${migrate_log}" && -f "${migrate_log}" ]]; then
    applied_migrations="$(grep -E 'Applying migration |Local database is up to date' "${migrate_log}" || true)"
  fi

  deploy_step "Reload PostgREST schema" cmd_reload_postgrest_schema
  temp_logs+=("${DEPLOY_LAST_LOG}")

  deploy_step "Configure notification dispatch" cmd_configure_notification_dispatch
  temp_logs+=("${DEPLOY_LAST_LOG}")

  deploy_step "Regenerate local TypeScript types" cmd_types_local
  temp_logs+=("${DEPLOY_LAST_LOG}")

  echo ""
  echo "══════════════════════════════════════════════════════════════"
  echo "  Local backend ready"
  echo "══════════════════════════════════════════════════════════════"
  echo "  Tests              all passed"
  if [[ -n "${applied_migrations}" ]]; then
    while IFS= read -r line; do
      echo "  Migration          ${line}"
    done <<< "${applied_migrations}"
  fi
  echo "  Types              web/src/types/database.types.ts"
  echo "══════════════════════════════════════════════════════════════"
  echo ""
}

cmd_reload_postgrest_schema() {
  # shellcheck disable=SC1090
  eval "$(supabase_cli status -o env)"
  local db_url="${DB_URL:-}"
  if [[ -z "$db_url" ]]; then
    echo "Warning: could not read DB_URL — skip PostgREST schema reload." >&2
    return 0
  fi
  run_local_psql "$db_url" --command "NOTIFY pgrst, 'reload schema';" >/dev/null 2>&1 || true
  echo "Notified PostgREST to reload schema."
}

cmd_configure_notification_dispatch() {
  require_local_running
  load_root_env

  # shellcheck disable=SC1090
  eval "$(supabase_cli status -o env)"
  local db_url="${DB_URL:-}"
  if [[ -z "$db_url" ]]; then
    echo "Warning: could not read DB_URL — skip notification dispatch configure." >&2
    return 0
  fi

  local service_key=""
  service_key="$(dotenv_get "${ROOT_DIR}/web/.env" SUPABASE_SECRET_KEY 2>/dev/null || true)"
  if [[ -z "$service_key" ]]; then
    service_key="${SERVICE_ROLE_KEY:-${SUPABASE_SERVICE_ROLE_KEY:-${SECRET_KEY:-}}}"
  fi

  if [[ -z "$service_key" ]]; then
    echo "Warning: SUPABASE_SECRET_KEY not found — cannot configure notification dispatch." >&2
    return 0
  fi

  local functions_url="${NOTIFICATION_DISPATCH_FUNCTIONS_URL:-http://kong:8000}"

  run_local_psql "$db_url" --command "SELECT public.set_notification_dispatch_settings('${functions_url}', '${service_key}');"

  echo "Configured Postgres notification dispatch (functions_url=${functions_url})."
  local sa_path=""
  local file
  for file in "${ROOT_DIR}/web/.env" "${ROOT_DIR}/.env"; do
    if sa_path="$(dotenv_get "$file" FIREBASE_SERVICE_ACCOUNT_PATH 2>/dev/null)"; then
      break
    fi
  done

  if [[ -n "$sa_path" && "$sa_path" != /* ]]; then
    sa_path="${ROOT_DIR}/${sa_path}"
  fi

  if [[ -z "$sa_path" || ! -f "$sa_path" ]]; then
    echo "Warning: FIREBASE_SERVICE_ACCOUNT_PATH not set or file missing."
    echo "         Push dispatch returns 503 until Firebase service account JSON is configured."
    echo "         Add to web/.env: FIREBASE_SERVICE_ACCOUNT_PATH=credentials/your-firebase-adminsdk.json"
    return 0
  fi

  local env_file="${ROOT_DIR}/supabase/.env"
  local functions_env_file="${ROOT_DIR}/supabase/functions/.env"
  SA_PATH="$sa_path" ENV_FILE="$env_file" FUNCTIONS_ENV_FILE="$functions_env_file" python3 <<'PY'
import json
import os
import re
from pathlib import Path

sa_path = Path(os.environ["SA_PATH"])
# Dotenv-safe: wrap minified JSON as a JSON string so spaces in the value do not break parsing.
sa_json = json.dumps(json.loads(sa_path.read_text()), separators=(",", ":"))
line = "FIREBASE_SERVICE_ACCOUNT=" + json.dumps(sa_json)

def upsert_env_key(env_file: Path) -> None:
    content = env_file.read_text() if env_file.exists() else ""
    kept: list[str] = []
    lines = content.splitlines()
    index = 0
    while index < len(lines):
        current = lines[index]
        if current.startswith("FIREBASE_SERVICE_ACCOUNT="):
            index += 1
            while index < len(lines) and not re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", lines[index]):
                index += 1
            continue
        kept.append(current)
        index += 1
    if kept and kept[-1] != "":
        kept.append("")
    kept.append(line)
    env_file.parent.mkdir(parents=True, exist_ok=True)
    env_file.write_text("\n".join(kept) + "\n")

for target in (Path(os.environ["ENV_FILE"]), Path(os.environ["FUNCTIONS_ENV_FILE"])):
    upsert_env_key(target)
PY

  echo "Wrote FIREBASE_SERVICE_ACCOUNT to supabase/.env and supabase/functions/.env"
  if supabase_cli secrets set --env-file "$env_file" >/dev/null 2>&1; then
    echo "Synced Edge Function secrets to linked remote project (if linked)."
  fi
  echo "Restart local Supabase so Edge Functions reload secrets: pnpm run backend:stop && pnpm run backend:start"
}

cmd_env_print() {
  require_local_running
  # shellcheck disable=SC1090
  eval "$(supabase_cli status -o env)"

  local api_url="${API_URL:-${SUPABASE_URL:-}}"
  local anon="${ANON_KEY:-${SUPABASE_ANON_KEY:-${PUBLISHABLE_KEY:-}}}"
  local service="${SERVICE_ROLE_KEY:-${SUPABASE_SERVICE_ROLE_KEY:-${SECRET_KEY:-}}}"

  if [[ -z "$api_url" || -z "$anon" ]]; then
    echo "Could not parse status env. Raw output:" >&2
    supabase_cli status -o env >&2
    exit 1
  fi

  cat <<EOF
# Paste into web/.env for local Docker development
VITE_SUPABASE_URL=${api_url}
VITE_SUPABASE_ANON_KEY=${anon}
VITE_LOCAL_APP_URL=http://127.0.0.1:9000

# Python / scripts (local service role — never ship to the browser)
SUPABASE_SECRET_KEY=${service}
EOF
}

cmd_types_local() {
  require_local_running
  mkdir -p web/src/types
  supabase_cli gen types typescript --local --schema public > web/src/types/database.types.ts
  echo "Wrote web/src/types/database.types.ts from local DB."
}

SCHEMA_FILE_PUBLIC="${ROOT_DIR}/supabase/schemas/public.sql"

cmd_schema_dump() {
  require_local_running
  mkdir -p "${ROOT_DIR}/supabase/schemas"
  echo "Dumping local public schema → supabase/schemas/public.sql"
  supabase_cli db dump --local --schema public -f "$SCHEMA_FILE_PUBLIC"
  echo "Wrote ${SCHEMA_FILE_PUBLIC}"
}

cmd_schema_sync() {
  require_local_running
  local name="${1:-schema_change}"
  echo "Declarative sync (--no-apply). Review migration SQL before backend:local or deploy."
  supabase_cli db schema declarative sync -f "$name" --no-apply
}

confirm_pull() {
  local force="${1:-}"
  if [[ "$force" == "--force" ]]; then
    return 0
  fi
  cat <<'EOF'
WARNING: backend:pull-prod-data will:
  • Dump the LINKED remote (production) database into supabase/.dumps/ (gitignored)
  • Reset local Docker DB from migrations, then restore DATA into local only
  • OVERWRITE all local database contents
  • NOT copy Storage file blobs (Cloudinary URLs still work against the cloud)
  • NEVER push or write schema changes to production

Type "yes" to continue:
EOF
  local answer
  read -r answer
  if [[ "$answer" != "yes" ]]; then
    echo "Aborted."
    exit 1
  fi
}

# Prefer host psql; fall back to psql inside the local Supabase DB container.
run_local_psql() {
  local db_url="${1:-}"
  shift

  if command -v psql >/dev/null 2>&1; then
    psql --dbname "$db_url" "$@"
    return
  fi

  if ! command -v docker >/dev/null 2>&1; then
    echo "Error: psql not found and docker is unavailable." >&2
    echo "Install Postgres client: brew install libpq && brew link --force libpq" >&2
    exit 1
  fi

  local container
  container="$(docker ps --format '{{.Names}}' | grep -E '^supabase_db_' | head -1 || true)"
  if [[ -z "$container" ]]; then
    echo "Error: psql not found and no running supabase_db_* container." >&2
    echo "Install Postgres client: brew install libpq && brew link --force libpq" >&2
    exit 1
  fi

  echo "Using psql inside Docker container: ${container}" >&2
  # Map host-style flags to in-container defaults (user/db from local supabase).
  docker exec -i "$container" psql -U postgres -d postgres "$@"
}

# One line on the terminal with live spinner + elapsed timer during long steps.
render_progress_line() {
  local label="$1"
  local suffix="${2:-}"
  local width=24
  local filled=$((PULL_STEP * width / PULL_TOTAL))
  if (( filled > width )); then filled=$width; fi
  local empty=$((width - filled))
  local bar pad
  bar="$(printf '%*s' "$filled" '' | tr ' ' '#')"
  pad="$(printf '%*s' "$empty" '' | tr ' ' '.')"
  if [[ -t 2 ]]; then
    printf '\r[%s%s] %d/%d %s%s\033[K' "$bar" "$pad" "$PULL_STEP" "$PULL_TOTAL" "$label" "$suffix" >&2
  else
    printf '[%d/%d] %s%s\n' "$PULL_STEP" "$PULL_TOTAL" "$label" "$suffix" >&2
  fi
}

progress() {
  local label="$1"
  PULL_STEP=$((PULL_STEP + 1))
  CURRENT_STEP_LABEL="$label"
  render_progress_line "$label" " ..."
}

progress_done() {
  local label="${1:-$CURRENT_STEP_LABEL}"
  local elapsed="${2:-}"
  local suffix="  ✓"
  if [[ -n "$elapsed" ]]; then
    suffix="  ✓ (${elapsed}s)"
  fi
  render_progress_line "$label" "$suffix"
  if [[ -t 2 ]]; then
    printf '\n' >&2
  fi
}

pull_fail() {
  local label="$1"
  if [[ -t 2 ]]; then
    render_progress_line "$label" "  ✗"
    printf '\n' >&2
  fi
  echo "Failed: ${label}" >&2
  echo "Last lines of ${PULL_LOG}:" >&2
  tail -n 40 "$PULL_LOG" >&2 || true
  exit 1
}

run_logged() {
  local label="$1"
  shift
  local start_ts now_ts elapsed idx
  local -a spin=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
  start_ts="$(date +%s)"

  "$@" >>"$PULL_LOG" 2>&1 &
  local pid=$!
  idx=0

  if [[ -t 2 ]]; then
    while kill -0 "$pid" 2>/dev/null; do
      now_ts="$(date +%s)"
      elapsed=$((now_ts - start_ts))
      render_progress_line "${CURRENT_STEP_LABEL:-$label}" "  ${spin[$idx]} ${elapsed}s"
      idx=$(( (idx + 1) % ${#spin[@]} ))
      sleep 0.15
    done
  fi

  local rc=0
  wait "$pid" || rc=$?
  now_ts="$(date +%s)"
  elapsed=$((now_ts - start_ts))

  if (( rc != 0 )); then
    pull_fail "$label"
  fi
  progress_done "${CURRENT_STEP_LABEL:-$label}" "$elapsed"
}

restore_sql_file_docker() {
  local db_url="$1"
  local file="$2"
  run_local_psql "$db_url" \
    --quiet \
    --single-transaction \
    --variable ON_ERROR_STOP=1 \
    --command 'SET session_replication_role = replica' \
    -f - <"$file"
}

restore_sql_file() {
  local db_url="$1"
  local file="$2"
  if [[ ! -f "$file" ]]; then
    echo "Warning: missing $file — skip" >>"$PULL_LOG"
    progress_done "${CURRENT_STEP_LABEL:-restore $(basename "$file")}"
    return 0
  fi
  echo "restoring $(basename "$file")" >>"$PULL_LOG"
  if command -v psql >/dev/null 2>&1; then
    run_logged "restore $(basename "$file")" \
      run_local_psql "$db_url" \
      --quiet \
      --single-transaction \
      --variable ON_ERROR_STOP=1 \
      --command 'SET session_replication_role = replica' \
      --file "$file"
  else
    run_logged "restore $(basename "$file")" \
      restore_sql_file_docker "$db_url" "$file"
  fi
}

# Prod keeps legacy rows behind NOT VALID checks. COPY still enforces them.
# Drop those checks for the load, then add them back NOT VALID.
snapshot_unvalidated_checks() {
  local db_url="$1"
  local sql
  sql=$(cat <<'SQL'
COPY (
  SELECT format(
    'ALTER TABLE %s DROP CONSTRAINT IF EXISTS %I;',
    conrelid::regclass,
    conname
  )
  FROM pg_constraint
  WHERE contype = 'c'
    AND NOT convalidated
    AND connamespace IN ('public'::regnamespace, 'money_kernel'::regnamespace)
  ORDER BY conrelid::regclass::text, conname
) TO STDOUT;
SQL
)
  if command -v psql >/dev/null 2>&1; then
    run_local_psql "$db_url" --quiet --tuples-only --no-align --command "$sql" >"$CHECKS_DROP_FILE"
  else
    printf '%s\n' "$sql" | run_local_psql "$db_url" --quiet --tuples-only --no-align -f - >"$CHECKS_DROP_FILE"
  fi
  sql=$(cat <<'SQL'
COPY (
  SELECT format(
    'ALTER TABLE %s ADD CONSTRAINT %I %s NOT VALID;',
    conrelid::regclass,
    conname,
    pg_get_constraintdef(oid)
  )
  FROM pg_constraint
  WHERE contype = 'c'
    AND NOT convalidated
    AND connamespace IN ('public'::regnamespace, 'money_kernel'::regnamespace)
  ORDER BY conrelid::regclass::text, conname
) TO STDOUT;
SQL
)
  if command -v psql >/dev/null 2>&1; then
    run_local_psql "$db_url" --quiet --tuples-only --no-align --command "$sql" >"$CHECKS_ADD_FILE"
  else
    printf '%s\n' "$sql" | run_local_psql "$db_url" --quiet --tuples-only --no-align -f - >"$CHECKS_ADD_FILE"
  fi
}

apply_sql_quiet() {
  local db_url="$1"
  local file="$2"
  local label="$3"
  if [[ ! -s "$file" ]]; then
    return 0
  fi
  if command -v psql >/dev/null 2>&1; then
    run_logged "$label" \
      run_local_psql "$db_url" --quiet --single-transaction --variable ON_ERROR_STOP=1 --file "$file"
  else
    if ! run_local_psql "$db_url" --quiet --single-transaction --variable ON_ERROR_STOP=1 -f - <"$file" >>"$PULL_LOG" 2>&1; then
      pull_fail "$label"
    fi
  fi
}

export_local_columns_map() {
  local db_url="$1"
  local out_file="$2"
  echo "export local column map" >>"$PULL_LOG"
  local sql
  sql=$(cat <<'SQL'
COPY (
  SELECT
    table_schema || '.' || table_name,
    string_agg(column_name, ',' ORDER BY ordinal_position)
  FROM information_schema.columns
  WHERE table_schema IN ('public', 'auth', 'money_kernel')
  GROUP BY table_schema, table_name
  ORDER BY 1
) TO STDOUT
SQL
)
  if command -v psql >/dev/null 2>&1; then
    run_local_psql "$db_url" --quiet --command "$sql" >"$out_file"
  else
    printf '%s\n' "$sql" | run_local_psql "$db_url" --quiet -f - >"$out_file"
  fi
}

rewrite_dump_for_local() {
  local infile="$1"
  local outfile="$2"
  echo "rewrite $(basename "$infile")" >>"$PULL_LOG"
  python3 "${ROOT_DIR}/scripts/compat_rewrite_pg_dump.py" \
    "$COLUMNS_MAP_FILE" "$infile" "$outfile" >>"$PULL_LOG" 2>&1
}

# Clear migration-seeded rows so prod COPY does not hit unique conflicts.
truncate_local_data() {
  local db_url="$1"
  echo "truncate local tables" >>"$PULL_LOG"
  local sql
  sql=$(cat <<'SQL'
SET session_replication_role = replica;

DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT format('%I.%I', schemaname, tablename) AS fq
    FROM pg_tables
    WHERE schemaname IN ('public', 'money_kernel')
  LOOP
    EXECUTE 'TRUNCATE TABLE ' || r.fq || ' CASCADE';
  END LOOP;
END $$;

-- Auth rows that dump will replace (keep GoTrue config / migrations).
DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'audit_log_entries',
    'refresh_tokens',
    'sessions',
    'mfa_amr_claims',
    'mfa_challenges',
    'mfa_factors',
    'identities',
    'users',
    'flow_state',
    'one_time_tokens',
    'oauth_authorizations',
    'oauth_client_states',
    'oauth_consents',
    'oauth_clients',
    'saml_providers',
    'saml_relay_states',
    'sso_domains',
    'sso_providers',
    'webauthn_challenges',
    'webauthn_credentials'
  ]
  LOOP
    IF EXISTS (
      SELECT 1 FROM pg_tables WHERE schemaname = 'auth' AND tablename = t
    ) THEN
      EXECUTE format('TRUNCATE TABLE auth.%I CASCADE', t);
    END IF;
  END LOOP;
END $$;
SQL
)
  if command -v psql >/dev/null 2>&1; then
    run_logged "truncate local tables" \
      run_local_psql "$db_url" --quiet --variable ON_ERROR_STOP=1 --command "$sql"
  else
    if ! printf '%s\n' "$sql" | run_local_psql "$db_url" --quiet --variable ON_ERROR_STOP=1 -f - >>"$PULL_LOG" 2>&1; then
      pull_fail "truncate local tables"
    fi
  fi
}

# Strip pg dump artefacts / Auth tables that drift between hosted and local GoTrue.
sanitize_dump_file() {
  local file="$1"
  [[ -f "$file" ]] || return 0
  # Remove \restrict / \unrestrict lines from pg_dump 17 that can confuse restore tooling.
  if grep -qE '^\\restrict |^\\unrestrict ' "$file" 2>/dev/null; then
    sed -i.bak -E '/^\\restrict /d; /^\\unrestrict /d' "$file"
    rm -f "${file}.bak"
  fi
  # Drop COPY blocks for tables whose columns differ on local GoTrue (line-based; no catastrophic regex).
  if grep -qE 'COPY "?auth"?\."?custom_oauth_providers"?' "$file" 2>/dev/null; then
    python3 - "$file" <<'PY'
import sys
path = sys.argv[1]
out = []
skip = False
stripped = False
with open(path, "r", encoding="utf-8", errors="replace") as f:
    for line in f:
        if not skip and "custom_oauth_providers" in line and line.startswith("-- Data for Name:"):
            skip = True
            continue
        if not skip and line.startswith("COPY ") and "custom_oauth_providers" in line:
            skip = True
            continue
        if skip:
            if line == "\\.\n" or line == "\\.\r\n":
                skip = False
                stripped = True
                out.append("-- skipped auth.custom_oauth_providers (local GoTrue schema drift)\n")
            continue
        out.append(line)
if stripped:
    with open(path, "w", encoding="utf-8") as f:
        f.writelines(out)
    print(f"stripped auth.custom_oauth_providers from {path}")
else:
    print(f"warning: custom_oauth_providers present but strip failed: {path}", file=sys.stderr)
PY
  fi
}

cmd_pull_prod_data() {
  local force=""
  local reuse=false
  local arg
  for arg in "$@"; do
    case "$arg" in
      --) ;;
      --force) force="--force" ;;
      --reuse-dumps) reuse=true; force="--force" ;;
    esac
  done

  load_google_oauth_env
  require_local_running
  if [[ "$reuse" != true ]]; then
    require_linked
  fi
  require_dump_dir
  confirm_pull "$force"

  : >"$PULL_LOG"
  if [[ "$reuse" == true ]] && [[ -f "$DATA_PUBLIC_FILE" || -f "$DATA_FILE" ]]; then
    PULL_TOTAL=7
    progress "reuse dumps"
    echo "reuse dumps in ${DUMP_DIR}" >>"$PULL_LOG"
    progress_done "reuse dumps"
  else
    PULL_TOTAL=10
    progress "dump roles"
    run_logged "dump roles" supabase_cli db dump --linked -f "$ROLES_FILE" --role-only
    progress "dump schema"
    run_logged "dump schema" supabase_cli db dump --linked -f "$SCHEMA_FILE"
    progress "dump public data"
    run_logged "dump public data" supabase_cli db dump --linked -f "$DATA_PUBLIC_FILE" \
      --data-only \
      --use-copy \
      --schema public
    progress "dump money_kernel data"
    run_logged "dump money_kernel data" supabase_cli db dump --linked -f "$DATA_MONEY_KERNEL_FILE" \
      --data-only \
      --use-copy \
      --schema money_kernel
    progress "dump auth data"
    run_logged "dump auth data" supabase_cli db dump --linked -f "$DATA_AUTH_FILE" \
      --data-only \
      --use-copy \
      --schema auth \
      -x "auth.custom_oauth_providers" \
      -x "auth.schema_migrations"

    # Soften known grant that breaks restores (keep dump for inspection).
    if grep -q 'GRANT "postgres" TO "cli_login_postgres"' "$ROLES_FILE" 2>/dev/null; then
      sed -i.bak 's/^GRANT "postgres" TO "cli_login_postgres"/-- GRANT "postgres" TO "cli_login_postgres"/' "$ROLES_FILE"
      rm -f "${ROLES_FILE}.bak"
    fi
  fi

  sanitize_dump_file "$DATA_PUBLIC_FILE"
  sanitize_dump_file "$DATA_MONEY_KERNEL_FILE"
  sanitize_dump_file "$DATA_AUTH_FILE"
  sanitize_dump_file "$DATA_FILE"

  progress "reset local"
  run_logged "reset local" supabase_cli db reset --local --yes

  # shellcheck disable=SC1090
  eval "$(supabase_cli status -o env 2>>"$PULL_LOG")"
  local db_url="${DB_URL:-}"
  if [[ -z "$db_url" ]]; then
    echo "Error: could not read DB_URL from supabase status -o env" >&2
    exit 1
  fi

  progress "prepare restore"
  truncate_local_data "$db_url"
  export_local_columns_map "$db_url" "$COLUMNS_MAP_FILE"
  snapshot_unvalidated_checks "$db_url"
  apply_sql_quiet "$db_url" "$CHECKS_DROP_FILE" "drop unvalidated checks"
  progress_done "prepare restore"

  if [[ -f "$DATA_PUBLIC_FILE" ]]; then
    rewrite_dump_for_local "$DATA_PUBLIC_FILE" "${DUMP_DIR}/data_public.compat.sql"
    if [[ -f "$DATA_MONEY_KERNEL_FILE" ]]; then
      rewrite_dump_for_local "$DATA_MONEY_KERNEL_FILE" "${DUMP_DIR}/data_money_kernel.compat.sql"
    fi
    rewrite_dump_for_local "$DATA_AUTH_FILE" "${DUMP_DIR}/data_auth.compat.sql"
    progress "restore public"
    restore_sql_file "$db_url" "${DUMP_DIR}/data_public.compat.sql"
    progress "restore money_kernel"
    restore_sql_file "$db_url" "${DUMP_DIR}/data_money_kernel.compat.sql"
    progress "restore auth"
    restore_sql_file "$db_url" "${DUMP_DIR}/data_auth.compat.sql"
  elif [[ -f "$DATA_FILE" ]]; then
    echo "legacy data.sql" >>"$PULL_LOG"
    rewrite_dump_for_local "$DATA_FILE" "$DATA_COMPAT_FILE"
    progress "restore data"
    restore_sql_file "$db_url" "$DATA_COMPAT_FILE"
  else
    printf '\n' >&2
    echo "Error: no data dump found in ${DUMP_DIR}" >&2
    exit 1
  fi

  apply_sql_quiet "$db_url" "$CHECKS_ADD_FILE" "restore unvalidated checks"
  printf '\n' >&2

  cat <<EOF

Done. Local DB now has production data rows (best-effort).
  Dumps: ${DUMP_DIR}
  • Auth: users/identities restored; custom_oauth_providers skipped (local GoTrue drift)
  • Do not commit supabase/.dumps/
  • Storage blobs were not cloned
  • Point web/.env at local keys (pnpm run backend:env:print) and restart Quasar
  • Production was not modified
EOF
}

usage() {
  cat <<'EOF'
Usage: scripts/supabase-local.sh <command> [--force]

Commands:
  start            Start local Supabase (Docker)
  stop             Stop local Supabase
  status           Show local status / URLs / keys
  reset            db reset — migrations only, empty business data
  migrate          Apply pending migrations to local (migration up --include-all) + regenerate types
  configure-dispatch
                   Set Postgres dispatch GUCs + sync FIREBASE_SERVICE_ACCOUNT from web/.env
  env:print        Print VITE_* / service key snippet for web/.env
  pull-prod-data [--force] [--reuse-dumps]
                   Dump linked prod → restore public+auth data into local.
                   Skips auth.custom_oauth_providers (GoTrue drift).
                   --reuse-dumps skips remote dump (uses supabase/.dumps/)
  types:local      Generate database.types.ts from local DB
  schema:dump      Dump local public schema → supabase/schemas/public.sql
  schema:sync      Generate migration from schemas vs baseline (--no-apply); optional name arg
  schema:diff      Alias for schema:sync (declarative; not db diff)
EOF
}

main() {
  local cmd="${1:-}"
  shift || true
  case "$cmd" in
    start) cmd_start "$@" ;;
    stop) cmd_stop "$@" ;;
    status) cmd_status "$@" ;;
    reset) cmd_reset "$@" ;;
    migrate|up) cmd_migrate "$@" ;;
    configure-dispatch) cmd_configure_notification_dispatch "$@" ;;
    env:print) cmd_env_print "$@" ;;
    pull-prod-data) cmd_pull_prod_data "$@" ;;
    types:local) cmd_types_local "$@" ;;
    schema:dump) cmd_schema_dump "$@" ;;
    schema:sync|schema:diff) cmd_schema_sync "$@" ;;
    -h|--help|help|"") usage ;;
    *)
      echo "Unknown command: $cmd" >&2
      usage >&2
      exit 1
      ;;
  esac
}

main "$@"
