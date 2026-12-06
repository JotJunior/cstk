# Data Model: cstk-index

**Feature**: `cstk-index` | **Date**: 2026-12-06 | **Spec**: [spec.md](./spec.md)

Nao ha persistencia: as entidades existem so durante uma execucao de `cstk-index.sh` e sao
materializadas como linhas de texto (registros separados por TAB dentro do script) e, no fim, como
linhas de `docs/README.md`. Toda origem de campo e um arquivo do disco (FR-007).

## Entity: FeatureEntry

| Campo | Tipo | Origem | Regra |
|-------|------|--------|-------|
| `group` | enum `active` \| `archived` | posicao da pasta | `docs/specs/<dir>/` (exceto `_archived`, `current`, nomes iniciados por `.`) = `active`; `docs/specs/_archived/<dir>/` = `archived`; arquivos soltos (nao-diretorio) e symlinks sao ignorados |
| `dir_name` | string | nome da pasta | chave de ordenacao (`LC_ALL=C`) |
| `name` | string | `dir_name` | arquivada com prefixo `YYYY-MM-DD-` -> prefixo removido |
| `archived_on` | data `YYYY-MM-DD` ou `nao medido` | prefixo da pasta | so para `archived`; sem prefixo -> `nao medido` |
| `summary` | string <= 200 chars + `...` opcional | `spec.md` (research Decision 3): `## Contexto`, senao `## Visao geral`/`## Visão geral`/`## Overview`; sem fallback para User Story | sem `spec.md` -> marca `sem spec`; sem secao/texto utilizavel -> `resumo indisponivel`; texto filtrado por `secrets-filter.sh scrub` (FR-026) |
| `tasks_done` / `tasks_total` | inteiro ou ausente | checkboxes de `tasks.md` | linha casando `^[[:space:]]*[-*+] \[[ xX~]\]`; `[x]`/`[X]` = concluida; sem `tasks.md` ou total 0 -> exibe `nao medido` |
| `artifacts` | lista ordenada | existencia em disco | ordem fixa: `spec.md`, `plan.md`, `tasks.md`, `research.md`, `data-model.md`, `quickstart.md`, `contracts/` (dir, com contagem de `*.md`), `checklists/` (dir, com contagem de `*.md`), `converge-report.md`; so os presentes |

**Diff key**: `<group>/<dir_name>`.

## Entity: LivingCapabilityEntry

| Campo | Tipo | Origem | Regra |
|-------|------|--------|-------|
| `file_name` | string | `docs/specs/current/<file>.md` | chave de ordenacao |
| `name` | string | `file_name` sem `.md` | — |
| `summary` | string | o proprio arquivo: primeiro paragrafo apos o titulo, ignorando citacao e metadados (Decision 3, regra de capacidade viva) | sem texto -> `resumo indisponivel`; texto filtrado (FR-026) |

**Diff key**: `current/<file_name>`.

## Entity: CatalogItem

| Campo | Tipo | Origem | Regra |
|-------|------|--------|-------|
| `kind` | enum `skill` \| `command` \| `agent` | caminho | `plugins/<p>/skills/<s>/SKILL.md`, `plugins/<p>/commands/<c>.md`, `plugins/<p>/agents/<a>.md` |
| `plugin` | string | `<p>` | descoberto por `find plugins -mindepth 1 -maxdepth 1 -type d` |
| `name` | string | frontmatter `name:` (skill/agent); nome do arquivo sem `.md`, prefixado por `/` (command) | skill/agent sem `name:` -> nome do diretorio/arquivo (derivado do disco) |
| `description` | string <= 200 chars + `...` | frontmatter `description:` (research Decision 4) | ausente -> `nao documentado` |
| `internal` | booleano | frontmatter `user-invocable: false` OU description contendo `NOT user-invocable` | so `skill`; nunca por lista no script |
| `source_path` | caminho relativo a `docs/` | caminho do arquivo | link percent-encoded |

**Diff key**: `<kind>/<plugin>/<name>`. Ordenacao: `kind` (skill, command, agent), depois
`plugin`, depois `name`, todos `LC_ALL=C`.

## Entity: GeneratedRegion

| Campo | Tipo | Regra |
|-------|------|-------|
| `region` | enum `summary` \| `features` \| `catalog` | nome no marcador |
| `begin_line` / `end_line` | inteiro | linhas exatas `<!-- cstk-index:begin <region> -->` / `<!-- cstk-index:end <region> -->` |
| `body` | texto | reescrito integralmente a cada geracao; vazio quando a fonte nao existe |

### State transitions (arquivo `docs/README.md`)

```
absent --generate (ha fonte)--> created (cabecalho humano + 3 regioes)
absent --generate (sem fonte)--> absent (status=nothing-to-index)
present-sem-marcadores --generate--> present (regioes acrescentadas ao final)
present-consistente --generate (conteudo igual)--> unchanged (arquivo nao tocado)
present-consistente --generate (conteudo diferente)--> updated (rename atomico)
present-inconsistente --generate|--check--> refused (exit 4, arquivo intacto)
qualquer --check--> sem escrita (exit 0 atualizado / 3 desatualizado / 4 inconsistente)
```

## Entity: IndexRunReport

| Campo | Tipo | Regra |
|-------|------|-------|
| `status` | enum `created` \| `updated` \| `unchanged` \| `up-to-date` \| `outdated` \| `nothing-to-index` \| `refused` | ver contrato CLI |
| `added` / `removed` / `changed` | inteiro >= 0 | contagem por diff key; em `created` todas as entradas contam como `added` |
| `counts` | `active=N archived=N living=N skills=N commands=N agents=N` | contagem das entidades geradas nesta execucao |
| `error` | string | so em `refused`/erro; cita marcador e linha |
