#!/usr/bin/env bash
# Refresh local .aco/graph.db via riley_kg. Fail-open for git hooks and agents.
# Usage: scripts/aco_graph_sync.sh [--quiet] [--strict]
set -u

QUIET=0
STRICT=0
for arg in "$@"; do
  case "$arg" in
    --quiet) QUIET=1 ;;
    --strict) STRICT=1 ;;
    -h|--help)
      cat <<'EOF'
Usage: aco_graph_sync.sh [--quiet] [--strict]

Refresh .aco/graph.db with riley_kg (incremental when present).
Always exits 0 unless --strict is set and a step fails.
Never stages or commits anything.
EOF
      exit 0
      ;;
  esac
done

ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$ROOT" || {
  echo "aco_graph_sync: cannot cd to $ROOT" >&2
  [[ "$STRICT" -eq 1 ]] && exit 1
  exit 0
}

LOG_DIR="$ROOT/.aco"
LOG_FILE="$LOG_DIR/sync.log"
TS="$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date)"

log() {
  local msg="$1"
  mkdir -p "$LOG_DIR" 2>/dev/null || true
  echo "[$TS] $msg" >>"$LOG_FILE" 2>/dev/null || true
  if [[ "$QUIET" -eq 0 ]]; then
    echo "aco_graph_sync: $msg"
  fi
}

log_err() {
  local msg="$1"
  mkdir -p "$LOG_DIR" 2>/dev/null || true
  echo "[$TS] ERROR: $msg" >>"$LOG_FILE" 2>/dev/null || true
  echo "aco_graph_sync: $msg" >&2
}

finish() {
  local code="$1"
  if [[ "$STRICT" -eq 1 ]]; then
    exit "$code"
  fi
  exit 0
}

# --- resolve RILEY_KG_ROOT ---
resolve_riley_kg_root() {
  if [[ -n "${RILEY_KG_ROOT:-}" && -d "${RILEY_KG_ROOT}/riley_kg" ]]; then
    printf '%s\n' "$RILEY_KG_ROOT"
    return 0
  fi
  if [[ -f "$ROOT/.aco/env.sh" ]]; then
    # shellcheck disable=SC1091
    # shellcheck source=/dev/null
    source "$ROOT/.aco/env.sh" 2>/dev/null || true
    if [[ -n "${RILEY_KG_ROOT:-}" && -d "${RILEY_KG_ROOT}/riley_kg" ]]; then
      printf '%s\n' "$RILEY_KG_ROOT"
      return 0
    fi
  fi

  local cand
  local candidates=(
    /data/projects/.worktrees/aco-install-agents
    /data/projects/.worktrees/agents-aco-autosync
    /data/projects/agents-lesley
  )
  # Sibling ../agents when this repo is not the agents home.
  if [[ -d "$ROOT/../agents/riley_kg" ]]; then
    candidates+=("$(cd "$ROOT/../agents" && pwd)")
  fi
  # This checkout itself may own riley_kg.
  if [[ -d "$ROOT/riley_kg" ]]; then
    candidates+=("$ROOT")
  fi

  for cand in "${candidates[@]}"; do
    if [[ -d "$cand/riley_kg" ]]; then
      printf '%s\n' "$cand"
      return 0
    fi
  done
  return 1
}

KG_ROOT=""
if ! KG_ROOT="$(resolve_riley_kg_root)"; then
  log "riley_kg not found — skip sync"
  finish 0
fi

export RILEY_KG_ROOT="$KG_ROOT"
export PYTHONPATH="${RILEY_KG_ROOT}${PYTHONPATH:+:$PYTHONPATH}"

if ! python3 -c "import riley_kg" >/dev/null 2>&1; then
  log "riley_kg not importable (RILEY_KG_ROOT=$RILEY_KG_ROOT) — skip sync"
  finish 0
fi

mkdir -p "$LOG_DIR" 2>/dev/null || true

detect_repo_id() {
  local url name
  url="$(git -C "$ROOT" remote get-url origin 2>/dev/null || true)"
  if [[ -n "$url" ]]; then
    # git@host:owner/repo.git or https://host/owner/repo.git
    name="$(printf '%s' "$url" | sed -E 's#.*[:/]([^/]+/[^/]+)(\.git)?$#\1#' | sed 's#\.git$##')"
    if [[ "$name" == */* ]]; then
      printf '%s\n' "$name"
      return 0
    fi
  fi
  basename "$ROOT"
}

DB="$ROOT/.aco/graph.db"
RUN_RC=0

if [[ ! -f "$DB" ]]; then
  log "no graph.db — full sync once (timeout 180s)"
  if ! timeout 180 python3 -m riley_kg.cli sync --path "$ROOT" --db "$DB" >>"$LOG_FILE" 2>&1; then
    log_err "initial sync failed or timed out"
    RUN_RC=1
  else
    log "initial sync ok"
  fi
else
  if [[ "$QUIET" -eq 1 ]]; then
    if ! timeout 60 python3 -m riley_kg.cli sync --path "$ROOT" --db "$DB" --incremental >>"$LOG_FILE" 2>&1; then
      log_err "incremental sync failed or timed out"
      RUN_RC=1
    else
      log "incremental sync ok"
    fi
  else
    if ! timeout 60 python3 -m riley_kg.cli sync --path "$ROOT" --db "$DB" --incremental 2>&1 | tee -a "$LOG_FILE"; then
      log_err "incremental sync failed or timed out"
      RUN_RC=1
    else
      log "incremental sync ok"
    fi
  fi
fi

finish "$RUN_RC"
