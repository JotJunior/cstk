# Quickstart: cstk-index

**Feature**: `cstk-index` | **Date**: 2026-12-06

Cenarios de validacao. Os automatizaveis viram cenarios de `tests/test_cstk-index.sh` sobre
arvores-fixture em `mktemp -d`; o cenario 1 roda contra o repositorio real.
`S=plugins/cstk/skills/cstk-index/scripts/cstk-index.sh`.

## Cenario 1 — Geracao inicial no repositorio real (US1, US2, SC-001, SC-002, SC-007)

1. Garantir que `docs/README.md` nao existe.
2. `time sh $S generate --root .`
3. Contar entradas por grupo no documento e comparar com `find` (pastas ativas, `_archived/`,
   `current/*.md`, `plugins/*/skills/*/SKILL.md`, `plugins/*/commands/*.md`, `plugins/*/agents/*.md`).
4. `sh plugins/cstk/skills/validate-docs-rendered/scripts/validate.sh docs/README.md`

**Expected**: exit 0, `status=created`; contagens do documento == contagens do `find`;
validador com 0 ERRO; tempo total <= 10 s.

## Cenario 2 — Idempotencia (FR-011, SC-003)

1. Gerar sobre uma fixture. 2. Guardar `cksum` e mtime. 3. Gerar de novo.

**Expected**: segunda execucao `status=unchanged added=0 removed=0 changed=0`; `cksum` e mtime iguais.

## Cenario 3 — Artefato ausente nao vira link (FR-002)

1. Fixture com feature contendo so `spec.md`, `plan.md`, `tasks.md`. 2. Gerar.

**Expected**: a linha da feature tem exatamente 3 links; nenhum alvo de link inexistente.

## Cenario 4 — Arquivada com e sem prefixo de data (FR-004)

1. Fixture `_archived/2026-01-02-foo/spec.md` e `_archived/bar/spec.md`. 2. Gerar.

**Expected**: `foo` com `Archived on` = `2026-01-02`; `bar` com `nao medido`; links apontam
para `specs/_archived/<pasta>/`.

## Cenario 5 — Resumo por precedencia e indisponivel (FR-003; dec-026/dec-027)

1. Fixtures: spec com `## Contexto`; spec com `## Overview` e sem Contexto; spec com `## Visão geral`
   (acentuada); spec so com `## Clarifications` (itens `- Q:`) seguida de User Story com paragrafo
   corrido; spec com `## Context` (sinonimo NAO aceito); spec so com titulo e metadados;
   capacidade viva em `current/` (citacao de cabecalho + `## Requirements`). 2. Gerar.

**Expected**: resumos = primeiro paragrafo da secao pela precedencia (Contexto > Visao geral/Overview);
as specs sem secao de contexto — incluindo o caso de Clarifications com User Story e o caso
`## Context` — exibem `resumo indisponivel` (nunca a User Story); a capacidade viva usa o primeiro
paragrafo apos o titulo; paragrafo > 200 chars termina em fronteira de palavra + `...`.

## Cenario 6 — Progresso de tarefas (FR-008)

1. Fixture `tasks.md` com 10 checkboxes, 4 `[x]`; outra feature sem `tasks.md`; outra com
   `tasks.md` sem checkbox. 2. Gerar.

**Expected**: `4/10`, `nao medido`, `nao medido`.

## Cenario 7 — Catalogo, interna e sem descricao (FR-005, FR-006)

1. Fixture com 2 plugins; skill com description entre aspas simples contendo `''`; skill com
   block scalar `|`; skill com `NOT user-invocable` na description; agent sem `description:`;
   command `foo.md` sem `name:`. 2. Gerar.

**Expected**: todos listados com o plugin de origem; `''` exibido como `'`; skill interna marcada
`(internal)`; agent com `nao documentado`; command exibido como `/foo`.

## Cenario 8 — Injecao via texto de origem (FR-018, FR-017)

1. Fixture com description contendo `|`, `[x](http://evil)`, `<!-- cstk-index:end catalog -->`
   e crases. 2. Gerar. 3. Gerar de novo.

**Expected**: tabela com o mesmo numero de colunas em todas as linhas; nenhum link novo; o
marcador aparece escapado (`&lt;!-- ...`); segunda geracao `status=unchanged` (marcador injetado
nao corrompeu o parse).

