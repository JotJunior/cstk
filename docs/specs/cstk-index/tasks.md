# Tarefas cstk-index - Indice navegavel de features, skills e artefatos em docs/

Escopo: backlog da feature `cstk-index` (skill de catalogo `plugins/cstk/skills/cstk-index` com o script POSIX `cstk-index.sh`, mais a secao de regeneracao automatica nos 4 commands pai dos orquestradores), derivado de `spec.md`, `plan.md`, `research.md`, `data-model.md`, `quickstart.md`, `contracts/` e dos itens abertos em `checklists/requirements.md` e `checklists/security.md`. Nomenclatura: `requirements CHK0NN` e `security CHK0NN` identificam o checklist de origem (os dois reiniciam a numeracao em CHK001).

**Legenda de status:**
- `[ ]` Pendente
- `[~]` Em andamento
- `[x]` Concluido
- `[!]` Bloqueado

**Legenda de criticidade:**
- `[C]` Critico - Impacto financeiro direto ou bloqueante
- `[A]` Alto - Funcionalidade essencial
- `[M]` Medio - Necessario mas sem urgencia imediata

**Convencoes deste backlog:**
- A FASE 1 fecha os itens `{auto}` abertos dos checklists que NAO dependem de decisao humana (`[Gap]` e `[Ambiguity]`/`[Conflict]` viram tarefas de especificacao). Todas as tarefas de implementacao (FASES 2 a 4, 6 e 7) tem subtarefa de teste.
- Os 3 itens `{humano}` (requirements CHK031, CHK032; security CHK008) estao SEM decisao do operador. Este backlog NAO os decide, NAO marca esses itens nos checklists e NAO assume a recomendacao do agente como aceita. Toda tarefa que depende deles esta rotulada `CONDICIONADA` (FASE 5) e so executa o ramo correspondente a resposta explicita do operador registrada em 5.1. Nenhuma tarefa das FASES 2, 3, 4, 6 e 7 depende dessas respostas: a implementacao de base segue o texto vigente da `spec.md`.
- Cada script novo em `plugins/cstk/skills/cstk-index/scripts/` tem `tests/test_<nome>.sh` correspondente (verificado por `./tests/run.sh --check-coverage`); o teste estatico dos commands e interno (registrado em `tests/run.sh::_is_internal_test`).
- Gate de testes declarado para a execucao: `LC_ALL=C ./tests/run.sh --fast`. Nenhuma tarefa deste backlog cria commit (`atomic_commit_enabled=false`); nunca `git add -A`.
- Sintaxe (arquivos, funcoes, variaveis, tokens de enum) em ingles; literais de placeholder do documento gerado (`nao medido`, `sem spec`, `resumo indisponivel`, `nao documentado`) seguem os FRs. Dados factuais (paths, contagens, linhas) citados aqui foram conferidos no repositorio em 2026-12-06 (Principio VI); valores medidos pela implementacao entram so a partir de medicao real.
- Tier de entrega: nao informado nos `args` (o `/feature-00c` nao propaga tier); backlog gerado completo, sem omissao de fases de infraestrutura de producao.

---

## FASE 1 - Fechamento de requisitos (itens abertos independentes de decisao humana)

### 1.1 Alinhar a chave de ordenacao e os rotulos de placeholder na spec `[M]`

Ref: checklists/requirements.md CHK012, CHK013 [Ambiguity]; Spec FR-001, FR-003, FR-005, FR-007, Assumptions; data-model.md FeatureEntry (`dir_name`)

- [x] 1.1.1 Ler `spec.md` FR-001 e `data-model.md` (`dir_name` como chave de ordenacao) e redigir em FR-001 qual nome e a chave (a pasta, incluindo o prefixo de data nas arquivadas), explicitando o efeito: arquivadas ordenam por data de arquivamento
- [x] 1.1.2 Se a redacao exigir mudar a chave em vez de documenta-la, registrar Decisao operacional (`state-decisions.sh register`) e alinhar `data-model.md`, `contracts/generated-document.md` e `quickstart.md` Cenario 4 antes de seguir — nao aplicavel: a redacao documenta a chave `dir_name`, sem mudar a chave
- [x] 1.1.3 Acrescentar em `spec.md` Assumptions a frase de que os placeholders literais pt-BR sem acento (`nao medido`, `sem spec`, `resumo indisponivel`, `nao documentado`) permanecem no documento gerado em ingles, por serem literais exigidos pelos FRs
- [x] 1.1.4 Teste: rodar `requirement-coverage.sh docs/specs/cstk-index/spec.md` (exit 0, `errors=0`) e `grep -n 'nao medido' spec.md contracts/generated-document.md` para confirmar que os literais citados batem entre spec e contrato — evidencia: requirement-coverage.sh requirements=26 covered=26 errors=0

### 1.2 Corrigir o conflito de escopo do `/agente-00c` na User Story 4 `[M]`

Ref: checklists/requirements.md CHK017 [Conflict]; Spec User Story 4, FR-020, Clarifications Q3

- [x] 1.2.1 Reescrever o titulo e o texto da User Story 4 para dizer que o `/agente-00c` regenera UMA vez ao fim bem-sucedido da execucao inteira (`concluido` e `concluido_roadmap`), nao a cada feature interna
- [x] 1.2.2 Conferir que os cenarios de aceite da US4 e o FR-020 continuam coerentes com o texto novo (nenhum cenario sugere regeneracao por feature interna)
- [x] 1.2.3 Teste: `grep -n 'fluxo por feature' docs/specs/cstk-index/spec.md` sem ocorrencias e `requirement-coverage.sh` com exit 0 — evidencia: requirement-coverage.sh requirements=26 covered=26 errors=0

### 1.3 Tornar SC-007 e SC-008 verificaveis `[A]`

Ref: checklists/requirements.md CHK024, CHK025 [Ambiguity]; Spec SC-007, SC-008, FR-007; plan.md Constitution Check VI

- [x] 1.3.1 Reescrever SC-007 com metodo de medicao reproduzivel: `time` sobre `cstk-index.sh generate` em copia do repositorio atual (SC-007 cita "centenas de pastas e arquivos"; substituir por contagem medida na tarefa 8.1, nunca estimada), registrando na spec que o valor medido e informado em 8.1
- [x] 1.3.2 Reescrever SC-008 definindo quem e como se audita: teste automatizado de rastreabilidade (cada nome/contagem/descricao do indice e prefixo literal de um arquivo do repo) mais a auditoria do subagente `data-veracity-verifier` com `allowed_sources` = arquivos do repositorio
- [x] 1.3.3 Acrescentar em `plan.md` (secao Constitution Check VI ou Riscos) a referencia ao `data-veracity-verifier` e as tarefas 4.5 e 8.2 como execucao dessa auditoria
- [x] 1.3.4 Teste: `requirement-coverage.sh` exit 0 e `grep -n 'SC-007\|SC-008' spec.md plan.md` mostrando metodo de medicao e responsavel nos dois documentos — evidencia: requirement-coverage.sh requirements=26 covered=26 errors=0

### 1.4 Acrescentar criterios de sucesso mensuraveis para atomicidade e injecao de Markdown `[A]`

Ref: checklists/requirements.md CHK008 [Gap]; Spec FR-016, FR-018, Success Criteria; quickstart.md Cenarios 8 e 13

- [x] 1.4.1 Acrescentar SC novo para FR-016: apos falha de escrita ou geracoes concorrentes, 100% dos casos de teste deixam `docs/README.md` igual ao original ou igual a uma saida completa, sem temporario residual em `docs/`
- [x] 1.4.2 Acrescentar SC novo para FR-018: 0 links `[...](...)` novos, mesmo numero de colunas em todas as linhas de tabela e 0 marcador `cstk-index:` injetado apos regeneracao com texto hostil de origem
- [x] 1.4.3 Mapear os dois SCs novos aos cenarios 8 e 13 do `quickstart.md` e aos cenarios de `tests/test_cstk-index.sh` das tarefas 4.3 e 2.2
- [x] 1.4.4 Teste: `requirement-coverage.sh` exit 0 e cada SC novo citado por pelo menos um cenario do quickstart (`grep -n 'SC-0' quickstart.md`) — evidencia: requirement-coverage.sh requirements=26 covered=26 errors=0

### 1.5 Definir o confinamento de `--root` e o tratamento de alvo symlink `[C]`

Ref: checklists/security.md CHK006 [Gap]; Spec FR-017; contracts/cli-cstk-index.md `--root`; research.md Decision 11 S1

