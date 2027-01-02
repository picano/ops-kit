# ops-kit

A template for DevOps projects run by AI agents in Herdr:
a Claude Code **planner** plans and keeps records, and Claude Code **executors** run the steps.

## What a project gets

```
/data/ops/<project>/            records repo, saved to GitHub
├── .envrc                      direnv: this project's credentials only
├── .ssh/config                 hosts this project may reach (not in git)
├── bin/ssh, bin/scp            use only the project's SSH config
├── bin/save-record.sh          secret scan, then commit and push the records
├── rules/change-rules.md       risk tiers and the change pattern (shared)
├── agents/planner/             CLAUDE.md, .claude/settings.json, bin/spawn-executor.sh
├── agents/executor/            AGENTS.md, CLAUDE.md, .claude/settings.json
├── repo/                       the project's code, its own remote (not in this repo)
├── work/                       scratch and git worktrees (not in git)
├── handoff/                    plans and step results
├── status.md                   current state and decisions
└── ops-log.md                  one line per change command
```

## Safety model

- **Risk tiers:** `low` runs with the plan approval; `medium` and `high` need approval before the step; `never` is denied.
- **Change pattern:** pre-flight (prove the target), backup, change, verify, rollback.
- **Executor permissions:** read-only commands allowed; change commands ask; destructive commands denied.
- **Isolation:** each project loads its own credentials and SSH config through direnv and `bin/ssh`.
- **Records:** every reviewed step is committed and pushed by `save-record.sh`, after a secret scan.

## Install

```bash
git clone <this repo> ~/ops-kit
ln -sf ~/ops-kit/{new-project.sh,name-project-panes.sh,herdr-watcher.sh,watcher-ctl.sh} ~/bin/
sudo apt install direnv jq      # and add the direnv hook to ~/.bashrc
# optional, better secret scan: install gitleaks
```

## Watcher

The watcher tells the planner when an executor is done or blocked. It runs in the background, not in a tab.

- The planner starts it: a `SessionStart` hook in `agents/planner/.claude/settings.json` runs
  `watcher-ctl.sh start ops:<project>` each time the planner session starts. A second start does nothing.
- It stops by itself 10 minutes after the planner pane is gone.
- Control it by hand:

```bash
watcher-ctl.sh status  ops:<project>
watcher-ctl.sh logs    ops:<project> -f
watcher-ctl.sh pause   ops:<project>     # no notices while you talk to the planner
watcher-ctl.sh resume  ops:<project>
watcher-ctl.sh stop    ops:<project>
watcher-ctl.sh list
```

- Optional: `herdr-watcher@.service` runs it as a systemd user service instead.
  Use one method per profile, not both.

## New project

```bash
new-project.sh acme git@github.com:<you>/acme-ops.git
```

Then follow the steps it prints.

## Update the kit

Edit `_template/`. Existing projects keep their own copies.
