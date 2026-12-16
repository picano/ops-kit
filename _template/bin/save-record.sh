#!/usr/bin/env bash
# Commit and push this project's records to GitHub:
# plans and results (handoff/), status.md, ops-log.md, rules/, agent rule files.
# It scans the changes for secrets first and commits nothing if it finds one.
# Usage: save-record.sh "<message>"
set -euo pipefail
ROOT="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
MSG="${1:?Usage: $0 \"<message>\"}"
cd "$ROOT"
git rev-parse --git-dir >/dev/null 2>&1 || { echo "ERROR: $ROOT is not a git repo" >&2; exit 1; }

PATHS=()
for p in handoff status.md ops-log.md rules agents bin .gitignore .envrc README.md; do
  [[ -e "$p" ]] && PATHS+=("$p")
done
git add -A -- "${PATHS[@]}"

if git diff --cached --quiet; then echo "Nothing to save."; exit 0; fi

blocked() { git reset -q; echo "BLOCKED: possible secret in the staged changes. Nothing committed." >&2; echo "Redact it, then run this again." >&2; exit 2; }
if command -v gitleaks >/dev/null 2>&1; then
  if gitleaks git --help >/dev/null 2>&1; then
    gitleaks git --staged --redact --no-banner -q . || blocked
  else
    gitleaks protect --staged --redact --no-banner -q || blocked
  fi
else
  if git diff --cached -U0 | grep -E '^\+' | grep -nEi \
     'BEGIN [A-Z ]*PRIVATE KEY|AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{20,}|xox[abp]-[A-Za-z0-9-]+|(password|passwd|secret|token|api[_-]?key)[[:space:]]*[:=][[:space:]]*[^[:space:]<]{6,}'; then
    blocked
  fi
fi

git commit -q -m "$MSG"
sha=$(git log -1 --format=%h)
if git remote get-url origin >/dev/null 2>&1; then
  if git push -q origin HEAD 2>/dev/null; then echo "Saved and pushed: $sha"
  else echo "WARNING: committed $sha, but the push failed. It stays local until the next save."; fi
else
  echo "Saved locally: $sha (no GitHub remote yet)"
fi
