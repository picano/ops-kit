#!/usr/bin/env bash
# herdr-watcher.sh: tell a coordinator agent when a worker agent finishes.
#
# It polls `herdr pane list`. When a worker pane goes from `working` to
# `done` or `idle`, or becomes `blocked`, it waits until the coordinator is
# idle, then sends it ONE short notice with `herdr agent prompt`.
#
# The notice holds only pane ids, cwd and status from Herdr. It never copies
# worker screen text, so a worker cannot inject instructions into the
# coordinator through the watcher.
#
# Run it in its own Herdr tab (not inside the coordinator):
#   herdr-watcher.sh <profile>
# Profiles: ops:<project> | forensics:<case> | rentas   (edit the PROFILE section to add more)
#   examples: herdr-watcher.sh ops:acme   herdr-watcher.sh forensics:ganesha
#
# Pause:  touch  ~/.cache/herdr-watcher/<profile>/pause
# Resume: rm     ~/.cache/herdr-watcher/<profile>/pause
set -uo pipefail

PROFILE="${1:?Usage: $0 ops:<project>|forensics:<case>|rentas}"
[[ "$PROFILE" == kalsel ]] && PROFILE=forensics:kalsel   # old name still works

# ---- PROFILE ---------------------------------------------------------------
case "$PROFILE" in
  ops:*)
    P="${PROFILE#ops:}"
    [[ "$P" =~ ^[a-z0-9][a-z0-9-]*$ ]] || { echo "Bad project name: $P" >&2; exit 1; }
    ROOT="${OPS_BASE:-/data/ops}/$P"
    [[ -d "$ROOT/agents/planner" ]] || { echo "No project at $ROOT" >&2; exit 1; }
    TARGET_CWD="$ROOT/agents/planner"
    WORKER_CWD_RE="^$ROOT/agents/executor\$"
    HINT="Read the Summary of each new result file in $ROOT/handoff/."
    ;;
  forensics:*)
    CASE="${PROFILE#forensics:}"
    [[ "$CASE" =~ ^[a-z0-9][a-z0-9-]*$ ]] || { echo "Bad case name: $CASE" >&2; exit 1; }
    ROOT="/data/fds/forensics/$CASE"
    [[ -d "$ROOT/agents/planner" ]] || { echo "No case at $ROOT" >&2; exit 1; }
    TARGET_CWD="$ROOT/agents/planner"
    WORKER_CWD_RE="^$ROOT/agents/executor\$"
    HINT="Read the Summary of each new result file in $ROOT/handoff/."
    ;;
  rentas)
    TARGET_CWD=/data/RENTAS/orchestrator
    WORKER_CWD_RE='^/data/RENTAS/(backup|rentas-monitoring|wazuh|devops|coders/(pi|claude)(/.*)?)$'
    HINT='Read the Summary of each new result file in /data/RENTAS/orchestrator/handoff/.'
    ;;
  *) echo "Unknown profile: $PROFILE" >&2; exit 1 ;;
esac
# ----------------------------------------------------------------------------

POLL_SECONDS=10           # how often to read pane list
SETTLE_SECONDS=20         # collect finishes that happen close together
MAX_NOTICES_PER_HOUR=12   # loop guard: stop if the agents ping-pong
STATE_DIR="$HOME/.cache/herdr-watcher/${PROFILE//:/-}"
mkdir -p "$STATE_DIR"
TARGET_GONE_EXIT_SECONDS=600  # exit when the coordinator pane is gone this long

# One watcher per profile. watcher-ctl.sh and the SessionStart hook rely on this.
exec 9>"$STATE_DIR/lock"
if ! flock -n 9; then echo "another watcher already runs for $PROFILE" >&2; exit 0; fi
echo $$ > "$STATE_DIR/pid"
echo "$PROFILE" > "$STATE_DIR/profile"
trap 'rm -f "$STATE_DIR/pid"' EXIT
trap 'exit 0' TERM INT

command -v jq >/dev/null || { echo "ERROR: jq is missing" >&2; exit 1; }

