# ACO kit — source from repo root: `source .aco/env.sh`
# Sets RILEY_KG_ROOT + PYTHONPATH so `python3 -m riley_kg.cli` works.
# Safe to source repeatedly; fail-open (never exits the parent shell).

_aco_env_resolve() {
  if [[ -n "${RILEY_KG_ROOT:-}" && -d "${RILEY_KG_ROOT}/riley_kg" ]]; then
    return 0
  fi

  local _root _cand
  _root="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

  local _candidates=(
    /data/projects/.worktrees/aco-install-agents
    /data/projects/.worktrees/agents-aco-autosync
    /data/projects/agents-lesley
  )
  if [[ -d "${_root}/../agents/riley_kg" ]]; then
    _candidates+=("$(cd "${_root}/../agents" && pwd)")
  fi
  if [[ -d "${_root}/riley_kg" ]]; then
    _candidates+=("${_root}")
  fi

  for _cand in "${_candidates[@]}"; do
    if [[ -d "${_cand}/riley_kg" ]]; then
      export RILEY_KG_ROOT="${_cand}"
      break
    fi
  done
}

_aco_env_resolve
unset -f _aco_env_resolve

if [[ -n "${RILEY_KG_ROOT:-}" ]]; then
  case ":${PYTHONPATH:-}:" in
    *":${RILEY_KG_ROOT}:"*) ;;
    *) export PYTHONPATH="${RILEY_KG_ROOT}${PYTHONPATH:+:$PYTHONPATH}" ;;
  esac
fi
