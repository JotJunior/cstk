**English** · [Português (pt-BR)](./README.pt-BR.md)

# cstk

**Autonomous software engineering with an audit trail.** Specs in, verified
code out: persistent state, bounded decisions, execution in waves, measured
cost. Runs on [Claude Code](https://claude.ai/code) and on the Codex CLI.

[![Latest Release](https://img.shields.io/github/v/release/JotJunior/cstk?label=latest%20release&color=blue)](https://github.com/JotJunior/cstk/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](./LICENSE)
[![SemVer](https://img.shields.io/badge/versioning-SemVer-orange.svg)](./CHANGELOG.md)
[![Docs Site](https://img.shields.io/badge/docs-jotjunior.github.io/cstk-blue?logo=readthedocs)](https://jotjunior.github.io/cstk/)
[![Publish Site](https://github.com/JotJunior/cstk/actions/workflows/publish-site.yml/badge.svg?branch=main)](https://github.com/JotJunior/cstk/actions/workflows/publish-site.yml)

```text
                        ██   ██
                      ██   ██     ██████╗ ███████╗████████╗██╗  ██╗
   ▄██████▄   ▄████▄ ▄███████▄   ██╔════╝ ██╔════╝╚══██╔══╝██║ ██╔╝
  ██████████▄▄██████ ████  ███   ██║      ███████╗   ██║   █████╔╝
  ▀████████▀  ▀████▀ █████████   ██║      ╚════██║   ██║   ██╔═██╗
    ▀▀▀▀▀▀    ▄████▄  ▀▀▀▀ ▀▀▀   ╚██████╗ ███████║   ██║   ██║  ██╗
            ▄█▀▄█▀ ▀█▄            ╚═════╝ ╚══════╝   ╚═╝   ╚═╝  ╚═╝
          ▄█▀ ▄█▀    ▀█▄
```

What ships:

- a **Spec-Driven Development pipeline** (briefing → review-features) as
  skills you can also use one at a time;
- **autonomous orchestrators** (`/agente-00c`, `/feature-00c`) that run the
  pipeline end to end and pause only on real blockers;
- a **persistent state runtime** with formal resume and abort;
- **cross-feature memory**, **per-wave model routing** and **enforced guard
  hooks**;
- a **local metrics panel** where every number is measured, never estimated.

> Maintained by a single person and optimized first for the maintainer's
> workflow (Go microservices). Skills, hooks and CLI are general-purpose. The
> autonomous orchestrator is in production use (this repository's own
> features are built with it), but its interface may still change between
> major versions.

![cstk panel — execution detail: 16-wave timeline with stage, tool calls, tokens, wallclock and real cost per wave, decisions by score and most-invoked skills](./docs/screenshots/panel-exec.png)

*An autonomous `agente-00c` run in the web panel: per-wave timeline with real
cost, decision scores and invoked skills.*

## Start here

| Track | For whom | Where to go |
|-------|----------|-------------|
| **Basic** | Day-to-day productivity: specify, review, fix, document with a few skills | This section + [Global Skills](#global-skills) |
| **Advanced** | The autonomous orchestrator running the whole SDD pipeline | [Advanced track](#advanced-track-autonomous-orchestrator) |

```bash
# Install the CLI, then the default catalog (once per machine)
curl -fsSL https://github.com/JotJunior/cstk/releases/latest/download/install.sh | sh
cstk install
```

Then open Claude Code in your project and describe the intent in natural
language; the matching skill is invoked by context:

```text
"especifica essa feature: ..."    → specify         (idea → spec)
"revisa a segurança desse código" → owasp-security
"corrige esse bug: ..."           → bugfix          (multi-layer investigation)
"me aconselhe sobre esse plano"   → advisor         (strategic critique)
```

**Cost and token capture** needs two environment variables — no API key, no
Admin key, no organization; works on subscription plans:

```bash
export CLAUDE_CODE_ENABLE_TELEMETRY=1
export OTEL_METRICS_EXPORTER=prometheus
```

Every orchestrator wave then records its real cost and tokens in
`.waves[N].otel_usage`; without them the field stays `null`, never a
fabricated zero. Nothing leaves the machine. When running more than one
Claude Code process at a time, see
[Real per-wave cost](./docs/agente-00c.md#real-per-wave-cost-otel-usagesh)
for the per-process port launcher.

## Screenshots

| | |
|---|---|
| ![Panel overview: plan quota, real cost, subagent tokens, active projects, running executions, model mix](./docs/screenshots/panel-home.png) *Panel overview (`cstk serve`): plan quota, real cost, running executions, model mix.* | ![Per-execution task list with outcome, tests and lint per task](./docs/screenshots/panel-tasks.png) *Tasks of an execution: outcome, tests and lint per task.* |
| ![cstk recall searching the cross-project knowledge base from the terminal](./docs/screenshots/cstk-recall.png) *`cstk recall`: full-text memory across past executions, with provenance.* | ![The review-features skill generating a feature portfolio report inside Claude Code](./docs/screenshots/cstk-review-features.png) *`review-features`: cross-feature portfolio report.* |
| ![cstk doctor reporting the installed catalog in sync, 32 OK, zero drift](./docs/screenshots/cstk-doctor.png) *`cstk doctor`: installed catalog audited against the manifest.* | |

## Structure

```
├── plugins/
│   ├── cstk/                 # Default plugin: 25 global skills, 7 commands, agents,
│   │                         # guard hooks and the cstk-state MCP server
│   ├── cstk-language-go/     # Go profile: skills + hooks (docs/go-toolkit.md)
│   └── cstk-jira/            # Jira Cloud integration: 3 skills + 2 hooks
├── .claude-plugin/marketplace.json   # Marketplace manifest (3 entries)
├── cli/                      # cstk binary + POSIX libs (not shipped by the plugin)
└── docs/                     # Topic documentation (index below)
```

Installed via the `cstk` CLI, the catalog lands in `~/.claude/skills/`,
`~/.claude/commands/` and `~/.claude/agents/`; installed as a Claude Code
plugin, it lives under the harness's own install path.

### Anatomy of a skill

Each skill is a folder with a `SKILL.md` entry point and, when needed,
subfolders loaded on demand, so the model pays only for the context it uses:

```
skills/<name>/
├── SKILL.md       # When to invoke, rules, gotchas
├── templates/     # Fill-in templates
├── examples/      # Concrete cases (good.md vs bad.md)
├── references/    # Supporting documentation
├── scripts/       # Deterministic POSIX scripts
└── config.json    # Per-project configuration (optional)
```

## Global Skills

Skills in `plugins/cstk/skills/`, independent of language or framework. Two
are internal: `agente-00c-runtime` (the orchestrators' POSIX runtime) and
`model-selector` (the model-routing heuristic).

### SDD Pipeline (Spec-Driven Development)

Recommended sequence from discovery to implementation; flow and shortcuts in
[docs/sdd-pipeline.md](./docs/sdd-pipeline.md).

| Skill | Trigger | Description |
|-------|---------|-------------|
| **cstk-init** | "cstk-init", "adotar o cstk neste projeto" | Adopts cstk in an existing project: creates or reviews briefing and constitution and registers existing features as reconstructed specs; every fact cites its source |
| **cstk-index** | "cstk-index", "documentation index" | Generates or verifies `docs/README.md`, the index of features and of the toolkit catalog |
| **briefing** | "briefing", "discovery", "novo projeto" | Structured discovery interview (vision, users, constraints, stack) |
| **constitution** | "constitution", "princípios do projeto" | Immutable governance principles |
| **specify** | "specify", "criar spec", "nova feature" | Natural description → feature spec (stories, requirements, success criteria) |
| **clarify** | "clarify", "resolver ambiguidades" | Resolves spec ambiguities (max 5 questions) |
| **plan** | "plan", "plano técnico" | Implementation plan: research, data model, contracts |
| **checklist** | "checklist", "quality gate" | Validates requirement quality; gaps become tasks |
| **create-tasks** | "criar tarefas", "criar backlog" | Task backlog by phases, with dependencies and criticality |
| **execute-task** | "executar tarefa", "execute task" | Executes a task through the mandatory 9-step workflow |
| **converge** | "converge", "o código bate com a spec?" | Reconciles spec/plan/tasks against the current code; gaps become a new task phase |
| **review-task** | "revisar tarefas", "status das tarefas" | Status report with progress and recommendations |

`analyze` is not a sequential step: it is a read-only cross-check of
spec/plan/tasks/constitution, usable from `create-tasks` onward.

### Complementary Skills

| Skill | Trigger | Description |
|-------|---------|-------------|
| **advisor** | "me aconselhe", "análise estratégica" | Blunt strategic critique with an action plan |
| **analyze** | "analyze", "analisar consistência" | Read-only cross-artifact consistency analysis |
| **bugfix** | "bugfix", "fix bug", "debug" | Multi-layer bug-fixing protocol |
| **e2e-integration-flow** | "e2e", "playwright", "validar fluxo completo" | Full-stack E2E tests (UI → API → database → queue → side effects) |
| **apply-insights** | "aplicar insights", "melhorar claude.md" | Applies your usage-insights playbook (from Claude Code's `/insights`) to CLAUDE.md, hooks and workflows |
| **presentation** | "apresentação do projeto", "deck executivo" | Offline HTML deck (slides, report, PDF) of the project story from the SDD docs |
| **reconcile-docs** | "a spec ficou desatualizada", "sincronizar docs com o código" | Updates feature docs to match the current code; never changes code |
| **owasp-security** | "security review", "OWASP" | Checklist-guided security review (OWASP Top 10:2025, ASVS 5.0, LLM/Agentic, NIST, OAuth 2.1); not a replacement for an audit or pentest |
| **review-features** | "status global", "comparar features" | Cross-feature portfolio report (archive/abandon/prioritize) |
| **validate-documentation** | "validar documentação", "verificar UC" | Validates a document against structural standards |
| **validate-docs-rendered** | "validar renderização", "verificar diagramas" | Validates that Markdown renders (Mermaid, links, frontmatter, tables) |

## Advanced track (autonomous orchestrator)

`/agente-00c` drives the whole SDD pipeline over a target project, pausing only
on real blockers; `/feature-00c` does the same for one feature of an existing
project, and `--reopen` adds an increment to a finished feature as a new,
immutable round. Supporting subsystems: per-wave model routing, opt-in
atomic commits, fail-closed guard hooks, parallel sessions in worktrees,
roadmap mode with parallel feature waves, and cross-feature memory consulted
before deciding.

| Topic | Document |
|-------|----------|
| Orchestrators, model routing, atomic commits, guards, per-wave cost | [docs/agente-00c.md](./docs/agente-00c.md) |
| Parallel sessions (`cstk session`) | [docs/cstk-session.md](./docs/cstk-session.md) |
| Roadmap mode and parallel feature waves | [docs/agente-00c.md](./docs/agente-00c.md#roadmap-mode-and-parallel-feature-waves) |
| Knowledge memory (`cstk recall`) | [docs/cstk-recall.md](./docs/cstk-recall.md) |
| Loose usage and plan usage (`cstk usage`, `cstk plan-usage`) | [docs/cstk-usage.md](./docs/cstk-usage.md) |
| Web metrics panel (`cstk serve`) | [docs/cstk-serve.md](./docs/cstk-serve.md) |

<!-- --8<-- [start:install-section] -->
## Installation

### Via cstk CLI (recommended)

`cstk` is a POSIX shell CLI that downloads, verifies (SHA-256), installs and
updates the catalog without cloning the repository.

```bash
curl -fsSL https://github.com/JotJunior/cstk/releases/latest/download/install.sh | sh

cstk install                         # 'sdd' profile into ~/.claude/skills/
cstk install --profile all           # every skill (see profiles below)
cstk install advisor bugfix          # cherry-pick by name
cstk install --scope project ...     # into ./.claude/ instead of ~/.claude/
cstk install --cli=codex             # Codex workflows, MCP and hooks
cstk update                          # new releases, preserving local edits
cstk doctor                          # drift between manifest and disk
cstk self-update                     # the cstk binary and cli/lib
```

`install` and `update` touch only the catalog (skills, commands, agents in
`~/.claude/`); the runtime (`cli/lib/*.sh` and the binary) updates only via
`cstk self-update`. `cstk install --interactive` offers a numbered selector,
and `--dry-run` previews `install` and `update`. Codex details: [adapters/codex/README.md](adapters/codex/README.md).

### Via Claude Code plugin (no binary)

```text
/plugin marketplace add JotJunior/cstk
/plugin install cstk@cstk
/plugin install cstk-language-go@cstk   # optional, Go projects
/plugin install cstk-jira@cstk          # optional, Jira Cloud
```

Skills, commands, guard hooks and the `cstk-state` MCP server activate on the
next session, with no per-project step. The plugin does **not** install the
`cstk` binary, so `recall`, `usage`, `mcp`, `session`, `serve` and
`self-update` still need the CLI.

| | `cstk` CLI | Plugin |
|---|---|---|
| Install | bootstrap one-liner + `cstk install` | `/plugin marketplace add` + `/plugin install` |
| `cstk` binary | Yes | No |
| Guard hooks | `cstk hooks install` per project | Automatic |
| Integrity | SHA-256, fail-closed, fixed trusted-host allowlist | Commit pin recorded by the harness + install dialog |
| Updates | `cstk update` | `claude plugin marketplace update` + `claude plugin update`, then restart |

Both paths can be used together: `cstk doctor` and `cstk hooks install`
detect the plugin and avoid registering the guard hooks twice.

### Runtime hooks per project (`cstk hooks`)

With the CLI path, the 00c runtime hooks (Bash guard, tool-call metric,
missed-wave notice) run in a project only after `cstk hooks install` copies
and registers them there. Re-run it after upgrades that touch the hooks.

```bash
cstk hooks install            # .claude/hooks/ + .claude/settings.json
cstk hooks install --local    # register in settings.local.json (third-party repos)
cstk hooks status             # where each hook is registered
```

Options, plugin de-duplication, stale copies and `disableAllHooks`:
[docs/agente-00c.md](./docs/agente-00c.md#provisioning-the-runtime-hooks-in-a-project-cstk-hooks).

### Jira Cloud integration (`cstk-jira`)

Plugin-only (`/plugin install cstk-jira@cstk`). Converts a documented feature
(`spec.md` + `tasks.md`) into an Epic with Task/Sub-task children, keeps a
board per project and syncs status during autonomous executions.

| Skill | Trigger | Description |
|-------|---------|-------------|
| **jira-setup** | "jira-setup", "configurar jira" | One-time setup: site, project key, credential, mappings, board |
| **jira-convert** | "jira-convert", "converter para jira" | Feature → Epic/Task/Sub-task; re-runnable, creates only what is missing |
| **jira-sync** | "jira-sync", "status do jira" | Sync queue, conflicts and orphan cards |

Optional behaviors, each configurable: Fix Version per round or release,
`phase-<N>` labels, dependency links from the backlog, project creation only
behind a human gate, and one config shared across git worktrees. Its hooks
drain task outcomes into Jira and block destructive Jira MCP calls. Requires
`jq` and an HTTP client; the API token lives outside the repository in
`${XDG_CONFIG_HOME:-$HOME/.config}/cstk-jira/credentials` (`0600`). Details:
[docs/specs/cstk-jira/quickstart.md](docs/specs/cstk-jira/quickstart.md).

### Plan usage gauge (`cstk statusline`)

`cstk statusline install` captures the `/usage` plan gauge (five-hour and
seven-day limits) from the statusline payload into the local knowledge base;
`cstk plan-usage` reads it. Opt-in, 100% local, and an existing statusline
command is preserved. Details in [docs/cstk-usage.md](./docs/cstk-usage.md).

More: [`cli/README.md`](./cli/README.md) (technical overview and release
process). Copying `plugins/cstk/skills/` by hand still works but tracks no
versions and detects no drift.
<!-- --8<-- [end:install-section] -->

<!-- --8<-- [start:profiles-section] -->
### Installation profiles

| Profile | Content | Typical use |
|--------|----------|------------|
| `sdd` | 19 skills: the SDD pipeline (briefing → review-features), internal runtime, model-selector, the orchestrators' 4 quality gates, `cstk-init` and `cstk-index` | Default global installation |
| `complementary` | 13 independent skills (advisor, bugfix, e2e-integration-flow, etc.) | Complements the SDD pipeline |
| `all` | All 32 skills (sdd + complementary + language-go) | Full installation |
| `language-go` | Go-specific skills + hooks (hooks only in `--scope project`) | Go projects |

Default profile: `sdd`. Details in `cstk install --help`.
<!-- --8<-- [end:profiles-section] -->

## Documentation by topic

| Topic | Document |
|-------|----------|
| SDD pipeline: flow, when to use each skill, living specs | [docs/sdd-pipeline.md](./docs/sdd-pipeline.md) |
| Autonomous orchestrators (agente-00c / feature-00c) | [docs/agente-00c.md](./docs/agente-00c.md) |
| Parallel sessions (`cstk session`) | [docs/cstk-session.md](./docs/cstk-session.md) |
| Knowledge memory (`cstk recall`) | [docs/cstk-recall.md](./docs/cstk-recall.md) |
| Usage tracking (`cstk usage`) | [docs/cstk-usage.md](./docs/cstk-usage.md) |
| Web panel (`cstk serve`) | [docs/cstk-serve.md](./docs/cstk-serve.md) |
| Go skills and hooks | [docs/go-toolkit.md](./docs/go-toolkit.md) |
| Jira Cloud integration | [docs/specs/cstk-jira/quickstart.md](docs/specs/cstk-jira/quickstart.md) |
| Naming conventions | [docs/conventions.md](./docs/conventions.md) |
| Browsable manual | [jotjunior.github.io/cstk](https://jotjunior.github.io/cstk/) |

## Security

cstk ships hooks that intercept tool calls, a Bash guard that is fail-closed
only during autonomous 00c executions, and a CLI that refuses unverified
release downloads. Nothing cstk records leaves your machine. Details and how
to report a vulnerability: [SECURITY.md](./SECURITY.md).

## Contributing

Contributions are welcome; see [CONTRIBUTING.md](./CONTRIBUTING.md). Skills
published here must stay generic (no specific clients, companies or
projects). In short, for a new skill:

1. Follow the [anatomy of a skill](#anatomy-of-a-skill): a lean `SKILL.md`,
   heavy content in subfolders.
2. Write the `description` as a trigger condition, not a summary, and
   document the gotchas.
3. Use POSIX sh for deterministic steps; every new `.sh` needs a
   `tests/test_<name>.sh`.
4. Test it in Claude Code before submitting.

## Versioning, credits and license

[Semantic Versioning](https://semver.org/); history in
[CHANGELOG.md](./CHANGELOG.md).

Part of the SDD pipeline is adapted from
[GitHub Spec Kit](https://github.com/github/spec-kit) (MIT); the living-specs
model was inspired by [OpenSpec](https://github.com/Fission-AI/OpenSpec), and
other skills by [obra/superpowers](https://github.com/obra/superpowers).
Notices in [THIRD-PARTY-NOTICES.md](./THIRD-PARTY-NOTICES.md).

MIT license; see [LICENSE](./LICENSE).