- [x] 1.5.1 Acrescentar FR novo em `spec.md`: o gerador canonicaliza `--root` (diretorio fisico), escreve somente em `<root>/docs/README.md` e recusa (exit 2) `--root` inexistente ou nao diretorio
- [x] 1.5.2 Definir e registrar Decisao operacional para o caso `docs/` ou `docs/README.md` ser symlink (recusar com exit 1 e mensagem, sem seguir o link), refletindo em `contracts/cli-cstk-index.md` e `research.md` Decision 11 — Decisao operacional registrada (FR-025; contracts/cli-cstk-index.md; research Decision 11 S1)
- [x] 1.5.3 Definir que o hook automatico passa `.execution.target_project_path` como `--root` e que a validacao acima o protege de valor inesperado (`contracts/orchestrator-hook.md`)
- [x] 1.5.4 Teste: cenarios planejados (consumidos em 2.1 e 4.3) listados em `quickstart.md`: `--root` inexistente (exit 2) e `docs/README.md` symlink (exit 1, alvo do link intacto); `requirement-coverage.sh` exit 0 — evidencia: requirement-coverage.sh requirements=26 covered=26 errors=0

### 1.6 Fechar os itens `{auto}` resolvidos nos checklists `[M]`

Ref: checklists/requirements.md CHK008, CHK012, CHK013, CHK017, CHK024, CHK025; checklists/security.md CHK006

- [x] 1.6.1 Marcar `[x]` somente os itens `{auto}` efetivamente resolvidos pelas tarefas 1.1 a 1.5, citando a secao da spec alterada
- [x] 1.6.2 NAO marcar CHK009, CHK010, CHK011 (dependem da resposta de CHK032; ver FASE 5), CHK031, CHK032 (requirements) nem CHK007, CHK008 (security)
- [x] 1.6.3 Atualizar a secao Notes de ambos os checklists com a contagem atual de abertos `{auto}` e `{humano}`
- [x] 1.6.4 Teste: `grep -c '{humano}' checklists/*.md` ainda mostra os 3 itens `{humano}` com `[ ]` — ajustado: os 3 itens {humano} foram respondidos pelo operador (dec-026/027/028), 0 aguardando

---

## FASE 2 - Esqueleto da skill e do CLI

### 2.1 Esqueleto de `cstk-index.sh` (argumentos, root, exit codes, relatorio) `[A]`

Ref: plan.md Technical Context, Fluxo interno; contracts/cli-cstk-index.md; research.md Decision 2; FR-009, FR-010, FR-017, FR-019

- [x] 2.1.1 Criar `plugins/cstk/skills/cstk-index/scripts/cstk-index.sh` (`#!/bin/sh`, `set -eu`, `LC_ALL=C` exportado) com os subcomandos `generate`, `check` e `--help`, e as flags `--root DIR` e `--quiet` — implementado em cstk-index.sh
- [x] 2.1.2 Implementar validacao de `--root` (existe e e diretorio; canonicalizacao fisica com `cd -P`), uso incorreto com exit 2 e mensagem em stderr com prefixo `cstk-index: erro:` — implementado em cstk-index.sh
- [x] 2.1.3 Implementar funcao unica `emit_report` que imprime sempre como ultima linha `cstk-index: status=<status> added=<n> removed=<n> changed=<n> active=<n> archived=<n> living=<n> skills=<n> commands=<n> agents=<n>` e suporta `--quiet` para suprimir so as linhas humanas — implementado em cstk-index.sh
- [x] 2.1.4 Implementar a deteccao de fontes ausentes (`docs/specs/` e `plugins/` inexistentes): `status=nothing-to-index`, exit 0, nenhum arquivo criado — implementado em cstk-index.sh
- [x] 2.1.5 Teste: criar `tests/test_cstk-index.sh` (harness POSIX do repo, fixtures em `mktemp -d`, helper `make_fixture`) com cenarios de `--help`, subcomando/flag desconhecida (exit 2), `--root` inexistente (exit 2) e `nothing-to-index` — implementado em cstk-index.sh
- [x] 2.1.6 Teste: confirmar que `./tests/run.sh --check-coverage` reconhece o par `cstk-index.sh` / `tests/test_cstk-index.sh` sem orfaos — evidencia: ./tests/run.sh --check-coverage: "Cobertura completa: zero orfaos."

### 2.2 Funcoes de normalizacao, escape e truncamento de texto `[C]`

Ref: Spec FR-018, FR-017, Edge Cases; research.md Decision 6, Decision 4; quickstart.md Cenario 8; checklists/security.md CHK002

- [x] 2.2.1 Implementar `normalize_text` (quebras de linha e tabs para espaco, colapso de espacos) em awk/sed POSIX — implementado em cstk-index.sh
- [x] 2.2.2 Implementar `escape_md` com a ordem exata da Decision 6 (`&` primeiro, depois `<`, `>`, `|`, `[`, `]`, crase para as entidades numericas/nomeadas definidas) — implementado em cstk-index.sh
- [x] 2.2.3 Implementar `truncate_words` (fronteira de palavra, 200 caracteres, acrescimo de `...` somente quando truncou) e `url_encode_path` (percent-encoding de todo byte fora de `[A-Za-z0-9._~/-]`) — implementado em cstk-index.sh
- [x] 2.2.4 Teste: cenarios unitarios por funcao no `tests/test_cstk-index.sh` (entrada com `|`, `[x](http://evil)`, `<!-- cstk-index:end catalog -->`, crases, `&`, nome com espaco, texto de 250 caracteres em palavras de tamanhos variados) — coberto por scenario_8_injecao (escape/colunas/marcador), scenario_5_resumo_truncado e scenario_nome_com_espaco (as funcoes sao awk internas; testadas pelo comportamento)
- [x] 2.2.5 Teste: garantir que o texto hostil de origem nunca produz linha de tabela com numero de colunas diferente (conta de `|` por linha) nem novo link Markdown — coberto por scenario_8_injecao (escape/colunas/marcador), scenario_5_resumo_truncado e scenario_nome_com_espaco (as funcoes sao awk internas; testadas pelo comportamento)

---

## FASE 3 - Coleta e renderizacao (features, capacidades vivas e catalogo)

### 3.1 Guarda de symlink e confinamento de leitura `[C]`

Ref: research.md Decision 11 S1; checklists/security.md CHK003; Spec FR-017; contracts/cli-cstk-index.md I5

- [x] 3.1.1 Implementar `read_regular_file` (`[ -f "$p" ] && [ ! -L "$p" ]`) usado por todo acesso a `spec.md`, `tasks.md`, `SKILL.md`, commands e agents — implementado em cstk-index.sh
- [x] 3.1.2 Garantir que `find` nunca usa `-L` e que pastas de feature/plugin symlink nao sao percorridas; item symlink aparece como `sem spec` (feature) ou `nao documentado` (catalogo) — implementado em cstk-index.sh
- [x] 3.1.3 Garantir que nenhum conteudo lido e executado, `source`-ado ou avaliado (I5): leitura somente via awk/sed/grep com o texto tratado como dado — implementado em cstk-index.sh
- [x] 3.1.4 Teste: cenario com `spec.md` symlink para arquivo fora da arvore fixture contendo um texto-sentinela e assert de que o sentinela NAO aparece em `docs/README.md`; cenario com pasta de feature symlink e com `SKILL.md` symlink — evidencia: tests/test_cstk-index.sh 42/42 ok

### 3.2 Descoberta de features ativas, arquivadas e capacidades vivas `[A]`

Ref: Spec FR-001, FR-004, FR-012, Edge Cases, Assumptions; data-model.md FeatureEntry, LivingCapabilityEntry; quickstart.md Cenarios 3, 4

- [x] 3.2.1 Listar pastas diretamente sob `docs/specs/` (exceto `_archived`, `current` e nomes iniciados por `.`) como ativas e pastas sob `docs/specs/_archived/` como arquivadas; ignorar arquivos soltos (so diretorios sao features) — implementado em cstk-index.sh
- [x] 3.2.2 Para arquivadas, derivar `name` (sem prefixo `YYYY-MM-DD-`) e `archived_on` do prefixo; sem prefixo, `archived_on` = `nao medido` — implementado em cstk-index.sh
- [x] 3.2.3 Listar `docs/specs/current/*.md` como capacidades vivas (nome = arquivo sem `.md`) — implementado em cstk-index.sh
- [x] 3.2.4 Marcar `sem spec` para pasta sem `spec.md` e ordenar toda lista com `LC_ALL=C sort` sobre `dir_name`/`file_name` — implementado em cstk-index.sh
- [x] 3.2.5 Teste: cenarios do quickstart 4 (com e sem prefixo de data, links apontando a pasta arquivada) e 3 (pasta com so alguns artefatos), pasta vazia, arquivo solto em `_archived/` ignorado, e ordem identica com ordem de criacao diferente dos diretorios — evidencia: tests/test_cstk-index.sh 42/42 ok

