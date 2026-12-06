# Research: cstk-index

**Feature**: `cstk-index` | **Date**: 2026-12-06 | **Spec**: [spec.md](./spec.md)

Fatos medidos nesta etapa (fonte: `find`/`grep` sobre o checkout em 2026-12-06,
comandos reproduziveis citados em cada decisao). Nenhum numero abaixo e estimado.

## Medicoes de base

| Medida | Valor | Como reproduzir |
|--------|-------|-----------------|
| `spec.md` sob `docs/specs/` | 66 | `find docs/specs -name spec.md \| wc -l` |
| ... com `## Contexto` | 22 | `grep -l '^## Contexto' $(find docs/specs -name spec.md) \| wc -l` |
| ... com `## Visao geral`/`## Visão geral`/`## Overview` | 12 | idem com `-E '^## (Visao geral\|Visão geral\|Overview)'` |
| ... sem nenhuma das duas | 32 | complemento das duas linhas acima |
| Primeiro H2 dos 32 | 24 `## Clarifications`, 4 `## User Scenarios & Testing`, 3 `## Resumo`, 1 `## Context` | `grep -m1 '^## '` por arquivo |
| Pastas ativas (`docs/specs/*/`, exceto `_archived`/`current`) | 12 | `find docs/specs -mindepth 1 -maxdepth 1 -type d` |
| Pastas em `docs/specs/_archived/` | 56 (34 com prefixo `YYYY-MM-DD-`, 22 sem) + 1 arquivo solto (`review-features-report.md`, ignorado: so diretorios sao features) | `find docs/specs/_archived -mindepth 1 -maxdepth 1 -type d` |
| Arquivadas sem `spec.md` | 2 (`2026-08-08-schema-en-migration`, `agente-00c-evolucao`) | loop `[ -f "$d/spec.md" ]` |
| Arquivos `.md` em `docs/specs/current/` | 11 | `find docs/specs/current -maxdepth 1 -name '*.md'` |
| Plugins em `plugins/` | 3 (`cstk`, `cstk-jira`, `cstk-language-go`) | `ls plugins` |
| Skills / commands / agents | cstk 24/7/8; cstk-jira 3/0/0; cstk-language-go 7/0/0 | `ls -d plugins/*/skills/*/`, `ls plugins/*/commands/*.md`, `ls plugins/*/agents/*.md` |
| Formato do `description:` no frontmatter (49 arquivos) | 42 aspas simples em uma linha, 3 block scalar `\|`, 4 sem aspas | awk sobre o bloco `---` de cada arquivo |
| Skills/agents sem `name:` | 0 | awk sobre o frontmatter |
| Sinal de skill interna | so `agente-00c-runtime`, via texto `NOT user-invocable.` na description; nenhum `user-invocable:` no frontmatter | `grep -rn 'user-invocable' plugins/*/skills/*/SKILL.md` |
| Arquivos de artefato mais comuns nas pastas de feature | spec 66, tasks 64, plan 62, research 60, quickstart 60, data-model 59, converge-report 13; subdiretorios `checklists/` 61, `contracts/` 57 | `find ... -type f \| sed 's#.*/##' \| sort \| uniq -c` |
| Nomes com espaco sob `docs/specs` ou `plugins` | 0 | `find docs/specs plugins -name '* *'` |
| `docs/README.md` | ausente | `ls docs/README.md` |

## Decision 1: Forma de entrega de `/cstk-index` — skill com script POSIX

**Decision**: nova skill `plugins/cstk/skills/cstk-index/` (`SKILL.md` + `scripts/cstk-index.sh`),
invocavel como `/cstk-index`. Toda a logica de geracao vive no script; o `SKILL.md` so orienta o
modelo a executa-lo e a relatar o resultado.

**Rationale**:
- Precedente direto: `cstk-init` e skill invocada como `/cstk-init` (`plugins/cstk/skills/cstk-init/SKILL.md`,
  `argument-hint` no frontmatter). `plugins/cstk/commands/` contem apenas os 6 commands dos
  orquestradores + `/roadmap-wave` (o `CLAUDE.md` do repo registra "tudo o mais sao skills").
