# Implementation Plan: cstk-index

**Feature**: `cstk-index` | **Date**: 2026-12-06 | **Spec**: [spec.md](./spec.md)

## Summary

Gerar e manter `docs/README.md` como indice navegavel do portfolio (features ativas, arquivadas,
capacidades vivas) e catalogo do toolkit (skills, commands, agents de todo `plugins/*`). A logica
fica num unico script POSIX deterministico, `cstk-index.sh` (subcomandos `generate` e `check`),
dentro de uma skill nova `cstk-index` invocavel como `/cstk-index`. O documento tem tres regioes
geradas delimitadas por marcadores (`summary`, `features`, `catalog`); todo o resto pertence ao
humano. A escrita e atomica (temporario no mesmo diretorio + `mv`) e idempotente (`cmp` antes de
escrever). A regeneracao automatica entra nos 4 commands pai dos orquestradores, apos o Cleanup,
best-effort, so em `concluida` + `concluido|concluido_roadmap`. Decisoes e medicoes em
[research.md](./research.md).

## Technical Context

**Language/Version**: POSIX sh (`#!/bin/sh`, `set -eu`) + awk (Principio II da constitution)
**Primary Dependencies**: nenhuma alem de `find`, `awk`, `sed`, `sort`, `cmp`, `mktemp`, `mv`, `grep`, `tr`
**Storage**: N/A — le arquivos do repo, escreve so `docs/README.md`
**Testing**: harness POSIX `tests/run.sh` (`tests/test_cstk-index.sh` + teste estatico dos commands)
**Target Platform**: qualquer ambiente POSIX (fonte: briefing linha 79 "roda em qualquer ambiente POSIX sem setup"; constitution Principio II) — sem GNU-only
**Project Type**: skill do toolkit (script CLI + `SKILL.md`) + edicao de prosa de 4 commands
**Performance Goals**: geracao completa do repo atual em <= 10 s (SC-007)
**Constraints**: deterministico e independente de locale (`LC_ALL=C`); zero rede; texto de origem e dado
**Scale/Scope**: hoje 66 `spec.md`, 12 ativas + 56 arquivadas + 11 vivas, 34 skills + 7 commands + 8 agents em 3 plugins (medido, research.md)

## Constitution Check

*GATE: Deve passar antes do Phase 0. Re-checar apos Phase 1.*

| Principio | Status | Notas |
|-----------|--------|-------|
| I. SDD recursivo | PASS | Feature entra pela pipeline completa (spec + clarify + este plan; tasks a seguir). Skill nova = mudanca de contrato do catalogo -> entrada no CHANGELOG (bump MINOR, sem BREAKING) |
| II. POSIX sh, zero dep externa | PASS | Script `#!/bin/sh` + awk; sem jq/yq; parse de frontmatter feito em awk (research Decision 2). Teste `tests/test_cstk-index.sh` obrigatorio |
| III. Formato canonico de skill | PASS | `SKILL.md` enxuto com `## Gotchas`; description como trigger condition; logica pesada em `scripts/` |
| IV. Zero coleta remota | PASS | Nenhuma chamada de rede; saida so no filesystem local |
| V. Profundidade > adocao | PASS | Resolve dor registrada (descobrir skills/artefatos) e reduz navegacao manual; sem marketing |
| VI. Veracidade de dados | PASS (SC-008: teste de rastreabilidade em `tests/test_cstk-index.sh` — tarefa 4.5 — e auditoria do subagente `data-veracity-verifier` sobre `docs/README.md` — tarefa 8.2) | Todo nome, contagem, resumo, descricao e caminho deriva do disco (FR-007); sem medicao -> `nao medido`; sem texto -> `resumo indisponivel`/`nao documentado`; nenhum resumo inferido. Contratos marcados `[PROPOSTA]` (interface nova) |

**Re-check pos-Phase 1**: PASS. O design nao adicionou servico, dependencia nem camada; a unica
escrita fora de `docs/README.md` e o temporario transitorio exigido pela atomicidade (research
Decision 8). Nenhuma decisao estrutural nova (linguagem fixada pela constitution; sem persistencia).

## Project Structure

### Documentation (this feature)

```
docs/specs/cstk-index/
├── spec.md
├── plan.md                         # este arquivo
├── research.md                     # Phase 0
├── data-model.md                   # Phase 1
├── quickstart.md                   # Phase 1 (14 cenarios)
└── contracts/
    ├── cli-cstk-index.md           # CLI generate/check, exit codes
    ├── generated-document.md       # layout das 3 regioes
    └── orchestrator-hook.md        # gatilho nos 4 commands pai
```

### Source Code (repository root)