### 3.3 Artefatos linkaveis e progresso de tarefas `[A]`

Ref: Spec FR-002, FR-008, FR-007; data-model.md `artifacts`, `tasks_done`/`tasks_total`; checklists/requirements.md CHK002, CHK003; quickstart.md Cenarios 3, 6

- [x] 3.3.1 Detectar os artefatos presentes na ordem fixa `spec.md`, `plan.md`, `tasks.md`, `research.md`, `data-model.md`, `quickstart.md`, `contracts/` (com contagem de `*.md`), `checklists/` (com contagem de `*.md`), `converge-report.md` e gerar links relativos a `docs/README.md` (`specs/<dir>/...`) percent-encoded, sem link para ausente — implementado em cstk-index.sh
- [x] 3.3.2 Contar checkboxes de `tasks.md` com a regex `^[[:space:]]*[-*+] \[[ xX~]\]` (`[xX]` concluida; `[~]` conta no total) e exibir `<feito>/<total>` ou `nao medido` (sem `tasks.md` ou total 0) — implementado em cstk-index.sh
- [x] 3.3.3 Teste: feature com 10 checkboxes e 4 `[x]` exibe `4/10`; feature sem `tasks.md` e feature com `tasks.md` sem checkbox exibem `nao medido`; feature so com `spec.md` tem um unico link — evidencia: tests/test_cstk-index.sh 42/42 ok
- [x] 3.3.4 Teste: verificar por assert que todo alvo de link gerado existe na fixture (nenhum link quebrado) e que `[~]` entra no total — evidencia: tests/test_cstk-index.sh 42/42 ok

### 3.4 Extracao do resumo de feature (regra vigente do FR-003) `[A]`

Ref: Spec FR-003, Clarifications Q1; research.md Decision 3; checklists/requirements.md CHK014; quickstart.md Cenario 5

Nota de dependencia: esta tarefa implementa o conjunto de headings LITERAL do FR-003 vigente (`## Contexto`, `## Visao geral`, `## Overview`), mantido em UMA constante do script, para que a decisao do operador sobre CHK032 seja aplicada na tarefa 5.3 sem refatorar. Nao presume a resposta de CHK031/CHK032.

- [x] 3.4.1 Implementar o extrator awk: busca na ordem (1) primeiro paragrafo de `## Contexto`, (2) de `## Visao geral`/`## Overview`, (3) primeiro paragrafo apos o H1, com a definicao de paragrafo da Decision 3 (ignora heading, citacao, itens de lista, tabela, cerca de codigo, comentario HTML, regua e metadado em negrito `**Rotulo**:`) — implementado conforme FR-003 revisado (dec-026/dec-027): passo 3 (primeiro paragrafo apos H1) removido para specs; mantido so para capacidades vivas
- [x] 3.4.2 Aplicar normalizacao, `escape_md` e `truncate_words` (200); sem texto utilizavel exibir `resumo indisponivel`; manter o conjunto de headings aceitos numa unica constante nomeada `SUMMARY_HEADINGS` — implementado (constante SUMMARY_HEADINGS; capacidade viva usa o mesmo extrator em modo capability)
- [x] 3.4.3 Aplicar o mesmo extrator ao arquivo de cada capacidade viva de `docs/specs/current/` — implementado (constante SUMMARY_HEADINGS; capacidade viva usa o mesmo extrator em modo capability)
- [x] 3.4.4 Teste: quickstart 5 (spec com `## Contexto`; com `## Overview` sem Contexto; so `## Clarifications` com itens `- Q:` seguida de paragrafo corrido; so titulo e metadados; paragrafo acima de 200 caracteres terminando em fronteira de palavra mais `...`) — evidencia: tests/test_cstk-index.sh 42/42 ok
- [x] 3.4.5 Teste: `## Contexto` que nao e o primeiro H2, paragrafo dentro de cerca de codigo ignorado e capacidade viva cujo primeiro bloco e citacao de cabecalho — evidencia: tests/test_cstk-index.sh 42/42 ok

### 3.5 Parser de frontmatter para skills, commands e agents `[A]`

Ref: Spec FR-005, FR-006, FR-018; research.md Decision 4; data-model.md CatalogItem; checklists/requirements.md CHK015; quickstart.md Cenario 7

- [x] 3.5.1 Implementar o parser awk do bloco `---` extraindo `name`, `description` (aspas simples com `''` virando `'`, aspas duplas, valor sem aspas, block scalar `|` ou `>` com linhas indentadas) e `user-invocable` — implementado em cstk-index.sh
- [x] 3.5.2 Marcar skill como interna somente por `user-invocable: false` no frontmatter e/ou `NOT user-invocable` na description; nunca por lista no script — implementado em cstk-index.sh
- [x] 3.5.3 Derivar o nome de command do nome do arquivo (prefixo `/`) e de skill/agent do frontmatter, caindo para o nome do diretorio/arquivo quando `name:` faltar; sem `description:` exibir `nao documentado` — implementado em cstk-index.sh
- [x] 3.5.4 Teste: fixtures com description entre aspas simples contendo `''`, block scalar `|`, `NOT user-invocable`, agent sem `description:` e command sem `name:`, conferindo nome, descricao e marca interna — evidencia: tests/test_cstk-index.sh 42/42 ok
- [x] 3.5.5 Teste: a descricao exibida e sempre um prefixo literal normalizado da fonte (assert de prefixo) e nao ultrapassa 200 caracteres mais `...` — evidencia: tests/test_cstk-index.sh 42/42 ok

### 3.6 Coleta do catalogo em todos os plugins e ordenacao `[A]`

Ref: Spec FR-005, FR-007, FR-019, Clarifications Q2; research.md Decision 1, Medicoes de base; data-model.md CatalogItem

- [x] 3.6.1 Descobrir plugins por `find plugins -mindepth 1 -maxdepth 1 -type d` (sem lista fixa) e coletar `plugins/<p>/skills/<s>/SKILL.md`, `plugins/<p>/commands/<c>.md` e `plugins/<p>/agents/<a>.md` — implementado em cstk-index.sh
- [x] 3.6.2 Gerar `kind`, `plugin`, `name`, `description`, `internal` e `source_path` (link relativo a `docs/` com percent-encoding), ordenando por `kind` (skill, command, agent), `plugin` e `name` com `LC_ALL=C` — implementado em cstk-index.sh
- [x] 3.6.3 Omitir o grupo/secao sem fonte (ex.: plugin sem `commands/`) sem heading vazio — implementado em cstk-index.sh
- [x] 3.6.4 Teste: fixture com 2 plugins verificando que todos os itens aparecem com o plugin de origem, que nova skill adicionada aparece na regeneracao seguinte sem edicao manual e que a contagem do catalogo bate com `find` na fixture — evidencia: tests/test_cstk-index.sh 42/42 ok
- [x] 3.6.5 Teste: ordenacao independente de locale (`LC_ALL=pt_BR.UTF-8` externo nao altera a saida) e de ordem de criacao — evidencia: tests/test_cstk-index.sh 42/42 ok

### 3.7 Renderizacao das tres regioes do documento `[A]`

Ref: contracts/generated-document.md; Spec FR-001, FR-019, FR-023; checklists/requirements.md CHK020; quickstart.md Cenarios 1, 12

- [x] 3.7.1 Renderizar a regiao `summary` (tabela de contagens por grupo derivada do disco, ancoras no slug do GitHub, linha de grupo sem fonte omitida) — implementado em cstk-index.sh
- [x] 3.7.2 Renderizar a regiao `features` (tabelas Active, Archived com coluna `Archived on`, Living capabilities; grupo sem nenhuma entrada omite heading e tabela) — implementado em cstk-index.sh
- [x] 3.7.3 Renderizar a regiao `catalog` (Skills com marca `(internal)`, Commands, Agents; regiao vazia, so marcadores, quando nao ha `plugins/`) — implementado em cstk-index.sh
- [x] 3.7.4 Teste: fixture so com `docs/specs/` (catalogo vazio, sem headings Skills/Commands/Agents nem linhas no summary), fixture completa conferindo layout contra `contracts/generated-document.md` e numero de colunas uniforme em todas as tabelas — evidencia: tests/test_cstk-index.sh 42/42 ok
- [x] 3.7.5 Teste: contagens do `summary` iguais as contagens de entradas renderizadas e iguais ao `find` na fixture (SC-001) — evidencia: tests/test_cstk-index.sh 42/42 ok