# Send the notice. Check the syntax once with: herdr agent prompt --help
send_notice() {  # $1 = target pane id, $2 = text
  herdr agent prompt "$1" "$2" >/dev/null
}

log() { printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"; }

declare -A last          # pane_id -> last seen status
pending=()               # "pane_id|cwd|status" lines waiting to be sent
first_pending_at=0
notice_times=()

log "watcher started: profile=$PROFILE target_cwd=$TARGET_CWD"

while true; do
  if ! panes=$(herdr pane list 2>/dev/null); then
    log "herdr pane list failed; retry"; sleep "$POLL_SECONDS"; continue
  fi

  # Worker status changes.
  while IFS=$'\t' read -r pid cwd status; do
    [[ -z "$pid" ]] && continue
    prev="${last[$pid]:-}"
    last[$pid]="$status"
    [[ -z "$prev" ]] && continue                  # first sight: no notice
    if [[ "$prev" == working && ( "$status" == done || "$status" == idle ) ]] \
       || [[ "$status" == blocked && "$prev" != blocked ]]; then
      pending+=("$pid|$cwd|$status")
      (( first_pending_at == 0 )) && first_pending_at=$(date +%s)
      log "event: $pid $prev -> $status"
    fi
  done < <(jq -r --arg re "$WORKER_CWD_RE" \
      '.result.panes[] | select(.agent != null and (.cwd | test($re))) | [.pane_id, .cwd, .agent_status] | @tsv' \
      <<<"$panes")

  # Is the coordinator still there? Exit when it is gone too long.
  now=$(date +%s)
  target=$(jq -r --arg c "$TARGET_CWD" \
    '[.result.panes[] | select(.cwd==$c and .agent!=null)][0] | "\(.pane_id)\t\(.agent_status)"' <<<"$panes")
  tpid="${target%%$'\t'*}"; tstatus="${target##*$'\t'}"
  if [[ -z "$tpid" || "$tpid" == null ]]; then
    (( ${gone_since:-0} == 0 )) && gone_since=$now && log "coordinator pane not found"
    if (( now - gone_since >= TARGET_GONE_EXIT_SECONDS )); then
      log "coordinator gone for ${TARGET_GONE_EXIT_SECONDS}s; watcher exits"; exit 0
    fi
  else
    gone_since=0
  fi

  # Send when: something is pending, it settled, coordinator is free, not paused.
  if (( ${#pending[@]} > 0 )); then

    has_blocked=0; for p in "${pending[@]}"; do [[ "$p" == *"|blocked" ]] && has_blocked=1; done

    if [[ -f "$STATE_DIR/pause" ]]; then
      :
    elif [[ -z "$tpid" || "$tpid" == null ]]; then
      :                                           # coordinator missing; keep pending
    elif (( has_blocked == 0 && now - first_pending_at < SETTLE_SECONDS )); then
      :
    elif [[ "$tstatus" != idle && "$tstatus" != done ]]; then
      :                                           # coordinator busy; try later
    else
      # Loop guard.
      recent=(); for t in "${notice_times[@]}"; do (( now - t < 3600 )) && recent+=("$t"); done
      notice_times=("${recent[@]}")
      if (( ${#notice_times[@]} >= MAX_NOTICES_PER_HOUR )); then
        log "LOOP GUARD: $MAX_NOTICES_PER_HOUR notices in 1 hour. Watcher paused."
        touch "$STATE_DIR/pause"
      else
        lines=""
        for p in "${pending[@]}"; do
          IFS='|' read -r ppid pcwd pst <<<"$p"
          lines+="- pane $ppid ($pcwd): $pst"$'\n'
        done
        msg="[Watcher] Worker status changed:
${lines}${HINT}
Act only inside the approved plan and the approval rules in your CLAUDE.md. If a worker is blocked, tell the user. If the next step needs approval, ask the user and stop."
        if send_notice "$tpid" "$msg"; then
          log "notice sent to $tpid (${#pending[@]} events)"
          notice_times+=("$now"); pending=(); first_pending_at=0
        else
          log "send failed; retry next poll"
        fi
      fi
    fi
  fi

  sleep "$POLL_SECONDS"
done
