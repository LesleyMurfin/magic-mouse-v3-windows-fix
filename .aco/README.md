# `.aco/` — ACO Maintainer Kit index (zero-daemon)

This directory holds the **local structural graph** used by the ACO Maintainer Kit
(PRD-0106). Contributors do **not** run Elasticsearch, Jev, XERJ, or any other
daemon to triage PRs.

| File | Tracked? | Purpose |
|------|----------|---------|
| `README.md` | yes | This file |
| `ACO-TRIAGE-PROMPT.txt` | yes | Binding triage prompt + AICostOptimizer routing |
| `graph.db` | **no** | SQLite AST / symbol graph (`riley_kg`) |
| `graph.db-wal` / `graph.db-shm` | **no** | SQLite runtime sidecars during sync |
| `graph.json` | **no** | Optional export / debug dump |
| `manifest.json` | **no** (published via CI) | sha256, source SHA, sizes |

## Baseline contract

1. **Structural triage** (blast radius, callers, symbols) always reads
   `.aco/graph.db` via `riley_kg`. No network hop.
2. **Jev / XERJ** enrichment is **optional** and **fail-open**. When `JEV_URL`
   is set, route via AICostOptimizer (`python3 -m aicostoptimizer jev {choice,score,noul}`).
   Unset or unreachable URLs → local-only success. Optional force-offline:
   `JEV_DISABLED=1`.
3. **Do not commit** `graph.db` (≈200MB+) to `main`. GitHub’s blob limit is
   100MB; the CI workflow publishes Release assets instead.

## Obtain a graph without building

Preferred (after the fork workflow has run at least once):

1. Open the latest **GitHub Release** tagged `aco-index` (or `aco-index-<sha>`).
2. Download `graph.db` (and optionally `manifest.json`).
3. Place `graph.db` here: `.aco/graph.db`.
4. Verify checksum against `manifest.json` when present.

Alternate discovery: fetch the orphan branch that carries only the manifest:

```bash
git fetch origin aco-index
git show origin/aco-index:.aco/manifest.json
```

Then download the Release asset named in the manifest.

No publishing workflow is vendored here — `.github/workflows/` carries only `docs-check`,
`provenance`, `ps-lint` and `release`. Publish the index from the ACO kit by hand
(`workflow_dispatch`); never wire a push-to-main trigger, so a fork merge cannot
surprise-bill CI.

## Build locally (maintainers)

Requires `riley_kg` on `PYTHONPATH` (or installed):

```bash
# hardpath-ok — example lab path only; use your own checkout
export RILEY_KG_ROOT="${RILEY_KG_ROOT:-/path/to/LesleyMurfin/agents}"
export PYTHONPATH="${RILEY_KG_ROOT}${PYTHONPATH:+:$PYTHONPATH}"

python3 -m riley_kg.cli init --path . --repo owner/name --out-dir .aco
python3 -m riley_kg.cli sync --path . --db .aco/graph.db
```

Full-repo init/sync can take tens of minutes and produce ~200MB+ under `.aco/`.
Prefer the CI artifact for day-to-day contributor work.

## Smoke commands

```bash
# Offline graceful-degrade gate (M2)
JEV_DISABLED=1 python3 .ai/skills/aco-triage/scripts/verify_graceful_degrade.py
python3 .ai/skills/aco-triage/tests/test_graceful_degrade_smoke.py

# Structural query once graph.db exists (M1 acceptance target: well under a few seconds)
python3 -m riley_kg.cli blast-radius --db .aco/graph.db src/main/ipc/app.ts

# Semantic routing — STATE from riley_kg:
# { file, symbol_count, symbols[], caller_count, affected_callers[] }
STATE='{"file":"BatteryAlertPolicy.cs","symbol_count":20,"symbols":[],"caller_count":8,"affected_callers":[]}'
python3 -m aicostoptimizer jev choice --transport mock --state "$STATE" --question "Select risk level" --option P0 --option P1 --option P2
python3 -m aicostoptimizer jev noul --transport mock --state "$STATE" --statement "No breaking changes to public APIs"
python3 -m aicostoptimizer jev score --transport mock --state "$STATE" --question "Adherence to ADRs" --rubric-name quality --rubric-desc "clean code"
```

Related skill: `.ai/skills/aco-triage/`. Optional probe hook:
`.ai/hooks/pre/jev-probe.ts` (≤100ms, fail-open). Binding prompt:
`.aco/ACO-TRIAGE-PROMPT.txt`.