```
plugins/cstk/skills/cstk-index/                 # NOVO
├── SKILL.md                                    # fluxo + Gotchas; executa o script e relata
└── scripts/
    └── cstk-index.sh                           # generate | check (unico arquivo de logica)

plugins/cstk/commands/                          # EXISTENTE — secao nova em 4 arquivos
├── feature-00c.md                              # apos "### 6. Cleanup"
├── feature-00c-resume.md                       # apos "### 5. Cleanup"
├── agente-00c.md                               # apos "### 5.ter Liberacao do lock"
└── agente-00c-resume.md                        # apos "### 8.ter Encerramento do servidor MCP..."

scripts/profiles.txt.in                         # EXISTENTE — sdd:cstk-index + complementary:cstk-index

tests/
├── test_cstk-index.sh                          # NOVO — cenarios 2-13 do quickstart (fixtures em mktemp)
├── test_command-cstk-index-hook.sh             # NOVO (interno) — cenario 14, padrao de test_command-wave-summary.sh
├── run.sh                                      # EXISTENTE — registrar o teste interno em _is_internal_test
└── cstk/test_build-release.sh                  # EXISTENTE — contagem do perfil sdd 18 -> 19

README.md, README.pt-BR.md                      # EXISTENTES — contagens/listagem de skills e perfis
CHANGELOG.md                                    # EXISTENTE — entrada da versao + link de referencia
docs/README.md                                  # GERADO pela primeira execucao real (cenario 1)
```

**Structure Decision**: uma skill com um script (research Decision 1). Diretorios existentes
verificados nesta etapa: `plugins/cstk/skills/`, `plugins/cstk/commands/` (4 arquivos citados com
os headings conferidos por `grep -n '^### '`), `scripts/profiles.txt.in`, `tests/`,
`tests/cstk/test_build-release.sh`, `tests/test_command-wave-summary.sh`. A lista completa de
arquivos com contagens gateadas e levantada por `grep` na tarefa de contagens (research
Decision 10); `tests/test_doc-counts.sh` acusa o drift que restar.

### Fluxo interno de `cstk-index.sh generate`

```mermaid
flowchart TD
    A[parse args, LC_ALL=C] --> B{docs/specs ou plugins existe?}
    B -- nao --> Z[status=nothing-to-index, exit 0]
    B -- sim --> C[coletar entradas: find + awk por arquivo]
    C --> D[ordenar LC_ALL=C e renderizar as 3 regioes]
    D --> E{docs/README.md existe?}
    E -- nao --> F[montar cabecalho + regioes]
    E -- sim --> G{marcadores consistentes?}
    G -- nao --> R[stderr cita marcador/linha, exit 4]
    G -- sim --> H[substituir corpo das regioes; acrescentar regioes ausentes]
    F --> I[escrever em mktemp no proprio docs/]
    H --> I
    I --> J{cmp igual ao atual?}
    J -- sim --> K[remover temporario, status=unchanged]
    J -- nao --> L[mv atomico, status=created/updated]
```

## Convencoes de Borda

N/A — single-layer (script local que le arquivos e escreve um Markdown; sem API, banco ou fila).
Convencoes de texto do documento gerado (escape e encoding de link) estao em research Decision 6.

## Riscos e mitigacoes

| Risco | Mitigacao |
|-------|-----------|
| Texto de origem com `<!-- cstk-index:end ... -->` corrompe a proxima regeneracao | Escape de `<`/`>` antes de renderizar (Decision 6) + cenario 8 |
| Descricao com `\|` quebra coluna no validador do toolkit | `&#124;` em vez de `\|` (Decision 6) |
| Hook automatico entra no commit local do Cleanup | Hook roda APOS o Cleanup (Decision 7) + assert estatico (cenario 14) |
| Skill nao instalada no perfil default deixa o hook orfao | `sdd:cstk-index` no profile (Decision 10); hook registra "skill nao instalada" sem falhar |
| Resumo ausente nas specs sem secao de contexto (32 de 66) | Operador recusou derivar da primeira User Story (dec-027): exibe `resumo indisponivel` (Decision 3) |
| Segredo no texto copiado para o README | `secrets-filter.sh scrub` obrigatorio, fail-closed (FR-026, dec-028; Decision 11 S3) |
| Teste de paridade congelada dos orquestradores | Prompts-base dos orquestradores nao sao editados (so os commands pai) |
| Symlink em `docs/specs/*` ou `plugins/*` aponta para arquivo fora do repo (vazamento para o README) | So arquivo regular nao-symlink e lido (research Decision 11, S1) |
| Texto de spec nao commitada entra no README | Gotcha no `SKILL.md`; hook nunca commita (research Decision 11, S3) |

## Complexity Tracking

Sem violacoes de constitution a justificar.
