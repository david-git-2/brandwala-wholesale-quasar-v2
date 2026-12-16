#!/usr/bin/env bash
# Shared progress bar & quiet-step runner for deploy-frontend.sh and deploy-backend.sh.
# Set DEPLOY_VERBOSE=true to stream full command output instead of capturing to step logs.

DEPLOY_STEP_CURRENT=0
DEPLOY_STEP_TOTAL=1
DEPLOY_LAST_LOG=""

deploy_log() {
  printf '%s\n' "$*" >&2
}

deploy_progress_bar() {
  local current="$1"
  local total="$2"
  local width=20
  local filled=$(( current * width / total ))
  local empty=$(( width - filled ))
  local pct=$(( current * 100 / total ))
  local bar=""
  local i
  for ((i = 0; i < filled; i++)); do bar+="█"; done
  for ((i = 0; i < empty; i++)); do bar+="░"; done
  printf '[%s] %d/%d (%3d%%)' "${bar}" "${current}" "${total}" "${pct}"
}

deploy_progress_init() {
  DEPLOY_STEP_TOTAL="$1"
  DEPLOY_STEP_CURRENT=0
  local title="$2"
  deploy_log ""
  deploy_log "${title}"
  deploy_log "──────────────────────────────────────────────────────────────"
}

# Run a command quietly while animating a progress bar + spinner on stderr.
# Sets DEPLOY_LAST_LOG to the temp log path (caller may inspect; cleaned up on next call or EXIT).
deploy_step() {
  local label="$1"
  shift

  DEPLOY_STEP_CURRENT=$((DEPLOY_STEP_CURRENT + 1))
  local bar
  bar="$(deploy_progress_bar "${DEPLOY_STEP_CURRENT}" "${DEPLOY_STEP_TOTAL}")"
  local start=$SECONDS

  if [[ "${DEPLOY_VERBOSE:-false}" == "true" ]]; then
    deploy_log "${bar} ${label}..."
    "$@"
    local code=$?
    deploy_log "✓ ${bar} ${label} ($((SECONDS - start))s)"
    return "${code}"
  fi

  local log_file
  log_file="$(mktemp)"
  DEPLOY_LAST_LOG="${log_file}"

  set +e
  ( "$@" >"${log_file}" 2>&1 ) &
  local cmd_pid=$!

  local frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
  local idx=0
  if [[ -t 2 ]]; then
    while kill -0 "${cmd_pid}" 2>/dev/null; do
      local elapsed=$((SECONDS - start))
      printf '\r\033[K%s %s %s (%ds)' "${frames[$idx]}" "${bar}" "${label}..." "${elapsed}" >&2
      idx=$(( (idx + 1) % ${#frames[@]} ))
      sleep 0.15
    done
  else
    printf '… %s %s...\n' "${bar}" "${label}" >&2
    while kill -0 "${cmd_pid}" 2>/dev/null; do
      sleep 1
    done
  fi

  wait "${cmd_pid}"
  local exit_code=$?
  set -e

  local elapsed=$((SECONDS - start))
  if [[ "${exit_code}" -eq 0 ]]; then
    if [[ -t 2 ]]; then
      printf '\r\033[K✓ %s %s (%ds)\n' "${bar}" "${label}" "${elapsed}" >&2
    else
      printf '✓ %s %s (%ds)\n' "${bar}" "${label}" "${elapsed}" >&2
    fi
    return 0
  fi

  if [[ -t 2 ]]; then
    printf '\r\033[K✗ %s %s FAILED (exit %d, %ds)\n' "${bar}" "${label}" "${exit_code}" "${elapsed}" >&2
  else
    printf '✗ %s %s FAILED (exit %d, %ds)\n' "${bar}" "${label}" "${exit_code}" "${elapsed}" >&2
  fi
  if [[ -s "${log_file}" ]]; then
    deploy_log "──── Last 60 lines of output ─────────────────────────────────"
    tail -n 60 "${log_file}" >&2
    deploy_log "──────────────────────────────────────────────────────────────"
  fi
  return "${exit_code}"
}
