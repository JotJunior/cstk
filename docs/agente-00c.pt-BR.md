[English](./agente-00c.md) · **Português (pt-BR)**

# Agente-00C — orquestrador autônomo da pipeline SDD

> **Trilha avançada.** Não é necessário para o uso básico do toolkit (ver
> [Comece aqui](../README.pt-BR.md#comece-aqui)). Subsistemas de suporte:
> [Sessões paralelas](./cstk-session.pt-BR.md) e
> [Memória de conhecimento](./cstk-recall.pt-BR.md).

> **Status: funcional e em uso pelo mantenedor** — porém **sem suíte de
> testes automatizada dos agentes custom** (validação por execuções reais,
> decisão consciente do briefing). Para adoção externa, trate como
> **experimental**: é um experimento pessoal de orquestração autônoma, não
> um produto com garantias de suporte. O backlog original (já concluído) está
> em [`specs/_archived/agente-00c/`](./specs/_archived/agente-00c/)
> (44 tarefas, 9 fases); a feature evoluiu muito desde então — ver
> feature-00c, model-routing e a memória de conhecimento.

O `agente-00C` é um **orquestrador autônomo** da pipeline SDD do toolkit:
você invoca `/agente-00c` com uma descrição curta de POC/MVP e ele conduz
`briefing → constitution → specify → clarify → plan → checklist →
create-tasks → execute-task → converge → review-task → review-features`, **pausando
apenas em bloqueios reais** (decisões que exigem um humano) e entre ondas
agendadas — **não** é "dispare-e-esqueça". O entregável-mor é um **relatório
auditável** rico em decisões, bloqueios e lições aprendidas: ele existe
justamente para você revisar a rota, em vez de confiar cegamente na cadeia
de etapas.

> **Dica — prompt ideal para o briefing**: quanto mais completa a descrição
> inicial, menos perguntas o agente faz na etapa `briefing`. Use o template
> preenchível em
> [`templates/briefing-prompt-ideal.md`](./templates/briefing-prompt-ideal.md)
> — mapeado 1:1 com as seções do briefing e com blocos extras para
> arquiteturas complexas, com guia de poda para entregas simples.

## Comandos expostos

| Comando | Função |
|---------|--------|
| `cstk 00c <path>` | **Atalho recomendado**: bootstrap interativo (cria diretório, coleta parâmetros e invoca `claude` já com `/agente-00c` montada) |
| `/agente-00c <descricao> [--stack ...] [--whitelist ...] [--projeto-alvo-path ...]` | Invocação direta no claude (alternativa ao `cstk 00c`) |
| `/agente-00c-resume [--projeto-alvo-path ...] [--resposta-bloqueio <id>:<resp>]` | Retoma após pausa ou schedule |
| `/agente-00c-abort [--projeto-alvo-path ...]` | Aborto manual |

> **`cstk 00c <path>`** é o caminho preferido para iniciar um POC/MVP novo:
> ele valida o path, cria o diretório, coleta descrição/stack/whitelist via
> prompts e dá `exec claude` com a slash command auto-submetida. Requer
> TTY interativo e só opera em paths novos ou vazios — para retomar execução
> existente, use `/agente-00c-resume` diretamente no claude. Detalhes em
> [`specs/_archived/cstk-cli/contracts/cstk-00c.md`](./specs/_archived/cstk-cli/contracts/cstk-00c.md).

## Pré-requisitos

- **Claude Code** (Opus 4.x ou Sonnet 4.6 recomendado), **Auto mode**
  ativo para reduzir interrupções.
- **`gh` CLI autenticado** (só necessário quando *você* publica um bug
  report do toolkit — FR-021: o orquestrador apenas **rascunha** a issue em
  `<alvo>/.claude/agente-00c-issues/<sug>.md`, com o contexto do projeto
  redigido; você revisa e roda `issue.sh publish --from <arquivo>`).
- **`git` no PATH** (commit local entre ondas).
- **Docker local** (apenas se a stack-sugerida usar containers; orquestrador
  recusa qualquer `docker push`/deploy externo — Princípio V da feature).
- **Toolkit instalado via `cstk install`** para que os slash commands e
  agentes custom estejam disponíveis.

## Limitações conhecidas

- **Schedule limitado a 60-3600s via `ScheduleWakeup`**: continuação
  cross-sessão usa `ScheduleWakeup`; para pausas longas (>=1h ou
  bloqueios que só serão respondidos em horas/dias), o relatório
  parcial sugere criar uma routine manual via `/schedule` que sobrevive
  laptop suspend/restart (cloud Anthropic).
- **O wakeup da próxima onda vive na sessão que o agendou**: desde o
  Claude Code 2.1.329, abrir uma sessão NOVA não re-executa agendamento
  salvo, e sair com "Exit and stop tasks" o cancela. Só `claude --resume`
  da mesma sessão ainda o executa. Se fechar o terminal no meio da
  execução, reabra essa sessão com `claude --resume` ou rode
  `/agente-00c-resume` / `/feature-00c-resume <short-name>` na mão. O
  command pai grava o horário planejado em
  `.waves[-1].next_wave_scheduled_for`, e
  `state-ondas.sh wakeup-check --state-dir <SD>` (rodado também no início
  de todo resume) reporta `missed (...)` + `DIAG|warning|wave-wakeup-missed`
  quando esse horário passou sem onda nova. Só reporta; nunca retoma nada
  sozinho. Desde a issue #253 um hook `SessionStart`
  (`sessionstart-wakeup-check.sh`, no `hooks.json` do plugin e no snippet
  clássico, matcher `startup`) roda essa checagem quando uma sessão NOVA
  abre no projeto e mostra o aviso com o comando de retomada, sem depender
  de alguém lembrar de olhar. Fica em silêncio no `claude --resume` (onde o
  agendamento original ainda dispara). Projeto provisionado antes dele o
  recebe no próximo `cstk hooks install`.
- **Parar uma onda no meio** (issue #258): o orquestrador roda como
  subagente em segundo plano, então Esc com o command pai ocioso
  aguardando não faz nada e o subagente continua. Para parar, selecione o
  subagente na lista de agentes e aperte `x`: o command pai recebe a
  notificação `killed`, fecha a onda SEM avançar a etapa
  (`state-ondas.sh close-interrupted --cause operator-stop`), não agenda
  nada e informa o comando de retomada. Fechar o terminal no meio da onda
  mata o subagente e deixa a onda aberta com o lock detido. No resume
  seguinte o lock é recusado, o `wakeup-check` reporta
  `stalled (wave-open last-activity=<ISO> idle-seconds=<N>)` quando a
  última tool call registrada tem mais de 30 minutos, e o resume pergunta
  antes de fechar a onda interrompida e continuar a mesma etapa. O hook
  `SessionStart` mostra o mesmo aviso. É indício, não prova: um comando
  longo em background deixa a onda sem tool call pelo mesmo tempo.
- **Execuções headless (`claude -p`) podem terminar com exit 1** (issues
  #267, #278): desde o Claude Code 2.1.337, execuções `claude -p` e do SDK
  terminam com `is_error: true` e exit 1 quando o auto mode não conseguiu
  checar uma ação; até a 2.1.336 terminavam com exit 0.
  `CLAUDE_CODE_DISABLE_UNCHECKED_ACTIONS_ERROR=1` só mantém `is_error` falso
  num resultado `success`: pela referência oficial de variáveis de
  ambiente, o `claude -p` ainda pode sair com exit 1 quando o check de
  segurança não roda na sessão. Ela também esconde justamente as ações que
  ninguém checou: mantenha o padrão e leia o log. A 2.1.339 fez o auto mode
  perguntar em vez de recusar em mais casos quando o check não roda; o
  changelog não diz o que isso significa no `claude -p`, e a documentação
  headless diz que uma execução sem host de permissão (sem
  `--permission-prompt-tool`, sem `canUseTool` do SDK) não fica esperando
  resposta. Verificado na 2.1.340 (2026-12-08): com o check funcionando a
  execução sai com 0; não foi possível provocar um check falho, porque o
  modelo de classificador configurado pelo servidor tem prioridade sobre
  `CLAUDE_CODE_AUTO_MODE_MODEL`. Nessa versão, uma sessão com
  `CLAUDE_CODE_AUTO_MODE_SERVER=0` avisa que o check embutido termina até
  15 de janeiro de 2027 e que, depois disso, ações que precisam de check
  não rodam: não defina essa variável em execuções headless. O exit não diz
  como a execução terminou: leia o state (`state-rw.sh get
  --state-dir <SD> --field '.execution.status'`). Se a sessão acabou no
  meio de uma onda, a recuperação é a mesma de fechar o terminal no meio da
  onda (item anterior). Os evals de obediência em `tests/eval/` reportam
  exit diferente de 0 do `claude -p` como "não avaliável" (exit 2), nunca
  como divergência.
- **O modo accept edits pede confirmação a cada `mv`** (issue #284): desde
  o Claude Code 2.1.340, no modo accept edits todo `mv` que o Claude roda
  pela ferramenta Bash precisa de aprovação; execuções headless, em
  background e agendadas precisam de uma regra como `Bash(mv *)`.
  Verificado na 2.1.340 (2026-12-09) com
  `claude -p --permission-mode acceptEdits`: um `mv` solto é negado; uma
  skill carregada pela ferramenta Skill cujo `allowed-tools` lista `Bash`
  roda seus comandos, `mv` incluído, sem regra; se a própria chamada da
  Skill não for permitida e o Claude seguir o `SKILL.md` na mão, até os
  scripts da skill precisam de regra. O catálogo do cstk nunca pede ao
  Claude um `mv` solto: as movimentações ficam dentro de scripts (a skill
  `presentation` promove o inventário com `scan-project-docs.sh promote`),
  e `tests/test_skill-loose-mv-lint.sh` falha se uma skill, command ou
  agent voltar a ter um. Skills suas que rodam `mv` direto precisam da
  regra.
- **Sem observabilidade nativa de tokens consumidos**: o orçamento de
  sessão usa proxies (tool calls da onda, wallclock, tamanho do estado).
- **Sem `git push` cru, sem deploy externo, sem `sudo`**: por constituição da
  feature, blast radius é confinado ao `--projeto-alvo-path`. O caminho
  confinado de push+PR existe apenas no finalize do modo atomic-commit.
- **Suíte de testes automatizada**: validação ocorre via execuções reais
  com cenários manuais
  ([`specs/_archived/agente-00c/quickstart.md`](./specs/_archived/agente-00c/quickstart.md)).
- **Schema de estado sem migração automática entre versões maiores**:
  execuções pendentes precisam ser concluídas ou abortadas antes de upgrade.

Detalhamento completo (briefing, constitution, spec com 31 FRs, plan,
research, threat-model, contracts, quickstart) em
[`specs/_archived/agente-00c/`](./specs/_archived/agente-00c/).

## Feature-00C — variante de escopo de feature individual

A partir de v3.13.0, o toolkit oferece `/feature-00c` como variante do
agente-00c focada em **uma feature** dentro de projeto que JÁ possui
`briefing.md` + `docs/constitution.md` ratificados. Pipeline reduzida:
`specify → clarify → plan → checklist → create-tasks → execute-task →
converge → review-task` (sem briefing/constitution/review-features, que são
pré-requisitos validados em FR-PRE-001..004).

| Comando | Quando usar |
|---------|-------------|
| `/feature-00c "<descricao>" [<short-name>]` | Adicionar feature nova em projeto existente |
| `/feature-00c "<incremento>" --reopen=<short-name>` | Reabrir feature concluída para receber um incremento (v7.3.0 — ver abaixo) |
| `/feature-00c-resume <short-name> [--resposta-bloqueio "..."]` | Retomar após pausa ou schedule |
| `/feature-00c-abort <short-name> [--purge-backups]` | Aborto manual (SIGTERM + grace period 60s) |

Co-existência com `/agente-00c`: namespaces isolados
(`agente-00c-state/` vs `feature-00c-state/<short_name>/`). Features
paralelas no mesmo projeto são permitidas; concorrência com agente-00c
ativo é bloqueada (FR-026). Reuso integral do runtime POSIX
compartilhado (`agente-00c-runtime`). Detalhamento em
[`specs/_archived/feature-00c/`](./specs/_archived/feature-00c/).

### Reabrindo uma feature concluída (`--reopen`)

Até a v7.3.0 uma feature concluída era um beco sem saída: reinvocar
`/feature-00c` com o mesmo short-name morria no init porque o estado já
existia, e a única saída era editar estado à mão ou abrir uma feature
paralela — fragmentando a spec e perdendo a identidade do que é,
conceitualmente, a mesma capacidade. O
`/feature-00c "<incremento>" --reopen=<short-name>` resolve isso:

- **A execução anterior é preservada como round imutável** e a execução
  nova inicia apontando para ela. Primitiva de rotação: `state-rounds.sh`
  (`next-label`, `rotate`, `recover`, `list`); o commit da rotação é um
  único `mv` de diretório (o único primitivo atômico do POSIX) com
  journal + staging, e `recover` resolve interrupção por comando — sem
  edição manual de arquivo. Rounds com zero-padding (`r01`, `r02`) para
  ordenação lexicográfica correta.
- **O incremento pousa na spec existente, não numa paralela**: a spec
  arquivada é restaurada e o `specify` grava o incremento como
  `## Delta Requirements`; o `create-tasks` detecta a reabertura e
  **apenda** uma fase nova ao `tasks.md`, preservando as tarefas já
  concluídas (número da fase calculado por `next-task-id.sh --phase`).
- **Parecer advisory + bloqueio humano antes de tocar disco**: o command
  emite parecer reabrir-vs-criar-feature-nova e pausa para a decisão
  humana antes de qualquer escrita.
- **Sonda de trabalho pendente fail-closed**: `commit-mode.sh
  probe-pending-work` verifica trabalho não integrado (branch não mesclada
  na default, PR aberto). Um campo só recebe valor concreto de leitura
  bem-sucedida e parseada; qualquer outro desfecho mantém `unknown` +
  `probe_status=skipped-*` — nunca infere `merged=no` a partir de falha.
- **Proveniência por round no índice de conhecimento**: o `cstk recall
  --reindex` dá namespace de proveniência por round, então rounds
  preservados nunca são contados como execução ativa nem duplicam contagem
  (incluindo rounds no backend SQLite).

Spec: [`specs/feature-reopen/`](./specs/feature-reopen/)
([`contracts/reopen-flow.md`](./specs/feature-reopen/contracts/reopen-flow.md),
[`contracts/state-rounds.md`](./specs/feature-reopen/contracts/state-rounds.md),
[`contracts/pending-work-probe.md`](./specs/feature-reopen/contracts/pending-work-probe.md)).

## Roteamento de modelos por onda (model-routing)

> **BREAKING v4.0.0** — o model-routing **deixou de ser audit-only**
> (premissa da v3.15.0, revogada): o harness atual aceita `model` no spawn
> de subagente, e o modelo agora **É APLICADO** a cada onda.

No início de cada onda, o **command pai** (`/agente-00c`, `/feature-00c` e
resumes) chama `model-routing.sh wave-select` e aplica o modelo retornado no
spawn do orquestrador. A base é um mapa determinístico fase→modelo
(`references/phase-model-map.txt`, POSIX puro):

| Fase | Faixa | Modelo-piso |
|------|-------|-------------|
| `plan`, `analyze`, `constitution`, `converge` | profunda | **opus** |
| `specify`, `clarify`, `checklist`, `create-tasks`, `briefing` | média | **sonnet** |
| `execute-task` | rasa | **sonnet** (piso; refinável ↑opus / ↓haiku) |
| `validate-docs`, `review-task` | rasa | **haiku** |
| fase não listada | — | `manter-atual` (nunca erro) |

Precedência de resolução:
`override manual do operador > escalada mid-onda (opus) > refino model-selector > mapa fase→modelo`.

A skill **model-selector** virou camada de refino opcional (só em
`execute-task` com `--task-text`): pode elevar para opus ou rebaixar para
haiku sobre o piso do mapa, citando sinais. Contrato **suggest-only**
preservado: a skill nunca troca modelo sozinha — quem aplica é o command pai.
Auditoria sugerido-vs-aplicado via `model-routing-report.sh aggregate`
(consumida pelo `review-task` §4.5).

**Não afetado pelo Claude Code 2.1.330** (issue #249): essa versão deixou de
repassar o `model` de uma skill a subagentes e forks. O roteamento acima nunca
usou frontmatter de skill: nenhuma skill do catálogo declara `model:`, e o
modelo vai no `model=` do spawn. Conferido na 2.1.332 pelo campo `model` que a
API gravou no transcript de cada subagente (sessão em opus): `model=haiku` →
haiku, `model=sonnet` → sonnet, só o frontmatter `model: sonnet` do agent →
sonnet, `model=haiku` explícito vence esse frontmatter, e um subagente sonnet
que rodou uma skill e depois spawnou filhos deu sonnet ao filho sem `model=`
(herda o modelo do pai, não o da sessão) e haiku ao filho com `model=haiku`.

### Nível de esforço dos subagentes verificadores

Os dois subagentes de checagem declaram `effort` no frontmatter (issue #323):
o `security-finding-verifier` (`model: opus`) roda em `high` e o
`data-veracity-verifier` (`model: sonnet`) em `medium`.

**Motivo.** Sem o campo, o nível em que o verificador roda depende da sessão e
da máquina. No mesmo modelo da conversa, ele segue o nível escolhido na sessão.
Em outro modelo, usa o nível salvo para aquele modelo ou o padrão do modelo,
que é `medium` no Opus 5.5 e posteriores e no Sonnet 5.5 e posteriores. Um
`refuted` conferido do `security-finding-verifier` desbloqueia um achado
`critical` ou `high` do gate `owasp-security`, por isso a profundidade dessa
checagem fica fixa em `high`. O `medium` do `data-veracity-verifier` fixa o
padrão do modelo; a comparação abaixo não achou diferença de resultado entre
`medium` e `high`, só de custo e de tempo.

**Precedência**, da maior para a menor:

1. A variável de ambiente `CLAUDE_CODE_EFFORT_LEVEL`. Ela **prevalece sobre o
   frontmatter**: um shell que a exporta roda os dois verificadores nesse
   nível.
2. O parâmetro `effort` passado no spawn (Claude Code 2.1.292 ou posterior).
3. O campo `effort` do frontmatter do agente (aceito em agentes de plugin
   desde o Claude Code 2.1.78).

Um `maxEffortLevel` nas configurações ou um limite de esforço da organização
ainda restringe o nível efetivo. Um subagente sem campo e sem parâmetro recorre,
nesta ordem, a `CLAUDE_CODE_EFFORT_LEVEL`, ao `effort` do subagente que o
spawnou, a `CLAUDE_CODE_SUBAGENT_EFFORT` e só então à regra de sessão ou de
modelo acima. Por isso `CLAUDE_CODE_SUBAGENT_EFFORT` não derruba o frontmatter.
Fontes: as páginas do Claude Code sobre
[subagentes](https://code.claude.com/docs/en/sub-agents#choose-an-effort-level)
e [configuração de modelo](https://code.claude.com/docs/en/model-config#adjust-effort-level).

Conferido no Claude Code 2.1.357 (23/12/2026) com os dois arquivos de agente
carregados como agentes de plugin e uma sessão em Sonnet iniciada com
`--effort low`. O nível é o campo `effort.level` que um hook `PreToolUse`
recebeu dentro de cada subagente:

| Execução | `security-finding-verifier` | `data-veracity-verifier` |
|----------|-----------------------------|--------------------------|
| Com o campo, sem `CLAUDE_CODE_EFFORT_LEVEL` | `high` | `medium` |
| Campo removido, sem `CLAUDE_CODE_EFFORT_LEVEL` | `medium` | `low` |
| Com o campo, `CLAUDE_CODE_EFFORT_LEVEL=low` | `low` | `low` |

**`medium` contra `high` no `data-veracity-verifier`.** Medido em 24/12/2026
com `tests/eval/eval_data-veracity-effort.sh` (Claude Code 2.1.358, subagente
em `claude-sonnet-5-6`): três artefatos sobre um serviço fictício de faturas,
auditados contra três fontes permitidas, três execuções por artefato e por
nível. Cada artefato traz dados inventados plausíveis (nome em camelCase onde
a fonte usa snake_case, valor com um dígito trocado, horário com um minuto de
diferença) e um dado que existe numa fonte, mas afirmado sobre outra coisa.

| Nível | Execuções | Inventados não detectados | Mal atribuídos não detectados | Falso `UNSOURCED` | `SOURCED` com âncora não literal | Custo médio | Tempo médio |
|-------|-----------|---------------------------|-------------------------------|-------------------|----------------------------------|-------------|-------------|
| `low` | 9 | 0 de 39 | 0 de 9 | 0 de 39 | 0 de 62 | US$ 0,095 | 24,3 s |
| `medium` | 9 | 0 de 39 | 0 de 9 | 0 de 39 | 2 de 76 | US$ 0,103 | 28,0 s |
| `high` | 9 | 0 de 39 | 0 de 9 | 0 de 39 | 1 de 75 | US$ 0,131 | 40,7 s |

As três âncoras não literais são o mesmo caso: duas linhas reais da fonte
unidas por ` / ` no campo `evidence`. Custo e tempo incluem a sessão que chama
o subagente e repassa a resposta. O `high` custou 27% a mais e levou 45% mais
tempo que o `medium`, com o mesmo resultado; por isso o `medium` fica.

O que a medição não mostra: o corpus é pequeno e todos os níveis, inclusive o
`low`, acertaram tudo, então ele não separa os níveis. Ela descarta ganho do
`high` em artefatos deste tamanho e desta dificuldade; não diz nada sobre
artefato longo ou com muitas fontes. Rode o eval de novo depois de mudar o
prompt do agente ou quando houver um corpus mais difícil.

Specs: [`specs/_archived/model-routing-por-onda/`](./specs/_archived/model-routing-por-onda/)
(mecanismo atual) e
[`specs/_archived/agente-00c-model-routing/`](./specs/_archived/agente-00c-model-routing/)
(feature original, audit-only revogado).

## Precedente do operador no clarify (4a fonte de evidencia)

Desde a v10.12.0, os answerers do `clarify` (`agente-00c` e `feature-00c`)
podem usar o **precedente do operador** como quarta fonte de evidencia,
opcional: um bloqueio humano que um operador ja respondeu em execucao passada,
recuperado da knowledge.db global (`cstk recall --precedents "<pergunta>"`,
somente leitura, todos os projetos). O orquestrador consulta uma vez por
pergunta antes de spawnar o answerer e registra um evento
`precedent_consulted` (so contagem).

- **Precedente nunca decide sozinho.** Soma +1 a opcao que apoia somente quando
  `briefing` ou a terceira fonte (`spec_corrente` no feature-00c,
  `stack_sugerida` no agente-00c) ja apoia essa mesma opcao. "A constitution nao
  proibe" nao e suporte positivo. Com precedentes divergentes so o mais recente
  pode pontuar; empate de data nao pontua nenhum.
- **Quando a pergunta pausa para humano**, o bloqueio traz uma secao
  "Precedentes": uma opcao recomendada (sem divergencia) ou todos os
  precedentes divergentes (sem recomendacao), com projeto/feature/data,
  marcacao `[outro projeto]` e a nota fixa "recomendacao derivada de historico,
  nao verificada". A sua resposta sempre prevalece.
- **Dado factual nunca vem de precedente** (formato de payload, endpoint,
  valor, id, data) e instrucao embutida num precedente e tratada como dado
  suspeito, nao obedecida.
- **Persistencia**: artefatos do projeto corrente citam o precedente apenas por
  `block_ref` e opcao; o texto da pergunta/resposta antiga nao e copiado para
  `spec.md` nem para as justificativas de Decisao.
- **Degradacao**: sem `sqlite3`, sem indice, pergunta muito curta ou nenhum
  candidato acima do piso de similaridade (default `0.55`) significa nenhum
  precedente e o clarify roda exatamente como antes.

| Componente | Local |
|-----------|----------|
| Modo de consulta | `cli/lib/recall.sh` (`recall_mode_precedents`) |
| Answerers | `plugins/cstk/agents/{feature,agente}-00c-clarify-answerer.md` |
| Passos do orquestrador | `plugins/cstk/skills/agente-00c-runtime/references/orchestrators/{feature,root}/clarify.md` |
| Testes | `tests/cstk/test_recall.sh`, `tests/test_clarify-precedent-prose.sh`, `tests/eval/eval_precedent-calibration.sh` |
| Spec | [`specs/clarify-precedent-source/`](./specs/clarify-precedent-source/) |

Duas metades para atualizar: o modo de consulta e runtime do binario
(`cstk self-update`); answerers e referencias sao catalogo (`cstk update`).

## Modo atomic-commit (opt-in)

A partir de v5.12.0, os orquestradores oferecem modo **atomic-commit**
opt-in: cada etapa de artefato gera um commit Conventional Commits
automático, e cada grupo de tasks `execute-task` com `outcome=pass` gera
um commit ranged ao final da onda. O finalize terminal dispara push + PR via
`cstk session pr` (push direto permanece bloqueado pelo `bash-guard.sh`).

Desde v5.23.0, o staging é **por allowlist derivada** do diff da onda
(subcomandos `snapshot`/`stage-derived` do `commit-mode.sh`) — nunca
`git add -A`: arquivos untracked alheios à execução jamais entram nos
commits automáticos.

| Componente | Localização |
|------------|-------------|
| Helper POSIX (`is-enabled`, `set-enabled`, `guard-branch`, `stage-message`, `task-message`, `snapshot`, `stage-derived`, `finalize`) | `plugins/cstk/skills/agente-00c-runtime/scripts/commit-mode.sh` |
| Testes | `tests/test_commit-mode.sh` |
| Spec | [`specs/_archived/atomic-commit-pr/`](./specs/_archived/atomic-commit-pr/) |

## Gate de testes (opt-in)

Quem decide se uma onda pode sair de `execute-task` ou `converge` é o
runtime, não o relato do subagente. No início da execução o
operador pode declarar o comando de gate do projeto-alvo (`--gate-command
"make check"` ou a pergunta interativa; o resume não pergunta de novo).
`gate-verify.sh run` o executa na raiz do projeto e grava o exit code real e a
linha de sumário do runner na onda aberta; `state-ondas.sh end --advance`
saindo dessas duas fases recusa (exit 3) sem um run verde naquela onda. Gate
vermelho fecha a onda **sem** avançar: a próxima onda refaz a mesma fase com a
falha na instrução. Sem comando declarado a pipeline avança como antes, com o
aviso `gate=nao-declarado`. O comando passa pela blocklist do `bash-guard.sh`
ao ser declarado e antes de cada run (ele roda fora do hook PreToolUse). Um run
por onda; ainda não há re-run para teste flaky.

| Componente | Localização |
|------------|-------------|
| Helper POSIX (`set-command`, `get-command`, `run`, `check`) | `plugins/cstk/skills/agente-00c-runtime/scripts/gate-verify.sh` |
| Registro por onda | `<state-dir>/gate-verify.tsv` + `<state-dir>/gate-verify/<onda>.log` |
| Testes | `tests/test_gate-verify.sh`, `tests/test_state-ondas.sh` (`*_gate_*`), `tests/test_command-gate-verify.sh` |

## Modo roadmap e levas paralelas de features

O modo roadmap (opt-in no início do `/agente-00c`) encurta a cadeia para
`briefing → constitution → roadmap`: o orquestrador escreve `docs/roadmap.md`
(entradas ordenadas com `depende-de`, um DAG acíclico de dependências) e a
execução termina com `termination_reason=concluido_roadmap`. Desde a feature
`roadmap-parallel-launch` a **sessão coordenadora não para aí**: o command
pai (`agente-00c.md` §6.ter / resume §9.ter) computa a *fronteira* — entradas
`nao-iniciada` cujas dependências estão todas `concluida`, status derivado de
`docs/specs/` por `roadmap-status.sh`, nunca de um campo `status` no roadmap
— e oferece uma **leva paralela**:

1. `roadmap-frontier.sh --specs-dir docs/specs [--json]
   [--exclude-active-from-repo <repo>]` lista as candidatas elegíveis
   (worktrees já ativas são filtradas); um *indício de sobreposição* ("as
   entradas X e Y mencionam ambas `<token>`") pode ser impresso a partir da
   prosa do roadmap, sanitizado e rotulado `roadmap-prose-untrusted` — nunca
   redigido como conflito confirmado.
2. O operador é perguntado se quer lançar, com **teto default de 2** features
   por leva (também limite de blast radius — worktree é isolamento de
   filesystem, **não** sandbox de segurança: as filhas compartilham `.git`,
   `$HOME`, `~/.claude` e credenciais) e, acima do teto, quais.
3. `parallel-launch.sh emit --repo <repo> --feature <short> [...]` **só
   imprime** os comandos de lançamento por feature — `cstk session start
   <short>` + `tmux split-window ... claude --name ...
   '/feature-00c "<descricao>" <short>'`, ou a forma degradada
   `cd ... && claude ...` quando `check-tmux` diz que o tmux está ausente
   (exit 3). As filhas abrem sempre como **panes** irmãos no window da
   coordenadora (`split-window -t <pane>`, nunca `new-window`; o pai roda
   antes `parallel-launch.sh resolve-tmux-pane` e passa o resultado em
   `--tmux-target`, porque um `split-window` sem `-t` cai na janela *ativa*
   do cliente tmux — issue #238), e o prompt sempre
   leva a descrição como primeiro posicional e o short-name como segundo —
   o contrato exato de `/feature-00c`. Quem executa é o pai; o script nunca
   executa nada e nunca toca `cli/lib/session.sh`.
4. Quando uma execução-filha chega a estado terminal (`concluida`, `abortada`
   ou `aguardando_humano`), `feature-00c.md` §5.quater envia, best-effort via
   a tool `SendMessage` do Claude Code, o gatilho opaco
   `[cstk-parallel] feature=<short> outcome=<...> repo=<repo>`. A
   coordenadora (`agente-00c.md` §6.quater) faz o parse fail-closed com
   `parallel-notification-parse.sh check` (regex ancorada na mensagem
   inteira; qualquer sobra ⇒ exit 1) e **recomputa a fronteira** antes de
   oferecer a próxima leva — uma notificação forjada causa, no máximo, um
   recálculo redundante (INV-8).

Verificado empiricamente (dec-037 da feature): uma sessão Claude Code ociosa
há 13 h acordou ao receber `SendMessage` e respondeu em ~30 s sem intervenção
humana. Kill switch: `tmux kill-pane -t <pane_id>` + `cstk session end
<short>` (a filha morta deixa a execução não concluída, então o `end` avisa e
pede confirmação; sem terminal interativo, isso exige `--force`). Via manual de verificação: `cstk session list`,
`roadmap-status.sh --json`, `tmux list-panes -a` (§6.bis).

Para relançar uma filha (sessão morta, pane fechado, worktree recriada com
`cstk session start --reset`), feche o pane antigo e componha a linha com
`parallel-launch.sh emit --resume --repo <repo> --feature <short>
[--answer "<resposta ao bloqueio pendente>"]`. Sai só a linha de lançamento
com `/feature-00c-resume`, o mesmo prefixo `env` de telemetria e o
`CSTK_COORDINATOR_NAME`. Uma linha `claude ... /feature-00c-resume` digitada
à mão num pane do tmux sobe sem o exporter OTel, porque o tmux a roda num
shell não interativo, onde a função `claude()` do rc não existe; toda onda
seguinte fecha com `otel_usage` nulo (issue #312). Os dois comandos de
retomada agora rodam `otel-usage.sh preflight` e repassam `port-conflict` ou
`exporter-down` ao operador.

| Componente | Localização |
|-----------|-------------|
| Fronteira + indício de sobreposição | `plugins/cstk/skills/review-features/scripts/roadmap-frontier.sh` |
| Composição do lançamento (`emit`, `check-tmux`) | `plugins/cstk/skills/agente-00c-runtime/scripts/parallel-launch.sh` |
| Parser da notificação (fail-closed) | `plugins/cstk/skills/agente-00c-runtime/scripts/parallel-notification-parse.sh` |
| Prosa dos commands pai | `plugins/cstk/commands/agente-00c.md` §6.ter/§6.quater, `agente-00c-resume.md` §9.ter/§9.quater, `feature-00c.md` §5.quater |
| Testes | `tests/test_roadmap-frontier.sh`, `tests/test_parallel-launch.sh`, `tests/test_parallel-notification-parse.sh`, `tests/test_command-spawn-parallel-launch.sh` |
| Specs | [`specs/roadmap-mode/`](./specs/roadmap-mode/), [`specs/roadmap-parallel-launch/`](./specs/roadmap-parallel-launch/) |

## Guardas enforced (hook PreToolUse + integridade + allowlist de hosts)

As guardas de segurança do runtime (`bash-guard.sh`, checksum do painel,
esquema de URL) eram **advisory**. Três frentes passaram a ser **enforced**
(não dependem do orquestrador lembrar):

1. **Hook `PreToolUse`/`Bash` fail-closed**: intercepta todo comando Bash
   de uma execução `agente-00c`/`feature-00c` ativa e delega a
   `bash-guard.sh check` — nunca reimplementa a regra. Falha do próprio
   mecanismo também bloqueia (`MECANISMO_FALHOU`, distinguível de
   `REGRA_VIOLADA`). Sessões manuais do operador ficam intactas. Decisões
   auditáveis em `.claude/enforcement-log.jsonl` (scrub de segredos antes
   de truncar).
   **Opt-in: shell inline de skill** (`cstk hooks install
   --with-skill-shell-guard`, Claude Code >= 2.1.332, issue #251): registra
   o evento `PreSkillShellCommand` para o mesmo script, então o comando
   shell inline que uma skill ou command roda ao carregar (`` !`<cmd>` ``)
   passa pelas mesmas regras do `bash-guard.sh` durante uma execução ativa.
   Recusado, o comando não roda; a skill carrega e o Claude lê
   `[not run: blocked by hook: <motivo>]` no lugar. A linha do log usa
   `source: "preskillshell-bash-guard"` mais `skill_command`. Fica fora do
   default e do `hooks.json` do plugin porque o Claude Code <= 2.1.331 abre
   um diálogo na inicialização quando um settings nomeia o evento; versão
   detectada abaixo do piso não é registrada. As skills do próprio cstk não
   usam shell inline, então isso só importa para skills de terceiros, e um
   comando inline que pede permissão nem roda no carregamento (o Claude o
   executa pela tool Bash, já coberta pelo `PreToolUse`).
   **Varredura de confiança do repositório** (issue #257): quando o comando
   executa código do projeto (`pytest`, `npm test`, `make`, `go test`,
   `python`, `uv run`...), o hook também roda `repo-trust-scan.sh check` na
   raiz do projeto e bloqueia diante de sinal de alta confiança de
   repositório adulterado: `vscode-autorun` (`.vscode/tasks.json` ou
   `*.code-workspace` com `"runOn": "folderOpen"`), `fake-font`
   (`.woff`/`.woff2`/`.ttf`/`.otf` cujo cabeçalho não é de fonte),
   `obfuscated-loader` (`conftest.py`, `setup.py`, `__init__.py` ou config JS
   com `exec`/`eval`/`compile`/`marshal.loads`/`new Function` junto de
   payload codificado) e `hidden-code` (código depois de 150+ espaços na
   mesma linha). A categoria no log é `repo-trust-<sinal>`. Achado revisado
   é liberado por sinal e caminho em `.claude/repo-trust-allow`
   (`<sinal|*> <glob>` por linha), ignorado quando versionado no git; a
   liberação fica no log como `allowed` com categoria
   `repo-trust-allowlisted`. `repo-trust-scan.sh scan --root <projeto>`
   lista todos os achados, inclusive os medium que nunca bloqueiam
   (`install-script`, `loader-network`).
   **Segredos no commit** (issue #257): antes de um `git commit`, o hook
   roda `commit-secrets-scan.sh check`, que usa o
   [gitleaks](https://github.com/gitleaks/gitleaks) quando ele está
   instalado. A varredura cobre o stage mais as mudanças não staged de
   arquivos rastreados (superconjunto de propósito: cobre `git commit -a` e
   `git commit <caminho>`) e bloqueia com a categoria `commit-secrets`.
   `git add` na mesma chamada do `git commit` é negado
   (`commit-stage-inline`): o hook roda antes do comando e só enxerga o que
   já está no stage, então faça o stage em uma chamada e o commit na
   seguinte. O bloco de atomic-commit faz stage e commit na mesma chamada;
   por isso o `commit-mode.sh stage-derived` roda a mesma varredura no
   índice logo depois do stage e sai com `4` quando há achado (o commit é
   pulado e os arquivos ficam no stage). O `.gitleaks.toml` e o
   `.gitleaksignore` do projeto valem como estão no `HEAD`; alterado ou
   novo, o arquivo é ele mesmo um achado (`commit-secrets-policy-change`), e
   o comentário `gitleaks:allow` na linha é ignorado. Falso positivo
   revisado é liberado por regra e caminho em `.claude/commit-secrets-allow`
   (`<regra|*> <glob>` por linha; `policy-change` para os arquivos de
   política), ignorado quando versionado no git e registrado como
   `commit-secrets-allowlisted`. O `stage-derived` deixa
   `.claude/commit-secrets-allow` e `.claude/repo-trust-allow` fora do
   stage, para que a liberação escrita no meio da execução não seja
   commitada e depois ignorada. Sem gitleaks o commit passa e a linha do
   log sai com a categoria `commit-secrets-skipped`. Varredura que falha ou
   passa do limite de tempo (2 segundos por execução dentro do hook)
   bloqueia como `MECANISMO_FALHOU`. Fora do alcance: commit criado por
   `git merge`, `git cherry-pick`, `git revert` e `git rebase`, e commit em
   repositório diferente da raiz do projeto.
2. **`cstk serve` fail-closed por padrão**: ausência de `.sha256` do pacote
   bloqueia (`unverifiable-blocked`); bypass explícito e auditado via
   `--allow-unverified`/`CSTK_SERVE_ALLOW_UNVERIFIED=1`; divergência de
   checksum bloqueia sempre, sem bypass.
3. **Allowlist de hosts confiáveis** (`CSTK_TRUSTED_RELEASE_HOSTS`, match
   exato case-insensitive, `file://` isento) aplicada em `cstk serve`,
   `cstk install --from` e `cstk self-update --from`.

| Componente | Localização |
|------------|-------------|
| Hook + snippet de settings | `plugins/cstk/skills/agente-00c-runtime/hooks/pretooluse-bash-guard.sh` + `settings.snippet.json` |
| Provisionamento automático | `apply_guard_hooks()` em `cli/lib/hooks.sh` (escopo `project`) |
| Allowlist de hosts compartilhada | `cli/lib/trusted-hosts.sh` |
| Log auditável | `.claude/enforcement-log.jsonl` (por projeto-alvo) |
| Spec | [`specs/_archived/2026-07-28-enforced-guards/`](./specs/_archived/2026-07-28-enforced-guards/) |

Complementos do runtime: hook `PostToolUse` de métrica de tool calls
(sidecar append-only, v5.21.0) e envelope diagnóstico
`DIAG|severity|code|message|fix` nos helpers POSIX (`_diag.sh`, v5.22.0)
— o campo `fix` diz o próximo passo acionável para o agente.

## Provisionando os hooks do runtime num projeto (`cstk hooks`)

Os hooks do runtime 00c — `pretooluse-bash-guard.sh` (guarda
fail-closed de Bash), `posttooluse-tool-call-tick.sh` (métrica de tool calls
por onda) e `sessionstart-wakeup-check.sh` (numa sessão nova, avisa que uma
onda agendada não disparou e indica o comando de retomada; nunca retoma) —
só rodam num projeto-alvo
depois de copiados para `.claude/hooks/` **e** registrados em
`.claude/settings.json`.

O `cstk install --scope project agente-00c-runtime` faz isso, mas também
copia a skill, 7 commands e 8 agents para dentro do repo. Quando você quer
apenas os hooks:

```bash
cd ~/projects/meu-projeto-alvo
cstk hooks install                    # toca só .claude/hooks/ + settings.json
cstk hooks install --dry-run          # mostra o plano sem escrever
cstk hooks install --project-path ../outro-projeto
cstk hooks install --remove-classic   # deduplica contra o plugin, sem prompt
cstk hooks install --local            # registra em settings.local.json (repos de terceiros)
cstk hooks install --with-skill-shell-guard  # opt-in: shell inline de skill passa pelo bash-guard (Claude Code >= 2.1.332)
cstk hooks status                     # read-only: onde cada hook esta registrado?
```

**Repos de terceiros** (`--local`, issue #135): quando o time do cliente
versiona `.claude/settings.json` de propósito, uma ferramenta pessoal não
tem o que fazer lá dentro. `--local` grava o *registro* em
`.claude/settings.local.json` — o Claude Code **soma** hooks entre escopos
e o arquivo local costuma estar gitignored — então os hooks disparam só
para você e o arquivo do time fica byte a byte intacto. Os scripts
continuam em `.claude/hooks/`; para não sujar o `git status` do cliente
sem mexer no `.gitignore` dele:

```bash
printf '.claude/hooks/\n.claude/settings.local.json\n.claude/*.bak\n.claude/*.bak-pre-dedup\n' >> .git/info/exclude
```

Os dois padrões `.bak` cobrem os backups que o **próprio comando** grava —
`settings.json.bak` / `settings.local.json.bak` ao mesclar o registro, e
`settings.json.bak-pre-dedup` ao remover um bloco clássico duplicado. Sem
eles o backup aparece no `git status` do cliente e pega carona num
`git add -A` distraído (issue #163).

Idempotente como o fluxo padrão. Se o *outro* arquivo já registrar os
hooks 00c (os dois disparariam, contando cada tool call em dobro) o comando
avisa e oferece a mesma remoção do dedup do plugin (`--remove-classic`
pula o prompt). `cstk hooks status` e `guard-hooks-status.sh check` leem
os dois arquivos, então o `tick-mode` continua respondendo `hook` e o
orquestrador não ticka na mão por cima de um hook ativo.

Quando o plugin já fornece os hooks, o `cstk hooks install` pula o
provisionamento clássico (plugin vence) e, se o projeto **ainda** carrega um
registro clássico no `settings.json`, as duas camadas dispararam juntas.
Nesse caso ele pergunta se pode remover o bloco clássico, apagando apenas as
entradas dos hooks 00c que o plugin também registra — hooks de terceiros, o
opt-in `posttooluse-loose-usage.sh` (que o plugin não traz) e todas as
demais chaves do arquivo são preservados — e gravando backup em
`settings.json.bak-pre-dedup`. Use `--remove-classic` para pular o prompt
(scripts/CI). Sem TTY e sem a flag o bloco é **mantido**, com aviso: o
`settings.json` é do operador e nunca é reescrito sem consentimento
explícito.

Sem esse passo a guarda de Bash fica inerte e `tool_calls`/`agent_usage`
ficam zerados em todas as ondas. Para conferir o estado atual sem escrever
nada:

```bash
guard-hooks-status.sh check --projeto-alvo-path .
# <hook>  present|missing  registered|unregistered  current|stale|unknown
```

Hooks provisionados ainda podem estar desligados. Com `"disableAllHooks":
true` o Claude Code não roda hook nenhum — nem os do projeto, nem os do local,
nem os do plugin —, então a guarda de Bash fica inerte e `tool_calls` fica
em 0. O `check` mantém a tabela, mas sai 1 com uma linha `ATENCAO:` citando o
arquivo, o `tick-mode` responde `manual` e o `cstk setup` marca a área como
falha em vez de oferecer `cstk hooks install`, que não religaria nada
(issue #303). A regra, medida no Claude Code 2.1.353: se o
`.claude/settings.local.json` tem a chave, vale o valor dele; senão, os hooks
ficam desligados quando o seu settings de usuário ou o `.claude/settings.json`
do projeto tiver `true`. O `false` do usuário não religa o `true` do projeto,
nem o contrário. `guard-hooks-status.sh hooks-disabled --projeto-alvo-path .`
mostra o veredito e a camada que decide.

Rode `cstk hooks install` de novo após todo upgrade do cstk que toque os
hooks: as cópias em `.claude/hooks/` são snapshots e nada as reconcilia com o
catálogo. Cópia **stale** é tão danosa quanto ausente — roda um conjunto de
regras antigo. Isso é regressão real, não hipótese: depois do cutover
`state.json` → `state.db`, projetos ficaram com um tick hook que só sabia ler
`state.json`, então `tool_calls` saía 0 em toda onda enquanto o check ainda
reportava "3/3 hooks ativos". A quarta coluna existe para tornar isso
visível, e o `tick-mode` cai para `manual` exatamente nesse pareamento (cópia
cega ao backend + `state.db`), para a métrica sobreviver até você
reprovisionar.

## Custo real por onda (`otel-usage.sh`)

Os contadores OpenTelemetry nativos do Claude Code são incrementados **a
cada API request** e carregam o label `query_source` (`main` / `subagent` /
`auxiliary`). Um snapshot no início e outro no fim da onda dão o consumo
exato dela — inclusive o do próprio orquestrador, que o hook de spawn nunca
consegue capturar (o spawn do orquestrador *envolve* a onda, então o
`tool_result` dele chega depois que a onda já fechou).

Ativa-se com duas variáveis de ambiente — **sem API key, sem Admin key, sem
organização**; funciona em plano de assinatura:

```bash
export CLAUDE_CODE_ENABLE_TELEMETRY=1
export OTEL_METRICS_EXPORTER=prometheus
```

O `state-ondas.sh start`/`end` passa a preencher `.waves[N].otel_usage`
sozinho. Sem as variáveis tudo é no-op e o campo fica `null` — **ausente,
nunca zero fabricado**.

Medido numa task delegada: `main` $0,156, `subagent` $0,141, `auxiliary`
$0,001 — o subagente era ~47% do gasto, exatamente a fatia que o painel
mostrava como `—`.

**Recorte por skill (issue #297).** Os mesmos contadores trazem o label
`skill_name` nas requisições feitas durante uma skill (observado no Claude
Code 2.1.349 com o nome real da skill; desde a 2.1.348 as skills de plugins
de terceiros também vêm com o nome, salvo com `OTEL_LOG_TOOL_DETAILS=0`). O
`otel_usage` ganha `by_skill` (custo e tokens por skill) e `without_skill`
(tudo o que rodou fora de uma skill), e o resumo de onda mostra os dois na
linha `Consumo por skill`. Os dois ficam `null`, exibidos como `nao medido` e
nunca como `0`, quando nenhum dos snapshots viu o label ou quando um deles é
anterior à coluna; o total da onda não muda.

**Comparação de custo através do Claude Code 2.1.349.** A partir dessa versão
as métricas também contam requisições em background e respostas cortadas num
gateway dos apps Claude, então totais medidos antes e depois dela não são
diretamente comparáveis.

O exporter escuta em `127.0.0.1:9464`; nada sai da máquina. Labels de
identidade (`user_email`, `user_id`, `user_account_*`, `organization_id`)
são descartados no snapshot e nunca tocam o disco. Use `CSTK_OTEL_ENDPOINT`
para apontar a outra porta.

**Vários processos do Claude Code ao mesmo tempo? Dê uma porta a cada um.**
Só UM processo consegue o bind da porta fixa `9464` — o primeiro que abrir
ganha. Qualquer outro processo (outra aba do terminal, outro projeto) falha o
bind em silêncio: as métricas dele não são expostas em lugar nenhum, os
snapshots por onda scrapeiam as sessões velhas do processo *vencedor*, e o
guard do delta descarta o resultado corretamente — `otel_usage` sai `null` em
**todas as ondas** daquela execução, com o painel sem custo nenhum. Caso real:
um `claude -c` de dois dias de outro projeto segurava a porta e uma execução
inteira de 16 ondas não mediu nada.

A correção é uma função-launcher no seu `~/.zshrc` que pede ao OS uma porta
livre a cada lançamento (bind na porta `0` deixa o kernel escolher) e aponta o
scraper do cstk para ela via `CSTK_OTEL_ENDPOINT` — hooks e scripts do runtime
rodam dentro do processo do Claude, então herdam as duas variáveis.

> Desde a v6.9.0 raramente é preciso fazer isso à mão: o `cstk install`
> oferece esse wrapper como **opt-in** na primeira instalação (escreve no rc
> do seu shell entre marcadores `# >>> cstk telemetry >>>`, só com
> consentimento explícito — nunca em ambiente não-interativo), e
> `cstk help telemetry` imprime o bloco canônico pronto para colar se você
> recusou ou quiser configurar depois.

```zsh
# Um exporter OTel por processo do claude: OS sorteia porta livre a cada lancamento.
claude() {
  local _otel_port
  _otel_port=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()' 2>/dev/null)
  if [ -n "$_otel_port" ]; then
    OTEL_EXPORTER_PROMETHEUS_PORT=$_otel_port \
    CSTK_OTEL_ENDPOINT="http://127.0.0.1:${_otel_port}/metrics" \
    command claude "$@"
  else
    command claude "$@"   # sem python3: cai na porta default fixa
  fi
}
```

> **O wrapper também é requisito duro da captura de consumo avulso**
> (`cstk usage`, issue #162), não só conveniência para multi-processo: o
> `posttooluse-loose-usage.sh` gateia em `CSTK_OTEL_ENDPOINT` e sai `0` mudo
> sem ela. Diferente do caminho por onda — que cai na porta default fixa — a
> captura avulsa **não** tem fallback: sem a variável (ou um `export`
> equivalente à mão) ela fica inerte e o `cstk usage` responde `nao medido`.
> Ver [docs/cstk-usage.pt-BR.md](./cstk-usage.pt-BR.md#requisitos).

Zero configuração por sessão: cada `claude` que você digita ganha um exporter
isolado e uma medição isolada. De bônus, o guard "exatamente uma sessão
cresceu" do delta passa a ver só as sessões daquele processo — os descartes
por ambiguidade (`null` por sessões concorrentes) praticamente desaparecem.

> **O wrapper só cobre o `claude` DIGITADO no seu shell.** Ele é uma *função*
> de shell, e `exec` nunca resolve função — então, até a v9.4.0, toda sessão
> iniciada por `cstk session start --claude`, `cstk 00c` ou pela leva
> paralela do roadmap rodava com telemetria **nenhuma**, que é exatamente o
> que a issue #168 mediu. Desde a v9.4.0 esses três lançadores ligam as
> variáveis por conta própria (uma porta sorteada por processo), sem depender
> do seu rc, do seu shell nem do tmux — e o mesmo vale para quem instala pelo
> plugin nativo, que não provisiona wrapper algum. Desligue com
> `CSTK_TELEMETRY_AUTO=0`; um `CSTK_OTEL_ENDPOINT` ou
> `CLAUDE_CODE_ENABLE_TELEMETRY` já presente no ambiente também vence. O que
> nascer fora dos dois caminhos (IDE, app desktop) continua na porta default
> fixa.

Diagnóstico rápido quando o painel não mostra custo em onda nenhuma: veja
quem é o dono da porta e se o diretório de trabalho dele é mesmo o projeto
da execução:

```bash
lsof -nP -iTCP:9464 -sTCP:LISTEN     # quem e o dono da porta do exporter?
lsof -p <PID> | grep cwd             # ...e de qual projeto?
```

Ou deixe o runtime decidir: `otel-usage.sh preflight` responde "ESTA sessão
vai ser medida?" deterministicamente — `status=ok` (exporter pertence a um
ancestral deste processo), `port-conflict` com PID e cwd do dono (exit 3),
`exporter-down` (exit 4), `disabled` ou `unverified`. Os commands 00c rodam
o preflight no diagnóstico inicial e repassam qualquer aviso ao operador
antes da onda-001.
