# Requirements Checklist: cstk-index

**Purpose**: Validar a QUALIDADE dos requisitos de `cstk-index` (completude, clareza, consistencia, mensurabilidade) antes de `create-tasks`. Nao valida implementacao.
**Created**: 2026-12-06
**Feature**: [spec.md](../spec.md)
**Gate deterministico**: `requirement-coverage.sh spec.md` -> `RESULT|spec.md|requirements=24|covered=24|errors=0` (exit 0, zero `FINDING`).

## Completude de requisitos

- [x] CHK001 - Esta definido o que pertence a cada grupo (ativa, arquivada, capacidade viva) e o que acontece com pasta sem `spec.md`? [Completude, Spec §FR-001, Spec §Assumptions, Spec §Edge Cases] {auto}
- [x] CHK002 - Estao enumerados os artefatos linkaveis e a proibicao de link para artefato ausente? [Completude, Spec §FR-002; lista e ordem fixas em data-model.md `artifacts`] {auto}
- [x] CHK003 - A regra de contagem de tarefas cobre estados alem de `[ ]`/`[x]` (ex.: `[~]`)? [Completude, Spec §FR-008 so diz "checkboxes"; resolvido em data-model.md FeatureEntry `tasks_done/tasks_total`: `[xX]` concluida, `[~]` conta no total] {auto}
- [x] CHK004 - Esta definido o valor exibido quando a pasta arquivada nao tem prefixo de data? [Completude, Spec §FR-004 + Spec §FR-007; data-model.md `archived_on` = `nao medido`; research.md: 22 das 56 pastas arquivadas sem prefixo] {auto}
- [x] CHK005 - Esta definido o comportamento quando uma regiao tem so um dos marcadores ou quando so algumas regioes existem? [Completude, Spec §FR-014/FR-015 nao detalham; research.md Decision 5] {auto}
- [x] CHK006 - Esta definido o comportamento quando nenhuma fonte existe e quando so uma delas existe? [Completude, Spec §FR-019, Spec §Edge Cases] {auto}
- [x] CHK007 - Os modos de falha de escrita (somente leitura, interrupcao, concorrencia) tem requisito e cenario de teste? [Completude, Spec §FR-016, Spec §Edge Cases; quickstart.md Cenario 13] {auto}
- [x] CHK008 - [Gap] Existe criterio de sucesso mensuravel para atomicidade/concorrencia (FR-016) e para injecao de Markdown (FR-018)? Os SC-001..SC-008 nao os cobrem; so FR-024 (lista nao exaustiva) e quickstart Cenarios 8/13. [Gap, Spec §FR-016, Spec §FR-018, Spec §Success Criteria] {auto}

## Clareza de requisitos

- [x] CHK009 - [Ambiguity] A comparacao de heading do FR-003 e exata ou por prefixo? research.md Decision 3 diz "exata (sem sinonimos)", mas a medicao de base conta 22 specs por prefixo (`grep '^## Contexto'`) contra 16 por heading exato; 6 variantes (`Contexto e escopo`, `Contexto e evidencia`, `Contexto e motivacao`, `Contexto e Problema`, `Contexto verificado (...)`, `Contexto (background, ...)`) caem no passo 3. Em 2 delas (`_archived/model-routing-por-onda`, `_archived/2026-09-09-converge-must-coverage-fail-closed`) a secao nao e o primeiro H2, entao o texto pode divergir. [Ambiguity, Spec §FR-003, research.md §Decision 3 + Medicoes de base] {auto}
- [x] CHK010 - [Conflict] O FR-003 lista `## Visao geral`/`## Overview`, mas research.md Decision 3 acrescenta `## Visão geral` (acentuado; 3 specs). Spec e pesquisa divergem sobre o conjunto de headings aceitos. [Conflict, Spec §FR-003, research.md §Decision 3] {auto}
- [x] CHK011 - [Gap] PONTO ABERTO DA ONDA-003 (`## Context` x1, `## Resumo` x3): a regra nao os nomeia. Avaliacao: NAO e gap funcional hoje — nas 4 specs a secao e o primeiro H2 e antes dela so ha H1 + linhas de metadado em negrito, entao o passo 3 devolve o mesmo paragrafo; nunca ha fabricacao (Principio VI preservado). Resta gap editorial de severidade baixa: a spec nao declara que esses 4 casos sao atendidos so por acidente do passo 3. Destino: tarefa de especificacao junto com CHK009/CHK010. [Gap, Spec §FR-003, research.md §Decision 3] {auto}
- [x] CHK012 - [Ambiguity] FR-001 manda ordenar "por nome"; data-model.md fixa a chave de ordenacao como `dir_name`, que nas arquivadas comeca pelo prefixo de data — a ordem exibida e por data de arquivamento, nao pelo nome mostrado. A spec nao diz qual das duas e a intencao. [Ambiguity, Spec §FR-001, data-model.md §FeatureEntry] {auto}
- [x] CHK013 - [Ambiguity] A Assumption fixa "rotulos e cabecalhos em ingles", mas os FRs exigem literais em pt-BR sem acento (`nao medido`, `sem spec`, `resumo indisponivel`, `nao documentado`). A spec nao afirma que esses placeholders permanecem em pt-BR dentro do documento em ingles. [Ambiguity, Spec §Assumptions, Spec §FR-003/FR-005/FR-007] {auto}
- [x] CHK014 - O limite do resumo e quantificado? [Clareza, Spec §FR-003: 200 caracteres, fronteira de palavra, uma linha] {auto}
- [x] CHK015 - O sinal de skill interna e inequivoco e fonte-derivado (sem lista digitada)? [Clareza, Spec §FR-006, Spec §Clarifications Q2] {auto}
- [x] CHK016 - A saida do modo de verificacao e distinguivel de erro de E/S e de marcador inconsistente? [Clareza, Spec §FR-010 diz "falha distinguivel"; contracts/cli-cstk-index.md: exit 3 = outdated, 1/2/4 = erros] {auto}