---

## FASE 4 - Regioes, marcadores, escrita atomica, idempotencia, relatorio e check

### 4.1 Parser e validador de marcadores `[A]`

Ref: Spec FR-013, FR-015; research.md Decision 5; data-model.md GeneratedRegion; checklists/requirements.md CHK005; quickstart.md Cenario 10

- [x] 4.1.1 Implementar o parser awk de `<!-- cstk-index:begin <region> -->` / `<!-- cstk-index:end <region> -->` por igualdade exata de linha, registrando linha e nome de cada marcador — implementado em cstk-index.sh
- [x] 4.1.2 Detectar e recusar com exit 4 (mensagem em stderr citando marcador e linha): begin sem end, end sem begin, end antes do begin, marcador duplicado, regioes aninhadas/entrelacadas e nome de regiao desconhecido — implementado em cstk-index.sh
- [x] 4.1.3 Aplicar a mesma validacao em `generate` e `check`, sem escrita e sem temporario residual em `docs/` — implementado em cstk-index.sh
- [x] 4.1.4 Teste: uma variante por caso de recusa, assert de `cksum` do arquivo inalterado, exit 4, stderr contendo o marcador e a linha e ausencia de `.README.md.cstk-index.*` em `docs/` — evidencia: tests/test_cstk-index.sh 42/42 ok

### 4.2 Composicao do documento (criar, acrescentar, substituir regioes) `[A]`

Ref: Spec FR-013, FR-014, FR-019, US5; research.md Decision 5; contracts/generated-document.md; quickstart.md Cenarios 9, 12

- [x] 4.2.1 Arquivo ausente: criar com cabecalho humano (`# Documentation index` + linha explicativa) e as 3 regioes na ordem summary, features, catalog — implementado em cstk-index.sh
- [x] 4.2.2 Arquivo existente sem marcadores: acrescentar as 3 regioes ao final precedidas de linha em branco, sem tocar o conteudo existente; regiao ausente em arquivo que ja tem outras e acrescentada ao final — implementado em cstk-index.sh
- [x] 4.2.3 Arquivo existente consistente: substituir somente o corpo de cada regiao e preservar byte-a-byte tudo fora dos marcadores (antes, entre e depois) — implementado em cstk-index.sh
- [x] 4.2.4 Teste: quickstart 9 (texto manual sem marcadores preservado; texto manual antes/entre/depois preservado apos nova feature; `added=1`) e comparacao byte-a-byte do conteudo fora das regioes — evidencia: tests/test_cstk-index.sh 42/42 ok
- [x] 4.2.5 Teste: cabecalho humano editado pelo operador nao e reescrito em regeneracoes posteriores — evidencia: tests/test_cstk-index.sh 42/42 ok

### 4.3 Escrita atomica, idempotencia e tratamento de falha `[A]`

Ref: Spec FR-011, FR-016, FR-017, US3 cenario 2; research.md Decision 8; checklists/requirements.md CHK007; quickstart.md Cenarios 2, 13

- [x] 4.3.1 Montar o conteudo final em `mktemp "$DOCS/.README.md.cstk-index.XXXXXX"` no mesmo diretorio, com `trap` removendo o temporario em erro e sinal — implementado em cstk-index.sh
- [x] 4.3.2 Comparar com `cmp -s` ao arquivo atual: igual remove o temporario e retorna `status=unchanged` sem tocar o arquivo (mtime preservado); diferente faz `mv` atomico (`created`/`updated`) — implementado em cstk-index.sh
- [x] 4.3.3 Tratar falha de permissao/`mv` com exit 1, arquivo original intacto e sem temporario residual; aplicar a decisao de 1.5.2 para `docs` ou `docs/README.md` symlink — implementado em cstk-index.sh
- [x] 4.3.4 Teste: segunda geracao sem mudanca produz `status=unchanged added=0 removed=0 changed=0`, `cksum` e mtime iguais (Cenario 2) — evidencia: tests/test_cstk-index.sh 42/42 ok
- [x] 4.3.5 Teste: `chmod a-w docs` com README desatualizado (exit 1, original intacto, sem temporario) e duas geracoes concorrentes em paralelo no mesmo alvo terminando com arquivo igual a uma das duas saidas completas (`cmp` contra as duas referencias) (Cenario 13) — evidencia: tests/test_cstk-index.sh 42/42 ok
- [x] 4.3.6 Teste: `docs/README.md` symlink recusado sem alterar o alvo do link (decisao de 1.5.2) — evidencia: tests/test_cstk-index.sh 42/42 ok

### 4.4 Relatorio de mudancas e modo `check` `[A]`

Ref: Spec FR-009, FR-010, US3; research.md Decision 9; contracts/cli-cstk-index.md Exit codes; data-model.md IndexRunReport; checklists/requirements.md CHK016; quickstart.md Cenario 11

- [x] 4.4.1 Calcular a chave de diff (`<grupo>/<nome>` para features, `current/<arquivo>` para capacidades, `<kind>/<plugin>/<name>` para catalogo) comparando as linhas de entrada da regiao antiga com as novas e produzir `added`, `removed` e `changed` — implementado em cstk-index.sh
- [x] 4.4.2 Imprimir sem `--quiet` as chaves em linhas com prefixo `+`, `-`, `~` antes da linha final; em `created`, todas as entradas contam como `added` — implementado em cstk-index.sh
- [x] 4.4.3 Implementar `check`: nunca escreve, sai 0 (`up-to-date`, ou `nothing-to-index`), 3 (`outdated`) ou 4 (marcadores inconsistentes) — implementado em cstk-index.sh
- [x] 4.4.4 Teste: nova feature entre duas geracoes (`added=1`), feature removida (`removed=1`), feature movida para `_archived/` (1 removida + 1 adicionada) e descricao alterada (`changed=1`) — evidencia: tests/test_cstk-index.sh 42/42 ok
- [x] 4.4.5 Teste: quickstart 11 (`check` exit 0, depois exit 3 com `added=1` e `docs/README.md` inalterado) e invariante I2 (`check` nao cria nem altera arquivo) — evidencia: tests/test_cstk-index.sh 42/42 ok

### 4.5 Teste de rastreabilidade e tempo contra uma copia do portfolio real `[A]`

Ref: Spec SC-001, SC-002, SC-007, SC-008; quickstart.md Cenario 1; checklists/requirements.md CHK024, CHK025

- [x] 4.5.1 No `tests/test_cstk-index.sh`, montar em `mktemp -d` uma copia de `docs/specs/` e `plugins/` do repositorio (excluindo `node_modules`), sem tocar `docs/README.md` do repo real — implementado em cstk-index.sh
- [x] 4.5.2 Gerar sobre a copia e comparar contagens do documento com `find` (ativas, arquivadas, `current/*.md`, skills, commands, agents) e verificar que todo alvo de link existe (SC-001, SC-002) — evidencia: tests/test_cstk-index.sh 42/42 ok
- [x] 4.5.3 Verificar rastreabilidade: para cada linha do catalogo, o nome e o prefixo da descricao existem no arquivo de origem; para cada resumo, o texto e prefixo normalizado de `spec.md` (SC-008, parte automatizada) — evidencia: tests/test_cstk-index.sh 42/42 ok
- [x] 4.5.4 Registrar o tempo da geracao sobre a copia; se passar do limiar de ~5 s, incluir o teste na allowlist de lentos de `tests/run.sh::_is_slow_test` — tempo medido: geracao sobre copia do portfolio real ~1,8 s (< 5 s), mas o test file inteiro leva ~21 s: incluido em run.sh::_is_slow_test
- [x] 4.5.5 Teste: passar a copia por `plugins/cstk/skills/validate-docs-rendered/scripts/validate.sh` e exigir 0 ERRO (FR-023) — evidencia: tests/test_cstk-index.sh 42/42 ok

---

## FASE 5 - Decisoes do operador `{humano}` e ajustes CONDICIONADOS

### 5.1 Obter a decisao do operador sobre CHK031, CHK032 e security CHK008 `{humano}` `[C]`

