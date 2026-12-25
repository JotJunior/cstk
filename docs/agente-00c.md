**English** · [Português (pt-BR)](./agente-00c.pt-BR.md)

# Agente-00C — autonomous orchestrator of the SDD pipeline

> **Advanced track.** Not required for basic use of the toolkit (see
> [Start here](../README.md#start-here)). Supporting subsystems:
> [Parallel sessions](./cstk-session.md) and
> [Knowledge memory](./cstk-recall.md).

> **Status: functional and in use by the maintainer** — but **without an
> automated test suite for the custom agents** (validated by real runs, a
> conscious decision from the briefing). For external adoption, treat it as
> **experimental**: it is a personal experiment in autonomous orchestration,
> not a product with support guarantees. The original backlog (already
> completed) is in [`specs/_archived/agente-00c/`](./specs/_archived/agente-00c/)
> (44 tasks, 9 phases); the feature has evolved a lot since then — see
> feature-00c, model-routing and the knowledge memory.

`agente-00C` is an **autonomous orchestrator** of the toolkit's SDD pipeline:
you invoke `/agente-00c` with a short POC/MVP description and it runs
`briefing → constitution → specify → clarify → plan → checklist →
create-tasks → execute-task → converge → review-task → review-features`, **pausing only
on real blocks** (decisions that require a human) and between scheduled waves
— it is **not** "fire-and-forget". The primary deliverable is an **auditable
report** rich in decisions, blocks and lessons learned: it exists precisely so
you can review the route, instead of blindly trusting the chain of steps.

> **Tip — ideal briefing prompt**: the more complete the initial description,
> the fewer questions the agent asks in the `briefing` step. Use the fillable
> template at
> [`templates/briefing-prompt-ideal.md`](./templates/briefing-prompt-ideal.md)
> — mapped 1:1 with the briefing sections, with extra blocks for complex
> architectures and a pruning guide for simple deliverables.

## Exposed commands

| Command | Function |
|---------|----------|
| `cstk 00c <path>` | **Recommended shortcut**: interactive bootstrap (creates the directory, collects parameters and invokes `claude` with `/agente-00c` already assembled) |
| `/agente-00c <descricao> [--stack ...] [--whitelist ...] [--projeto-alvo-path ...]` | Direct invocation in claude (alternative to `cstk 00c`) |
| `/agente-00c-resume [--projeto-alvo-path ...] [--resposta-bloqueio <id>:<resp>]` | Resume after a pause or schedule |
| `/agente-00c-abort [--projeto-alvo-path ...]` | Manual abort |

> **`cstk 00c <path>`** is the preferred path to start a new POC/MVP: it
> validates the path, creates the directory, collects description/stack/whitelist
> via prompts and runs `exec claude` with the slash command auto-submitted. It
> requires an interactive TTY and only operates on new or empty paths — to
> resume an existing run, use `/agente-00c-resume` directly in claude. Details in
> [`specs/_archived/cstk-cli/contracts/cstk-00c.md`](./specs/_archived/cstk-cli/contracts/cstk-00c.md).

## Prerequisites

- **Claude Code** (Opus 4.x or Sonnet 4.6 recommended), **Auto mode**
  enabled to reduce interruptions.
- **Authenticated `gh` CLI** (only needed when *you* publish a toolkit bug
  report — FR-021: the orchestrator only **drafts** the issue under
  `<target>/.claude/agente-00c-issues/<sug>.md`, with project context
  redacted; you review and run `issue.sh publish --from <file>`).
- **`git` on the PATH** (local commit between waves).
- **Local Docker** (only if the suggested stack uses containers; the
  orchestrator refuses any `docker push`/external deploy — Principle V of the
  feature).
- **Toolkit installed via `cstk install`** so the slash commands and custom
  agents are available.

## Known limitations

- **Schedule limited to 60-3600s via `ScheduleWakeup`**: cross-session
  continuation uses `ScheduleWakeup`; for long pauses (>=1h or blocks that
  will only be answered in hours/days), the partial report suggests creating a
  manual routine via `/schedule` that survives laptop suspend/restart
  (Anthropic cloud).
- **The next-wave wakeup lives in the session that scheduled it**: since
  Claude Code 2.1.329, opening a NEW session does not re-run a saved
  scheduled task, and leaving with "Exit and stop tasks" cancels it. Only
  `claude --resume` of that same session still runs it. If you close the
  terminal mid-run, either reopen that session with `claude --resume` or
  run `/agente-00c-resume` / `/feature-00c-resume <short-name>` by hand.
  The parent command records the planned time in
  `.waves[-1].next_wave_scheduled_for`, and
  `state-ondas.sh wakeup-check --state-dir <SD>` (also run at the start of
  every resume) reports `missed (...)` plus
  `DIAG|warning|wave-wakeup-missed` when that time has passed without a new
  wave. It only reports; it never resumes anything by itself. Since
  issue #253 a `SessionStart` hook (`sessionstart-wakeup-check.sh`, in the
  plugin's `hooks.json` and in the classic snippet, matcher `startup`) runs
  that check when a NEW session opens in the project and shows the notice
  with the resume command, so nobody has to remember to look. It stays
  silent on `claude --resume` (where the original schedule still fires).
  Projects provisioned before it get it on the next `cstk hooks install`.
- **Stopping a wave in the middle** (issue #258): the orchestrator runs as
  a background subagent, so pressing Esc while the parent command is idle
  waiting for it does nothing, and the subagent keeps going. To stop it,
  select it in the agent list and press `x`: the parent command then gets a
  `killed` notification, closes the wave WITHOUT advancing the stage
  (`state-ondas.sh close-interrupted --cause operator-stop`), schedules
  nothing and tells you the resume command. Closing the terminal mid-wave
  kills the subagent and leaves the wave open with the lock held. On the
  next resume the lock is refused, `wakeup-check` reports
  `stalled (wave-open last-activity=<ISO> idle-seconds=<N>)` when the last
  recorded tool call is older than 30 minutes, and the resume asks you
  before closing the interrupted wave and continuing the same stage. The
  `SessionStart` hook shows the same notice. It is a hint, not proof: a long
  background command leaves the wave without tool calls for just as long.
- **Headless runs (`claude -p`) can end with exit 1** (issues #267, #278):
  since Claude Code 2.1.337, `claude -p` and SDK runs end with
  `is_error: true` and exit 1 when auto mode could not check an action; up
  to 2.1.336 they ended with exit 0. `CLAUDE_CODE_DISABLE_UNCHECKED_ACTIONS_ERROR=1`
  only keeps `is_error` false in a `success` result: per the official env
  var reference, `claude -p` can still exit 1 when the safety check does
  not run for the session. It also hides exactly the actions nobody
  checked, so keep the default and read the log. 2.1.339 made auto mode ask
  instead of refusing in more cases when the check can't run; the changelog
  does not say what that means in `claude -p`, and the headless docs say a
  run with no permission host (no `--permission-prompt-tool`, no SDK
  `canUseTool`) does not wait for an answer. Checked on 2.1.340
  (2026-12-08): with the check working the run exits 0; a failed check could
  not be provoked, because the server-configured classifier model takes
  priority over `CLAUDE_CODE_AUTO_MODE_MODEL`. On that version, a session
  with `CLAUDE_CODE_AUTO_MODE_SERVER=0` prints that the built-in check ends
  by January 15, 2027 and that actions needing a check won't run after
  that: do not set it for headless runs. The exit code does not say how the
  run ended:
  read the state (`state-rw.sh get --state-dir <SD> --field
  '.execution.status'`). If the session ended in the middle of a wave, the
  recovery is the same as closing the terminal mid-wave (previous item).
  The obedience evals in `tests/eval/` report a non-zero `claude -p` exit
  as "not evaluable" (exit 2), never as a divergence.
- **Accept edits mode asks before every `mv`** (issue #284): since Claude
  Code 2.1.340, in accept edits mode every `mv` that Claude runs through the
  Bash tool needs approval; headless, background and scheduled runs need an
  allow rule such as `Bash(mv *)`. Checked on 2.1.340 (2026-12-09) with
  `claude -p --permission-mode acceptEdits`: a loose `mv` is denied; a skill
  loaded through the Skill tool whose `allowed-tools` lists `Bash` runs its
  commands, `mv` included, without a rule; if the Skill call itself is not
  allowed and Claude follows the `SKILL.md` by hand, even the skill's
  scripts need allow rules. The cstk catalog never asks Claude for a loose
  `mv`: moves happen inside scripts (the `presentation` skill promotes its
  inventory with `scan-project-docs.sh promote`), and
  `tests/test_skill-loose-mv-lint.sh` fails if a skill, command or agent
  brings one back. Your own skills that run `mv` directly need the rule.
- **No native observability of consumed tokens**: the session budget uses
  proxies (wave tool calls, wallclock, state size).
- **No raw `git push`, no external deploy, no `sudo`**: by the feature's
  constitution, the blast radius is confined to `--projeto-alvo-path`. The
  confined push+PR path exists only in the atomic-commit mode finalize.
- **Automated test suite**: validation happens through real runs with manual
  scenarios
  ([`specs/_archived/agente-00c/quickstart.md`](./specs/_archived/agente-00c/quickstart.md)).
- **State schema without automatic migration across major versions**: pending
  runs must be completed or aborted before upgrading.

Full details (briefing, constitution, spec with 31 FRs, plan, research,
threat-model, contracts, quickstart) in
[`specs/_archived/agente-00c/`](./specs/_archived/agente-00c/).

## Feature-00C — individual-feature scope variant

Since v3.13.0, the toolkit offers `/feature-00c` as a variant of agente-00c
focused on **one feature** within a project that ALREADY has ratified
`briefing.md` + `docs/constitution.md`. Reduced pipeline:
`specify → clarify → plan → checklist → create-tasks → execute-task →
converge → review-task` (without briefing/constitution/review-features, which are
prerequisites validated in FR-PRE-001..004).

| Command | When to use |
|---------|-------------|
| `/feature-00c "<descricao>" [<short-name>]` | Add a new feature to an existing project |
| `/feature-00c "<incremento>" --reopen=<short-name>` | Reopen a completed feature to receive an increment (v7.3.0 — see below) |
| `/feature-00c-resume <short-name> [--resposta-bloqueio "..."]` | Resume after a pause or schedule |
| `/feature-00c-abort <short-name> [--purge-backups]` | Manual abort (SIGTERM + 60s grace period) |

Co-existence with `/agente-00c`: isolated namespaces
(`agente-00c-state/` vs `feature-00c-state/<short_name>/`). Parallel features
in the same project are allowed; concurrency with an active agente-00c is
blocked (FR-026). Full reuse of the shared POSIX runtime
(`agente-00c-runtime`). Details in
[`specs/_archived/feature-00c/`](./specs/_archived/feature-00c/).

### Reopening a completed feature (`--reopen`)

Until v7.3.0 a completed feature was a dead end: re-invoking `/feature-00c`
with the same short-name died at init because the state already existed, and
the only way out was editing state by hand or opening a parallel feature —
fragmenting the spec and losing the identity of what is, conceptually, the
same capability. `/feature-00c "<incremento>" --reopen=<short-name>` fixes
that:

- **The previous execution is preserved as an immutable round** and the new
  execution starts pointing at it. Rotation primitive: `state-rounds.sh`
  (`next-label`, `rotate`, `recover`, `list`); the rotation commit is a
  single directory `mv` (POSIX's only atomic primitive) with journal +
  staging, and `recover` resolves an interruption by command — no manual
  file editing. Rounds are zero-padded (`r01`, `r02`) for correct
  lexicographic ordering.
- **The increment lands in the existing spec, not in a parallel one**: the
  archived spec is restored and `specify` records the increment as
  `## Delta Requirements`; `create-tasks` detects the reopening and
  **appends** a new phase to `tasks.md`, preserving completed tasks
  (phase number computed by `next-task-id.sh --phase`).
- **Advisory opinion + human block before touching disk**: the command
  issues a reopen-vs-new-feature opinion and pauses for the human decision
  before any write.
- **Pending-work probe fail-closed**: `commit-mode.sh probe-pending-work`
  checks for non-integrated work (branch not merged into the default, open
  PR). A field only receives a concrete value from a successful, parsed
  read; any other outcome keeps `unknown` + `probe_status=skipped-*` — it
  never infers `merged=no` from a failure.
- **Round provenance in the knowledge index**: `cstk recall --reindex`
  namespaces provenance per round, so preserved rounds are never counted as
  active executions nor double-counted (including rounds on the SQLite
  backend).

Spec: [`specs/feature-reopen/`](./specs/feature-reopen/)
([`contracts/reopen-flow.md`](./specs/feature-reopen/contracts/reopen-flow.md),
[`contracts/state-rounds.md`](./specs/feature-reopen/contracts/state-rounds.md),
[`contracts/pending-work-probe.md`](./specs/feature-reopen/contracts/pending-work-probe.md)).

## Per-wave model routing (model-routing)

> **BREAKING v4.0.0** — model-routing **is no longer audit-only** (the v3.15.0
> premise, revoked): the current harness accepts `model` on subagent spawn, and
> the model is now **APPLIED** on every wave.

At the start of each wave, the **parent command** (`/agente-00c`, `/feature-00c`
and their resumes) calls `model-routing.sh wave-select` and applies the returned
model on the orchestrator's spawn. The base is a deterministic phase→model map
(`references/phase-model-map.txt`, pure POSIX):

| Phase | Tier | Floor model |
|-------|------|-------------|
| `plan`, `analyze`, `constitution`, `converge` | deep | **opus** |
| `specify`, `clarify`, `checklist`, `create-tasks`, `briefing` | medium | **sonnet** |
| `execute-task` | shallow | **sonnet** (floor; refinable ↑opus / ↓haiku) |
| `validate-docs`, `review-task` | shallow | **haiku** |
| phase not listed | — | `manter-atual` (never an error) |

Resolution precedence:
`operator manual override > mid-wave escalation (opus) > model-selector refinement > phase→model map`.

The **model-selector** skill became an optional refinement layer (only in
`execute-task` with `--task-text`): it can raise to opus or lower to haiku over
the map's floor, citing signals. The **suggest-only** contract is preserved:
the skill never switches the model on its own — the parent command applies it.
Suggested-vs-applied auditing via `model-routing-report.sh aggregate`
(consumed by `review-task` §4.5).

**Not affected by Claude Code 2.1.330** (issue #249): that release stopped
passing a skill's `model` setting on to subagents and forks. The routing above
never used skill frontmatter: no catalog skill declares `model:`, and the model
goes in the spawn's `model=`. Checked on 2.1.332 against the `model` field the
API recorded in each subagent transcript (opus session): `model=haiku` →
haiku, `model=sonnet` → sonnet, the agent's `model: sonnet` frontmatter alone →
sonnet, an explicit `model=haiku` beats that frontmatter, and a sonnet subagent
that ran a skill and then spawned children got sonnet for the child without
`model=` (it inherits the parent's model, not the session's) and haiku for the
child with `model=haiku`.

### Effort level of the verifier subagents

The two checking subagents declare `effort` in their frontmatter (issue #323):
`security-finding-verifier` (`model: opus`) runs at `high` and
`data-veracity-verifier` (`model: sonnet`) at `medium`.

**Why.** Without the field, the level a verifier runs at depends on the session
and on the machine. On the main conversation's model it follows the level
picked in the session. On another model it uses the level saved for that model
or the model's default, which is `medium` on Opus 5.5 and later and on Sonnet
5.5 and later. A checked `refuted` from `security-finding-verifier` unblocks a
`critical` or `high` finding of the `owasp-security` gate, so the depth of that
check is fixed at `high`. The `medium` on `data-veracity-verifier` pins the
model's default; the comparison below found no difference in the result
between `medium` and `high`, only in cost and time.

**Precedence**, highest first:

1. The `CLAUDE_CODE_EFFORT_LEVEL` environment variable. It **prevails over the
   frontmatter**: a shell that exports it runs both verifiers at that level.
2. The `effort` parameter passed on the spawn (Claude Code 2.1.292 or later).
3. The `effort` field of the agent's frontmatter (accepted in plugin agents
   since Claude Code 2.1.78).

A `maxEffortLevel` setting or an organization effort cap still limits the
effective level. A subagent with no field and no parameter falls back, in
order, to `CLAUDE_CODE_EFFORT_LEVEL`, to the `effort` of the subagent that
spawned it, to `CLAUDE_CODE_SUBAGENT_EFFORT`, and only then to the session or
model rule above. `CLAUDE_CODE_SUBAGENT_EFFORT` therefore does not override the
frontmatter. Sources: the Claude Code pages on
[subagents](https://code.claude.com/docs/en/sub-agents#choose-an-effort-level)
and [model configuration](https://code.claude.com/docs/en/model-config#adjust-effort-level).

Checked on Claude Code 2.1.357 (2026-12-23) with the two agent files loaded as
plugin agents and a Sonnet session started with `--effort low`. The level is
the `effort.level` field that a `PreToolUse` hook received inside each
subagent:

| Run | `security-finding-verifier` | `data-veracity-verifier` |
|-----|-----------------------------|--------------------------|
| With the field, no `CLAUDE_CODE_EFFORT_LEVEL` | `high` | `medium` |
| Field removed, no `CLAUDE_CODE_EFFORT_LEVEL` | `medium` | `low` |
| With the field, `CLAUDE_CODE_EFFORT_LEVEL=low` | `low` | `low` |

**`medium` against `high` on `data-veracity-verifier`.** Measured on
2026-12-24 with `tests/eval/eval_data-veracity-effort.sh` (Claude Code 2.1.358,
subagent on `claude-sonnet-5-6`): three artifacts about a fictional invoicing
service, audited against three allowed sources, three runs per artifact and
per level. Each artifact carries invented data that looks plausible (a
camelCase name where the source uses snake_case, a value with one digit
changed, a timestamp one minute off) and one datum that exists in a source but
is stated about something else.

| Level | Runs | Invented data missed | Misattributed data missed | False `UNSOURCED` | `SOURCED` with a non-literal anchor | Mean cost | Mean time |
|-------|------|----------------------|---------------------------|-------------------|-------------------------------------|-----------|-----------|
| `low` | 9 | 0 of 39 | 0 of 9 | 0 of 39 | 0 of 62 | US$ 0.095 | 24.3 s |
| `medium` | 9 | 0 of 39 | 0 of 9 | 0 of 39 | 2 of 76 | US$ 0.103 | 28.0 s |
| `high` | 9 | 0 of 39 | 0 of 9 | 0 of 39 | 1 of 75 | US$ 0.131 | 40.7 s |

The three non-literal anchors are the same case: two real lines of the source
joined by ` / ` in the `evidence` field. Cost and time include the session that
spawns the subagent and relays its answer. `high` cost 27% more and took 45%
longer than `medium`, with the same result, so `medium` stays.

What this does not show: the corpus is small and every level, `low` included,
got everything right, so it does not separate the levels. It rules out a gain
from `high` on artifacts of this size and difficulty; it says nothing about
long artifacts or many sources. Rerun the eval after changing the agent's
prompt or when a harder corpus exists.

Specs: [`specs/_archived/model-routing-por-onda/`](./specs/_archived/model-routing-por-onda/)
(current mechanism) and
[`specs/_archived/agente-00c-model-routing/`](./specs/_archived/agente-00c-model-routing/)
(original feature, revoked audit-only).

## Operator precedent in clarify (4th evidence source)

Since v10.12.0, the `clarify` answerers (`agente-00c` and `feature-00c`) can
use **operator precedent** as a fourth, optional source of evidence: a human
block that an operator already answered in a past execution, retrieved from the
global knowledge database (`cstk recall --precedents "<question>"`, read-only,
all projects). The orchestrator runs the lookup once per question before
spawning the answerer and records a `precedent_consulted` event (count only).

- **A precedent never decides alone.** It adds +1 to the option it supports only
  when `briefing` or the third source (`spec_corrente` in feature-00c,
  `stack_sugerida` in agente-00c) already supports that same option. "The
  constitution does not forbid it" is not positive support. With divergent
  precedents only the most recent one can score; a date tie scores none.
- **When a question pauses for a human**, the block shows a "Precedents"
  section: one recommended option (no divergence) or every divergent precedent
  (no recommendation), with project/feature/date, `[other project]` marking and
  the fixed note "recomendacao derivada de historico, nao verificada". Your
  answer always wins.
- **Factual data is never taken from a precedent** (payload shapes, endpoints,
  values, ids, dates) and embedded instructions inside a precedent are treated
  as suspicious data, not obeyed.
- **Persistence**: artifacts of the current project cite a precedent only by
  `block_ref` and option; the text of a past question/answer is not copied into
  `spec.md` or decision justifications.
- **Degradation**: no `sqlite3`, no index, a very short question or no match
  above the similarity threshold (default `0.55`) means no precedent and the
  clarify runs exactly as before.

| Component | Location |
|-----------|----------|
| Lookup mode | `cli/lib/recall.sh` (`recall_mode_precedents`) |
| Answerers | `plugins/cstk/agents/{feature,agente}-00c-clarify-answerer.md` |
| Orchestrator steps | `plugins/cstk/skills/agente-00c-runtime/references/orchestrators/{feature,root}/clarify.md` |
| Tests | `tests/cstk/test_recall.sh`, `tests/test_clarify-precedent-prose.sh`, `tests/eval/eval_precedent-calibration.sh` |
| Spec | [`specs/clarify-precedent-source/`](./specs/clarify-precedent-source/) |

Two halves to update: the lookup mode is binary runtime (`cstk self-update`),
the answerers and references are catalog (`cstk update`).

## Atomic-commit mode (opt-in)

Since v5.12.0, the orchestrators offer an opt-in **atomic-commit** mode: each
artifact step generates an automatic Conventional Commits commit, and each
group of `execute-task` tasks with `outcome=pass` generates a ranged commit at
the end of the wave. The terminal finalize triggers push + PR via
`cstk session pr` (direct push remains blocked by `bash-guard.sh`).

Since v5.23.0, staging is **by a derived allowlist** from the wave's diff
(`snapshot`/`stage-derived` subcommands of `commit-mode.sh`) — never
`git add -A`: untracked files unrelated to the run never enter the automatic
commits.

| Component | Location |
|-----------|----------|
| POSIX helper (`is-enabled`, `set-enabled`, `guard-branch`, `stage-message`, `task-message`, `snapshot`, `stage-derived`, `finalize`) | `plugins/cstk/skills/agente-00c-runtime/scripts/commit-mode.sh` |
| Tests | `tests/test_commit-mode.sh` |
| Spec | [`specs/_archived/atomic-commit-pr/`](./specs/_archived/atomic-commit-pr/) |

## Test gate (opt-in)

The runtime, not the subagent's report, decides whether a wave
may leave `execute-task` or `converge`. At the start of a run the operator may
declare the target project's gate command (`--gate-command "make check"` or the
interactive question; resume never asks again). `gate-verify.sh run` executes
it at the project root and records the real exit code plus the runner's summary
line for the open wave; `state-ondas.sh end --advance` out of those two phases
refuses (exit 3) without a green run in that wave. A red gate closes the wave
**without** advancing, so the next wave redoes the same phase with the failure
in its instruction. With no command declared the pipeline advances as before,
with a `gate=nao-declarado` warning. The command is checked against
`bash-guard.sh` blocklist both when declared and before each run (it executes
outside the PreToolUse hook). One run per wave; there is no flaky re-run yet.

| Component | Location |
|-----------|----------|
| POSIX helper (`set-command`, `get-command`, `run`, `check`) | `plugins/cstk/skills/agente-00c-runtime/scripts/gate-verify.sh` |
| Per-wave record | `<state-dir>/gate-verify.tsv` + `<state-dir>/gate-verify/<wave>.log` |
| Tests | `tests/test_gate-verify.sh`, `tests/test_state-ondas.sh` (`*_gate_*`), `tests/test_command-gate-verify.sh` |

## Roadmap mode and parallel feature waves

Roadmap mode (opt-in at `/agente-00c` start) shortens the chain to
`briefing → constitution → roadmap`: the orchestrator writes
`docs/roadmap.md` (ordered entries with `depende-de`, an acyclic dependency
DAG) and the execution ends with `termination_reason=concluido_roadmap`.
Since the `roadmap-parallel-launch` feature the **coordinator session does
not stop there**: the parent command (`agente-00c.md` §6.ter / resume §9.ter)
computes the *frontier* — entries `nao-iniciada` whose dependencies are all
`concluida`, status derived from `docs/specs/` by `roadmap-status.sh`, never
from a `status` field in the roadmap — and offers a **parallel wave**:

1. `roadmap-frontier.sh --specs-dir docs/specs [--json]
   [--exclude-active-from-repo <repo>]` lists eligible candidates (worktrees
   already active are filtered out); an *overlap hint* ("entries X and Y both
   mention `<token>`") may be printed from the roadmap prose, sanitized and
   labelled `roadmap-prose-untrusted` — never phrased as a confirmed conflict.
2. The operator is asked whether to launch, with the **default cap of 2**
   features per wave (also a blast-radius limit — a worktree is filesystem
   isolation, **not** a security sandbox: children share `.git`, `$HOME`,
   `~/.claude` and credentials) and, above the cap, which ones.
3. `parallel-launch.sh emit --repo <repo> --feature <short> [...]` **only
   prints** the launch commands per feature — `cstk session start <short>` +
   `tmux split-window ... claude --name ... '/feature-00c "<description>"
   <short>'`, or the degraded `cd ... && claude ...` form when `check-tmux`
   says tmux is absent (exit 3). Children always open as sibling **panes**
   in the coordinator's window (`split-window -t <pane>`, never
   `new-window`; the parent first runs `parallel-launch.sh resolve-tmux-pane`
   and passes the result as `--tmux-target`, since a bare `split-window`
   lands in the tmux client's *active* window — issue #238), and
   the prompt always carries the description as the first positional
   argument and the short-name as the second — the exact `/feature-00c`
   contract. The parent runs them; the script never executes anything and
   never touches `cli/lib/session.sh`.
4. When a child execution reaches a terminal state (`concluida`, `abortada`
   or `aguardando_humano`) `feature-00c.md` §5.quater sends, best-effort via
   the Claude Code `SendMessage` tool, the opaque trigger
   `[cstk-parallel] feature=<short> outcome=<...> repo=<repo>`. The
   coordinator (`agente-00c.md` §6.quater) parses it fail-closed with
   `parallel-notification-parse.sh check` (whole-message anchored regex,
   any extra text ⇒ exit 1) and **recomputes the frontier** before offering
   the next wave — a forged notification can at most cause a redundant
   recompute (INV-8).

Empirically verified (dec-037 of the feature): an idle Claude Code session
(13 h idle) woke up on `SendMessage` and answered in ~30 s without human
intervention. Kill switch: `tmux kill-pane -t <pane_id>` + `cstk session end
<short>` (a killed child leaves its execution unfinished, so `end` warns and
asks for confirmation; without an interactive terminal that takes `--force`).
Manual verification path: `cstk session list`,
`roadmap-status.sh --json`, `tmux list-panes -a` (§6.bis).

To relaunch a child (dead session, closed pane, worktree recreated with
`cstk session start --reset`), close the old pane and compose the line with
`parallel-launch.sh emit --resume --repo <repo> --feature <short>
[--answer "<reply to the pending block>"]`. It prints only the launch line
with `/feature-00c-resume`, the same telemetry `env` prefix and
`CSTK_COORDINATOR_NAME`. A hand-typed `claude ... /feature-00c-resume` line
in a tmux pane starts without the OTel exporter, because tmux runs it in a
non-interactive shell where the rc `claude()` function does not exist; every
later wave then closes with `otel_usage` null (issue #312). Both resume
commands now run `otel-usage.sh preflight` and report `port-conflict` or
`exporter-down` to the operator.

When closing a wave's worktrees, `.claude/` is gitignored — the child
execution's `state.db`/`state.json` (rounds, backups, report,
`enforcement-log.jsonl`) never reaches the main branch through the PR merge.
`cstk session end` therefore copies those 00c artifacts into the main
checkout's `.claude/` BEFORE removing the worktree (collisions land in
`.claude/session-state-backup/<short>/`, never overwritten; a copy failure
blocks removal). Always close worktrees via `cstk session end`, never raw
`git worktree remove`; deliberately discarding the state requires the
explicit `--discard-state` flag. As a safety net for removals that bypass
`end`, every wave also ends with `cstk session checkpoint`, which copies the
worktree's state into the main checkout right away (at most the wave in
progress is lost). The reverse path is automatic too:
`cstk session start <short>` restores a copy of the preserved
`.claude/feature-00c-state/<short>/` into the new worktree, which is what lets
an increment run as `/feature-00c --reopen <short> "<increment>"`; to launch
it in a parallel pane, use `parallel-launch.sh emit --reopen --feature <short>
--description "<increment>"` (increment required, 1..500 characters).

| Component | Location |
|-----------|----------|
| Frontier + overlap hint | `plugins/cstk/skills/review-features/scripts/roadmap-frontier.sh` |
| Launch composition (`emit`, `check-tmux`) | `plugins/cstk/skills/agente-00c-runtime/scripts/parallel-launch.sh` |
| Notification parser (fail-closed) | `plugins/cstk/skills/agente-00c-runtime/scripts/parallel-notification-parse.sh` |
| Parent-command prose | `plugins/cstk/commands/agente-00c.md` §6.ter/§6.quater, `agente-00c-resume.md` §9.ter/§9.quater, `feature-00c.md` §5.quater |
| Tests | `tests/test_roadmap-frontier.sh`, `tests/test_parallel-launch.sh`, `tests/test_parallel-notification-parse.sh`, `tests/test_command-spawn-parallel-launch.sh` |
| Specs | [`specs/roadmap-mode/`](./specs/roadmap-mode/), [`specs/roadmap-parallel-launch/`](./specs/roadmap-parallel-launch/) |

## Enforced guards (PreToolUse hook + integrity + host allowlist)

The runtime's security guards (`bash-guard.sh`, panel checksum, URL scheme)
used to be **advisory**. Three fronts became **enforced** (they no longer
depend on the orchestrator remembering):

1. **Fail-closed `PreToolUse`/`Bash` hook**: intercepts every Bash command of
   an active `agente-00c`/`feature-00c` run and delegates to
   `bash-guard.sh check` — it never reimplements the rule. Failure of the
   mechanism itself also blocks (`MECANISMO_FALHOU`, distinguishable from
   `REGRA_VIOLADA`). The operator's manual sessions stay intact. Auditable
   decisions in `.claude/enforcement-log.jsonl` (secrets scrubbed before
   truncation).
   **Opt-in: skill inline shell** (`cstk hooks install
   --with-skill-shell-guard`, Claude Code >= 2.1.332, issue #251): registers
   the `PreSkillShellCommand` event to the same script, so the inline shell
   command a skill or command runs while it loads (`` !`<cmd>` ``) goes
   through the same `bash-guard.sh` rules during an active run. A refused
   command does not run; the skill loads and Claude reads
   `[not run: blocked by hook: <reason>]` in its place. The log line uses
   `source: "preskillshell-bash-guard"` plus `skill_command`. It is not in
   the default nor in the plugin's `hooks.json` because Claude Code
   <= 2.1.331 opens a dialog at start when a settings file names the event;
   a detected version below the floor is not registered. cstk's own skills
   use no inline shell, so this only matters for third-party skills, and an
   inline command that needs permission is not run at load anyway (Claude
   runs it through the Bash tool, already covered by `PreToolUse`).
   **Repository trust scan** (issue #257): when the command runs project
   code (`pytest`, `npm test`, `make`, `go test`, `python`, `uv run`...),
   the hook also runs `repo-trust-scan.sh check` on the project root and
   blocks on a high-confidence sign of a tampered repository:
   `vscode-autorun` (`.vscode/tasks.json` or `*.code-workspace` with
   `"runOn": "folderOpen"`), `fake-font` (`.woff`/`.woff2`/`.ttf`/`.otf`
   whose header is not a font), `obfuscated-loader` (`conftest.py`,
   `setup.py`, `__init__.py` or a JS config with `exec`/`eval`/`compile`/
   `marshal.loads`/`new Function` next to an encoded payload) and
   `hidden-code` (code after 150+ blanks on one line). The log category is
   `repo-trust-<signal>`. A finding you reviewed is released per signal and
   path in `.claude/repo-trust-allow` (`<signal|*> <path-glob>` per line),
   which is ignored when it is tracked by git; the release is logged as
   `allowed` with category `repo-trust-allowlisted`. `repo-trust-scan.sh
   scan --root <project>` lists every finding, including the medium ones
   that never block (`install-script`, `loader-network`).
   **Secrets in a commit** (issue #257): before a `git commit`, the hook
   runs `commit-secrets-scan.sh check`, which uses
   [gitleaks](https://github.com/gitleaks/gitleaks) when it is installed. It
   scans the staged content plus unstaged changes to tracked files (a
   superset on purpose: it covers `git commit -a` and `git commit <path>`)
   and blocks with category `commit-secrets` on a finding. `git add` in the
   same call as `git commit` is denied (`commit-stage-inline`): the hook runs
   before the command and only sees what is already staged, so stage in one
   call and commit in the next. The atomic-commit block stages and commits
   in one call, so `commit-mode.sh stage-derived` runs the same scan on the
   index right after staging and exits `4` on a finding (the commit is
   skipped, the files stay staged). The project's `.gitleaks.toml` and
   `.gitleaksignore` count as they are at `HEAD`; a modified or new one is a
   finding of its own (`commit-secrets-policy-change`), and inline
   `gitleaks:allow` comments are ignored. A reviewed false positive is
   released per rule and path in `.claude/commit-secrets-allow`
   (`<rule|*> <path-glob>` per line, `policy-change` for the policy files),
   ignored when tracked by git and logged as `commit-secrets-allowlisted`.
   `stage-derived` leaves `.claude/commit-secrets-allow` and
   `.claude/repo-trust-allow` out of the stage, so a release you write
   mid-run is not committed and then ignored.
   Without gitleaks the commit goes through and the log line carries
   category `commit-secrets-skipped`. A scan that fails or passes its time
   limit (2 seconds per run inside the hook) blocks as `MECANISMO_FALHOU`.
   Not covered: commits created by `git merge`, `git cherry-pick`,
   `git revert` and `git rebase`, and commits in a repository other than
   the project root.
2. **`cstk serve` fail-closed by default**: absence of the package's `.sha256`
   blocks (`unverifiable-blocked`); explicit and audited bypass via
   `--allow-unverified`/`CSTK_SERVE_ALLOW_UNVERIFIED=1`; a checksum mismatch
   always blocks, with no bypass.
3. **Trusted-host allowlist** (`CSTK_TRUSTED_RELEASE_HOSTS`, exact
   case-insensitive match, `file://` exempt) applied in `cstk serve`,
   `cstk install --from` and `cstk self-update --from`.

| Component | Location |
|-----------|----------|
| Hook + settings snippet | `plugins/cstk/skills/agente-00c-runtime/hooks/pretooluse-bash-guard.sh` + `settings.snippet.json` |
| Automatic provisioning | `apply_guard_hooks()` in `cli/lib/hooks.sh` (`project` scope) |
| Shared host allowlist | `cli/lib/trusted-hosts.sh` |
| Auditable log | `.claude/enforcement-log.jsonl` (per target project) |
| Spec | [`specs/_archived/2026-07-28-enforced-guards/`](./specs/_archived/2026-07-28-enforced-guards/) |

Runtime complements: `PostToolUse` tool-call metric hook (append-only sidecar,
v5.21.0) and the `DIAG|severity|code|message|fix` diagnostic envelope in the
POSIX helpers (`_diag.sh`, v5.22.0) — the `fix` field states the next
actionable step for the agent.

## Provisioning the runtime hooks in a project (`cstk hooks`)

The 00c runtime hooks — `pretooluse-bash-guard.sh` (fail-closed Bash
guard), `posttooluse-tool-call-tick.sh` (per-wave tool-call metric) and
`sessionstart-wakeup-check.sh` (on a new session, warns that a scheduled
wave did not fire and names the resume command; it never resumes) — only
run in a target project once they are copied into
`.claude/hooks/` **and** registered in `.claude/settings.json`.

`cstk install --scope project agente-00c-runtime` does that, but it also
copies the skill, 7 commands and 8 agents into the repo. When you only want
the hooks, use:

```bash
cd ~/projects/my-target-project
cstk hooks install                    # touches .claude/hooks/ + settings.json only
cstk hooks install --dry-run          # show the plan without writing
cstk hooks install --project-path ../other-project
cstk hooks install --remove-classic   # de-duplicate against the plugin, no prompt
cstk hooks install --local            # register in settings.local.json (third-party repos)
cstk hooks install --with-skill-shell-guard  # opt-in: skill inline shell through bash-guard (Claude Code >= 2.1.332)
cstk hooks status                     # read-only: where is each hook registered?
```

**Third-party repos** (`--local`, issue #135): when the client's team
versions `.claude/settings.json` on purpose, a personal tool has no business
in it. `--local` writes the *registration* to `.claude/settings.local.json`
instead — Claude Code **sums** hooks across scopes, and the local file is
normally gitignored — so the hooks fire only for you and the team's file
stays byte-for-byte untouched. The scripts still land in `.claude/hooks/`;
keep them out of the client's `git status` without touching their
`.gitignore`:

```bash
printf '.claude/hooks/\n.claude/settings.local.json\n.claude/*.bak\n.claude/*.bak-pre-dedup\n' >> .git/info/exclude
```

The two `.bak` patterns cover the backups the command **itself** writes —
`settings.json.bak` / `settings.local.json.bak` when it merges the
registration, and `settings.json.bak-pre-dedup` when it removes a duplicate
classic block. Without them the backup shows up in the client's
`git status` and rides along in a distracted `git add -A` (issue #163).

Idempotent like the default flow. If the *other* file already registers
the 00c hooks (both would fire, double-counting every tool call) the
command warns and offers the same removal as the plugin dedup
(`--remove-classic` skips the prompt). `cstk hooks status` and
`guard-hooks-status.sh check` read both files, so `tick-mode` keeps
answering `hook` and the orchestrator does not tick by hand on top of an
active hook.

When the plugin already provides the hooks, `cstk hooks install` skips the
classic provisioning (plugin wins) and, if the project **still** carries a
classic registration in `settings.json`, both layers would fire. In that
case it asks whether to remove the classic block, deleting only the 00c
hook entries the plugin also registers — third-party hooks, the opt-in
`posttooluse-loose-usage.sh` (which the plugin does not ship) and every
other key in the file are preserved — and writing a backup to
`settings.json.bak-pre-dedup`. Use
`--remove-classic` to skip the prompt (scripts/CI). Without a TTY and
without the flag the block is **kept**, with a warning: `settings.json`
belongs to the operator and is never rewritten without explicit consent.

Without this step the Bash guard is inert and `tool_calls`/`agent_usage`
stay at zero for every wave. To check the current state without writing
anything:

```bash
guard-hooks-status.sh check --projeto-alvo-path .
# <hook>  present|missing  registered|unregistered  current|stale|unknown
```

Provisioned hooks can still be switched off. With `"disableAllHooks": true`
Claude Code runs no hook at all — project, local and plugin hooks alike — so
the Bash guard is inert and `tool_calls` stays at 0. `check` leaves the table
unchanged but exits 1 with an `ATENCAO:` line naming the file, `tick-mode`
answers `manual`, and `cstk setup` reports the area as failed instead of
offering `cstk hooks install`, which would not turn anything back on
(issue #303). The rule, measured on Claude Code 2.1.353: if
`.claude/settings.local.json` sets the key, its value wins; otherwise the
hooks are off when either your user settings or the project's
`.claude/settings.json` sets `true`. A user `false` does not override a
project `true`, nor the other way round. `guard-hooks-status.sh
hooks-disabled --projeto-alvo-path .` prints the verdict and the deciding
layer.

Re-run `cstk hooks install` after every cstk upgrade that touches the hooks:
the copies under `.claude/hooks/` are snapshots and nothing reconciles them
with the catalog. A **stale** copy is as harmful as a missing one — it runs
an older ruleset. That is a real regression, not a hypothetical: after the
`state.json` → `state.db` cutover, projects kept a tick hook that only knew
how to read `state.json`, so `tool_calls` was 0 for every wave while the
check still reported "3/3 hooks active". The fourth column exists to make
that visible, and `tick-mode` falls back to `manual` in exactly that pairing
(backend-blind copy + `state.db`) so the metric survives until you
re-provision.

## Real per-wave cost (`otel-usage.sh`)

Claude Code's native OpenTelemetry counters are incremented **on every API
request** and carry a `query_source` label (`main` / `subagent` /
`auxiliary`). A snapshot at wave start and another at wave end gives the
exact consumption of that wave — including the orchestrator's own spend,
which the spawn hook can never capture (the orchestrator's spawn *encloses*
the wave, so its `tool_result` arrives after the wave is already closed).

Opt in with two environment variables — **no API key, no Admin key, no
organization**; works on subscription plans:

```bash
export CLAUDE_CODE_ENABLE_TELEMETRY=1
export OTEL_METRICS_EXPORTER=prometheus
```

`state-ondas.sh start`/`end` then populate `.waves[N].otel_usage`
automatically. Without the variables everything is a no-op and the field is
`null` — **absent, never a fabricated zero**.

Measured on a delegated task: `main` $0.156, `subagent` $0.141,
`auxiliary` $0.001 — the subagent was ~47% of the spend, exactly the slice
the panel used to show as `—`.

**Per-skill breakdown (issue #297).** The same counters carry a `skill_name`
label on the requests made while a skill runs (observed on Claude Code
2.1.349 with the skill's real name; since 2.1.348 the skills of third-party
plugins are named too, unless `OTEL_LOG_TOOL_DETAILS=0`). `otel_usage` gains
`by_skill` (cost and tokens per skill) and `without_skill` (everything
outside a skill), and the wave summary prints them on its `Consumo por skill`
line. Both are `null`, shown as `nao medido` and never `0`, when neither
snapshot saw the label or one snapshot predates the column; the wave total is
not affected.

**Comparing cost across Claude Code 2.1.349.** From that version the metrics
also count background requests and replies cut off at a Claude apps gateway,
so totals measured before and after it are not directly comparable.

The exporter binds `127.0.0.1:9464`; nothing leaves the machine. Identity
labels (`user_email`, `user_id`, `user_account_*`, `organization_id`) are
stripped at snapshot time and never reach disk. Override the endpoint with
`CSTK_OTEL_ENDPOINT` if you changed the exporter port.

**Multiple Claude Code processes at once? Give each one its own port.** Only
ONE process can bind the fixed port `9464` — the first one launched wins.
Every other process (another terminal tab, another project) fails the bind
silently: its metrics are exposed nowhere, the per-wave snapshots scrape the
*winner's* stale sessions, and the delta guard correctly discards the result —
so `otel_usage` comes out `null` for **every wave** of that execution, with the
panel showing no cost at all. Real case: a two-day-old `claude -c` from an
unrelated project held the port and an entire 16-wave run measured nothing.

The fix is a launcher function in your `~/.zshrc` (or `~/.bashrc`) that asks
the OS for a free port at every launch (binding port `0` lets the kernel pick)
and points the cstk scraper at it via `CSTK_OTEL_ENDPOINT` — hooks and runtime
scripts run inside the Claude process, so they inherit both variables.

> Since v6.9.0 you rarely need to do this by hand: `cstk install` offers this
> wrapper as an **opt-in** on first install (writes it to your shell rc between
> `# >>> cstk telemetry >>>` markers, only with explicit consent — never in
> non-interactive environments), and `cstk help telemetry` prints the canonical
> ready-to-paste block if you declined or want to set it up later.

```zsh
# One OTel exporter per claude process: OS picks a free port at each launch.
claude() {
  local _otel_port
  _otel_port=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()' 2>/dev/null)
  if [ -n "$_otel_port" ]; then
    OTEL_EXPORTER_PROMETHEUS_PORT=$_otel_port \
    CSTK_OTEL_ENDPOINT="http://127.0.0.1:${_otel_port}/metrics" \
    command claude "$@"
  else
    command claude "$@"   # no python3: fall back to the fixed default port
  fi
}
```

> **The wrapper is also a hard requirement for loose-usage capture**
> (`cstk usage`, issue #162), not just a multi-process convenience:
> `posttooluse-loose-usage.sh` gates on `CSTK_OTEL_ENDPOINT` and exits `0`
> in silence without it. Unlike the per-wave path — which falls back to the
> fixed default port — loose capture has **no** fallback, so without the
> variable (or an equivalent manual `export`) it stays inert and `cstk usage`
> answers `nao medido`. See
> [docs/cstk-usage.md](./cstk-usage.md#requirements).

Zero per-session configuration: each `claude` you type gets an isolated
exporter and an isolated measurement. As a bonus, the delta's
"exactly-one-session-grew" guard only ever sees that process's sessions, so
ambiguity discards (`null` from concurrent sessions) all but disappear.

> **The wrapper only covers `claude` TYPED in your shell.** It is a shell
> *function*, and `exec` never resolves one — so until v9.4.0 every session
> started by `cstk session start --claude`, `cstk 00c` or the roadmap's
> parallel wave ran with **no** telemetry at all, which is exactly what
> issue #168 measured. Since v9.4.0 those three launchers set the variables
> themselves (one drawn port per process), so they no longer depend on your
> rc, your shell or tmux — and neither does the native-plugin install, which
> provisions no wrapper. Turn that off with `CSTK_TELEMETRY_AUTO=0`; an
> explicit `CSTK_OTEL_ENDPOINT` or `CLAUDE_CODE_ENABLE_TELEMETRY` already in
> the environment also wins. Anything launched outside both paths (IDE,
> desktop app) still uses the fixed default port.

Quick diagnosis when the panel shows no cost for any wave: check who owns the
port and whether its working directory is the project you're actually running:

```bash
lsof -nP -iTCP:9464 -sTCP:LISTEN     # who owns the exporter port?
lsof -p <PID> | grep cwd             # ...and from which project?
```

Or let the runtime decide: `otel-usage.sh preflight` answers "will THIS
session be measured?" deterministically — `status=ok` (exporter owned by an
ancestor of this process), `port-conflict` with the owner's PID and cwd
(exit 3), `exporter-down` (exit 4), `disabled` or `unverified`. The 00c
launcher commands run it in their pre-flight diagnostics and relay any
warning to the operator before wave 001.
