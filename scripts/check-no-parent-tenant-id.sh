#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if command -v rg >/dev/null 2>&1; then
  SEARCH_TOOL="rg"
elif command -v grep >/dev/null 2>&1; then
  SEARCH_TOOL="grep"
else
  echo "check-no-parent-tenant-id: neither rg nor grep is installed" >&2
  exit 2
fi

fail=0

search_raw() {
  local pattern="$1"
  shift
  if [[ "$SEARCH_TOOL" == "rg" ]]; then
    local rc=0
    rg -n "$pattern" "$@" || rc=$?
    if [[ "$rc" -gt 1 ]]; then
      echo "check-no-parent-tenant-id: rg failed with exit code $rc" >&2
      exit "$rc"
    fi
  else
    # Translate simple --glob '!name' args for grep fallback
    local paths=()
    local excludes=(--exclude-dir=.temp --exclude-dir=dist --exclude-dir=node_modules --exclude-dir=.dumps)
    while [[ $# -gt 0 ]]; do
      if [[ "$1" == "--glob" && $# -ge 2 ]]; then
        local g="$2"
        if [[ "$g" == '!'* ]]; then
          excludes+=("--exclude=${g#!}")
        fi
        shift 2
      else
        paths+=("$1")
        shift
      fi
    done
    local rc=0
    grep -rnE "${excludes[@]}" -- "$pattern" "${paths[@]}" || rc=$?
    if [[ "$rc" -gt 1 ]]; then
      echo "check-no-parent-tenant-id: grep failed with exit code $rc" >&2
      exit "$rc"
    fi
  fi
}

filter_allowed() {
  grep -vE 'resolve_parent_tenant_id|user_can_manage_parent_tenant|v_parent_tenant_id|AS parent_tenant_id|--.*parent_tenant_id' || true
}

filter_allowed_dot() {
  grep -vE 'resolve_parent_tenant_id' || true
}

rg_column_ref() {
  search_raw "$@" | filter_allowed
}

rg_dot_column_ref() {
  search_raw '\.[[:alnum:]_]*parent_tenant_id\b' "$@" | filter_allowed_dot
}

check_paths() {
  local label="$1"
  shift
  local hits
  hits="$(rg_column_ref '\bparent_tenant_id\b' "$@")"
  if [[ -n "$hits" ]]; then
    echo "$hits" >&2
    echo "check-no-parent-tenant-id: found parent_tenant_id in $label" >&2
    fail=1
  fi
}

check_paths "supabase/schemas" supabase/schemas
check_paths "supabase/tests" supabase/tests --glob '!no_parent_tenant_id.sql'
check_paths "web/src" web/src --glob '!database.types.ts'

while IFS= read -r -d '' f; do
  base="$(basename "$f")"
  if [[ "$base" < "20261119233100" ]]; then
    continue
  fi
  if [[ "$base" == 20261119233* ]]; then
    continue
  fi
  hits="$(rg_column_ref '\bparent_tenant_id\b' "$f")"
  if [[ -n "$hits" ]]; then
    echo "$hits" >&2
    echo "check-no-parent-tenant-id: found in migration $f" >&2
    fail=1
  fi
  dot_hits="$(rg_dot_column_ref "$f")"
  if [[ -n "$dot_hits" ]]; then
    echo "$dot_hits" >&2
    echo "check-no-parent-tenant-id: found .parent_tenant_id column access in migration $f" >&2
    fail=1
  fi
done < <(find supabase/migrations -maxdepth 1 -name '*.sql' -print0 2>/dev/null)

if [[ "$fail" -ne 0 ]]; then
  exit 1
fi
echo "check-no-parent-tenant-id: ok ($SEARCH_TOOL)"