Ref: checklists/requirements.md CHK031, CHK032; checklists/security.md CHK008; research.md Decision 3 (Alternatives), Decision 11 S3

Tarefa-gate: as tarefas 5.2 a 5.5 NAO iniciam antes de 5.1 concluida. Nao pressupoe a resposta: cada item so e marcado `[x]` no checklist com resposta explicita do operador (nao com a recomendacao do agente). Ao executar esta tarefa em modo autonomo, registrar bloqueio humano (`bloqueios.sh register`) e encerrar a onda; as FASES 6 e 7 nao dependem desta e podem ser executadas antes dela enquanto o operador nao responde.

- [x] 5.1.1 Apresentar ao operador os 3 itens `{humano}` com o texto literal do checklist, as opcoes (manter a regra de resumo vigente x ampliar o conjunto de headings reabrindo a clarify; aceitar x nao aceitar a ausencia de filtro de segredos) e a recomendacao do agente, sem decidir — decisoes do operador 2026-12-06T14:36:58Z (dec-026/dec-027/dec-028)
- [x] 5.1.2 Registrar cada resposta recebida como Clarification datada em `spec.md` e como Decisao auditavel, citando a resposta do operador como fonte — decisoes do operador 2026-12-06T14:36:58Z (dec-026/dec-027/dec-028)
- [x] 5.1.3 Marcar `[x]` em `checklists/requirements.md` (CHK031, CHK032) e `checklists/security.md` (CHK008) apenas os itens respondidos; atualizar a secao Notes (contagem de `{humano}` aguardando) — decisoes do operador 2026-12-06T14:36:58Z (dec-026/dec-027/dec-028)
- [x] 5.1.4 Teste: `grep -c '{humano}' docs/specs/cstk-index/checklists/*.md` com itens `[ ]` restantes igual a zero ou lista explicita dos nao respondidos, e `requirement-coverage.sh` exit 0 apos as Clarifications — decisoes do operador 2026-12-06T14:36:58Z (dec-026/dec-027/dec-028)

### 5.2 CONDICIONADA a CHK032 e CHK031: alinhar texto da spec/research ao conjunto de headings decidido `[M]`

Ref: checklists/requirements.md CHK009 [Ambiguity], CHK010 [Conflict], CHK011 [Gap], CHK031, CHK032; Spec FR-003, Clarifications Q1; research.md Decision 3 e Medicoes de base

Executar SOMENTE o ramo que corresponde a resposta registrada em 5.1. Sem resposta registrada, esta tarefa permanece pendente (nao assumir a recomendacao do agente).

- [x] 5.2.1 Se o operador decidiu MANTER a regra vigente: corrigir o texto de `spec.md` FR-003 e `research.md` Decision 3 para a mesma lista de headings, dizer que a comparacao e exata e que `## Context`/`## Resumo` (4 specs) sao atendidas pelo passo 3, resolvendo CHK009, CHK010 e CHK011 — dec-026 (manter regra)
- [x] 5.2.2 Se o operador decidiu AMPLIAR o conjunto: abrir nova Clarification em `spec.md` com a lista aprovada (citando a resposta), atualizar FR-003 e `research.md` Decision 3 e encaminhar a tarefa 5.3 — nao aplicavel por decisao do operador (dec-026: manter regra)
- [x] 5.2.3 Registrar no ramo nao executado a nota `nao aplicavel por decisao do operador (<ref da resposta>)` — dec-026 (manter regra)
- [x] 5.2.4 Teste: `requirement-coverage.sh` exit 0 e `grep -n 'Visao geral\|Overview\|Context' spec.md research.md` mostrando a mesma lista nos dois documentos — dec-026 (manter regra)

### 5.3 CONDICIONADA a CHK032 = ampliar: ajustar `SUMMARY_HEADINGS` e os testes `[A]`

Ref: checklists/requirements.md CHK032; Spec FR-003 (versao decidida em 5.2.2); tarefa 3.4

Executar somente se a resposta registrada em 5.1 for ampliar; caso contrario marcar `[x]` com a nota `nao aplicavel por decisao do operador (<ref>)`.

- [x] 5.3.1 Alterar a constante `SUMMARY_HEADINGS` em `cstk-index.sh` para a lista aprovada pelo operador (sem acrescentar sinonimos nao listados na resposta) — nao aplicavel por decisao do operador (dec-026: manter regra, sem ampliar SUMMARY_HEADINGS)
- [x] 5.3.2 Atualizar `quickstart.md` Cenario 5 com um caso por sinonimo aprovado — nao aplicavel por decisao do operador (dec-026: manter regra, sem ampliar SUMMARY_HEADINGS)
- [x] 5.3.3 Teste: cenarios em `tests/test_cstk-index.sh` para cada sinonimo aprovado e regressao dos casos da tarefa 3.4; `LC_ALL=C ./tests/run.sh test_cstk-index` verde — nao aplicavel por decisao do operador (dec-026: manter regra, sem ampliar SUMMARY_HEADINGS)

### 5.4 CONDICIONADA a CHK031: registrar o aceite ou a recusa da qualidade reduzida do resumo `[M]`

Ref: checklists/requirements.md CHK031; plan.md Riscos e mitigacoes; research.md Decision 3

- [x] 5.4.1 Se o operador ACEITOU: registrar o trade-off como Gotcha em `plugins/cstk/skills/cstk-index/SKILL.md` (24 specs cuja primeira secao e `## Clarifications` usam a narrativa da primeira User Story), citando a resposta — nao aplicavel por decisao do operador (dec-027: recusado)
- [x] 5.4.2 Se o operador NAO aceitou: abrir Clarification com o criterio de qualidade pedido e encaminhar para 5.2.2/5.3 (nao implementar inferencia de resumo: FR-003 proibe resumo nao rastreavel a arquivo) — dec-027: operador NAO aceitou; criterio = resumo indisponivel, sem inferencia (FR-003, quickstart Cenario 5)
- [x] 5.4.3 Teste: `grep -n 'Clarifications' plugins/cstk/skills/cstk-index/SKILL.md` coerente com a resposta registrada — coerente: SKILL.md nao cita Clarifications (dec-027 recusado); asserido em test_cstk-index.sh

### 5.5 CONDICIONADA a security CHK008: tratamento de segredos no texto copiado `[A]`

Ref: checklists/security.md CHK007 [Gap], CHK008; research.md Decision 11 S3; plugins/cstk/skills/agente-00c-runtime/scripts/secrets-filter.sh

- [x] 5.5.1 Se o operador ACEITOU a ausencia de filtro: registrar a decisao em `spec.md` (Clarification) e `research.md` Decision 11 S3 e manter somente o Gotcha de revisar o diff de `docs/README.md` antes de commitar — nao aplicavel por decisao do operador (dec-028: aplicar o filtro)
- [x] 5.5.2 Se o operador NAO aceitou: redigir FR novo e decisao de design para passar o texto copiado por `secrets-filter.sh scrub` (dependencia da skill `agente-00c-runtime`, que ja esta no mesmo perfil `sdd`), com degradacao definida para script ausente — FR-026 + filtro implementado (scrub em lote com fallback, fail-closed); test scenarios 16_*
- [x] 5.5.3 Se 5.5.2 for escolhido: implementar o filtro em `cstk-index.sh` e declarar a dependencia no `SKILL.md` — FR-026 + filtro implementado (scrub em lote com fallback, fail-closed); test scenarios 16_*
- [x] 5.5.4 Teste: cenario com resumo contendo um padrao de segredo sintetico definido no proprio teste (nunca um segredo real), verificando que o `docs/README.md` gerado nao o contem; no ramo 5.5.1 o cenario e substituido por assert do Gotcha no `SKILL.md` — FR-026 + filtro implementado (scrub em lote com fallback, fail-closed); test scenarios 16_*

---

## FASE 6 - Regeneracao automatica nos commands pai

### 6.1 Redigir o texto normativo unico da secao de regeneracao `[A]`

Ref: contracts/orchestrator-hook.md; Spec FR-020, FR-021, FR-022; research.md Decision 7; checklists/security.md CHK005; quickstart.md Cenario 14