## Consistencia de requisitos

- [x] CHK017 - [Conflict] O titulo da User Story 4 inclui "e o fluxo por feature do `/agente-00c`", mas FR-020 e Clarifications Q3 exigem UMA regeneracao ao fim do `/agente-00c` e proibem regenerar a cada feature interna. A narrativa da story contradiz o FR. [Conflict, Spec §User Story 4, Spec §FR-020, Spec §Clarifications Q3] {auto}
- [x] CHK018 - Os desfechos que disparam a regeneracao sao os mesmos em Clarifications e FR-020/FR-022? [Consistencia, Spec §Clarifications Q3 x Spec §FR-020/FR-022: `concluido`, `concluido_roadmap`; nunca aborto nem bloqueio humano] {auto}
- [x] CHK019 - "Sem commit proprio" e coerente entre US4.4, FR-022 e a Assumption de commit atomico? [Consistencia, Spec §US4 cenario 4, Spec §FR-022, Spec §Assumptions] {auto}
- [x] CHK020 - "Omitir secao sem fonte" (FR-019, Edge Cases) e "marcacao `sem spec`" (Assumptions, Edge Cases) sao consistentes entre si? [Consistencia, Spec §FR-019, Spec §Assumptions, Spec §Edge Cases; contracts/generated-document.md] {auto}

## Qualidade dos criterios de aceite

- [x] CHK021 - Cada requisito funcional tem pelo menos um cenario de aceite rastreavel? [Cobertura, gate `requirement-coverage.sh`: requirements=24 covered=24 errors=0] {auto}
- [x] CHK022 - SC-001..SC-004 sao verificaveis por comparacao automatica (contagem em disco x entradas; validador de links; `cmp`; diff fora dos marcadores)? [Mensurabilidade, Spec §SC-001..SC-004] {auto}
- [x] CHK023 - SC-005 ("no maximo 2 cliques") e objetivamente verificavel? [Mensurabilidade, Spec §SC-005; FR-002 garante link direto para spec/plan a partir do README = 1 navegacao] {auto}
- [x] CHK024 - [Ambiguity] SC-007 limita a 10 s, mas "maquina de desenvolvimento comum" e "centenas de pastas e arquivos" nao tem referencia mensuravel. [Ambiguity, Spec §SC-007] {auto}
- [x] CHK025 - [Ambiguity] SC-008 exige "auditoria de veracidade", mas nem a spec nem o plano dizem quem/como executa (o subagente `data-veracity-verifier` existe no toolkit mas nao e referenciado). [Ambiguity, Spec §SC-008, plan.md §Constitution Check VI] {auto}

## Cobertura de cenarios e edge cases

- [x] CHK026 - Os fluxos de excecao relevantes tem requisito: marcador malformado, permissao, falha do gerador no hook, fonte ausente? [Cobertura, Spec §FR-015, Spec §FR-016, Spec §FR-021, Spec §FR-019] {auto}
- [x] CHK027 - Texto de origem com `|`, quebra de linha, crases e nomes com espaco tem requisito e regra de escape? [Cobertura, Spec §Edge Cases, Spec §FR-018; research.md §Decision 6] {auto}
- [x] CHK028 - Colisao de nomes apos remover o prefixo de data e deterministica? [Edge Case, data-model.md `Diff key = <group>/<dir_name>` e ordenacao por `dir_name`; medicao: 0 nomes duplicados entre `docs/specs/` e `_archived/` apos remover prefixo] {auto}

## Dependencias, premissas e escopo

- [x] CHK029 - As premissas de descoberta (`plugins/*`), idioma do documento, forma de entrega e politica de commit estao documentadas? [Premissas, Spec §Assumptions, Spec §Clarifications Q2] {auto}
- [x] CHK030 - O escopo exclui explicitamente substituir o `README.md` da raiz e `review-features`? [Escopo, Spec §Assumptions (ultimo item)] {auto}
- [x] CHK031 - Aceita o dono do produto a qualidade reduzida do resumo nas 24 specs cuja primeira secao e `## Clarifications` (resumo vem da narrativa da primeira User Story, nao de uma secao de contexto)? [Risco, plan.md §Riscos e mitigacoes, research.md §Decision 3] {humano}
- [x] CHK032 - Quer o dono do produto ampliar a regra de resumo com sinonimos (`Context`, `Resumo`, `Contexto e ...`, `Visão geral`), aceitando reabrir a resposta fixada na clarify, ou manter a regra atual (fallback seguro, nunca fabrica)? Recomendacao do agente: manter a regra e apenas corrigir o texto da spec (CHK009-CHK011). [Decisao de produto, Spec §Clarifications Q1, research.md §Decision 3 Alternatives] {humano}

## Notes

- Itens `{auto}` resolvidos pelas tarefas 1.1-1.5 e 5.2 (alteracoes em `spec.md` FR-001, FR-003, US4, SC-007..SC-010, Assumptions e FR-025/FR-026; `research.md` Decision 3 e 11; `plan.md`; `quickstart.md`).
- `{humano}` CHK031 e CHK032 RESPONDIDOS pelo operador em 2026-12-06T14:36:58Z (dec-026: manter a regra sem sinonimos; dec-027: recusar resumo derivado da primeira User Story -> `resumo indisponivel`). Registrados como Clarifications em `spec.md`.
- Resolucao atual: todos os itens `[x]`; 0 `{auto}` abertos; 0 `{humano}` aguardando.
