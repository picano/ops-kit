#!/usr/bin/env bash
# Give the agents of one project unique Herdr names, found by their folder:
#   <root>/agents/planner  -> <project>-planner
#   <root>/agents/executor -> <project>-executor, <project>-executor-2, ...
# Usage: name-project-panes.sh <project>   (base folder: $OPS_BASE, default /data/ops)
set -euo pipefail
BASE="${OPS_BASE:-/data/ops}"
P="${1:?Usage: $0 <project>}"
[[ "$P" =~ ^[a-z0-9][a-z0-9-]*$ ]] || { echo "ERROR: bad project name" >&2; exit 1; }
ROOT="$BASE/$P"
command -v jq >/dev/null || { echo "ERROR: jq is missing" >&2; exit 1; }

panes=$(herdr pane list)
mapfile -t planners  < <(jq -r --arg d "$ROOT/agents/planner"  '.result.panes[] | select(.cwd==$d and .agent!=null) | .pane_id' <<<"$panes")
mapfile -t executors < <(jq -r --arg d "$ROOT/agents/executor" '.result.panes[] | select(.cwd==$d and .agent!=null) | .pane_id' <<<"$panes" | sort -V)
(( ${#planners[@]} <= 1 )) || { echo "ERROR: ${#planners[@]} planner panes found. Close the extra one." >&2; exit 1; }
(( ${#executors[@]} <= 4 )) || { echo "ERROR: ${#executors[@]} executor panes found (max 4)." >&2; exit 1; }

if (( ${#planners[@]} == 1 )); then
  herdr agent rename "${planners[0]}" "$P-planner" >/dev/null && echo "${planners[0]} -> $P-planner"
else
  echo "no planner pane found in $ROOT/agents/planner"
fi
i=1
for p in "${executors[@]}"; do
  name="$P-executor"; (( i > 1 )) && name="$P-executor-$i"
  herdr agent rename "$p" "$name" >/dev/null && echo "$p -> $name"
  i=$((i+1))
done