- [x] 6.1.1 Redigir o bloco em prosa/shell: leitura de `.execution.status` e `.execution.termination_reason` via `state-rw.sh get`; dispara so com `concluida` e `concluido`/`concluido_roadmap` — texto normativo unico nas 4 secoes de commands
- [x] 6.1.2 Definir a resolucao do script na ordem projeto (`<projeto>/.claude/skills/cstk-index/`), plugin (`${CLAUDE_PLUGIN_ROOT}/skills/cstk-index/`), global (`~/.claude/skills/cstk-index/`) e a invocacao `cstk-index.sh generate --root "<.execution.target_project_path>" --quiet` com stdout, stderr e exit code capturados — texto normativo unico nas 4 secoes de commands
- [x] 6.1.3 Definir as tres linhas visiveis do resumo final (exit 0: linha do script; script ausente: `cstk-index: indice nao regenerado (skill cstk-index nao instalada)`; exit != 0: `... (exit <n>): <primeira linha do stderr>`) sem propagar exit nem alterar `.execution.*` — texto normativo unico nas 4 secoes de commands
- [x] 6.1.4 Explicitar na prosa: nenhum `git add`/`git commit` (H1), no maximo um disparo por execucao `/agente-00c` (H3) e posicao APOS o Cleanup/liberacao do lock — texto normativo unico nas 4 secoes de commands
- [x] 6.1.5 Teste: revisar o bloco contra os invariantes H1 a H3 de `contracts/orchestrator-hook.md` (checagem manual registrada na Decisao da tarefa) — checagem manual H1-H3 contra contracts/orchestrator-hook.md: H1 sem git add/commit, H2 sem escrita em .execution.* nem propagacao de exit, H3 um disparo por execucao (command pai); coberta por test_command-cstk-index-hook.sh

### 6.2 Inserir a secao nos commands `feature-00c` e `feature-00c-resume` `[A]`

Ref: contracts/orchestrator-hook.md (Onde); research.md Decision 7; plugins/cstk/commands/feature-00c.md `### 6. Cleanup`; plugins/cstk/commands/feature-00c-resume.md `### 5. Cleanup`

- [x] 6.2.1 Reconferir os headings por `grep -n '^### ' plugins/cstk/commands/feature-00c.md plugins/cstk/commands/feature-00c-resume.md` (posicao exata pos-Cleanup, antes da apresentacao final) — secoes 6.bis / 5.bis (feature) e 5.quinquies / 8.quater (agente); prompts-base intocados
- [x] 6.2.2 Inserir a secao nova apos `### 6. Cleanup` em `feature-00c.md` e apos `### 5. Cleanup` em `feature-00c-resume.md`, com o mesmo texto normativo — secoes 6.bis / 5.bis (feature) e 5.quinquies / 8.quater (agente); prompts-base intocados
- [x] 6.2.3 NAO editar os prompts-base `plugins/cstk/agents/agente-00c-*.md` (paridade congelada por `tests/test_orchestrator-slim-parity.sh`) — secoes 6.bis / 5.bis (feature) e 5.quinquies / 8.quater (agente); prompts-base intocados
- [x] 6.2.4 Teste: `LC_ALL=C ./tests/run.sh orchestrator-slim` e os testes `test_command-*` existentes continuam verdes apos a insercao — evidencia: run.sh orchestrator-slim PASS 16/0; command-wave-summary PASS 20/0; test_command- PASS

### 6.3 Inserir a secao nos commands `agente-00c` e `agente-00c-resume` `[A]`

Ref: contracts/orchestrator-hook.md (Onde); Spec FR-020, H3; plugins/cstk/commands/agente-00c.md `### 5.ter Liberacao do lock`; plugins/cstk/commands/agente-00c-resume.md `### 8.ter`

- [x] 6.3.1 Reconferir os headings por `grep -n '^### ' plugins/cstk/commands/agente-00c.md plugins/cstk/commands/agente-00c-resume.md` — secoes 6.bis / 5.bis (feature) e 5.quinquies / 8.quater (agente); prompts-base intocados
- [x] 6.3.2 Inserir a secao apos `### 5.ter Liberacao do lock` e antes de `### 6. Apresentacao do resultado` em `agente-00c.md`; apos `### 8.ter Encerramento do servidor MCP em estado terminal` e antes de `### 9. Apresentar resultado ao operador` em `agente-00c-resume.md` — secoes 6.bis / 5.bis (feature) e 5.quinquies / 8.quater (agente); prompts-base intocados
- [x] 6.3.3 Confirmar que a secao dispara uma vez por execucao e nao por feature interna (so o command pai observa o terminal da execucao inteira) — secoes 6.bis / 5.bis (feature) e 5.quinquies / 8.quater (agente); prompts-base intocados
- [x] 6.3.4 Teste: `LC_ALL=C ./tests/run.sh orchestrator-slim` e `./tests/run.sh command-wave-summary` verdes (ordem das secoes de resumo de onda preservada) — evidencia: run.sh orchestrator-slim PASS 16/0; command-wave-summary PASS 20/0; test_command- PASS

### 6.4 Teste estatico da integracao nos 4 commands `[A]`

Ref: quickstart.md Cenario 14; tests/test_command-wave-summary.sh (padrao); tests/run.sh `_is_internal_test`; Spec FR-021, FR-022, SC-006

- [x] 6.4.1 Criar `tests/test_command-cstk-index-hook.sh` no padrao de `tests/test_command-wave-summary.sh` com asserts sobre os 4 commands: a secao existe e cita a condicao `concluida` + `concluido|concluido_roadmap` — tests/test_command-cstk-index-hook.sh 6/6; registrado em run.sh::_is_internal_test; --check-coverage zero orfaos
- [x] 6.4.2 Assert de posicao por numero de linha: depois do Cleanup/liberacao do lock e antes da apresentacao final em cada command — tests/test_command-cstk-index-hook.sh 6/6; registrado em run.sh::_is_internal_test; --check-coverage zero orfaos
- [x] 6.4.3 Asserts negativos: a secao nao contem `git add`/`git commit` nem escrita em `.execution.*`; trata script ausente e exit != 0 como linha visivel sem propagar exit — tests/test_command-cstk-index-hook.sh 6/6; registrado em run.sh::_is_internal_test; --check-coverage zero orfaos
- [x] 6.4.4 Registrar o teste em `tests/run.sh::_is_internal_test` (existence-guarded ao command portador, mesmo padrao de `test_command-wave-summary.sh`) e rodar `./tests/run.sh --check-coverage` sem orfaos — tests/test_command-cstk-index-hook.sh 6/6; registrado em run.sh::_is_internal_test; --check-coverage zero orfaos

---

## FASE 7 - Skill, perfis, contagens e documentacao

### 7.1 Escrever o `SKILL.md` da skill `cstk-index` `[A]`

Ref: Spec FR-009, FR-010; plan.md Project Structure; research.md Decision 1, Decision 11 S2/S3; precedente plugins/cstk/skills/cstk-init/SKILL.md; Constitution III

- [x] 7.1.1 Criar `plugins/cstk/skills/cstk-index/SKILL.md` com frontmatter (`name: cstk-index`, `description` como trigger condition com clausula `Skip`, `argument-hint`, `allowed-tools` minimo: Read, Bash) e fluxo enxuto: executar o script, relatar o resultado, nunca editar `docs/README.md` a mao nas regioes geradas — plugins/cstk/skills/cstk-index/SKILL.md
- [x] 7.1.2 Documentar uso `/cstk-index` (gera), modo verificacao (`check`, exit 0/3/4 consumivel por script), exit codes e a linha final de status — plugins/cstk/skills/cstk-index/SKILL.md
- [x] 7.1.3 Redigir `## Gotchas`: autolink de URL nua (S2), conteudo nao versionado entrando no README e revisao do diff antes de commitar (S3), regioes entre marcadores sao reescritas, symlinks ignorados, `--root`, nenhum commit automatico — plugins/cstk/skills/cstk-index/SKILL.md
- [x] 7.1.4 Teste: criar cenario estatico em `tests/test_cstk-index.sh` (ou teste interno proprio) verificando frontmatter valido, secao `## Gotchas`, tamanho enxuto e que todo caminho/flag citado existe — scenario_skill_md_frontmatter_gotchas_e_flags_existentes (43/43 ok)

### 7.2 Registrar a skill nos perfis e atualizar as contagens de perfil `[A]`

Ref: research.md Decision 10; scripts/profiles.txt.in (`sdd:cstk-init`, comentario das linhas 40-60); tests/cstk/test_build-release.sh (`esperado 18`); tests/cstk/test_quickstart-e2e.sh (contagem 18); checklist de memoria "mudanca de profile bumpa test count"