- Os orquestradores ja resolvem scripts de skill pela ordem projeto -> plugin -> global
  (`~/.claude/skills/<skill>/scripts/`); um script de skill e alcancavel pelo hook automatico
  (Decision 7) tanto no caminho classico quanto no plugin nativo.
- Script deterministico = testavel no harness (`tests/test_cstk-index.sh`, regra de ouro do
  `--check-coverage`), sem depender de o modelo "lembrar" do formato.

**Alternatives considered**:
- Slash command em `plugins/cstk/commands/cstk-index.md`: rejeitado — commands sao reservados aos
  orquestradores/roadmap; um command ainda precisaria de um script para a logica e bumparia a
  contagem de commands sem ganho.
- Subcomando do binario (`cstk index` em `cli/lib/`): rejeitado — o binario nao viaja no plugin
  nativo (FR-006 de `claude-plugin-packaging`), entao quem usa so o plugin perderia o comando e o
  hook automatico.

## Decision 2: Linguagem e dependencias — POSIX sh + awk, sem jq

**Decision**: `#!/bin/sh`, `set -eu`, apenas `find`, `awk`, `sed`, `sort`, `cmp`, `mktemp`, `mv`,
`grep`, `tr`. Nenhuma dependencia opcional.

**Rationale**: Principio II (NON-NEGOTIABLE) da constitution. O parse de frontmatter e Markdown e
linear e cabe em awk. Nao e decisao estrutural nova: o eixo `linguagem-runtime` do toolkit ja esta
fixado pela constitution para scripts de skill.

**Alternatives considered**: `jq`/YAML parser — vetados pelo Principio II sem fallback; nao ha
JSON/YAML complexo a parsear (so as chaves `name`, `description`, `user-invocable`).

## Decision 3: Extracao do resumo (FR-003) e definicao de "paragrafo"

