#!/usr/bin/env bash
# watcher-ctl.sh: run herdr-watcher.sh in the background, one watcher per profile.
# No Herdr tab needed. It uses the herdr-watcher.sh that sits next to this script.
#
#   watcher-ctl.sh start   <profile>        e.g. forensics:kalsel | ops:acme | rentas
#   watcher-ctl.sh stop    <profile>
#   watcher-ctl.sh restart <profile>
#   watcher-ctl.sh status  <profile>
#   watcher-ctl.sh logs    <profile> [-f | <lines>]
#   watcher-ctl.sh pause   <profile>        keep running, send no notices
#   watcher-ctl.sh resume  <profile>
#   watcher-ctl.sh list                      all watchers and their state
#
# State and log: ~/.cache/herdr-watcher/<profile>/  (":" becomes "-")
set -euo pipefail

HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
WATCHER="$HERE/herdr-watcher.sh"
CACHE="$HOME/.cache/herdr-watcher"
MAX_LOG_BYTES=5000000

usage() { sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
dir_of()  { printf '%s/%s' "$CACHE" "${1//:/-}"; }
pid_of()  { local f; f="$(dir_of "$1")/pid"; [[ -s "$f" ]] && cat "$f" || true; }
running() { local p; p="$(pid_of "$1")"; [[ -n "$p" ]] && kill -0 "$p" 2>/dev/null; }

start() {
  local p="$1" d; d="$(dir_of "$p")"
  [[ -x "$WATCHER" || -f "$WATCHER" ]] || { echo "ERROR: $WATCHER not found" >&2; exit 1; }
  if running "$p"; then echo "$p: already running (pid $(pid_of "$p"))"; return 0; fi
  mkdir -p "$d"
  if [[ -f "$d/log" ]] && (( $(stat -c %s "$d/log") > MAX_LOG_BYTES )); then mv -f "$d/log" "$d/log.1"; fi
  echo "---- $(date -u +%Y-%m-%dT%H:%M:%SZ) start by watcher-ctl" >> "$d/log"
  nohup setsid bash "$WATCHER" "$p" >> "$d/log" 2>&1 < /dev/null &
  for _ in 1 2 3 4 5 6; do sleep 0.5; running "$p" && break; done
  if running "$p"; then
    echo "$p: started (pid $(pid_of "$p")), log: $d/log"
  else
    echo "ERROR: $p did not start. Last log lines:" >&2; tail -n 5 "$d/log" >&2; exit 1
  fi
}

stop() {
  local p="$1" pid; pid="$(pid_of "$p")"
  if ! running "$p"; then echo "$p: not running"; rm -f "$(dir_of "$p")/pid"; return 0; fi
  kill -TERM "$pid"
  for _ in $(seq 1 10); do kill -0 "$pid" 2>/dev/null || break; sleep 0.5; done
  kill -0 "$pid" 2>/dev/null && kill -KILL "$pid"
  rm -f "$(dir_of "$p")/pid"; echo "$p: stopped"
}

status() {
  local p="$1" d state; d="$(dir_of "$p")"
  if running "$p"; then state="running (pid $(pid_of "$p"))"; else state="stopped"; fi
  [[ -f "$d/pause" ]] && state+=", paused"
  echo "$p: $state"
  [[ -f "$d/log" ]] && echo "  last: $(grep -v '^----' "$d/log" | tail -n 1)"
}

cmd="${1:-}"; prof="${2:-}"
case "$cmd" in
  start|stop|restart|status|logs|pause|resume) [[ -n "$prof" ]] || usage ;;
  list) ;;
  *) usage ;;
esac

case "$cmd" in
  start)   start "$prof" ;;
  stop)    stop "$prof" ;;
  restart) stop "$prof"; start "$prof" ;;
  status)  status "$prof" ;;
  logs)    f="$(dir_of "$prof")/log"; [[ -f "$f" ]] || { echo "no log yet: $f"; exit 0; }
           if [[ "${3:-}" == "-f" ]]; then tail -n 20 -f "$f"; else tail -n "${3:-40}" "$f"; fi ;;
  pause)   mkdir -p "$(dir_of "$prof")"; touch "$(dir_of "$prof")/pause"; echo "$prof: paused" ;;
  resume)  rm -f "$(dir_of "$prof")/pause"; echo "$prof: resumed" ;;
  list)    shopt -s nullglob; found=0
           for d in "$CACHE"/*/; do
             [[ -f "$d/profile" ]] || continue
             found=1; status "$(cat "$d/profile")"
           done
           (( found )) || echo "no watchers yet" ;;
esac