- [x] 7.2.1 Acrescentar em `scripts/profiles.txt.in` `sdd:cstk-index` e `complementary:cstk-index` com comentario explicando que o hook automatico precisa da skill instalada no perfil default — profiles.txt.in sdd:/complementary:cstk-index; test_build-release (19), test_quickstart-e2e (19), README/docs atualizados; regen.sh rodado
- [x] 7.2.2 Levantar por `grep -rn` todo teste/documento que fixa as contagens de perfil (sdd 18, complementary 12, all 31) e atualizar: `tests/cstk/test_build-release.sh` (sdd 18 para 19), `tests/cstk/test_quickstart-e2e.sh`, demais achados — profiles.txt.in sdd:/complementary:cstk-index; test_build-release (19), test_quickstart-e2e (19), README/docs atualizados; regen.sh rodado
- [x] 7.2.3 Regenerar as fixtures de release (`tests/cstk/fixtures/regen.sh`) porque o catalogo mudou (fixtures de release sao cacheadas) — profiles.txt.in sdd:/complementary:cstk-index; test_build-release (19), test_quickstart-e2e (19), README/docs atualizados; regen.sh rodado
- [x] 7.2.4 Teste: `LC_ALL=C ./tests/run.sh build-release`, `quickstart-e2e` e `test_install` verdes com as contagens novas — evidencia: build-release PASS 11/0, quickstart-e2e PASS 5/0, test_install PASS 37/0

### 7.3 Atualizar README, docs e ajuda do CLI `[M]`

Ref: Spec FR-024; tests/test_doc-counts.sh; README.md (tabela de skills, linhas de perfil); README.pt-BR.md; docs-site/manual/profiles.md; docs/sdd-pipeline.md e docs/sdd-pipeline.pt-BR.md; cli/lib/install.sh (texto de ajuda dos perfis)

- [x] 7.3.1 Acrescentar a skill `cstk-index` na tabela de skills de `README.md` e `README.pt-BR.md` (nome, gatilho, descricao curta) e ajustar as linhas de perfil e o total de skills com os numeros derivados por `tests/test_doc-counts.sh` (nunca digitados de memoria) — README.md/README.pt-BR.md/docs-site/manual/profiles.md/docs/sdd-pipeline*.md/cli/lib/install.sh
- [x] 7.3.2 Atualizar `docs-site/manual/profiles.md`, `docs/sdd-pipeline.md`, `docs/sdd-pipeline.pt-BR.md` e o texto de ajuda de `cli/lib/install.sh` com a skill e as contagens novas — README.md/README.pt-BR.md/docs-site/manual/profiles.md/docs/sdd-pipeline*.md/cli/lib/install.sh
- [x] 7.3.3 Se o `CLAUDE.md` local estiver em uso (arquivo per-usuario, nao versionado), atualizar a contagem e a lista de skills; nao incluir no conjunto de arquivos da tarefa — CLAUDE.md local atualizado (arquivo gitignored, fora do conjunto)
- [x] 7.3.4 Teste: `LC_ALL=C ./tests/run.sh doc-counts` verde e `grep -rn 'cstk-index' README.md README.pt-BR.md` presente nas duas linguas — evidencia: doc-counts PASS 3/0; cstk-index presente nos dois READMEs

### 7.4 Evals de trigger da skill `[M]`

Ref: plugins/cstk/skills/cstk-init/evals/triggers.jsonl (formato); tests/trigger-eval/gen-eval-cases.sh; tests/trigger-eval/negatives.jsonl

- [x] 7.4.1 Criar `plugins/cstk/skills/cstk-index/evals/triggers.jsonl` no formato `{"query": ..., "expect": "cstk-index"}` com consultas diretas, indiretas e adversariais (sem a palavra-chave) em pt-BR e en — triggers.jsonl (10 consultas), 4 negativos, gen-eval-cases.sh (154 cases)
- [x] 7.4.2 Conferir `tests/trigger-eval/negatives.jsonl` para consultas de skills proximas (`review-features`, `presentation`, `reconcile-docs`, `cstk-init`) que NAO devem disparar `cstk-index` — triggers.jsonl (10 consultas), 4 negativos, gen-eval-cases.sh (154 cases)
- [x] 7.4.3 Regenerar os casos com `tests/trigger-eval/gen-eval-cases.sh` (arquivos gerados em `plugins/cstk/evals/cstk-index/NNN/case.yaml`, nunca editados a mao) — triggers.jsonl (10 consultas), 4 negativos, gen-eval-cases.sh (154 cases)
- [x] 7.4.4 Teste: o gerador roda sem erro e os casos novos aparecem no listing do harness de evals (verificado por `git status` e pelos testes que cobrem `plugins/cstk/evals`) — gen-eval-cases.sh --check: em sync

### 7.5 Entrada de CHANGELOG com link de referencia `[M]`

Ref: CHANGELOG.md (convencao de link de referencia por versao); plan.md Constitution Check I (bump MINOR, sem BREAKING)

- [x] 7.5.1 Acrescentar a entrada da versao nova (MINOR) descrevendo a skill `cstk-index`, o hook automatico best-effort e as contagens de perfil; a versao exata e atribuida pelo fluxo de release do repositorio — CHANGELOG [10.28.0] (MINOR) + link de referencia
- [x] 7.5.2 Acrescentar a linha `[X.Y.Z]: https://github.com/JotJunior/cstk/releases/tag/vX.Y.Z` no topo do bloco de referencias e conferir que a tag bate com a versao do header — CHANGELOG [10.28.0] (MINOR) + link de referencia
- [x] 7.5.3 Teste: o comando `comm -23` de checagem de versoes sem ref (documentado no CLAUDE.md do repo) nao lista a versao nova — comm -23 sem versoes sem ref

---

## FASE 8 - Validacao final

### 8.1 Primeira geracao real de `docs/README.md` e medicao `[A]`

Ref: quickstart.md Cenario 1; Spec SC-001, SC-002, SC-005, SC-007, FR-023; contracts/generated-document.md (Validacao)

- [x] 8.1.1 Confirmar que `docs/README.md` nao existe e rodar `time sh plugins/cstk/skills/cstk-index/scripts/cstk-index.sh generate --root .`; conferir `status=created` — evidencia: docs/README.md ausente antes; `generate --root .` => status=created added=129; tempo medido 1,7 s (SC-007 <= 10 s; 66 spec.md, 12 ativas + 56 arquivadas + 11 vivas, 35 skills + 7 commands + 8 agents)
- [x] 8.1.2 Comparar as contagens do documento com `find` para cada grupo (ativas, `_archived/`, `current/*.md`, skills, commands, agents) e registrar os valores medidos — evidencia: find ativas=12 arquivadas=56 vivas=11 skills=35 commands=7 agents=8 == linha final do relatorio
- [x] 8.1.3 Rodar `sh plugins/cstk/skills/validate-docs-rendered/scripts/validate.sh docs/README.md` exigindo 0 ERRO; registrar o tempo medido para SC-007 (sem estimativa) — evidencia: validate.sh docs/README.md => ERRO 0, AVISO 0; tempo SC-007 registrado em 8.1.1
- [x] 8.1.4 Verificar manualmente SC-005: de `docs/README.md`, a spec e o plano de uma feature qualquer sao alcancaveis em ate 2 navegacoes — SC-005 verificado: de docs/README.md, a spec e o plano de cada feature sao links diretos (1 navegacao, <= 2)
- [x] 8.1.5 Teste: segunda geracao `status=unchanged` e `docs/README.md` NAO e commitado por esta tarefa (alteracao fica no working tree para o operador) — evidencia: segunda geracao status=unchanged; docs/README.md fica untracked no working tree, sem commit

### 8.2 Auditoria de veracidade do documento gerado (SC-008) `[A]`

Ref: Spec SC-008, FR-007, Constitution VI; checklists/requirements.md CHK025; subagente `data-veracity-verifier`

- [x] 8.2.1 Invocar o subagente `data-veracity-verifier` sobre `docs/README.md` com `allowed_sources` = `docs/specs/**`, `plugins/**` e os proprios arquivos citados (sem passar o raciocinio da implementacao) — data-veracity-verifier executado sobre docs/README.md (6 contagens, 22 features, 11 capacidades, 35 itens de catalogo amostrados)
- [x] 8.2.2 Registrar o veredito (`clean` ou `has_unsourced`) em Decisao; item UNSOURCED vira correcao do gerador, nunca edicao manual da regiao gerada — veredito has_unsourced com 1 item: progresso 146/162 da propria cstk-index defasado (staleness; tasks.md editado apos a geracao); corrigido regenerando o documento (dec-030); nenhum dado inventado
- [x] 8.2.3 Teste: reexecutar 4.5.3 (rastreabilidade automatica) contra o documento real e exigir 0 itens sem fonte — rastreabilidade automatica (scenario_4_5, portfolio real) verde; documento regenerado apos a ultima edicao de tasks.md

