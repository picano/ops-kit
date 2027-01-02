# What RENTAS can adopt from ops-kit

RENTAS uses long-lived domain workers (orchestrator, devops, wazuh, monitoring, db-backup).
Each worker holds months of context and has its own repo (`picano/rentas-*`).
The planner/executor model would lose that context, so RENTAS keeps its model and takes the kit's safety parts.

Do not move or rename the RENTAS folders. Claude Code keys each session to its folder path,
so a move breaks `--resume` and Remote Control.

| Kit part | RENTAS | How |
|---|---|---|
| `rules/change-rules.md` | Adopt | Put it in `rentas-orchestrator/rules/`. Import it in each worker's `CLAUDE.md` with `@/data/RENTAS/orchestrator/rules/change-rules.md`. |
| Executor `settings.json` tiers | Adapt | One `settings.json` per worker. Same allow/ask/deny idea, with the worker's own tools. `db-backup` is the strictest. |
| `.envrc` + `bin/ssh` | Adopt | One `/data/RENTAS/.envrc` loads for all workers. `bin/ssh` with a RENTAS-only SSH config. |
| `save-record.sh` | Adapt | Each worker repo saves its own records. Copy the script into each repo; workers run it after a reviewed task. |
| `status.md` | Adopt | One per worker. It protects context against a crash or `/clear`. |
| `ops-log.md` | Adopt | One per worker repo, same line format. |
| Prefixed agent names | Adopt | `rentas-orchestrator`, `rentas-devops`, ... |
| Watcher | Adopt | Run it in the background: add a `SessionStart` hook to `/data/RENTAS/orchestrator/.claude/settings.json` that runs `watcher-ctl.sh start rentas`. Close the watcher tab. |
| Planner role | Skip | The orchestrator keeps its role and `CLAUDE.md`. |
| Executors + spawn script | Optional | Only for one-off parallel tasks, in `/data/RENTAS/executor`. |
| `new-project.sh` | Skip | RENTAS exists already. |

## Order

1. Back up: commit and push each repo; copy `~/.claude/projects/`.
2. Each worker writes its current state to `status.md` (read-only task).
3. Add `change-rules.md` and the `@` import. `/clear` one worker at a time, only after step 2.
4. `settings.json` and `.envrc`, one worker at a time: monitoring first, db-backup last.
5. Names and watcher.
6. Executors only when needed.