**Decision** (revisada em 2026-12-06 pelas decisoes do operador dec-026/dec-027): "Paragrafo" =
sequencia maxima de linhas nao vazias que NAO e: heading (`#`), citacao (`>`), item de lista
(`-`, `*`, `+`, `N.`), linha de tabela (`|`), cerca de codigo (```` ``` ````, com todo o conteudo
da cerca ignorado), comentario HTML (`<!--` ... `-->`), regua (`---`), nem linha de metadado em
negrito (`**<Rotulo>**:`). Para specs de feature: (1) primeiro paragrafo dentro de `## Contexto`;
(2) na ausencia, dentro de `## Visao geral`, `## Visão geral` ou `## Overview`; (3) sem nenhuma
dessas secoes (ou sem paragrafo utilizavel nelas): placeholder `resumo indisponivel` — NAO ha
fallback para a primeira User Story nem para o primeiro paragrafo apos o titulo. A comparacao de
heading e EXATA (sem sinonimos: `## Context`, `## Resumo`, `## Contexto e ...` nao sao
reconhecidos). Para capacidades vivas (`docs/specs/current/*.md`), que nao sao specs com User
Stories e nao tem secao de contexto, o resumo e o primeiro paragrafo nao vazio apos o titulo
(citacao de cabecalho e metadados ignorados). Normalizacao: juntar as linhas com espaco, colapsar
espacos, truncar em fronteira de palavra a 200 caracteres, acrescentar `...` quando truncado e
aplicar o escape de Decision 6 e o filtro de segredos (Decision 11, S3).

**Rationale**: medicao mostra que so 34/66 specs tem secao dedicada (22 `## Contexto` por prefixo
de linha, 12 `## Visao geral`/`Overview`); as demais exibem `resumo indisponivel`, trade-off
RECUSADO nas alternativas de qualidade pelo operador (CHK031: preferir o placeholder honesto a
derivar resumo da primeira User Story) e mantida a regra sem sinonimos (CHK032). Os 4 casos
`## Context` x1 e `## Resumo` x3 exibem `resumo indisponivel` por essa regra (resolve CHK011).
Tudo rastreavel ao arquivo (Principio VI). A divergencia entre a contagem por prefixo (22) e por
heading exato (16) e CHK009 resolvida: a comparacao e exata, logo variantes como `Contexto e
escopo` caem no placeholder.

**Alternatives considered**: ampliar a lista com `## Context`/`## Resumo`/`Contexto e ...` —
rejeitado pelo operador (dec-026); fallback para a primeira User Story — recusado pelo operador
(dec-027); resumo gerado por LLM — vetado por FR-003.

## Decision 4: Descricao do catalogo — normalizada e truncada a 200 caracteres

**Decision**: a descricao exibida e o valor do `description:` do frontmatter (aspas simples com
`''` -> `'`, aspas duplas, valor sem aspas, ou block scalar `|`/`>` com as linhas indentadas
seguintes), normalizado em uma linha, escapado (Decision 6) e truncado em fronteira de palavra a
200 caracteres, com `...` quando truncado. Sem `description:` -> `nao documentado`.

**Rationale**: as descriptions sao escritas como trigger condition (Principio III) e muitas passam
de 400 caracteres; a tabela fica ilegivel com o texto integral. O texto exibido e sempre um
PREFIXO literal (normalizado) da fonte — verificavel por teste, sem fabricacao. Mesmo teto do
resumo de feature por consistencia (politica de design, nao dado factual).

**Alternatives considered**: texto integral (tabela ilegivel); primeira frase (ambigua com
abreviacoes e com descriptions que comecam por rotulo).

## Decision 5: Regioes geradas, marcadores e ciclo de escrita

**Decision**: tres regioes nomeadas, cada uma delimitada por um par exato de linhas:
`<!-- cstk-index:begin <region> -->` / `<!-- cstk-index:end <region> -->`, com
`<region>` em `summary`, `features`, `catalog`. Regras:
- Arquivo ausente: cria com um cabecalho humano inicial (`# Documentation index` + 1 linha
  explicando que as regioes entre marcadores sao geradas) seguido das tres regioes nessa ordem.
- Arquivo existente sem nenhum marcador: acrescenta as tres regioes ao final, precedidas de uma
  linha em branco, sem tocar o resto (FR-014).
- Regiao com par ausente (ambos os marcadores ausentes) num arquivo que ja tem outras regioes:
  acrescentada ao final.
- Inconsistencia -> recusa (exit 4) sem escrita: begin sem end, end sem begin, end antes do begin,
  marcador duplicado, regioes aninhadas/entrelacadas, nome de regiao desconhecido. A mensagem cita
  a linha e o marcador.
- Regiao cuja fonte nao existe (ex.: sem `plugins/`) e reescrita VAZIA (so os marcadores) — a
  secao some da renderizacao (FR-019) e os marcadores continuam validos.
- Fonte nenhuma (sem `docs/specs/` e sem `plugins/`): nada e escrito; relatorio
  `status=nothing-to-index`, exit 0.

**Rationale**: o resumo de contagens (FR-001) precisa estar no topo do conteudo gerado e o
operador pode querer texto "entre" as regioes (US5); tres regioes cobrem os dois casos. Marcadores
em linha propria, comparados por igualdade exata da linha, tornam o parse trivial em awk.

**Alternatives considered**: regiao unica (impede texto manual entre summary e catalogo);
regiao por grupo de feature (5+ pares, mais superficie de erro sem ganho).

## Decision 6: Escape de texto de origem (FR-018) e de links

**Decision**: todo texto vindo de arquivo (resumo, descricao, nome) passa por: quebras de linha e
tabs -> espaco; `&` -> `&amp;` (antes dos demais), `<` -> `&lt;`, `>` -> `&gt;`, `|` -> `&#124;`,
`[` -> `&#91;`, `]` -> `&#93;`, `` ` `` -> `&#96;`. Alvos de link sao montados pelo gerador a
partir de caminhos do disco e percent-encoded para qualquer byte fora de `[A-Za-z0-9._~/-]`.

**Rationale**: `&lt;` neutraliza `<!-- cstk-index:end ... -->` dentro de uma description (injecao
de marcador que corromperia a proxima regeneracao) e HTML embutido; `[`/`]` impedem injetar links;
`&#124;` evita `\|`, que o validador do toolkit conta como separador de coluna
(`validate-docs-rendered/scripts/validate.sh`, `check_tables` conta todo `|` da linha). Hoje nao ha
nomes com espaco (medido), mas o percent-encoding mantem links validos se aparecerem.

**Alternatives considered**: `\|` (dispara aviso de tabela no validador do toolkit); remover os
caracteres (altera o texto alem do necessario).

## Decision 7: Gatilho automatico nos 4 commands pai, apos o Cleanup

**Decision**: o passo "regenerar indice" entra nos commands pai — `feature-00c.md`,
`feature-00c-resume.md`, `agente-00c.md`, `agente-00c-resume.md` — como secao nova logo APOS o
passo de Cleanup/liberacao de lock e ANTES da apresentacao final. Condicao: `.execution.status`
= `concluida` E `.execution.termination_reason` em {`concluido`, `concluido_roadmap`}, lidos via
`state-rw.sh get` (backend-agnostico). Invocacao best-effort:
`cstk-index.sh generate --root "<target_project_path>" --quiet` com saida e exit code capturados;
exit != 0 ou script ausente -> linha visivel no resumo final (`cstk-index: indice nao regenerado
(<motivo>)`) e log; nunca altera status, nunca retorna exit != 0 do command por isso.

**Rationale**:
- Os commands pai ja sao o ponto onde o estado terminal e observado do `state` real (secoes de
  encerramento de MCP `5.ter`/`4.quater`/`5.quater`/`8.ter` leem `.execution.status`) e onde a
  `wave-close-summary` foi integrada nos mesmos 4 arquivos — padrao estabelecido.
- Nao toca os prompts-base dos orquestradores, congelados pelo teste
  `tests/test_orchestrator-slim-parity.sh` (paridade de linhas e de blocos de comando).
- Rodar APOS o Cleanup garante que o commit local que o Cleanup faz (`feature-00c.md` §6,
  `feature-00c-resume.md` §5) nao inclui `docs/README.md` (FR-022: nenhum commit proprio; a
  mudanca fica no working tree).
- No `/agente-00c`, o command pai so observa o terminal da execucao inteira, entao a regeneracao
  ocorre uma vez por execucao, nunca por feature interna (FR-020).

**Alternatives considered**: dentro do prompt do orquestrador (passo 11) — quebra a paridade
congelada e o orquestrador nao e quem promove o status terminal de forma confiavel (padrao de
falha registrado: parent reconcilia writes do subagente); hook do harness (`Stop`/`SubagentStop`)
— nao tem acesso ao desfecho da execucao e rodaria em toda sessao.

## Decision 8: Idempotencia, atomicidade e concorrencia (FR-011, FR-016)

**Decision**: o conteudo final e montado num arquivo temporario no MESMO diretorio
(`mktemp "$DOCS/.README.md.cstk-index.XXXXXX"`), comparado com `cmp -s` ao atual; igual -> o
temporario e removido e o arquivo nao e tocado (mtime preservado, `status=unchanged`); diferente
-> `mv` (rename atomico no mesmo filesystem). `trap` remove o temporario em erro/sinal. Toda
ordenacao usa `LC_ALL=C sort`.

**Rationale**: rename no mesmo diretorio e atomico em POSIX — leitores nunca veem arquivo parcial;
duas geracoes concorrentes produzem, cada uma, um arquivo completo e a ultima vence (sem mistura).
O temporario e a unica escrita fora de `docs/README.md` e existe so durante a execucao (FR-017).

**Alternatives considered**: lock por `mkdir` (cria artefato extra no `docs/` e exige limpeza de
lock orfao; sem ganho sobre o rename para a garantia pedida); temporario em `$TMPDIR` (rename entre
filesystems nao e atomico).

## Decision 9: Relatorio de mudancas e modo de verificacao (FR-009, FR-010)

**Decision**: cada linha de entrada gerada e uma linha de tabela unica; a chave de diff e
`<grupo>/<nome>`. O script le as linhas de entrada da regiao antiga (se houver), compara com as
novas e reporta `added`, `removed`, `changed` (mesma chave, linha diferente). `--check` faz o mesmo
calculo, nao escreve nada e sai `0` (atualizado) ou `3` (desatualizado).

**Rationale**: exit `3` para "recusa/nao conforme" segue a convencao do runtime
(`gate-verify.sh`, `state-ondas.sh end --advance` recusa com 3), distinto de `1` (erro) e `2`
(uso). A chave por grupo+nome torna "feature movida para `_archived/`" = 1 removida + 1 adicionada,
o que e o comportamento observavel correto.

## Decision 10: Perfil de instalacao e contagens gateadas

**Decision**: registrar `sdd:cstk-index` e `complementary:cstk-index` em `scripts/profiles.txt.in`
(o hook automatico precisa da skill instalada no perfil default `sdd`; o uso manual e standalone).
Atualizar as contagens gateadas: `README.md`/`README.pt-BR.md` (linhas de perfil `sdd` 18 -> 19,
`complementary` 12 -> 13, total de skills, listagem), `tests/cstk/test_build-release.sh`
(`esperado 18`) e demais testes que fixam a contagem de perfil — a lista exata e levantada por
`grep` na tarefa correspondente (`tests/test_doc-counts.sh` aponta o drift).

**Rationale**: mesmo caso de `agente-00c-runtime`/`model-selector`/`converge` em
`scripts/profiles.txt.in` (comentarios das linhas 40-60): skill consumida por orquestrador fica no
`sdd` para nao deixar o fluxo orfao.

## Pendencias de pesquisa

Nenhuma `NEEDS CLARIFICATION` restante. Nenhum eixo estrutural novo (linguagem fixada pela
constitution; sem persistencia; sem mudanca de arquitetura do toolkit).

## Decision 11: Achados do gate de seguranca do plan (owasp-security, 2026-12-06)

Nenhum achado `critical`/`high`. Mitigacoes incorporadas ao desenho:

- **S1 (medium) — symlink como fonte**: uma pasta de feature com `spec.md` (ou `SKILL.md`) que e
  symlink para fora do repositorio faria o gerador copiar o primeiro paragrafo de um arquivo
  arbitrario (ex.: credencial local) para `docs/README.md`, que depois pode ser commitado.
  **Decisao**: o gerador so le arquivos regulares que NAO sao symlink (`[ -f "$p" ] && [ ! -L "$p" ]`)
  e nao desce em diretorio symlink (`find` sem `-L`, e checagem `-L` nas pastas de feature/plugin);
  item symlink aparece com `sem spec`/`nao documentado`. Coberto por cenario de teste dedicado.
  **Alvo de escrita (FR-025)**: `<root>/docs` ou `<root>/docs/README.md` symlink -> recusa com exit 1
  e mensagem, sem seguir o link nem alterar o alvo (decisao operacional de design, 2026-12-06).
- **S2 (medium, a verificar na implementacao) — autolink de URL nua**: com `[`, `]`, `<`, `>`
  escapados nao ha link Markdown nem HTML injetavel, mas o GFM ainda transforma `http://...` e
  `www....` do texto de origem em link clicavel. Como a URL e texto literal da propria fonte
  versionada (nao estrutura injetada), o comportamento e aceito; o teste de injecao (quickstart
  cenario 8) verifica que nenhum link `[...](...)` novo e emitido, e o `SKILL.md` registra a
  limitacao em Gotchas.
- **S3 (low -> mitigado por decisao do operador) — conteudo nao versionado / segredos**: o gerador
  le o disco, inclusive pastas nao rastreadas pelo git. Decisao do operador (security CHK008,
  dec-028, 2026-12-06): todo texto copiado (resumo, descricao) passa por `secrets-filter.sh scrub`
  da skill `agente-00c-runtime` ANTES de ser escrito (FR-026), em uma passada em lote com
  fallback por texto; filtro ausente ou falho -> recusa com exit 1 (fail-closed). Permanece o
  Gotcha do `SKILL.md`: revisar o diff de `docs/README.md` antes de commitar; o hook nunca commita
  (FR-022).
- **S4 (low, informativo) — resolucao projeto-primeiro do script no hook**: herdada da ordem ja
  usada para todo o runtime (`.claude/skills/` do projeto antes do plugin/global); nao amplia a
  superficie existente.