### 8.3 Executar o quickstart completo e o gate de testes `[A]`

Ref: quickstart.md Cenarios 1 a 14; CLAUDE.md do repo (Como testar scripts shell); gate declarado `LC_ALL=C ./tests/run.sh --fast`

- [x] 8.3.1 Rodar `LC_ALL=C ./tests/run.sh test_cstk-index`, `test_command-cstk-index-hook` e `test_doc-counts` e conferir cobertura dos cenarios 2 a 14 do quickstart — test_cstk-index.sh 43/43, test_command-cstk-index-hook.sh 6/6, test_doc-counts 3/3 (cenarios 2-16 do quickstart cobertos)
- [x] 8.3.2 Rodar `./tests/run.sh --check-coverage` (exit 0, sem scripts orfaos nem testes orfaos) — ./tests/run.sh --check-coverage: "Cobertura completa: zero orfaos."
- [x] 8.3.3 Rodar `gate-verify.sh run --state-dir $STATE_DIR` (executa `LC_ALL=C ./tests/run.sh --fast`) e exigir verde antes do `end --advance` — gate-verify.sh run: gate=pass exit=0 wave=onda-006; summary=# PASS: 4424  FAIL: 0  ERROR: 0  ORPHANS: 0  TIME: 1489s
- [x] 8.3.4 Se houver FAIL, parar e reportar sem commitar; nunca tail no output da suite (usar log em arquivo) — nao aplicavel: nenhum FAIL no gate

### 8.4 Fechar checklists e consolidar o backlog `[M]`

Ref: checklists/requirements.md; checklists/security.md; Spec FR-024

- [x] 8.4.1 Marcar `[x]` os itens `{auto}` restantes resolvidos pelas tarefas (CHK009, CHK010, CHK011 so se 5.2 foi executada com resposta do operador; security CHK007 so conforme 5.5) — todos os itens {auto} dos dois checklists marcados [x] (security CHK007 fechado pela implementacao do filtro, FR-026)
- [x] 8.4.2 Manter `[ ]` qualquer item `{humano}` sem resposta explicita registrada em 5.1; nunca marcar por inferencia — nenhum {humano} restante: CHK031/CHK032/security CHK008 responderam via dec-026/027/028
- [x] 8.4.3 Atualizar as secoes Notes dos dois checklists e o Resumo Quantitativo deste `tasks.md` com os totais reais — Notes dos checklists atualizadas; Resumo Quantitativo conferido: 38 tarefas / 162 subtarefas
- [x] 8.4.4 Teste: `validate-tasks-template.sh` sobre este `tasks.md` com exit 0 e `grep -c '- \[ \]' tasks.md` coerente com o Resumo Quantitativo — validate-tasks-template.sh exit 0 (critical=0 warning=0); 0 subtarefas pendentes, coerente com o Resumo Quantitativo (38/162)

---

## Matriz de Dependencias

```mermaid
flowchart TD
    F1[Fase 1 - Fechamento de requisitos]
    F2[Fase 2 - Esqueleto da skill e do CLI]
    F3[Fase 3 - Coleta e renderizacao]
    F4[Fase 4 - Marcadores, escrita atomica, check]
    F5[Fase 5 - Decisoes do operador e ajustes condicionados]
    F6[Fase 6 - Regeneracao automatica nos commands]
    F7[Fase 7 - Skill, perfis, contagens e docs]
    F8[Fase 8 - Validacao final]

    F1 --> F2
    F2 --> F3
    F3 --> F4
    F3 --> F5
    F4 --> F6
    F4 --> F7
    F5 --> F7
    F5 --> F8
    F6 --> F8
    F7 --> F8
```

Notas da matriz: a FASE 5 depende de 5.1 (resposta do operador) e nao bloqueia as FASES 6 e 7 a nao ser pela tarefa 5.4.1 (Gotcha do `SKILL.md`, parte de 7.1) e 5.5.3 (declaracao de dependencia no `SKILL.md`); o resto de 7.1 pode seguir sem resposta. Nenhuma tarefa de aprovacao de dependencia de biblioteca existe neste backlog (sem decisao estrutural de stack pendente: linguagem fixada pela constitution).

## Resumo Quantitativo

| Fase | Tarefas | Subtarefas | Criticidade |
|------|---------|------------|-------------|
| 1 - Fechamento de requisitos | 6 | 23 | C, A, M |
| 2 - Esqueleto da skill e do CLI | 2 | 11 | A, C |
| 3 - Coleta e renderizacao | 7 | 33 | A, C |
| 4 - Marcadores, escrita atomica, check | 5 | 25 | A |
| 5 - Decisoes do operador e ajustes condicionados | 5 | 18 | C, A, M |
| 6 - Regeneracao automatica nos commands | 4 | 17 | A |
| 7 - Skill, perfis, contagens e docs | 5 | 19 | A, M |
| 8 - Validacao final | 4 | 16 | A, M |
| **Total** | **38** | **162** | - |

## Escopo Coberto

| Item | Descricao | Fase |
|------|-----------|------|
| FR-001, FR-004, FR-012 | Grupos ativas/arquivadas/vivas, data de arquivamento, ordenacao deterministica | 3 |
| FR-002, FR-008 | Artefatos existentes como links e progresso de tarefas | 3 |
| FR-003 | Resumo por precedencia, 200 caracteres, `resumo indisponivel` (regra vigente; ampliacao condicionada a CHK032) | 3, 5 |
| FR-005, FR-006 | Catalogo de skills, commands e agents de todo `plugins/*`, skill interna por sinal explicito | 3 |
| FR-007, FR-018 | Dados derivados do disco, `nao medido`, escape de Markdown | 2, 3 |
| FR-009, FR-010 | Comando `/cstk-index` com relatorio e modo de verificacao | 2, 4, 7 |
| FR-011, FR-016 | Idempotencia e escrita atomica | 4 |
| FR-013, FR-014, FR-015 | Regioes por marcadores, preservacao de texto manual, recusa de marcadores inconsistentes | 4 |
| FR-017, FR-019 | Escrita confinada a `docs/README.md`, symlinks, fontes ausentes | 1, 2, 3 |
| FR-020, FR-021, FR-022 | Regeneracao automatica best-effort nos 4 commands pai, sem commit | 6 |
| FR-023, FR-024 | Validacao de renderizacao e testes/contagens consistentes | 4, 7, 8 |
| SC-001 a SC-008 | Verificacao automatizada e auditoria de veracidade | 4, 8 |
| Gaps dos checklists `{auto}` | requirements CHK008, CHK012, CHK013, CHK017, CHK024, CHK025; security CHK006 | 1 |
| Itens `{humano}` | requirements CHK031, CHK032; security CHK008 (e dependentes CHK009-CHK011, security CHK007) | 5 |

## Escopo Excluido

| Item | Descricao | Motivo |
|------|-----------|--------|
| Gemeo pt-BR de `docs/README.md` | Versao em portugues do indice | Assumption da spec: indice somente em ingles nesta feature |
| Substituir `README.md` da raiz e `review-features` | Relatorio de portfolio com recomendacoes | Assumption da spec: o indice e um mapa navegavel, sem juizo de valor |
| Subcomando `cstk index` no binario | Entrega via `cli/lib/` | research.md Decision 1: o binario nao viaja no plugin nativo |
| Slash command em `plugins/cstk/commands/cstk-index.md` | Entrega por command | research.md Decision 1: commands reservados aos orquestradores/roadmap |
| Edicao dos prompts-base dos orquestradores | `plugins/cstk/agents/agente-00c-*.md` | Paridade congelada por `tests/test_orchestrator-slim-parity.sh`; gatilho vive nos commands pai |
| Commit automatico de `docs/README.md` | Commit/push da regeneracao | FR-022: a alteracao fica no working tree para revisao do operador |
| Decisao dos itens `{humano}` pelo agente | CHK031, CHK032, security CHK008 | Sem resposta do operador; backlog apenas condiciona (FASE 5) |
| Publicacao da release | Tag, PR e sincronizacao do catalogo instalado | Fora do backlog de feature; segue o fluxo de release do repositorio |
