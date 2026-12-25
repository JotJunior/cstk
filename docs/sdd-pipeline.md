**English** · [Português (pt-BR)](./sdd-pipeline.pt-BR.md)

# SDD Pipeline (Spec-Driven Development)

> Topic document from the [README](../README.md). Condensed skill catalog in
> the [Global Skills](../README.md#global-skills) section.

The SDD pipeline is the recommended sequence to take an idea from discovery all
the way to implementation. Each skill consumes the previous one's artifacts and
feeds the next.

```text
 ┌──────────────┐
 │  DISCOVERY   │
 └──────┬───────┘
        │
   ① briefing          Discovery interview → docs/briefing.md
        │                Gathers vision, users, scope, constraints and stack.
        │                Asks ONE question at a time (max 10).
        ▼
   ② constitution      Briefing → docs/constitution.md
        │                Defines MUST/SHOULD principles that govern every decision.
        │                Validated against existing artifacts (propagation).
        ▼
 ┌──────────────┐
 │ SPECIFICATION│
 └──────┬───────┘
        │
   ③ specify            Natural description → docs/specs/{feature}/spec.md
        │                Produces prioritized user stories, functional requirements,
        │                acceptance criteria and measurable success criteria.
        │                Focus on WHAT and WHY — never on HOW.
        │                Deterministic gate: every requirement needs >=1 scenario
        │                (requirement-coverage.sh, v5.22.0). Optional
        │                "## Delta Requirements" section declares the delta to apply
        │                to the living-specs corpus at archive time (v5.23.0).
        ▼
   ④ clarify            Spec → Refined spec (in-place)
        │                Scans for ambiguities by taxonomy (10 categories).
        │                Asks max 5 questions with options and a recommendation.
        │                Integrates answers directly into the spec.
        ▼
 ┌──────────────┐
 │   PLANNING   │
 └──────┬───────┘
        │
   ⑤ plan              Spec → docs/specs/{feature}/plan.md + research.md + data-model.md
        │                Researches technologies, defines the data model,
        │                API contracts and test scenarios.
        │                Validates against the constitution (mandatory gate).
        ▼
   ⑥ checklist          Plan + Spec → docs/specs/{feature}/checklists/{domain}.md
        │                "Unit Tests for English" — validates requirement QUALITY,
        │                not the implementation. Domains: ux, api, security, performance.
        │                Items with owner {auto}/{humano}; open gaps become
        │                tasks in create-tasks (gap → action loop).
        ▼
 ┌──────────────┐
 │IMPLEMENTATION│
 └──────┬───────┘
        │
   ⑦ create-tasks      Plan → Task backlog structured by phases
        │                Tasks with IDs, criticality and dependency matrix.
        ▼
   ⑧ execute-task      Task → Implemented code (9-step workflow)
        │                Analysis → Localization → Planning → Implementation →
        │                Tests → Validation → Lint → Conclusion → Update.
        ▼
   ⑨ converge          Spec + Plan + Tasks + real code → Reconciliation report
        │                Reconciles documented intent against the current code
        │                state; appends actionable gaps as a new task phase.
        ▼
   ⑩ review-task       Tasks → Status report with metrics and next actions
```

> `analyze` is not a numbered sequential step — it is a **read-only lateral
> cross-check** (spec/plan/tasks/constitution consistency) usable at any point
> after `create-tasks`, the same way `CONTRIBUTING.md` diagrams it
> (`analyze -. read-only cross-check .-> specify`).

## When to use each skill

| Moment | Skill | Input | Output |
|--------|-------|-------|--------|
| Existing project adopting the cstk | `cstk-init` | The existing project (code, docs, config) | `briefing.md`, `constitution.md` and, if accepted, reconstructed specs |
| New project or large feature | `briefing` | Interactive conversation | `briefing.md` |
| After briefing | `constitution` | Briefing + context | `constitution.md` |
| New feature | `specify` | Natural-language description | `spec.md` |
| Spec with open questions | `clarify` | Existing `spec.md` | Updated `spec.md` |
| Spec ready | `plan` | `spec.md` | `plan.md`, `data-model.md`, `contracts/` |
| Before implementing | `checklist` | Spec + Plan | `checklists/{domain}.md` |
| Plan ready | `create-tasks` | `plan.md` | Structured backlog |
| Tasks created | `analyze` | All artifacts | Consistency report |
| Specific task | `execute-task` | Task ID | Code + report |
| Implementation "done" | `converge` | Spec + Plan + Tasks + real code | Actionable gaps as a new task phase |
| Tracking | `review-task` | Tasks file | Progress report |

## Shortcuts — you don't always need the full pipeline

- **Simple feature**: `specify` → `plan` → `create-tasks` → `execute-task`
- **Bug fix**: `bugfix` (standalone skill, no pipeline required)
- **Existing project adopting the cstk**: `cstk-init` — inventories what the project already has, creates or reviews `docs/briefing.md` and `docs/constitution.md` (asking only what the project does not answer) and, if you accept, registers the existing features as reconstructed specs; from there the pipeline continues with `clarify`/`plan`/`create-tasks` on those specs
- **Navigable index of `docs/`**: `cstk-index` — generates `docs/README.md` with every feature (summary, task progress, artifact links) and a catalog of skills, commands and agents; the orchestrators regenerate it when an autonomous run finishes successfully (best-effort, no automatic commit)
- **Existing project, starting from scratch on the docs**: `briefing` → `constitution` (no scaffold needed — the skills create `docs/briefing.md` and `docs/constitution.md` themselves)
- **Only need tasks**: `create-tasks` directly (if you already have enough context)

`specify` also brings a triage guide "update an existing spec vs. open a new
feature" (v5.22.0): same intent/refinement → update the spec; intent changed
or scope exploded → new feature.

## Living Specs and Delta Requirements (v5.23.0)

Feature specs describe CHANGES and are archived under
`docs/specs/_archived/YYYY-MM-DD-<feature>/` once completed. So that the
knowledge of "how the system behaves NOW" does not evaporate into the archive,
there is a **canonical living-specs corpus** in `docs/specs/current/`
(one file per capability):

- A feature spec may declare an optional `## Delta Requirements` section
  with `ADDED/MODIFIED/REMOVED/RENAMED Requirements` subsections.
- At archive time (a `review-features` action), the delta is validated by
  `delta-gate.sh` (corpus structure, references, "a feature without a delta is
  invalid unless explicitly skipped") and applied to the corpus by `delta-merge.sh`
  (atomic per-capability merge).
- A conflict is NEVER merged silently — it becomes a block with a diagnostic
  (in the autonomous flow, recorded via `bloqueios.sh`).

Origin of the model: benchmark of [OpenSpec](https://github.com/Fission-AI/OpenSpec)
(separation `specs/` = current behavior vs `changes/` = proposed deltas).

## Workflow: execute-task

The `execute-task` skill enforces a complete 9-step workflow:

1. **Analysis** - Detect context and read documentation
2. **Localization** - Find the task in the tasks file
3. **Planning** - Define scope and identify patterns
4. **Implementation** - Execute the task
5. **Tests** - Run tests if applicable
6. **Validation** - Verify quality and consistency
7. **Lint** - Check formatting and standards
8. **Conclusion** - Generate execution report
9. **Update** - Mark the task as completed

### Dependency check (`deps-check.sh`)

When a task touches a manifest or a lockfile, step 6 runs
`skills/execute-task/scripts/deps-check.sh` (issue #311). The script uses no
network and installs nothing: it reads the project files and git.

| Subcommand | Question it answers |
|------------|---------------------|
| `lockfile [--changed]` | Does each manifest that declares dependencies have a versioned lockfile? Exit 1 when one is `missing` or `untracked`. `--changed` looks only at the manifests the task touched. |
| `diff [--base REF \| --merge-base BRANCH]` | Which dependencies were added, updated or removed between a git reference and the working tree? A changed lockfile the script cannot read is reported as `unparsed`, never as "no change". |
| `min-age [--min-days N]` | Does the project configure a minimum age for new versions? Checked for npm (`min-release-age`, days), pnpm (`minimumReleaseAge`, minutes) and uv (`exclude-newer`); other managers are reported as `not-checked`. Default threshold: 7 days. |

A missing lockfile is a warning in a manual run. In an autonomous run the task
is not marked as done and goes back to the orchestrator, which registers a
human block. The operator releases it by committing the lockfile or by
declaring the exception in `.claude/deps-check-allow` (`lockfile <glob>`), which
is for published libraries that leave the lockfile out on purpose.

`review-task` (section 4.11) runs the same script over the whole feature
(`diff --merge-base <default branch>`) and lists what changed. The script does
not scan for vulnerabilities and assigns no severity: a new or updated
dependency is evidence for the `owasp-security` gate, which decides whether
there is a risk.

## Protocol: bugfix

The `bugfix` skill implements an 8-step protocol distilled from the practice of
fixing bugs in multi-service architectures, focused on eliminating
"fix-reveals-fix" cycles:

- Classifies complexity (simple vs. multi-layer)
- Traces the full data flow before any change
- Maps DTOs, enums and field names across every boundary
- Implements fixes across all affected layers at once
