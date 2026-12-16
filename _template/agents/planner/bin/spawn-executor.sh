#!/usr/bin/env bash
# Open a new Herdr tab next to the planner and start one more executor in it.
# It finds its project from its own location: <root>/agents/planner/bin/
# The agent gets the name <project>-executor-<N>, unique on the Herdr server.
# Usage: spawn-executor.sh <2..4>
set -euo pipefail

ARG="${1:?Usage: $0 <2..4>}"
ROOT="$(cd "$(dirname "$(readlink -f "$0")")/../../.." && pwd)"
DIR="$ROOT/agents/executor"
PROJECT="$(basename "$ROOT")"
N="${ARG##*executor-}"
MAX_EXECUTORS=4
EXECUTOR_KIND=claude                 # herdr agent kind: claude or pi
EXECUTOR_ARGS=(--model sonnet)       # passed to the agent; () for none

[[ "$N" =~ ^[2-4]$ ]] || { echo "ERROR: give 2, 3 or 4" >&2; exit 1; }
[[ "$ARG" == *-executor-* && "$ARG" != "$PROJECT-executor-$N" ]] && { echo "ERROR: $ARG is not an agent of $PROJECT" >&2; exit 1; }
NAME="$PROJECT-executor-$N"
[[ -f "$DIR/AGENTS.md" ]] || { echo "ERROR: no executor folder at $DIR" >&2; exit 1; }
command -v jq >/dev/null || { echo "ERROR: jq is missing" >&2; exit 1; }
[[ -n "${HERDR_PANE_ID:-}" ]] || { echo "ERROR: run this inside a Herdr pane" >&2; exit 1; }

panes=$(herdr pane list)
count=$(jq --arg d "$DIR" --arg k "$EXECUTOR_KIND" '[.result.panes[] | select(.cwd==$d and .agent==$k)] | length' <<<"$panes")
(( count < MAX_EXECUTORS )) || { echo "ERROR: $count executors already run (max $MAX_EXECUTORS). Reuse an idle one." >&2; exit 1; }

ws=$(jq -r --arg p "$HERDR_PANE_ID" '.result.panes[] | select(.pane_id==$p) | .workspace_id' <<<"$panes")
[[ -n "$ws" && "$ws" != null ]] || { echo "ERROR: cannot find the planner workspace" >&2; exit 1; }

# Check the flags once with: herdr tab create --help
created=$(herdr tab create --workspace "$ws" --cwd "$DIR" --label "$NAME" --no-focus)
pane=$(jq -r '.result.root_pane.pane_id' <<<"$created")
[[ -n "$pane" && "$pane" != null ]] || { echo "ERROR: tab create gave no pane id: $created" >&2; exit 1; }

herdr agent start "$NAME" --kind "$EXECUTOR_KIND" --pane "$pane" --timeout 60000 -- "${EXECUTOR_ARGS[@]}" >/dev/null
echo "{\"name\":\"$NAME\",\"pane_id\":\"$pane\",\"workspace_id\":\"$ws\",\"cwd\":\"$DIR\"}"
