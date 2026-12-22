**English** · [Português (pt-BR)](./cstk-session.pt-BR.md)

# Parallel sessions (`cstk session`)

> **Advanced track** — support for the [autonomous orchestrator](./agente-00c.md).

Lets you work on multiple features simultaneously in the same repository without
colliding on the working tree, HEAD branch, or `.claude/agente-00c-state/`. It
isolates each session in a git worktree that is a sibling of the main repo.

```bash
# Start a new session (creates worktree + branch + filtered .claude/)
cstk session start iniciacao-membro
# → creates <parent>/<repo>-iniciacao-membro/ with branch iniciacao-membro

# List active sessions
cstk session list
# NAME              BRANCH              IDLE  STATUS   PATH
# iniciacao-membro  iniciacao-membro    0d    CURRENT  /home/jot/Projects/meta-gob-ms-iniciacao-membro
# oauth2-refresh    feat/oauth2         2d    *        /home/jot/Projects/meta-gob-ms-oauth2-refresh

# Open a PR via gh (idempotent)
cstk session pr iniciacao-membro

# End the session (with guards for dirty/unpushed/open PR/unfinished 00c execution)
cstk session end iniciacao-membro
# Or force without prompts:
cstk session end iniciacao-membro --force
```

## Subcommands

- `start <name> [--reset|--reuse] [--force]` — creates worktree + branch + filtered
  `.claude/` (excludes `agente-00c-state/`, `agente-00c-archive/`, `insights/`,
  `settings.local.json`, `agente-00c-whitelist`, `agente-00c-report.md`,
  `agente-00c-suggestions.md`, `.agente-00c-state.lock`). If the main checkout
  holds `.claude/feature-00c-state/<name>/` preserved by an earlier `end`, a
  copy is restored into the worktree (`state:  restaurado de ...`) so
  `/feature-00c --reopen <name>` finds the previous execution; only the
  same-named feature, never others. `--no-restore-state` skips it.
- `list [--json]` — table with `NAME BRANCH IDLE STATUS PATH`; combinable
  markers `CURRENT,*,STALE`
- `end <name> [--force] [--discard-state]` — removes worktree + local branch;
  prompts if there are uncommitted changes, unpushed commits, an open PR, or
  a 00c execution in the worktree that is not finished (`em_andamento` or
  `aguardando_humano`; the warning names the execution, its status and its
  current stage). `--force` skips the prompt but still prints the
  unfinished-execution warning. `end` never writes to the state: abort the
  execution first (`/feature-00c-abort`, `/agente-00c-abort`) if it will not
  continue. A status that cannot be read only produces a warning.
  Copies the worktree's 00c state into the main checkout first (collisions go
  to `.claude/session-state-backup/<name>/`, except a state restored by
  `start` whose original is unchanged in the main checkout: that one is
  replaced, so the next `start` restores the newest state)
- `checkpoint [--state-dir DIR]` — run INSIDE the worktree: copies its 00c
  state (`.claude/feature-00c-state/<short>/`, `agente-00c-state/`) into the
  main checkout's `.claude/` now, without removing anything. The `/agente-00c`
  and `/feature-00c` commands (and their resumes) call it at the end of every
  wave, so a worktree removed outside `end` (raw `git worktree remove`,
  `rm -rf` + `git worktree prune`) loses at most the wave in progress. A copy
  written by the session and unchanged since is replaced; a state of any other
  origin is never touched (the copy goes to
  `.claude/session-state-backup/<name>/`), and `end` recognizes both as its
  own. No-op in the main checkout. `--state-dir` limits it to one state.
- `pr <name> [--draft] [--title T] [--body B] [--reviewer USER]` — push + opens
  a PR via `gh pr create`; idempotent (returns the existing URL if the PR is
  already created)

**Requirements**: `git >= 2.36`, `gh` (required only for `pr`; optional for `end`).

> **Programmatic consumer (since 8.2.0)**: the parallel wave offered by
> `/agente-00c` after roadmap mode composes `cstk session start <short>`
> through `plugins/cstk/skills/agente-00c-runtime/scripts/parallel-launch.sh
> emit` (it prints the commands; the parent command runs them). The script
> mirrors the worktree derivation of `cli/lib/session.sh`
> (`<parent-of-repo>/<repo>-<short>`) but never sources or edits it — if you
> change `start`'s signature or the worktree naming, update the composer and
> `tests/test_parallel-launch.sh` too. See
> [docs/agente-00c.md](./agente-00c.md#roadmap-mode-and-parallel-feature-waves).

## Full documentation

- [`specs/_archived/cstk-session/spec.md`](./specs/_archived/cstk-session/spec.md) — user stories, FRs, success criteria
- [`specs/_archived/cstk-session/contracts/cli-session.md`](./specs/_archived/cstk-session/contracts/cli-session.md) — exit codes (5-15), flags, output formats