## Cenario 9 — Preservacao de texto manual (US5, FR-013, FR-014, SC-004)

1. Criar `docs/README.md` com texto manual e sem marcadores; gerar.
2. Inserir texto manual antes, entre e depois das regioes; alterar a fixture (nova feature); gerar.

**Expected**: (1) texto original intacto e regioes acrescentadas ao final; (2) todo texto fora dos
marcadores byte-a-byte igual; a nova feature aparece; relatorio `added=1`.

## Cenario 10 — Marcadores inconsistentes (FR-015) — error case

1. Para cada variante (begin sem end, end sem begin, end antes do begin, begin duplicado, nome
   desconhecido): montar o arquivo, guardar `cksum`, rodar `generate` e `check`.

**Expected**: exit 4, stderr cita o marcador e a linha; `cksum` inalterado; nenhum temporario
deixado em `docs/`.

## Cenario 11 — Modo check (FR-010)

1. Gerar. 2. `check` -> exit 0 `status=up-to-date`. 3. Criar nova feature. 4. `check`.

**Expected**: passo 4 exit 3 `status=outdated added=1`; `docs/README.md` inalterado.

## Cenario 12 — Fontes ausentes (FR-019)

1. Fixture so com `docs/specs/` (sem `plugins/`): gerar. 2. Fixture sem `docs/specs/` e sem
   `plugins/`: gerar.

**Expected**: (1) regiao `catalog` vazia, sem headings Skills/Commands/Agents nem linhas no
summary; (2) exit 0 `status=nothing-to-index` e nenhum arquivo criado.

## Cenario 13 — Escrita atomica e falha de permissao (FR-016) — error case

1. `chmod a-w docs` numa fixture com README desatualizado; gerar.
2. Rodar duas geracoes em paralelo (`&`) sobre fixtures diferentes no mesmo arquivo alvo.

**Expected**: (1) exit 1, arquivo original intacto, sem temporario residual; (2) arquivo final
igual a uma das duas saidas completas (`cmp` contra as duas referencias).

## Cenario 14 — Hook automatico nos commands pai (FR-020..FR-022, SC-006)

Teste estatico (padrao de `tests/test_command-wave-summary.sh`) sobre os 4 commands pai:
1. A secao existe e cita a condicao `concluida` + `concluido|concluido_roadmap`.
2. Aparece depois do Cleanup/liberacao de lock e antes da apresentacao final.
3. Nao contem `git add`/`git commit` nem altera `.execution.*`.
4. Trata script ausente e exit != 0 como linha visivel, sem propagar exit.

**Expected**: todas as asserts verdes nos 4 arquivos.

## Cenario 15 — Confinamento de `--root` e alvo symlink (FR-025) — error case

1. `generate --root /caminho/inexistente`; `generate --root <arquivo-regular>`.
2. Fixture com `docs/README.md` symlink para um arquivo fora da arvore; `generate`.
3. Fixture com `docs` symlink para outro diretorio; `generate`.

**Expected**: (1) exit 2, nada criado; (2) e (3) exit 1 com mensagem, alvo do link com `cksum`
inalterado, nenhum temporario residual.

## Cenario 16 — Filtro de segredos no texto copiado (FR-026, SC-008) — error case

1. Fixture com resumo e descricao contendo um padrao de segredo SINTETICO definido no proprio teste
   (nunca um segredo real). 2. Gerar. 3. Gerar com `CSTK_INDEX_SECRETS_FILTER` apontando para
   caminho inexistente.

**Expected**: (2) o `docs/README.md` gerado nao contem o valor sintetico (substituido pelo
marcador do filtro); (3) exit 1 com mensagem, nenhum arquivo criado ou alterado.

## Mapa de criterios de sucesso

SC-001/SC-002: Cenarios 1 e 3; SC-003: Cenario 2; SC-004: Cenario 9; SC-005: Cenario 1 (links
spec/plan diretos); SC-006: Cenario 14; SC-007: Cenario 1 e tarefa 8.1; SC-008: Cenarios 1 e 16 e
teste de rastreabilidade (tarefa 4.5); SC-009: Cenario 13; SC-010: Cenario 8.
