#!/usr/bin/env bash
# Create a new DevOps project from the ops-kit template.
#   new-project.sh <project-name> [github-remote-url]
# Base folder: $OPS_BASE, default /data/ops. It never overwrites an existing file.
# Run it as your normal user, not root.
set -euo pipefail

KIT="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
TPL="$KIT/_template"
BASE="${OPS_BASE:-/data/ops}"
PROJECT="${1:?Usage: $0 <project-name> [github-remote-url]}"
REMOTE="${2:-}"

[[ "$PROJECT" =~ ^[a-z0-9][a-z0-9-]*$ ]] || { echo "ERROR: use lowercase letters, digits and - only" >&2; exit 1; }
[[ -d "$TPL" ]] || { echo "ERROR: template not found at $TPL" >&2; exit 1; }
[[ "$(id -u)" -ne 0 ]] || echo "WARNING: you run this as root. Agents should run as your normal user."

ROOT="$BASE/$PROJECT"
mkdir -p "$ROOT"/{repo,work,handoff,.kube}

# Copy the template: dot-<name> becomes .<name>, *.tmpl is rendered.
while IFS= read -r -d '' src; do
  rel="${src#$TPL/}"
  dst_rel="$(sed -E 's#(^|/)dot-#\1.#g; s#\.tmpl$##' <<<"$rel")"
  dst="$ROOT/$dst_rel"
  mkdir -p "$(dirname "$dst")"
  if [[ -e "$dst" ]]; then echo "keep    $dst"; continue; fi
  if [[ "$src" == *.tmpl ]]; then
    sed -e "s#{{PROJECT}}#$PROJECT#g" -e "s#{{ROOT}}#$ROOT#g" "$src" > "$dst"
  else
    cp "$src" "$dst"
  fi
  [[ -x "$src" ]] && chmod +x "$dst"
  echo "create  $dst"
done < <(find "$TPL" -type f -print0 | sort -z)

chmod 700 "$ROOT/.ssh" "$ROOT/.kube" "$ROOT/handoff"
touch "$ROOT/.ssh/known_hosts"; chmod 600 "$ROOT/.ssh/config" "$ROOT/.ssh/known_hosts"

if grep -rqs '{{PROJECT}}\|{{ROOT}}' "$ROOT" --exclude-dir=repo --exclude-dir=work; then
  echo "WARNING: unreplaced placeholders found"
fi
for f in "$ROOT/CLAUDE.md" "$ROOT/AGENTS.md"; do
  [[ -e "$f" ]] && echo "WARNING: $f exists in the project root. Every agent will load it. Remove it."
done

# Records repo: saved to GitHub with bin/save-record.sh
if [[ ! -d "$ROOT/.git" ]]; then
  git -C "$ROOT" init -q -b main
  git -C "$ROOT" add -A
  git -C "$ROOT" commit -q -m "Create project $PROJECT from ops-kit"
  echo "git     records repo created"
fi
if [[ -n "$REMOTE" ]] && ! git -C "$ROOT" remote get-url origin >/dev/null 2>&1; then
  git -C "$ROOT" remote add origin "$REMOTE"
  echo "git     remote origin = $REMOTE"
fi

cat <<NEXT

Project $PROJECT is ready at $ROOT. Next:
1. GitHub: create an empty PRIVATE repo, then:
     git -C $ROOT remote add origin <url>   (skip if you gave it above)
     git -C $ROOT push -u origin main
2. Code: clone the project's code into $ROOT/repo
3. Credentials: edit $ROOT/.envrc and $ROOT/.ssh/config, put secrets in .envrc.local, then:
     cd $ROOT && direnv allow
4. Herdr: one workspace for $PROJECT, then in separate tabs:
     cd $ROOT/agents/planner  && claude
     cd $ROOT/agents/executor && claude --model sonnet
   The planner starts its watcher in the background (SessionStart hook).
   Check it with: watcher-ctl.sh status ops:$PROJECT
5. Names: name-project-panes.sh $PROJECT
NEXT
