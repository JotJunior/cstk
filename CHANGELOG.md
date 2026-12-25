# Changelog

Todas as mudanças relevantes deste projeto são documentadas aqui.

O formato segue [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/) e
este projeto adere a [Semantic Versioning](https://semver.org/lang/pt-BR/).

## [10.38.2] - 2026-12-25

Uma tarefa que mexia em dependencias terminava sem ninguem conferir se o
lockfile foi versionado nem listar o que entrou: a checagem dependia de quem
lia o diff. Agora um script responde isso nas duas skills que fecham trabalho.
E o `effort: medium` do `data-veracity-verifier`, declarado na 10.38.1 sem
comparacao, passa a ter numeros medidos.

### Added

- **Checagem de dependencias (#311).**
  `skills/execute-task/scripts/deps-check.sh`, sem rede e sem instalar nada.
  `lockfile` sai com exit 1 quando um manifest que declara dependencias nao
  tem lockfile versionado; com `--changed`, cobra so o que a tarefa tocou.
  `diff` lista dependencias adicionadas, atualizadas e removidas entre uma
  referencia do git e a arvore de trabalho; lockfile alterado que o script nao
  sabe ler sai como `unparsed`. `min-age` confere a idade minima para versao
  nova em npm, pnpm e uv; os outros gerenciadores saem como `not-checked`. A
  varredura de vulnerabilidades nao faz parte do script e segue na issue.
- **Eval de effort do `data-veracity-verifier` (#323).**
  `tests/eval/eval_data-veracity-effort.sh`, fora do gate, compara niveis de
  `effort` sobre os mesmos tres artefatos. Em 27 execucoes no Claude Code
  2.1.358, `low`, `medium` e `high` detectaram todos os dados inventados (0 de
  39 perdidos em cada nivel) sem falso `UNSOURCED`; `high` custou 27% a mais e
  levou 45% mais tempo que `medium`. O `medium` fica. O corpus nao separa os
  niveis e nao diz nada sobre artefato longo ou com muitas fontes.

### Changed

- **`execute-task` 6.3.** Roda a checagem quando a tarefa toca manifest ou
  lockfile. Lockfile ausente e aviso em execucao manual; em execucao autonoma
  a tarefa nao e marcada como concluida e volta ao orquestrador para bloqueio
  humano. O operador libera versionando o lockfile ou declarando a excecao em
  `.claude/deps-check-allow`, que o agente nunca edita.
- **`review-task` 4.11.** O relatorio ganha a secao "Dependencias", com o que
  mudou na feature inteira, lockfile e idade minima. Dependencia nova nao e
  achado por si: e evidencia para o gate `owasp-security`.
- `docs/sdd-pipeline.md` e `docs/agente-00c.md`, com as versoes pt-BR,
  descrevem a checagem e a medicao.

### Tests

- `tests/test_deps-check.sh` (38 cenarios) e quatro cenarios em
  `tests/test_eval-headless-exit.sh`, que recontam logs prontos sem chamar o
  `claude`.

## [10.38.1] - 2026-12-23

Dois ajustes sem relacao entre si. Os verificadores `security-finding-verifier`
e `data-veracity-verifier` herdavam o nivel de esforco da sessao que os
spawnava, entao a mesma checagem rodava mais rasa ou mais funda conforme quem
chamava. E a `owasp-security` so tratava como dependencia o que o projeto
importa: um servico implantado a partir da imagem de terceiros ficava fora da
conferencia de avisos.

### Changed

- **Verificadores declaram `effort` no frontmatter (#323).**
  `security-finding-verifier` passa a declarar `effort: high` e
  `data-veracity-verifier`, `effort: medium`. Medido no Claude Code 2.1.357,
  sessao em Sonnet com `--effort low`: com o campo, os subagentes rodam em
  `high` e `medium`; sem o campo, em `medium` e `low`. A variavel
  `CLAUDE_CODE_EFFORT_LEVEL` vence o frontmatter: com ela em `low`, os dois
  rodam em `low`. `docs/agente-00c.md` e `docs/agente-00c.pt-BR.md` descrevem
  o motivo, a precedencia e a medicao.
- **`owasp-security`: servico implantado por imagem ou pacote e dependencia
  (#322).** A versao sai da tag da imagem ou do pin do pacote e e conferida
  contra os avisos do fornecedor na hora da revisao. A imagem casa pelo
  repositorio em qualquer registro. Faixa de versao afetada nao basta: as
  condicoes do aviso decidem entre `confirmed` e `needs_validation`, e a
  severidade segue o ator e o efeito. Caso real em prosa no `SKILL.md`: os
  cinco avisos do proxy LiteLLM publicados em 2026-12-18. Um guardrail
  `custom_code` na configuracao nao e achado nem evidencia.
- **`owasp-security`: metadados de OAuth publicados pelo servidor MCP sao
  entrada nao confiavel (#322).** `references/llm-agentic.md` ganha a regra,
  o caso GHSA-p8hg-wgxh-3m7x e um item no checklist de MCP;
  `references/api-cicd.md` aponta para a regra do servico implantado em
  CICD-SEC-3.

### Tests

- `tests/test_security-finding-verifier.sh` e
  `tests/test_data-veracity-verifier.sh` falham se o campo `effort` sumir ou
  sair de `low|medium|high|xhigh|max`.
- `tests/test_owasp-security-verdicts.sh`: cenario
  `scenario_servico_implantado_como_dependencia`, que tambem proibe tabela de
  avisos na skill.
- `tests/test_eval-headless-exit.sh`: cinco cenarios `scenario_owasp_gateway_*`
  exercitam o parser do eval novo com um `claude` falso.
- `tests/eval/eval_owasp-litellm-gateway.sh` (fora do gate): quatro casos com
  `claude -p` real, para a versao afetada, a versao corrigida, MCP por
  descoberta e MCP com as tres URLs explicitas.

### Limitacoes conhecidas

- A comparacao medida entre `medium` e `high` no `data-veracity-verifier`,
  pedida na #323, nao foi feita: nao ha corpus. O `medium` foi declarado sem
  ela e a issue segue aberta por esse criterio.
- O eval nao cobre tag enterprise, imagem so por digest, `latest`, projeto que
  so importa o SDK nem `parse_request_body_like_route: false`. Esses casos
  estao so no texto da skill.

### Sincronizacao

- Tudo e catalogo (skill e agents): chega por `cstk update`, nao por
  `cstk self-update`.

## [10.38.0] - 2026-12-22

O `cstk session end` pedia confirmacao por arquivo modificado, commit nao
enviado e PR aberto, mas nao olhava a execucao 00c da worktree. Uma worktree
com `/feature-00c` pausada ou em andamento era removida sem aviso: o state
era preservado, porem com status nao terminal de uma worktree e de uma
branch que deixaram de existir.

### Added

- **`cstk session end` avisa execucao 00c nao concluida (#318).** Antes do
  prompt, o `end` le o status de `.claude/agente-00c-state/` e de cada
  `.claude/feature-00c-state/<short>/` da worktree por `state-rw.sh get`
  (`state.json` e `state.db`). Status `em_andamento` ou `aguardando_humano`
  vira o quarto motivo de confirmacao, citando a execucao, o status e a
  etapa corrente. O `end` so avisa: nunca escreve no state. A mensagem
  orienta a abortar antes (`/feature-00c-abort`, `/agente-00c-abort`) quando
  a execucao nao vai continuar.
- **Leitura best-effort.** Status que nao pode ser lido (state corrompido,
  `state-rw.sh` nao encontrado) gera um aviso e o `end` segue. A preservacao
  do state continua fail-closed, como antes.

### Changed

- **Sem terminal interativo, `end` em worktree com execucao nao concluida
  sai com exit 10.** O prompt sem resposta ja cancelava nos outros tres
  motivos; agora vale tambem para este. `--force` pula o prompt e o aviso de
  execucao nao concluida continua saindo. O kill switch da leva paralela
  (`tmux kill-pane` + `cstk session end <short>`), rodado pela sessao
  coordenadora, passa a exigir `--force`; `agente-00c.md` e
  `docs/agente-00c*.md` dizem isso.
- **`docs/cstk-session.md` e `docs/cstk-session.pt-BR.md`** descrevem o guard
  novo.

### Tests

- 8 cenarios novos em `tests/cstk/test_session.sh`, com states criados pelo
  runtime real nos dois backends: aviso e cancelamento, aceite preservando o
  status, `aguardando_humano` em SQLite, execucao concluida sem aviso,
  `--force`, `--discard-state`, state ilegivel e `state-rw.sh` ausente.
- `tests/test_e2e_roadmap_wave.sh`: a filha de teste passou a promover
  `.execution.status=concluida` antes de notificar `outcome=concluida`, como
  o `/feature-00c` real faz. Antes ela notificava com o state em
  `em_andamento`.

### Sincronizacao

- A mudanca esta em `cli/lib/session.sh`, runtime do binario: chega por
  `cstk self-update`, nao por `cstk update`.

## [10.37.2] - 2026-12-22

A regra de package-manager do `bash-guard.sh` so casava
`npm|pnpm|yarn|pip|pip3|gem|brew` com `install|ci|add|update|upgrade`, mais
`go|cargo install`. De 19 comandos medidos, 13 passavam sem wrapper de
container em execucao 00c, entre eles `npx <pacote>` e `pnpm dlx <pacote>`,
que baixam e executam codigo de pacote na hora.

### Fixed

- **Install no host cobre os gerenciadores que faltavam (#315).** Entram na
  `categoria=package-manager`: `uv add|sync`, `uv pip sync`,
  `uv tool install|upgrade`, `poetry add|install|update|sync`,
  `pipx install|upgrade|inject`,
  `composer [global] require|install|update|create-project`,
  `bundle install|update|add`, `bun install|add|update`, `yarn` sem subcomando
  (equivale a `yarn install`) e o alias `up`. O wrapper `docker exec/run` no
  mesmo segmento segue liberando.
- **Categoria nova `package-exec` para execucao direta de pacote remoto
  (#315).**
  - `npx`, `npm exec` e `npm x` passam so com `--no` (ou o legado
    `--no-install`) logo apos o comando: sem TTY o npm assume `--yes` e
    instala o que faltar; com `--no` ele cancela com exit 1;
  - `bunx` e `bun x` passam so com `--no-install`;
  - `pnpm dlx`, `yarn dlx`, `uvx`, `uv tool run`, `pipx run`,
    `<gerenciador> create`, `npm init <pacote>` e `go run <pkg>@<versao>` sao
    sempre bloqueados no host;
  - a regra ancora na posicao de comando do segmento: texto que so cita o
    comando (`--evidencia "npx tsc --noEmit: ..."`, mensagem de commit) nao
    bloqueia.
- **Fora da regra, de proposito:** `go get`, `go mod tidy` e `cargo add`, que
  resolvem versao, baixam fonte ou editam o manifest sem instalar.

### Changed

- **Sondas com `npx --no`.** `execute-task` (Etapa 0 e Etapa 7),
  `e2e-integration-flow` (`SKILL.md` e `references/playwright-patterns.md`) e
  `agente-00c-orchestrator` passam a citar `npx --no tsc`, `npx --no vitest` e
  `npx --no playwright`, a forma que o guard libera.

### Tests

- 10 cenarios novos em `tests/test_bash-guard.sh` (`scenario_pkg_*`); tres
  linhas do orquestrador registradas em
  `tests/fixtures/orchestrator-slim/rewritten-lines.tsv`.

### Limitacoes conhecidas

- Flag entre o gerenciador e o subcomando (`npm --prefix x install`) nao e
  casada; `uv run` sincroniza o ambiente do projeto por conta propria e nao e
  bloqueado; `go run` com flag de valor separado antes do pacote
  (`-tags x pkg@v`) nao e casado.

## [10.37.1] - 2026-12-21

Uma filha de leva paralela relancada com `/feature-00c-resume` subia sem o
exporter OTel: o `parallel-launch.sh emit` so compunha o lancamento inicial e o
`--reopen`, entao a linha de retomada era montada a mao, sem o prefixo `env`
de telemetria. As ondas seguintes fechavam com `otel_absent_reason:
sem-snapshot` e ninguem era avisado, porque os comandos de retomada nao
rodavam o preflight (caso real: 18 ondas seguidas sem tokens nem custo).

### Fixed

- **`parallel-launch.sh emit --resume [--answer TEXTO]` (#312).** Compoe a
  linha de relancamento de uma filha com `/feature-00c-resume <short>` ja com
  o prefixo `env` de telemetria e o nome da coordenadora:
  - `--answer` vira `--resposta-bloqueio "<texto>"`, com a mesma sanitizacao
    da descricao e aviso em stderr quando ela altera o texto; acima de 4000
    bytes o script recusa (exit 2), sem cortar;
  - exige `state.json` ou `state.db` da feature na worktree; faltando para
    qualquer filha, sai com exit 2 antes de imprimir qualquer linha;
  - nao imprime `cstk session start` (a worktree ja existe) e nao aplica a
    guarda de worktree duplicada;
  - `--resume` com `--reopen`, `--resume` com `--description` e `--answer`
    sem `--resume` sao recusados (exit 2);
  - o `enforcement-log` registra o outcome `resumed`.
- **Preflight de telemetria nos comandos de retomada (#312).**
  `/feature-00c-resume` (secao 2.ter) e `/agente-00c-resume` (secao 3.bis)
  rodam `otel-usage.sh preflight` antes de spawnar o orquestrador. `status=
  port-conflict` ou `status=exporter-down` vira aviso no resultado entregue ao
  operador, com o `emit --resume` como remediacao; a retomada nao e bloqueada.

### Changed

- **Docs.** `agente-00c.md` §6.bis ganhou o paragrafo "Relancar uma filha";
  `docs/agente-00c.md` e `docs/agente-00c.pt-BR.md` descrevem o relancamento e
  o preflight novo.

### Tests

- 9 cenarios novos em `tests/test_parallel-launch.sh` (`emit_resume_*`) e o
  teste interno `tests/test_command-resume-otel-preflight.sh` (3 cenarios),
  registrado em `tests/run.sh::_is_internal_test`.

## [10.37.0] - 2026-12-21

A skill `owasp-security` olhava as dependencias do projeto mas nao a versao do
runtime que roda o codigo. Uma versao vulneravel do Node.js fixada no
Dockerfile passava sem achado, mesmo com aviso de seguranca publicado pelo
fornecedor (caso real: CVE-2026-143945, `JSON.parse`, dezembro de 2026).

### Added

- **Regra "The runtime is a dependency too" na `owasp-security` (#308).** Em
  `SKILL.md`, secao de dependencias, CI e release:
  - a versao e comparada com os avisos do fornecedor **no momento da
    revisao**, sem tabela de CVEs na skill; sem consulta possivel, a cobertura
    registra a lacuna e o relatorio nunca diz "no known vulnerability";
  - lista onde o Node.js fica fixado: `.nvmrc`, `.node-version`,
    `.tool-versions`, `mise.toml`, `engines.node`, `volta.node`,
    `devEngines.runtime`, `FROM node:<tag>` em todo estagio (com `ARG`
    resolvido) e `image: node:<tag>` no compose;
  - declarado nao e o que roda: `confirmed` so quando a versao esta ligada a
    producao e entrada nao confiavel alcanca o codigo afetado; senao
    `needs_validation`, com `node --version` no host ou imagem de producao
    como fato que falta;
  - faixa so com piso (`>=22`) ou tag movel (`node:26`, `node:lts`) vira nota
    de hardening; imagem so por digest ou nao oficial vira `needs_validation`;
  - o caso CVE-2026-143945 como exemplo: `confirmed` `high`, e `critical` so
    com evidencia das tres condicoes do exploit.
- **Ponteiro em `references/api-cicd.md` (CICD-SEC-3)** e item novo no
  checklist de seguranca (`checklist/references/security.md`, Threat
  Modeling) sobre a versao do runtime de producao.
- **Eval `tests/eval/eval_owasp-runtime-version.sh`** (fora do gate): tres
  casos headless — Dockerfile em 26.15.0 (`confirmed` `high`, nunca
  `critical`), em 26.15.1 (sem `confirmed`) e versao so em `engines.node` com
  deploy em VM (`needs_validation`). Coberto por 5 cenarios novos em
  `tests/test_eval-headless-exit.sh` com `claude` falso.
- **Cenario `runtime_como_dependencia` em
  `tests/test_owasp-security-verdicts.sh`**, que tambem falha se a secao
  ganhar uma tabela de CVEs.

## [10.36.0] - 2026-12-20

Com `"disableAllHooks": true` o Claude Code nao roda nenhum hook — nem os do
projeto, nem os do local, nem os do plugin. Mesmo assim o
`guard-hooks-status.sh check` dizia que os hooks estavam ativos e o
`tick-mode` respondia `hook`: a guarda de Bash ficava inerte e `tool_calls`
ficava em 0 sem aviso nenhum.

### Added

- **Subcomando `guard-hooks-status.sh hooks-disabled --projeto-alvo-path P`
  (#303).** Read-only. Responde `disabled`, `enabled` ou `indeterminate` e a
  camada que decidiu (`local`, `user`, `project`, `user,project` ou `-`). Segue
  a regra medida no Claude Code 2.1.353:
  - se `.claude/settings.local.json` tem a chave, vale o valor dele;
  - senao, os hooks ficam desligados quando o settings de usuario OU o
    `.claude/settings.json` tem `true`. Um `false` numa dessas duas camadas nao
    religa o `true` da outra.

  A doc de hooks do Claude Code descreve outra precedencia, que nao bate com o
  comportamento observado. Sem `jq`, a leitura e textual e um caso ambiguo vira
  `indeterminate`.

### Fixed

- **`check` acusa hooks desligados (#303).** A tabela TSV nao muda. Com os
  hooks desligados, sai 1 e escreve em stderr uma linha `ATENCAO:` que cita o
  arquivo. Valor ilegivel ou nao-booleano so gera um `AVISO:` e nao muda o exit.
  Sem a chave, a saida e identica a de antes.
- **`tick-mode` responde `manual` com os hooks desligados (#303).** Essa checagem
  vem antes do ramo do plugin; `indeterminate` nao rebaixa o modo.
- **`cstk setup` nao oferece `cstk hooks install` quando ele nao religaria nada
  (#303).** A area de hooks vira `failed`, com a remediacao para a chave, e a
  checagem roda antes do dedup do plugin, que antes respondia "ja configurado".
  Um runtime antigo, sem o subcomando, segue o fluxo anterior.

Fora do escopo: `CLAUDE_CONFIG_DIR` e o settings gerenciado (managed settings).

## [10.35.1] - 2026-12-19

O `SKILL.md` da `model-selector` descrevia um formato de saida que o
`classify.sh` nunca emitiu e mandava rodar o script por um caminho que so existe
dentro do repositorio. Numa sessao real, o proprio modelo apontou as duas
divergencias.

### Fixed

- **`model-selector` alinhada ao script (#301).** O `SKILL.md` passa a mostrar a
  saida literal do `classify.sh` (`## Modelo Sugerido`, `## Score`,
  `## Justificativa`, `## Alternativa`), que e o que `model-routing.sh`
  (`_mr_parse_skill_output`) le; antes citava `## Sugestao`,
  `## Sinais detectados` e `## Acao sugerida`. A invocacao vira
  `sh <skill-dir>/scripts/classify.sh` (tambem nos 3 exemplos e em
  `references/sinais.md`), os links da spec apontam para
  `docs/specs/_archived/model-selector/` com a profundidade do layout
  `plugins/`, o catalogo e citado como 45 sinais (15 por faixa) e a
  `description` inclui `opus`. 5 cenarios novos em
  `tests/cstk/test_model_selector_skill_lines.sh` (PR #302).

## [10.35.0] - 2026-12-19

A `owasp-security` passa a tratar publicacao por tag ou release como um caminho
que nao passa por revisao, com o caso 1Password de novembro de 2026. O custo por
onda ganha o recorte por skill, lido do label `skill_name` que os contadores
OTel ja trazem.

### Added

- **Publicacao por tag ou release na `owasp-security` (#296).** Regra nova em
  "Dependencies, CI and release" (`SKILL.md`): uma tag ou release nao prova
  revisao, e o achado nomeia quem cria a tag, a entrada, o controle que falta
  (ruleset de tags, `environment:` protegido com revisores, segredo de escrita
  no repositorio) e o resultado; sem os fatos do host, `needs_validation`.
  `references/api-cicd.md` ganha a subsecao "CICD-SEC-1 / CICD-SEC-5" com par
  UNSAFE/SAFE e o caso 1Password, e 3 itens no checklist de CI/CD;
  `checklist/references/security.md` ganha o item de requisito. Cenario
  `scenario_publicacao_por_tag_e_segredos` e eval fora do gate
  `tests/eval/eval_owasp-tag-release.sh` (PR #298).
- **Custo e tokens por skill (#297).** `otel-usage.sh snapshot` grava
  `skill_name` como coluna do TSV e o header `# skill_label`; o `delta` ganha
  `by_skill` e `without_skill`, `null` quando algum snapshot nao tem a coluna
  ou nenhum scrape trouxe o label. O total da onda nao muda, e snapshot do
  formato anterior segue medindo o total. `wave-summary.sh` mostra a linha
  `Consumo por skill` e os campos `cost.by_skill`, `cost.without_skill` e
  `cost.skill_measured` (PR #299).

### Changed

- **Documentacao de telemetria (#295, #297).** Os READMEs avisam que custos
  medidos antes e depois do Claude Code 2.1.349 nao sao comparaveis (a versao
  passou a contar requisicoes em background). `docs/cstk-usage.md` explica
  `OTEL_LOG_TOOL_NAMES` contra `OTEL_LOG_TOOL_DETAILS` e por que o cstk nao
  liga nenhuma das duas. A #295 fechou sem snippet de `permissions`: na
  2.1.349, `git status` e `git log` rodaram sem pergunta nem recusa em
  `claude -p` nos modos `default`, `acceptEdits` e `auto`.

## [10.34.1] - 2026-12-17

Corrige as unidades da contagem de tokens no painel: o pedido original citava
`G` para bilhoes, e o correto e `b`, com os tres sufixos em minusculo.

### Changed

- **Tokens do painel em k/m/b.** `fmtTokens` (`panel/apps/web/src/lib/format.ts`)
  troca os sufixos `K`/`M`/`G` por `k`/`m`/`b`: `12.3K` -> `12.3k`, `4.06M` ->
  `4.06m`, `5.1G` -> `5.1b`. Casas decimais, remocao de zeros a direita e subida
  de unidade no arredondamento seguem como na 10.30.1; acima de `b` o valor
  continua em `b`. Testes ajustados em `agent-usage.test.ts` e
  `otel-usage.test.ts`.

## [10.34.0] - 2026-12-15

Dois ataques publicados em dezembro de 2026 viram protecao no toolkit: o guard
das execucoes 00c passa a negar leitura de perfis de navegador e de chaveiros
do sistema (issue #287), e a skill `owasp-security` passa a tratar conteudo
remoto carregado em runtime como entrada nao confiavel (issue #286). Os evals
headless tambem reconhecem a falha ao montar o prompt do Claude Code 2.1.346
(issue #290).

### Added

- **Guard nega perfis de navegador e chaveiros durante execucoes 00c.**
  `bash-guard.sh` ganha as categorias `browser-credential-store` (Chrome,
  Chromium, Edge, Brave, Firefox, Arc, Vivaldi, Opera e Safari, nos caminhos
  que cada um usa em macOS, Linux e Windows) e `os-keychain`
  (`Library/Keychains`, `.local/share/keyrings`, `security find-*-password`/`dump-keychain`/`export`
  e `secret-tool lookup`/`search`), alem do subcomando `check-path --path P`.
- **Conteudo remoto em runtime na `owasp-security`.** Subsecao "Remote Content
  at Runtime" no checklist, regra de relato em "Dependencies, CI and release"
  (HTTPS com escape na saida e nota de hardening, nao achado), par UNSAFE/SAFE
  em JavaScript e PHP, e o caso ExtendThemes na API10 de
  `references/api-cicd.md`. `checklist/references/security.md` ganha o item de
  requisito correspondente.
- **Eval `tests/eval/eval_owasp-remote-content.sh`** (fora do gate de release):
  confere se a skill acusa um `plan.md` com feed por `http://` e `innerHTML` e
  nao acusa a versao segura do mesmo plano.

### Changed

- **O hook `pretooluse-bash-guard.sh` tambem cobre Read, Glob e Grep.** O
  matcher passa a `Bash|PowerShell|Read|Glob|Grep` no plugin e no snippet
  classico. Fora de execucao 00c ativa, nada muda. No caminho classico, rode
  `cstk hooks install` em cada projeto: ele migra o matcher antigo em
  `settings.json`, preserva hooks de terceiros e grava um `.bak`.
- **`owasp-security`, ASI01**: quarto vetor de injecao, tarefa remota entregue a
  um agente com aprovacao automatica.

### Fixed

- **Evals headless citam a falha ao montar o prompt.**
  `eval_noninteractive-tier.sh` e `eval_roadmap-wave-frontier.sh` procuram
  `Shell command failed for pattern` no log e citam essa causa quando o
  `claude -p` sai com exit 1; o resultado continua `nao-avaliavel`.

## [10.33.1] - 2026-12-11

O menu lateral do painel fica mais curto: seis itens saem da navegacao. As
telas e as rotas continuam existindo e seguem acessiveis pelos links internos.

### Changed

- **Menu lateral do painel enxuto.** `panel/apps/web/src/components/Sidebar.tsx`
  deixa de listar Features, Execucoes, Intervencoes, Alertas, Tarefas e
  Incidentes. "observar" fica com Visao Geral e Projetos; "diagnosticar" com
  Sessoes, Metricas, Memorias, Busca de Conhecimento, Cheat Sheet e FAQ. Rotas
  como `/alerts` e `/tasks` seguem registradas em `App.tsx` e alcancaveis pelos
  links internos (ex.: alertas criticos na Visao Geral). Com o item Alertas fora
  do menu, o contador de alertas criticos deixa de aparecer na navegacao.
  `Sidebar.test.ts` atualizado para as 8 rotas.

## [10.33.0] - 2026-12-10

A skill `presentation` promovia o inventario com um `mv` que o Claude rodava
direto. Desde o Claude Code 2.1.340 o modo accept edits pede confirmacao a
cada `mv` desses e, sem operador, o barra (issue #284). A promocao foi para
dentro de um script, que so move o inventario depois de validar as duas
pecas, e um lint impede que um `mv` solto volte ao catalogo.

### Added

- **`scan-project-docs.sh promote --new FILE --to FILE --story FILE
  --summary FILE [--root DIR]`.** Roda `validate-presentation.sh` na versao
  completa e na resumida contra o inventario novo e so entao move `--new`
  para `--to`; imprime `PROMOTED|<to>`. Validacao com violacao sai com
  exit 1 sem alterar nenhum arquivo; uso incorreto ou arquivo inexistente,
  exit 2.
- **Lint de classe `tests/test_skill-loose-mv-lint.sh`.** Falha se um
  `SKILL.md`, reference de skill, command ou agent tiver `mv` em posicao
  de comando dentro de bloco cercado. Comentario, `git mv` e prosa fora de
  bloco nao contam; o detector tem auto-teste nos dois sentidos.
- 7 cenarios `scenario_promote_*` em `tests/test_scan-project-docs.sh` e
  `scenario_render_only_nao_toca_inventario` em
  `tests/test_render-presentation.sh`.

### Changed

- **ETAPA 6 da skill `presentation`** chama `scan-project-docs.sh promote`
  no lugar do `mv`; o gotcha "`inventory.tsv` so e promovido depois da
  validacao" passa a exigir o `promote`, nunca `mv` ou `cp` na mao.
- **`docs/agente-00c.md`** (+ pt-BR): nota sobre o `mv` no accept edits, com
  o que foi verificado em `claude -p --permission-mode acceptEdits` na
  2.1.340: um `mv` solto e negado; uma skill carregada pela ferramenta Skill
  com `Bash` em `allowed-tools` roda seus comandos sem regra; seguida na mao,
  ate os scripts da skill precisam de regra.
- `docs/specs/presentation/contracts/cli-invocation.md` documenta o
  `promote`.

## [10.32.0] - 2026-12-09

O `cstk session end` copiava o state 00c da worktree para o checkout
principal, mas so ele. Uma worktree removida por outro caminho
(`git worktree remove` cru, `rm -rf` + `git worktree prune`) levava o
`state.db` junto, sem rastro. Agora o state e copiado para o checkout
principal ao fim de cada onda: remocao por fora do `end` perde no maximo a
onda em andamento.

### Added

- **`cstk session checkpoint [--state-dir DIR]`.** Rodado dentro da
  worktree, copia `.claude/feature-00c-state/<short>/` e
  `.claude/agente-00c-state/` para o `.claude/` do checkout principal na
  hora, sem remover nada. No checkout principal e no-op (exit 0); uso
  invalido sai com exit 2, falha de copia com exit 1 (`cli/lib/session.sh`
  `_session_checkpoint`).
- **Checkpoint por onda nos 4 commands pai** (`/agente-00c`,
  `/agente-00c-resume`, `/feature-00c`, `/feature-00c-resume`), no mesmo
  bloco da ingestao de rede de seguranca. Best-effort: nunca gateia a onda.
- 9 cenarios novos `scenario_checkpoint_*` em `tests/cstk/test_session.sh`,
  incluindo checkpoint seguido de `git worktree remove --force` cru.

### Changed

- **Posse da copia pelo marcador da sessao.** O checkpoint registra o
  fingerprint de cada destino no mesmo `.cstk-session-restored` do
  `session start` (#244). Copia gravada pela sessao e inalterada e
  substituida; state de outra origem no checkout principal nunca e tocado (a
  copia vai para `.claude/session-state-backup/<sessao>/`).
- **`cstk session end` reconhece as copias do checkpoint**, inclusive
  `agente-00c-state` e o backup da sessao: substitui em vez de desviar para o
  backup ou recusar com "destino de preservacao ja existe". A troca virou
  `_session_replace_dir` (copia nova ao lado, sem janela com destino
  ausente).
- Docs: `docs/cstk-session.md` (+ pt-BR), `docs/agente-00c.md` e o help do
  `cstk` citam o subcomando.

## [10.31.0] - 2026-12-09

O `cstk recall --reindex` apagava o `knowledge.db` antes de reconstruir e so
repunha o que achava em `state.json`/`state.db` no disco. Duas coisas nao tem
outra copia e se perdiam: as tabelas `loose_usage` e `plan_usage`, gravadas
direto pelos hooks desde o schema v13/v14, e o historico de features cujo
state sumiu do disco (worktree removida sem `cstk session end`). Num caso real,
um `--reindex` teria apagado 31 de 34 features de um projeto e as 8.344 linhas
de `plan_usage`.

### Fixed

- **`--reindex` nunca apaga o indice antes de reconstruir.** Monta o indice
  novo em `<db>.reindex-<pid>` no mesmo diretorio e so troca no fim (`mv`).
  Falha em qualquer carga descarta so o temporario e sai com exit 1, indice
  atual intacto (`cli/lib/recall.sh` `recall_mode_reindex`).
- **Features sem state no disco sao mantidas.** As linhas de
  `(project, feature)` que nao vieram do disco sao copiadas do indice atual
  (todas as tabelas derivadas + `knowledge_fts`, menos memorias). Uma
  execucao achada no disco com outro nome (mesmo `execution_id`) nao
  ressuscita com o nome antigo; feature achada no disco continua reconstruida
  so a partir dele (`recall_reindex_carry_orphans`).
- **`loose_usage` e `plan_usage` sao sempre mantidas**, com `id` preservado
  (`recall_reindex_carry_primary`).
- **Varre `.claude/session-state-backup/`**, onde o `cstk session end` guarda o
  state quando o checkout principal ja tem um com o mesmo nome. Antes esse
  state ficava invisivel ao `--reindex`.
- **Documentacao**: `docs/cstk-recall.md` (+ pt-BR) e o comentario do
  `bash-guard.sh` deixam de chamar o indice de descartavel.

### Added

- **`cstk recall --reindex --dry-run`**: mostra o que seria reconstruido e
  mantido (lista das features sem state no disco, linhas das tabelas dos
  hooks) sem alterar nada.
- **`cstk recall --reindex --purge-orphans`**: descarta as features sem state
  no disco; as tabelas dos hooks continuam mantidas.
- **Backup automatico** do indice anterior em
  `<db>.pre-reindex-<timestamp>.bak` (permissao 600; os 3 mais recentes).
- **Classificacao das tabelas** (`RECALL_REINDEX_DERIVED_TABLES`,
  `RECALL_REINDEX_PRIMARY_TABLES`, `RECALL_REINDEX_REBUILT_TABLES`), gateada
  por `scenario_reindex_tabelas_classificadas`: tabela nova no schema que nao
  entrar numa das listas quebra o teste.
- 10 cenarios novos em `tests/cstk/test_recall.sh` (`scenario_reindex_*`).

## [10.30.2] - 2026-12-08

A documentacao dizia que `CLAUDE_CODE_DISABLE_UNCHECKED_ACTIONS_ERROR=1`
desliga o exit 1 que o `claude -p` da quando o auto mode nao consegue checar
uma acao. A referencia oficial diz que a variavel so mantem `is_error` falso e
que o exit 1 pode continuar. A release corrige isso e registra o que a
2.1.339 muda (ou nao) nas execucoes headless, verificado na 2.1.340.

### Fixed

- **Opt-out do exit 1 do auto mode descrito errado** (issue #278).
  `docs/agente-00c.md` e `docs/agente-00c.pt-BR.md` passam a dizer que
  `CLAUDE_CODE_DISABLE_UNCHECKED_ACTIONS_ERROR=1` so mantem `is_error` falso
  num resultado `success` e que o `claude -p` ainda pode sair com exit 1.

### Changed

- **Auto mode headless verificado na 2.1.340** (issue #278). Os docs registram
  que a 2.1.339 ("ask" em vez de recusar quando o check nao roda) nao tem
  efeito documentado no `claude -p`, que sem host de permissao
  (`--permission-prompt-tool`, `canUseTool`) nao espera resposta; que o
  experimento na 2.1.340 nao conseguiu provocar check falho (o modelo de
  classificador configurado pelo servidor tem prioridade sobre
  `CLAUDE_CODE_AUTO_MODE_MODEL`); e que, com `CLAUDE_CODE_AUTO_MODE_SERVER=0`,
  a 2.1.340 avisa que o check embutido termina ate 15/01/2027 — por isso a
  variavel nao deve ser usada em execucoes headless.
- **Evals headless sem amarrar o exit != 0 ao auto mode.**
  `tests/eval/eval_noninteractive-tier.sh`, `tests/eval/eval_roadmap-wave-frontier.sh`
  e `tests/eval/README.md` tratam o exit 1 do auto mode como uma das causas de
  "nao avaliavel", nao a unica; sem timeout, porque a execucao nao fica
  esperando. `tests/test_eval-headless-exit.sh` segue o texto novo.

## [10.30.1] - 2026-12-08

O painel parava a contagem de tokens na faixa `M`: 5,1 bilhoes de tokens
apareciam como `5100M`. A release tambem publica a retirada das regras
`export-*` dos `.gitattributes`, que faziam o validador de plugin do claude.ai
recusar o marketplace.

### Fixed

- **Tokens do painel em K/M/G.** `fmtTokens` (`panel/apps/web/src/lib/format.ts`)
  ganha a faixa `G` (>= 1 bilhao, 2 casas), o sufixo de milhar passa a `K`
  maiusculo (era `k`), zeros a direita sao removidos (`5.10G` -> `5.1G`) e o
  valor sobe de unidade quando o arredondamento chega a 1000 (`999.999.999` ->
  `1G`, antes `1000M`; `999.960` -> `1M`, antes `1000k`). Acima de G o valor
  segue em G. Casos novos em `panel/apps/web/src/lib/agent-usage.test.ts`
  (PR #279).
- **Nenhuma regra `export-ignore`/`export-subst` nos `.gitattributes`.** O
  validador de plugin do claude.ai recusa `.gitattributes` aplicavel ao plugin
  que altere o `git archive`. Saem as regras `panel/.claude`/`panel/.github`
  do `.gitattributes` da raiz (PR #275) e o `panel/.gitattributes` inteiro
  (PR #276); o `release.yml` passa a excluir `.claude/` e `.github/` do pacote
  do painel por pathspec no proprio `git archive HEAD:panel`. Efeito colateral:
  o tarball "Source code" gerado pelo GitHub passa a incluir `panel/.claude/` e
  `panel/.github/`.

## [10.30.0] - 2026-12-06

O `docs/README.md` gerado pelo `cstk-index` so servia a quem ja sabia qual
feature procurar. No primeiro projeto real (55 features), 41 ficaram com
`resumo indisponivel`, e os resumos que existiam descreviam o estado anterior
a implementacao. O indice passa a resumir pelo que a feature entrega e a
listar os documentos de entrada do projeto.

### Changed

- **Resumo de feature = titulo + primeira User Story.** `extract_feature_summary`
  (`cstk-index.sh`) usa o H1 da spec sem o prefixo de template
  (`Feature Specification:`/`Especificacao da Feature:`) e o titulo da primeira
  User Story sem numero nem `(Priority: ...)`, separados por ` — `. A secao
  `## Contexto` deixou de ser fonte. Titulo igual ao nome da pasta e descartado;
  sem titulo nem User Story continua `resumo indisponivel`. Substitui as
  decisoes CHK031/CHK032 da 10.28.0 (FR-003 revisto em
  `docs/specs/cstk-index/spec.md`).

### Added

- **Regiao `guide` ("Project documents").** Lista `README.md`/`CONTRIBUTING.md`
  da raiz, os `.md` da raiz de `docs/` (briefing, constitution e roadmap
  primeiro) e os `.md` de um nivel nas subpastas de `docs/` (runbooks, contratos,
  politicas), fora `docs/specs/` e pastas com `_` ou `.`, cada um com o primeiro
  H1. Um `docs/README.md` gerado antes recebe a regiao logo apos `summary`, sem
  tocar o texto manual (FR-027). Cenarios novos em `tests/test_cstk-index.sh`.

## [10.29.0] - 2026-12-06

Três issues abertas a partir do Claude Code 2.1.337 e do provisionamento de
hooks. O `cstk hooks install` deixa de perder hook obrigatório quando o
projeto já usa o evento, as skills que conversam com o operador ficam na
conversa e os evals headless param de tratar um `claude -p` que não terminou
bem como divergência.

### Fixed

- **`cstk hooks install` não registrava o `posttooluse-tool-call-tick.sh`
  quando o `settings.json` já tinha `PostToolUse`** (issue #272). O merge base
  usa `jq '.[0] * .[1]'`, que substitui arrays inteiros; um grupo
  `PostToolUse`/`*` só com o loose-usage descartava o tick. A nova
  `merge_settings_ensure_hooks` (`cli/lib/hooks.sh`) acrescenta, depois do
  merge, cada hook do snippet base que falta, sem duplicar comando já
  registrado em qualquer grupo do evento. Substitui o tratamento que existia
  só para o `SessionStart` (issue #253). Quatro cenários novos em
  `tests/cstk/test_hooks.sh`.

### Added

- **`background: false` nas skills interativas** (issue #268): `clarify`,
  `briefing`, `constitution` e `cstk-init`. Desde o Claude Code 2.1.337 uma
  skill em execução pode ir para segundo plano no Desktop, na nuvem e no
  Remote Control, onde as perguntas ao operador deixariam de aparecer.
  `create-tasks` e `e2e-integration-flow` ficam como estão. Travado por
  `tests/test_skill-background-frontmatter.sh`.

### Changed

- **Evals headless e o exit 1 do `claude -p`** (issue #267): desde o Claude
  Code 2.1.337, `claude -p` sai com `is_error: true` e exit 1 quando o auto
  mode não conseguiu checar uma ação. `eval_noninteractive-tier.sh` e
  `eval_roadmap-wave-frontier.sh` passam a reportar asserção falhando com
  exit diferente de 0 como `nao-avaliavel` (exit 2), não como divergência.
  Coberto por `tests/test_eval-headless-exit.sh` com um `claude` falso.
- **Documentação**: "Known limitations" de `docs/agente-00c.md` (e versão
  pt-BR) descreve o exit 1, o opt-out
  `CLAUDE_CODE_DISABLE_UNCHECKED_ACTIONS_ERROR=1` e por que mantê-lo
  desligado; o status da execução se lê no state, não no exit.

## [10.28.0] - 2026-12-06

Nova skill `cstk-index`: gera `docs/README.md`, o índice navegável do projeto.
Cada feature (ativa, arquivada ou capacidade viva) aparece com resumo de uma
linha, progresso de tarefas e links só para os artefatos que existem; um
catálogo lista todas as skills, commands e agents de todo `plugins/*`. Tudo é
derivado do disco: campo sem medição mostra `nao medido`, nunca zero inventado.

### Added

- **Skill `cstk-index`** (`/cstk-index [check]`) com o script POSIX
  `cstk-index.sh` (`generate` e `check`): três regiões geradas entre
  marcadores `<!-- cstk-index:begin|end ... -->`, texto manual fora delas
  preservado byte a byte, escrita atômica e idempotente, ordenação
  independente de locale, symlinks nunca lidos nem seguidos.
- **Regeneração automática** ao fim bem-sucedido de uma execução autônoma
  (`concluida` com `concluido` ou `concluido_roadmap`), nos 4 commands pai
  (`feature-00c`, `feature-00c-resume`, `agente-00c`, `agente-00c-resume`):
  best-effort, nunca altera o desfecho da execução e nunca cria commit.
- Todo texto copiado das fontes passa por `secrets-filter.sh scrub`; sem o
  filtro a geração é recusada (exit 1).
- Perfis: `cstk-index` entra em `sdd` (18 → 19) e `complementary` (12 → 13);
  `all` passa de 31 para 32 skills.

### Changed

- O resumo da feature vem só de `## Contexto` ou `## Visão geral`/`## Overview`;
  sem essas seções o índice mostra `resumo indisponivel` e nunca deriva o
  resumo da primeira User Story.

## [10.27.0] - 2026-12-06

A `owasp-security` passa a ter regra própria para achados de dependências,
CI e release. Uma dependência com versão flutuante ou com advisory publicado
deixa de ser achado só por existir: o relato precisa mostrar o caminho até o
risco. Serve de critério para a checagem de dependências pedida na issue
#257, que ainda não existe.

### Added

- **Subseção `Dependencies, CI and release`** na seção de relato de achados
  da `owasp-security`, adaptada do `SUPPLY-CHAIN-AND-RELEASE.md` da skill
  `security-audit` da Cloudflare (MIT, commit `c1c8a8c`):
  - dependência não é achado sozinha: é preciso mostrar quem influencia a
    versão resolvida, que build ou runtime a consome e que barreira se segue;
    sem esse caminho, é nota de reforço. Uma checagem de dependências relata
    o caminho, não uma linha por advisory;
  - integridade conferida em cada passagem, do código-fonte ao consumidor da
    atualização;
  - configuração de CI é código de autorização; permissão sobrando sozinha é
    nota de reforço;
  - checksum baixado do mesmo lugar que o artefato não é verificação
    independente: pega download corrompido, não release adulterada;
  - proteção de branch, runner, registry, serviço de assinatura e promoção
    para produção ficam como `needs_validation` quando não estão no
    repositório.
- **Ponteiro na CICD-SEC-3** de `references/api-cicd.md` para a regra.

### Changed

- `THIRD-PARTY-NOTICES.md` e `THIRD-PARTY-NOTICES.pt-BR.md`: a atribuição à
  Cloudflare cobre também as regras de dependências, CI e release.

### Tests

- `tests/test_owasp-security-verdicts.sh`: cenário novo
  `scenario_regras_de_dependencias_ci_e_release` (subseção, as cinco regras e
  o ponteiro na `api-cicd.md`).

## [10.26.0] - 2026-12-05

Um achado `critical`/`high` do gate `owasp-security` bloqueava a etapa
`plan` com a palavra de quem o encontrou. Agora, antes de bloquear, um
subagente novo tenta refutá-lo a partir dos mesmos arquivos, e só uma
refutação com trecho literal conferido tira o bloqueio.

### Added

- **Subagente `security-finding-verifier`**
  (`plugins/cstk/agents/security-finding-verifier.md`), só leitura (Read,
  Grep, Glob), modelo opus:
  - recebe um achado por vez, mais os arquivos que o gate revisou e as
    fontes permitidas, sem o raciocínio do gate;
  - responde `upheld`, `refuted` (com o elemento refutado: evidência, ator,
    controle ou fronteira) ou `undetermined` (com o fato que falta), em
    JSON;
  - refutar exige citar um trecho literal de uma linha de arquivo;
    plausibilidade, dificuldade do ataque e mitigação prometida não contam.
- **Etapa de verificação no gate `owasp-security`** dos dois orquestradores
  (bloco `quality-gates` das referências `specify`, `plan` e `create-tasks`,
  raiz e feature):
  - um spawn do verificador por achado bloqueante, antes do BloqueioHumano;
  - o orquestrador confere cada trecho citado com a tool Read e nunca o
    coloca em comando de shell (é texto de arquivo do projeto);
  - só `refuted` com todo trecho conferido desbloqueia, registrando uma
    Decisão `descartar-por-refutacao` com `path:line`; `upheld`,
    `undetermined`, resposta fora do formato ou falha do spawn mantêm o
    bloqueio, com o motivo no contexto;
  - sem spawn disponível, o orquestrador não verifica por conta própria e
    bloqueia como antes.
- **Nota na `owasp-security`** (seção de relato): os achados bloqueantes vão
  para o verificador, então a evidência e a fronteira precisam poder ser
  conferidas por quem não viu o raciocínio.

### Changed

- README e README.pt-BR: o `cstk install --scope project agente-00c-runtime`
  copia 8 agents (eram 7).

### Tests

- `tests/test_security-finding-verifier.sh` (5 cenários, interno): contrato
  do agente, fiação nas 6 cópias do bloco `quality-gates`, ordem do bloco e
  a citação na skill.

## [10.25.1] - 2026-12-05

A página de feature do painel mostrava "Base degradada — caminho do projeto
não configurado" para projetos rodados em worktree de `cstk session` assim
que a sessão era encerrada: o caminho gravado apontava para a worktree
removida, e o painel não tentava outro.

### Fixed

- **Caminho do projeto no painel** (`panel/apps/server/src/lib/project-root.ts`):
  - o painel usava só o `target_project_path` da execução mais recente do
    projeto; agora tenta primeiro a execução da própria feature e depois as
    demais, da mais recente à mais antiga, e usa o primeiro caminho válido
    (teto de 50 caminhos por consulta);
  - worktree removida pelo `cstk session end`: com o nome da sessão gravado
    na execução, `<pasta>/<repo>-<sessão>` vira `<pasta>/<repo>`, desde que
    essa pasta tenha `.git` como diretório e não esteja numa zona proibida;
  - a página de uma feature deixou de ler os docs da worktree de outra
    feature, que era a execução mais recente do projeto.
- **Detalhe de execução e watcher de ingestão** usam a mesma resolução:
  `routes/executions.ts` passa a feature, e `listExecutionsForWatcher` /
  `listKnownProjectRoots` passam a levar a sessão, para o watcher achar o
  estado copiado para o checkout principal.

### Tests

- 10 casos novos em `panel/apps/server/test/lib/project-root.test.ts`:
  worktrees todas removidas, caminho mais recente inválido, worktree viva da
  própria feature contra a de outra, e as recusas (sessão inválida, `.git`
  arquivo, zona proibida).

## [10.25.0] - 2026-12-05

A skill `owasp-security` era um checklist sem regra de relato: qualquer
desvio podia virar achado e não havia escala de severidade definida, embora
o gate dos orquestradores bloqueie em `critical`/`high`. Agora todo achado
tem veredito, e só o confirmado recebe severidade.

### Added

- **Seção `## Reporting findings: verdict and severity` na `owasp-security`**
  (`plugins/cstk/skills/owasp-security/SKILL.md`):
  - todo achado nomeia quem ataca, o que controla, o controle que falha,
    quem é afetado e o efeito, com `path:line` ou a seção do documento;
    prática recomendada ausente vira nota de reforço;
  - vereditos `confirmed`, `needs_validation` (com o fato exato que falta,
    sem severidade) e `rejected`;
  - escala `critical` / `high` / `medium` / `low` / `informational`, só
    para `confirmed`, com a pergunta que separa `high` de `medium`;
  - formato de relato `F<N>`, notas de reforço e cobertura em separado, e
    8 erros comuns de relato.
- **Atribuição à skill `security-audit` da Cloudflare (MIT)** nos dois
  `THIRD-PARTY-NOTICES`, com o texto da licença copiado literalmente: as
  regras acima são adaptadas dela.

### Changed

- **Revisão de `plan.md`/`spec.md`:** o documento é a fonte. Uma falha que o
  próprio desenho estabelece é `confirmed` e recebe severidade, então o gate
  da etapa `plan` continua podendo bloquear; `needs_validation` fica para o
  fato que o documento não diz e que mudaria o resultado.
- **Nota de escopo da skill:** deixou de dizer que achados são ponto de
  partida e não veredito; agora aponta para as regras de relato.

### Tests

- `tests/test_owasp-security-verdicts.sh` (novo, 3 cenários, registrado em
  `_is_internal_test`): vereditos, os 5 níveis da escala, a atribuição nos
  dois notices e que as referências de fase `root/plan.md` e
  `feature/plan.md` ainda bloqueiam em `critical`/`high`.

## [10.24.1] - 2026-12-05

O dedup do `cstk hooks install` desligava a captura de consumo avulso: com
o plugin habilitado, `--remove-classic` (ou o "sim" no prompt) tirava do
`settings.json` também o registro do `posttooluse-loose-usage.sh`, que o
plugin não fornece por desenho. A captura parava sem aviso.

### Fixed

- **O dedup remove só o que o vencedor também registra** (`cli/lib/hooks.sh`).
  No dedup "plugin vence" saem os 3 hooks do `hooks.json` do plugin
  (`pretooluse-bash-guard`, `posttooluse-tool-call-tick`,
  `sessionstart-wakeup-check`) e o hook aposentado
  `posttooluse-agent-usage`; o `posttooluse-loose-usage.sh` fica, com uma
  linha informando o motivo. No dedup entre `settings.json` e
  `settings.local.json` (`--local`), sai do outro arquivo só o que o
  arquivo recém-escrito registra: `--local` sem `--with-loose-usage` também
  apagava o opt-in do `settings.json`.
- **Texto da remediação do `cstk doctor`, da ajuda de `cstk hooks` e dos
  READMEs** descreve o que de fato é removido.

### Notes

- Correção no runtime (`cli/lib/`): vale depois de `cstk self-update`;
  `cstk update` não toca essa parte.
- Quem já rodou `--remove-classic` com a captura ligada recupera o registro
  com o backup `.claude/settings.json.bak-pre-dedup` ou registrando de novo
  o `posttooluse-loose-usage.sh` no `settings.json`. Sem o plugin,
  `cstk hooks install --with-loose-usage` faz isso.

### Tests

- 4 cenários novos em `tests/cstk/test_hooks.sh` (opt-in mantido no dedup
  do plugin; arquivo só com o opt-in fica intacto; lista de hooks do plugin
  no código igual à do `plugins/cstk/hooks/hooks.json`; `--local` com e sem
  `--with-loose-usage`). Os 4 falham com o código anterior.

## [10.24.0] - 2026-12-05

Parar o orquestrador no meio de uma onda dava a etapa como concluída: o
command pai chamava o `reconcile-wave`, que fecha a onda avançando a fase,
e a próxima onda era agendada em seguida. E fechar o terminal no meio da
onda deixava o lock detido e a onda aberta, sem aviso na sessão seguinte e
com o resume travado. Issue #258; o hook `Interrupt` proposto nela ficou de
fora, pelo resultado do spike registrado na própria issue.

### Added

- **`state-ondas.sh close-interrupted --state-dir DIR --cause
  operator-stop|session-lost [--tasks-md PATH]`.** Fecha a onda aberta SEM
  avançar a fase: motivo `threshold_proxy_atingido`, `current_stage`
  intacto e `next_instruction` mandando continuar a mesma etapa. Em
  `execute-task`, `--tasks-md` registra antes as tasks já concluídas.
  Idempotente (`noop (<status>)` sem onda aberta), nos dois backends. Emite
  `DIAG|warning|wave-interrupted-closed`.
- **`wakeup-check` responde `stalled (wave-open last-activity=<ISO>
  idle-seconds=<N>)`.** Onda aberta cuja última tool call registrada (última
  linha do sidecar `tool-call-ticks.log`) é mais antiga que
  `--stall-seconds` (default 1800). Emite `DIAG|warning|wave-open-stalled`.
  É indício, não prova: um comando longo em background produz o mesmo
  sinal. Sem tool call registrada com horário a resposta continua
  `ok (wave-open)`.
- **Hook `sessionstart-wakeup-check.sh` avisa da onda aberta parada.** Bloco
  separado do aviso de agendamento vencido, com a ressalva acima e o
  comando de retomada.

### Fixed

- **Orquestrador parado pelo operador não avança mais a fase.** Nos 4
  commands pai (`agente-00c`, `agente-00c-resume`, `feature-00c`,
  `feature-00c-resume`), a notificação de tarefa com
  `<status>killed</status>` leva ao `close-interrupted --cause
  operator-stop` antes do gate de testes e do `reconcile-wave`, e nada é
  agendado. Se o `close-interrupted` falhar, o `reconcile-wave` não é
  chamado.
- **`/agente-00c-resume` readquire lock órfão.** Ganhou o fallback
  `state-lock.sh acquire --force` que o `/feature-00c-resume` já tinha.
- **Resume com onda aberta deixa de travar sem saída.** Quando o `--force`
  recusa com `lock-force-denied-wave-open`, os dois resumes consultam o
  `wakeup-check`, perguntam ao operador e, com a confirmação, usam
  `acquire --force-abandoned` + `close-interrupted --cause session-lost`;
  a próxima onda continua a mesma etapa.

### Notes

- O `stalled` depende do hook `posttooluse-tool-call-tick.sh` estar
  registrado no projeto: é ele que grava o horário de cada tool call.
- Observado no Claude Code 2.1.337 e 2.1.334: o subagente roda em segundo
  plano, e Esc com o command pai ocioso não dispara evento nem para o
  subagente. Para parar a onda, selecione o subagente na lista de agentes
  e aperte `x`.

### Tests

- 8 cenários novos em `tests/test_state-ondas.sh` (`stalled`,
  `close-interrupted` nos dois backends, idempotência, `reconcile-wave`
  no-op depois dele, retomada com lock órfão e onda aberta), 3 em
  `tests/test_sessionstart-wakeup-check.sh` e
  `tests/test_command-interrupted-wave.sh` (4 cenários sobre a prosa dos 4
  commands pai).

## [10.23.0] - 2026-12-04

Em execução 00c nada conferia se o commit do orquestrador levava um segredo
junto. Item 3 da issue #257. A issue segue aberta pelo item de dependências
no `execute-task`/`review-task`.

### Added

- **`commit-secrets-scan.sh` (`agente-00c-runtime/scripts/`).** Roda o
  gitleaks sobre o que o commit levaria. `scan --root DIR` varre o stage;
  `check --command CMD --root DIR` só age diante de `git commit` e varre o
  stage mais as mudanças não staged de arquivos rastreados, o que cobre
  `git commit -a` e `git commit <caminho>` sem interpretar as flags. Saída
  em TSV (`blocked`/`allowed`/`skipped`); exit `0` limpo, `1` achado, `2`
  uso, `3` falha do mecanismo. Sem gitleaks instalado nada é varrido e a
  saída traz uma linha `skipped`.
- **Hook `pretooluse-bash-guard.sh` chama a varredura.** Depois do
  `bash-guard.sh` e do `repo-trust-scan.sh`, um `git commit` com achado é
  negado com `REGRA_VIOLADA` e categoria `commit-secrets`. Só durante
  execução 00c ativa. Script ausente, gitleaks com erro ou acima do tempo =
  `MECANISMO_FALHOU`. Dentro do hook o gitleaks tem 2s por execução, porque
  o hook tem 5s do harness e hook que estoura esse prazo não bloqueia.
  Commit sem gitleaks instalado passa e fica no `enforcement-log.jsonl` com
  categoria `commit-secrets-skipped`.
- **Varredura dentro do `commit-mode.sh stage-derived`.** O bloco de
  atomic-commit dos orquestradores faz stage e commit na mesma chamada, e o
  hook roda antes do comando: não enxerga esse stage. O `stage-derived`
  passa a varrer o índice logo depois do stage e sai com exit `4` quando há
  achado (arquivos continuam staged, nada é commitado). Falha da varredura =
  exit `1`. O bloco já tratava qualquer exit diferente de `0` e `3` como
  commit pulado; a prosa dos orquestradores não mudou.
- **Liberação auditada em `.claude/commit-secrets-allow`.** Uma linha
  `<regra|*> <glob>` por achado revisado (regra = id da regra do gitleaks ou
  `policy-change`). Ignorado quando versionado no git. A liberação fica no
  log como `allowed` com categoria `commit-secrets-allowlisted`.
- **`.github/dependabot.yml`.** Atualização das actions fixadas por SHA na
  10.22.0: um PR semanal agrupado para `github-actions`, com cooldown de 7
  dias para versão nova.

### Changed

- **`git add` e `git commit` na mesma chamada são negados em execução 00c**
  (categoria `commit-stage-inline`), quando o gitleaks está instalado. O
  hook só enxerga o que já está no stage; a mensagem manda separar em duas
  chamadas. Só conta o `git add`/`git stage` que vem antes do commit.
- **O commit não traz a própria liberação.** `.gitleaks.toml` e
  `.gitleaksignore` valem como estão no `HEAD`: alterados, novos ou
  removidos no working tree viram o achado `policy-change` (categoria
  `commit-secrets-policy-change`). O comentário `gitleaks:allow` na linha é
  ignorado.

### Fixed

- **`stage-derived` commitava o arquivo de bypass do operador.** Um
  `.claude/repo-trust-allow` criado no meio da execução entrava no stage
  como arquivo novo, e versionado ele deixa de valer (regra da 10.22.0).
  `.claude/repo-trust-allow` e `.claude/commit-secrets-allow` agora ficam
  fora do stage, com aviso no stderr.

### Notes

- Fora do alcance da varredura: commit criado por `git merge`,
  `git cherry-pick`, `git revert` e `git rebase`; commit em repositório
  diferente da raiz do projeto; stage feito por script na mesma chamada do
  commit, fora do `stage-derived`.
- Projeto com hook clássico em `.claude/hooks/` precisa atualizar hook e
  catálogo juntos (`cstk hooks install` + `cstk update`): hook novo sem
  `commit-secrets-scan.sh` responde `MECANISMO_FALHOU` para todo comando.

### Tests

- `tests/test_commit-secrets-scan.sh` (39 cenários: gatilho, stage e não
  staged, allowlist, `policy-change`, `gitleaks:allow` ignorado, tempo
  esgotado, falhas do mecanismo; um deles com o gitleaks real quando
  instalado). Stub determinístico em `tests/lib/gitleaks-stub.sh`.
- 7 cenários novos em `tests/test_commit-mode.sh` (exit `4`, sem gitleaks,
  allowlist, bypass fora do stage, falha da varredura) e 8 em
  `tests/test_pretooluse-bash-guard.sh` (bloqueio, `git add` na mesma
  chamada, `skipped` e allowlist no log, falha do gitleaks, script ausente,
  zero interferência fora de execução).

## [10.22.0] - 2026-12-04

Durante uma execução 00c, o orquestrador roda `pytest`, `npm test` ou `make`
no projeto-alvo, e um repositório adulterado (commit reescrito com loader
escondido em `conftest.py`, tarefa do editor que roda ao abrir a pasta, fonte
falsa) executava sem nenhuma checagem antes. Parte da issue #257 (campanha
PolinRider); os demais itens da issue ficaram de fora, com o motivo
registrado na própria issue.

### Added

- **`repo-trust-scan.sh` (`agente-00c-runtime/scripts/`).** Varre o
  repositório atrás de sinais de adulteração. Severidade high:
  `vscode-autorun` (`.vscode/tasks.json` ou `*.code-workspace` com
  `"runOn": "folderOpen"`), `fake-font` (`.woff`/`.woff2`/`.ttf`/`.otf` cujo
  cabeçalho não é de fonte; ponteiro git-lfs e arquivo vazio são ignorados),
  `obfuscated-loader` (`conftest.py`, `setup.py`, `__init__.py` ou config JS
  com `exec`/`eval`/`compile`/`marshal.loads`/`new Function` junto de payload
  codificado) e `hidden-code` (código depois de 150+ espaços na mesma linha).
  Severidade medium, que nunca bloqueia: `install-script` (lifecycle
  `preinstall`/`install`/`postinstall` no `package.json`) e `loader-network`
  (`conftest.py`/`setup.py` importando cliente de rede). Arquivos via
  `git ls-files --cached --others --exclude-standard`; fora de git, `find`
  podando `node_modules`, `.venv`, `vendor`, `dist`, `build`, `target`.
  Subcomandos `scan --root DIR` (lista tudo, TSV) e `check --command CMD
  --root DIR` (usado pelo hook).
- **Hook `pretooluse-bash-guard.sh` chama a varredura.** Comando aprovado pelo
  `bash-guard.sh` que executa código do projeto (`pytest`, `tox`, `nox`,
  `make`, `jest`/`vitest`/`mocha`, `npm`/`npx`/`pnpm`/`yarn`/`bun`/`node`,
  `go`, `cargo`, `pip`, `uv`, `poetry`, `pdm`, `hatch`, `python`, inclusive
  atrás de `sh -c`, subshell ou `docker [compose] exec|run`) é negado com
  `REGRA_VIOLADA` e categoria `repo-trust-<sinal>` diante de sinal high. Só
  durante execução 00c ativa: fora dela o hook continua sem interferir.
  Script ausente = `MECANISMO_FALHOU`.
- **Liberação auditada em `.claude/repo-trust-allow`.** Uma linha
  `<sinal|*> <glob>` por achado revisado. O arquivo é ignorado (com aviso)
  quando está versionado no git, para que um commit adulterado não traga o
  próprio bypass. A liberação fica no `enforcement-log.jsonl` como `allowed`
  com categoria `repo-trust-allowlisted` e o sinal+caminho no `reason`.

### Changed

- **`npm ci` bloqueado no host pelo `bash-guard.sh`.** Entrou na regra
  `package-manager` ao lado de `install`/`add`/`update`/`upgrade`: roda os
  mesmos lifecycle scripts. Continua liberado dentro de
  `docker [compose] exec|run` no mesmo segmento.
- **Actions dos workflows fixadas por SHA de commit**, com a versão em
  comentário: `actions/checkout` v5.1.0, `actions/setup-python` v5.6.0,
  `actions/upload-pages-artifact` v3.0.1 e `actions/deploy-pages` v4.0.5.
  SHAs resolvidos via API do GitHub a partir das tags flutuantes usadas até
  aqui (`v5`, `v5`, `v3`, `v4`).

### Tests

- `tests/test_repo-trust-scan.sh` (26 cenários: fixture maliciosa e limpa
  por sinal, gatilho, enumeração, allowlist versionado ignorado). Cenários
  novos em `tests/test_pretooluse-bash-guard.sh` (bloqueio com categoria,
  comando sem gatilho, allowlist registrado no log, zero interferência fora
  de execução, script ausente) e `tests/test_bash-guard.sh` (`npm ci`).

## [10.21.1] - 2026-12-02

O cstk não enxergava o próprio plugin quando ele vem sincronizado pela conta
claude.ai (marketplace de conta). Nesse caso o `cstk doctor` omitia a seção
Distribution Paths, o `cstk hooks install` não aplicava o "plugin vence" e o
`tick-mode` não sabia que o plugin já conta as tool calls. Achado ao avaliar
as notas do Claude Code 2.1.333 (issue #255).

### Fixed

- **Detecção do plugin `cstk@synced`.** O plugin sincronizado não aparece em
  `installed_plugins.json` nem em `.enabledPlugins`: o Claude Code o lista
  como `cstk@synced` em `claude plugin list --json`. `cli/lib/plugin-detect.sh`
  passa a consultar essa saída (`enabled` + `installPath`) quando o registro
  do marketplace não resolve, e só quando `~/.claude/plugins/synced/` existe.
  CLI ausente, falha ou JSON inválido continuam valendo "plugin não
  habilitado", sem suprimir a camada clássica de guardas. `plugin_enabled`,
  `plugin_install_path` e `plugin_settings_enabled` herdam o fallback, e com
  eles `cstk doctor`, `cstk hooks install`, `cstk setup`, `cstk update` e
  `cstk self-update`. Binário injetável por `CSTK_CLAUDE_BIN`.
- **`guard-hooks-status.sh tick-mode` com plugin sincronizado.** Mesmo
  fallback no runtime. Sem ele, depois de remover o registro clássico de
  hooks o `tick-mode` voltaria a responder `manual` e o orquestrador
  contaria as tool calls junto com o hook do plugin.
- **`cstk doctor` → Distribution Paths.** O cabeçalho indica a origem
  (`plugin cstk@synced, sincronizado pela conta claude.ai`). Duas notas
  informativas, sem mudar status nem exit code: catálogo clássico e plugin
  ativos ao mesmo tempo (cada skill aparece como `<nome>` e `cstk:<nome>`), e
  pasta sincronizada antiga com o mesmo nome de plugin
  (`plugin_synced_stale_dirs`), que o Claude Code anterior à 2.1.333 podia
  carregar no lugar da ativa. Em `[diverged]`, a remediação do plugin
  sincronizado deixa de sugerir `/plugin update cstk@cstk`.

### Changed

- **`.gitattributes`: `* text=auto eol=lf`.** Um clone no Windows com
  `core.autocrlf=true` (inclusive o clone do marketplace do plugin)
  converteria os `.sh` para CRLF. Nenhum arquivo do índice tinha CRLF, então
  nada foi renormalizado.

### Testes

- `tests/cstk/test_plugin-detect.sh` (+7: habilitado, desabilitado, sem pasta
  synced não chama a CLI, CLI falhando, JSON inválido, precedência do
  marketplace, pasta antiga do mesmo nome), `tests/cstk/test_doctor.sh` (+2)
  e `tests/test_guard-hooks-status.sh` (+2), todos com stub da CLI.

## [10.21.0] - 2026-11-29

Três itens das notas do Claude Code 2.1.331–2.1.332. Uma sessão nova agora
avisa quando a onda agendada de uma execução 00c não disparou (a 10.20.0 só
detectava isso no resume). O shell inline das skills ganha um guard opcional
com as mesmas regras do `bash-guard`. Os spans de trace com `gen_ai.usage.*`
foram avaliados e não adotados, com a evidência registrada.

### Added

- **Hook `SessionStart` `sessionstart-wakeup-check.sh`.** Roda só em sessão
  nova (`source=startup`; `resume`, `clear`, `compact` e `fork` ficam em
  silêncio). Chama `state-ondas.sh wakeup-check` para `agente-00c-state` e
  para até 20 dirs de `feature-00c-state`, e avisa cada onda perdida com o
  horário previsto, o atraso e o comando de retomada
  (`/agente-00c-resume` ou `/feature-00c-resume <short>`). O aviso chega ao
  operador (`systemMessage`) e ao modelo (`additionalContext`), com a
  instrução de não retomar nada por conta própria. Nunca grava no state;
  qualquer falha é silenciosa, sempre exit 0 (~90 ms medidos). Acha o
  projeto pelo cwd, pelos ancestrais até o `.git` e por
  `CLAUDE_PROJECT_DIR`. A cópia provisionada em `.claude/hooks/` nunca
  executa um `state-ondas.sh` do próprio repositório: resolve o runtime pelo
  plugin ou pelo `$HOME` (issue #253).
- **`cstk hooks install --with-skill-shell-guard`.** Registra
  `pretooluse-bash-guard.sh` também no evento `PreSkillShellCommand`
  (snippet separado `settings.skill-shell-guard.snippet.json`, matcher
  `Bash|PowerShell`, `onFailure: "block"`). Opt-in, default desligado, fora
  do plugin. Com Claude Code < 2.1.332 detectado, não registra e avisa (as
  versões antigas abrem um diálogo na inicialização ao ver o evento);
  versão indetectável registra com aviso. Com o plugin ativo, a flag não se
  aplica e o comando avisa (issue #251).

### Changed

- **`pretooluse-bash-guard.sh` atende `PreSkillShellCommand`.** Mesmo script,
  mesmas regras, só age em execução 00c ativa. A recusa sai com
  `hookEventName: "PreSkillShellCommand"` e o log grava
  `source: "preskillshell-bash-guard"` mais `skill_command` (nome da skill,
  scrubbed, até 200 caracteres). O `PreToolUse` mantém o rótulo histórico.
- **`SessionStart` registrado no plugin e no snippet clássico.**
  `plugins/cstk/hooks/hooks.json` e `settings.snippet.json` ganham o evento
  com matcher `startup`, timeout 5. O `cstk hooks install` acrescenta o
  grupo sem apagar um `SessionStart` que o projeto já tenha (dedup por
  `command`).
- **`cstk hooks status`** lista o hook de `SessionStart` (marcado como aviso,
  não conta como guarda ausente) e uma linha `PreSkillShellCommand
  registro=<settings.json|settings.local.json|both|none>`.
- **Docs.** `docs/agente-00c(.pt-BR).md` descrevem o opt-in do shell inline
  e o aviso automático de onda perdida; os READMEs citam o hook novo e a
  flag. `docs/cstk-usage(.pt-BR).md` ganham a seção "Why per-request trace
  spans are not a source (issue #252)": na 2.1.332 o span
  `claude_code.llm_request` traz `gen_ai.usage.*` (a doc oficial diz que
  não), mas adotar exigiria um receptor vivo a sessão inteira, descartar os
  dados de identidade de todo span e normalizar o total de entrada, que
  inclui cache nos traces e não nas métricas.

### Fixed

- **`.bak` do `settings.json` perdia o original do operador.** Com dois
  merges encadeados no mesmo `cstk hooks install` (guardas + loose-usage, e
  agora `SessionStart`), o segundo sobrescrevia o `.bak` com o estado
  intermediário. `merge_settings_append_hook` ganhou o parâmetro
  `NO_BACKUP`, e só o primeiro merge grava backup.

### Tests

- `tests/test_sessionstart-wakeup-check.sh` (interno, 8 cenários): onda
  perdida em agente e feature a partir de subdiretório, silêncio fora de
  `startup`, sem state, onda no prazo/aberta/`aguardando_humano`,
  short-name inválido, cópia provisionada que não executa script plantado
  no repo, runtime via `$HOME` e backend SQLite.
- `tests/test_pretooluse-bash-guard.sh` +4 cenários (recusa e permissão via
  `PreSkillShellCommand`, sem interferência fora de execução ativa, rótulo
  do `PreToolUse` preservado).
- `tests/cstk/test_hooks.sh` +8 cenários (registro e append do
  `SessionStart`, `.bak` com o original, gate de versão do skill-shell guard
  em versão suportada/antiga/indetectável, status).
- `tests/cstk/test_plugin-hooks-manifest.sh`: invariante HK-6
  (`PreSkillShellCommand` ausente do plugin).
- Suite completa local: 4838 PASS, 0 FAIL (1944s).

## [10.20.0] - 2026-11-26

Resposta a duas mudanças do Claude Code. Desde a 2.1.329 o agendamento da
próxima onda vive na sessão que o criou: abrir uma sessão nova não o
re-executa e nada avisava que a execução tinha parado. A 2.1.330 deixou de
repassar o `model` de uma skill a subagentes, e a validação mostrou que isso
não atinge o roteamento de modelos do cstk.

### Added

- **`state-ondas.sh record-schedule --state-dir DIR --delay-seconds N
  [--now ISO]`.** Grava em `.waves[-1].next_wave_scheduled_for` o instante
  agora + N (ISO UTC). A conta é feita pelo helper, nunca pelo modelo.
  Funciona com `state.json` e `state.db` (via `state-rw.sh set`). Antes só o
  orquestrador gravava esse campo, e só quando lembrava: 377 de 2.943 ondas
  em states reais (~13%) o tinham preenchido (issue #248).
- **`state-ondas.sh wakeup-check --state-dir DIR [--now ISO]
  [--grace-seconds N]`.** Diagnóstico read-only, sempre exit 0. Responde
  `missed (scheduled-for=<ISO> overdue-seconds=<N>)` e emite
  `DIAG|warning|wave-wakeup-missed` quando a execução está `em_andamento`, a
  última onda está fechada e o horário gravado passou da folga (default
  600s). Onda sem horário gravado sai `unknown (no-schedule-recorded)`, nunca
  "perdida". Nunca retoma nada sozinho (issue #248).

### Changed

- **Os 4 commands pai gravam o horário agendado.** `/agente-00c`,
  `/agente-00c-resume`, `/feature-00c` e `/feature-00c-resume` chamam
  `record-schedule` com o mesmo `delaySeconds` logo após um `ScheduleWakeup`
  bem-sucedido (best-effort, `|| :`). Também avisam o operador que o
  agendamento vive na sessão: fechar o terminal ou sair com "Exit and stop
  tasks" o cancela; para retomar, `claude --resume` ou o `/…-resume` manual.
- **Os 2 resumes diagnosticam wakeup perdido.** `/agente-00c-resume` e
  `/feature-00c-resume` rodam `wakeup-check` antes de retomar e, em `missed`,
  incluem no resultado o horário que não disparou e o atraso. O diagnóstico
  nunca condiciona a retomada.
- **Docs.** `docs/agente-00c.md` e `docs/agente-00c.pt-BR.md` ganham a
  limitação do agendamento por sessão em "Known limitations" e, em
  model-routing, o resultado da validação do #249. Na 2.1.332, lendo o modelo
  gravado pela API no transcript de cada subagente:
  - `model=haiku` rodou em haiku e `model=sonnet` em sonnet;
  - o frontmatter `model: sonnet` sozinho rodou em sonnet, e `model=haiku`
    explícito venceu esse frontmatter;
  - o filho sem `model=` de um subagente que rodou uma skill herdou o modelo
    do pai, não o da sessão.

### Tests

- 11 cenários novos em `tests/test_state-ondas.sh` (JSON + SQLite), cobrindo
  `record-schedule` e `wakeup-check`: sem onda, onda aberta, sem horário,
  no prazo, vencido, folga configurável, status terminal/`aguardando_humano`,
  state ausente e entradas inválidas.
- `tests/test_command-wakeup-schedule.sh` (interno, 7 cenários): smoke
  textual. Nos 4 commands, `record-schedule` vem depois de `ScheduleWakeup(`
  e é best-effort; nos 2 resumes, `wakeup-check` vem antes do
  `reconcile-wave`; os 4 orientam `claude --resume`.

## [10.19.0] - 2026-11-15

Skill nova, `cstk-init`: a porta de entrada para adotar o cstk num projeto
que já existe, sem refazer a descoberta do zero. Junto vai uma correção de
atomicidade no backend SQLite do state: com o `sqlite3` 3.54 do macOS, uma
transação com um statement falho no meio gravava a metade que não falhou.

### Added

- **Skill `cstk-init`.** `/cstk-init [<caminho-do-projeto>]
  [--non-interactive]` inventaria o que o projeto já tem, cria ou revisa
  `docs/briefing.md` e `docs/constitution.md` no formato vigente
  perguntando só o que o projeto não responde (rodadas de até 5 perguntas)
  e, se o operador aceitar, registra as features existentes como specs
  reconstituídas (marcador `<!-- cstk-init:reconstructed -->`), em lotes de
  até 5 candidatas, com `checklist` e `data-model` como únicos
  complementares. Todo fato concreto cita `(fonte: caminho[:linha])` ou
  `(informado pelo operador)`; sem origem o valor não é escrito e o campo
  vira `[PENDENTE: <pergunta>]`. É create-only (nada preexistente é
  sobrescrito, movido ou apagado sem confirmação daquele caminho), não
  consulta rede e trata o conteúdo do projeto-alvo como dado não confiável.
  Projeto feito com versão antiga do cstk entra pelo mesmo comando, em modo
  de revisão. Spec em `docs/specs/cstk-init/`.
- **Modo não-interativo do `cstk-init`.** Com `--non-interactive` (implícito
  quando `AGENTE_00C_STATE_DIR` está definido) a skill não pergunta nem
  altera arquivo existente: só cria documento ausente, com fatos descritivos
  com origem e pendências, e o resumo declara que o briefing foi gravado sem
  revisão do operador. `docs/constitution.md` não é criada com princípios e
  o registro de features não é oferecido.
- **Seis helpers POSIX em `plugins/cstk/skills/cstk-init/scripts/`.**
  `init-probe.sh` (`preflight` / `artifacts` / `version`),
  `init-inventory.sh` (inventário TSV `<kind><TAB><path>`),
  `init-candidates.sh` (sinais de evidência para features candidatas e
  validação de nome), `init-conformance.sh` (relatório de conformidade,
  regras `CR-NNN`), `init-guard.sh` (`check` / `scan` / `migrate`: guarda de
  escrita, varredura de segredos, move do briefing legado) e
  `init-provenance.sh` (`lint` dos marcadores de origem e pendência).
  Cobertura: 146 cenários em 8 arquivos (`tests/test_init-*.sh`,
  `tests/test_cstk-init-skill.sh`, `tests/test_cstk-init-fixtures.sh`).
- **`cstk-init` no perfil `sdd`.** O perfil default passa de 17 para 18
  skills e o `all` de 30 para 31 (`scripts/profiles.txt.in`). Quem já tem o
  perfil instalado precisa de `cstk install cstk-init --yes`: o
  `cstk update` não instala skill nova de perfil já instalado.
- **Evals da skill.** `plugins/cstk/skills/cstk-init/evals/triggers.jsonl`
  traz 6 consultas que devem disparar a `cstk-init` (casos gerados em
  `plugins/cstk/evals/cstk-init/`) e 5 de desambiguação, que devem
  disparar as vizinhas `briefing`, `constitution`, `specify`,
  `reconcile-docs` e `review-features`.

### Fixed

- **Transação do `state.db` deixa de commitar pela metade sob `sqlite3`
  3.54.** Os writers do runtime montam `BEGIN IMMEDIATE; A; B; COMMIT;`
  numa única linha e contavam com o CLI parar no primeiro erro. Com o
  `/usr/bin/sqlite3` 3.54.0 do macOS, um statement que falha no meio da
  linha não interrompe os seguintes, e `-bail` só vale entre linhas de
  entrada. Caso real: `bloqueios.sh register` com decisão inexistente
  falhava no `INSERT` (FK) e mesmo assim gravava
  `execution.status=aguardando_humano`. O `_state_db_exec`
  (`agente-00c-runtime/scripts/_state-db.sh`), por onde passam todos os
  writers transacionais, agora quebra o SQL em um statement por linha
  (`_state_db_split_statements`, que respeita literais `'...'`, inclusive
  multilinha) e chama `sqlite3 -bail`. Limite conhecido: o split só
  reconhece literal em aspas simples, então SQL com `;` ou aspa simples
  dentro de identificador `"..."` ou de comentário não pode passar por ali
  (nenhum caller gera isso hoje). Cobertura: 5 cenários novos em
  `tests/test__state-db.sh`.
- **`tests/test_statusline-plan-usage.sh` não depende mais da exibição
  default de `REAL` do CLI.** O mesmo `sqlite3` 3.54 imprime
  `7.0000000000000009` onde antes imprimia `7.0`; a asserção passa a usar
  `printf('%.1f', used_percentage)`. A checagem de precisão numérica não
  mudou.

### Changed

- **Documentação dos perfis e da pipeline.** `README.md`,
  `README.pt-BR.md`, `docs/sdd-pipeline.md`, `docs/sdd-pipeline.pt-BR.md`,
  `docs-site/manual/profiles.md` e o texto de ajuda do `cstk install`
  (`cli/lib/install.sh`) citam a `cstk-init` e as novas contagens.
- **Casos de trigger-eval regenerados.** A entrada dos gatilhos da
  `cstk-init` renumerou os casos gerados por
  `tests/trigger-eval/gen-eval-cases.sh` em `briefing`, `constitution`,
  `presentation`, `reconcile-docs`, `review-features` e `specify`.

### Limitações conhecidas

- A `cstk-init` ainda não foi exercitada numa sessão independente contra um
  projeto real, e os evals não foram re-rodados depois dos dois ajustes do
  `converge` (reperguntar pendências e barrar lint inválido também em specs
  reconstituídas).
- Ambiguidade em aberto na spec: FR-033 pede confirmar o idioma do
  documento antes da primeira escrita, mas o modo não-interativo grava o
  briefing sem ter a quem perguntar.
- `cstk plan-usage` e `cstk usage` leem `REAL` pela exibição default do CLI
  e podem mostrar dígitos de ruído de float sob `sqlite3` >= 3.54. Não
  corrigido nesta versão.

## [10.18.0] - 2026-11-04

Duas issues do ciclo de reabertura de feature em worktree. O
`cstk session start` passa a restaurar o state 00c que o `session end`
preservou, então o `/feature-00c --reopen` volta a achar a execução
anterior; e a leva paralela ganha um modo que compõe o comando de
reabertura em vez de exigir montá-lo à mão. De carona, a barra de
etapas do painel volta a caber numa linha.

### Added

- **`parallel-launch.sh emit --reopen` (#245).** Com `--reopen`, cada
  `--feature <short>` vira `/feature-00c --reopen <short> "<incremento>"`
  no `tmux split-window`, com as mesmas garantias do `emit` normal
  (`--tmux-target`, `--coordinator-name`, guarda de duplicidade,
  sanitização, enforcement-log). `--description` é obrigatório nesse modo
  (sem fallback para o roadmap nem para o short-name) e limitado a 500
  caracteres, o mesmo teto do passo 6.a do `/feature-00c --reopen`; fora
  disso, exit 2 sem nada em stdout e sem corte automático, para nunca
  lançar parte das filhas. Sem state preservado da feature
  (`state.json`/`state.db` na raiz ou em `rounds/r*/`), avisa em stderr.
  Cobertura: 9 cenários `emit_reopen_*` em `tests/test_parallel-launch.sh`.
- **`cstk session start --no-restore-state` (#244).** Pula a restauração
  descrita abaixo; com state preservado presente, avisa.

### Fixed

- **`cstk session start` restaura o state 00c preservado (#244).** Se o
  checkout principal tem `.claude/feature-00c-state/<name>/` (deixado por
  um `session end` anterior), o `start` copia esse diretório para a
  worktree nova (`state:  restaurado de ...`), só o da feature homônima da
  sessão. Antes, o `start` excluía o state e o `/feature-00c --reopen
  <name>` na worktree recusava com "nao possui execucao anterior".
- **Segundo `session end` não deixa mais o state canônico velho (#244).**
  No ciclo `end → start → reopen → end`, o segundo `end` mandava o state
  novo para `.claude/session-state-backup/<name>/` e o checkout principal
  ficava com o antigo, que o próximo `start` restauraria. O `start` agora
  grava um marcador (`<worktree>/.claude/.cstk-session-restored`) com o
  fingerprint do que restaurou; no `end`, se o state canônico ainda bate
  com esse fingerprint, é substituído pelo novo (troca fail-closed com
  rollback). Se mudou, segue para o backup como antes. Cobertura: 6
  cenários novos em `tests/cstk/test_session.sh`.
- **Recusa do `/feature-00c --reopen` aponta o state preservado (#244).**
  Quando o passo 6.a recusa (exit 4) dentro de uma worktree e o checkout
  principal tem o state da feature, a mensagem indica recriar a sessão ou
  o `cp -Rp` manual.
- **Barra de etapas do painel cabe numa linha só.** Na página da
  execução (e na da feature), a barra rotulada de etapas tinha 9 colunas
  fixas (`repeat(9, 1fr)` em `.pipeline-labeled`,
  `panel/apps/web/src/styles/prototype.css`), mas são 10 etapas desde o
  `converge`, então o `review-task` caía sozinho na linha de baixo. O grid
  agora cria uma coluna por etapa (`grid-auto-flow: column;
  grid-auto-columns: minmax(0, 1fr)`), segue o tamanho de `SDD_STAGES` e
  deixa o rótulo encolher com reticências.

### Changed

- **`tests/test_state-parity-sweep.sh`.** `parallel-launch.sh` entra na
  allowlist do grep estático, com justificativa: a checagem do `--reopen`
  só testa existência de `state.json`/`state.db`, simétrica entre os
  backends, sem ler conteúdo.

## [10.17.0] - 2026-11-02

Três issues dos orquestradores 00c. O avanço de `execute-task`/`converge`
passa a depender do exit code real do comando de testes do projeto-alvo, e
não do relato do subagente; as filhas da leva paralela abrem na janela da
coordenadora; e a resposta a bloqueio humano deixa de aceitar valor vazio
vindo de parse errado.

### Added

- **Gate determinístico de testes (#242).** Helper novo
  `agente-00c-runtime/scripts/gate-verify.sh` (`set-command`,
  `get-command`, `run`, `check`). O operador declara o comando de gate no
  início da execução (`--gate-command` em `/agente-00c` e `/feature-00c`,
  ou pergunta interativa; o resume não pergunta de novo; a reabertura
  herda do round anterior), persistido em `.gate_command`. `run` executa o
  comando na raiz do projeto-alvo e grava, por onda, o exit code e a linha
  de sumário do runner em `<state-dir>/gate-verify.tsv` (saída completa em
  `gate-verify/<onda>.log`, sumário passado pelo `secrets-filter.sh
  scrub`). O comando passa pela blocklist do `bash-guard.sh` ao ser
  declarado e de novo antes de cada run, porque roda fora do hook
  PreToolUse.
- **`state-ondas.sh end --advance` consulta o gate (#242).** Saindo de
  `execute-task` ou `converge`, o avanço é recusado com exit 3 (novo) sem
  um run verde registrado na onda; nada é gravado. O `reconcile-wave`
  herda a recusa. Sem comando declarado, avança como antes, com aviso
  `gate=nao-declarado`. Os 4 commands pai rodam o gate antes do
  `reconcile-wave` quando a onda ficou aberta nessas fases e, com gate
  vermelho, fecham a onda sem avançar (`threshold_proxy_atingido` +
  instrução de correção); os 2 orquestradores rodam o gate antes do
  `end --advance`. Um run por onda, sem re-run para teste flaky.
- **`parallel-launch.sh emit --tmux-target <pane>` e `resolve-tmux-pane`
  (#238).** `emit` compõe `tmux split-window -t <pane>`, validado contra
  `^%[0-9]+$`; sem a flag, mantém o comportamento anterior e avisa em
  stderr que o split cai na janela ativa do cliente tmux. `resolve-tmux-pane`
  devolve o pane da coordenadora: `$TMUX_PANE` se estiver vivo, senão o
  pane cujo `#{pane_pid}` é ancestral do processo (`TMUX_PANE` chegava
  vazio na tool Bash). Exit 4 quando não resolve, sem chutar. O §6.ter do
  `/agente-00c` resolve o pane antes do `emit` e recomenda
  `select-layout -t <pane> tiled` após o último split.
- **`bloqueios.sh list --json` (#241).** Array com os mesmos 5 campos do
  TSV (`id`, `decision_id`, `status`, `triggered_at`, `question`) nos dois
  backends; lista vazia é `[]`.

### Changed

- **`bloqueios.sh respond` recusa resposta vazia (#241).** Resposta vazia
  ou só com espaços sai com exit 2 sem tocar o state; resposta vazia
  intencional exige `--allow-empty`. Antes, uma variável vazia vinda de um
  parse errado do `list` marcava o bloqueio como respondido sem resposta.
  Os commands de resume passam a orientar `list --json`.

### Testes

- `tests/test_gate-verify.sh` (17 cenários, JSON + SQLite),
  `tests/test_command-gate-verify.sh` (smoke textual, interno), cenários
  `*_gate_*` em `tests/test_state-ondas.sh`, `--tmux-target`/
  `resolve-tmux-pane` em `tests/test_parallel-launch.sh` (stub de `tmux`
  no PATH), `--allow-empty`/`list --json` em `tests/test_bloqueios.sh`.
  `tests/test_orchestrator-slim-parity.sh` aceita `gate-verify.sh run` como
  adição pós-baseline.

## [10.16.0] - 2026-11-02

A skill `/presentation` passa a entregar, junto do deck completo, uma
versão resumida de até 4 slides para a diretoria, com o problema, o valor
entregue e o horizonte do projeto, validada pelas mesmas regras de
veracidade do deck completo.

### Added

- **`/presentation`: versão resumida para a diretoria (visão C-Level).**
  Toda vez que a versão completa é criada ou reescrita, a skill também
  escreve `summary.md` e renderiza `summary.html`: no máximo 4 slides com
  a essência do projeto, no arco problema, valor entregue e horizonte
  (esqueleto em `templates/summary.md`, guia em `narrative-guide.md`,
  ETAPA 4b no `SKILL.md`). No modo incremental o resumo só é tocado
  quando o diff tem mudança; `--render-only` renderiza as duas peças.
- **`validate-presentation.sh --summary`** (G-14): até 4 slides, `cover`
  primeiro e `closing` por último, sem `spec`, `chapter`, `timeline`,
  `sources`, `@timeline` ou `@sources`, sem exigência de cobertura por
  spec; `RESULT|slides=N|variant=summary|...`. Mesmas regras de
  veracidade (`@metric` só por chave) e de linguagem de produto.
- **Tipo de slide `highlights`** (G-15): valor entregue agrupado por
  benefício, de 1 a 3 cartões, `@source` obrigatório; eyebrow
  "Valor entregue"/"Delivered value" no render e faixa de destaque no
  `theme.css`. Disponível também no deck completo.
- Fixture `tests/fixtures/presentation/summary.md` e cenários novos em
  `tests/test_validate-presentation.sh` e `tests/test_render-presentation.sh`.

Spec: `docs/specs/presentation/` (FR-023, FR-024, Fase 7).

## [10.15.0] - 2026-10-28

Tres issues dos orquestradores 00c. O caminho MCP deixa de cair para Bash em
silencio no auto mode: os commands passam um seletor nao-secreto no lugar do
token de capacidade (#234). A descricao da filha do `/roadmap-wave` deixa de
ser cortada no meio da palavra em 300 caracteres (#235). O
`--coordinator-name` do `emit` chega de fato a filha (#236).

### Added

- **Seletor de execucao no `session_id` das tools MCP (#234).** Alem do token
  hex, toda tool do `cstk-state` aceita `agente-00c` ou
  `feature-00c:<short-name>`. O servidor resolve o seletor contra um unico
  descritor fixo, via `mcp-session.sh resolve --project-path P --selector S`
  (sem cache, sem precedencia), e revalida tudo fail-closed: token cunhado,
  `stopped_at` nulo, status real ativo e `execution_kind`/`short_name` iguais
  ao seletor. Short-name com `/`, prefixo `.`/`-` ou caractere fora de
  `[A-Za-z0-9._-]` e recusado (exit 3). `--selector` e mutuamente exclusivo
  com `--token`/`--token-file` e exige `--project-path` (exit 2).
  `isExecutionSelector` em `session/resolve.ts`; o token hex continua aceito.

### Fixed

- **Auto mode negava o caminho MCP como "Credential Materialization" (#234).**
  Os 4 commands pai liam `.session_id` de `mcp-server.json` e o injetavam no
  spawn, o que exigia passar o token pelo contexto do modelo. Agora eles so
  testam se o descritor existe e injetam o seletor (`_mcp_selector`,
  `_optin_selector`). Os dois orquestradores instruem "nunca leia
  `mcp-server.json`" e citam os dois prefixos de tool
  (`mcp__cstk-state__*` e `mcp__plugin_cstk_cstk-state__*`), e a ancora de
  ToolSearch do opt-in seleciona os dois. Trade-off declarado: perde-se a
  autorizacao por posse do token, que nunca barrou o proprio modelo (o
  caminho Bash muta o mesmo state-dir). `scenario_token_nunca_lido_nem_ecoado`
  (`tests/test_command-spawn-mcp-lifecycle.sh`) falha se a leitura voltar.
  Testes: 7 cenarios `scenario_selector_*` em `tests/test_mcp-session.sh`,
  4 testes novos em `state-server/test/resolve.test.ts`.
- **Descricao da filha cortada em 300 caracteres (#235).**
  `parallel-launch.sh emit` cortava com `cut -c1-300`, no meio da palavra e
  sem aviso. O teto passa a 1200 bytes (`_PL_DESC_MAX`); acima disso o corte
  recua ate a ultima palavra (`LC_ALL=C`, seguro para UTF-8) e anexa
  `[...] (<fonte completa>)`: o caminho do roadmap e a entrada, ou o tamanho
  original quando a descricao veio de `--description`. Tambem avisa em
  stderr. 4 cenarios novos em `tests/test_parallel-launch.sh` substituem o
  de 300 chars.
- **`--coordinator-name` validado e descartado (#236).** O `emit` agora
  propaga o nome como `CSTK_COORDINATOR_NAME` no prefixo `env` do comando da
  filha (`_pl_env_prefix`, junto das variaveis de telemetria). Sem a flag, ele
  avisa em stderr que as filhas notificarao `cstk-coord/<repo>` e qual
  `/rename` fazer. Em `feature-00c.md` §5.quater e no resume, a filha
  notifica `$CSTK_COORDINATOR_NAME` quando ele casa
  `^cstk-coord/[A-Za-z0-9._-]{1,64}$`, senao usa a convencao. Se a entrega
  falha, o resumo cita o alvo e o `/rename` necessario.

### Changed

- **Versoes em lockstep.** Manifestos de plugin (MP-5) e workspace do painel
  (WL-5) sobem para 10.15.0.

## [10.14.3] - 2026-10-26

Duas correcoes na guarda de comandos dos orquestradores (PRs #231 e #232).
O `bash-guard.sh` passa a enxergar comando escondido dentro de shell aninhado
e substituicao de comando (#230). Projetos com hooks ja provisionados passam a
receber o matcher `Bash|PowerShell` introduzido na 10.14.2, que antes nao
chegava a eles (#228).

### Fixed

- **Comando aninhado passava pelo guard (#230).** As regras de
  `bash-guard.sh` ancoram em `(^|[[:space:];|&])` e deixavam passar
  `sh -c 'git push'`, `bash -c "..."`, `eval '...'`, `printf '...' | sh`,
  `$(git push)`, `<(...)`, `(git push)` e `curl` para host fora da whitelist
  dentro de `sh -c`. Blocklist e whitelist rodam uma segunda vez sobre a forma
  exposta do comando (`_bg_expose_nested`): `$(`, `<(`, `>(` e `(` de subshell
  viram separador de segmento; com shell aninhado
  (`sh|bash|zsh|dash|ksh[.exe] ... -c`, `eval`, pipe para shell) a invocacao
  vira separador e as aspas viram espaco. Crase, script em arquivo, ssh e
  indirecao por variavel seguem fora (documentado no cabecalho). 7 cenarios
  novos em `tests/test_bash-guard.sh`.
- **Matcher do guard nao migrava em projetos ja provisionados (#228).**
  `merge_settings` mantem o array `PreToolUse` que ja existe no alvo, entao
  `cstk hooks install`/`update` deixavam o `pretooluse-bash-guard.sh` com
  matcher `"Bash"`, e chamadas `PowerShell` do orquestrador nao passavam pela
  guarda no Windows. `apply_guard_hooks` passa a chamar
  `_widen_guard_matcher_in`, que move o guard para um grupo `"Bash|PowerShell"`
  (preserva `timeout` e hooks de terceiros, idempotente, so no arquivo de
  registro alvo). 2 cenarios novos em `tests/cstk/test_hooks.sh`. Projetos
  provisionados antes: rodar `cstk hooks install` apos atualizar.

### Changed

- **Versoes em lockstep.** Manifestos de plugin (MP-5) e workspace do painel
  (WL-5) sobem para 10.14.3.

## [10.14.2] - 2026-10-26

Tres correcoes de issues (PR #229). Execucao Codex com dono de onda morto
deixa de travar as tools de recuperacao (#224). Orquestradores no Windows
passam a rodar os helpers `.sh` do MCP e a ter um caminho de shell via
PowerShell sob a guarda (#228). O runtime 00c deixa de assumir
`~/.claude/skills` fixo em instalacoes `--scope project` ou via plugin (#213).

### Fixed

- **Codex: dono de onda morto (#224).** `cx_binding` (`cli/lib/codex-common.sh`)
  retorna 3 quando o PID dono do binding morreu (`kill -0` falha e `cx_dead`
  confirma). Nesse caso o hook `adapters/codex/hooks/pretooluse.sh` libera so
  `cstk_select_execution`, `cstk_status`, `cstk_recover` e `cstk_abort`; o deny
  das demais tools informa o PID morto e o comando
  `controller.sh recover ... --abandoned-owner-pid <PID>`. Cenario novo
  `scenario_sigkill_hook_keeps_recovery_tools_reachable` em
  `tests/codex/test_interruptions.sh`.
- **MCP no Windows: `spawn EFTYPE` (#228).** `runtime/exec.ts` do state-server
  executa helper `.sh` via `sh` em win32 (`resolveWindowsShell`: `CSTK_SH` >
  `sh.exe` no PATH > Git for Windows em `LOCALAPPDATA`/`ProgramFiles`), com
  argv e `shell:false` preservados (SEC-H1). Erro de spawn lancado de forma
  sincrona passa a virar `HelperExecutionError`, entao a causa aparece no
  `SESSION_MISMATCH` em vez de sumir.
- **Orquestradores no Windows sem a tool `Bash` (#228).** `PowerShell` entra nas
  tools de `agente-00c-orchestrator` e `agente-00c-feature-orchestrator`, e o
  matcher do hook de guarda passa a `Bash|PowerShell` (`plugins/cstk/hooks/hooks.json`
  e `settings.snippet.json`). Durante execucao ativa, `pretooluse-bash-guard.sh`
  so aceita PowerShell na forma `& <sh|bash>[.exe] ...` sem metacaracteres fora
  de aspas (deny `REGRA_VIOLADA`, categoria `powershell-form`); o conteudo passa
  pelo `bash-guard.sh check` com as aspas neutralizadas. 5 cenarios novos em
  `tests/test_pretooluse-bash-guard.sh`.
- **Runtime resolvido por escopo (#213).** O pre-flight do orquestrador raiz
  procura `agente-00c-runtime` no projeto, depois em `${CLAUDE_PLUGIN_ROOT}`,
  depois em `~/.claude/skills` (antes abortava em instalacao so de projeto ou
  so de plugin). Orquestradores e os commands `/agente-00c`,
  `/agente-00c-resume`, `/agente-00c-abort` e `/roadmap-wave` documentam a mesma
  ordem.
- **CLI e escopo (#213).** `cstk install --scope project` avisa quando ja existe
  uma copia global de `agente-00c-runtime` que pode divergir; o help de
  `--scope` documenta a ordem de resolucao; `cstk 00c` explica que so enxerga a
  instalacao global (cria projeto novo).

### Changed

- **Versoes em lockstep.** Manifestos de plugin (MP-5) e workspace do painel
  (WL-5) sobem para 10.14.2.

## [10.14.1] - 2026-10-10

Reposicionamento das superficies publicas: o cstk deixa de se apresentar como
"Claude Code Toolkit / conjunto de ferramentas de produtividade" (descricao da
camada de skills, que escondia o orquestrador, o runtime de estado, as ondas,
a decisao com autoridade limitada e o custo medido) e passa a usar uma unica
frase em EN/pt-BR: "Engenharia de software autonoma com trilha de auditoria.
Entra spec, sai codigo verificado: estado persistente, decisoes com autoridade
limitada, execucao em ondas, custo medido. Roda sobre o Claude Code e o Codex
CLI." Sem mudanca funcional (PR #226).

### Changed

- **README.md / README.pt-BR.md.** H1 vira `cstk`; frase de posicionamento
  entra antes dos badges e da historia da formiga; paragrafo de abertura
  substituido pela lista do que vem no CLI (pipeline SDD em skills,
  orquestradores `/agente-00c` e `/feature-00c`, runtime de estado com
  retomada/aborto, memoria entre features, roteamento por onda, hooks de
  guarda, painel local). Rotulo **Experimental** da trilha avancada trocado
  por nota de maturidade (em uso de producao pelo mantenedor, interface pode
  mudar entre versoes major).
- **docs-site/index.md.** Titulo, H1 e intro alinhados a mesma frase (pt-BR).
- **Manifestos de plugin.** `.claude-plugin/marketplace.json` e
  `plugins/cstk/.claude-plugin/plugin.json` com descricoes alinhadas; keywords
  ganham `autonomous-agents`, `agent-orchestration` e `audit-trail`.
- **Versoes em lockstep.** Manifestos de plugin (MP-5) e workspace do painel
  (WL-5) sobem para 10.14.1.

## [10.14.0] - 2026-10-05

Primeira release do adaptador Codex: os seis workflows supervisionados 00c
(agente-00c/feature-00c, resume e abort) passam a rodar no Codex CLI sobre a
MESMA pipeline e o MESMO estado canonico do cstk, com instalacao nativa via
`cstk install --cli=codex`. Piloto supervisionado/experimental
(`autonomous_ready=false`); runtime, instalador e testes em POSIX sh/awk.

### Added

- Adaptador Codex com as seis entradas feature-00c/agente-00c, resume e abort,
  controlador MCP de ondas, decisões e respostas humanas auditáveis,
  transferência explícita entre runtimes e reconciliação de governança.
- `cstk install --cli=codex`, com pacote nativo, MCP, hooks e configuração do
  knowledge.db compartilhado; dry-run, reinstalação com proteção de alterações
  locais e distribuição do adaptador em releases. Instalação Claude permanece
  como default. Confiança dos hooks exige revisão do operador no Codex.

### Changed

- **`release.yml`: `timeout-minutes` do job de release de 15 para 45.** A suite
  cresceu de ~3160 para 4554 cenarios com `tests/codex/` e passou a estourar
  o teto antigo no CI (primeira run da tag v10.14.0 cancelada no step da
  suite aos 15 min); a tag foi recriada sobre este commit.

## [10.13.1] - 2026-10-01

### Fixed

- **`/presentation`: valor de métrica vazando do card** no slide "Em
  números". Valores longos (ex.: `2264/2268` tarefas) estouravam a
  largura do card e invadiam o vizinho. O card agora contém o conteúdo e
  o deck reduz a fonte só do valor que não cabe (piso de 40% do tamanho
  original), nos modos slides e relatório e na impressão; números curtos
  mantêm o tamanho. Rótulos alinhados na base do card.

## [10.13.0] - 2026-09-30

Nova skill complementar `reconcile-docs`: o sentido inverso da `converge`.
Quando o codigo recebeu acertos pontuais e a documentacao da feature ficou
para tras, a skill traz a documentacao de volta para o que o codigo faz hoje.

### Added

- **`reconcile-docs`** (perfil `complementary`; `/reconcile-docs <feature>`
  ou `--all`, com `--dry-run`). Compara `spec.md`, `plan.md`,
  `data-model.md`, `contracts/*.md` e `quickstart.md` de uma feature (ativa
  ou arquivada) com o codigo atual e reescreve so os trechos divergentes,
  com marcadores inline `[reconciled:<kind> <data> evidence=<ref>]` e
  evidencia sempre por `arquivo:linha` (nunca o conteudo da linha).
  Contradicao de MUST/MUST NOT da feature ou da constitution vira
  "possivel regressao" no relatorio, sem reescrever o requisito. Nunca
  altera codigo, nunca escreve em `docs/specs/current/`, `research.md`,
  `checklists/` nem `tasks.md`: toda escrita passa por `doc-guard.sh`
  (fail-closed). Seis scripts POSIX em `scripts/` (`locate-feature.sh`,
  `extract-anchors.sh`, `doc-guard.sh`, `markers.sh`,
  `reconciliation-log.sh`, `git-probe.sh` — o unico que usa `git`, opcional,
  com fallback `no-git` na leitura) e registro append-only
  `reconciliation.md` por feature, gravado so quando ha alteracao. Politica
  de gravacao: sem git a skill recusa gravar (so `--dry-run`, via
  `git-probe.sh can-write`) e `--all` mostra o resumo global e pede UMA
  confirmacao antes de gravar (sem operador presente cai em `--dry-run`).
  Contagens do README e dos perfis atualizadas (23 skills globais, 12 em
  `complementary`, 30 em `all`). Nenhuma `description` de skill existente
  foi alterada.

## [10.12.0] - 2026-09-30

O `clarify` autonomo volta a perguntar ao operador coisas que o operador ja
respondeu em outras execucoes. Agora o bloqueio humano respondido (recuperado
da knowledge.db) entra como 4a fonte de evidencia dos `clarify-answerer`, sem
nunca decidir sozinho.

### Added

- **`cstk recall --precedents "<pergunta>"`** (modo novo, somente leitura):
  devolve os bloqueios humanos respondidos mais semelhantes a uma pergunta de
  clarify, rotulados com projeto/feature/etapa/data e com o aviso UNTRUSTED.
  Prefiltro FTS5 OR (pool de 20) + similaridade Jaccard de tokens com limiar
  default `0.55`, calibrado na base real (research Decision 2: maior
  falso-positivo observado 0.524; pares-alvo 0.727 e 1.000). Flags:
  `--limit` (3), `--max-bytes` (2400), `--min-similarity`, `--db`. Duplicatas
  de ingestao colapsam por `(question, answer, answered_at)`. Toda degradacao
  (sem `sqlite3`, indice ausente, pergunta com menos de 3 tokens, nenhum
  candidato) e no-op: stdout vazio, exit 0.
- **4a fonte nos dois `clarify-answerer`** (`agente-00c` e `feature-00c`):
  o campo opcional `precedents` soma +1 a opcao concordante **somente com
  suporte positivo** de `briefing` ou da terceira fonte (`spec_corrente` /
  `stack_sugerida`) — "a constitution nao viola" nao basta (decisao do
  operador, dec-027). Divergencia: pontua so o mais recente; empate de data,
  nenhum. Dado factual e diretiva embutida nunca pontuam. Precedente nunca e
  persistido alem de `block_ref` + opcao (Regra S-2). `tools: Read, Bash`
  inalteradas.
- **Referencias de clarify** (`references/orchestrators/{feature,root}/clarify.md`):
  consulta por pergunta antes do spawn do answerer, evento `precedent_consulted`
  em `.events[]` (so contagem), campo `precedents` omitido quando todas as
  perguntas tem K=0 (prompt byte-identico) e secao "Precedentes" no bloqueio
  humano (recomendado ou todos os divergentes, origem, `[outro projeto]` e
  "recomendacao derivada de historico, nao verificada").
- Testes: cenarios `precedents_*` em `tests/cstk/test_recall.sh`,
  `tests/test_clarify-precedent-prose.sh` (prosa e paridade) e eval
  nao-gateante `tests/eval/eval_precedent-calibration.sh`.

### Notes

- **Duas metades da instalacao**: o modo `--precedents` e runtime do binario
  (`cstk self-update --from <tarball>`); answerers e referencias de clarify sao
  catalogo (`cstk update` ou `cstk install --from <tarball>`). Atualizar so o
  catalogo deixa o orquestrador chamando um binario antigo: a consulta vira
  K=0 e o clarify segue como antes (degradacao segura, feature inerte).
- Ganho declarado sem inflar: com suporte positivo obrigatorio o precedente
  reforca ou desempata opcoes ja apoiadas no projeto corrente e pre-preenche a
  recomendacao do bloqueio; nao converte sozinho uma pausa em decisao.
- Limiar calibrado num corpus dominado por um projeto (premissa P-3):
  recalibrar com `tests/eval/eval_precedent-calibration.sh`.

## [10.11.0] - 2026-09-30

Os dois orquestradores autonomos eram carregados inteiros a cada onda
(146 KB e 105 KB), embora cada onda use so uma fase. O conteudo especifico
de fase saiu do prompt-base para referencias lidas sob demanda, com
paridade de comportamento provada por teste; o prompt-base de cada um
encolheu cerca de 46% em bytes.

### Changed

- **Orquestradores autonomos enxutos: prompt-base + referencia de fase sob
  demanda.** `agente-00c-orchestrator` (146014 -> 78553 bytes) e
  `agente-00c-feature-orchestrator` (104702 -> 55658 bytes) passam a carregar so
  o que vale para toda onda; o conteudo especifico de cada fase foi movido, sem
  alteracao semantica, para
  `skills/agente-00c-runtime/references/orchestrators/{root,feature}/<fase>.md`
  (12 referencias para o orquestrador raiz, 9 para o de feature) e e lido uma
  unica vez por onda, ao entrar na fase. No lugar de cada secao movida ha um
  stub com o mesmo heading e o marcador `ORCH-REF`. A pipeline nao muda:
  `test_orchestrator-slim-parity.sh` garante preservacao de linhas, blocos de
  comando, literais contratuais e sincronia dos fragmentos multi-fase.
  Falha segura: se a referencia nao resolver, a leitura falhar ou o arquivo nao
  terminar em `ORCH-REF-END`, o orquestrador registra Decisao + bloqueio humano
  em vez de prosseguir de memoria. A reducao e medida em bytes carregados
  (`docs/specs/orchestrator-slim/measurements/`); nao ha contador de tokens
  offline, entao nenhuma reducao de tokens observada e afirmada.

### Added

- **`orchestrator-refs.sh path|list`** (skill `agente-00c-runtime`): resolve o
  caminho de uma referencia de fase nos dois canais de distribuicao
  (`cstk install`/tarball e plugin nativo), com confinamento (fase
  `[a-z0-9-]+`, sem symlink, diretorio fisico sob `references/orchestrators/`).
- **`scripts/measure-orchestrator-prompts.sh`** (desenvolvimento, fora do
  catalogo): mede bytes do prompt-base e de base + 1 referencia por fase num
  commit, com secao opcional de consumo observado da knowledge.db.
- Testes: `test_orchestrator-slim-parity.sh`, `test_orchestrator-refs.sh`,
  `test_orchestrator-refs-distribution.sh` (tarball, `cstk install` em `HOME`
  temporario, plugin isolado), `test_orchestrator-refs-failsafe.sh` e
  `test_measure-orchestrator-prompts.sh`; 11 testes que liam os prompts passam a
  ler o corpus (prompt-base + referencias) sem afrouxar padroes.

### Fixed

- **Referencias internas quebradas.** `clarify/SKILL.md` apontava para a
  secao inexistente "§5.e.a" do orquestrador raiz (agora aponta para a
  checagem de disponibilidade da tool Agent na referencia `root/clarify`);
  `agente-00c.md` e `agente-00c-resume.md` citavam o passo 10.bis como a
  ingestao do orquestrador raiz, que e o 9.bis; as referencias de feature
  `specify`/`plan`/`create-tasks` diziam "Etapa converge abaixo", secao que
  passou para a referencia `feature/converge`.
- **Descricoes de skill com `<` `>`.** A tela de plugins do claude.ai
  rejeita tags XML na `description` do `SKILL.md` (6 avisos): `execute-task`
  (`"execute task <id>"` -> `"execute task {id}"`), `jira-convert` e
  `jira-sync` (`<->` trocado por texto).

## [10.10.1] - 2026-09-29

Revisao do catalogo contra os recursos atuais do Claude Code: tres hooks
do perfil Go que nunca disparavam voltam a funcionar, um hook de metrica
que so gravava `indisponivel` foi aposentado e duas skills de entrevista
passam a perguntar pelo seletor nativo.

### Fixed

- **Hooks do perfil Go nunca disparavam.** `language-related/go/settings.json`
  registrava os eventos `PreToolCall`/`PostToolCall`, que nao existem, e
  `check-route-order.sh`, `check-schema-prefix.sh` e `go-build-gate.sh`
  liam a variavel `CLAUDE_TOOL_INPUT`, que o harness nao define. Agora:
  eventos `PreToolUse`/`PostToolUse`, entrada via stdin (`.tool_input`) e
  exit `2` onde a intencao e bloquear (rota estatica registrada depois de
  `/:id`) ou devolver a falha ao Claude (`go build`). Novo
  `tests/test_go-language-hooks.sh`; `docs/go-toolkit*.md` descrevem
  evento e efeito reais. Projetos ja instalados precisam de
  `cstk install --scope project --profile language-go` de novo para
  receber o `settings.json` corrigido.
- **`e2e-integration-flow` apontava para `verify`**, skill que nao existe
  no catalogo; agora indica a skill nativa `run`.

### Changed

- **`clarify` pergunta via `AskUserQuestion`** quando a tool esta
  disponivel: uma pergunta por chamada (preserva o write atomico na spec
  apos cada resposta), opcao recomendada primeiro e "Other" automatico
  para resposta curta. Sem a tool (ex.: `claude -p`), segue o formato em
  texto.
- **`briefing` usa `AskUserQuestion` so em perguntas fechadas** (atualizar
  vs criar novo, confirmacao de inferencia, dimensoes com respostas
  finitas); perguntas abertas continuam em texto livre.
- **`agente-00c-orchestrator` deixa de spawnar um subagente de dry-run**
  antes de cada clarify so para saber se a tool `Agent` existe: confere a
  propria lista de tools. Limite verificado empiricamente no Claude Code
  2.1.283: subagentes das camadas 1 e 2 tem `Agent`, a 3a nao.
- **`agente-00c-runtime` ganha `user-invocable: false`** no frontmatter
  (antes o "NOT user-invocable" estava so no texto da description).

### Removed

- **Hook `posttooluse-agent-usage.sh` aposentado.** Com subagentes em
  background por default, o `PostToolUse` do `Agent` dispara no
  lancamento do spawn e o `tool_response` nao traz uso: todo registro
  gravado desde 2026-07-28 saiu `indisponivel`. O custo por onda ja vem do
  OTel (`otel-usage.sh`). Sai do `hooks.json` do plugin, do
  `settings.snippet.json` e do provisionamento; `guard-hooks-status.sh` e
  `cstk setup` passam a exigir 2 hooks obrigatorios. `cstk hooks install`
  remove o registro legado de projetos provisionados antes (so no arquivo
  de registro alvo — com `--local` o `settings.json` do time nunca e
  tocado, e o operador recebe aviso) e apaga a copia do script quando
  nenhum registro a referencia mais. Leitores mantidos: `agent_usage`
  ausente segue como "nao medido", e `wave-usage-report.sh backfill`
  continua reconstruindo o dado a partir do transcript.

## [10.10.0] - 2026-09-27

Ate aqui o toolkit nao falava com o Jira: o andamento de uma feature so
existia no `tasks.md` e no estado da execucao. Este release traz o plugin
`cstk-jira`, que espelha a feature num Epic com Tasks e Sub-tasks e mantem
o status sincronizado durante as execucoes autonomas, incluindo marco por
release, label por FASE e dependencias como issue links.

### Added

- **Plugin `cstk-jira`** (3º entry do marketplace, `plugins/cstk-jira/`):
  integracao com Jira Cloud para o toolkit. Converte uma feature
  documentada (`spec.md` + `tasks.md`) num Epic com Tasks/Sub-tasks
  correspondentes no Jira, mantem um board dedicado por projeto-alvo e
  sincroniza status automaticamente durante execucoes
  `agente-00c`/`feature-00c`.
  - 3 skills: `jira-setup` (setup guiado — site, project key, credencial
    em terminal proprio, mapeamento de tipos de issue e de status),
    `jira-convert` (feature -> Epic/Task/Sub-task, mapeamento local<->Jira
    em `jira-map.tsv`, reexecucao segura) e `jira-sync` (status da fila de
    sincronizacao autonoma, resolucao de conflitos e cards orfaos).
  - 2 hooks: `posttooluse-jira-sync.sh` (drena outcomes de task/onda para
    o Jira, assincrono) e `pretooluse-jira-deny-destructive.sh` (bloqueia
    chamadas destrutivas via Rovo MCP — cards nunca sao apagados, so
    desconectados/religados).
  - Credencial (API token classico) gerada pelo operador e gravada FORA
    do repositorio, em `${XDG_CONFIG_HOME:-$HOME/.config}/cstk-jira/credentials`
    com permissao `0600` (diretorio `0700`) — nunca digitada no chat.
  - Dependencias confinadas a um unico script (`jira-io.sh`): `jq` + um
    cliente HTTP de linha de comando, sob o mesmo carve-out de
    zero-dependencia ja documentado para o restante do toolkit.
  - Distribuido apenas como plugin nativo (`/plugin install
    cstk-jira@cstk`) — sem profile equivalente no `cstk install` classico
    (nao depende do binario `cstk`).
  - **Round r02** (FR-020..FR-025, aditivo — sem as chaves novas o
    comportamento e byte-a-byte o do incremento acima):
    - **Marco (Fix Version) por round/release** (`milestone_mode`,
      default `auto`): Epic e Task recebem a Fix Version resolvida do
      round ativo (`<feature>-rNN`) ou, sem round ativo, de
      `milestone_release`/do heading `## [X.Y.Z]` mais recente deste
      CHANGELOG (`[Unreleased]` sem override deixa o marco `unresolved`);
      `milestone_mode=off` desliga a sincronizacao.
    - **Label de FASE** (`labels_enabled`, default `on`): Task/Sub-task
      recebem `phase-<N>` derivado do heading `### FASE N`, reconciliado
      quando a task muda de fase.
    - **Links de dependencia** (`links_enabled`, default `on`): arestas da
      `## Matriz de Dependencias` do backlog viram issue links entre as
      Tasks-ancora de cada fase; `link_type_id` e confirmado uma vez no
      setup ou resolvido automaticamente quando so ha 1 candidato no site.
    - **Criacao de projeto sob gate humano** (FR-024): a skill
      `jira-setup` pode oferecer criar um projeto Jira inexistente, sempre
      com confirmacao explicita do operador; em execucao autonoma
      (`agente-00c`/`feature-00c`) a decisao e SEMPRE delegada a um
      bloqueio humano, a skill nunca cria sozinha. Novo hook `PreToolUse`
      nega `createJiraProject` via MCP enquanto ha execucao 00c ativa.
    - **Config compartilhada entre worktrees git** (FR-023):
      `jira-config.sh resolve-path` cai para o `ProjectConfig` da
      worktree principal (somente leitura) quando a worktree atual nao
      tem config proprio — permite que execucoes paralelas do roadmap em
      worktrees separadas compartilhem 1 setup do Jira, cada uma com sua
      propria fila/lock de sincronizacao local.
    - `jira-sync status --feature F` passa a exibir o marco resolvido e as
      contagens `links_unrepresentable=N`/`links_stale=N`.
    - Politica `project_create` (`gated`/`never`): com `never`, a oferta de
      criar projeto e desligada e `create-project` sai sem fazer requisicao.
    - `jira-setup.sh check-field-support` confere, por tipo de issue, se o
      projeto aceita Fix Version e labels antes de ligar essas chaves.
    - Marco `blocked` nao repete a tentativa de criacao a cada
      sincronizacao; gravar a config com sucesso libera o bloqueio
      (`jira-sync.sh milestone-unblock` / `jira-map.sh milestone-clear-blocked`).
    - Escritas no Jira (marco do Epic, label de FASE, titulo/descricao,
      issue link) tratam resposta nao-2xx como falha: nada e registrado como
      aplicado sem ter sido, 401 interrompe a fila como `auth_failed` e os
      demais erros deixam o item `deferred` para a proxima drenagem.
    - Suite `tests/cstk/test_jira-mutation.sh` com 29 cenarios de mutacao
      cobrindo as guardas acima.

  Spec: `docs/specs/cstk-jira/`.

## [10.9.0] - 2026-09-27

A primeira versão da `/presentation` herdava o vocabulário técnico dos
artefatos de origem: nomes de script, comandos, caminhos e siglas. Este
release faz a apresentação falar com quem decide: linguagem de produto,
tecnologia só como ilustração e rastreabilidade preservada sem poluir a
leitura.

### Changed

- **Linguagem de produto, sem tecniquês**: o deck fala com quem decide.
  O validador bloqueia no texto narrativo trechos de código, URLs,
  endpoints, flags, caminhos e nomes de arquivo, e avisa (sem bloquear)
  sobre termos de um glossário técnico (`references/jargon.txt`), com
  isenção por `vocabulary:` no frontmatter. Nome técnico indispensável
  vem com tradução curta na mesma frase; como ilustração, vira selo
  discreto via `@tag` (até 3 por slide). O rodapé mostra rótulos
  amigáveis (caminhos só no tooltip e no apêndice) e a linha do tempo
  usa os títulos narrativos dos slides.
- A regra de caminho do G-11 só reprova sequência `a/b/c` que tenha ao
  menos uma letra: datas (`26/09/2026`) e sequências numéricas (`1/2/3`)
  seguem livres no texto narrativo (`tech_alpha` em
  `validate-presentation.sh`; cenários `data_nao_e_caminho` e
  `tecniques_caminho_sem_prefixo`).
- Rótulos de métrica, esqueleto `templates/story.md` e fixture de testes
  reescritos em linguagem comum ("Tarefas entregues", "Dúvidas
  esclarecidas").

Spec: `docs/specs/presentation/` (reabertura: sessão de clarify
2026-09-26, FR-018 a FR-022).

## [10.8.0] - 2026-09-25

Até agora, contar a história de um projeto para quem decide exigia
reescrever à mão o que já estava documentado em briefing, constituição e
dezenas de specs. A nova skill `/presentation` faz esse trabalho de
redação: transforma a documentação SDD em uma apresentação narrativa,
bonita e verificável, que serve tanto de deck formal quanto de relatório
humanizado.

### Added

- **Skill complementar `presentation`** (`plugins/cstk/skills/presentation/`):
  redatora da história do projeto. Gera, em `docs/presentation/`, o
  `story.md` (fonte narrativa editável e retroalimentada), o
  `inventory.tsv` (fatos e linha de base do próximo diff) e o `index.html`
  (arquivo único e offline). Um slide por spec (ativa, arquivada ou viva),
  com quatro blocos fixos: o que é, como foi pensada, como foi enriquecida
  e como foi implementada. Flags `--docs`, `--out`, `--lang`,
  `--render-only` e `--full`.
- **`scan-project-docs.sh`**: inventário determinístico de briefing
  (caminho atual e legado), constituição (versão e princípios) e specs
  (estágio, artefatos, clarify, tarefas, converge, digest), mais `diff`
  por digest para regenerar só os slides afetados.
- **`validate-presentation.sh`**: gramática fechada do `story.md`,
  cobertura 1:1 das specs, `@source` existente em slides factuais e
  métricas só por chave do inventário (`@metric Rótulo | chave`), o que
  torna estruturalmente impossível inventar número (Princípio VI).
- **`render-presentation.sh`** + template (`presentation.html`,
  `theme.css`, `deck.js`): render determinístico em awk, texto sempre
  escapado, CSP `default-src 'none'`, fontes do sistema, tema claro e
  escuro, modo slides (teclado, progresso, deep link) com auto-ajuste
  tipográfico por slide para caber no canvas 16:9, modo relatório com
  sumário e impressão com um slide por página.
- Referências da skill: `slide-grammar.md`, `narrative-guide.md`,
  `source-mapping.md` e o esqueleto `templates/story.md`.
- Testes: `tests/test_scan-project-docs.sh`,
  `tests/test_validate-presentation.sh`,
  `tests/test_render-presentation.sh` sobre a fixture
  `tests/fixtures/presentation/`. Trigger evals da skill e dois
  negativos novos.
- `scripts/profiles.txt.in`: `complementary:presentation` (perfil
  `complementary` passa a 11 skills; `all` a 29).

Spec: `docs/specs/presentation/`.

## [10.7.0] - 2026-09-23

Ate agora, saber "o que aconteceu na onda que acabou de fechar" exigia ler
`state.json`/`state.db` na mao. Este release fecha esse gap com um resumo
deterministico entregue direto na conversa do operador, sem tocar o painel.

### Added

- **Helper `wave-summary.sh emit`** (`plugins/cstk/skills/agente-00c-runtime/
  scripts/`): resumo Markdown (ou `--json`) da onda que acabou de fechar —
  etapa, decisoes/bloqueios (contagens e metadados estruturados, nunca texto
  livre cru), indicadores de volume de trabalho (chamadas de ferramenta,
  duracao) reusando os campos ja capturados por onda, e custo/consumo via
  OTel/`wave_model_usage` quando disponivel. Campo sem medicao imprime
  `nao medido`, nunca `0` fabricado. Read-only sobre `_state-read.sh`
  (backend-agnostico state.json/state.db), sem instrumentacao ou
  persistencia nova. Texto livre (ex.: `next_instruction`) passa por
  `secrets-filter.sh scrub` antes de ser exibido.
- **Integracao nos 4 comandos pai** (`agente-00c.md`, `agente-00c-resume.md`,
  `feature-00c.md`, `feature-00c-resume.md`): o resumo e emitido sempre
  apos `reconcile-wave` e antes do `Schedule intent`/`ScheduleWakeup`,
  mesma posicao nos 4 pontos de entrada.
- Testes: `tests/test_wave-summary.sh` (10 cenarios do quickstart, JSON e
  SQLite quando aplicavel), `tests/test_command-wave-summary.sh`
  (integracao estatica nos 4 commands). Extensao de
  `tests/test_state-parity-sweep.sh` (17o leitor backend-agnostico).

Spec: `docs/specs/wave-close-summary/`.

## [10.6.6] - 2026-09-17

Dois defeitos de leitura no painel (issues #207 e #208, PR #210),
ambos recriados do repositorio antigo do painel apos a absorcao em `panel/`
na v10.0.0 e reverificados contra a 10.6.5: o tooltip dos cards KPI
renderizava ilegivel e o KPI "Cota do plano" trocava de janela sem sinalizar.
Nenhum numero estava errado nos dois casos — o que faltava era contexto.

### Fixed

- **Tooltip dos cards KPI legivel (issue #207).** Duas regras de
  `apps/web/src/styles/prototype.css` se somavam: `.kpi` tinha
  `overflow: hidden`, que recorta o `::after` do proprio card
  independentemente de `z-index`, e `.tooltip:hover::after` tinha
  `white-space: nowrap`, que transformava tips de 180-250 caracteres numa
  faixa de ~800-1400px sobre um card de ~300px. O `overflow: hidden` saiu do
  `.kpi` (nada mais ali transborda: `.kpi .spark` e um SVG de 96x28 ancorado
  a 8px das bordas e o gradiente das variantes ja e contido pelo
  `border-radius`); o tooltip passa a quebrar linha com teto
  (`white-space: normal`, `width: max-content`,
  `max-width: min(260px, 70vw)` — `max-content` preserva os tips curtos numa
  linha so); e dentro de `.kpi` ele abre para BAIXO, porque o icone `?` fica
  sempre na borda superior do card. Alem do relatado na issue, o `::after`
  herdava `text-transform: uppercase` e `letter-spacing` de `.kpi .label` e
  renderizava 200+ caracteres de prosa em CAIXA ALTA — resetado junto
  (achado so na inspecao visual do painel rodando; nenhum teste o veria).
- **KPI "Cota do plano" nao troca mais de janela em silencio (issue #208).**
  O card mostra a janela mais apertada, mas a troca de lider aparecia apenas
  na nota pequena enquanto o numero grande mudava de base — "56% -> 49%" era
  lido como queda de consumo quando o que mudou foi a metrica. O rodape agora
  lista as DUAS janelas (`5h 4.0% · 7d 44.0%`) com a lider destacada; nao e
  fusao das series (proibida pela constituicao 1.3.0 §III), sao dois valores
  rotulados, cada um da sua serie.
- **Frescor da captura visivel no card de cota (issue #208, item 2).** O card
  nao exibia `capturedAt`, e o throttle de dedupe do toolkit
  (`_pu_throttle_discard` em `cli/lib/plan-usage.sh`, que descarta captura de
  valor identico a anterior) torna captura antiga ambigua: valor estavel ou
  captura parada. O rodape passa a mostrar a idade (`captura ha 1h`) e a
  marcar suspeita quando ela passa de `CAPTURE_AGING_FACTOR` (3x) o intervalo
  REALMENTE observado entre capturas daquela janela — mediana dos intervalos
  da serie, nunca um corte arbitrado. Com menos de dois pontos nao ha base de
  comparacao: o estado e `unknown`, a idade continua exibida e nenhuma
  suspeita e afirmada. O tip nomeia as duas leituras possiveis e diz
  explicitamente que o painel nao decide entre elas.

### Added

- **Helpers puros de frescor em `apps/web/src/lib/plan-usage-select.ts`**:
  `shortScopeLabel` (rotulo curto para as duas janelas na mesma linha),
  `planUsageCapture` (idade + mediana dos intervalos observados + estado
  `unknown|fresh|aging`), `fmtCaptureAge` e a constante
  `CAPTURE_AGING_FACTOR`. 11 cenarios novos em `plan-usage-select.test.ts`,
  incluindo isolamento por escopo (a serie da outra janela nao entra na
  mediana) e mediana zero rejeitada como base de comparacao. Mutation test
  nas duas direcoes: ignorar o filtro de escopo e aceitar mediana 0 fazem a
  suite falhar.

### Changed

- **`KpiCard.footnote`/`trend` aceitam `ReactNode`** (eram `string`), para o
  rodape composto do card de cota. Uso existente com string segue intacto.

## [10.6.5] - 2026-09-17

Bugfix de diagnostico cego (issue #206, PR #209): `otel-usage.sh
preflight` respondia `status=disabled` em TODA execucao real dentro do
Claude Code, deixando inalcancavel a deteccao de porta do exporter presa
por outro processo — a unica razao de o subcomando existir.

### Fixed

- **`otel-usage.sh preflight` deixa de gatear por variavel que o harness
  filtra (issue #206).** O gate exigia `OTEL_METRICS_EXPORTER=prometheus`,
  e essa variavel NAO chega ao subprocesso da tool Bash do Claude Code —
  que e o unico contexto em que `agente-00c.md` e `feature-00c.md` chamam
  o subcomando. Como o `return 0` do gate vinha antes da checagem de
  porta, `status=port-conflict` (exit 3) e `status=exporter-down` (exit 4)
  nunca eram avaliados: o operador jamais recebia o aviso de que a
  execucao inteira sairia com `otel_usage` null em toda onda. O gate agora
  exige apenas `CLAUDE_CODE_ENABLE_TELEMETRY=1` (essa atravessa o filtro,
  medido em macOS e Linux); `OTEL_METRICS_EXPORTER` so desqualifica quando
  esta VISIVEL e aponta para outro exporter, de modo que fora do harness a
  informacao continua respeitada. A medicao em si (`snapshot`/`delta`)
  nunca foi afetada — so o diagnostico. Verificado na sessao real do
  harness: o mesmo endpoint que respondia `status=disabled` passou a
  responder `status=ok owner_pid=<pid>`, e contra porta de processo
  nao-ancestral responde `status=port-conflict ... exit=3`.
- **Aviso de `exporter-down` passa a declarar o que nao consegue
  verificar.** Dentro do harness o script nao enxerga
  `OTEL_METRICS_EXPORTER`, entao a mensagem agora diz isso em vez de
  deixar o operador supor a causa.
- **Comentario que originou o defeito corrigido em
  `posttooluse-loose-usage.sh`.** Afirmava que `CLAUDE_CODE_ENABLE_TELEMETRY`
  e `OTEL_METRICS_EXPORTER` eram ambas filtradas pelo harness; a primeira
  CHEGA ao subprocesso (medido). O gatilho do hook por `CSTK_OTEL_ENDPOINT`
  permanece correto e inalterado — e ancora de identidade do processo. A
  mesma afirmacao errada foi removida da tabela de scripts em
  `agente-00c-orchestrator.md`.

### Added

- **3 cenarios de regressao em `tests/test_otel-usage.sh`.** Cobrem o
  formato de ambiente do harness (`env -u OTEL_METRICS_EXPORTER` +
  `CSTK_OTEL_ENDPOINT` presente) chegando a `port-conflict`/exit 3 e a
  `exporter-down`/exit 4, mais a contraprova `OTEL_METRICS_EXPORTER=otlp`
  -> `disabled`. Nenhum cenario anterior exercitava esse formato: todos
  exportavam as duas variaveis, o que escondia o comportamento real.
  Mutation test nas duas direcoes: com o gate antigo os dois cenarios de
  harness falham; ignorando a variavel por completo, falha a contraprova.

## [10.6.4] - 2026-09-11

Housekeeping do portfolio de specs: 16 features concluidas arquivadas com
merge no corpus canonico de living-specs, e a historia da capa no README.
Sem mudanca de codigo, skill ou contrato.

### Changed

- **Archive de 16 features concluidas em `docs/specs/_archived/2026-09-09-*/`
  (PR #204).** Cada uma passou pelo fluxo `delta-gate.sh` -> `delta-merge.sh`
  -> `mv`; o merge criou 3 capabilities novas no corpus canonico
  (`docs/specs/current/converge-must-coverage-fail-closed.md`,
  `delivery-tier.md`, `roadmap-mode.md`) e atualizou `spec-corpus.md`.
  9 specs tiveram o marcador `**Skip**` reunificado em linha unica (formato
  exigido pelo parser do `delta-gate.sh`) e 2 specs released sem secao
  `## Delta Requirements` (`atomic-commit-ensure-branch`,
  `wave-close-advance`) ganharam Skip verificado contra o corpus.
  `tests/test_command-spawn-delivery-tier.sh` e
  `tests/test_command-spawn-optin-elicitation.sh` reapontados para os
  contratos sob `_archived/`. Restam ativas: `mcp-elicitation-optins`,
  `orchestrator-mcp-allowlist`, `panel-monorepo`.
- **README: formiga-cortadeira no topo com a historia da capa O'Reilly
  (PR #203).**

## [10.6.3] - 2026-09-08

Bugfix de perda de dados no runtime 00c (issue #197, PR #201): o
`suggestions.md` compartilhado entre execucoes deixava de ser reescrito
por inteiro a cada register — a segunda execucao no mesmo projeto-alvo
apagava silenciosamente os blocos da primeira.

### Fixed

- **`suggestions.sh` preserva blocos de outras execucoes no md
  compartilhado.** `register` e `mark-issue` regeravam o arquivo INTEIRO a
  partir do `.suggestions[]` do state-dir da propria execucao e
  sobrescreviam com `mv -f` — destrutivo num arquivo compartilhado por
  projeto (`agente-00c-suggestions.md`; `feature-00c-suggestions.md` e
  "compartilhada per-projeto" por decisao em `_audit-paths.md`). Novo
  `_sg_merge_md` preserva verbatim todo bloco cujo cabecalho H1
  (`# Sugestoes do Agente-00C — <execution.id>`) pertenca a outra
  execucao e substitui in-place (ou anexa) apenas o bloco proprio;
  `_sg_write_md` centraliza render + merge + escrita atomica (tmp + mv).
  `render-md` em stdout segue emitindo so a secao da execucao corrente.
  3 cenarios novos em `tests/test_suggestions.sh`, verificados por
  mutacao (falham contra o script antigo). Fecha a issue #197.

## [10.6.2] - 2026-09-07

Release do painel: o transcript de sessao passa a exibir as mensagens de
agente como markdown renderizado (PR #199), com a mesma postura de
sanitizacao do doc-viewer. Nenhuma mudanca em CLI, skills ou runtime 00c.

### Changed

- **Transcript de sessao renderiza markdown nas mensagens (painel).**
  `SessionDetail.tsx` passa a renderizar entradas `kind === 'text'` via
  `MarkdownView` com a nova variante de densidade `markdown-view--compact`
  (`prototype.css`); resumos de `tool_use` e marcadores de `tool_result`
  continuam literais via `TextBlockRaw` (`sessionEntryRendersMarkdown`,
  exportada e testada sem DOM). `MarkdownView` ganha prop `className`
  ADITIVA (somada a `markdown-view`, nunca substituta) — puramente visual:
  a sanitizacao permanece fixa (`rehype-sanitize` + allowlist de esquema de
  URL, sem `rehype-raw`), coberta por novos cenarios em
  `MarkdownView.test.ts` (HTML ativo segue inerte sob a variante) e pela
  auditoria de ausencia de `dangerouslySetInnerHTML` estendida a
  `SessionDetail.tsx`.

## [10.6.1] - 2026-09-07

Release cosmetica: o help geral do binario `cstk` ganha identidade visual.
Nenhuma mudanca de contrato, flag ou comportamento.

### Added

- **Cabecalho ASCII no help do `cstk`.** `cstk help` / `cstk --help` (forma
  sem argumento, `_cmd_help` em `cli/cstk`) agora abre com a arte ASCII
  "CSTK" acima do titulo "cstk — Claude Specs Toolkit CLI". Os helps por
  subcomando (`cstk help <cmd>`) permanecem inalterados; os cenarios de
  `tests/cstk/test_cstk-main.sh` (que asseram `USO:`/`COMANDOS`) seguem
  passando sem ajuste.

## [10.6.0] - 2026-09-03

Quatro achados de uma unica reabertura real (`/feature-00c --reopen` numa
worktree comandada do checkout principal) tinham a mesma raiz: o harness
carrega os hooks de guarda (`.claude/settings.json`) e o servidor MCP
(`.mcp.json`) da RAIZ DA SESSAO, e ambos ancoram "ha execucao ativa?" nela.
Com `--projeto` apontando para outro diretorio, todo diagnostico respondia
verde — `guard-hooks-status` 3/3, `cstk mcp start` cunhando token, `preflight`
`ready`, `--live` `active` — enquanto a guarda de Bash ficava inerte
(`tool_calls=0` em 3 ondas medidas, issue #189) e 100% das tools
`mcp__cstk-state__*` caiam em `SESSION_MISMATCH` (issues #190/#191). A quarta
(issue #192) era independente: a reabertura herdava o opt-in de atomic-commit
sem ter como representar isso em `.optin_responses[]`. Esta release fecha as
quatro e registra em `SECURITY.md` o aceite consciente da #177.

### Added

- **`plugins/cstk/skills/agente-00c-runtime/scripts/session-scope.sh`**
  (issues #189/#190/#191): unica implementacao da pergunta "o projeto-alvo
  esta sob a raiz desta sessao?". `resolve` (`CLAUDE_PROJECT_DIR` para
  hooks; `pwd -P` na tool Bash — o mesmo sinal que `mcp-launch.sh` entrega ao
  servidor MCP; sem override por env, que seria bypass nao auditado),
  `verdict` (comparacao PURA, sem log nem bypass, para consumidores que so
  diagnosticam) e `check` (fail-closed `exit 4`; bypass explicito
  `--allow-outside` / `CSTK_ALLOW_TARGET_OUTSIDE_SESSION=1`, auditado em
  `<alvo>/.claude/enforcement-log.jsonl` como `source: "session-scope"`,
  `outcome: refused|bypass-allowed`). Igualdade ESTRITA de caminhos
  canonicos: subdiretorio nao e alinhado (o hook nunca desce; o servidor so
  varre `<raiz>/.claude/`). Coberto por `tests/test_session-scope.sh` (27
  cenarios, com mutation test da comparacao).
- **Flag `--allow-target-outside-session`** nos 4 commands (`/agente-00c`,
  `/agente-00c-resume`, `/feature-00c`, `/feature-00c-resume`): os commands
  chamam `session-scope.sh check` ANTES do lock e recusam o alvo fora da raiz
  por default; o bypass so registra que o operador aceitou rodar SEM guarda
  enforced — nao faz hook nem tool MCP funcionarem.
- **`mcp-launch.sh preflight --projeto-alvo-path PATH`** (issue #190): 6o
  check da decisao de ramo de opt-in. Alvo fora da raiz ⇒
  `idle|projeto-alvo fora da raiz da sessao — o servidor MCP desta sessao
  resolve tokens sob <raiz>` (`exit 3`) e o ramo cai em `legado` sem queimar a
  onda-001 em `SESSION_MISMATCH`. Ignora o bypass do pre-flight de proposito.
- **`channel: "inherited"` em `.optin_responses[]`** (issue #192,
  `mcp-elicitation-optins` data-model regra R-4 + `feature-reopen`
  reopen-flow passo 3'.bis): a reabertura grava, logo apos o `init`, um
  registro com `applied_value` herdado, `outcome` copiado do registro mais
  recente do round anterior (ou `absent` + `reason` quando o round nao tem
  registro — so o valor e observavel, nunca o evento de decisao) e
  `inherited_from: <label>`. Satisfaz a Invariante I-2 sem dialogo; o passo
  3.ter (registro `prose`) e a linha do ramo estruturado no spawn ficam
  condicionados a `_optin_inherited` — reabertura herda, retomada le, nenhuma
  pergunta. Zero mudanca de codigo no servidor: `collect_optins` ja devolve
  `reused` para qualquer registro do campo (teste TS novo prova).

### Changed

- **`cstk mcp status --live` em `mode=direct`** (issue #191) deixa de ser
  no-op: apresenta o `session_id` do descritor a `mcp-session.sh resolve`
  sob a raiz da sessao — o MESMO caminho de autorizacao que toda tool percorre
  — e reporta `active` (token resolve), `unresolvable`
  (`reason=token-unresolvable-under:<raiz>`) ou `unknown` (sonda
  indisponivel; nunca promovido a `active` por omissao). `bash-fallback`
  (legado) e `docker` seguem como antes. `/agente-00c-resume` §5.e e
  `/feature-00c-resume` §6.bis passam a LER o `status=` em vez de descartar a
  saida, e so injetam a linha MCP no spawn com `active`.
- **`guard-hooks-status.sh check`** (issue #189) emite `ATENCAO` em stderr
  quando os hooks do alvo nao sao efetivos nesta sessao (raiz divergente),
  citando a raiz e a remediacao; TSV de 4 colunas e exit inalterados
  (consumidores parseiam as colunas; o gate real e o `check` do
  `session-scope.sh` no pre-flight).
- **`SECURITY.md`**: nova nota "hooks are effective only for the session's
  project root" (#189); "Known limitation — integrity, not provenance"
  registrando o aceite da issue #177 (verificar attestation exigiria `gh` ou
  `cosign` no cliente, ou viraria verificacao decorativa) — issue fechada
  como risco aceito, nao como resolvida; e a secao do servidor MCP corrigida
  para `mode=direct` (dizia "one Docker container per execution", falso
  desde a v8.0.0).

### Fixed

- **Guarda enforced inerte com diagnostico verde** (issue #189): os 4
  commands recusam a combinacao antes de qualquer escrita; o caso medido
  (3 ondas com `tool_calls=0` e sidecar de tick ausente) passa a ser
  impossivel sem bypass explicito e logado.
- **Onda-001 queimada em `SESSION_MISMATCH` com 5 checks verdes** (issue
  #190): o preflight do launcher agora responde pela unica pergunta que
  importa — se o token e resoluvel pelo servidor que atende ESTA sessao.
- **Proveniencia fabricada no reopen** (issue #192): `channel: "prose"`
  nunca mais e gravado numa reabertura (nenhum dialogo ocorreu), e o ramo
  estruturado nunca mais re-pergunta o opt-in herdado (FR-022).

## [10.5.0] - 2026-09-02

O gate de cobertura de MUST tinha um ponto cego: uma constituicao em que o
parser reconhece alguma regra mas um principio e emitido so pelo rotulo do
heading saia `ok`, `exit 0` — o proprio contador dizia que a cobertura era
parcial e o veredito ignorava. A issue #188 mediu esse caso em campo
(`N=20`, `M=16`, `Q=2`). Esta release fecha esse ramo com veredito e exit
proprios, e nomeia no relatorio quais principios ficaram sem regra.

### Added

- **Veredito `cobertura-parcial` com `exit 4` em
  `plugins/cstk/skills/converge/scripts/extract-must.sh`** (issue #188,
  FR-010/FR-011). A cadeia passou a ter 4 guardas ordenadas e mutuamente
  exclusivas: `N > 0 && M == 0` -> `zero-reconhecida` (`exit 3`), `Q > 0` ->
  `cobertura-parcial` (`exit 4`), `M > 0` -> `ok`, senao
  `sem-must-declarado` (ambos `exit 0`). A nova guarda entrou na **2a
  posicao**: quando os dois sinais coocorrem, `zero-reconhecida` vence por
  ser o mais forte (`research.md` Decision 11), e ha teste dedicado
  asserindo essa precedencia.
- **Identificacao nominal dos principios sem regra — linhas 7..N**
  (FR-013). Emitidas sempre que `Q >= 1`, inclusive no ramo
  `zero-reconhecida` (INV-r02-D), e nunca quando `Q == 0` — com `Q == 0` a
  saida permanece em exatamente 6 linhas (INV-r02-A), preservando o contrato
  de aditividade da v10.1.0. Hardening da entrada nao confiavel: teto de 20
  nomes com linha de omissao (INV-r02-E), truncamento em 200 caracteres
  (INV-r02-F), saneamento de controles C0 (INV-r02-G) e extracao do nome
  pela posicao do primeiro TAB, nunca por split ingenuo (INV-r02-H).

### Changed

- **`plugins/cstk/skills/converge/SKILL.md`** passa a descrever os **4**
  vereditos em 7 sitios normativos: vocabulario, casamento ancorado
  `^cobertura de MUST: `, campos fixos do Gap sintetico, regra de
  nao-supressao (LLM01/ASI09), allowlist e `exit 4` na secao de scripts
  auxiliares. O Gap emitido em `cobertura-parcial` e **identico** ao de
  `zero-reconhecida` (contrato `must-coverage-finding.md` §3.2), de modo que
  a acionabilidade downstream nao muda entre os dois ramos.

### Fixed

- **Falso-negativo do gate quando ha cobertura parcial** (issue #188). Antes,
  `M > 0` bastava para o veredito `ok` mesmo com `Q > 0`; medido apos a
  mudanca, `M=1, Q=1` produz `cobertura-parcial` e `exit 4`. O caso
  `N=0, M=0, Q>0` — que na v10.1.0 saia `sem-must-declarado`, `exit 0` —
  tambem passa a sair `cobertura-parcial`, `exit 4`.

### Tests

- `tests/test_extract-must.sh` vai de 29 para **39 cenarios** (+201 linhas):
  Scenarios 10-16 do `quickstart.md`, 4 cenarios dedicados aos tetos de
  seguranca (INV-r02-E..H) e o cenario de precedencia
  `zero-reconhecida` x `cobertura-parcial`.

## [10.4.0] - 2026-09-01

Tres guardas que davam a resposta errada em execucao real. A allowlist de
hosts era conferida so na URL inicial e nunca no salto final do redirect — e a
medicao mostrou que esse salto ja saia da lista havia tempo. O `--force` do
lock lia "pid morto" como "lock orfao entre ondas", quando o dono do lock e um
shell efemero do command pai e o subagente segue trabalhando. E o bash-guard
bloqueava `docker compose exec ... npm install`, que e a forma canonica
documentada nos `CLAUDE.md` de projeto-alvo com container.

### Security

- **`cli/lib/http.sh` revalida a allowlist a cada salto de redirect**
  (issue #178). O `-L` do curl foi removido: a cadeia e caminhada
  manualmente, um salto por vez, e cada URL — a inicial e cada `Location` —
  passa por `trusted_host_check` ANTES da requisicao correspondente. Salto
  fora da allowlist nao gera requisicao alguma aquele host (nao e "baixa e
  descarta depois"). Junto: redirect para `file://` recusado (so a origem
  inicial pode ser `file://`, FR-014), teto de 10 saltos, e `3xx` sem
  `Location` utilizavel vira erro em vez de o corpo do redirect virar
  payload. 6 cenarios novos em `tests/cstk/test_http.sh`, com stub de curl e
  log de chamadas — o log e o que prova que a URL recusada nunca chegou a ser
  requisitada.
- **`release-assets.githubusercontent.com` entra na
  `CSTK_TRUSTED_RELEASE_HOSTS`** — achado da correcao acima, medido e nao
  suposto. A cadeia real de um asset de release deste repositorio, caminhada
  com `curl -w '%{http_code} %{redirect_url}'` sem `-L`, e
  `github.com` -> `github.com` -> `release-assets.githubusercontent.com`; a
  entrada `objects.githubusercontent.com`, herdada da epoca em que era esse o
  CDN, so parecia cobrir o caso porque ninguem conferia o salto final. Sem
  esta adicao, a revalidacao recusaria todo `install`/`self-update`/`serve` a
  partir de asset de release. Medicao registrada no cabecalho de
  `cli/lib/trusted-hosts.sh`; `tests/cstk/test_trusted-hosts.sh` cobre os 5
  hosts.

### Added

- **`state-lock.sh acquire --force-abandoned`**: override explicito e
  auditado (`DIAG|warning|lock-force-abandoned-override`) da guarda de onda
  aberta. E o caminho do `/feature-00c-abort` — derrubar onda viva e
  exatamente o que o abort faz — e o da retomada deliberada de onda
  abandonada, depois de reconciliar.

### Fixed

- **`acquire --force` nao readquire mais lock com onda em voo** (issue #182).
  A liveness do pid do dono NAO e proxy da liveness da onda: quem faz o
  `acquire` e um shell efemero do command pai, que morre assim que o Bash
  retorna, enquanto o subagente orquestrador segue trabalhando — por isso
  "dono morto" e o estado NORMAL durante uma onda. O `--force` passa a
  consultar o estado antes de consumar e recusa com exit 3 quando a ultima
  onda esta aberta (`lock-force-denied-wave-open`, nomeando onda e
  `started_at`) ou quando o estado esta ilegivel
  (`lock-force-denied-state-unreadable`, fail-closed — "nao consegui ler"
  nunca vira "nao ha onda"). Estado ausente continua liberando. A guarda le
  via `_state-read.sh`, entao vale nos dois backends; ha cenario sqlite com
  checagem anti-mirror. LIMITE documentado no codigo, no `--help`, na
  `SKILL.md` do runtime e na prosa: a guarda nao cobre a janela entre o spawn
  do subagente e o `open_wave` da onda nova. 5 cenarios novos em
  `tests/test_state-lock.sh`.
- **Prosa dos commands do `feature-00c` deixou de induzir ao erro**
  (issue #182): `feature-00c-resume.md` trocou "lock orfao (dono morto) e o
  caso NORMAL entre ondas" pela condicao real — lock orfao COM a ultima onda
  FECHADA — citando o motivo e listando a arvore de decisao na recusa
  (`reconcile-wave` / abort / `--force-abandoned`); o item 7 de
  `feature-00c.md` ganhou a nota de "nao force aqui".
  `feature-00c-abort.md` passou a usar `--force-abandoned`, sem o que o
  proprio abort teria quebrado com a guarda nova.
- **`bash-guard.sh` reconhece o wrapper de container de tres palavras**
  (issue #186): `_bg_pkg_violation` so aceitava `docker exec/run`, entao
  `docker compose exec api npm install zod` — a forma documentada nos
  `CLAUDE.md` de projeto-alvo com container — caia na blocklist, junto com o
  legado `docker-compose exec`. Nao abre superficie nova (`docker compose
  exec` alcanca o mesmo container que `docker exec`; `docker compose run` tem
  o mesmo poder de montagem de `docker run`, ja liberado) e preserva a
  propriedade segment-aware: `echo docker compose exec; npm install zod`
  segue bloqueado. A mensagem do bloqueio passou a citar as duas formas.
  6 cenarios novos em `tests/test_bash-guard.sh`.

## [10.3.0] - 2026-08-30

O caminho de instalacao por plugin nativo entregava skills, commands, agents e
hooks — mas nunca o servidor MCP de estado. A causa e estrutural: o harness
copia APENAS o subtree do plugin para
`~/.claude/plugins/cache/<marketplace>/<plugin>/<versao>/` (verificado em
`installed_plugins.json`), e a fonte do servidor morava na RAIZ do repo, onde
nada viaja junto. Quem instalava so o plugin ficava com os orquestradores sem
as tools de estado. Esta release fecha isso e, de quebra, converte as queries
de trigger-eval ja existentes na suite nativa `claude plugin eval`.

### Added

- **`plugins/cstk/.mcp.json`** registra `mcpServers.cstk-state` com
  `command: sh`, `args: ["${CLAUDE_PLUGIN_ROOT}/skills/agente-00c-runtime/scripts/mcp-launch.sh"]`
  e `env.CLAUDE_PLUGIN_ROOT` — habilitar o plugin passa a subir o servidor
  sozinho, sem `cstk mcp install` nem passo por projeto. Verificado
  empiricamente com `claude -p --plugin-dir` a partir de um diretorio SEM
  `.mcp.json`: as 9 tools aparecem.
- **Terceiro passo na resolucao do diretorio-fonte em `mcp-launch.sh`**:
  `$CSTK_MCP_STATE_SERVER_DIR` > `$CLAUDE_PLUGIN_ROOT/mcp/state-server` >
  `~/.claude/mcp/state-server`. Coberto por 3 cenarios novos em
  `tests/test_mcp-launch.sh` (plugin resolve, fallback classico, override
  vence).
- **Suite nativa `claude plugin eval` em `plugins/cstk/evals/`**: 110 cases
  (`case.yaml` com grader `type: tool_used`), GERADOS de
  `plugins/cstk/skills/*/evals/triggers.jsonl` + `negatives.jsonl` por
  `tests/trigger-eval/gen-eval-cases.sh` (modo `--check` para CI). O `.jsonl`
  continua sendo a fonte de verdade unica; o schema do case foi extraido do
  validador embarcado no binario do Claude Code (a feature esta em early
  access e nao tem doc publica).
- **Evals de disparo para 3 skills que estavam descobertas**:
  `model-selector` (6 queries, tinha 0), `checklist` (de 1 para 5) e
  `agente-00c-runtime` (3 casos `expect: none` — skill interna, disparo
  positivo seria sem sentido).

### Changed

- **`mcp/state-server/` -> `plugins/cstk/mcp/state-server/`** (`git mv`, 95
  arquivos, sem mudanca de conteudo). O destino INSTALADO nao muda:
  `scripts/build-release.sh` le a fonte no lugar novo e segue publicando como
  `catalog/mcp/state-server`, que `cstk install`/`cstk update` continuam
  espelhando em `~/.claude/mcp/state-server`.
- **Allowlist dos dois orquestradores ganha os nomes namespaced do caminho
  plugin** (`mcp__plugin_cstk_cstk-state__*`, ao lado dos classicos
  `mcp__cstk-state__*`). Medido: o harness renomeia tools de plugin para
  `mcp__plugin_<plugin>_<server>__<tool>` — sem os dois conjuntos no
  frontmatter, o orquestrador rodando sob o plugin nao enxergaria tool MCP
  alguma.
- **`.gitignore`**: negacao explicita `!plugins/cstk/.mcp.json`. A regra
  `.mcp*` (config local de maquina) capturava tambem o descritor do plugin,
  que some do pacote em silencio se a negacao for removida.

## [10.2.1] - 2026-08-30

O guard de `Host` das rotas da Ponte recusava, sem escape, qualquer hostname
fora de loopback — o que deixava `/api/v1/bridge/*` inteiramente inacessivel
atras de proxy reverso, o deployment em que o `Host` repassado e o dominio
publico e nunca seria loopback. Relatado em uso real (`HTTP 400`, "Host header
rejeitado").

### Fixed

- **Opt-in explicito de `Host` nao-loopback: `CSTK_PANEL_ALLOWED_HOSTS`** (lista
  separada por virgula, contrato §11.2). Vazia ou ausente ⇒ **so loopback**, o
  mesmo comportamento de antes desta configuracao existir: zero regressao, e o
  default nunca depende de o operador lembrar de fechar nada.
  Comparacao por **igualdade exata, case-insensitive**, nunca substring nem
  wildcard — mesma disciplina de `cli/lib/trusted-hosts.sh` e pelo mesmo motivo
  (CWE-290): sem ela, `painel.exemplo.com.evil.com` casaria uma entrada
  `painel.exemplo.com`. Dois testes cobrem a armadilha (sufixo e prefixo) e
  foram verificados por mutacao — trocando a igualdade por `includes()`, ambos
  reprovam.
  A mitigacao de DNS rebinding sobrevive ao opt-in: o hostname que o atacante
  faz resolver para loopback nao esta na lista do operador.
  > O opt-in **nao adiciona autenticacao**. O painel nao tem authn/authz
  > propria e faz bind fixo em `127.0.0.1` (FR-017); expor sem controle de
  > acesso na frente (proxy com auth, VPN, mTLS) publica rotas de **escrita**:
  > quem alcanca o dominio le a fila — que carrega contexto de execucao dos
  > agentes — e responde intervencoes, destravando o agente de outra pessoa.
- **Assimetria de desenho entre cliente e servidor.** O contrato ja previa
  deployment nao-loopback do lado CLIENTE (§11.5, opt-in
  `CSTK_PANEL_ALLOW_NONLOOPBACK`) mas nao do lado servidor, e a §11.2 diz
  `SHOULD` enquanto o codigo implementava `MUST` incondicional. As duas pontas
  agora tem a mesma forma de escape explicito.
- **Mensagem de erro citava a secao errada do contrato**: dizia `§11.4`
  (permissoes de arquivo do `bridge.db`) em vez de `§11.2` (guard de `Host`) —
  mandava um debugger futuro para o lugar errado.

## [10.2.0] - 2026-08-30

A Ponte humana: uma fila unica, cross-projeto, de tudo que qualquer sessao do
Claude Code parou para esperar. O agente pergunta pela tool MCP bloqueante
`ask_operator`, o operador responde no painel, e a sessao especifica que
perguntou e destravada. E a **primeira superficie de escrita** da historia do
painel — autorizada pela emenda 2.0.0 da sua constituicao, que redefiniu o
Principio I de "Read-Only Absoluto" para "Read-Only sobre o Corpus".

O escopo desta v1 e deliberadamente a superficie 1 (pergunta que nasce de uma
tool do `cstk-state`). O gate de `PreToolUse` e as elicitations levantadas por
outros servidores MCP ficam para depois.

### Added

- **Tool MCP `ask_operator`** (`mcp/state-server/src/tools/ask_operator.ts`), a
  9a `registerTool` do `cstk-state`. Bloqueante, com `kind` em
  `choice|confirm|text`, `default_value` obrigatorio e desfecho em
  `answered|declined|timeout|unavailable|failed`. Degradacao **nunca** e erro
  de tool (invariante C-1): retorna `outcome:"accepted"` com o desfecho dentro
  de `result`, e o `default_value` e gravado ANTES do retorno (C-4).
- **`ASK_MIN_TIMEOUT_MS = 60000`** (R-CLOCK-7), piso proprio desta superficie,
  separado do piso `5000` do `collect_optins`. A faixa valida segue **derivada
  nos dois extremos** (`[ASK_MIN_TIMEOUT_MS, client_timeout_ms - 60000]`),
  nenhum literal. Valor fora da faixa cai no default, nunca e clampado para a
  borda. Fecha o vetor em que um agente colhia `timeout` deterministicamente e
  auto-aplicava o proprio default com trilha indistinguivel de consulta humana.
- **Auditoria da janela efetiva** (R-AUDIT-1): `effective_timeout_ms` em
  `.operator_answers[]` e finding `ask-operator-short-window` no `review-task`,
  disparando na conjuncao `outcome=="timeout"` E janela `< 60000`.
- **`mcp/state-server/src/bridge/client.ts`** — unico arquivo do servidor MCP
  com `fetch()`, com mapper camelCase/snake_case e guard de loopback para
  `CSTK_PANEL_URL` (default `http://127.0.0.1:5173`, a porta que o operador de
  fato ve ao rodar `cstk serve`).
- **`bridge.db`** (`panel/apps/server/src/db/bridge.ts`), store proprio em
  conexao SEPARADA read-write. Nao e corpus: `knowledge.db` continua
  `mode=ro&immutable=1` e `open.ts` fica intocado.
- **4 rotas sob `/api/v1/bridge/*`** (`panel/apps/server/src/routes/bridge.ts`)
  — as unicas nao-`GET` do painel — com validacao Zod, idempotencia por
  invariante de banco (`changes===1`/`409`), CORS de escopo proprio e guards de
  `Content-Type` (415) e `Host` (400).
- **Tela `Intervencoes`** (`panel/apps/web/src/screens/Interventions.tsx`) com
  fila cross-projeto, composer por `kind` e estados de loading/vazio/erro/
  degradado. Atualiza por **polling** (`refetchInterval`), nunca SSE.
- **Persistencia em `.operator_answers[]`**, append-only, pela primitiva
  generica `state-rw.sh set` ja existente — **nenhum script POSIX novo, nenhuma
  dependencia nova**.
- **`cstk mcp install`** passa a escrever o par `timeout` (cliente) +
  `env.CSTK_CLIENT_TOOL_TIMEOUT_MS` (servidor) no `.mcp.json`, ambos a partir
  de **um unico valor-fonte** em `cli/lib/mcp.sh` — nao podem divergir por
  construcao (R-CLOCK-5). Novo override `--client-timeout-ms`.

### Changed

- **`panel/scripts/readonly-check.sh` reescrito**: saiu de "nenhum verbo de
  mutacao em lugar nenhum" — mais restritivo que a propria constituicao — para
  tres checagens que espelham as clausulas reais: verbos de mutacao em
  `db/queries/**`, unica conexao rw autorizada, unica rota nao-`GET`
  autorizada. Afrouxado no MESMO commit do primeiro codigo de `bridge/`, com
  teste automatizado (`readonly-check-bridge-commit.test.ts`) que falha se um
  refactor futuro separar os dois.
- **Cobertura da 9a tool nos tres sitios exigidos**: `_required` de
  `tests/test_orchestrator-allowlist-guard.sh` e a frontmatter dos dois
  orquestradores.

### Fixed

- **Colisao de CORS derrubava o servidor real no boot.** `routes/bridge.ts`
  registrava `@fastify/cors` em escopo aninhado, colidindo com o global:
  `FST_ERR_DEC_ALREADY_PRESENT('corsPreflightEnabled')`. Nenhum dos testes
  pegava — todos registravam as rotas isoladas. Corrigido com
  `hasRequestDecorator` + override por rota. Achado pelo cenario E2E contra
  servidor de verdade.
- **Resposta perdida em silencio.** O servidor cumpria a §3.1 devolvendo
  `200 + meta.degraded=true` quando `bridge.db` estava fora, mas o cliente web
  tratava qualquer `200` como sucesso: o operador respondia, **nao via erro**, a
  fila revalidava e nada era persistido — numa feature cujo proposito e
  destravar quem espera. `answerMutationFeedback()` passa a tratar o caso
  degradado com a mesma copy da leitura degradada da fila.
- **Handle de `bridge.db` vazava.** `openBridgeDb` abria o handle e so depois
  rodava pragmas/DDL; se algum lancasse, o `finally { db?.close(); }` do
  chamador era no-op. Pragmas/DDL agora rodam dentro de try/catch com
  `db.close()` antes de repropagar, e o `PRAGMA quick_check` foi adicionado.
  Corrige tambem a afirmacao PASS de `plan.md` sobre fechamento no `finally`.
- **Afirmacao caducada no contrato.** A R-TEXT-3 citava, como `[VERIFICADO]`,
  que `secrets-filter.sh` deixava `password=hunter2` passar em claro e que
  blocos PEM atravessavam intactos. Medido de novo: da `password=[REDACTED]` e
  `[REDACTED-PEM-BLOCK]` (a issue #169 fechou isso na v9.4.0). As tres defesas
  seguem obrigatorias — mudou o motivo, nao o requisito.

## [10.1.0] - 2026-08-29

O gate de MUST do `converge` lia **zero regras** em constituicoes escritas no
formato que a propria skill `constitution` produz — `MUST` como verbo no meio
da frase (prosa RFC 2119) — e ainda assim reportava o gate como satisfeito.
Principios cujo heading nao carrega `(NON-NEGOTIABLE)` sumiam inteiros da
verificacao. E a mesma classe da #171 e da #162: **ausencia aparecendo como
sucesso**. Agora cobertura zero e um achado acionavel, e as constituicoes novas
ja nascem no formato que o gate reconhece.

### Fixed

- **`converge` recusa cobertura de MUST zerada (issue #173).** Quando a
  constituicao do projeto-alvo contem a palavra `MUST` mas o parser nao
  reconhece **nenhuma** linha de regra, `extract-must.sh --coverage` passa a
  emitir uma 6a linha `cobertura de MUST: zero-reconhecida` e sair com
  `exit 3`. A `converge/SKILL.md` converte esse sinal num achado estruturado
  `contradicts` de severidade **HIGH** (`severity.sh --type contradicts
  --priority P1 --must-violated false`), que conta nas pendencias acionaveis —
  o resultado "convergido, sem pendencias" deixa de ser possivel enquanto a
  condicao persistir. `severity.sh` e `converge-status.sh` ficaram intocados.
- **Fail-open silencioso em contador nao-numerico.** Se `grep` falhasse por
  erro de I/O, os contadores `N`/`M` ficavam vazios e `[ "" -gt 0 ]` avaliava
  como falso sem abortar, produzindo veredito sem base. `extract-must.sh` ganha
  guarda de integridade numerica que emite diagnostico em stderr e sai
  `exit 1`. Achado do `owasp-security` incorporado ao contrato antes de existir
  codigo.

### Added

- **Skill `constitution` emite formato marcado.** `constitution/SKILL.md` passa
  a apresentar a linha rotulada (`**MUST:**`) como forma esperada de escrever
  uma obrigacao, com contra-exemplo explicito da armadilha do blockquote; o
  texto-semente do principio-base de Veracidade de Dados foi migrado de
  blockquote para bloco de codigo cercado, e `templates/constitution.md` ganhou
  o esqueleto `**MUST:**` sob cada principio. Constituicoes geradas a partir de
  agora ja passam no gate sem edicao manual.
- **5 cenarios de regressao** em `tests/test_extract-must.sh` cobrindo os tres
  ramos do veredito (`ok` / `zero-reconhecida` / `sem-must-declarado`), a
  preservacao byte-identica das 5 linhas anteriores do modo `--coverage` e a
  anti-regressao do texto-semente.

### Changed

- **`extract-must.sh --coverage` ganha `exit 3` como sinal de estado**, nao
  erro. Os exits `0`, `1` e `2` existentes permanecem inalterados e a saida
  anterior e preservada byte-a-byte — a mudanca e estritamente aditiva. A regra
  da ETAPA 3 da `converge/SKILL.md` passou de implicita a **allowlist** de 5
  ramos.

### Notas

- Constituicoes **ja ratificadas** nao sao migradas automaticamente: o efeito
  do formato marcado vale para geracoes e edicoes futuras. Constituicoes
  antigas escritas em prosa passam a ser **sinalizadas** pelo novo achado, mas
  a conversao continua sendo decisao humana.
- A sugestao 3 da issue #173 (parser aceitar prosa restrita a linha de bullet)
  ficou **fora de escopo** por decisao do operador.

## [10.0.0] - 2026-08-28

O painel deixou de ser um repositorio separado: `cstk-panel` foi absorvido em
`panel/`, com os 248 commits preservados. O motivo do MAJOR nao e a mudanca de
pasta — e uma ruptura de **distribuicao**. Quem ficar em `cstk <= 9.5.0`
congela no painel `0.34.1` **em silencio**: o `cstk serve --update` continua
retornando sucesso, porque a logica antiga procura o painel nas releases do
repositorio antigo. Nada no terminal avisa. Atualizar o toolkit e obrigatorio.

A correcao central estava a um passo de embarcar o artefato errado com selo de
verificado. O `serve.sh` escolhia **o primeiro** `.tar.gz` que tivesse um
`.sha256` irmao na release; como as releases do `cstk` ja publicavam
`cstk-<bare>.tar.gz` + `.sha256`, ele pegaria o tarball do TOOLKIT, o checksum
CONFERIRIA (o par esta correto — so e o pacote errado), o outcome sairia
`verified`, e `verified` nao escreve no enforcement-log. A falha so apareceria
depois, em "package.json ausente apos extracao": carimbo de integridade sobre o
payload errado, sem rastro. Reproduzido no ensaio real antes de corrigir.

### Added

- **Selecao de asset name-bound no `cstk serve`.** `EXPECTED = "cstk-panel-" +
  bare(tag_name) + ".tar.gz"`, comparado por **igualdade** de basename (apos
  strip de `?query`/`#fragment`), nunca por prefixo — prefixo faria
  `cstk-panel-docs-*.tar.gz` casar e o bug voltaria por outra porta. Sem
  candidato, cai no auto-tarball; "nao achei o do painel" nunca vira "entao
  levo esse outro".
- **Validacao de `tag_name` antes de qualquer derivacao**: `bare(tag_name)`
  deve casar `^[0-9A-Za-z][0-9A-Za-z.+-]*$`, fail-closed. Vem da rede e vira
  nome de caminho em dois lugares.
- **Validacao pre-extracao do tarball**: apos o checksum e antes do `tar -x`,
  rejeita caminho absoluto, componente `..`, symlink/hardlink, entrada de
  device e mais de um diretorio de topo.
- **`CSTK_PANEL_REPO`**, com validacao fail-closed e allowlist de host —
  corrige a assimetria com `CSTK_REPO` (`install.sh`/`self-update.sh` ja
  tinham escape; so o `serve` estava hardcoded).
- **`scripts/validate-panel-workspace-lockstep.sh`** (WL-1..WL-5), par
  simetrico do MP-5: trava os 4 `package.json` do painel e o lockfile entre si
  e contra a tag da release. Antes disto, o lockstep do painel era convencao
  manual — e convencao manual drifta em silencio ate a release.
- **`--canonical-project`** nos commands, preservando a identidade
  `cstk-panel` na knowledge.db para execucoes rodadas de `panel/`.
- Empacotamento do painel no `release.yml` (`git archive HEAD:panel`),
  publicado como `cstk-panel-<bare>.tar.gz` + `.sha256` na mesma release.

### Changed

- O `cstk serve` passa a buscar o painel nas releases do **`JotJunior/cstk`**.
- Versionamento unificado: painel e os 3 manifestos do toolkit em lockstep.
- Documentacao (`cli/README*`, `docs/cstk-serve*`, `serve --help`) atualizada.

### Fixed

- **Fixture `panel-fixture.tar.gz` com metadados AppleDouble.** O `bsdtar` do
  macOS OCULTA entradas `._*`; o GNU tar do CI as LISTA, e `._X` vira um
  segundo diretorio de topo. A suite passava 3582/3582 localmente e derrubaria
  35 cenarios na release. Achado pelo ensaio ponta-a-ponta — nenhum teste
  contra stub de `curl` alcancaria, porque o defeito estava no binario
  versionado, nao na logica.

### Notas de migracao

- **`cstk self-update` e obrigatorio.** Sem ele o painel para na `0.34.1` sem
  aviso.
- O repositorio `cstk-panel` **ainda nao foi arquivado** e a release-ponte
  **ainda nao foi publicada** — estao pendentes deliberadamente.

## [9.5.0] - 2026-08-27

O `cstk doctor` era cego para o escopo de PROJETO: definicoes instaladas em
`.claude/agents/` e `.claude/commands/` do projeto-alvo nunca eram comparadas
contra o catalogo, e o relatorio saia `[OK]` sobre o que jamais foi conferido.
Foi assim que uma copia local do `agente-00c-feature-orchestrator` (sem
nenhuma tool MCP) sombreou por semanas o orquestrador do catalogo com o
doctor reportando saude. Alem do fix, esta release estabelece a **declaracao
de cobertura** como formato da classe: quem afirma saude diz tambem o que
consultou, quanto achou e quanto de fato leu.

### Added

- **Secao `Shadowed Scope` no `cstk doctor`.** Le os registros de instalacao
  de escopo de projeto (`.claude/agents/.cstk-manifest` e
  `.claude/commands/.cstk-manifest` do CWD) e compara cada definicao contra o
  conteudo que o catalogo instalado tem HOJE — nao contra o hash que o proprio
  manifesto capturou no dia da instalacao (FR-002). Quatro veredictos
  distinguiveis: `shadowed` (divergente do catalogo), `shadow-current`
  (identico), `unmanaged-upstream` (sem correspondente no catalogo atual —
  removido/renomeado upstream, FR-010) e `indeterminate` (registro nao
  interpretavel). Nenhum deles e contabilizado como saudavel por ausencia de
  comparacao possivel.
- **Declaracao de cobertura (FR-006/007/008/009).** Toda inspecao passa a
  emitir quais fontes foram declaradas, quantas foram encontradas e quantas
  foram lidas com sucesso, mais, por fonte, `registros no arquivo: N
  interpretados: M nao interpretados: K` com o estado (`[absent]`,
  `[partial]`). Fonte lida so em parte marca o escopo como `[PARCIAL]`;
  ausencia total de manifesto sai como `[SEM-FONTE] ... nada foi comparado`,
  nunca como sucesso.
- **Nova lib `cli/lib/manifest-coverage.sh`** (`manifest_count_data_lines`,
  `manifest_count_recognized`, `manifest_within_cap`, `detect_schema_version`)
  e `tests/cstk/test_manifest-coverage.sh` (37 cenarios); `test_doctor.sh`
  passa a 47 cenarios.

### Fixed

- **Falso `[OK]` sobre escopo nunca comparado.** Uma definicao de projeto
  divergente do catalogo era reportada como saudavel; agora aparece como
  `shadowed`. Copia local SEM registro de instalacao continua sendo conteudo
  legitimo nao-gerenciado e NAO e reportada como problema (FR-004/FR-005) —
  o objetivo e eliminar o falso relato de saude, nunca desencorajar a copia
  local. A secao e report-only: nao gateia o exit do `doctor`.
- **Numerador da cobertura nao mede mais o proprio parser.** O denominador
  conta linhas de dados do arquivo (`manifest_count_data_lines`) e o
  numerador e incrementado pelo laco que de fato classifica, uma vez por
  veredito produzido — nunca por uma segunda passada de validacao com o mesmo
  criterio, que daria 100% de cobertura por construcao (research.md D6,
  vigente). Alterar o classificador muda o numerador por construcao, e os
  testes que forcam divergencia entre os dois contadores stubam o
  classificador, nao o validador (`tests/cstk/test_doctor.sh:905` e `:1128`).

## [9.4.0] - 2026-08-27

Fecha quatro issues de "o dado esta ao alcance e o mecanismo nao o usa":
telemetria anulada pelos proprios lancadores do cstk (#168), segredo curto e
bloco PEM passando pelo scrub (#169), eixo estrutural fora do enum aceito em
silencio (#170) e o gate de convergencia lendo 0 de 13 regras MUST e
reportando sucesso (#171).

### Fixed

- **#168 — lancadores do cstk anulavam a propria telemetria.** O opt-in que
  `cstk install` oferece e uma FUNCAO de shell `claude()` no rc do operador.
  Os lancadores chamavam o BINARIO via `exec claude`, e `exec` nunca resolve
  funcao de shell — pior, rodam em `sh` nao-interativo, onde o rc sequer e
  lido. Resultado medido: toda execucao iniciada por `cstk session start
  --claude`, `cstk 00c` ou pela leva paralela do roadmap subia SEM
  telemetria, com `otel_usage` null em todas as ondas e CUSTO/TOKENS como
  `—` no painel, mesmo com os 4 hooks corretamente provisionados. Agora os
  tres lancadores resolvem a porta e exportam as variaveis por conta
  propria, sem depender de rc, shell ou tmux — e isso vale igual para quem
  instala pelo plugin nativo, que nao provisiona wrapper nenhum. Nova lib
  `cli/lib/telemetry-env.sh` (runtime do binario) para `session start
  --claude` e `cstk 00c`; `parallel-launch.sh emit` prefixa a composicao com
  `env CLAUDE_CODE_ENABLE_TELEMETRY=1 ... CSTK_OTEL_ENDPOINT=...` usando UMA
  porta por filha. Escolha explicita do operador vence sempre:
  `CSTK_TELEMETRY_AUTO=0` desliga, e `CSTK_OTEL_ENDPOINT` ou
  `CLAUDE_CODE_ENABLE_TELEMETRY` ja definidos no ambiente inibem a injecao —
  exceto na leva paralela, onde o endpoint do ambiente e o da COORDENADORA e
  herda-lo colocaria a filha na porta da mae.
- **#169 — `secrets-filter.sh scrub` deixava passar segredo curto e bloco
  PEM.** `password=hunter2` (7 chars) escapava do limiar `{20,}` da regra
  generica e saia em claro; bloco PEM inteiro nao tinha regra alguma (o
  corpo base64 nao tem palavra-chave proxima). Nova regra de bloco PEM
  (deteccao estrita RFC 7468 — marcador sozinho na linha, para uma mencao em
  prosa nao engolir o arquivo) e nova regra de limiar `{4,}` restrita a
  palavras-chave de ALTA confianca (`password`, `api_key`, `private_key`,
  `client_secret`, `*_token`, ...). O `{20,}` original fica intacto para as
  genericas (`key`, `token`, `auth`, `pwd`): baixar o limiar para todas
  trocaria vazamento por ruido, e `PWD=/algum/caminho` num dump de ambiente
  viraria `[REDACTED]`. O cabecalho do script passa a declarar que a
  cobertura e PISO, nao garantia — "passou pelo scrub" nunca significa "nao
  contem segredo".
- **#170 — `bloqueios.sh register` aceitava `axis:` fora do enum.** O
  register validava so o PREFIXO de `--chave-assunto`; o consumidor do
  vinculo de consentimento (`report.sh`) casa contra o enum COMPLETO
  iterando `structural-axis-map.txt`. `axis:<qualquer-coisa>` passava limpo
  e nunca casava: bloqueio, resposta e decisao existiam sem nada os ligar de
  forma verificavel — buraco silencioso na trilha de auditoria, nao falha.
  Agora o sufixo de `axis:` e validado contra o mapa (exit 2, citando os
  eixos validos lidos do proprio arquivo). `briefing-item:` segue com sufixo
  aberto por desenho, e `list --chave-assunto` segue sem validar (e query,
  nao registro).
- **#171 — `converge` reportava sucesso lendo 0 de 13 regras MUST.**
  `extract-must.sh` reconhecia UMA convencao de marcacao (`**MUST:**`).
  Contra uma `constitution.md` em bullet (`- MUST:`), formato igualmente
  valido, lia zero regras — e o unico principio emitido entrava pelo rotulo
  `(NON-NEGOTIABLE)` do heading, sem nenhuma regra lida. O parser agora
  aceita as formas em bullet (`- MUST:`, `- **MUST:**`, `* MUST NOT:`, com
  indentacao opcional), exigindo os dois-pontos para nao capturar `MUST` em
  prosa corrida.

### Added

- `extract-must.sh --constitution <f> --coverage` — relatorio honesto de
  cobertura do gate (#171): fontes lidas, contagem INDEPENDENTE da palavra
  `MUST`, linhas reconhecidas pelo parser, principios emitidos e quantos
  vieram so do rotulo do heading. A contagem independente usa gramatica
  deliberadamente diferente da do parser: se compartilhasse, a metrica seria
  autoconfirmatoria e voltaria a reportar 100%. Emite aviso em stderr quando
  o arquivo fala de `MUST` e o parser reconhece zero regras. A skill
  `converge` passa a exigir as DUAS invocacoes e proibe reportar o gate como
  satisfeito quando a cobertura e zero.
- `CSTK_TELEMETRY_AUTO=0` — kill switch da injecao automatica de telemetria
  nos lancadores (#168). Documentado em `cstk help telemetry`.
- Gate de paridade estendido (`tests/cstk/test_cstk-main.sh`): o conjunto de
  variaveis de telemetria precisa ser identico entre o snippet canonico e os
  tres lancadores, e um `exec claude` cru reintroduzido em `session.sh` ou
  `00c-bootstrap.sh` reprova a suite — a regressao de #168 nao volta calada.

## [9.3.0] - 2026-08-26

Corrige o lancamento das sessoes-filha da leva paralela do roadmap. O
`parallel-launch.sh emit` compunha `/feature-00c <SHORT>`, mas o contrato
REAL do command sao DOIS posicionais — `"<descricao>" [<short-name>]`
(`plugins/cstk/commands/feature-00c.md:113-115`). A filha lia o short-name
como DESCRICAO e re-derivava um short-name novo pelo `specify`, que podia
divergir da worktree/branch ja criada por `cstk session start <SHORT>` e do
`feature=<short>` da notificacao de volta. Na mesma release, o wrapper tmux
passa a ser SEMPRE `split-window` (pane irmao no window da coordenadora) em
vez de `new-window`.

### Changed

- **BREAKING para quem consome a saida do `emit` (a prosa do proprio
  toolkit): prompt da filha agora e `/feature-00c "<DESCRICAO>" <SHORT>`.**
  O short-name POSICIONAL pina a feature — nada mais e re-derivado, e o
  short-name lancado passa a ser o mesmo da worktree, da branch e do
  `feature=<short>` da notificacao (novo INV-9 do contrato). A descricao
  entra sempre entre aspas duplas, dentro de um envelope de aspas simples.
- **Wrapper tmux: `split-window`, nunca `new-window`.** Cada filha abre
  como pane irmao no MESMO window da coordenadora, mantendo a leva inteira
  visivel de uma vez. Consequencia verificada em `tmux list-commands`
  (3.5a): `split-window` **nao tem `-n`**, entao o `-n "<SHORT>"` saiu da
  composicao e a identificacao da filha passa a ser exclusivamente
  `claude --name "cstk-feature/<SHORT>"` + o `pane_id` devolvido por
  `-P -F '#{pane_id}'`.
- **Kill switch de uma filha: `tmux kill-pane -t <pane_id>`** (antes
  `tmux kill-window`), atualizado em `agente-00c.md` §6.bis, `docs/
  agente-00c.md` (+ pt-BR), contrato §8.bis e no ensaio
  `tests/eval/rehearsal_roadmap-wave.sh`. `cstk session end <short>`
  continua sendo a outra metade (nunca `git worktree remove` cru).

### Added

- **`emit --description TEXT`** — descricao explicita da feature, pareada
  com o `--feature` IMEDIATAMENTE anterior; vence o roadmap. Sem um
  `--feature` antes => exit `2`.
- **`emit --roadmap PATH`** — de onde extrair o paragrafo `**Descricao**:`
  da entrada `### N. <SHORT>` quando `--description` nao foi informado.
  Default `<repo>/docs/roadmap.md`; `/roadmap-wave` repassa o proprio
  `--roadmap` tambem ao `emit`. Arquivo ausente ou entrada sem o campo =>
  fallback para o proprio short-name com aviso em stderr, NUNCA erro
  (best-effort, mesma politica do aviso de sobreposicao do
  `roadmap-frontier.sh`).
- **Sanitizacao da descricao (novo §4.1a do contrato + INV-10)**: prosa de
  roadmap e UNTRUSTED (`roadmap-prose-untrusted`) e `--description` pode vir
  de texto arbitrario, entao a descricao vira uma unica linha, perde
  caracteres de controle, aspa simples, aspa dupla, crase, `\`, `$`, `;`,
  `&`, `|`, `<`, `>`, `!`, `#`, tem espacos colapsados/aparados e e truncada
  a 300 chars ANTES de entrar na composicao. E a remocao das aspas que torna
  seguro o envelope de aspas simples.
- **Cobertura**: 10 cenarios novos em `tests/test_parallel-launch.sh`
  (descricao vinda do roadmap, precedencia do `--description`, pareamento
  com o `--feature` anterior, `--description` orfa => exit 2, fallback com
  aviso, roadmap inexistente nao aborta, truncamento em 300, 2 adversariais
  de injecao). O stub de `claude` do e2e `tests/test_e2e_roadmap_wave.sh`
  agora EXIGE o formato novo (`exit 64` no formato antigo — regressao para
  `/feature-00c <short>` quebra o e2e), e o cenario de tmux real valida pane
  irmao + `kill-pane` + assert de que nenhum window novo e criado.

## [9.2.3] - 2026-08-26

Fecha duas issues de **diagnostico e documentacao enganosos** — nenhuma das
duas quebrava codigo, as duas faziam o toolkit afirmar "ok" para um estado
que nao era ok. Mesma classe da 3a coluna do `guard-hooks-status.sh`
(hook stale reportado como "3/3 ativos" com `tool_calls` zerado por 15
ondas): ausencia tem que aparecer como ausencia, nunca como zero fabricado
nem como "configurado".

### Fixed

- **Issue #162 — captura de consumo avulso inerte reportada como
  `current`.** O `posttooluse-loose-usage.sh` gateia duro em
  `CSTK_OTEL_ENDPOINT` (Passo 1) e sai `0` mudo sem ela; o
  `guard-hooks-status.sh --include-loose-usage` respondia
  `present registered current` para um hook que capturava ZERO, e a doc
  afirmava o contrario ("no second toggle" / "sem um segundo toggle").
  Assimetria que fazia o setup pela metade passar despercebido: o caminho de
  custo por onda (`otel-usage.sh`) cai no default
  `http://127.0.0.1:9464/metrics` e continua medindo, entao o painel dava a
  impressao de telemetria configurada.
  - **Diagnostico**: a linha de `posttooluse-loose-usage.sh` ganhou uma 5a
    coluna TSV de GATE — `endpoint-set` | `endpoint-unset` — mais aviso em
    stderr quando o hook esta present+registered e ainda assim capturaria
    nada. Nao afeta o exit code (hook opt-in, ausencia nunca e anomalia) nem
    a saida sem a flag. Os tokens sao OBSERVACAO, nao veredito: o ambiente
    que decide o gate e o do processo `claude`, e nao necessariamente o da
    invocacao do diagnostico — rodado de um terminal comum com o wrapper
    `claude()` instalado, `endpoint-unset` e honesto sobre aquele terminal,
    e o stderr diz exatamente isso.
  - **Divergencia pre-existente contrato-vs-codigo, corrigida no mesmo
    ponto**: o cabecalho do `guard-hooks-status.sh` ja afirmava que a linha
    de loose-usage "NUNCA ganha a 5a coluna mesmo com
    `--verify-registration`", mas o codigo emitia
    `canonical`/`divergent` ali quando as duas flags eram combinadas. Caminho
    na pratica morto — as duas flags nunca sao combinadas (achado SEC-03,
    gateado por teste) e o unico consumidor (`cli/lib/setup.sh`) le so as
    colunas 2..4 — mas era o contrato mentindo sobre o codigo. Agora a 5a
    posicao dessa linha e, e so e, a dimensao de gate.
  - **`cstk setup`**: `loose_usage_status` ganhou o valor `configured-inert`
    para esse estado. Runtime antigo (4 colunas, 5a vazia) preserva
    `configured` — o gate fica desconhecido, jamais fabricado.
  - **Doc**: `docs/cstk-usage.md`/`.pt-BR.md` perderam a afirmacao "no
    second toggle" e ganharam uma secao Requisitos listando as DUAS
    condicoes (hook instalado + `CSTK_OTEL_ENDPOINT` no ambiente do processo
    `claude`), o motivo de o gate ser deliberado, a assimetria com o caminho
    de onda e como conferir se a captura esta armada. Nos READMEs, o wrapper
    `claude()` deixou de ser apresentado so como conveniencia para
    multi-processo e passou a constar como requisito duro do loose-usage.
    Mesmo aviso no `--help` de `cstk hooks install`.
- **Issue #163 — a dica de `.git/info/exclude` nao cobria o `.bak` que o
  proprio comando cria.** Seguindo a dica ao pe da letra, o
  `.claude/settings.local.json.bak` gerado pelo merge do snippet aparecia no
  `git status` do cliente e entrava num `git add -A` distraido — exatamente o
  que a #135 quis eliminar. A dica passou a incluir `.claude/*.bak` e
  `.claude/*.bak-pre-dedup` (este ultimo cobre o backup do dedup do
  `--remove-classic`, que o glob `.bak` nao casa), com a explicacao de que os
  backups sao do proprio fluxo. Corrigido nos tres sitios: `--help` de
  `cstk hooks install` (`cli/lib/hooks.sh`), `README.md` e `README.pt-BR.md`.

### Tests

- `tests/test_guard-hooks-status.sh`: 4 cenarios novos de gate
  (`endpoint-unset` avisa, `endpoint-set` silencioso, `--quiet` suprime o
  aviso mas nunca a coluna, `--verify-registration` nao transforma a 5a
  coluna da linha loose em `canonical`/`divergent`). O helper `_ghs` passou a
  pinar `CSTK_OTEL_ENDPOINT` vazia — sem isso os cenarios ficariam verdes na
  maquina sem o wrapper e vermelhos na maquina com ele.
- `tests/cstk/test_setup.sh`: 3 cenarios novos (`configured-inert`,
  `configured` com a variavel setada, e runtime antigo sem a coluna
  preservando `configured`).

## [9.2.2] - 2026-08-25

Corrige o `cstk session pr` e o `commit-mode.sh finalize`, que montavam um
`gh pr create` sem titulo nem corpo e por isso falhavam de forma
nao-interativa DEPOIS de ja terem empurrado a branch — o operador ficava com
push feito e PR nao criado, vendo apenas o help do `gh`. Defeito observado ao
abrir o PR #158 desta mesma linha de trabalho.

### Fixed

- **`cstk session pr`: `--fill` de fallback no `gh pr create`.** O
  `gh pr create` nao-interativo exige titulo E corpo; `_session_pr`
  (`cli/lib/session.sh`) montava apenas `--base`/`--head` e so acrescentava
  `--title`/`--body` quando o operador os passava. Regra do `gh` medida
  empiricamente na versao 2.67.0, usando `--head` de branch inexistente para
  isolar a validacao de flags de qualquer operacao git: sem flags e com
  `--title` sozinho o `gh` responde o mesmo FlagError ("must provide
  `--title` and `--body` (or `--fill` or `fill-first` or `--fillverbose`)
  when not running interactively"); `--fill` e aceito e combina com
  `--title`, `--body` e `--draft`. O gatilho do fallback e, portanto,
  "faltou titulo OU corpo" — nao "faltaram os dois".
- **`commit-mode.sh finalize`: mesmo buraco no gatilho da sug-007.** O
  `--fill` ja existia ali, mas so era injetado quando titulo E corpo
  faltavam (`||`), entao `finalize --title X` sem `--body` reproduzia
  exatamente o defeito que a sug-007 deveria ter fechado. Corrigido na mesma
  release: corrigir so o sitio observado repetiria a licao da #157.
- **Aborto silencioso da classe da issue #139 no mesmo bloco.** Em
  `commit-mode.sh`, `[ -n "$_body" ] && _gh_args=...` era o ULTIMO comando de
  um ramo do `if`: com corpo vazio o teste falso virava exit 1 do `if` e, sob
  o `set -eu` do script, abortava o `finalize`. Reescrito com blocos `if`
  explicitos, sem `&&` terminal.

### Added

- **5 cenarios de regressao** — 4 em `tests/cstk/test_session.sh` (sem flags,
  so `--title`, so `--body`, e o contrato negativo de que titulo + corpo NAO
  injeta `--fill`) e 1 em `tests/test_commit-mode.sh` (`finalize --title` sem
  `--body`). Os stubs de `gh` APLICAM a regra de flags do gh 2.67.0 em vez de
  apenas gravar argv, entao falham pre-fix pelo mesmo motivo que o `gh` real
  falhava. Mutation test executado: revertendo o fix, 4 dos 5 falham (o 5o e
  o contrato negativo, inalterado por desenho).

## [9.2.1] - 2026-08-25

Corrige dois bugs abertos automaticamente pelo agente-00C rodando em
Windows/Git-Bash, ambos impeditivos e sem workaround dentro dos limites das
proprias skills. Em cada um, o defeito real era mais amplo do que o relato:
`validate.sh` tinha um segundo bug de contagem escondido atras do primeiro,
e o `case` de SO do sha256 estava replicado em quatro sitios, nao um.

### Fixed

- **`validate-docs-rendered`: `subgraph`...`end` nao e mais contado como
  `end` orfao (#156).** A checagem 1b de
  `plugins/cstk/skills/validate-docs-rendered/scripts/validate.sh` roda para
  TODO bloco ` ```mermaid `, nao so para `sequenceDiagram`, mas so
  reconhecia `alt|loop|par|opt|critical|rect` como abridores enquanto
  contava qualquer `end` isolado como fechador — um flowchart com N
  subgraphs validos reportava "0 abertos, N fechados" e bloqueava o
  documento com ERRO falso (exit 1). Medido em docs deste proprio
  repositorio, que a propria skill rejeitava:
  `docs/fluxo-orquestradores-00c.md` (2 falsos), `CONTRIBUTING.md` (1) e
  `CONTRIBUTING.pt-BR.md` (1) — os tres passam a sair exit 0.
- **Contagem de blocos mermaid passa a ser linha-a-linha (#156).** O idioma
  anterior `gsub(/(^|\n)...(\n|$)/)` consumia o `\n` terminal do match, e
  `^` em awk casa inicio da STRING e nao de linha — entao linhas ADJACENTES
  eram contadas uma unica vez (medido: `end\n  end` contava 1). Esse segundo
  defeito subcontava o `end` de `subgraph` ANINHADO, e teria mantido o
  falso-positivo mesmo apos incluir `subgraph` na lista de abridores.
  `else` e `and` seguem deliberadamente fora da lista: sao continuacoes, nao
  abrem novo `end`.
- **sha256 volta a funcionar em Windows/Git-Bash (#157).** O `case
  "$(uname -s)"` dos helpers de digest so reconhecia `Linux|Darwin`; sob
  `MINGW64_NT-*` caia no ramo `*)` e abortava, mesmo com `sha256sum`
  presente e funcional em `/usr/bin`. Ramo `Linux|MINGW*|MSYS*|CYGWIN*`
  adicionado nos QUATRO sitios afetados:
  `converge/scripts/converge-status.sh` (`_cs_tasks_digest`),
  `converge/scripts/converge-tasks.sh` (`_ct_sha256_12`) e
  `agente-00c-runtime/scripts/_hash.sh` (`_hash_sha256_file` e
  `_hash_sha256_stdin`). A issue citava apenas o primeiro, mas `_hash.sh`
  esta no caminho de TODO write de state 00c — corrigir so o sitio relatado
  faria a onda travar um passo adiante. O fail-closed do ramo `*)` foi
  PRESERVADO: SO genuinamente desconhecido continua falhando com "SO nao
  suportado para sha256", sem degradacao silenciosa por `command -v`.

### Added

- **12 cenarios de regressao** nos testes ja existentes: 5 em
  `tests/test_validate.sh` (subgraphs irmaos, aninhado e sem titulo; mais
  dois contratos negativos garantindo que desbalanco real de `subgraph` e de
  `alt` continua ERRO) e 7 em `tests/test__hash.sh`,
  `tests/test_converge-status.sh` e `tests/test_converge-tasks.sh`, que
  shadowam `uname` via stub no PATH para exercitar MINGW/MSYS/CYGWIN e
  confirmar que `Plan9` continua falhando. Mutation test executado:
  revertendo os fixes, os 12 cenarios falham.

## [9.2.0] - 2026-08-25

Harness e2e em 3 camadas para a orquestracao paralela (roadmap-wave /
roadmap-parallel-launch / cstk-session): a corrente inteira — fronteira →
emit → session start → filha na worktree → notificacao → session end →
fronteira recalculada — so tinha cobertura elo a elo. Release de tooling
de testes (precedente v4.1.0): nada muda no tarball de catalogo instalado.

### Added

- **Camada B — `tests/test_e2e_roadmap_wave.sh` (gateante, interno).** E2e
  deterministico da cadeia completa da leva paralela: executa as linhas de
  `parallel-launch.sh emit` tal-e-qual impressas (`cstk session start`
  real), filha simulada por stub de `claude` que dirige o `state-rw.sh
  init` REAL (modo-feature) na worktree, parse fail-closed da notificacao
  `[cstk-parallel]` (inclusive forjada), merge + `cstk session end`
  preservando o state 00c no checkout principal e fronteira recalculada
  desbloqueando a entrada dependente. Cobre a guarda TOCTOU (re-emit
  bloqueado com auditoria no enforcement-log), a exclusao de worktrees
  ativas (FR-011) e um cenario com tmux REAL em socket privado (`-L` +
  `-f /dev/null`) validando janela nomeada + kill switch. Verde sob `sh`
  e `dash`; registrado em `run.sh::_is_internal_test`.
- **Camada C — `tests/eval/eval_roadmap-wave-frontier.sh` (fora do
  gate).** Eval de obediencia headless do `/roadmap-wave`, validado com
  execucoes reais (`conforme`): (A) sem `--yes`/operador obedece o
  fail-safe FR-014 (nada lancado, nenhum estado 00c, fim silencioso);
  (B) com `--yes` e fronteira vazia roda `roadmap-frontier.sh` de verdade
  e reporta o vazio com motivo — probe do calculo real sem risco de
  lancar sessao. A primeira versao do eval assertava report de fronteira
  no cenario (A); a execucao real mostrou que a prosa manda encerrar em
  silencio ANTES de calcular — o assert e que estava errado.
- **Camada D — `tests/eval/rehearsal_roadmap-wave.sh` (supervisionado).**
  Runbook executavel do ensaio com filhas reais (tmux + `claude` rodando
  `/feature-00c`): `setup` monta o projeto de brinquedo (2 features
  triviais) e imprime os passos do operador; `status` da o snapshot
  mecanico mid-flight; `verify` faz as assercoes finais (worktrees
  zeradas, branches removidas, roadmap 100% concluido, state 00c de cada
  feature preservado, main limpa). Rodar 1x por release que toque
  orquestracao paralela.

### Changed

- **`tests/eval/README.md`** ganha a tabela do novo eval e a secao
  "Ensaio geral supervisionado (`rehearsal_*`)"; **`tests/README.md`**
  registra `test_e2e_roadmap_wave.sh` (~6s) entre os candidatos no limiar
  da allowlist de lentos.

## [9.1.0] - 2026-08-24

Fecha o vazamento silencioso de state no fechamento de worktrees de leva
paralela (modo roadmap): `.claude/` é gitignored, então o `state.db`/
`state.json` da execução filha nunca chega à branch principal pelo merge do
PR — e o `cstk session end` destruía esses artefatos sem aviso, invisíveis
aos guards de dirty/unpushed.

### Added

- **`cstk session end` preserva artefatos 00c antes de remover a worktree.**
  Copia `.claude/feature-00c-state/<short>/` (granularidade por feature,
  incluindo `state.db`/`state.json`, rounds e backups) e os itens de
  `_CSTK_SESSION_STATE_ARTIFACTS` (`agente-00c-state`, `agente-00c-archive`,
  `agente-00c-report.md`, `agente-00c-suggestions.md`,
  `enforcement-log.jsonl`) para o `.claude/` do checkout principal ANTES do
  `git worktree remove`. Colisão nunca sobrescreve: a cópia vai para
  `.claude/session-state-backup/<sessão>/<relpath>`. Falha de cópia bloqueia
  a remoção (fail-closed) — worktree residual é recuperável, state deletado
  não. Helpers `_session_preserve_state`/`_session_preserve_one` em
  `cli/lib/session.sh`; 3 cenários novos em `tests/cstk/test_session.sh`.
- **Flag `--discard-state` no `session end`.** Única forma de remover a
  worktree descartando os artefatos 00c (aviso explícito em stderr);
  `--force` continua pulando só os prompts, nunca a preservação.

### Changed

- **`session start` deixa de copiar `feature-00c-state` para a worktree.**
  `feature-00c-state` entra em `_CSTK_SESSION_CLAUDE_EXCLUDES` (8 → 9
  exclusões): state de execução é per-worktree; copiar states do checkout
  principal para a sessão confundia a precedência do pretooluse-guard e
  gerava colisão artificial na preservação do `end`.
- **Prosa do modo roadmap (`agente-00c.md` §6.bis + `docs/agente-00c.md`)**
  documenta que worktrees de leva paralela fecham SEMPRE via `cstk session
  end` (nunca `git worktree remove` cru), explicitando a preservação de
  state e o `--discard-state`.

## [9.0.0] - 2026-08-22

Feature `pipeline-converge`: a skill `converge` deixa de ser um gate
incondicional isolado entre `execute-task` e `review-task` e passa a ser
**etapa regular da pipeline SDD oficial** (`_PL_STAGES_LIST`, `pipeline.sh`),
de 10 para 11 etapas. **BREAKING** para qualquer consumidor (script, doc,
integração externa) que hardcode a contagem/sequência antiga de 10 etapas —
revoga explicitamente a Decision 5 da feature `skill-converge`, que mantinha
`converge` fora de `_PL_STAGES_LIST`.

### Changed

- **`pipeline.sh`: `_PL_STAGES_LIST` ganha `converge`** entre `execute-task`
  e `review-task` (10 → 11 etapas canônicas). `next-stage`/`prev-stage`/
  `stages`/`detect-completion` continuam funcionando sem lógica nova —
  `converge` passa pelo mesmo mecanismo genérico das demais etapas.
- **Orquestradores (`agente-00c-orchestrator.md` /
  `agente-00c-feature-orchestrator.md`): `converge` vira etapa regular do
  Loop principal.** Removido o bloco de prosa "Gate incondicional
  `convergence`" — a etapa agora é registrada com o mesmo nível de
  auditoria/rastreabilidade das demais (`state-decisions.sh register` +
  `state-ondas.sh record-skill`). `state-ondas.sh end --advance` avança
  automaticamente de `execute-task` para `converge` via `pipeline.sh
  next-stage`, sem lógica especial.
- **`skill converge` ganha modo autônomo + provenance.** Ao rodar sob
  `AGENTE_00C_STATE_DIR` (orquestradores autônomos), a skill se
  auto-registra (two-step Decisão + `record-skill`) na sua ETAPA 7/8, sem
  exigir que o orquestrador repita o registro.
- **`execute-task`/`review-task`: soft gate de convergência (não-bloqueante).**
  `review-task` reporta finding `converge-pending` quando há divergência
  não-reconciliada, sem nunca travar a conclusão do relatório; aceite de
  risco explícito libera a revisão e caduca quando o `tasks-digest` diverge
  após edição do backlog.
- **`phase-model-map.txt`: `converge|profunda|opus`** — mesmo piso de
  `analyze`/`plan`/`constitution` (leitura semântica de código +
  classificação de divergência é carga equivalente).
- **`commit-mode.sh`/`show-tip.sh` reconhecem `converge` explicitamente**
  (scope de commit `docs(converge): ...`, dica de fase, `--help`).
- **Documentação da sequência oficial atualizada em todos os pontos**
  (`docs/sdd-pipeline.md`, `docs/agente-00c.md`, `docs/fluxo-orquestradores-00c.md`,
  `docs/cstk-panel/frontend-brief.md`, `docs-site/`, `README.md`,
  `CONTRIBUTING.md` — bilingues onde aplicável) — `converge` sai da seção
  "Complementary"/"Skills Complementares" e entra na sequência oficial do
  pipeline SDD.

### Fixed

- **Divergência pré-existente do `analyze` na documentação (achado, não
  nova decisão).** Vários pontos já descreviam `analyze` como etapa
  sequencial numerada, quando `_PL_STAGES_LIST` nunca o incluiu — normalizado
  para a representação de **cross-check read-only lateral** já adotada em
  `CONTRIBUTING.md` (`analyze -. read-only cross-check .-> specify`) em
  todos os pontos tocados por esta feature. Achado geral do `analyze` fora
  das superfícies tocadas (ex.: `cli/lib/install.sh`,
  `docs/01-briefing-discovery/briefing.md`, legado) permanece como
  divergência conhecida — fora do escopo desta feature reclassificá-lo
  (CHK024).

## [8.8.0] - 2026-08-21

Feature `round-scoped-backups` (issue #150): os snapshots de onda
(`backups/wave-NNN.json`) deixam de ser sobrescritos a cada `--reopen` — a
rotacao de round passa a preservar o diretorio `backups/` junto com o estado
transacional, dentro de `rounds/rNN/`.

### Fixed

- **`state-rounds.sh rotate` escopa `backups/` por round (issue #150).** O
  diretorio `backups/` agora entra no MESMO staging atomico do conjunto
  transacional e e movido para `rounds/rNN/backups/` no commit da rotacao —
  a numeracao de onda reiniciada pelo round novo nao colide mais com os
  snapshots do round anterior. `backups/` ausente ou vazio segue nao-bloqueante
  e o formato de saida `ROUND|...` e preservado.
- **`recover` tipo-consciente para diretorios.** Roll-forward/roll-back do
  journal (J4 admite a entrada `backups`) tratam diretorio inteiro; roll-back
  exige destino inexistente — sem isso, `mv` de diretorio sobre diretorio
  existente aninha silenciosamente (`backups/backups/`) com exit 0, corrompendo
  o state-dir (verificado empiricamente em Darwin).

### Added

- **Guardas G8/G9 na rotacao.** Re-assercao anti-TOCTOU/anti-symlink de
  `backups/` imediatamente antes do `mv` (G8) e `chmod 700` no `backups/` do
  staging (G9) — findings LOW do gate `owasp-security` incorporados.
- **Cobertura nova em `tests/test_state-rounds.sh`.** Cenarios T-17..T-28
  (happy path, nao-colisao pos-reopen, staging completo, journal, roll-back
  anti-aninhamento, purge restrito ao round corrente, list, POSIX/shellcheck)
  — suite do arquivo em 30 cenarios.

### Changed

- **Contrato `docs/specs/feature-reopen/contracts/state-rounds.md` emendado.**
  Round preservado passa a conter `state.db` (ou `state.json[.sha256]`) E
  `backups/`; a regra antiga "round contem so state.db" foi revogada de forma
  aditiva. `feature-00c-abort --purge-backups` permanece restrito ao `backups/`
  da execucao corrente — nunca toca rounds preservados.

## [8.7.0] - 2026-08-20

Feature `recall-ranking`: o `cstk recall` deixa de ranquear por bm25 puro e
passa a usar score composto (relevância léxica + autoridade por tipo +
recência), computado inteiramente na consulta — índice intocado, schema segue
15, sem migração. Inspirado no retrieval híbrido do projeto
`akitaonrails/ai-memory`; RRF/grafo de `[[links]]` ficou para feature futura
(`recall-hybrid-rrf`).

### Added

- **Score composto no `cstk recall` (busca e `--context`).** Ranking
  `bm25 - bônus_autoridade - bônus_recência` em `recall_mode_search` e
  `recall_mode_context` (`cli/lib/recall.sh`): autoridade por tipo em 3
  tiers (`decision`/`block` alta; `memory` intermediária — decisão do
  operador no block-001; `retro`/`skill` baixa) e desconto de recência por
  idade via `julianday(source_ts)`, com clamp `max(0.0, ...)` normativo
  contra `source_ts` no futuro (finding F2 do gate `owasp-security`).
- **Flag `--explain` no modo busca.** Uma linha extra por resultado
  detalhando os componentes do score (bm25, bônus de autoridade, desconto
  de recência, idade). Rejeitada no modo `--context` (bloco injetado em
  prompt permanece com formato/teto/rótulo UNTRUSTED inalterados — só a
  ordem dos achados muda).
- **22 cenários novos em `tests/cstk/test_recall.sh`** (`scenario_rk_*`),
  mapeando os 15 Scenarios do quickstart; fixtures de recência com
  `source_ts` relativos ao relógio real (decisão do operador no block-002:
  nenhuma env var de clock interpolada na SQL — superfície eliminada, não
  mitigada). Suite focada: PASS 184 / FAIL 0.

### Fixed

- **Locale pinado em `cli/lib/recall.sh`** (`LC_ALL=C`): printf de floats
  do score quebrava sob locale pt_BR — mesma classe do bug já corrigido em
  `usage.sh`.
- **Falha de consulta distinta de "nenhum resultado" (I-10).** Erro real de
  leitura do índice não se disfarça mais de resultado vazio no modo busca.

## [8.6.0] - 2026-08-20

Feature `structural-decision-human-gate` (issue #146): decisões de classe
**estrutural** (linguagem/runtime, stack, arquitetura, persistência, ambiente
de execução alvo, tier) deixam de ser elegíveis a resolução autônoma pelos
orquestradores — viram bloqueio humano, com consentimento **verificável**
(referência a um BloqueioHumano respondido sobre o mesmo assunto, nunca um
campo de texto livre). Caso real de origem: um feature-orchestrator escolheu
sozinho a stack de um projeto com `bloqueio-humano` entre as próprias opções
e o item marcado como impacto Alto no briefing. Pipeline SDD completa (12
ondas via `/feature-00c`, 1 bloqueio humano respondido `so-H2-ampliado`,
gates owasp/doc/convergence). Sem breaking; aditivo nos dois backends.

### Added

- **`state-decisions.sh register --classe estrutural|operacional [--eixo E]
  [--consentimento block-NNN]`** com as regras R1–R3/R6: `--classe`
  obrigatória quando as opções citam token da família
  `bloqueio-humano*`/`pause-humano` (R1); eixo validado contra a lista
  fechada de 6 eixos em `references/structural-axis-map.txt` — eixo
  desconhecido é rejeitado (R2); `estrutural` registrada por agente
  automático exige escolha = token de bloqueio + score 0, OU
  `--consentimento block-NNN` apontando um BloqueioHumano **respondido**
  cujo `subject_key` casa `axis:<eixo>` — consentimento de outro assunto é
  rejeitado (`consentimento-de-outro-assunto`, R6, validação com estado nos
  dois backends). Erros nomeados (`classe-obrigatoria`, `eixo-invalido`,
  `estrutural-exige-bloqueio`, …), nada gravado na rejeição.
- **DDL aditivo + `state-db-schema.sh ensure`**: colunas
  `decision.decision_class/structural_axis/human_consent_block_id` e
  `human_block.subject_key`; `ensure` idempotente, transacional, com
  retry/backoff sob concorrência (`duplicate column` tolerado como sucesso
  idempotente) — wired nos pontos de escrita, nunca no read path.
- **`bloqueios.sh register/list --chave-assunto`** (`briefing-item:<slug48+cksum>`
  / `axis:<eixo>`): âncora do consentimento e chave determinística de dedup
  do FR-008 ("item Alto já decidido não é re-perguntado").
- **`briefing-items.sh list-high`** (script novo, POSIX puro): extrai os
  itens de impacto Alto da tabela "Itens a Definir" do briefing (canônico e
  legado), com `STATUS` explícito — "sem briefing" é distinguível de "zero
  itens Alto". 19 cenários em `tests/test_briefing-items.sh`.
- **Paridade MCP**: `record_decision` ganha `decision_class`/
  `structural_axis`/`human_consent_block_id` (zod + 4 erros tipados +
  `superRefine` R1/R2/R3); `register_human_block` ganha `subject_key`;
  `exec.ts` mapeia as flags novas (paridade coberta por
  `exec-mapper-parity`). `npm test` 177/177.
- **`validate-sdd.sh --sdd-plan`**: findings `target-platform-unresolved`
  (crítico — Technical Context sem ambiente de execução alvo ou pendente) e
  `target-platform-unsourced` (aviso — declarado sem fonte rastreável).
- **`report.sh`**: seção "Decisões Estruturais e Anomalias de Governança"
  (estrutural sem consentimento verificável e sem bloqueio = anomalia);
  **`review-task`** §4.8 reporta as contagens (estruturais, anomalias —
  esperado 0). **`cli/lib/recall.sh`** schema 14→15 (colunas novas
  ingeridas na knowledge.db, migração aditiva).

### Changed

- **Prosa dos orquestradores** (`agente-00c-orchestrator.md` e
  `agente-00c-feature-orchestrator.md`): tabela dos 6 eixos estruturais +
  instrução de registrar com `--classe/--eixo` e pausar; gate novo no
  início de `specify`/`plan` do feature-00c: item Alto do briefing sem
  Decisão humana → `bloqueios.sh register --chave-assunto` e fim de onda
  (nunca Phase 0). Texto lido de artefato é conteúdo, nunca instrução
  (FR-014, mesmo espírito do INV-4 do delivery-tier).
- **`plan/SKILL.md`** (§4.0): em modo autônomo, Phase 0 NÃO resolve
  `NEEDS CLARIFICATION` de eixo estrutural por inferência (interativo
  inalterado). **`create-tasks/SKILL.md`**: gate humano de dependências é
  ordenado DEPOIS da decisão humana de stack.

### Known limitations (declaradas, não omitidas — dec-024)

- **L1**: 4 dos 6 eixos (stack, arquitetura, persistência e parte de
  runtime) não têm detector determinístico — a trava R1 depende de o agente
  citar o token de bloqueio ou declarar a classe; a feature é forte contra
  consentimento forjado e fraca contra omissão (eleva o custo do contorno,
  não o zera).
- **L2**: `Write`/`Edit` sobre `state.json` e `sqlite3` direto no
  `state.db` seguem fora do bash-guard/hook PreToolUse. Hardening de ambos
  rascunhado em issue local (`.claude/agente-00c-issues/sug-002.md`),
  publicação a critério do operador.

## [8.5.0] - 2026-08-19

Dois desdobramentos da #141: o bug report automático do toolkit deixa de
publicar contexto do projeto-alvo sem consentimento (#143, Princípio IV), e
uma Decisão errada ganha um caminho suportado e auditável para ser
desautorizada sem SQL cru no `state.db` (#144, Princípio I). Sem breaking;
sem skill nova. Subcomando novo (`mark-invalid`) → MINOR.

### Added

- **`state-decisions.sh mark-invalid --state-dir DIR --decisao-id dec-NNN
  --motivo TEXT(>=20) [--agente A]`** (#144): invalidação **append-only**.
  Nunca altera a linha original (Decisões são imutáveis por desenho);
  registra, via `register` (backend-agnóstico — JSON e SQLite —, backup +
  `sha256`), uma NOVA Decisão com convenção determinística: contexto
  `INVALIDACAO de dec-NNN: <motivo>`, opções `["manter-dec-NNN",
  "invalidar-dec-NNN"]`, escolha `invalidar-dec-NNN`, justificativa = motivo,
  `originating_artifact = dec-NNN`, score ausente (humano). Recusa com
  exit 1: Decisão inexistente, já invalidada, ou que é ela mesma uma
  invalidação (não se encadeia); motivo < 20 chars. Imprime o id da
  invalidação. É a alternativa menor da issue — o "amend" completo fica
  para quando houver demanda além do caso da #141.
- **`report.sh` (seção 3)** detecta o par (`originating_artifact == dec-NNN`
  ∧ `choice == invalidar-dec-NNN`) e renderiza a original com
  `— **INVALIDADA por dec-MMM**` no heading + blockquote com timestamp e
  motivo ("conteúdo histórico, NÃO decisão vigente"); a invalidação aparece
  como Decisão normal. `recall` a ingere como qualquer Decisão (sem schema
  novo).
- **`issue.sh create --draft FILE`** (#143): grava `Title: …` + corpo FINAL
  (secrets-filter aplicado; exatamente o que seria publicado) e NÃO toca o
  GitHub (sem dedup remoto; exit 0; imprime o path). É o único caminho que o
  orquestrador autônomo usa a partir desta release.
- **`issue.sh publish --from FILE [--state-dir DIR --suggestion-id SUG]
  [--env-file F] [--dry-run]`** (#143): ação do **operador** — lê o rascunho,
  re-aplica o secrets-filter (o arquivo pode ter sido editado à mão), dedup
  pelo hash embutido no título, labels, `suggestions.sh mark-issue` quando
  `--state-dir/--suggestion-id` forem passados. Rascunho sem `Title:` →
  exit 1.

### Changed

- **`issue.sh create` redige o corpo por default** (#143): descrição do
  projeto-alvo, ID da execução, trechos de Decisões e paths absolutos da
  máquina viram `(omitido — …)` / `<projeto-alvo>/…`; o prefixo `$HOME` do
  "Caminho instalado" vira `~`. O secrets-filter continua 2x (credenciais),
  mas ele nunca cobriu contexto de negócio nem paths — caso real: a #141
  precisou ser editada à mão DEPOIS de publicada.
  `--include-project-context` restaura o corpo completo (opt-in explícito do
  operador; o orquestrador nunca o passa).
- **Prosa dos orquestradores** (`agente-00c-orchestrator.md` passo 12;
  `agente-00c-feature-orchestrator.md` §Gh issue exclusivo — que ainda citava
  `--flavor feature-00c`, flag inexistente): sugestão `impeditiva` →
  `issue.sh create … --draft <PAP>/.claude/agente-00c-issues/<sug>.md`,
  Decisão informativa com o path e bloco "Rascunhos de issue aguardando o
  operador" no sumário; nunca `publish` nem `--include-project-context`.
  Tabelas de helpers atualizadas (`issue.sh create --draft/publish`,
  `state-decisions.sh … mark-invalid`).
- **`docs/agente-00c.md` / `.pt-BR.md`**: `gh` autenticado só é exigido de
  quem publica o bug report; o orquestrador apenas rascunha.

### Tests

- `tests/test_issue.sh`: 5 cenários novos (redação default; `--include-
  project-context`; `--draft` grava redigido e não chama `gh` — stub que
  falha se invocado; `publish --dry-run` lê rascunho e re-scruba token
  inserido à mão; rascunho inválido/sem `--from`). Os 2 cenários de leitor
  (pt-BR legado / SQLite) passam `--include-project-context` porque testam
  que o contexto flui pelo reader.
- `tests/test_state-decisions.sh`: 3 cenários (JSON: original intacta +
  convenção + `decisions_total`; recusas; SQLite: paridade + anti-mirror).
  `tests/test_report.sh`: 1 cenário (heading INVALIDADA + motivo; a
  invalidação não é marcada; relatório completo).

## [8.4.1] - 2026-08-19

Bugfix da issue #141 (aberta pelo próprio agente-00C): uma Decisão com
`options_considered` em forma estruturada truncava o relatório de auditoria
no meio, e o pipe da prosa escondia a falha. A causa raiz é nossa: o
`clarify-asker` emite `opcoes_recomendadas` como objetos `{rotulo,
descricao}` e o orquestrador passa isso verbatim em `--opcoes` — ou seja,
TODA Decisão do clarify autônomo quebrava o `report.sh generate`. Mesmo
defeito da #115, que foi corrigido só para os bloqueios. Sem breaking.

### Fixed

- **`report.sh` renderiza `options_considered` com string OU objeto**
  (`(rotulo) descricao`, mesmo tratamento já dado a `recommended_options`
  dos bloqueios). Antes: `jq: string and object cannot be added`, `generate`
  exit 5, `.md` só com as seções 1-3 e `validate` exit 1 (seções 4/5/6
  ausentes).
- **`state-decisions.sh register` valida a FORMA de cada item de
  `--opcoes`**: string não-vazia OU objeto com `rotulo`/`label` string
  não-vazia (o formato do clarify-asker). Número, `null`, array, string
  vazia ou objeto sem rótulo → exit 1 com mensagem clara, nada gravado.
  Deliberadamente NÃO rejeita objetos (item 1 da issue) — isso quebraria o
  clarify autônomo. `--referencias`: string não-vazia ou objeto não-vazio
  (o `report.sh` já renderiza os dois) → senão exit 2.
- **MCP `record_decision` em paridade** (`mcp/state-server/src/tools/
  record_decision.ts`): `options_considered` aceita `string |
  {rotulo|label, descricao?}`; objetos não participam da detecção de
  `CONSTITUTION_CONFLICT_SCORE` (as 3 opções canônicas são strings por
  protocolo). Contrato `contracts/mcp-tools.md` atualizado. 3 testes node
  novos (160/160).
- **Prosa do orquestrador (passo 12 de `agente-00c-orchestrator.md`)**:
  o relatório passa a ser gerado por `report.sh emit --flavor agente-00c`
  (secrets-filter interno e obrigatório; PROPAGA o exit do render; grava em
  `<SD>/../agente-00c-report.md`) em vez de `generate | secrets-filter.sh
  scrub > arquivo` — num pipe o exit é o do `scrub`, e foi assim que o
  `.md` truncado saiu com exit 0 até o `validate` reclamar. Verificado:
  `emit` com o `report.sh` antigo sai 5, não mascara.
- Testes: 2 cenários em `tests/test_report.sh` (`generate` e `emit` com
  opções-objeto → 6 seções + `validate` 0), 3 em
  `tests/test_state-decisions.sh` (objeto com rótulo aceito e preservado no
  state; formas inválidas rejeitadas sem gravar; referências). Todos falham
  sem o fix (mutation check).

Desdobramentos abertos como issues separadas: #143 (`issue.sh` publica
descrição do projeto-alvo/Decisões/paths sem consentimento — redação por
default + opt-in) e #144 (amend auditável de Decisão; hoje só SQL cru).

## [8.4.0] - 2026-08-19

Release de manutenção com uma feature pequena pedida por quem usa o cstk em
repositório de terceiro (issue #135) e dois fixes de "sucesso falso" — um
contrato `sempre exit 0` que vazava exit 1/3 (issue #139, aberta pelo
próprio agente-00C) e um `state-rw.sh set` que reportava `atualizado` sem
efeito observável sob SQLite (3 sugestões da knowledge.db reproduzidas).
Sem breaking; sem skill nova.

### Added

- **`cstk hooks install --local`** (#135): grava o REGISTRO dos hooks 00c em
  `.claude/settings.local.json` em vez de `.claude/settings.json`. Para
  repos em que o time versiona `settings.json` de propósito: o Claude Code
  SOMA hooks entre escopos e o arquivo local costuma estar gitignored, então
  os hooks disparam só para o operador e o arquivo do time fica byte a byte
  intacto (nem `settings.json.bak` é criado). Scripts continuam em
  `.claude/hooks/` (dica no help/README: `.git/info/exclude`). Idempotente
  como o fluxo padrão; `apply_guard_hooks()` ganha 5º argumento opcional
  (basename do arquivo de registro, validado — `settings.json` default,
  comportamento histórico intacto em `install.sh`/`setup.sh`).
- **Dedup entre os dois arquivos de registro**: registro em `settings.json`
  E `settings.local.json` = cada tool call contada em dobro. O arquivo
  recém-escrito vence e o outro é oferecido para remoção com as MESMAS
  guardas do dedup do plugin (`_hooks_dedup_classic` generalizada: só
  entradas do cstk, hooks de terceiros e demais chaves preservados, backup
  `.bak-pre-dedup`, prompt com TTY / `--remove-classic` sem prompt / sem TTY
  mantém e avisa). O ramo plugin-vence também limpa o arquivo local.
- **`cstk hooks status [--project-path PATH]`**: diagnóstico READ-ONLY (exit
  0 sempre; 2 em uso incorreto) que imprime, por hook 00c (3 obrigatórios +
  `posttooluse-loose-usage.sh` opt-in), se o script está em
  `.claude/hooks/` e em QUAL arquivo está o registro — `settings.json` |
  `settings.local.json` | `both` | `plugin` | `none` — com aviso de
  duplicidade e de ausência. Nasce porque `--local` cria um segundo lugar
  possível para o registro e o operador precisa enxergar onde ele está sem
  abrir JSON na mão.
- Testes: 12 cenários novos em `tests/cstk/test_hooks.sh` (com fixture de
  catálogo REAL — a sintética registra comandos `x`/`y`/`z` e não serve para
  verificar registro por basename), 4 em `tests/test_guard-hooks-status.sh`,
  1 em `tests/cstk/test_doctor.sh`, 2 em `tests/test_commit-mode.sh`, 1 em
  `tests/cstk/test_session.sh`, 2 em `tests/test_state-rw.sh`. Todos os
  cenários de regressão falham sem o fix correspondente (mutation check
  feito antes de commitar).

### Changed

- **`guard-hooks-status.sh` (runtime) lê os dois arquivos de registro**:
  `_gh_registered`, `--verify-registration` e a detecção de duplicidade com
  o plugin consideram `settings.json` E `settings.local.json`. Sem isso,
  registro local faria `check` responder `unregistered`, `tick-mode`
  responder `manual` e o orquestrador tickar NA MÃO por cima de um hook
  ativo (contagem dupla de `tool_calls`). `verify-registration`: "divergent"
  se QUALQUER linha de QUALQUER dos dois arquivos que cite o basename falhar
  a regra canônica; sem `settings.local.json` a saída é byte a byte a
  histórica.
- **`cstk doctor` (`Distribution Paths`)**: o estado `duplicated-hooks`
  olha também `./.claude/settings.local.json` e cita os arquivos onde o
  registro clássico foi encontrado; remediação menciona `cstk hooks status`.
- Help de `cstk hooks --help` / `cstk help hooks` e `README.md` /
  `README.pt-BR.md` (§hooks do runtime 00c) documentam `--local` e `status`.

### Fixed

- **`commit-mode.sh finalize` honra "sempre exit 0" quando `guard-branch`
  falha (#139)**. `_branch_out=$(_cm_cmd_guard_branch …)` herda o exit do
  guard e, sob o `set -eu` do script, abortava o finalize ANTES do
  `_guard_rc=$?` — os dois ramos seguintes (`skipped-default-branch` para
  exit 3 e `error` para exit 1) eram código morto e sem teste. Caso real da
  issue: projeto-alvo recém `git init` (HEAD unborn) na 1ª execução do
  agente-00c vazava exit 1 com o stderr do guard-branch e sem
  `.push_pr_result`; HEAD na branch default vazava exit 3 (nunca gravou
  `skipped-default-branch`). Fix: `|| _guard_rc=$?` (o mesmo padrão já
  aplicado ao `cstk session pr` mais abaixo no arquivo).
- **Mesma classe (`var=$(cmd)` seguido de `rc=$?` sob `set -eu`) nos irmãos
  do binário**: `cli/lib/session.sh` — `gh pr create` falhando abortava
  `_session_pr` antes do ramo de falha parcial FR-017 (o operador via o
  exit cru do gh, sem as instruções de retry/desfazer push; agora exit 1 +
  orientação, cenário `scenario_pr_gh_create_falha_reporta_falha_parcial_exit_1`);
  `cli/lib/mcp.sh` e `cli/lib/serve-docker.sh` — `docker rm -f` capturado
  com `|| rc=$?` (defensivo: hoje só chamados em contexto condicional).
- **`state-rw.sh set` sob SQLite deixa de reportar sucesso sem efeito**:
  `.execution` / `.accumulated_metrics` inteiros e
  `.waves[N].{skills_invoked,id,started_at}` caíam no fallback
  `extra_fields`, eram sombreados pela reconstrução real na leitura (colunas
  da tabela `execution`; tabela `skill_invocation`) e o comando imprimia
  `atualizado (backend sqlite)` com exit 0 — `.execution.status` seguia o
  antigo, `.waves[-1].skills_invoked` seguia `[]` (sugestões
  wp-intel/mcp-server-host sug-001/sug-003 e cstk/mcp-direct-transport
  sug-002, reproduzidas). Agora exit 1 com mensagem apontando o caminho
  certo (campo a campo, `state-ondas.sh record-skill`, `state-rw.sh write`),
  no set simples e no lote multi-campo (rejeição all-or-nothing, estado
  intacto). Campos extra genuínos seguem no fallback (round-trip C1).

## [8.3.1] - 2026-08-18

Bugfix do ramo de captura de opt-ins dos commands `/agente-00c` e
`/feature-00c` (feature `mcp-elicitation-optins`, 8.1.0). Caso real em
projeto-alvo com cstk 8.3.0: `/mcp` mostrava `cstk-state · connected · no
tools` (o launcher `mcp-launch.sh` servia o stub IDLE porque o processo
`node` real não podia subir), mas o command pai declarava "ramo
estruturado (MCP ativo)" só porque `cstk mcp start` cunhou um token,
spawnava o orquestrador — que devolvia o turno sem abrir onda, pois a
tool `mcp__cstk-state__collect_optins` não existia no harness — e só
então caía na prosa de opt-in. A premissa do contrato ("o pai só tem o
token como sinal") era falsa: o pai É a sessão principal e enxerga o
próprio toolset. Sem breaking; sem skill nova.

### Added

- **`mcp-launch.sh preflight`** (`plugins/cstk/skills/agente-00c-runtime/
  scripts/mcp-launch.sh`): diagnóstico READ-ONLY que reproduz as mesmas
  checagens do boot (state-server instalado, Node >= 22,
  `mcp-build-lazy.sh` presente, `dist/src/index.js` construído) SEM
  `exec node` e SEM rodar build (nunca invoca `npm` — `npm ci` pode
  pendurar sem rede). Imprime `ready|<entrypoint>` (exit 0) ou
  `idle|<motivo>` (exit 3), onde `<motivo>` é o mesmo texto que o boot
  escreve em stderr ao servir o stub IDLE — permite ao operador descobrir
  POR QUE o servidor aparece "conectado sem tools". Argumento desconhecido
  → exit 2; invocação sem argumentos (a registrada no `.mcp.json`) segue
  idêntica. 7 cenários novos em `tests/test_mcp-launch.sh` (16 no total).

### Fixed

- **Decisão do ramo de opt-ins (2.bis de `agente-00c.md` / bloco
  equivalente de `feature-00c.md`)**: o token cunhado por `cstk mcp
  start` passa a promover o ramo apenas a `candidato`; o ramo
  `estruturado` exige DUAS confirmações adicionais — `mcp-launch.sh
  preflight` = `ready` E a tool `mcp__cstk-state__collect_optins` visível
  no toolset do próprio command pai (em dúvida, `ToolSearch` com
  `select:mcp__cstk-state__collect_optins`). `.mcp.json` presente, `cstk
  mcp status`/`start` OK e até `preflight=ready` NÃO substituem a checagem
  do toolset (cobre sessão bootada antes do `.mcp.json` e servidor de
  projeto não aprovado, invisíveis a qualquer probe de disco). Única
  exceção ao "nenhum aviso" do ramo legado (FR-005): quando o token FOI
  cunhado mas o ramo caiu para legado, o pai imprime UMA linha de
  diagnóstico (`MCP cstk-state: servidor registrado, mas sem tools nesta
  sessao (<motivo>) — opt-ins seguem por prosa; a onda usa Bash.`) — os
  prompts em si permanecem byte-a-byte. O bullet de injeção do token
  cobre o caso novo "token não-vazio com ramo legado": injeta a linha do
  token (o orquestrador decide MCP-vs-Bash tool a tool), NÃO injeta a
  linha do ramo estruturado.
- **Detecção de degradação no pai (4.bis dos dois commands)**: além de
  `structured:unavailable|failed` (registros que a PRÓPRIA tool escreve),
  campo aplicável SEM NENHUM registro em `.optin_responses[]` após o
  primeiro spawn, com `.waves | length == 0`, também é degradação — a
  tool que nunca chegou a rodar não escreve nada, e o pai ficava cego.
  Onda aberta prova captura por outro caminho (guard M4/I-2 impede abrir
  sem registro), então o sinal só conta com zero ondas.
- **Orquestradores (`agente-00c-orchestrator.md` §1.bis /
  `agente-00c-feature-orchestrator.md` §3.bis)**: removida a premissa
  falsa "tool ausente ⇒ o pai decidiu legado por token vazio; siga para o
  passo 2/4" (com token presente e tool ausente, o guard M4/I-2 travaria a
  onda-001 e o turno era queimado à toa). O discriminador do ramo passa a
  ser a PRESENÇA da linha `MCP: ramo estruturado de opt-ins ativo` no
  prompt de spawn, nunca o token. Três casos: linha ausente → legado,
  segue; linha presente + tool visível → `collect_optins`; linha presente
  + tool NÃO visível → tratar como `mechanism: "unavailable"` (não abre
  onda, devolve o turno em silêncio, sem escrever em `.optin_responses[]`
  — INV-4). Bloco compartilhado "Orientação MCP-vs-Bash" intocado
  (byte-idêntico entre os dois orquestradores, FR-011).
- **Header stale do `mcp-launch.sh`** afirmava "o command pai segue
  decidindo (via `cstk mcp status`) se a onda usa MCP ou Bash" —
  exatamente a premissa que causou o bug; corrigido para toolset +
  preflight (gateado por cenário em `tests/test_mcp-launch.sh`).

### Changed

- **`docs/specs/mcp-elicitation-optins/contracts/optin-capture-order.md`**
  §2 (tabela de decisão de ramo: token E preflight `ready` E tool visível;
  linha nova "token presente mas preflight idle ou tool não visível →
  LEGADO + 1 linha de diagnóstico") e §3.3(b) (sinal estrutural "sem
  registro + zero ondas"; orquestrador não escreve nada nesse sub-caso).
- **`plugins/cstk/skills/agente-00c-runtime/SKILL.md`**: parágrafo do
  `mcp-launch.sh` ainda descrevia o modo Docker pré-cutover (`docker exec
  -i` attach, exit 3 em bash-fallback); reescrito para o transporte
  direto (8.0.0), stub IDLE e `preflight`.
- **`tests/test_command-spawn-optin-elicitation.sh`**: +5 cenários (ordem
  `candidato` < preflight < toolset < prompt de prosa nos dois commands;
  o token sozinho nunca mais promove a `estruturado`; 4.bis com "sem
  registro"; orquestradores sem a premissa stale; bullet do token com
  ramo legado) — 26 no total.

## [8.3.0] - 2026-08-18

A oferta de leva paralela pós-roadmap (`8.2.0`) só acontecia automaticamente
ao fim de uma execução `/agente-00c` que terminasse em `concluido_roadmap`.
Esta versão adiciona um ponto de entrada **avulso**: `/roadmap-wave`
recalcula a fronteira de elegibilidade do roadmap e, mediante confirmação
(interativa ou `--yes`), lança a próxima leva a qualquer momento — sem
precisar rodar a pipeline completa de novo. Feature `roadmap-wave` — 8
ondas de `/feature-00c`, 42/42 tasks.

### Added

- **`/roadmap-wave`** (`plugins/cstk/commands/roadmap-wave.md`): novo slash
  command com `allowed-tools: [Bash, Read]` (sem `Agent`/`ScheduleWakeup`/
  `SendMessage`). Flags `--projeto-alvo-path`, `--roadmap`, `--specs-dir`,
  `--max`, `--yes`, `--coordinator-name`. Fluxo: (1) parse de argumentos,
  (2) resolve a decisão de lançamento via `resolve-offer` ANTES de
  qualquer efeito colateral, (3) executa os passos 1-9 de `agente-00c.md`
  §6.ter **por referência** (delegação, nunca cópia — DRY verificado por
  `tests/test_command-spawn-roadmap-wave.sh`, 12 cenários). A saída
  injetada de `roadmap-frontier.sh` (tabela + seção `### Avisos`) é
  rotulada explicitamente **UNTRUSTED** (FR-015 novo em `spec.md`); o
  projeto-alvo só pode vir do argumento explícito ou do diretório
  corrente, nunca de conteúdo lido.
- **`parallel-launch.sh resolve-offer`** (`plugins/cstk/skills/
  agente-00c-runtime/scripts/`): helper testável que centraliza a decisão
  `launch=<yes|no>`/`max=<inteiro>` a partir de `--source
  <operator|absent>` `[--confirm RAW] [--max RAW]` — sem inferência
  ad-hoc de interatividade (mesmo princípio já usado em
  `delivery-tier.sh`). `--source absent` sempre cai em `launch=no`
  (modo não-interativo nunca lança sem confirmação explícita — FR-014).
  Higiene de entrada (`\r`/`\n` removidos), `--max` fora da faixa
  1..8 rejeitado fail-closed. 15 cenários novos em
  `tests/test_parallel-launch.sh`.
- **Contenção técnica real de path** (`roadmap-frontier.sh
  _rf_reject_outside_coordinator`): `--exclude-active-from-repo` fora do
  repo coordenador agora rejeita com exit `2`, fechando a lacuna que
  antes era só documental. Cenário C18 novo em `quickstart.md`.

### Changed

- `README.md`/`README.pt-BR.md`: contagem de commands do catálogo `6` →
  `7`, com `/roadmap-wave` nomeado explicitamente junto dos demais.

## [8.2.0] - 2026-08-18

O modo roadmap deixou de ser um beco sem saída: quando o `/agente-00c`
termina em `concluido_roadmap`, o command pai agora oferece uma **leva
paralela** de features independentes, cada uma numa worktree `cstk session`
com sessão `claude` nomeada (pane tmux quando disponível), e as filhas avisam a
coordenadora ao terminar para que a próxima leva seja oferecida assim que a
fronteira do DAG avançar. Feature `roadmap-parallel-launch` — 14 ondas de
`/feature-00c`, 85/85 tasks, gate `converge` limpo, suite `--fast` 2638 PASS.

### Added

- **`roadmap-frontier.sh`** (`plugins/cstk/skills/review-features/scripts/`):
  fronteira de elegibilidade do `docs/roadmap.md` — entradas `nao-iniciada`
  cujas dependências (`depende-de`) estão todas `concluida`, status derivado
  de `docs/specs/` por `roadmap-status.sh --json` (INV-3: nunca lê o
  roadmap por conta própria; nunca campo `status` no artefato). Flags
  `--roadmap`, `--specs-dir`, `--json`, `--exclude-active-from-repo PATH`
  (remove short-names com worktree ativa via `git worktree list
  --porcelain`, fail-open com aviso). Aviso de **sobreposição de artefatos**
  como indício, extraído da prosa do roadmap com allowlist
  `^[A-Za-z0-9._/-]{1,64}$`, truncamento, teto de 10 tokens por par,
  escaping json/md e rótulo `roadmap-prose-untrusted` — redação obrigatória
  "as entradas X e Y mencionam ambas `<token>`", nunca "vão conflitar".
  Exit codes 0 (inclusive fronteira vazia) / 1 roadmap ausente / 2 uso /
  3 roadmap inválido / 4 `roadmap-status.sh` ausente. Paths com `..`
  rejeitados. `tests/test_roadmap-frontier.sh` (24 cenários, inclusive
  prosa adversarial).
- **`parallel-launch.sh`** (`plugins/cstk/skills/agente-00c-runtime/scripts/`):
  `emit --repo PATH --feature SHORT [...] [--coordinator-name NAME]` compõe e
  **só imprime** os comandos de lançamento por feature (`cstk session start
  <SHORT>` + `tmux new-window ... claude --name ... "/feature-00c <SHORT>"`,
  ou a forma degradada `cd ... && claude ...` sem tmux); `check-tmux` exit 3
  se tmux ausente. Nunca executa nada e não toca `cli/lib/session.sh`
  (`session.sh:543` faz `exec claude` sem argumentos, por isso a composição
  é externa). Quoting + allowlist de `<WORKTREE>`/`<CHILD_NAME>`,
  revalidação do short-name no emit, recomputação da guarda anti-duplicidade
  imediatamente antes de compor (TOCTOU) e linha em
  `enforcement-log.jsonl` (`source: "parallel-launch"`, `command` filtrado
  por `secrets-filter.sh scrub`). `tests/test_parallel-launch.sh` (25
  cenários: nome de repo com espaço/aspa, short-name malicioso, `..`).
- **`parallel-notification-parse.sh`** (`agente-00c-runtime/scripts/`):
  `check "<mensagem>"` casa a mensagem INTEIRA contra
  `^\[cstk-parallel\] feature=([a-z][a-z0-9-]{0,63}) outcome=(concluida|abortada|aguardando_humano) repo=([A-Za-z0-9._-]{1,64})$`;
  qualquer sobra, enum fora do conjunto ou newline embutida ⇒ exit 1 sem
  stdout (fail-closed). Resultado é **gatilho opaco** (INV-8): nunca deriva
  comando/caminho do conteúdo. `tests/test_parallel-notification-parse.sh`
  (15 cenários, inclusive notificação forjada).
- **Prosa dos commands**: `agente-00c.md` §6.ter (oferta de leva paralela
  pós-`concluido_roadmap`: fronteira → pergunta de lançamento com declaração
  explícita de que worktree **não é sandbox** → teto default **2** → seleção
  acima do teto → `emit`), §6.quater (receptor: parse fail-closed +
  recálculo incondicional da fronteira antes de reofertar), §6.bis (via
  manual: `cstk session list`, `roadmap-status.sh --json`, `tmux list-panes
  -a`); `agente-00c-resume.md` §9.ter/§9.quater/§9.bis (referenciam sem
  duplicar); `feature-00c.md` §5.quater e `feature-00c-resume.md`
  §4.quinquies (notificação terminal via `SendMessage`, best-effort, imediata
  — falha nunca impede o ciclo da filha). Coberto por
  `tests/test_command-spawn-parallel-launch.sh` (40 cenários, interno em
  `run.sh::_is_internal_test`).
- **Validação empírica registrada** (dec-037): sessão Claude Code ociosa há
  13 h acorda ao receber `SendMessage` e responde em ~30 s sem intervenção
  humana — US2 (próxima leva automática) deixou de ser premissa. Limites
  declarados: N=1; não testado bg/Remote-Control-only nem no meio de tool
  call longa.

### Changed

- `docs/specs/roadmap-parallel-launch/`: spec (18 FRs, 5 SCs), plan, research,
  data-model, quickstart (11 cenários, C7b adversarial), contratos
  `roadmap-frontier.md` e `parallel-launch.md` (rotulados `[PROPOSTA]` /
  `REAL` conforme fonte), checklists `requirements.md`/`security.md`. Gate
  `owasp-security` no plan achou 2 HIGH (LLM01/ASI01 prosa do roadmap perto
  de composição de shell; ASI07 `SendMessage` sem autenticação de remetente)
  — mitigados por contrato e código antes de qualquer implementação,
  ratificados por bloqueio humano.
- `docs/agente-00c.md` (+ pt-BR): nova seção "Roadmap mode and parallel
  feature waves"; `README.md` (+ pt-BR): subsistemas do `/agente-00c` e
  tabelas de docs; `docs/cstk-session.md`, `docs/fluxo-orquestradores-00c.md`,
  `tests/README.md` e os `SKILL.md` de `review-features`/`agente-00c-runtime`
  atualizados para citar os helpers novos.

## [8.1.1] - 2026-08-17

Três bugfixes com causa-raiz já diagnosticada e evidência registrada — dois
deles descobertos ao validar a 8.1.0 de verdade na máquina do operador, o
terceiro visível a qualquer visitante do site. Cada um vem com teste que
prova o comportamento novo **e** foi verificado por mutação (o teste fica
vermelho se o fix for revertido).

### Fixed

- **Site do GitHub Pages sem skills, agents e commands desde a v7.0.0.**
  `docs-site/hooks/gen_pages.py` apontava para `global/` e
  `language-related/`, movidos por `git mv` para `plugins/cstk/` e
  `plugins/cstk-language-<lang>/` na feature `claude-plugin-packaging`. Glob
  sobre diretório ausente devolve 0 sem erro, então `mkdocs --strict`
  publicava o site com catálogo vazio há semanas. Os `paths:` do trigger de
  `publish-site.yml` também eram os antigos — editar uma skill nem
  redisparava o deploy. Agora: descoberta de linguagens por prefixo
  `cstk-language-` (extensibilidade FR-016 preservada), `RuntimeError` no
  hook se qualquer categoria global sair vazia, triggers em `plugins/**`, e
  um step no workflow que conta páginas geradas por categoria e falha em
  zero — duas linhas de defesa para o que antes não tinha nenhuma.
- **`mcp-build-lazy.sh` não recompilava com fonte nova** (dec-106). O
  fast-path era "entrypoint existe ⇒ no-op"; um `dist/` da 8.0.0 cacheado
  em `~/.claude/mcp/state-server/` nunca era reconstruído quando o
  `cstk install` trazia a 8.1.0 — o operador ficava com o catálogo novo e o
  servidor velho, sem a 8ª tool e sem aviso. Agora o no-op exige que a
  impressão digital da fonte (`package.json` + `package-lock.json` + `src/`,
  sha256 portável) bata com o stamp gravado no último build
  (`dist/.source-stamp`). Fonte nova ⇒ rebuild; `dist/` herdado sem stamp ⇒
  rebuild uma vez. Idempotência preservada quando nada mudou. **Quem
  atualizar de 8.0.x/8.1.0 é reconstruído automaticamente na primeira
  chamada** — a limitação declarada em 8.1.0 deixa de existir.
- **`state-ondas.sh reconcile-wave` avançava a fase `execute-task` com
  backlog aberto** (dec-098; 4 ocorrências na mesma linha de trabalho).
  `pipeline.sh next-stage` avança linearmente sem consultar completude, e a
  rede de segurança do command pai chegava com dezenas de subtarefas
  pendentes e promovia para `review-task`. Sem tratamento, `next` vazio
  cairia no ramo terminal e promoveria a execução a `concluida` — desfecho
  pior que avançar fase. Agora, em `execute-task` com `--tasks-md`, só
  avança se não restar nenhum `- [ ]`; senão **HOLD**: fecha a onda sem
  tocar `current_stage` nem `status`, e a `next_instruction` registra o
  motivo. `--dry-run` reporta o HOLD sem escrever.

## [8.1.0] - 2026-08-17

Feature `mcp-elicitation-optins`. Os três opt-ins do início de uma execução
00c (`atomic-commit`, `roadmap-mode`, `delivery-tier`) deixam de ser blocos
de prosa que o modelo pergunta, lê e transforma em flag: passam a ser um
formulário nativo da TUI do Claude Code, via MCP elicitation — o servidor
pergunta, o operador responde em schema fechado, o servidor grava no estado.
A resposta nunca passa pelo contexto do modelo. Verificado num `/agente-00c`
real na máquina do operador; a prosa continua valendo integralmente quando o
MCP não está disponível (zero regressão).

Fecha a linha de trabalho iniciada com `orchestrator-mcp-allowlist` e
`mcp-direct-transport` (8.0.0): a primeira expôs as tools ao orquestrador, a
segunda fez o transporte entregá-las, esta as usa para o que motivou tudo.

### Added

- **8ª tool `collect_optins` no servidor `cstk-state`** (`mcp/state-server/
  src/tools/collect_optins.ts`; `SERVER_VERSION` 0.5.0 → 0.6.0). Dispara
  `elicitation/create` com o formulário dos opt-ins aplicáveis ao
  `executionKind` (`agente-00c`: 3 campos; `feature-00c`: só
  `atomic_commit`), mapeia o desfecho num `outcome` de 6 valores
  (`accepted`/`declined`/`cancelled_absent`/`cancelled_timeout`/`unavailable`/
  `failed`) e persiste em `.optin_responses[]` (`channel: "structured"`) além
  de escrever pelas primitivas já existentes (`commit-mode.sh set-enabled`,
  `roadmap-mode.sh set-enabled`, `delivery-tier.sh set`).
- **Init em duas etapas nos 4 commands** (`agente-00c`, `feature-00c` e os
  dois resumes). O estado mínimo nasce, o orquestrador chama `collect_optins`
  como **primeiro ato** (antes de `state-ondas.sh start`), as respostas são
  gravadas, e só então a onda-001 abre. Nenhuma onda opera sob valor de
  opt-in não confirmado. Cap de **1 coleta por execução** — segunda tentativa
  é recusada e registrada; retomadas leem `.optin_responses[]` e não
  reperguntam.
- **Provisionamento idempotente do `.mcp.json` no pré-flight** (`cstk mcp
  install --project-path`, best-effort). Achado do E2E: sem isso a feature só
  funcionava quando o projeto-alvo era o próprio repo cstk.
- **Timeout do servidor** (`MCP_ELICIT_TIMEOUT_MS`, default 300000 ms). Ao
  esgotar, aplica os mesmos defaults seguros do cenário sem operador e segue
  — nenhuma execução trava esperando resposta. `cancel` por timeout e `cancel`
  por ausência de operador são discriminados pelo mecanismo (`McpError`
  vs envelope), e `decline` explícito é registrado como recusa, distinto de
  ausência.
- **Guard de composição do allowlist** passa a exigir a 8ª tool
  (`tests/test_orchestrator-allowlist-guard.sh`, provado por mutação) e a
  cláusula "elicitation/create fora de escopo" dos dois orquestradores foi
  revogada com a assertion fortalecida (`scenario_prova_mutacao_item8_
  inverte_semantica`).
- **Bloco de orientação MCP-vs-Bash** ganha o passo `3.bis`/`1.bis`
  (`collect_optins` como primeiro ato) e regra de não pressupor a tool: usar
  se existir, cair no caminho Bash se não, sem tratar ausência como erro.
- `elicitation-gate.ts`: allowlist compile-time + runtime restringe
  `elicitInput` a `collect_optins`. Uma linha em `enforcement-log.jsonl` por
  desfecho persistido; `secrets-filter.sh scrub` no `reason` antes de gravar.

### Changed

- **INV-4 do `delivery-tier` emendado** (`docs/specs/delivery-tier/contracts/
  cli-delivery-tier.md` §2.2, regras 1-3; aprovado pelo operador). O
  invariante material sempre foi "o orquestrador não **escolhe** o valor do
  tier"; o texto proibia o *set*. A emenda distingue **set direto** (proibido,
  valor auto-originado) de **coleta mediada** (`collect_optins` →
  `elicitation/create`, permitida — o valor nasce do operador, fora do
  contexto do modelo; injeção indireta pode disparar a pergunta, nunca
  respondê-la). O detector `delivery-tier-unattended-change` reconhece
  `.optin_responses[]` `channel:"structured"` como consentimento **mas** set
  direto sem consentimento continua `critical` — cenário negativo preservado
  por teste (`scenario_inv4_set_direto_sem_consentimento_continua_detectado`).
- **Guard M4 em `state-ondas.sh start`**: recusa abrir a onda-001 quando há
  opt-in aplicável sem registro em `.optin_responses[]` (Invariante I-2). O
  ramo legado (prosa) passa a persistir `channel: "prose"` para que o guard
  tenha o que ler — antes, a prosa nunca escrevia nesse array e o guard
  travava mudo em projeto sem MCP.
- **`--allow-downgrade` condicional**: passado ao `delivery-tier.sh set`
  **somente** quando a resposta do operador é menor que o tier vigente. Sem
  escolha explícita (`cancel`/`decline`/timeout) nunca rebaixa. O aviso de
  risco vai no campo `message` da elicitation — o único cuja renderização foi
  medida (Scenario 0, screenshot do operador).
- **Schema do formulário**: `delivery_tier` **sem** `default` (aparece como
  `* not set`, obrigando o toque); o `cloud-public` continua sendo o default
  seguro, aplicado pelo servidor em `cancel`/`decline`/timeout, nunca
  pré-marcado na tela. Separa "valor seguro quando ninguém responde" (servidor)
  de "valor pré-selecionado" (schema).

### Known limitations (medidas, não omitidas)

- **Enum renderiza colapsado** no widget do Claude Code — exige `→` para
  expandir — nas **três** formas de schema que o SDK aceita
  (`enum+enumNames`, `oneOf const+title`, `anyOf`). Medido lado a lado; é
  limitação do harness, fora do alcance do cstk. Mitigação: o `message`
  avisa sobre a seta.
- **`mcp-build-lazy.sh` não recompila com fonte nova**: é no-op quando
  `dist/src/index.js` existe. Release nova do servidor não chega ao operador
  enquanto o `dist/` velho existir. Dívida para bugfix 8.1.x — nesta feature
  o E2E só rodou porque o entrypoint foi apagado à mão.
- Os testes do servidor Node (`mcp/state-server/test/`, 157) continuam **sem
  gate em CI**; o único gate é `npm test` local.
- **`elicitation/create` disparada de dentro de subagente com operador
  ausente em sessão interativa** segue não medida (Deferred desde a feature
  anterior).

## [8.0.1] - 2026-08-17

Bugfix de paridade da ingestão do `knowledge.db` com o backend SQLite: as
sugestões para skills globais (`suggestions.sh register`, FR-020) eram
gravadas corretamente no `state.db` (em `execution.extra_fields.suggestions`,
sem tabela própria) mas nunca chegavam ao índice — o caminho SQL→SQL
(`recall_ingest_state_db`, `state-db-foundation`) só copiava as 7 entidades
com tabela dedicada. Desde o cutover para `state.db` (v6.x), nenhuma sugestão
nova aparecia no painel nem em `cstk recall --type suggestion` (última
ingerida em 2026-08-04; caso real: `sug-001` da feature `mcp-scaffold-padrao`
do projeto `wp-intel`, presente no `.md` e no `state.db`, ausente no índice).

### Fixed

- **`cli/lib/recall.sh` — ingestão SQL→SQL passa a espelhar `.suggestions[]`.**
  Nova função `recall_suggestions_sql` (UPSERT em `suggestions` + corpo na
  `knowledge_fts` com `type='suggestion'`, scrub de `diagnosis`/`proposal`/
  `references` via `secrets-filter.sh`) compartilhada pelos DOIS caminhos:
  o JSON (que já a fazia inline) e o SQL→SQL, que agora lê o array de
  `execution.extra_fields` (JSON1, `mode=ro`) no PASS 2. `--ingest` e
  `--reindex` cobertos pelo mesmo código; contador `N suggestions` do sumário
  passa a refletir o backend SQLite.
- **`executions.skill_suggestions_total`/`toolkit_issues_opened` sob SQLite.**
  Deixam de ser `NULL` no PASS 1 e passam a derivar de
  `extra_fields.suggestions` (`json_array_length` / contagem de
  `issue_opened IS NOT NULL`) — a MESMA derivação que `_state-rw-db.sh read`
  já materializa para o documento lido pelo runtime, portanto paridade e não
  valor fabricado (Princípio VI).

### Tests

- `tests/cstk/test_recall.sh`: fixture de equivalência JSON↔SQL
  (`_seed_sql_equiv_state`) passa a semear 2 sugestões (1 com issue aberta,
  1 com segredo plantado) e a comparação linha-a-linha inclui a tabela
  `suggestions` + os 2 contadores; cenários novos
  `scenario_sqldb_suggestions_ingeridas_do_extra_fields` (state-dir SÓ com
  `state.db`: linhas, FTS, contadores, scrub, busca `--type suggestion`,
  idempotência) e `scenario_sqldb_suggestions_ausentes_zero`. Ambos falham
  contra o `recall.sh` anterior (mutation-check executado).

## [8.0.0] - 2026-08-16

**BREAKING** — duas features encadeadas que, juntas, fazem o caminho MCP
funcionar pela primeira vez: `orchestrator-mcp-allowlist` (expõe as tools
aos orquestradores) e `mcp-direct-transport` (faz o transporte entregá-las).
A primeira é pré-requisito da segunda e sozinha não tem efeito observável.

O transporte MCP dos orquestradores autônomos deixa de usar um container
Docker por execução: `cstk mcp start` agora resolve a sessão sob demanda a
cada chamada e grava um descritor `mode=direct` (sem `container_name`);
`cli/lib/mcp-docker.sh` foi **removido**.

**Isto é correção de defeito, não apenas refactor.** Antes desta versão o
caminho MCP não entregava tool alguma a nenhuma sessão do harness — o
launcher servia um stub ocioso sem token, e a UI mostrava "connected - no
tools". "MCP ativo" nas versões anteriores era aparência; nenhuma execução
chegou a usar as 7 tools reais (`open_wave`, `record_decision`,
`record_skill`, `record_task`, `register_human_block`, `close_wave`,
`get_status`) por este caminho.

### Added

- **Tools MCP expostas aos orquestradores** (`orchestrator-mcp-allowlist`).
  O frontmatter de `agente-00c-orchestrator` e `agente-00c-feature-orchestrator`
  passa a declarar as 7 tools `mcp__cstk-state__*`. Sem isso um subagente
  não as enxerga, por mais que o servidor as sirva.
- **Guard de composição de allowlist** (`tests/test_orchestrator-allowlist-guard.sh`,
  16 cenários): a allowlist de um orquestrador nunca pode resolver para
  conjunto vazio nem conter apenas tools MCP — allowlist só-MCP faz o
  harness recusar o spawn antes de iniciar. O parser cobre **as duas
  formas** de `tools:` (inline e lista YAML).
- **Bloco de orientação MCP-vs-Bash** autocontido em cada orquestrador,
  com cenário de paridade que falha se os dois divergirem. Inclui a regra
  de não ecoar o `session_id` e a de não pressupor a tool: usar se existir,
  cair no caminho Bash se não, sem tratar a ausência como erro.

### Removed

- **Guard inerte** (`scenario_orchestrator_agente_nao_lista_tool_mcp` e
  `scenario_orchestrator_feature_nao_lista_tool_mcp` em
  `tests/test_orchestrator-mcp-fallback.sh`). Eles proibiam declarar
  `mcp__*` no frontmatter, mas a ERE `^\s*-\s*mcp__` só casava forma de
  **lista** YAML e os agentes usam forma **inline** — a proibição nunca
  teria disparado. Substituídos pelo guard de composição acima, que é o
  que de fato protege o invariante (SC-004: MCP indisponível nunca degrada
  funcionalidade).

### Changed (BREAKING)

- **Injeção do token nos commands**: `agente-00c`, `feature-00c` e seus
  dois resumes injetavam o `session_id` no prompt de spawn do orquestrador
  apenas quando `mode == "docker"`. Com `mode=direct` a condição nunca
  seria satisfeita e o orquestrador veria as 7 tools sem token para
  apresentar — toda chamada morreria em `SESSION_MISMATCH`. A leitura passa
  a ser incondicional (FR-013).
- **Vida do processo**: deixa de ser coextensiva com a execução
  (sobrevivia a pausas — FR-010 da feature-base `state-mcp-server`) e
  passa a ser coextensiva com a **sessão do harness** (FR-012 desta
  feature). A vida da *sessão* MCP (descritor + token) fica inalterada —
  continua sobrevivendo a pausas no disco.
- **Cardinalidade processo:sessão** muda de 1:1 (um container por
  execução) para **1:N** — um processo resolve chamadas de múltiplas
  sessões, cada uma autorizada pelo próprio token apresentado na chamada.
  `maxToolCalls` passa a ser teto por processo/sessão do harness, não mais
  por execução.

### Security

- **Regressão declarada, sem alegação de paridade (Princípio VI)**:
  SEC-H2 (confinamento por filesystem, antes garantido pelas montagens
  `docker run` — `/data/state`, scripts `:ro`, `enforcement-log.jsonl`)
  **perde o mecanismo de enforcement** quando o container sai; não há
  montagem seletiva equivalente para um processo direto no host. O modelo
  de ameaça muda de eixo: o confinamento deixa de ser do *processo* e
  passa a ser da *autorização* — toda mutação continua passando pelos
  helpers POSIX, que só tocam o `state_dir` resolvido pelo token
  apresentado.
- **Ganho**: o token de capacidade deixa de aparecer como sufixo de nome
  de container (antes legível via `docker ps` por qualquer processo da
  máquina — FR-009).
- **Fix**: o token também vazava na mensagem de erro do `runHelper`
  (`mcp/state-server/src/runtime/exec.ts`) — o `args.join(" ")` do próprio
  servidor e o `error.message` reconstruído internamente pelo `execFile`
  do Node repetiam a flag `--token <valor>` em texto claro (achado de
  validação e2e real). Corrigido com máscara seletiva das flags sensíveis
  na renderização (FR-016/SC-006) — `execFile` com array de argv (SEC-H1,
  anti-command-injection) já estava correto; o vazamento era só na
  mensagem.
- **Fail-closed reforçado**: o gate de sessão checava só o proxy
  `.stopped_at` do próprio descritor — gravado apenas quando `cstk mcp
  stop` chega a rodar, em best-effort. Se `stop` não rodar (aborto, crash,
  sessão interrompida), o token de uma execução já terminal permanecia
  válido indefinidamente. Agora o gate também consulta o status real da
  execução (`.execution.status` via `state-rw.sh get`, backend-agnóstico)
  e recusa quando não é `em_andamento`/`aguardando_humano`, mesmo que
  `cstk mcp stop` nunca tenha rodado.
- **Instalação de dependências no host** (`mcp-build-lazy.sh`) passa a
  usar `npm ci --ignore-scripts` contra o `package-lock.json` já
  versionado — lockfile determinístico, scripts de ciclo de vida
  desativados.

### Operacional

- Requer **Node >= 22** na máquina do operador (`mcp/state-server/
  package.json` `engines.node`; verificado por `mcp-launch.sh` antes de
  qualquer chamada).
- `cstk mcp gc` continua detectando e removendo containers Docker órfãos
  (`cstk-mcp-state-*`) remanescentes de sessões criadas antes deste
  cutover — não vira no-op, só deixa de ter containers novos para
  gerenciar.

## [7.6.2] - 2026-08-15

Corrige o `cstk serve` no Windows, onde o painel nunca chegava a subir: o
build morria com `TS2307: Cannot find module '@cstk-panel/shared-types'`
em 17 arquivos de `apps/server`. Mesma familia da #77 — codigo POSIX
correto que assume semantica de link do Unix e encontra outra no Windows.
Baseado na PR #97 (@renatoalcantara), estendida para o caminho `--update`
introduzido depois pelo fix da issue #113.

### Fixed

- **`cstk serve` reconcilia os links de workspace no destino final.** O
  `npm install` da instalacao roda dentro do tmpdir e a arvore e movida
  para `~/.local/share/cstk/panel` depois. Em POSIX o npm materializa os
  workspaces como symlinks **relativos**, que sobrevivem intactos ao `mv`;
  no Windows materializa como junctions de caminho **absoluto** apontando
  para o tmpdir — que e removido em seguida, deixando `node_modules/
  @cstk-panel/*` pendurado e o `tsc` sem os tipos compartilhados. A
  instalacao agora reexecuta o install ja em `panel_dir`, reescrevendo os
  links com o caminho real; se essa etapa falhar, o `panel_dir` e removido
  para preservar a invariante de que instalacao detectada e instalacao
  utilizavel. Em POSIX o passo extra e praticamente no-op (`node_modules`
  ja populado) e roda uma vez por instalacao, nao por execucao.
- **`cstk serve --update` tambem reconcilia, depois do swap.** O update
  sem janela de destruicao (issue #113) instala num staging IRMAO e so
  entao move para `panel_dir` — ou seja, a arvore e movida DUAS vezes.
  Reconciliar apenas dentro do staging deixaria os junctions apontando
  para um `.stage.$$` que deixa de existir, reproduzindo o mesmo TS2307 no
  update. A reconciliacao agora roda tambem apos o swap; se falhar, a
  versao nova (incompleta) e descartada e a instalada volta ao lugar,
  mantendo a invariante da #113 de que a instalada so e destruida quando a
  nova esta pronta.

## [7.6.1] - 2026-08-15

O quickstart Cenario 17 da feature `delivery-tier` (execucao
nao-interativa) tinha ficado marcado `[ACEITACAO MANUAL]` — ninguem sabia
como testa-lo. Ao executa-lo a mao num spike headless, ele achou **dois
defeitos reais** que 2966 cenarios automatizados nao pegavam. Esta release
corrige os dois e, mais importante, tira a regra da prosa: o que era
instrucao em linguagem natural virou codigo testavel.

### Fixed

- **`/agente-00c` e `/feature-00c` abortavam em execucao nao-interativa.**
  Ambos paravam no `Continuar? [s/N]` do warm-up de permissoes e
  encerravam com exit 0 **sem criar state-dir algum** — nenhuma execucao
  agendada, de CI ou headless conseguia iniciar. O prompt de finalidade e
  o opt-in `roadmap-mode` ja tinham clausula de nao-interatividade; o
  warm-up, que vem ANTES dos dois, nao tinha, logo o caminho que essas
  clausulas protegiam era inalcancavel na pratica. Agora, sem operador, o
  warm-up e PULADO (com aviso e Decisao auditavel) e a execucao segue.
- **O opt-in de `atomic-commit` tinha o mesmo buraco, nos dois commands.**
  Dizia "Qualquer outra resposta (inclusive Enter): `_atomic=false`" —
  frase que pressupoe que houve UMA resposta e nada diz sobre a ausencia
  de operador. Encontrado pelo lint novo, nao por leitura.
- **O tier era INFERIDO do briefing em execucao nao-interativa, violando
  FR-003.** Com o warm-up vencido, o agente headless leu o briefing
  ratificado ("uso pessoal, offline, sem rede"), registrou Decisao citando
  as secoes e gravou `local` em vez do default `cloud-public`. Nao foi
  descuido: ele reconheceu o default contratual e o sobrepos com raciocinio
  de Principio VI. Rebaixamento de tier sem supervisao e exatamente o vetor
  que o INV-4 existe para fechar (ASI01, injecao indireta via artefato
  lido).

### Added

- **`delivery-tier.sh resolve-initial --source <operator|absent>
  [--answer RAW]`.** Move a resolucao do tier inicial da prosa do command
  para codigo — a razao pela qual o FR-003 so era verificavel por eval.
  `--source absent` devolve `cloud-public` e ignora `--answer` por
  completo; `--source operator` mapeia `1..4` no enum e cai no default
  para qualquer outra entrada (vazio, fora de faixa, lixo, CRLF).
  `--source` e **obrigatorio e sem default**: quem chama DECLARA se havia
  operador. Nao ha deteccao automatica por `[ -t 0 ]` por desenho — o
  Bash tool roda sem tty mesmo em sessao interativa, entao detectar por
  tty forcaria `cloud-public` sempre. Efeito colateral desejado: rebaixar
  o tier sem operador passa a exigir declarar `--source operator`
  mentindo — acao explicita e auditavel, nao inferencia silenciosa.
- **`tests/test_command-prompt-noninteractive-lint.sh`** — lint de CLASSE
  varrendo `plugins/cstk/commands/*.md`: todo prompt ao operador
  (`[s/N]`, `[y/N]`, `Selecione [`) DEVE declarar, no proprio bloco, o
  comportamento sem operador. Fecha a janela no proximo heading **ou** no
  proximo prompt (sem isso, um prompt sem clausula passa "emprestando" a
  do vizinho) e ignora blockquotes (citacao nao e prompt). Inclui
  auto-teste do detector: um lint que nunca falha e indistinguivel de um
  lint quebrado.
- **`tests/eval/`** — evals de obediencia, deliberadamente FORA do gate de
  release (prefixo `eval_` nao e coletado pelo runner). Medem o que
  nenhum teste deterministico alcanca: se um agente real, lendo a prosa,
  de fato obedece. `eval_noninteractive-tier.sh` cobre o Cenario 17
  ponta-a-ponta. Nao gateiam release porque dependem de LLM
  (nao-deterministico), custam tokens e exigem credencial no runner.
- **`tests/test_command-warmup-noninteractive.sh`** (16 cenarios) e 5
  cenarios novos em `test_command-spawn-delivery-tier.sh`, travando as
  clausulas contra regressao nos dois commands.

### Changed

- **Quickstart Cenario 17: `[ACEITACAO MANUAL]` → `[VERIFICADO
  2026-08-15]`**, com as duas rodadas do spike documentadas — incluindo a
  armadilha de leitura que quase validou um falso positivo: consultar
  `delivery-tier.sh get` com o state-dir inexistente devolve
  `cloud-public` pelo fail-safe, e um aborto no warm-up passaria por
  aprovacao. Confira SEMPRE que o state-dir existe antes de dar um eval
  por conforme.
- **O bloco de finalidade do `/agente-00c` delega ao helper** em vez de
  mapear a resposta na prosa, e recusa nominalmente a inferencia — com o
  racional de por que adotar o default NAO viola o Principio VI (o tier e
  escolha de politica do operador, nao dado factual do projeto) e com o
  caminho legitimo para tier menor (`delivery-tier.sh set` pelo operador,
  com Decisao rastreavel).

## [7.6.0] - 2026-08-15

Feedback recorrente de usuarios: o `agente-00c` desenvolvia todo produto
com profundidade UNIFORME — arquitetura, gates de seguranca e backlog
dimensionados como se toda entrega fosse um sistema publico em nuvem,
mesmo quando o pedido era uma ferramenta local de uso pessoal. A
informacao que faltava e barata: UMA pergunta ao operador no inicio da
execucao. Esta release introduz o **tier de entrega** (`delivery_tier`),
que calibra profundidade e escopo da pipeline sem jamais relaxar o
Principio VI nem as guardas enforced.

### Added

- **Pergunta de finalidade no inicio do `/agente-00c` (FR-001/FR-002).**
  Antes do init do estado, o operador escolhe entre 4 tiers canonicos —
  `local`, `internal-network`, `cloud-internal`, `cloud-public` —
  espelhando o padrao ja consagrado do opt-in de atomic-commit. A escolha
  persiste em `delivery_tier` e os resumes releem o campo sem re-promptar.
  Ausencia de resposta, entrada invalida ou execucao nao-interativa
  resultam no default `cloud-public` (profundidade plena, zero regressao
  no caso base — SC-002).
- **Helper `delivery-tier.sh` (`get` | `set` | `gate-mode`).** Le e grava
  o tier e resolve o modo de execucao de um gate a partir da matriz.
  Elevacao de tier e livre; rebaixamento exige `--allow-downgrade`
  explicito, e ambos geram Decisao auditavel.
- **Matriz `references/tier-gate-map.txt`.** Formato POSIX-puro versionado,
  espelhando o precedente de `phase-model-map.txt`. Cobre exclusivamente o
  gate `owasp-security`: `completo` em `cloud-internal`/`cloud-public`,
  versao leve em `internal-network`, skip com Decisao em `local`. Gate
  ausente da matriz roda COMPLETO (fail-safe na direcao da profundidade),
  de modo que `checklist`, `validate-documentation`,
  `validate-docs-rendered` e `analyze` seguem completos nos 4 tiers.
- **Flag `--delivery-tier` em `state-rw.sh init`** e validacao do campo em
  `state-validate.sh`.
- **`tests/test_delivery-tier.sh`** (23 cenarios) e
  **`tests/test_command-spawn-delivery-tier.sh`** (15 cenarios).

### Changed

- **`agente-00c-orchestrator.md` propaga o tier** as etapas `briefing`,
  `specify` e `plan` com instrucao explicita de calibrar escopo e
  profundidade de arquitetura (FR-004), e resolve `owasp-security` pela
  matriz (FR-005). Skip ou versao leve SEMPRE geram Decisao citando o
  tier — nunca skip silencioso.
- **`create-tasks/SKILL.md` recebe o tier** e omite do backlog fases
  incompativeis com a finalidade declarada (FR-006), por divisao binaria
  nuvem/nao-nuvem: `local` e `internal-network` omitem fases de infra de
  producao; os dois tiers `cloud-*` geram backlog completo. Um carve-out
  preserva o log de authn/authz mesmo nos tiers que omitem escala
  operacional — `internal-network` e multiusuario por definicao, e
  rastreabilidade de seguranca nao e escala operacional (A09).
- **`review-task/SKILL.md` + `report.sh` auditam o tier** e as
  consequencias aplicadas (gates pulados ou em versao leve), com o finding
  `delivery-tier-unattended-change` para mudanca nao supervisionada.
- **`tests/run.sh`**: `test_command-spawn-delivery-tier.sh` entra na
  allowlist `_is_internal_test` (assert em `.md`, nao em script), com
  guarda de existencia — precedente `test_command-spawn-roadmap-mode.sh`.
  Sem o case, `--check-coverage` acusava orfao falso.

### Fixed

- **`_state-rw-db.sh` montava `extra_fields` com chave hardcoded.** Sob
  backend SQLite, um campo novo simplesmente NAO existia apos o `init` —
  em silencio, sem erro. O `delivery_tier` teria violado FR-002 apenas
  nesse backend. Agora o objeto compoe as duas chaves. Confirmado por
  probe SQL real, nao por leitura do codigo.

### Security

- **Fail-safe da matriz e real, nao aparente.** O 3o campo do
  `tier-gate-map.txt` e coagido ao enum antes de sair do helper (nunca
  ecoado verbatim), tolera CRLF (`tr -d '\r'` — mesma classe do bug
  corrigido no `next-id` na v7.5.1) e o consumidor usa ALLOWLIST, nunca
  denylist. Sem isso, um modo malformado poderia DESLIGAR o gate de
  seguranca num consumidor escrito como "pular a menos que `completo`".
- **Protecao contra mudanca nao supervisionada do tier (ASI01/ASI03).** O
  orquestrador tem `Bash` e poderia rebaixar o proprio tier que o
  auditaria, via injecao indireta num artefato lido. Fechado com
  invariantes INV-4/INV-5 e o finding dedicado no `review-task`.
- **O tier NUNCA relaxa seguranca (FR-007).** Verificado
  estruturalmente: `bash-guard.sh`, `path-guard.sh` e `secrets-filter.sh`
  nao leem `delivery_tier`, e esta release nao adiciona essa leitura. O
  Principio VI vale identico nos 4 tiers.

## [7.5.1] - 2026-08-14

Release de correcao dirigida pelas issues #118-#124, abertas
automaticamente pelo proprio agente-00C em execucoes reais de usuarios:
dois bugs do runtime `agente-00c-runtime` que quebravam a drift
detection sob backend SQLite e o registro de BloqueioHumano em
Windows/Git-Bash.

### Fixed

- **`state-rw.sh infer-aspectos` cego ao backend `state.db` (issues
  #118/#119/#121/#124).** O subcomando checava `[ -f state.json ]`
  hardcoded e morria com `state.json ausente` em qualquer execucao
  migrada para SQLite — cegando o hook pos-deteccao de aspectos tocados
  (drift detection, FR-027) do Loop principal do orquestrador, sem
  fallback automatico. Agora materializa o documento uma unica vez de
  forma backend-aware (`_sr_db_read` sob SQLite; canonicalizacao
  pt-BR->EN com fallback raw sob JSON, mesmo contrato do `read`) e
  resolve `execution.target_project_path` do documento materializado.
  `state-rw.sh migrate` sob SQLite vira no-op exit 0 com aviso explicito
  (nada a canonicalizar) em vez do erro enganoso. Cenarios novos em
  `tests/test_state-rw.sh` (incl. assert anti-mirror FR-003) e
  `infer-aspectos` promovido a 16o leitor do manifest dinamico de
  `tests/test_state-parity-sweep.sh` — fecha a lacuna da rede de
  seguranca que deixou o subcomando escapar da feature
  state-db-runtime-parity.
- **`bloqueios.sh next-id` quebrava em Windows/Git-Bash com jq CRLF
  (issues #122/#123).** O padrao `jq | { read -r _max; ... }` em
  `_bl_next_block_id` preservava o `\r` residual do jq nativo do Windows
  e corrompia a aritmetica (`invalid arithmetic operator`), bloqueando
  100% dos registros de BloqueioHumano (Pause-or-Decide) nesse ambiente.
  Trocado por command substitution com `tr -d '\r'` + guard numerico
  POSIX — command substitution sozinha, como proposto nas issues, NAO
  remove o CR (reproduzido empiricamente com stub de jq CRLF). Mesmo
  hardening preventivo em `state-decisions.sh#_sd_next_dec_id`
  (vulnerabilidade latente identica). Cenarios de regressao com stub de
  jq CRLF em `tests/test_bloqueios.sh` e `tests/test_state-decisions.sh`.

## [7.5.0] - 2026-08-14

Release nascida de feedback direto de usuarios sobre a profundidade e a
estrutura do agente-00c: o orquestrador tratava o projeto-alvo inteiro
como UMA feature gigante, e criava a spec com um nome proprio de feature
que quebrava o acesso a documentacao no painel. O modo roadmap vira modo
oficial de execucao e o nome da spec do projeto passa a ser canonico.

### Added

- **Modo roadmap do `/agente-00c` (feature `roadmap-mode`).** Variante
  opt-in por pergunta interativa no inicio (mesmo padrao do
  atomic-commit; default e execucao nao-interativa = pipeline completa
  atual, zero regressao): a pipeline executa briefing → constitution →
  geracao de `docs/roadmap.md` (features sugeridas com short-name
  kebab-case consumivel pelo `/feature-00c`, descricao, ordem e
  dependencias) e ENCERRA como execucao concluida
  (`termination_reason=concluido_roadmap`) — sem specify/plan/backlog do
  projeto inteiro. Novos helpers no runtime `agente-00c-runtime`:
  `roadmap-mode.sh` (opt-in write-once no state, campo
  `roadmap_mode_enabled` via `extra_fields`, sem migracao de schema),
  `roadmap-write.sh` (produtor unico do artefato: merge idempotente por
  short-name, marcacao explicita `marcada-obsoleta` com motivo,
  `secrets-filter.sh` fail-closed ANTES da escrita, escrita atomica) e
  validador estrutural de 15 regras em `pipeline.sh detect-completion
  --stage roadmap` (teto de 50 entradas, aciclicidade de `depende-de`,
  proveniencia). `pipeline.sh --mode default|roadmap` com lista de
  etapas ESCOPADA (`_PL_STAGES_LIST` global intacta — assercao das 10
  etapas preservada sem edicao); `state-ondas.sh end --advance --mode`.
  Cruzamento roadmap↔portfolio no `review-features`
  (`roadmap-status.sh`, validacao fail-closed na leitura) e secao de
  roadmap no relatorio final (`report.sh`). Conteudo do roadmap
  re-consumido e cercado como UNTRUSTED (ASI01/LLM01) e o `finalize`
  do atomic-commit roda ANTES da promocao terminal (guard de Bash ainda
  ativo no push). Testes novos: `test_roadmap-mode.sh`,
  `test_roadmap-write.sh`, `test_roadmap-status.sh`,
  `test_command-spawn-roadmap-mode.sh` + extensoes aditivas em
  `test_pipeline.sh`/`test_state-ondas.sh`/`test_state-rw.sh`/
  `test_report.sh` (#125).

### Fixed

- **agente-00c criava a spec do projeto em `docs/specs/<nome-sugerido-
  de-feature>`, quebrando o acesso aos docs no painel.** A skill
  `specify` derivava nome proprio, mas a ingestao da knowledge.db
  registra `feature = nome canonico do projeto` — e o painel resolve a
  documentacao por esse nome. O feature-dir do agente-00c agora e FIXO
  em `docs/specs/<nome-canonico-do-projeto>` (`_canonical` da worktree
  detection `//` basename do projeto, paridade com o anti-eco dec-015)
  nos commands `/agente-00c`/`/agente-00c-resume` e no orquestrador;
  a skill `specify` recebe o caminho explicito (ja aceitava caminho
  sugerido). Execucoes legadas com dir divergente NAO sao renomeadas
  (#120).

## [7.4.0] - 2026-08-13

Duas features nascidas de execucoes reais do mesmo dia — o modo
atomic-commit habilitado em `main` nunca comitava (guard-branch pulava
tudo, silenciosamente), e o orquestrador fechou uma onda com
`current_stage` avancado mas `next_instruction` stale (um resume fiel ao
contrato re-executaria a etapa concluida e sobrescreveria o `spec.md`) —
mais o fix da issue [#115](https://github.com/JotJunior/cstk/issues/115)
e o pacote Documentation/Trust do diretorio de plugins (SECURITY.md +
screenshots).

### Added

- **`commit-mode.sh ensure-branch`** (feature `atomic-commit-ensure-branch`):
  garante `HEAD` fora da branch default ANTES da execucao comecar —
  cria/troca para `feature/<short-name>` (`--prefix agente-00c/` no
  `/agente-00c`) quando `HEAD` esta na default; no-op observavel fora dela.
  Wiring nos 4 commands: no prompt de opt-in (que agora avisa da criacao de
  branch), no caminho `--reopen` e nos resumes (idempotente — cobre o
  operador que voltou para `main` entre ondas). Fail-loud com remediacao
  (`cstk session start`) e fallback honesto para `_atomic=false`; o
  guard-branch por onda permanece como defesa em profundidade. Resolucao de
  branch default fatorada em helper unico (`_cm_branch_is_default`)
  compartilhado com o guard-branch. Testes: 9 cenarios `ensure_branch_*` em
  `tests/test_commit-mode.sh`.
- **`state-ondas.sh end --advance`** (feature `wave-close-advance`): avanca
  o ponteiro INTEIRO (`current_stage` + `next_instruction`) no MESMO write
  atomico do fechamento da onda (transacao C4 sob SQLite; jq+atomic-write
  unico sob JSON), resolvendo a proxima fase via `pipeline.sh next-stage`.
  Valida somente com `--motivo-termino etapa_concluida_avancando`
  (fail-closed antes de qualquer write); `--terminal-phase` rejeita avanco
  em fase terminal; `--next-instruction` sobrescreve so o texto;
  `--advance-from` (uso interno) pina a fase de origem. Elimina a classe do
  meio-avanco: fase avancada + instrucao stale era invisivel ao
  `reconcile-wave` (noop em onda fechada) e fazia o resume re-executar etapa
  concluida. Prosa dos dois orquestradores agora EXIGE `--advance` ao
  concluir etapa. Testes: cenarios `end_advance_*` + `sqlite_end_advance_*`
  em `tests/test_state-ondas.sh` (paridade de backend).
- **Tool MCP `close_wave` com `advance`/`terminal_phase`** (FR-008 da
  wave-close-advance): paridade Bash↔MCP — sem isso o caminho MCP nao
  cumpriria o novo contrato de fechamento. Validacao semantica permanece no
  helper (fonte unica de regra). Servidor `cstk-state` 0.4.0 → 0.5.0.
- **`SECURITY.md` + secao Security nos READMEs (EN/pt-BR)**: politica de
  seguranca consolidada — o que cada um dos 3 hooks faz (incluindo o porque
  do matcher `*` do tick), o que o bash-guard bloqueia e quando, integridade
  de release (sha256 fail-closed + allowlist fixa de hosts, tabela classico
  vs plugin), manejo de dados 100% local e confinamento do servidor MCP.
- **Screenshots no README (EN/pt-BR)**: hero (`panel-exec` — timeline de
  ondas com custo real por onda) + galeria em `docs/screenshots/` (painel,
  `cstk recall`, `review-features`, `cstk doctor`). Fecha o criterio
  "Screenshots" de diretorios de plugins.

### Changed

- **`reconcile-wave` fecha e avanca num unico write** (FR-005 da
  wave-close-advance): o ramo de recuperacao com proxima fase usa
  `end --advance --advance-from` em vez de `end` + dois `set` separados —
  um crash entre "fechar" e "avancar" nao pode mais produzir onda fechada
  com ponteiro stale (exatamente a variante que a guarda de idempotencia
  tornava invisivel). Semantica do `--phase` pinado preservada.

### Fixed

- **`report.sh` secao 4 quebrava com opcoes estruturadas** (issue #115): o
  protocolo clarify-asker/answerer registra bloqueios humanos com
  `--opcoes-recomendadas` em formato `[{rotulo, descricao}]`, e a renderizacao
  assumia array de strings (`map("- " + .)`) — o `emit` inteiro morria com
  exit 5 ("string and object cannot be added"), zerando o relatorio terminal
  da onda. Agora ambos os formatos renderizam (`- (rotulo) descricao` /
  `- texto`). Regressao em `tests/test_report.sh`, com bloqueios registrados
  via `bloqueios.sh` real (mesma classe do fix anterior de `references`).

## [7.3.3] - 2026-08-13

Defesa em profundidade do `cstk serve` para a issue
[#113](https://github.com/JotJunior/cstk/issues/113) (painel nao
instalava em Node 24): o fix de fato e o bump do `better-sqlite3` para
`^12.4.1` no cstk-panel 0.28.0 (prebuilds para Node 20/22/23/24); aqui
entram as guardas do lado do cstk para que a combinacao errada de Node
falhe cedo e nunca destrua uma instalacao funcional.

### Fixed

- **`--update`/`--reinstall` sem janela de destruicao** (`cli/lib/serve.sh`):
  o `--update` fazia `rm -rf` do painel instalado ANTES de instalar a versao
  nova — se o `npm install` da nova falhasse (caso real da #113: Node 24 x
  `better-sqlite3` 9.6.0), o usuario ficava sem painel nenhum. Agora a nova
  e instalada em staging irmao e so entra no lugar apos sucesso; falha
  mantem a instalada (aviso em stderr) e o painel ainda sobe. No
  `--reinstall`, o preflight de Node roda ANTES do `rm -rf`.

### Added

- **Preflight de Node no install** (issue #113): antes de qualquer download,
  `cstk serve` valida que o major do Node corrente esta na faixa suportada
  pelo painel (20/22/23/24 — espelho dos engines do cstk-panel >= 0.28.0 /
  prebuilds do better-sqlite3 12.x) e falha cedo com mensagem acionavel
  (`use uma versao suportada (ex.: nvm use 22)`) em vez de vazar centenas de
  linhas de node-gyp. Node indetectavel nao bloqueia (aviso + prossegue).
- **Deteccao de mismatch de ABI** (sugestao da #113): o install grava o
  major do Node usado em `.panel-node-major` (ao lado do `.panel-version`);
  starts subsequentes sob major diferente falham cedo orientando `nvm use
  <major>` ou `cstk serve --reinstall`, em vez de estourar erro cru de
  dlopen do modulo nativo. Instalacoes antigas (sem o arquivo) seguem sem
  checagem — o valor nunca e inferido.

## [7.3.2] - 2026-08-12

Sincroniza a documentacao de entrada com o estado real do toolkit: o
README.pt-BR estava varias versoes atras do ingles (nem mencionava a
distribuicao via plugin nativo, v7.0.0), e as features 7.2.0 (plan-usage)
e 7.3.0 (`--reopen`) nao apareciam em documentacao nenhuma fora do
changelog. Release 100% docs — zero mudanca de codigo, skill ou contrato.

### Changed

- **README.pt-BR.md em paridade com o ingles.** §Estrutura atualizada para o
  layout `plugins/` + `marketplace.json` (relocacao da v7.0.0, antes ainda
  mostrava `global/`/`language-related/`); secao nova "Via plugin do Claude
  Code (nativo, sem binario)" com a tabela comparativa classico × plugin;
  secao de hooks com `--remove-classic`, dedup "plugin vence" e o paragrafo
  de copia stale; nota do wrapper de telemetria opt-in do `cstk install`
  (v6.9.0).
- **Novidades 7.2.0/7.3.0 documentadas nos dois idiomas.** READMEs ganham a
  subsecao do gauge de uso do plano (`cstk statusline` + `cstk plan-usage`)
  e o paragrafo do modo `--reopen` na trilha avancada; `docs/cstk-usage*.md`
  ganha a secao completa do plan-usage (flags conferidas contra
  `cli/lib/plan-usage.sh`, semantica NULL-nunca-zero, throttle FR-010);
  `docs/agente-00c*.md` ganha a subsecao "Reabrindo uma feature concluida
  (`--reopen`)" + linha nova na tabela de comandos do feature-00c, com links
  para `docs/specs/feature-reopen/` e seus contratos.
- **CONTRIBUTING.md (2 idiomas).** Diagrama de distribuicao ganha o segundo
  caminho oficial (marketplace → plugin nativo → Claude Code); referencias
  stale a `language-related/` atualizadas para `plugins/cstk-language-go/`.
- **PRIVACY.md.** Linha nova na tabela de dados para o gauge de plano
  (tabela `plan_usage` no `knowledge.db`, opt-in via `cstk statusline
  install`, default desligado); effective date 2026-08-12.

### Fixed

- **Contagem "29 skills" no comentario do `--profile all`** corrigida para
  28 (21 globais + 7 Go) nos dois READMEs — a tabela de perfis ja dizia 28 e
  o comentario divergia. Badge SemVer `5.x` → `7.x` tambem nos dois.
- **Link quebrado da spec enforced-guards** em `docs/agente-00c*.md`:
  apontava `specs/enforced-guards/`, que nao existe desde o archive —
  corrigido para `specs/_archived/2026-07-28-enforced-guards/`.

## [7.3.1] - 2026-08-12

Fecha duas issues abertas automaticamente pelo agente-00C durante execucoes
reais e confirmadas como defeitos vivos na triagem: o `drift.sh` nao
funcionava sob o backend SQLite (hoje o default), e um fallback de branch
default em `commit-mode.sh` era inalcancavel por semantica de exit status de
pipe — fazendo o finalize pular push+PR em silencio.

### Fixed

- **`drift.sh` backend-agnostico (#101, supersede #81).** O script estava
  cravado em `state.json` — o proprio cabecalho registrava o adiamento
  ("mutadores fora do escopo do porte 2.1.3"), que virou defeito quando o
  SQLite passou a backend default: `drift.sh init` abortava com "state.json
  ausente" em qualquer projeto novo, derrubando a deteccao de drift do
  agente-00c. Leitores (`aspectos`, `debug`) agora materializam via
  `state_read_materialize` como o `check` ja fazia; `init` grava os 3 campos
  num unico envelope multi-campo de `state-rw.sh set` (um set por campo
  abriria tres transacoes sob SQLite, com janela de estado parcial);
  `mark-touched` calcula o array novo do estado materializado e grava pela
  interface canonica. Helpers JSON-only sem chamador removidos — o proprio
  `test_state-parity-sweep` acusou a entrada morta da allowlist apos o
  porte, e ela saiu junto. Travas de regressao: 2 cenarios novos em
  `tests/test_drift.sh` sob `state_backend=sqlite`, incluindo o assert de
  que o mutador nao cria `state.json` fantasma.
- **Fallback de branch default alcancavel em `commit-mode.sh` (#98).**
  `var=$(git symbolic-ref ... | sed ...) || var="main"` nunca cai no
  fallback: o exit status de um pipe e o do ULTIMO comando, e o `sed` sai 0
  com entrada vazia. Em repo sem `origin/HEAD`, `_default` ficava VAZIO,
  `git rev-list "..branch" --count` degenerava para 0 e o `finalize`
  concluia "sem commits novos" — pulando push+PR em silencio (mesma familia
  dos sug-007/sug-008). As 3 ocorrencias reescritas com captura em duas
  etapas, tornando o exit do `symbolic-ref` testavel e o fallback real.
  Trava de regressao: guard estatico em `tests/test_commit-mode.sh` que
  reprova o idioma de fallback-apos-pipe em qualquer ponto do script.

### Changed

- **`.gitignore`**: ignora `.mcp*` (config local de MCP, por maquina/sessao)
  e `*.docx`/`*.pptx` em qualquer diretorio.

## [7.3.0] - 2026-08-11

Uma feature concluída era um beco sem saída: reinvocar `/feature-00c` com o
mesmo short-name morria no init porque o estado já existia, e a única saída
era editar estado à mão ou abrir uma feature paralela — fragmentando a spec e
perdendo a identidade do que é, conceitualmente, a mesma capacidade. Esta
release adiciona o modo de reabertura e corrige dois defeitos de contrato dos
commands 00c que só apareciam sob backend SQLite.

### Added

- **Modo de reabertura: `/feature-00c "<incremento>" --reopen=<short-name>`.**
  Preserva a execução anterior como round imutável, inicia execução nova
  apontando para ela, restaura a spec arquivada para receber o incremento e
  emite parecer advisory (reabrir vs criar feature nova) com bloqueio humano
  antes de tocar disco.
- **`state-rounds.sh`** (`next-label`, `rotate`, `recover`, `list`) — primitiva
  de rotação. O commit da rotação é um único `mv` de diretório (o único
  primitivo atômico do POSIX), com journal + staging; `recover` resolve
  interrupção por comando, sem edição manual de arquivo. Rounds numerados com
  zero-padding (`r01`, `r02`) para ordenação lexicográfica correta em POSIX.
  Cobertura: `tests/test_state-rounds.sh` (18 cenários).
- **`commit-mode.sh probe-pending-work`** — sonda de trabalho não integrado
  (branch não mesclada na default, PR aberto). Fail-closed por contrato: um
  campo só recebe valor concreto de leitura bem-sucedida e parseada; qualquer
  outro desfecho mantém `unknown` + `probe_status=skipped-*`, nunca infere
  `merged=no` a partir de falha.
- **`next-task-id.sh --phase`** — calcula o próximo número de FASE, consumido
  pelo append de backlog na reabertura.

### Changed

- **`specify`**: a §0.0 passa a herdar também a decisão da §0.4 quando há
  contexto de reabertura (`.previous_round`), e a nova §0.5 grava o incremento
  como `## Delta Requirements` na spec existente em vez de criar spec paralela.
  Mudança aditiva e gated — o fluxo sem reabertura permanece idêntico (zero
  linhas removidas no diff da skill).
- **`create-tasks`**: detecta reabertura e APENDE uma fase nova ao `tasks.md`
  em vez de regenerar, preservando as tarefas já concluídas.
- **`cli/lib/recall.sh`**: namespace de proveniência por round no `--reindex`,
  para que rounds preservados nunca sejam contados como execução ativa nem
  dupliquem contagem, e varredura irmã para `state.db` (rounds em backend
  SQLite eram invisíveis à reconstrução do índice).

### Fixed

- **O pre-flight do `/feature-00c` oferecia um caminho inalcançável.** O item 6
  apresentava "(a) retomar a partir da spec existente", mas o init morria logo
  depois — nenhuma opção oferecida ao operador pode terminar em aborto do
  próprio fluxo que a ofereceu. A mensagem de erro também citava comandos do
  escopo errado (`/agente-00c-*` em vez dos de feature).
- **Semântica do lock invertida no `/feature-00c-resume`.** O texto mandava
  `if state-lock.sh check ...; then abortar`, mas `check` sai `0` quando o lock
  está LIVRE e `3` quando está DETIDO — abortava toda retomada com lock livre e
  prosseguia com lock ocupado. Lock órfão (dono morto) é o caso normal entre
  ondas, já que o processo do `acquire` anterior saiu; o caminho correto é
  `acquire || acquire --force`, que só readquire com dono morto e recusa com
  dono vivo.
- **`/feature-00c-resume`, `/feature-00c-abort` e `/agente-00c-abort` recusavam
  o backend SQLite.** Exigiam `state.json`, que não existe sob `state.db`:
  qualquer execução iniciada após `cstk state enable-sqlite` era recusada com
  exit 6 (resume) ou exit 1 (abort). Checagem obsoleta desde a v6.3
  (`state-db-runtime-parity`); o `feature-00c.md` inicial já aceitava os dois
  backends, resume e abort ficaram para trás. Trava de regressão em
  `tests/test_00c-state-backend-contract.sh` (9 cenários).
- **Nota de integridade sob SQLite.** `sha256-verify` é no-op quando o backend
  é `state.db` (a integridade vem de `PRAGMA integrity_check`); o texto do
  resume agora diz isso, para que exit `0` no passo 3 não seja lido como "hash
  conferido".

## [7.2.1] - 2026-08-10

`cstk statusline install` da 7.2.0 escrevia um `settings.json` que o Claude
Code REJEITA — e o harness descarta o arquivo INTEIRO quando encontra uma
chave invalida, nao so a chave. Quem rodou o comando ficou sem
`permissions`, `mcpServers` e todo o resto das proprias configuracoes.

### Fixed

- **`statusLine.type` obrigatorio.** O instalador gravava
  `{"statusLine": {"command": "..."}}`, e o schema do harness exige
  `{"statusLine": {"type": "command", "command": "..."}}`. Sintoma no
  proximo `claude`: `Settings Error — statusLine.type: Invalid value.
  Expected one of: "command"` e o aviso de que "files with errors are
  skipped entirely". A causa raiz foi inferir o contrato pelo nome do campo
  em vez de verifica-lo — o mesmo erro que a Constitution VI proibe para
  dado factual, aplicado a um schema. Corrigido nos TRES pontos de escrita:
  merge em arquivo existente, criacao de arquivo novo, e a instrucao de
  colagem manual usada quando `jq` esta ausente.
- **`install` agora REPARA o estado quebrado.** O check de idempotencia
  comparava so `statusLine.command`; com o comando ja correto e o `type`
  ausente, saia por "ja instalado, nada a fazer" e deixava o operador
  travado sem remediacao pelo proprio comando. Agora `type` correto e
  pre-condicao do no-op. O reparo seta campo a campo (`.statusLine.type` e
  `.statusLine.command`) em vez de substituir o objeto, entao subchaves do
  operador como `padding` sobrevivem, e a customizacao previa em
  `CSTK_STATUSLINE_INNER_COMMAND` e mantida sem aninhar wrapper.
- **`status` reporta o estado invalido.** Antes dizia "ativo" para um
  `settings.json` que o harness estava descartando. Agora imprime
  `INVALIDO` com a remediacao, e sai 1.
- **Permissao do `settings.json` preservada.** O `mv` do arquivo temporario
  carregava o modo do `mktemp` para o destino. Agora o modo original e lido
  antes (`stat -f %Lp` BSD, `stat -c %a` GNU) e reaplicado; sem nenhum dos
  dois, cai em `0600` — o mais restritivo, nunca afrouxa por engano.

## [7.2.0] - 2026-08-10

Captura do gauge de uso do plano (`/usage`) sem credencial OAuth: o
harness ja envia `rate_limits.five_hour`/`seven_day` no payload da
`statusLine.command` a cada render — a feature so precisava ler o que
ja estava passando, persistir localmente e expor consulta (Constitution
IV, 100% local).

### Added

- **`cstk statusline install`/`status`** (`cli/lib/statusline.sh`,
  NOVO). `install` escreve/atualiza `statusLine.command` em
  `${HOME}/.claude/settings.json` apontando para
  `<catalog>/skills/agente-00c-runtime/hooks/statusline-plan-usage.sh`;
  se ja existir um comando customizado, o valor original e preservado
  em `CSTK_STATUSLINE_INNER_COMMAND` (nunca sobrescrito
  silenciosamente) e encadeado como pass-through obrigatorio do
  stdout. Idempotente — rodar `install` 2x nao aninha wrapper sobre
  wrapper.
- **`cstk plan-usage`** (`cli/lib/plan-usage.sh`, NOVO): uso mais
  recente capturado, por escopo (`five_hour`/`seven_day`), com
  `--json`/`--db PATH`. Campo sem medicao imprime `nao medido`
  (texto) / `null` (JSON) — nunca `0` fabricado (Principio VI/dec-029).
- **`cstk plan-usage history`** (mesmo arquivo): serie temporal por
  escopo, reusando literalmente `--scope`/`--limit`/`--since` de `cstk
  usage` (dec-014 — sem convencao nova de paginacao/cursor).
- **Tabela `plan_usage`** no `knowledge.db` (migracao aditiva
  `RECALL_SCHEMA_VERSION` 13→14, `cli/lib/recall.sh`): grava uma linha
  por escopo (`five_hour`/`seven_day`) quando o hook novo
  `statusline-plan-usage.sh` observa `rate_limits` no payload da
  statusline. Ausencia TOTAL de `rate_limits` nunca gera linha
  (dec-029); ausencia PARCIAL de um campo dentro de um escopo presente
  grava `NULL` explicito, nunca `0`. Throttle descarta persistencia
  redundante comparando sempre contra o ULTIMO registro persistido
  daquele escopo, com tolerancia de 2 casas decimais em
  `used_percentage` (ruido de ponto flutuante do harness nao gera
  linha nova) — FR-010.

Detalhes de contrato/schema: `docs/specs/plan-usage-capture/contracts/`
e `docs/specs/plan-usage-capture/data-model.md`.

### Fixed

- **`tool_calls` era contado em DOBRO em projeto com o cstk instalado
  como plugin.** `guard-hooks-status.sh` so procurava os hooks na copia
  classica (`<projeto>/.claude/hooks/` + `settings.json`) e era cego ao
  `hooks/hooks.json` do plugin — o caminho que a propria v7 tornou
  canonico, e que `cstk hooks install` ja privilegia ao pular o
  provisionamento classico por dedup ("plugin vence"). Consequencia
  funcional: `tick-mode` devolvia `manual`, o orquestrador tickava na
  mao, o hook do plugin tickava tambem, e `state-ondas.sh end` soma as
  duas fontes (ticks manuais + linhas do sidecar). Toda onda fechava com
  ~2x o numero real de tool calls, e o budget de onda disparava com
  metade do trabalho feito. O `check` tambem acusava "3 de 3 hooks NAO
  estao ativos" e mandava rodar `cstk hooks install`, que respondia
  "plugin ja prove — pulando": um loop de remediacao que nao remediava
  nada. Agora o script consulta o registro nativo (`CLAUDE_PLUGIN_ROOT`,
  ou `installed_plugins.json` + `enabledPlugins` de `settings.json`,
  espelhando `cli/lib/plugin-detect.sh`), reporta
  `present/registered/current` para hook provido pelo plugin e devolve
  `hook` no `tick-mode`. Degradacao assimetrica preservada: `jq` ausente,
  registro ilegivel ou plugin desabilitado => "plugin nao prove", que e o
  comportamento anterior byte-a-byte — nunca se afirma cobertura sem ter
  lido o `hooks.json`. Novo alerta quando plugin E copia classica estao
  ativos ao mesmo tempo (o hook roda duas vezes de verdade).
  **Nao ha correcao retroativa**: `tool_calls` ja gravado na
  `knowledge.db` de execucoes anteriores permanece inflado — nao ha como
  separar tick manual de tick de hook depois do fato, e estimar seria
  inventar dado.
- **`test_setup.sh` reprovava por causa desta propria versao.** O cenario
  `scenario_dispatch_setup_wiring` verificava o wiring de `setup` no case
  generico de `cli/cstk` com a regex `\|setup\)$` — ancorada no FIM da
  linha, o que exigia que `setup` fosse a ULTIMA alternativa. Isso nunca
  foi invariante: bastou esta versao acrescentar `plan-usage` depois dela
  para o cenario reprovar com o dispatch perfeitamente intacto. A regex
  passa a aceitar `setup` em qualquer posicao (`\|setup[|)]`). Achado ao
  rodar a suite completa antes do release — a pipeline da feature tinha
  rodado `test_cstk-main.sh`, que nao cobre este cenario.
- **`test_recall.sh` reprovava com `state_backend=sqlite`.** Os cenarios
  `ctx_15`/`ctx_15b` chamavam `state-rw.sh init` e liam o resultado com
  `jq` direto em `state.json` — arquivo que nao existe no backend SQLite,
  default desde a v6. Passam a ler via `state-rw.sh read` (agnostico a
  backend). O `ctx_15b` era o caso mais insidioso: o `jq` falhava, um
  `|| _ndec=0` engolia o erro e a assercao `= 0` passava TRIVIALMENTE —
  verde sem ter verificado nada. Falha de leitura agora reprova.

## [7.1.1] - 2026-08-09

`~/.claude/skills/` e espaco COMPARTILHADO — plugins da Anthropic, skills
de terceiros, skills locais do operador. O `cstk doctor` tratava tudo que
estava la como potencialmente seu, e isso vazava em dois pontos que,
somados, tornavam o comando inutil como gate: bastou 13 skills da
Cloudflare aparecerem no disco para ele passar a sair `1`
permanentemente, sem nenhuma acao possivel pelo operador.

### Fixed

- **`ORPHAN` deixa de contar como drift.** Continua LISTADO (some do
  gate, nao da visibilidade), mas nao afeta o exit. Isso apenas alinha o
  exit ao que o codigo ja fazia: `--fix` NUNCA teve reparo para `ORPHAN`
  — sempre preservou — entao o gate cobrava do operador uma acao que nao
  existia. `cstk doctor || exit 1` volta a ser utilizavel num
  `~/.claude/skills` compartilhado.
- **`Distribution Paths` para de hashear o diretorio inteiro.** A
  comparacao entre catalogo classico e catalogo do plugin passa a usar
  `hash_dir_catalog` (funcao NOVA em `cli/lib/hash.sh`), restrita aos
  nomes do manifest do cstk e ignorando `evals/` e `.DS_Store`. As
  `evals/` sao removidas do tarball por `scripts/build-release.sh`
  ("Remover fixtures dev-only") mas existem no plugin, que vem do repo
  git — verificado: zero entradas `evals/` no tarball oficial da v7.1.0.
  Sem esse recorte a secao acusava `diverged` ETERNAMENTE, com os dois
  catalogos identicos no que e do cstk.

### Nao alterado (deliberado)

- **`hash_dir` fica intocado.** Ele alimenta `source_sha256` no manifest;
  mudar sua saida marcaria todas as skills instaladas como `EDITED` de
  uma vez. `hash_dir_catalog` e aditiva e usada SO pela comparacao entre
  caminhos de distribuicao.
- **O sinal real segue gateando**: `EDITED`/`MISSING` continuam contando
  como drift, e plugin (ou classico) genuinamente stale continua
  reportando `diverged`. Ha cenario dedicado para cada caso.

## [7.1.0] - 2026-08-09

O dedup entre o caminho classico e o plugin era PASSIVO: `cstk hooks
install` pulava o provisionamento ("plugin vence") e mandava o operador
remover o registro classico na mao. Projeto que ja tinha esse registro
seguia com AS DUAS camadas ativas, e desfazer isso significava editar
`settings.json` a mao — arriscando levar junto hook de terceiro.

### Added

- **`cstk hooks install` remove o registro classico duplicado.** Quando o
  plugin `cstk` ja prove os hooks E o projeto ainda tem registro classico
  em `.claude/settings.json`, o comando detecta a duplicidade e PERGUNTA
  se pode remover. Remove APENAS as entradas dos 4 hooks do runtime 00c
  (casadas pelo caminho do comando): hooks de terceiros no mesmo bloco e
  todas as demais chaves do arquivo (`permissions`, `env`, ...) sao
  preservados; grupos que ficam sem hook nenhum sao podados e `.hooks` so
  e removido se ficar vazio. Backup obrigatorio em
  `settings.json.bak-pre-dedup` antes de qualquer escrita — falha ao
  gravar o backup ABORTA a remocao. Escrita atomica (`mktemp` + `mv`).
- **Flag `--remove-classic`** em `cstk hooks install`: remove sem
  perguntar, para script/CI. Sem TTY e sem a flag, o bloco e MANTIDO com
  aviso citando a flag — `settings.json` e do operador e nao e reescrito
  sem consentimento explicito. Resposta vazia (Enter) tambem mantem: acao
  destrutiva nunca e o default, mesmo padrao de `_setup_prompt_yn`.

### Changed

- **Remediacao de `duplicated-hooks` no `cstk doctor`** deixa de mandar
  editar `settings.json` a mao e passa a apontar `cstk hooks install`
  (com `--remove-classic` para o modo nao-interativo).

### Nao alterado (deliberado)

- **Plugin habilitado porem incompleto** (sem `hooks/hooks.json`
  materializado) continua provisionando o caminho classico e NAO tem o
  registro removido — remover ali deixaria o projeto sem guarda nenhuma,
  o pior resultado possivel do dedup (achado F4 / dec-027 da feature
  `claude-plugin-packaging`). Coberto por cenario dedicado.

## [7.0.1] - 2026-08-09

Dois defeitos observados em campo no mesmo projeto-alvo, com o mesmo
sintoma visivel (numero que some do painel) e causas sem nenhuma relacao
entre si. O primeiro nao era so perda de metrica: deixou a guarda
fail-closed inerte por ~25h.

### Fixed

- **Hooks 00c cegos por deriva de cwd.** O `.cwd` do payload do harness e
  o diretorio corrente do shell da sessao, nao a raiz do projeto — e ele
  gruda em qualquer subdiretorio assim que o agente roda `cd sub && ...`
  (o cwd do Bash persiste entre tool calls) e nao volta sozinho. Enquanto
  durava a deriva, o pre-check inline dos 4 hooks saia 1 em toda tool
  call: `pretooluse-bash-guard.sh` (fail-closed POR DESENHO) ficava
  inerte sem registrar nada no `enforcement-log.jsonl`, e as ondas
  fechavam com `tool_calls=0`. O pre-check virou resolvedor de raiz
  (builtins puros, preserva SEC-H1): cwd exato → ancestrais → para em
  `$CLAUDE_PROJECT_DIR`, diretorio com `.git`, `/` ou teto de 16 niveis.
  `$CLAUDE_PROJECT_DIR` e consultado como candidato POR ULTIMO — havendo
  state alcancavel por cwd/ancestrais a env var nao consegue sombrea-lo
  (numa guarda fail-closed, sombrear seria vetor de bypass); como
  fronteira superior, so restringe. Passam a usar a raiz resolvida:
  state-dir, whitelist do operador, `enforcement-log.jsonl` e resolucao
  do catalogo `project`. Em `posttooluse-loose-usage.sh` a identidade
  (`process_key` / `project_path`) usa ancora SEPARADA
  (`$CLAUDE_PROJECT_DIR`), porque consumo avulso ocorre justamente onde
  nao ha state 00c. Cobertura em `tests/test_pretooluse-bash-guard.sh`,
  `test_posttooluse-tool-call-tick.sh`, `test_posttooluse-agent-usage.sh`
  e `test_posttooluse-loose-usage.sh`.
- **`otel_usage: null` deixa de ser mudo.** O motivo da ausencia sempre
  foi conhecido no fechamento da onda e sempre foi descartado pelo
  `2>/dev/null` com que `_so_otel_delta` invoca o `otel-usage.sh` — o
  operador ficava com "s/ dado" no painel e nenhuma pista. `otel-usage.sh
  delta` ganha `--reason-file PATH`, que deposita um slug estavel
  (`exporter-trocou`, `sem-snapshot`, `sessoes-ambiguas`,
  `formato-antigo`, `sem-crescimento`, `jq-ausente`, `falha-join`); sem a
  flag, o comportamento e byte-a-byte o anterior. `state-ondas.sh end`
  persiste o slug: chave achatada `.waves[-1].otel_absent_reason` no
  backend JSON e catch-all `extra_fields` sob SQLite, sempre por MERGE
  (o campo e compartilhado com `touched_key_aspects`). Cobertura em
  `tests/test_otel-usage.sh` e `tests/test_state-ondas.sh`.

### Changed

- **A guarda de Bash passa a valer em subdiretorios do projeto-alvo.**
  Consequencia direta do fix de escopo: comando que viola regra rodado de
  um subdiretorio agora e negado, onde antes passava sem avaliacao. E o
  comportamento pretendido desde a feature `enforced-guards`, mas aparece
  como endurecimento para quem convivia com o defeito.

### Nao incluido (deliberado)

- **Motivo da ausencia OTel no painel.** Levar o slug ate o `cstk-panel`
  exige coluna nova na `knowledge.db` (`RECALL_SCHEMA_VERSION` 13 → 14) e
  o painel valida schema contra allowlist RIGIDA (`DEFAULT_SCHEMA_VERSIONS`
  termina em `'13'`): bumpar sem release coordenada derruba o painel
  inteiro com `schema-mismatch`. Fica para release conjunta, painel
  primeiro. Nesta versao o motivo e legivel direto do `state.json` /
  `state.db`.

## [7.0.0] - 2026-08-08

**BREAKING** — feature `claude-plugin-packaging`. O catalogo do toolkit
(skills, commands, agents, hooks) agora tambem e instalavel pelo mecanismo
NATIVO de plugins do Claude Code — uma segunda forma OFICIAL de entrega,
lado a lado com o caminho classico via `cstk` (nao um terceiro mecanismo
paralelo). O layout de codigo-fonte do repositorio foi relocado para
tornar isso possivel: `global/` → `plugins/cstk/` e
`language-related/go/` → `plugins/cstk-language-go/`.

Por que MAJOR: quem consome os diretorios do repositorio diretamente
(scripts, CI, integracao propria fora do `cstk`) referenciando
`global/skills/...` ou `language-related/go/...` **quebra** — os paths
mudaram de lugar (git mv puro, conteudo interno inalterado). Quem instala
via `cstk install`/`cstk update` **nao e afetado**: o binario resolve os
paths novos internamente e a instalacao final em `~/.claude/` continua
com a mesma estrutura flatten de sempre.

### Added

- **Distribuicao via plugin nativo do Claude Code** — `/plugin marketplace
  add JotJunior/cstk` + `/plugin install cstk@cstk` (e opcionalmente
  `cstk-language-go@cstk`) habilita skills, os 6 commands `/agente-00c*`/
  `/feature-00c*`, agents e os 3 hooks de guarda enforced
  (`pretooluse-bash-guard`, `posttooluse-tool-call-tick`,
  `posttooluse-agent-usage`) **sem nenhum passo manual de `cstk hooks
  install`** — confirmado empiricamente via spike descartavel isolado
  (dec-037): uma sessao nova com o plugin ja habilitado dispara os hooks
  na primeira tool call. `posttooluse-loose-usage.sh` (opt-in de
  privacidade) foi deliberadamente deixado fora do `hooks.json` do
  plugin — nunca vira default so por habilitar o plugin.
- **`.claude-plugin/marketplace.json`** com 2 entradas (`cstk` — catalogo
  default; `cstk-language-go` — perfil Go) e um `plugin.json` por plugin,
  validados por gate de CI deterministico (invariantes MP-1..MP-6).
- **`cli/lib/plugin-detect.sh`** — deteccao read-only do plugin
  (instalado + habilitado, via `~/.claude/plugins/installed_plugins.json`
  + `~/.claude/settings.json`), consumida por `hooks.sh`/`setup.sh`/
  `doctor.sh`. Falha de deteccao (JSON ilegivel, `jq` ausente) degrada
  sempre para "nao habilitado" — nunca suprime a camada classica de
  guardas.
- **Dedup em `cstk hooks install`/`cstk setup`**: quando o plugin esta
  instalado, habilitado e com `hooks/hooks.json` materializado, o snippet
  classico deixa de ser registrado em `settings.json` (evita duplicar o
  efeito da guarda — "plugin vence"); faltando a materializacao, o
  provisionamento classico segue normal com aviso de inconsistencia
  (nunca deixar um projeto sem nenhuma guarda por um falso-positivo de
  deteccao).
- **Secao `Distribution Paths` em `cstk doctor`** (emitida somente quando
  o plugin e detectado — zero ruido para quem nao usa plugin): 6 estados
  (`classic-only`/`plugin-only`/`aligned`/`diverged`/`duplicated-hooks`/
  `undetermined`) com remediacao acionavel por estado; criterio de
  alinhamento e sempre `hash_dir` do conteudo, nunca o campo `version` do
  registro nativo do harness (observado como `"unknown"` em registro
  real).
- **Nota de escopo em `cstk update`/`cstk self-update`** quando o plugin e
  detectado, evitando que o operador suponha que um comando atualizou o
  que pertence ao outro mecanismo.
- **`_resolve-root.sh`** — helper dual-path que resolve a raiz do runtime
  tanto via `${CLAUDE_PLUGIN_ROOT}` (consumidores gerais) quanto via
  diretorio-irmao em modo `strict` fail-closed (`pretooluse-bash-guard.sh`),
  adotado nos 6 scripts que hardcodavam o path do runtime.

### Changed (BREAKING)

- **Relocacao de diretorio-fonte**: `global/skills/` → `plugins/cstk/
  skills/`, `global/commands/` → `plugins/cstk/commands/`,
  `global/agents/` → `plugins/cstk/agents/`, `language-related/go/` →
  `plugins/cstk-language-go/`. Todos os paths hardcoded em `.sh`/`.md` do
  repositorio (scripts, testes, documentacao) foram atualizados;
  `scripts/build-release.sh` e `scripts/profiles.txt.in` publicam o
  tarball a partir do novo layout.
- **Modelo de integridade documentado por caminho** (`spec.md` Delta
  FR-017 de `guards-defense-in-depth`, achado `owasp-security` F1,
  MEDIUM): os dois caminhos de distribuicao sao comparaveis em forca de
  protecao, mas nao identicos em mecanismo (sha256 fail-closed + allowlist
  fixa de host no classico vs pin de `gitCommitSha` + dialogo de confianca
  do harness no plugin) — documentado explicitamente para nunca afirmar
  equivalencia que o toolkit nao aplica (Principio VI).

Migracao: quem so usa `cstk install`/`cstk update`/`cstk self-update` nao
precisa fazer nada. Quem clona o repositorio e referencia `global/` ou
`language-related/go/` diretamente deve atualizar para `plugins/cstk/` e
`plugins/cstk-language-go/`. Spec completa em
[`docs/specs/claude-plugin-packaging/`](docs/specs/claude-plugin-packaging/).

### Removed

- **Skill `initialize-docs` removida** (deprecation cumprida — anunciada na
  6.6.0 com remocao prevista para a v7). A hierarquia numerada 01-09 nao e
  mais criavel pelo toolkit; o layout canonico e `docs/briefing.md` +
  `docs/constitution.md` + `docs/specs/<feature>/`, criado pelas proprias
  skills `briefing`/`constitution`/`specify`. **O fallback de LEITURA do
  caminho legado `docs/01-briefing-discovery/briefing.md` permanece intacto**
  (projetos antigos seguem funcionando; coberto por
  `tests/test_pipeline.sh`). Removidos junto: o tip de deprecation em
  `tips/catalog.md`, a entrada no profile `complementary`
  (`scripts/profiles.txt.in`), `tests/test_scaffold.sh` e as mencoes em
  README/conventions/briefing SKILL (contagem: 21 skills globais). O help do
  `cli/lib/install.sh` (runtime) tambem foi atualizado — sync exige
  `cstk self-update`.

## [6.8.0] - 2026-08-07

Ajuste de UX no `cstk setup` a pedido do operador: o wizard estava verboso
demais no caminho feliz. O sucesso agora e silencioso — so as perguntas,
uma linha `[OK]` por area e o summary; o detalhamento completo migrou para
a nova flag `--verbose`. Erros e avisos continuam sempre visiveis.

### Changed

- **`cstk setup` silencioso por default** (`cli/lib/setup.sh`, PR #85).
  Sucesso mostra apenas: perguntas (modo interativo), uma linha
  `[OK] <area> — <resumo>` por area bem-sucedida (stderr, via
  `_setup_area_ok`) e o `SetupRunSummary` (stdout, inalterado). As ~25
  linhas de progresso `[info]` (status detectado, decisoes, instrucoes de
  telemetria, `outcome=`) agora so aparecem com `--verbose` (helper
  `_setup_info`). Erros e avisos (`log_error`/`log_warn`) — divergencia
  com remediacao em 2 etapas, jq/Docker ausente, diagnostico
  `doctor --deps` — aparecem SEMPRE, independente da flag. O rotulo
  FR-017 de escopo global (`state-backend`) segue exibido sempre que uma
  escrita global e possivel ou previewada (`status=not-configured`,
  inclusive `--dry-run`) e sempre em `--verbose`; quando nenhuma escrita e
  possivel, sai do modo silencioso (intencao do FR-017 preservada —
  contrato `contracts/cli-setup.md` §1/§3 atualizado). A linha `[OK]` da
  area de telemetria aponta `cstk setup --verbose` para as instrucoes de
  ativacao.

### Added

- **Flag `--verbose` no `cstk setup`** — restaura o progresso detalhado
  identico ao comportamento da 6.7.0. Cobertura:
  `tests/cstk/test_setup.sh` 24→26 cenarios (novos:
  `scenario_quiet_default_emits_ok_lines`,
  `scenario_verbose_flag_restores_progress`; 10 cenarios que asserem
  texto de progresso passaram a invocar com `--verbose`).

## [6.7.0] - 2026-08-07

Onboarding de projeto num comando só: o novo `cstk setup` substitui a
sequência manual `cstk hooks install` → `cstk state enable-sqlite` →
`cstk mcp install` → configuração de telemetria por um wizard interativo
idempotente, com detecção endurecida ("já configurado" só quando o registro
aponta para o script real do catálogo — nunca por mera presença de chave).
Feature conduzida pela pipeline feature-00c (spec/plan/checklists em
`docs/specs/cstk-setup/`; PR #83).

### Added

- **`cstk setup`** (`cli/lib/setup.sh`, novo; dispatch em `cli/cstk`).
  Wizard interativo com 4 áreas — hooks, state backend, MCP e telemetria —
  cada uma com detecção read-only ANTES de qualquer aplicação, delegando aos
  comandos existentes (`hooks_main install`, `enable-sqlite`, `_mcp_cmd_install`)
  sem reimplementar parsing. Precedência de modo `--dry-run` > `--yes` >
  interativo; gate de projeto = raiz de repositório git (worktrees contam);
  `SetupRunSummary` em stdout com ordem fixa das áreas, exit codes
  contratuais e declaração explícita do escopo verificado (só os 3 hooks
  obrigatórios são auditados; demais entradas do `settings.json` não).
  Defaults conservadores: loose-usage e state backend global (`[escopo]=global`,
  rótulo obrigatório) são opt-in — em `--yes`, loose-usage fica OFF e
  `enable-sqlite` só aplica quando `reason=` prova ausência de config prévia;
  área de telemetria é 100% read-only (diagnóstico via `otel-usage.sh
  preflight` + instruções do README, nunca escreve fora do projeto). MCP
  instala mesmo sem Docker (registro em `.mcp.json` é inerte; aviso emitido).
- **`guard-hooks-status.sh --verify-registration` e `--include-loose-usage`**
  (flags aditivas). `--verify-registration` adiciona 5ª coluna
  `canonical|divergent|indeterminate`: linha canônica exige path do catálogo
  E o token `"command"` na mesma linha (fecha linha-isca decorativa);
  `divergent` muda exit para 1 e o setup reporta remediação em 2 etapas
  (remover entrada, reinstalar) em vez de "already configured".
  `--include-loose-usage` emite 4ª linha TSV para o hook opcional sem afetar
  o exit. O setup consome as flags em chamadas SEPARADAS — o veredito dos 3
  hooks obrigatórios sai de chamada baseline sem flags, então runtime antigo
  degrada só a dimensão estendida (sem regressão).
- **`_mcp_registration_status`** (`cli/lib/mcp.sh`): classifica o registro
  `mcpServers.cstk-state` de `.mcp.json` em `configured|divergent|not-configured`;
  candidatos aceitos restritos a sufixo canônico
  `/skills/agente-00c-runtime/scripts/mcp-launch.sh` existente em disco
  (ambiente hostil não amplia o conjunto); stdout vazio nunca é resposta
  válida (fallback `divergent`).
- **Testes.** `tests/cstk/test_setup.sh` (novo, 24 cenários — inclui modo
  interativo real via stdin, dry-run sem side-effects, idempotência,
  telemetria sem escrita em `$HOME`); extensões em
  `tests/test_guard-hooks-status.sh` (28→38) e `tests/cstk/test_mcp.sh`
  (94→101); exemção de menção documentada no sweep de confinamento de
  `tests/cstk/test_serve-docker.sh` (`setup.sh` usa apenas `command -v docker`
  para texto de aviso — invocação funcional segue confinada a `mcp-docker.sh`).

## [6.6.0] - 2026-08-07

Duas frentes: (1) rastreio de consumo avulso — tokens/custo das sessões
interativas comuns do Claude Code, que ficavam invisíveis porque o
`cstk recall` só cobre ondas de orquestrador — via hook opt-in + subcomando
`cstk usage`; (2) oficialização do briefing canônico em `docs/briefing.md`
e deprecation formal do `initialize-docs` (remoção na v7).

### Added

- **`cstk usage` / `usage compare` / `usage prune`** (`cli/lib/usage.sh`,
  novo). `usage` lista consumo avulso por projeto/modelo (`--project`,
  `--since ISO`, `--json`); `compare` põe avulso vs pipeline lado a lado;
  `prune` remove segmentos fechados do sidecar + linhas `loose_usage` acima
  do TTL (`CSTK_LOOSE_USAGE_RETENTION_DAYS`, default `90`; `--dry-run`;
  segmentos abertos nunca são elegíveis). Campo sem medição imprime
  `nao medido` / `null` no `--json` — nunca `0` fabricado (Princípio VI).
  `usage.sh` nunca chama `sqlite3` direto: delega a `cli/lib/recall.sh`,
  único arquivo autorizado (mesma regra do `cstk recall`).
- **Hook de captura opt-in `posttooluse-loose-usage.sh`** +
  `cstk hooks install --with-loose-usage`. Registrado em snippet SEPARADO
  (`settings.loose-usage.snippet.json`) do dos 3 hooks obrigatórios —
  nunca bundlado sem a flag (default DESLIGADO). Throttle O(1) via
  `meta.tsv` (`CSTK_LOOSE_USAGE_INTERVAL_S`, default `300`); detecta
  execução 00c ativa (polaridade invertida de `_hook-active-exec.sh`) para
  não contar duas vezes o mesmo consumo; contrato de saída stdout/stderr
  sempre vazios, exit sempre `0`. Sidecar TSV em
  `~/.claude/cstk/loose-usage/<process_key>/seg-*/` com permissões
  restritivas (`700` diretórios, `600` arquivos).
- **`knowledge.db` schema v13** (migração `12 → 13`, aditiva): tabela
  `loose_usage` + `recall_prune_loose_usage` em `cli/lib/recall.sh`.
- **Docs e testes.** `docs/cstk-usage.md` (+ pt-BR), spec completa em
  `docs/specs/loose-usage-capture/`; `tests/cstk/test_usage.sh` e
  `tests/test_posttooluse-loose-usage.sh` novos, extensões em
  `tests/cstk/test_recall.sh` + `tests/cstk/test_hooks.sh`.

### Changed

- **Briefing canônico em `docs/briefing.md`.** Todos os leitores checam o
  caminho canônico primeiro e caem no legado
  `docs/01-briefing-discovery/briefing.md` só em fallback:
  `pipeline.sh detect-completion` (inclusive fallback `--projeto-alvo-path`),
  skills `briefing`/`clarify`/`plan`/`specify`/`execute-task`, orquestrador
  `agente-00c` e command `feature-00c`, docs e READMEs. A skill `briefing`
  passa a salvar no canônico e registra aviso quando encontra briefing
  apenas no caminho legado. Cenários novos em `tests/test_pipeline.sh`.

### Deprecated

- **`initialize-docs` (remoção planejada na v7).** A hierarquia numerada
  01-09 foi superada pelo layout SDD (`docs/briefing.md` +
  `docs/constitution.md` + `docs/specs/`), criado pelas próprias skills
  `briefing`/`constitution`/`specify` sem scaffold prévio. Marcação de
  deprecated no frontmatter/description da skill, READMEs, help do
  `cstk install` (profile `complementary`) e `tips/catalog.md`; a skill
  permanece instalável apenas para projetos legados. O pipeline aceita os
  dois layouts até a remoção.

## [6.5.1] - 2026-08-05

Fecha as issues #77 e #49, ambas do runtime dos orquestradores. A #77
bloqueava o gate FR-010A (clarify→plan) em qualquer execução feature-00c
sobre projeto com path Windows (drive-letter): `C:/Users/...` não era
reconhecido como absoluto e virava `<projeto>/C:/Users/...`, produzindo
`briefing_missing`/`constitution_missing` falsos com hash correto no
disco. A #49 (wave-commit staged ~45 untracked pré-existentes) já tinha o
fix proposto na issue implementado desde a v5.23.0 (`--untracked-files=all`
nos dois lados) — a análise achou as duas brechas residuais que explicam o
incidente: baseline stale sobrevivendo a uma captura best-effort falha, e
collation de locale divergente entre `sort` (snapshot) e `comm`
(stage-derived).

### Fixed

- **`feature-00c-preflight.sh` reconhece path absoluto Windows (#77).** O
  resolve de `prerequisites.briefing.path`/`constitution.path` agora casa
  `/*` E `[A-Za-z]:[/\\]*` — path com drive-letter deixa de ser
  concatenado ao `target_project_path`. Cenário novo
  `scenario_check_path_windows_drive_letter_nao_concatena` prova que o
  finding cita o path original sem prefixo do projeto.
- **`state-ondas.sh start` invalida o baseline da onda anterior (#49).**
  `commit-baseline.txt` é removido ANTES de qualquer early-return da
  captura best-effort: se a captura falhar, o arquivo fica ausente e
  `stage-derived` cai no fail-closed existente (untracked fora do
  staging), em vez de reusar baseline stale e vazar untracked
  pré-existente para o wave-commit. Cenário novo
  `scenario_issue49_start_invalida_baseline_stale_quando_captura_falha`.
- **`commit-mode.sh` fixa `LC_ALL=C` em todos os `sort`/`comm` (#49).**
  `snapshot` e `stage-derived` comparavam via `comm` listas ordenadas sob
  o locale herdado de cada invocação — collation divergente (ex.: pt_BR
  ordena `a.txt` antes de `Z.txt`) fazia linhas do baseline não casarem e
  untracked pré-existente "vazar" como novo. Cenário novo
  `scenario_issue49_collation_c_entre_snapshot_e_stagederived` roda
  snapshot sob `en_US.UTF-8` e stage-derived sob `C` e prova o roundtrip
  limpo.

## [6.5.0] - 2026-08-04

`tool_calls` estava zerado em TODAS as ondas desde o cutover
`state.json` → `state.db` (03/ago). As cópias dos hooks em
`<projeto>/.claude/hooks/` são snapshots do dia do provisionamento e nada
as reconcilia com o catálogo: os projetos seguiram com o
`posttooluse-tool-call-tick.sh` de julho, que só sabe detectar execução
ativa lendo `state.json`. Sob backend SQLite o hook não enxerga a
execução, sai mudo, e o sidecar `tool-call-ticks.log` nunca é criado. As
duas guardas que deveriam pegar isso falharam juntas: `check` só olhava
*present + registered* (cópia stale passava como saudável) e `tick-mode`
respondia `hook`, então o orquestrador também não tickava na mão. Esta
release torna a cópia stale visível e faz a métrica sobreviver até o
reprovisionamento.

### Added

- **`guard-hooks-status.sh check`: 4ª coluna `current|stale|unknown`.** A
  cópia do projeto é comparada byte-a-byte (`cmp`) com a do catálogo
  (`CSTK_HOOKS_CATALOG_DIR` > sibling `../hooks` > `$HOME`). `stale`
  reprova com exit 1 e diagnóstico próprio; a guarda stale
  (`pretooluse-bash-guard.sh`) ganha alerta destacado, em paridade com o
  alerta de guarda inativa — copia stale roda regras de uma versão
  anterior, o que é problema de segurança, não só de métrica.
- **Invariantes INV-6 e INV-7 em `tests/test_guard-hooks-status.sh`** — 8
  cenários novos (28 no total), incluindo o anti-contagem-dupla e a
  reprodução do bug de campo (3 hooks present+registered porém stale).

### Changed

- **`guard-hooks-status.sh tick-mode` rebaixa para `manual` por cegueira de
  backend.** No par exato *cópia que não referencia `_hook-active-exec.sh`*
  + *projeto com `state.db`*, o hook nunca ticka: o orquestrador volta a
  tickar na mão e a métrica sobrevive sem reprovisionar. Fora desse par a
  resposta segue `hook` — rebaixar uma cópia cega sobre backend JSON, onde
  ela funciona, produziria contagem DUPLA.
- **Diagnóstico dos commands `/agente-00c` e `/feature-00c`** trata `stale`
  como ausente (mesma remediação, `cstk hooks install`); `unknown` nunca é
  veredito.
- **Prosa do `tick-mode` nos dois orquestradores** cobre o caso de cegueira
  de backend, não só o de hook ausente.
- **README**: documenta a 4ª coluna e por que reprovisionar após todo
  upgrade que toque os hooks.

### Fixed

- **`freshness` degrada para `unknown` — nunca `stale` — quando não há com
  que comparar** (`cmp` fora do PATH, catálogo irresolvível, hook ausente
  no projeto): acusar drift sem ter comparado seria inventar veredito.

## [6.4.1] - 2026-08-03

Arquivamento das 5 features do ciclo v6.x (cutover `state.json` →
`state.db` + servidor MCP de estado), todas 100% concluídas segundo o
`review-features`. Fluxo padrão de archive respeitado: `delta-gate.sh` →
`delta-merge.sh` → `mv` para `docs/specs/_archived/2026-08-03-<feature>/`.
Release docs-only — nenhum script, skill ou binário alterado.

### Changed

- **5 features movidas para `docs/specs/_archived/2026-08-03-*/`**:
  `hooks-db-parity`, `state-backend-config`, `state-db-foundation`,
  `state-db-runtime-parity` e `state-mcp-server`. O portfolio ativo em
  `docs/specs/` fica vazio (restam `current/` e `_archived/`).
- **Corpus canônico atualizado pelo delta da `hooks-db-parity`**:
  `docs/specs/current/bash-guard-enforcement.md` FR-006 (MODIFIED) agora
  explicita que a detecção de execução ativa vale para ambos os backends
  de persistência (`state.json` ou `state.db`). Os outros 4 specs tinham
  Skip explícito (nenhuma capability ativa tocada) — merge no-op.

### Fixed

- **Marcadores Skip das seções `## Delta Requirements` reformatados para
  a gramática do `delta-gate.sh`** em 4 specs (`state-backend-config`,
  `state-db-foundation`, `state-db-runtime-parity`, `state-mcp-server`):
  o parser exige `**Skip**: justificativa — autor, data` numa única linha
  e divide no PRIMEIRO em-dash. As justificativas estavam quebradas em
  múltiplas linhas (gate bloqueava com `entry-malformed`/`skip-invalid`);
  texto preservado, em-dashes internos trocados por hífen e ponto final
  após a data removido no `state-mcp-server`.

## [6.4.0] - 2026-08-03

Paridade dos hooks do runtime 00c com o backend SQLite, feature
`hooks-db-parity` (priorizada pelo operador em dec-069/sug-001 da
`state-db-runtime-parity`). Fecha o último ponto cego do cutover: os 3
hooks do harness detectavam execução ativa via `[ -f state.json ]` e
ficavam INERTES quando o estado vive em `state.db` — inclusive a guarda
de Bash fail-closed, que é superfície de segurança, não métrica.
Executada via `/feature-00c` no próprio cstk (11 ondas, 2 bloqueios
humanos, MCP em modo docker e model-routing aplicado de ponta a ponta).

### Added

- **Helper sourceable `_hook-active-exec.sh`** em
  `global/skills/agente-00c-runtime/scripts/`: detecção
  backend-agnostica de execução ativa para hooks, com retorno tri-estado
  (`ativa`/`inativa`/`indeterminada`). Backend SQLite usa query pontual
  (`SELECT status`, medido 3.79ms — mais barato que o `jq` que os hooks
  já faziam no `state.json`) via URI `file:...?mode=ro` com
  percent-encoding e fallback a path direto; `busy_timeout` configurável
  por `HAE_BUSY_TIMEOUT_MS`. Precedência preservada (agente-00c >
  feature-00c > menor short-name; `state.db` vence `state.json`) e teto
  defensivo de sondagem de 100 state-dirs por invocação. Elimina a
  triplicação verbatim do algoritmo de detecção — a causa-raiz de o bug
  existir em 3 cópias. Teste: `tests/test__hook-active-exec.sh` (22
  cenários).
- **Gate automatizado de latência de hooks**: `tests/lib/latency.sh`
  (mediana de N=20 invocações + warm-up) com cenários nos 3 testes de
  hook — teto 400ms para a guarda e 150ms para os hooks de métrica.
- **Sweep de paridade estendido a hooks**:
  `tests/test_state-parity-sweep.sh` agora varre também
  `global/skills/agente-00c-runtime/hooks/*.sh` (com cenário negativo
  provando que a detecção segue viva) — exatamente o ponto cego que
  deixou a regressão dos hooks passar despercebida.

### Fixed

- **`pretooluse-bash-guard.sh` inerte sob backend SQLite.** A guarda
  fail-closed de Bash nunca disparava em projetos com `state.db` — todo
  comando passava sem verificação. Portada ao helper com as mitigações
  de segurança ratificadas (pre-check inline antes de qualquer sourcing;
  ordem de resolução `$HOME` antes de `cwd` só para o helper — SEC-H1);
  estado `indeterminada` (ex.: `state.db` presente com `sqlite3`
  ausente/ilegível) vira `MECANISMO_FALHOU` e bloqueia, nunca libera.
  Verificado com fonte oficial que o timeout de hook `PreToolUse` do
  harness nunca resulta em "allow" (SEC-H2) — o auto-teto interno fica
  como defesa em profundidade. `tests/test_pretooluse-bash-guard.sh`
  estendido de 11 para 18+1 cenários.
- **`posttooluse-tool-call-tick.sh` e `posttooluse-agent-usage.sh`
  inertes sob SQLite** (sintoma visível: ondas fechando com
  `tool_calls=0` apesar de dezenas de tool calls — observado ao vivo na
  própria execução desta feature). Portados ao helper com semântica
  fail-open (métrica nunca bloqueia: `indeterminada` = no-op
  silencioso). Testes estendidos (17 e 23 cenários).

Suite completa: 2444/2444 PASS, zero órfãos. Escopo 100% catálogo
(`global/skills/` + `tests/` + docs) — sincronização pós-release via
`cstk update` apenas.

## [6.3.0] - 2026-08-03

Paridade completa do runtime 00c com o backend SQLite (`state.db`), feature
`state-db-runtime-parity`. Fecha a classe inteira de leitores que assumiam
`state.json` e degradavam silenciosamente sob `state.db` (achado em campo na
execução `document-templates` do meta-gob-ms; a v6.2.2 havia corrigido apenas
preflight e report). Executada via `/feature-00c` no próprio cstk, dogfooding
do backend SQLite de ponta a ponta (15 ondas, 2 bloqueios humanos).

### Added

- **Helper comum `_state-read.sh`** (sourceable) em
  `global/skills/agente-00c-runtime/scripts/`: materialização
  backend-agnostica do estado. Backend JSON devolve o próprio `state.json`;
  backend SQLite materializa via `state-rw.sh read` em `mktemp` 0600 FORA
  do state-dir (anti-mirror: nunca cria `state.json` ao lado de `state.db`,
  que viraria canônico stale se a config regredisse). Falha de leitura de
  `state.db` presente propaga exit+stderr — nunca degrada mudo. Cleanup via
  `state_read_cleanup` (trap EXIT/INT/TERM). Teste: `tests/test__state-read.sh`.
- **`state-rw.sh set` multi-campo**: N pares `--field/--value` num único
  envelope transacional (validação all-or-nothing; JSON = um jq + escrita
  atômica; SQLite = uma transação com UPDATE coalescido multi-coluna).
  Necessário porque a CHECK constraint C2 do `state.db` é por STATEMENT:
  promoção a status terminal exige `finished_at` no MESMO lote — o `set`
  sequencial antigo era rejeitado com estado intacto. Usado pela própria
  execução para a promoção terminal (3 campos, 1 transação).
- **`state-lock.sh acquire --force`** (retomada de lock órfão, contrato
  FR-025 do `/feature-00c-abort` que referenciava flag inexistente): grava
  dono em `.lock/owner` (pid + timestamp, default `$PPID`, override
  `--owner-pid`); `--force` RECUSA owner vivo (exit 3 +
  `lock-force-denied-owner-alive`) e consuma órfão/legado emitindo
  diagnóstico auditável `DIAG|warning|lock-force-acquired`.
- **Sweep anti-regressão `tests/test_state-parity-sweep.sh`** (interno):
  camada dinâmica roda os leitores do manifesto contra state-dir SQLite
  populado; camada estática greps construção de path `/state.json` com
  allowlist literal — helper novo lendo `state.json` direto falha a suite.

### Changed

- **17 leitores do runtime portados para `_state-read.sh`** (antes liam
  `state.json` direto e falhavam/no-op sob SQLite): `budget.sh`, `drift.sh`,
  `state-validate.sh`, `pipeline.sh`, `cycles.sh`, `circular.sh`,
  `retro.sh`, `wave-usage-report.sh`, `model-routing.sh`,
  `model-routing-report.sh`, `suggestions.sh`, `state-cache.sh`,
  `state-decisions-reconcile.sh`, `issue.sh`, `state-lock.sh`
  (check-execution-busy), `report.sh` e `feature-00c-preflight.sh` (estes
  dois convergidos ao helper, removendo as cópias locais do padrão da
  v6.2.2). Guardas de orçamento, detectores de ciclo/abort e roteamento de
  modelo voltam a operar em execuções com `state.db`.
- **`report.sh generate|emit`**: estado ausente (nem `state.json` nem
  `state.db`) agora é exit 7 contratual, alinhado ao `cli-invocation.md`
  do feature-00c (antes exit 1 genérico); exits 1/2 preservados para os
  demais erros.

Suite completa: 2400/2400 PASS. Escopo 100% catálogo (`global/skills/` +
`tests/` + docs) — sincronização pós-release via `cstk update` apenas.

## [6.2.2] - 2026-08-02

### Fixed

- **Modo docker do `cstk mcp` nunca funcionava fora do repo do cstk** (bug
  observado no meta-gob-ms: `bash-fallback` com Docker saudável). A fonte
  de build do servidor (`mcp/state-server/`) não era empacotada no tarball
  nem instalada — os 3 caminhos de `_mcp_context_dir` falhavam em ambiente
  instalado e todo `cstk mcp start` degradava para fallback. Agora: o
  tarball empacota `catalog/mcp/state-server/` (src + package.json +
  lockfile + tsconfig + .dockerignore; nunca node_modules/dist/test) e
  `cstk install`/`cstk update` espelham em `~/.claude/mcp/state-server`
  (replace atômico, escopo global). Após `cstk update`, o próximo
  `/feature-00c` com Docker de pé sobe o container de verdade.
- **Reason honesto para fonte ausente**: contexto de build não encontrado
  agora grava `server-source-missing` (com dica de `cstk update` no
  stderr) em vez de mascarar como `image-build-failed` — este fica
  reservado para falha real de `docker build`. Contrato atualizado em
  `contracts/mcp-session-lifecycle.md`; cobertura em
  `tests/cstk/test_build-release.sh` (+layout do tarball),
  `test_install.sh` (+2), `test_update.sh` (+1, prova o replace atômico) e
  `test_mcp.sh` (reason novo).
- **`feature-00c-preflight.sh` e `report.sh` inertes sob backend SQLite.**
  Com `state.db`, o preflight reportava "state.json ausente" e a validação
  de drift de briefing/constitution (FR-PRE-004) nunca rodava nas
  retomadas; o `report.sh generate/emit` falhava mascarado e nenhum
  relatório de auditoria era gerado (casos reais na execução
  `document-templates` do meta-gob-ms). Ambos agora materializam o estado
  canônico via `state-rw.sh read` (cross-backend, com fallback ao
  `state.json` direto). Cenários novos em `tests/test_feature-00c-preflight.sh`
  (+2: drift detectado sob sqlite) e `tests/test_report.sh` (+1: relatório
  gerado a partir de `state.db`). É o fix mínimo dos furos mascarados — o
  porte completo da classe (~16 leitores diretos restantes, `set`
  multi-campo compatível com a CHECK constraint, `acquire --force` do
  contrato de abort) fica registrado como feature própria
  (`state-db-runtime-parity`).

## [6.2.1] - 2026-08-02

### Fixed

- **`Failed to reconnect to cstk-state: -32000` em todo boot de sessão sem
  execução 00c ativa.** A entrada estática do `.mcp.json` (`cstk mcp
  install`) é conectada pelo harness em todo boot, mas `mcp-launch.sh`
  saía com exit 3 quando não havia token/execução — o caso mais comum —
  e o harness reportava a conexão como falha. O launcher agora serve um
  **stub MCP idle** (sh+jq, JSON-RPC newline-delimited): `initialize`
  ecoando o `protocolVersion` do cliente, `tools/list` com lista vazia
  (zero mutação possível — SEC-H3 intacto), `ping`, `-32601` para o
  resto; EOF encerra com exit 0. O `/mcp` passa a mostrar `cstk-state`
  conectado (validado E2E com `claude mcp list`: ✔ Connected). Token
  fornecido e divergente segue exit 3 (violação de capacidade);
  `jq`/`mcp-session.sh` ausentes seguem exit 1 (mecanismo). Para anexar
  ao container após `cstk mcp start`, reconecte o MCP ou abra sessão
  nova. +2 cenários em `tests/test_mcp-launch.sh`; contrato atualizado em
  `contracts/mcp-session-lifecycle.md`.

## [6.2.0] - 2026-08-02

Fecha as quatro pendências registradas no review-task da `state-mcp-server`
(v6.1.0): consuma a coordenação cross-feature do token de capacidade nos
commands pai, implementa o teto de chamadas SEC-L1 no servidor MCP e corrige
dois bugs de campo (finalize do atomic-commit e locale no otel-usage).

### Added

- **Injeção do token de capacidade no spawn (dec-043 consumada, SEC-H3).**
  Os 4 commands 00c (`/agente-00c`, `/feature-00c` e resumes) leem
  `<state-dir>/mcp-server.json` após `cstk mcp start`/`status --live` e,
  quando `mode=docker`, injetam o `session_id` no contexto do spawn do
  orquestrador com a instrução de preferir as tools `mcp__cstk-state__*`
  apresentando o token em cada chamada. Token vazio/`bash-fallback` ⇒
  prompt sem menção a MCP (zero regressão, SC-004); o token nunca é ecoado
  em stdout/logs. Cobertura: +6 cenários em
  `tests/test_command-spawn-mcp-lifecycle.sh`.
- **Teto de chamadas por sessão no servidor MCP (SEC-L1/LLM10, server
  0.4.0).** Contador único por sessão/processo compartilhado pelas 7 tools;
  exceder rejeita com o novo código enumerado `TOOL_CALL_LIMIT_EXCEEDED`
  (o servidor permanece de pé — o cliente comuta para Bash). Default 2000;
  override via env `MCP_MAX_TOOL_CALLS` (allowlist: inteiro positivo;
  inválido ⇒ default, nunca desabilitado), com passthrough no `docker run`
  (`cli/lib/mcp-docker.sh`). Cobertura: `mcp/state-server/test/call-limit.test.ts`
  (+3, 113 no total) e +2 cenários em `tests/cstk/test_mcp-docker.sh`.
  Contrato atualizado em `contracts/mcp-tools.md`.

### Fixed

- **`commit-mode.sh finalize` consertado nas duas pontas (sug-007/sug-008,
  regressões de campo da execução state-mcp-server).** (1) Sem
  `--title`/`--body`, o `gh pr create` não-interativo falhava e o PR nunca
  era criado — agora usa `--fill` como default. (2) Com PR OPEN
  pré-existente, o finalize retornava `pr-exists` SEM empurrar a branch,
  deixando commits locais fora do PR — agora o push acontece antes
  (só PR MERGED dispensa push). +2 cenários com remote bare real em
  `tests/test_commit-mode.sh`.
- **`otel-usage.sh` pina `LC_ALL=C`.** O script parseia e emite números
  (awk float) — sob `LANG=pt_BR.UTF-8` o separador decimal vira vírgula e
  a agregação quebra (2 cenários de `test_otel-usage.sh` falhavam no shell
  do operador). O pin protege produção (hooks rodando no locale do
  operador), não apenas os testes.

## [6.1.0] - 2026-08-02

Servidor MCP de estado (`cstk mcp`) — 3º pilar do estudo da v6: as primitivas
de mutação do estado das execuções 00c viram tools MCP com contrato validado
no schema, servidas por um container Docker por execução com fallback Bash
automático. Feature executada de ponta a ponta pela pipeline `/feature-00c`
(22 ondas, 46/46 tasks, 108 decisões auditáveis, gate `converge` sem gaps).

### Added

- **`mcp/state-server/` — primeira árvore Node/TypeScript do toolkit.**
  Servidor MCP stdio (`@modelcontextprotocol/sdk` + Zod) com 7 tools:
  `open_wave`, `record_decision`, `record_skill`, `record_task`,
  `register_human_block`, `close_wave` (atômico por pré-imagem +
  compensação) e `get_status` (read-only). Tools delegam aos helpers POSIX
  reais via `execFile`/argv (`runtime/exec.ts`, sem shell — SEC-H1); scores
  altos exigem evidência já na validação do schema (FR-EVI-001). Suite
  própria `node:test` com fixtures POSIX reais (110 cenários, sem mocks).
- **`cstk mcp` (`cli/lib/mcp.sh`)**: subcomandos `install` (registra
  `mcpServers.cstk-state` no `.mcp.json`), `start`/`stop` (invocados pelo
  command pai, idempotentes), `status [--live]` (health check por handshake
  MCP real) e `gc [--dry-run]` (containers órfãos de execuções terminais,
  fail-safe por label `cstk.mcp.state_dir`).
- **`cli/lib/mcp-docker.sh`**: lifecycle do container (`node:22-alpine`,
  build de estágio único, `--cap-drop ALL --read-only --tmpfs`, 3 montagens
  contratadas: state-dir rw, scripts ro, `enforcement-log.jsonl` rw-arquivo).
  Invocação funcional de `docker` confinada a este arquivo (carve-out por
  par dependência+feature, decisão do operador dec-074).
- **`mcp-session.sh` + `mcp-launch.sh`** (runtime `agente-00c-runtime`):
  resolução de sessão por token de capacidade (≥128 bits CSPRNG, gravado em
  `<state-dir>/mcp-server.json`) com roteamento fail-closed — token
  ausente/divergente/terminal ⇒ `SESSION_MISMATCH`, nunca fallback por
  precedência (SEC-H3); entrypoint stdio registrado no `.mcp.json`.
- **Integração nos 4 commands 00c** (`agente-00c`, `feature-00c` e resumes):
  `cstk mcp status`+`start` best-effort antes do spawn, `status --live` a
  cada resume, `stop` só em estado terminal. Sem Docker (ou falha em
  build/run/health), `mode=bash-fallback` — zero regressão funcional
  (SC-004, provado com `docker` removido do PATH).
- **Auditoria própria das tools** em `enforcement-log.jsonl`
  (`source=mcp-state-tool`, ordem scrub→truncate→serialize); `knowledge.db`
  permanece única e read-only (FR-013 — o container nem a monta).
- **Testes shell novos**: `tests/cstk/test_mcp.sh`,
  `tests/cstk/test_mcp-docker.sh`, `tests/test_mcp-session.sh`,
  `tests/test_mcp-launch.sh`, `tests/test_orchestrator-mcp-fallback.sh`,
  `tests/test_command-spawn-mcp-lifecycle.sh` (148 cenários somados;
  validação end-to-end com Docker real nos Scenarios 6 e 9 do quickstart).

### Changed

- **`spec.md` FR-016 reescrito** (amendment ratificado no block-001):
  isolamento de execuções concorrentes passa a ser por container + token de
  capacidade — em `stdio` não há porta; texto anterior exigia
  "instância/porta isolada".
- **`CLAUDE.md`/`SKILL.md` do runtime** documentam a camada `cstk mcp` e o
  contrato de queda mid-onda (erro de transporte ⇒ 0 retries + 1 confirmação
  via `status --live` ⇒ comutação para Bash no resto da onda).
- **`test_serve-docker.sh` alinhado à leitura ratificada do carve-out
  docker** (dec-074): confinamento por par (dependência, feature) —
  `serve-docker.sh` e `mcp-docker.sh` são os arquivos confinados; novo check
  de invocação FUNCIONAL de docker cobre todo `cli/` fora deles.

### Fixed

- **Hermeticidade da suite (paridade local↔CI).** `tests/run.sh` passa a
  executar cada test file com `HOME` sandbox vazio e canonicalizado — a
  config global do operador (`~/.claude/cstk/config`, ex.:
  `state_backend=sqlite`) vazava para os cenários e produzia 191 FAILs
  falsos locais com CI verde. Escape hatch de depuração:
  `CSTK_TESTS_REAL_HOME=1`.
- **`_path_without_docker` por espelho de diretório.** Os cenários "docker
  ausente" (`test_mcp.sh`, `test_orchestrator-mcp-fallback.sh`) removiam o
  diretório inteiro que contém `docker` — no CI Ubuntu isso é `/usr/bin` e
  arrancava `sed`/`jq`/`awk` do SUT (7 FAILs no primeiro run do release
  v6.1.0). Agora o dir é substituído por espelho com symlinks a tudo exceto
  `docker` — `command -v docker` falha de verdade em qualquer host.

## [6.0.0] - 2026-08-01

Release FINAL da linha v6: consolida a fundação state.db SQLite
(`6.0.0-alpha.1`) e o cutover por config global (`6.0.0-alpha.2`) como canal
estável, e cumpre a remoção anunciada das duas skills deprecated desde a
v5.6.0 (`remove_in 6.0.0`).

### Removed

- **Skill `image-generation` removida.** Deprecated desde a v5.6.0 (fora do
  escopo do toolkit). Removidos `global/skills/image-generation/`, a entrada
  `complementary:image-generation` de `scripts/profiles.txt.in`, a menção no
  help de `cli/lib/install.sh`, 2 tips do `tips/catalog.md` e o aviso de
  atribuição do guia Imagen nos `THIRD-PARTY-NOTICES*.md`.
- **Skill `decision-tree` removida.** Deprecated desde a v5.6.0 — a
  visualização vive no cstk-panel (`cstk serve`). Removidos
  `global/skills/decision-tree/` (incl. `render-decision-tree.sh`), a entrada
  no profile `complementary`, 2 tips, `tests/test_render-decision-tree.sh` e a
  fixture `tests/fixtures/decision-tree-state/`.

### Changed

- **Contagens de catálogo atualizadas** (gate `test_doc-counts.sh`):
  22 skills globais, profile `complementary` com 11 skills, `all` com 29
  (READMEs EN/pt-BR); fixtures de release regeneradas via
  `tests/cstk/fixtures/regen.sh`. Profile `sdd` inalterado (17 skills).

## [6.0.0-alpha.2] - 2026-08-01

Fase 2 da linha v6.0.0 (pre-release): cutover do backend de estado de
opt-in-por-projeto (`v6.0.0-alpha.1`, exigia migração explícita por
diretório) para **config global** — uma decisão em `~/.claude/cstk/config`
passa a valer para toda `state-rw.sh init` nova, entregue pela feature
`state-backend-config` (pipeline feature-00c: 7 fases, 64 subtarefas, spec
em `docs/specs/state-backend-config/`).

### Added

- **Config global `~/.claude/cstk/config`.**
  `global/skills/agente-00c-runtime/scripts/state-backend.sh` (novo):
  parser linha-a-linha sem `.`/`source`/`eval` (payload de injeção nunca é
  interpretado), allowlist `state_backend=sqlite|json`, chave desconhecida
  ignorada (arquivo extensível), linha sem `=` invalida a config inteira.
  Escrita atômica via `mktemp` no mesmo diretório + `mv`, diretório criado
  com permissão `700`.
- **`cstk state enable-sqlite`.** Ativa o backend SQLite globalmente após
  checar pré-condições: `sqlite3` presente e na versão mínima (`3.45.1`,
  mesmo piso da `state-db-foundation`) — recusa com exit `3` e diagnóstico
  citando versão exigida × detectada quando a dependência está ausente ou
  desatualizada. Checagem de capability prioriza deliberadamente o catálogo
  instalado sobre a árvore do repo.
- **`cstk doctor --deps`.** Diagnóstico read-only: lista presença/versão de
  `sqlite3` e `jq`, o `effective_backend` resolvido e o motivo (`reason`,
  6 valores possíveis — "nunca configurado" nunca é anomalia). Utilizável
  como gate de CI (`cstk doctor --deps || exit 1`).
- **`state-rw.sh init` honra a config global.** Antes das guardas
  existentes de criação, consulta `state-backend.sh resolve` e cria
  `state.db` (via `state-db-schema.sh create`) ou `state.json` conforme o
  backend efetivo — guardas de recusa por state pré-existente preservadas
  intactas, config global nunca força migração de projeto já inicializado.
- **`cli/lib/config.sh` (delegação pura).** Resolvedor de 3 camadas (PATH →
  árvore do repo via `CSTK_LIB` → catálogo instalado) que localiza
  `state-backend.sh` e repassa args/exit code verbatim — zero
  reimplementação de parsing ou de lógica de decisão no binário `cstk`
  (mesma unicidade de `resolve` que torna a consistência binário↔runtime
  verdadeira por construção).

### Testing

- **Roundtrip de consistência binário↔runtime (SC-004).**
  `tests/test_config-roundtrip.sh` (novo, cross-cutting): para as 6
  combinações de config×ambiente do quickstart Scenario 9, compara
  empiricamente o backend resolvido por `cstk doctor --deps` contra o
  arquivo efetivamente criado por `state-rw.sh init` num state-dir limpo —
  0% de divergência. Sensibilidade a regressão validada manualmente (drift
  sintético temporário em `doctor.sh` fez 6/7 scenarios falharem; revertido)
  e coberta permanentemente por um scenario dedicado no próprio arquivo.

## [6.0.0-alpha.1] - 2026-07-31

Abertura da linha v6.0.0 (pre-release): fundação do `state.db` SQLite como
fonte de verdade transacional das execuções 00c, entregue pela feature
`state-db-foundation` (pipeline feature-00c completa: 20 ondas, 31 tarefas,
spec em `docs/specs/state-db-foundation/`). Nesta fase o backend é **opt-in
por projeto** via migração explícita — sem `state.db` presente, tudo segue
em `state.json` exatamente como antes. O cutover (init em SQLite por
default, config global e `cstk state enable-sqlite`) fica para as próximas
alphas da linha v6.

### Added

- **Schema do `state.db` (9 entidades).**
  `global/skills/agente-00c-runtime/references/state-db-schema.sql` +
  `state-db-schema.sh create` (WAL, `chmod 600` em db+sidecars): execution,
  wave, decision, human_block, task, event, skill_invocation, agent_spawn e
  migration_run, com UNIQUE/CHECK/triggers (onda única aberta, fechamento
  único, CHECKs de score/evidência e status×finished_at). Testes de
  invariantes em `tests/test_state-db-schema.sh`.
- **Primitivas de acesso dual-backend.** `state-rw.sh`, `state-ondas.sh`,
  `state-decisions.sh`, `bloqueios.sh` e `spawn-tracker.sh` despacham por
  presença de `state.db` (contrato C2) para as novas implementações
  `_state-rw-db.sh`, `_state-ondas-db.sh`, `_state-decisions-db.sh`,
  `_bloqueios-db.sh` e `_spawn-tracker-db.sh`, com paridade de stdout/exit
  code (C1), escape obrigatório de texto de origem LLM (C8, payload hostil
  testado) e helpers compartilhados em `_state-db.sh` (pragmas, retry sob
  lock, permissões). IDs (`dec-NNN`, `block-NNN`) gerados por subquery na
  própria transação — sem colisão sob concorrência (15 writers simultâneos
  testados; `tests/test_state-db-concurrency.sh` cobre kill -9 sem corrupção
  e leitor não-bloqueado sob WAL).
- **Export derivado para compat.** `_so_export_snapshot` gera `state.json`
  derivado no fim de cada onda SQLite (gatilho automático) e sob demanda via
  `state-ondas.sh export-snapshot` — painel/recall seguem funcionando sem
  mudança.
- **Migração explícita `state.json` → `state.db`.**
  `state-db-migrate.sh` (gate de equivalência round-trip: reprova e não
  publica nada se o export do banco divergir da origem) + subcomando
  `cstk state migrate` (`cli/lib/state.sh`). Recusa execução `em_andamento`;
  permite `aguardando_humano`. Exit 3 dedicado para recusa por pré-condição.
- **Ingestão SQL→SQL no knowledge.db.** `cli/lib/recall.sh` ingere direto do
  `state.db` via `ATTACH DATABASE mode=ro&immutable=1` + `INSERT...SELECT`
  (7 entidades), com fixtures de equivalência contra a ingestão JSON.
- **Constitution 1.3.0.** Amendment ratificado: carve-out disciplinado de
  dependência obrigatória restrito à camada de estado transacional
  (`sqlite3` >= 3.45.1; regulariza a condição pré-existente de `jq`).

### Fixed

- **4 bugs pré-existentes expostos pelo trabalho da feature**: padrão
  `x=$(cmd); rc=$?` sob `set -e` matava o shell antes do tratamento de erro
  (retry/backoff e mapeamento de FK inalcançáveis); `PRAGMA busy_timeout`
  ecoava o valor no stdout do CLI `sqlite3` corrompendo `SELECT`s;
  `decisions[].wave_id="init"` e ordem de emissão skill→decision violavam FK
  na reconstrução com dados reais; `jq '.campo // null'` colapsava booleanos
  `false` para NULL na migração.

### CI

- **`release.yml` publica tag com sufixo SemVer como prerelease.** Tag
  `vX.Y.Z-suffix` recebe `--prerelease` no `gh release create` — pre-release
  não vira `releases/latest`, preservando o canal estável de
  `cstk update`/install one-liner.

## [5.34.1] - 2026-07-30

`waves.stages` no knowledge.db é uma lista de tokens de etapa — mas 3 ondas
reais (2 execuções `agente-00c`, 1 `feature-00c`) tinham prosa de conclusão
no campo e `n_stages=1`, porque `state-ondas.sh end --add-etapa` aceitava
texto livre e o ingest confiava cegamente. Correção nas duas pontas +
backfill das 3 linhas com valor rastreável.

### Fixed

- **`state-ondas.sh end --add-etapa` valida token de etapa (fail-closed).**
  Cada valor deve casar `[A-Za-z0-9][A-Za-z0-9._-]{0,63}` (LC_ALL=C; newline
  embutido também rejeitado — viraria 2+ etapas no split por linha). Valor
  inválido = erro de uso no parse, ANTES de qualquer write; a mensagem
  orienta que resumo de onda vai em Decisão (`state-decisions.sh register`),
  nunca em `executed_stages`. Novo cenário
  `scenario_end_add_etapa_rejeita_prosa` em `tests/test_state-ondas.sh`.
- **Ingest de waves em `cli/lib/recall.sh` filtra não-tokens de
  `executed_stages`.** Entrada que não é token é descartada do CSV e da
  contagem com `log_warn` (nunca etapa silenciosa); lista não-vazia sem
  nenhum token válido grava `stages` e `n_stages` como NULL (NULL honesto —
  a prosa não é re-alojada: `waves` não tem coluna de resumo e a narrativa
  segue no state.json de origem); lista vazia legítima preserva `''`/0.
  `n_stages` passa a refletir SEMPRE a lista validada. Novo cenário
  `scenario_m32_stages_prosa_nao_vira_etapa` em `tests/cstk/test_recall.sh`.
- **Docs dos orquestradores** (`agente-00c-orchestrator.md` passo 9,
  `agente-00c-feature-orchestrator.md` passo 4) declaram o contrato de token
  de `--add-etapa` — a lacuna de prompt que originou as 3 gravações erradas.
- **Backfill das 3 ondas afetadas** (operacional, fora do tarball): etapa
  real `execute-task` recuperada de fonte rastreável em cada state.json
  (dec-141 mcp-project-scafold onda-029; `skills_invoked` financial-support
  onda-010; dec-005 cstk/model-routing-por-onda onda-002), com backup em
  `state-history/` + sha256 atualizado; re-ingest zerou as linhas com prosa
  (`instr(stages,' ')>0` → 0 linhas, 551 preenchidas intactas).

## [5.34.0] - 2026-07-29

Pre-flight determinístico de telemetria: a pergunta "ESTA sessão vai ser
medida?" deixa de depender de diagnóstico manual e vira subcomando do
runtime, invocado pelos commands 00c antes da onda-001.

### Added

- **`otel-usage.sh preflight [--endpoint URL]`.** Decide deterministicamente
  se a telemetria OTel da sessão corrente vai ser medida, sem nunca
  bloquear a pipeline: `status=ok` quando o dono da porta do endpoint é
  ancestral do processo corrente (i.e. o exporter pertence a ESTA sessão —
  dono via `lsof`, ancestralidade via walk de `ps -o ppid=`);
  `status=port-conflict` (exit 3) com `owner_pid` e `owner_cwd` quando a
  porta pertence a OUTRO processo — o modo de falha silencioso da 5.33.4,
  agora detectável antes da onda-001; `status=exporter-down` (exit 4)
  quando o opt-in está ligado mas nada responde; `status=disabled` (opt-in
  ausente) e `status=unverified` (endpoint não-local/`file://` ou posse
  indeterminável com scrape respondendo — nunca acusa conflito sem
  evidência) saem com exit 0. Aviso de alta visibilidade em stderr nos
  exits 3/4. +6 cenários em `test_otel-usage.sh` com `lsof` stubado no
  PATH (dono ancestral = `$$` do teste; dono estranho = PID 1).

### Changed

- **Commands `/agente-00c` e `/feature-00c`**: o diagnóstico de coleta
  (passo 2.bis / 8) agora roda `otel-usage.sh preflight` junto do
  `guard-hooks-status.sh check` e instrui REPASSAR ao operador qualquer
  `port-conflict`/`exporter-down` antes de seguir — a execução sairia
  inteira com `otel_usage` null. Deliberadamente FORA do
  `state-ondas.sh start`: rodar o preflight a cada onda poluiria stderr de
  toda a suite em ambiente com telemetria ligada e duplicaria scrapes; o
  ponto determinístico certo é o pre-flight único do command pai.
- **READMEs + tabela de helpers do orquestrador**: documentam o subcomando
  novo como alternativa ao diagnóstico manual via `lsof`.

## [5.33.4] - 2026-07-29

Documentação do modo de falha silencioso da telemetria OTel com múltiplos
processos do Claude Code abertos — diagnóstico de caso real em que uma
execução inteira de 16 ondas não mediu consumo nenhum.

### Fixed

- **Disputa da porta fixa 9464 do exporter OTel documentada em todas as
  frentes.** Só UM processo do Claude Code consegue o bind da porta do
  exporter Prometheus — o primeiro lançado ganha; qualquer outro processo
  simultâneo (outra aba de terminal, outro projeto) falha o bind em
  silêncio: as métricas dele não são expostas em lugar nenhum, os snapshots
  por onda scrapeiam as sessões velhas do processo vencedor e o guard do
  delta descarta o resultado corretamente (Princípio VI) — `otel_usage`
  fica `null` em TODAS as ondas da execução e o painel não mostra custo.
  Caso real (2026-07-29): um `claude -c` de dois dias de outro projeto
  segurava a porta e a execução de 16 ondas da feature webhooks não mediu
  nada. Mitigação documentada: função-launcher no shell rc que sorteia
  porta livre por processo (bind na porta `0` → kernel escolhe) e exporta
  `OTEL_EXPORTER_PROMETHEUS_PORT` + `CSTK_OTEL_ENDPOINT` correspondentes —
  zero configuração por sessão, cada processo mede isolado, e o guard
  "exatamente uma sessão cresceu" passa a ver só as sessões daquele
  processo (descartes por ambiguidade praticamente desaparecem). Snippet
  completo + diagnóstico via `lsof` nos READMEs (seção "Real per-wave
  cost" / "Custo real por onda"), bloco "DISPUTA DA PORTA FIXA" no header
  do `otel-usage.sh`, e aviso no pre-flight de telemetria dos commands
  `/agente-00c` e `/feature-00c`.

## [5.33.3] - 2026-07-29

Guard de preflight para o único ambiente onde `cstk serve` quebrava sempre:
Windows + WSL2 sem Node.js instalado dentro da distro.

### Fixed

- **`serve.sh`: bloqueia o npm do WINDOWS vazando via interop de PATH do
  WSL.** Sem Node.js na distro, `command -v npm` resolve para o binário do
  Windows (`/mnt/c/Program Files/nodejs/npm` — denunciado no caso real pelo
  cache em `C:\Users\...\npm-cache`); esse npm enxerga a árvore Linux pelo
  caminho UNC `\\wsl.localhost\<distro>\...`, onde os symlinks de
  workspaces falham (`EISDIR` fatal em `node_modules/@cstk-panel/*`) e o
  cleanup falha (`EPERM rmdir`) — `npm install` morria no meio com
  stacktrace críptico. Novo `_serve_check_npm_interop` (WSL detectado via
  `WSL_DISTRO_NAME` ou `/proc/version` contendo "microsoft"; binário
  Windows por `/mnt/*`, `*.exe` ou `*.cmd`) aborta ANTES de qualquer
  download com orientação acionável: instalar Node.js DENTRO da distro
  (apt/nvm) ou usar `cstk serve --docker`, que nunca exige npm no host.
  Git Bash/MSYS e ambientes não-WSL seguem intactos (guard inerte fora do
  WSL). +5 cenários em `test_serve.sh` (bloqueio `/mnt/*` e `*.exe`,
  não-bloqueio do npm da distro, não-bloqueio fora do WSL, fluxo feliz
  completo sob WSL sem falso positivo).

## [5.33.2] - 2026-07-28

Ciclo de arquivamento do portfolio (9 features 100%) que inaugura o corpus
canonico `docs/specs/current/`, com dois fixes expostos pelo proprio ciclo.

### Fixed

- **`validate-sdd.sh`: secao `## Delta Requirements` fora da varredura de
  `duplicate-id`.** A regra 4 do contrato `delta-section-format.md`
  (living-specs) EXIGE que entradas ADDED repitam os `FR-NNN` da secao
  Functional Requirements da propria spec — a primeira spec com delta real
  (enforced-guards) falhava com 17 `duplicate-id` falsos. Cenario c05
  ajustado (o duplicado do teste agora vive FORA da secao delta) + nova
  regressao c05b com fixture real (spec arquivada com 17 FRs repetidos).
- **`model-routing.sh wave-select`: Decisao por onda grava a FASE da onda
  no `stage`** (`specify`|`plan`|...), nao mais a categoria
  `model-routing` — consumidores derivados (knowledge.db/painel) agrupam
  por `stage` como etapa SDD, o que eliminava a leitura correta (barra
  unica "model-ro" no painel). O discriminador de decisao de roteamento
  passa a ser exclusivamente o lead do contexto (FR-021), nunca o
  `stage`. `recall.sh --ingest` normaliza Decisoes legadas
  (`stage='model-routing'`) extraindo a fase do sufixo `(fase X)` do
  contexto — derivacao apenas na ingestao, `state.json` intacto (mesmo
  precedente do `etapa_corrente`); overrides do operador
  (`model-override:*`) seguem com `etapa=model-routing`.

### Changed

- **Portfolio de specs zerado e corpus canonico inaugurado.** Arquivadas
  com o fluxo `delta-gate` -> `delta-merge` -> `_archived/2026-07-28-*`:
  budget-resume-wallclock, openspec-hygiene, otel-model-breakdown,
  panel-docker, skill-converge, validate-docs-sdd-profile e
  wave-token-metrics (Skip explicito), enforced-guards e living-specs
  (delta REAL, 17 FRs verbatim cada). `docs/specs/current/` nasce com 8
  capabilities com proveniencia: bash-guard-enforcement, serve-integrity,
  trusted-release-hosts, guards-defense-in-depth, spec-delta-requirements,
  spec-corpus, delta-archive-gate, atomic-commit-staging. Backfill
  retroativo das features arquivadas antes da convencao foi DECLINADO em
  definitivo pelo operador (living-specs 6.4 / CHK038).

## [5.33.1] - 2026-07-28

Corrige o delta OTel por onda que fabricava consumo. Caso real: com a porta
9464 ocupada por um processo `claude -c` longevo, as 14 ondas da execucao
`dashboard-refactor` (cstk-panel) gravaram `otel_usage` bit-identico
(212.447.680 tokens / $88) — o "delta" era o acumulado congelado do
exporter, nao o consumo da onda. A onda-015 caiu no guard e ficou `null`
(comportamento correto que denunciou o resto).

### Fixed

- **`otel-usage.sh`: delta agora agrega por sessao.** Duas causas
  combinadas: (1) o parse descartava o `session_id` das linhas — o mesmo
  exporter pode expor MAIS de uma sessao, e o acumulado das sessoes
  congeladas entrava na soma; o guard antigo comparava so o header
  `# session_id` (primeira ocorrencia de cada arquivo) e passava com
  mistura; (2) a chave do join `(source, model, type)` colide entre linhas
  que o exporter separa por `agent_name`/`skill_name`/`effort` — o awk
  sobrescrevia a base (`s[k]=$4`) e imprimia cada duplicata do end contra
  essa base unica, transformando o "delta" em acumulado. O snapshot agora
  emite TSV de 5 colunas (`session_id` por linha) e o delta SOMA duplicatas
  nos dois lados, agrega por sessao e so aceita o resultado quando
  EXATAMENTE UMA sessao cresceu entre os snapshots — crescimento que, por
  construcao, ocorreu dentro da janela da onda.
- **Ausente nunca e zero fabricado (Principio VI), agora tambem para
  ambiguidade de sessao**: mais de uma sessao ativa no exporter, sessao do
  start ausente no end (processo dono da porta trocou) e snapshot em
  formato antigo (4 colunas) viram `null` com aviso em stderr — nunca
  chute. O `session_id` do OTel NAO e usado como identidade da sessao
  corrente (label ja observado apontando para outra sessao/projeto); a
  atribuicao e por deteccao de crescimento, sem match contra env.
- 5 cenarios novos em `tests/test_otel-usage.sh` (INV-6: soma de
  duplicatas; INV-7: isolamento por sessao, incluindo reproducao do caso
  real com sessao congelada de 212M tokens) e guard antigo renomeado para
  `scenario_delta_sessao_do_start_sumida_e_null`.

Nota de operacao: execucoes ja contaminadas nao se corrigem sozinhas —
anular `.waves[].otel_usage` das ondas afetadas no `state.json` (seguido de
`state-rw.sh sha256-update`) e rodar `cstk recall --ingest --state-dir
<dir>` corrige `waves`; linhas orfas em `wave_model_usage` exigem DELETE
manual, porque onda `null` nao regrava essa tabela por design (FR-004).

## [5.33.0] - 2026-07-28

Fecha a perda de dimensoes do OTel na ingestao: o `state.json` sempre teve o
consumo detalhado por **modelo** e por **fonte**, mas a `knowledge.db` so
guardava 5 escalares e descartava o resto.

O `otel-usage.sh delta` grava em `.waves[].otel_usage` um objeto completo —
`by_model` (custo/tokens por modelo) e `by_source` (input/output/cache_read/
cache_creation para `main` e `subagent`). O ingest projetava apenas
`otel_cost_usd`, `otel_cost_main_usd`, `otel_cost_subagent_usd`,
`otel_total_tokens` e `otel_subagent_tokens`. Consequencia pratica: era
impossivel responder "quanto desta execucao foi opus e quanto foi sonnet",
ou calcular cache-hit ratio, mesmo com o dado presente em disco.

### Added

- **`wave_model_usage`** (schema v12): tabela nova, grao **onda x modelo**,
  com `model`, `cost_usd` e `total_tokens`. O `model` e a string **BRUTA**
  do OTel, sem normalizacao — os valores reais incluem `claude-fable-5` (que
  nao tem alias no mapa fase->modelo) e `claude-opus-5[1m]` (variante de
  contexto 1M, com custo distinto); normalizar para `opus`/`sonnet`/`haiku`
  apagaria os dois.
- **8 colunas de breakdown por fonte em `waves`**:
  `otel_{main,subagent}_{input,output,cache_read,cache_creation}_tokens`.
  Antes, o breakdown do `main` sumia por completo e do `subagent` sobrava so
  o total.
- Contador `wave_model_usage` no sumario de `--ingest`/`--reindex`.

### Changed

- **`RECALL_SCHEMA_VERSION` 11 -> 12.** Migracao ADITIVA e idempotente, via
  guard `_as_wcols` no mesmo padrao do bloco v10->v11. Validada sobre uma
  `knowledge.db` real em v11 (4107 decisions / 913 waves / 67 executions):
  contagens pre-existentes intactas, segunda execucao sem duplicar nada.

  > **Requer cstk-panel >= 0.20.0.** O painel valida a versao do schema
  > contra uma allowlist; versoes anteriores rejeitam a base v12 com
  > `schema-mismatch`. Paliativo enquanto nao atualiza:
  > `CSTK_SCHEMA_VERSIONS=2,3,4,5,6,7,8,9,10,11,12`.

### Fixed

- **`scenario_end_otel_usage_null_sem_telemetria` nao isolava o ambiente.**
  O cenario nao setava `CSTK_OTEL_ENDPOINT` e caia no default
  (`localhost:9464`); numa maquina com `CLAUDE_CODE_ENABLE_TELEMETRY=1` e
  `OTEL_METRICS_EXPORTER=prometheus` ativos o snapshot funcionava,
  `otel_usage` nao ficava null e o teste falhava **sem defeito no codigo**.
  Passa a forcar uma porta fechada como "maquina sem telemetria"
  deterministica. O defeito estava mascarado no CI, que nao expoe o exporter.

### Notas

- **Ausencia de dado = NULL, jamais 0 fabricado.** Verificado em volume real:
  das 916 ondas da `knowledge.db`, apenas 7 receberam valor nas colunas
  novas; as outras 909 permaneceram NULL. O caso oposto tem teste dedicado
  com dado real (`cost_usd: 0` convivendo com `cache_creation: 4103` na mesma
  linha) — zero medido nao vira NULL.
- **`wave_model_usage` NAO alimenta `knowledge_fts`**: o label de modelo vem
  de fonte externa e nunca pode alcancar contexto de LLM via
  `cstk recall --context` (LLM01/ASI06).
- **`otel_session_id` foi deliberadamente deixado de fora.** Investigacao
  empirica mostrou que o label nao identifica a sessao que gerou o consumo —
  o mesmo `session_id` aparecia no endpoint, nesta execucao e numa execucao
  anterior de outro projeto. Indexa-lo propagaria atribuicao errada.

## [5.32.0] - 2026-07-27

Fecha o buraco da **retrospectiva proativa por marco**: o gatilho nunca era
confiavel e, quando rodava, o resultado nao chegava ao painel.

Diagnostico que originou o fix (dois projetos reais, causas diferentes):

- `gamedev-training` (66 ondas): as retros de 25 e 50 ondas **rodaram** e
  estao no `state.json` como Decisoes (`dec-102`, `dec-194`), com bloqueio
  humano respondido em cada marco. Mesmo assim o painel mostrava
  "Sem retros ainda" — a tabela `retros` da `knowledge.db` tinha **0 linhas
  no indice inteiro**, em todos os projetos, desde que foi criada.
- `mcp-project-scafold` (31 ondas): nenhuma Decisao de marco, nenhum
  `next_retrospective_milestone`. A retro simplesmente **nunca disparou**.

### Fixed

- **Retro executada nunca virava dado tipado (`type='retro'`).** O
  orquestrador registra a retrospectiva de marco como Decisao cujo `context`
  comeca com `Retrospectiva de marco`, mas `cstk recall --ingest` so lia
  `.retros[]` do `state.json` — chave que **nenhum script do toolkit jamais
  escreve** (`grep '\.retros'` em `global/` e `cli/`: zero writers). O
  resultado era uma tabela permanentemente vazia alimentando um painel que
  a consulta. O `--ingest` agora **projeta** essas Decisoes em `retros` +
  FTS, com `source_id = retro-<dec-id>` e `wave` = a onda real da Decisao.
  A projecao e **aditiva**: a Decisao original continua ingerida como
  `type='decision'`, trilha de auditoria intacta. Historico recuperavel com
  `cstk recall --reindex`. A fonte `.retros[]` continua funcionando e as
  duas coexistem.
- **Gatilho de marco era prosa, e falhava.** O hook "a cada 25 ondas" vivia
  so como instrucao em `agente-00c-orchestrator.md` (passo 10) e
  `agente-00c-feature-orchestrator.md`, dependendo de o orquestrador lembrar
  de calcular `waves.length % 25` — mesma classe de falha das guardas
  advisory que a feature `enforced-guards` fechou. Agora quem fecha a onda
  dispara: `state-ondas.sh end` registra a Decisao, abre o bloqueio LEVE
  (`sim-rodar-retro` | `nao-continuar`) e avanca
  `.next_retrospective_milestone`.

### Changed

- **Gatilho de marco e self-healing.** A condicao passou de
  `waves.length % 25 == 0` para `waves.length >= next_retrospective_milestone`
  (default 25). Um marco pulado numa onda terminada em bloqueio/aborto passa
  a disparar na proxima onda que avanca, em vez de se perder ate o proximo
  multiplo de 25 — exatamente o caso das 31 ondas sem marco.
- Motivos `bloqueio_humano`, `aborto` e `concluido` **nao** disparam o marco
  (dois bloqueios competindo confundem a resposta do operador; execucao
  encerrada nao tem o que fazer com a retro) e **nao consomem** a milestone.
- A milestone so avanca **depois** de Decisao E bloqueio gravados: falha
  parcial deixa o marco pendente para nova tentativa.
- Hook best-effort por contrato: qualquer falha (script irmao ausente,
  validacao de Principio I, I/O) vira aviso em stderr e **nunca** falha o
  `end`. Kill-switch por `CSTK_RETRO_MILESTONE_DISABLED=1`.
- Os dois orquestradores foram atualizados para **nao** registrar o marco na
  mao (duplicaria Decisao e abriria dois bloqueios) e passaram a documentar
  o contrato do prefixo `Retrospectiva de marco` no `context` da Decisao que
  consolida a retro — e esse prefixo que a projecao do `--ingest` consome.

Nenhuma mudanca de schema: `retros` ja existia desde a v1 da `knowledge.db`,
e o painel ja a consulta. Nenhuma alteracao necessaria no `cstk-panel`.

## [5.31.0] - 2026-07-26

Corrige os dois bugs que sobraram no `wave-usage-report.sh backfill` — a
reconstrução histórica do consumo por onda, que estava **inteiramente
inoperante**.

### Fixed

- **Backfill não cobria nenhuma onda** (`0/58` medido em gamedev-training).
  A atribuição era por **contenção** (`started_at <= ts < finished_at`)
  usando o timestamp do `tool_result` — mas a topologia real é o oposto: o
  command pai spawna o orquestrador, e é o orquestrador que abre e fecha a
  onda **por dentro** do spawn. Ou seja
  `spawn_start < started_at < finished_at < spawn_end`: o `tool_result`
  chega depois do fechamento, na lacuna entre ondas, e nunca casava.
  A atribuição agora tenta **enclausuramento** primeiro (o spawn envolve a
  onda) e cai na contenção como fallback — que continua valendo para spawns
  feitos de dentro de uma onda já aberta. O fix é **aditivo**, não
  substitutivo. Resultado no mesmo transcript: **62 de 65 spawns cobertos**.
- **`toolUseResult` string derrubava o backfill inteiro.** Nem todo tool
  result é objeto; vários devolvem string crua. `.agentId` sobre string
  aborta o `jq` com `Cannot index string with string`, matando o
  processamento do arquivo todo (observado em financial-support). Agora o
  tipo é checado antes de indexar, e uma linha string apenas é ignorada —
  os spawns válidos ao redor sobrevivem.
- Testes: 3 cenários de regressão em `tests/test_wave-usage-report.sh`
  (spawn que envolve a onda é atribuído; contenção continua valendo; linha
  com `toolUseResult` string não derruba os spawns seguintes).

## [5.30.0] - 2026-07-26

O custo real por onda **chega ao painel**. A v5.28.0 capturou o dado no
`state.json`; esta versão o indexa na `knowledge.db` e o expõe na UI.

### Added

- **knowledge.db schema v11**: 5 colunas aditivas em `waves` para o consumo
  medido pela telemetria OTel — `otel_cost_usd`, `otel_cost_main_usd`,
  `otel_cost_subagent_usd` (todas `REAL`), `otel_total_tokens` e
  `otel_subagent_tokens` (`INTEGER`). Migração v10→v11 idempotente, guardada
  por `PRAGMA` como as anteriores; ondas já indexadas ficam intactas com
  `NULL` nas colunas novas — **ausente, nunca zero**.
- **`recall_real_or_null`**: coerção para ponto flutuante. O custo em USD é
  fracionário (`0.098485`); `recall_int_or_null` o descartaria como
  não-numérico e gravaria `NULL`, perdendo silenciosamente a métrica.
- Testes: 4 cenários em `tests/cstk/test_recall.sh` — ingestão nas colunas,
  custo fracionário preservado, ausência vira `NULL`, e migração v10→v11
  idempotente com linha legada preservada.

### Changed

- **Ingestão** (`cli/lib/recall.sh`): `--ingest` e `--reindex` passam a ler
  `.waves[N].otel_usage`. Os tokens de subagente são somados dos quatro
  tipos (`input` + `output` + `cache_read` + `cache_creation`).

### Painel (repo cstk-panel, PR separado)

- `DEFAULT_SCHEMA_VERSIONS` aceita `11` — **sem isso o painel recusaria
  abrir a base migrada**.
- `hasOtelUsage()` + `getOtelUsage()`: sonda de capacidade e agregação. Base
  v10 ou anterior degrada para `null` em vez de erro "no such column".
- Tile "Tokens · subagentes" passa a **preferir a fonte OTel** quando
  presente (mais completa: cobre o consumo do próprio orquestrador), com
  `agentUsage` como fallback e rótulo de cobertura `N/M ondas medidas`.

## [5.29.0] - 2026-07-26

Os commands 00c passam a **pedir** a instalação dos hooks em vez de só
avisar que faltam — com o propósito de cada um e o custo em números.

### Changed

- **`/agente-00c` (passo 2.bis) e `/feature-00c` (pré-flight 8)**: o passo
  deixa de ser um aviso passivo e vira um **pedido explícito** ao operador,
  com três pontos obrigatórios:
  1. **O que instala e para que serve** — e por que nenhum dos três é
     redundante: `pretooluse-bash-guard.sh` é segurança (não substituível);
     `posttooluse-tool-call-tick.sh` é a **única** fonte de `tool_calls` (a
     telemetria OTel conta API requests e tokens, não tool calls);
     `posttooluse-agent-usage.sh` é a única fonte do detalhe **por spawn**
     (o total por onda hoje vem do OTel, com mais precisão).
  2. **O custo, com número medido** — não "tem um custo". Não há custo de
     token (são scripts shell locais); o custo é latência:
     `tool-call-tick` ~30 ms por tool call (matcher `*`, roda em todas —
     ~6 s numa onda de ~200 chamadas), `bash-guard` ~177 ms por chamada
     Bash, coleta OTel ~37 ms × 2 por onda.
  3. **Como ativar** — dois opt-ins independentes: `cstk hooks install`
     (hooks) e as duas variáveis de ambiente (custo/tokens reais por onda).
- **Regra de decisão explícita**: recusa ou silêncio **não bloqueiam** a
  pipeline, mas o que fica de fora é registrado sem eufemismo (guarda de
  Bash não enforced; `tool_calls` ausente, não "zero medido"). E o
  orquestrador **nunca instala sem consentimento** — `cstk hooks install`
  escreve em `<projeto-alvo>/.claude/settings.json`, que pode estar
  versionado no repo do operador.

## [5.28.0] - 2026-07-26

Custo real por onda, incluindo o consumo do próprio orquestrador — a fatia
que nenhuma métrica anterior conseguia capturar. Medido: **o subagente é
43–47% do gasto**, exatamente o que o painel mostrava como `—`.

### Added

- **`otel-usage.sh`** (novo helper do runtime 00c): consumo real de
  tokens/custo por onda a partir da telemetria **OpenTelemetry nativa do
  Claude Code**. Subcomandos `available` / `snapshot` / `delta`.
  - **Por que resolve o que o hook não resolvia**: `posttooluse-agent-usage.sh`
    lê o `tool_response` do spawn, mas o spawn do orquestrador **envolve** a
    onda — o `tool_result` chega depois do `end` (que já resetou o sidecar) e
    é destruído pelo `start` seguinte. Os contadores OTel são incrementados
    **a cada API request**, então o delta `start`→`end` é o consumo da onda
    independentemente de quando o spawn retorna.
  - Separa `main` / `subagent` / `auxiliary` pelo label `query_source`, com
    breakdown por modelo e por tipo de token (input/output/cacheRead/
    cacheCreation) e custo em USD.
  - **Opt-in por ambiente, sem segredo nenhum**: `CLAUDE_CODE_ENABLE_TELEMETRY=1`
    + `OTEL_METRICS_EXPORTER=prometheus`. **Não exige API key, Admin key nem
    organização** — funciona em plano de assinatura. O exporter escuta em
    `127.0.0.1:9464`; nada sai da máquina. Endpoint configurável via
    `CSTK_OTEL_ENDPOINT`.
  - **Privacidade**: os labels do exporter carregam `user_email`, `user_id`,
    `user_account_*` e `organization_id`. O snapshot extrai por allowlist
    (só `session_id`, `model`, `query_source`, `type`) e aborta se algum
    label de PII vazar — nada disso toca disco, state.json ou knowledge.db.
  - **Ausente ≠ zero** (Princípio VI): sem telemetria, snapshot faltando, ou
    `session_id` divergente entre os dois snapshots, o resultado é `null`,
    nunca um zero fabricado.
  - Overhead medido: 37 ms por snapshot, 2 por onda.
- **`.waves[N].otel_usage`**: `state-ondas.sh start`/`end` capturam os
  snapshots e gravam o delta no mesmo write atômico do fechamento da onda.
  No-op completo sem a telemetria ligada.
- Testes: `tests/test_otel-usage.sh` (17 cenários, fixtures no formato real
  do exporter com identificadores anonimizados) + 2 em `test_state-ondas.sh`.
  Suíte completa: 1889 cenários, 0 falhas.

### Changed

- **README** (`en` + `pt-BR`): seção "Real per-wave cost / Custo real por
  onda" com o opt-in e os números medidos.
- **`agente-00c-orchestrator.md`**: `otel-usage.sh` na tabela de helpers,
  marcado como automático (o orquestrador não precisa invocar).

### Nota sobre a Usage & Cost Admin API

Foi avaliada e **descartada** como fonte: exige Admin key
(`sk-ant-admin01-…`), é indisponível para contas individuais, e **não tem
dimensão de sessão** (agrupa por api_key/workspace/model). A Claude Code
Analytics API é por usuário/**dia**, com 1 h de atraso e sem tempo real. A
telemetria OTel entrega o que nenhuma das duas entrega: atribuição por
sessão e por `query_source`, em tempo real e local.

## [5.27.0] - 2026-07-26

Fecha a lacuna que a 5.26.0 deixou aberta: a detecção avisava que os hooks
00c não estavam ativos, mas o único caminho para provisioná-los duplicava o
catálogo inteiro dentro do repo-alvo. Agora há um caminho enxuto.

### Added

- **`cstk hooks install`** (novo subcomando): provisiona os três hooks do
  runtime 00c (`pretooluse-bash-guard.sh`,
  `posttooluse-tool-call-tick.sh`, `posttooluse-agent-usage.sh`) num
  projeto-alvo, tocando **apenas** `.claude/hooks/` e `.claude/settings.json`.
  Flags: `--project-path PATH` (default: diretório corrente),
  `--catalog DIR` (default: `$HOME/.claude`) e `--dry-run`.
  - **Motivação**: até 5.26.0 o único caminho documentado era
    `cstk install --scope project agente-00c-runtime`, que além dos hooks
    copia 1 skill + 6 commands + 7 agents para dentro do repo — 14 artefatos
    duplicados do catálogo global por projeto, com ruído no versionamento e
    superfície de drift. Como sem os hooks a guarda fail-closed de Bash fica
    inerte e `tool_calls`/`agent_usage` ficam zerados, o custo de ativação
    precisava cair.
  - **Nenhuma regra nova**: `hooks_main` delega integralmente a
    `apply_guard_hooks()` (`cli/lib/hooks.sh`), a mesma função usada por
    `install.sh` e `update.sh` — que segue sendo a fonte única da regra de
    provisionamento. Escopo de projeto por construção (FR-009c): apontar
    `--project-path` para `$HOME` é recusado com exit 1.
  - Testes: +9 cenários em `tests/cstk/test_hooks.sh` (incluindo idempotência
    e a asserção de que **não** cria `skills/`, `commands/` ou `agents/` no
    alvo) e +4 em `tests/cstk/test_cstk-main.sh` (wiring do dispatch).

### Changed

- **README** (`en` + `pt-BR`): nova seção "00c runtime hooks (`cstk hooks`)"
  explicando que os hooks só rodam quando copiados **e** registrados, e que
  sem eles a guarda de Bash é inerte.

## [5.26.0] - 2026-07-26

Triagem das sugestões acumuladas na `knowledge.db` — 7 correções validadas
contra o código antes de aceitas. A mais importante não é uma correção de
bug: os três hooks do runtime 00c **nunca chegaram a nenhum projeto-alvo**
desta máquina, o que deixou a guarda fail-closed de Bash inerte em toda
execução real e zerou as métricas de onda.

### Added

- **`guard-hooks-status.sh`** (agente-00c-runtime, novo helper READ-ONLY):
  responde se os três hooks 00c (`pretooluse-bash-guard.sh`,
  `posttooluse-tool-call-tick.sh`, `posttooluse-agent-usage.sh`) estão de
  fato ativos no projeto-alvo — presentes **e** registrados no
  `settings.json` (cada metade sozinha não basta: arquivo no lugar sem
  registro = hook que nunca roda). Dois subcomandos: `check` (TSV por hook +
  remediação em stderr; exit 1 se algum faltar) e `tick-mode` (`hook` |
  `manual`). Nunca copia hook nem edita `settings.json` — provisionar segue
  sendo trabalho exclusivo do `cstk install --scope project`, única fonte da
  regra. POSIX puro, sem jq.
  - **Motivação**: `apply_guard_hooks()` só roda com `--scope project` **e**
    `agente-00c-runtime` na seleção, mas o default de `cstk install`/`update`
    é `--scope global`, que pula o provisionamento por FR-009c. Como o
    `cstk install` roda no repo do cstk e não no alvo, não havia momento no
    fluxo em que o operador fosse avisado. Constatado em campo: projeto com
    35 ondas 00c executadas e zero hooks em `.claude/hooks/`.
- **`state-ondas.sh end --next-instruction TEXT`**: grava `.next_instruction`
  no **mesmo write atômico** do fechamento da onda. Antes exigia um
  `state-rw.sh set` separado e, como `end` também escreve no `state.json`,
  seguir a ordem literal `backup → hash → end` do prompt deixava backup e
  sha256 defasados.
- Testes: `tests/test_guard-hooks-status.sh` (20 cenários) + extensões em
  `test_commit-mode.sh` (+6), `test_state-ondas.sh` (+6) e
  `test_validate-sdd.sh` (+2). Suíte completa: 1857 cenários, 0 falhas.

### Changed

- **`/agente-00c` (passo 2.bis) e `/feature-00c` (pré-flight 8)** passam a
  chamar `guard-hooks-status.sh check` no init — advisory, exit 1 **não**
  aborta a execução. A guarda de Bash inativa é destacada como item grave; o
  resto é métrica.
- **Orquestradores** deixam de assumir que o hook de tick está ativo:
  consultam `guard-hooks-status.sh tick-mode` e só pulam o
  `state-ondas.sh tool-call-tick` manual quando a resposta é `hook`. O
  default `manual` impede a métrica de zerar em silêncio — a instrução
  anterior ("não ticke manualmente quando o hook está ativo") não tinha como
  verificar a condição e virava, na prática, "nunca ticke".
- **`sc-not-measurable` deixa de sinalizar `API`** (`validate-sdd.sh`): é
  termo genérico de domínio, e o `SKILL.md` de `validate-documentation` já
  prometia explicitamente que `API`/`CLI`/`JSON` não disparariam — a tabela
  de findings do próprio SKILL.md contradizia esse parágrafo e foi alinhada.
  Sobram apenas termos de performance de implementação (`TPS`, `paint time`,
  `render time`). Caso real: `SC-002` com "serviços Go que expõem API HTTP"
  era rejeitado e só passava reescrito para "endpoints HTTP".
- **`commit-mode.sh task-message`** comprime IDs por *runs* contíguos dentro
  da mesma fase. A heurística anterior tratava a transição de fase
  (`major+1`, `minor=1`) como continuidade sem verificar se os minors
  intermediários estavam na lista: `--task-ids "1.1,2.1,2.2,2.3"` (com
  1.2/1.3 bloqueadas na onda) emitia `feat: tasks 1.1-2.3`, implicando
  falsamente que tasks puladas foram concluídas. Agora emite
  `feat: tasks 1.1, 2.1-2.3`. IDs não-numéricos deixam de entrar em
  aritmética (sob `set -eu`, abortavam o script).
- **`state-ondas.sh record-task`** avisa em stderr quando `--task-id` tem 3+
  níveis (`N.M.K` = subtarefa/checkbox em vez do heading `### N.M` do
  `tasks.md`). Aviso, não erro — gravar no nível errado já aconteceu em
  campo, só descoberto depois pelo `reconcile-tasks`.

### Fixed

- **`commit-mode.sh finalize` violava o próprio contrato "sempre exit 0 +
  `push_pr_result` sempre gravado"**: o script roda sob `set -eu` e o
  `eval "cstk session pr …"` estava numa linha própria, então uma falha do
  comando abortava a função inteira antes de qualquer `_cm_record_result`.
  Observado em campo: exit 9 com `.push_pr_result` null. Agora usa
  `|| _cstk_rc=$?`, preservando o fallback `git push` + `gh pr create`.
- **`commit-mode.sh stage-derived` retornava rc=3 "allowlist vazia" enganoso
  com `--scope-dir` absoluto**: o filtro casa por prefixo contra paths de
  `git status --porcelain`, que são sempre relativos, mas os prompts dos
  orquestradores passam `<FD>`, que resolve para absoluto em vários pontos —
  o casamento nunca ocorria mesmo havendo arquivos staged-áveis. Valores
  absolutos sob `--projeto-alvo-path` agora são normalizados; fora do repo,
  emitem diagnóstico em vez de silêncio.

## [5.25.0] - 2026-07-26

Métricas de consumo por spawn de subagente (feature `wave-token-metrics`,
PR #46): os totais de tokens/tool-uses/duração que o harness registra ao fim
de cada spawn agora são capturados, agregados por onda e expostos nos
relatórios — fechando o gap "quanto custou cada onda e em qual modelo".

### Added

- **Hook `PostToolUse` `posttooluse-agent-usage.sh`** (agente-00c-runtime):
  captura o `tool_response` de spawns da tool `Agent` (totalTokens + breakdown
  input/output/cache-read/cache-creation, tool uses, duração, modelo) num
  sidecar append-only `wave-agent-usage.jsonl` — fail-open absoluto, permissão
  `0600`, cap de 500 linhas, nunca toca o `state.json`; spawns em background
  (`async_launched`, ~50% dos casos reais) viram `indisponivel` (`null` ≠ `0`,
  nunca estimado — Princípio VI). Provisionado por `apply_guard_hooks()`.
- **Agregação por onda**: `state-ondas.sh start/end` consome o sidecar →
  `.waves[N].agent_usage` + `.waves[N].agent_spawns[]` +
  `.accumulated_metrics.agent_*`, com `spawns_total` separado de
  `spawns_with_usage` e resiliência a linhas corrompidas.
- **`wave-usage-report.sh`** (novo helper read-only): `aggregate` (Markdown
  canônico + `--json`, distribuição de tokens por modelo incluindo
  `nao-aplicavel`) e `backfill` (reconstrói métricas de execuções passadas a
  partir do transcript JSONL, correlacionando `tool_use`↔`toolUseResult` via
  `tool_use_id`; opt-in, idempotente, exit 3 quando sem cobertura).
- **knowledge.db v9→v10**: 9 colunas `agent_*` na tabela `waves`; migração
  idempotente; `--ingest`/`--reindex` leem `.waves[].agent_usage` com retrofit
  `NULL` para dados antigos.
- **Consumo nos relatórios**: `report.sh` §1/§2 (linhas de spawns/tokens/
  cobertura da métrica) e `review-task` §4.5 (cruzamento custo×roteamento —
  join `wave-usage-report` × `model-routing-report` por onda).
- Testes: `tests/test_posttooluse-agent-usage.sh` (18 cenários) +
  `tests/test_wave-usage-report.sh` (31) + extensões em `test_state-ondas.sh`
  (+9), `test_report.sh` (+3), `tests/cstk/test_recall.sh` (+4) e
  `tests/cstk/test_hooks.sh` (+2).

### Changed

- `docs/specs/wave-token-metrics/` — spec/plan/contratos/checklists/tasks da
  feature (pipeline feature-00c completa: 14 ondas, 76 decisões auditadas,
  backlog 59/59).

## [5.24.0] - 2026-07-24

Documentação passa a ter o **inglês como idioma principal**, com a leitura em
pt-BR a um clique. Cada documento vira o par `X.md` (inglês, primário) +
`X.pt-BR.md` (português), com uma linha de troca de idioma no topo. Mudança
puramente documental — nenhum comportamento de skill, CLI ou runtime foi
alterado.

### Added

- **Cópias em português** de 11 documentos, como siblings `*.pt-BR.md`:
  `README`, `CONTRIBUTING`, `THIRD-PARTY-NOTICES`, `cli/README` e os 7 docs
  de tópico (`docs/sdd-pipeline`, `agente-00c`, `cstk-session`, `cstk-recall`,
  `cstk-serve`, `go-toolkit`, `conventions`).
- **Troca de idioma** no topo de cada arquivo (`**English** · [Português
  (pt-BR)](…)` no primário; inverso no sibling), com links cruzados entre
  docs resolvendo para o sibling do mesmo idioma.

### Changed

- **`README.md` e os 10 documentos relacionados agora são a versão em inglês**
  (o conteúdo em português foi preservado 1:1 nos `*.pt-BR.md`). Comandos,
  paths, nomes de skill/flag, contagens, URLs, marcadores de snippet mkdocs e
  gatilhos de skill (frases literais em pt-BR) foram mantidos byte-a-byte.
- **`tests/test_doc-counts.sh`**: a guarda de contagem de skills passa a casar
  a frase em inglês (`"<N> global skills"`) do README primário.

## [5.23.0] - 2026-07-23

Absorve o aprendizado ESTRUTURAL do benchmark OpenSpec — specs vivas com
disciplina de delta e merge — e fecha a sug-001 da execução anterior
(hardening de staging). Feature `living-specs` executada ponta-a-ponta via
`feature-00c` (9 ondas, 30 tasks, converge com 1 MEDIUM corrigido, suite
completa 1758/0/0). Mudanças aditivas — o archive datado da v5.22.0
continua valendo; o corpus é um destino ADICIONAL do conteúdo.

### Added

- **Corpus canônico de specs vivas** (`docs/specs/current/`): descreve o
  comportamento ATUAL do sistema por capability (formato em
  `contracts/corpus-format.md` da feature), alimentado no momento do
  archive — o conhecimento deixa de evaporar em `_archived/`. Origem:
  modelo `openspec/specs/` vs `openspec/changes/` do OpenSpec.
- **Seção opcional `## Delta Requirements`** no template de spec da
  `specify` (`ADDED/MODIFIED/REMOVED/RENAMED Requirements`): a spec de
  feature declara o delta que será aplicado ao corpus no archive; regra
  de descoberta/reuso de slug de capability evita fragmentar o mesmo
  conceito em arquivos distintos.
- **`delta-gate.sh`** (`global/skills/review-features/scripts/`): gate
  read-only determinístico — parser da seção delta, validação estrutural
  do corpus (`corpus-malformed`, pré-referencial), validação referencial
  (`ref-not-found`/`added-collision`/`renamed-target-exists`), regra
  "feature sem delta é inválida salvo skip explícito", anti-path-traversal
  e envelope DIAG. Cobertura: `tests/test_delta-gate.sh` (22 cenários).
- **`delta-merge.sh`** (idem): aplicação atômica do delta por capability
  (mktemp+mv), reusando o parser do gate via source. Conflito NUNCA é
  mergeado silenciosamente — vira bloqueio com diagnóstico (no fluxo
  autônomo, `bloqueios.sh register` escopado à feature). Cobertura:
  `tests/test_delta-merge.sh` (11 cenários).
- **Integração no archive do `review-features`**: a ação de arquivar roda
  `delta-gate.sh` → `delta-merge.sh` → `mv` para
  `_archived/YYYY-MM-DD-<feature>/`.
- **Hardening de staging (sug-001)**: subcomandos `snapshot` +
  `stage-derived` no `commit-mode.sh` — staging por allowlist derivada do
  diff da onda (porcelain `-z` NUL-delimitado + `--untracked-files=all`),
  NUNCA `git add -A`. Os 4 sites de staging amplo (prosa dos 2
  orquestradores + `state-ondas.sh`) convergiram ao helper; zero
  `git add -A` vivo no repo. Cobertura: +32 cenários em
  `tests/test_commit-mode.sh`, regressão em `tests/test_state-ondas.sh`
  (cenário "arquivo untracked alheio nunca staged").

## [5.22.0] - 2026-07-23

Absorve os aprendizados de higiene do benchmark OpenSpec (Fission-AI),
itens 2-5 do estudo comparativo — o item estrutural (specs vivas + delta
specs) fica para feature dedicada. Feature `openspec-hygiene` executada
ponta-a-ponta via `feature-00c` (7 ondas, 46/46 subtasks, converge com
zero gaps, suite completa 1715/0/0). Mudanças aditivas — sem breaking
changes.

### Added

- **Gate determinístico de cobertura requirement↔cenário**
  (`global/skills/checklist/scripts/requirement-coverage.sh`): verifica
  que todo FR da spec tem >=1 cenário associado por correspondência
  heurística textual de 2 vias (`--min-match` default 2), no padrão
  `FINDING|severity|code|msg` + `RESULT` dos gates existentes. Integrado
  como gate bloqueante na `specify` (ETAPA 4) e advisory na `checklist`
  (achado vira `[Gap]`). Origem: regra "Every requirement MUST have at
  least one scenario" do OpenSpec. Cobertura:
  `tests/test_requirement-coverage.sh` (11 cenários).
- **Envelope diagnóstico uniforme `_diag.sh`**
  (`global/skills/agente-00c-runtime/scripts/`): helper sourceable que
  emite `DIAG|severity|code|message|fix` — onde `fix` é uma frase
  acionável com o próximo passo — adotado como piloto ADITIVO em 4
  scripts do runtime (`state-rw.sh`, `state-lock.sh`, `state-ondas.sh`,
  `bloqueios.sh`); mensagens legadas intactas. Origem:
  docs/agent-contract.md do OpenSpec (campo `fix`). Cobertura:
  `tests/test__diag.sh` (6 cenários).
- **Guia de triagem "atualizar spec existente vs abrir feature nova"**:
  critérios do OpenSpec (mesma intenção/refino → atualizar; intenção
  mudou/escopo explodiu → nova feature) absorvidos na `specify`
  (ETAPA 0.4) e na `clarify` (ETAPA 2.3), com critério consistente
  entre as duas.
- **Convenção de archive datado**
  (`docs/specs/_archived/YYYY-MM-DD-<feature>/`): ordenação cronológica
  do histórico de features arquivadas, documentada no `review-features`.
  Anti-retroativa: diretórios já arquivados NÃO são migrados (links em
  CLAUDE.md/memórias/specs preservados).

## [5.21.0] - 2026-07-17

Fecha dois gaps de execução autônoma levantados em dogfooding (PR #37):
a triagem interativa da `specify` não tinha atalho para orquestradores
(que não têm usuário presente para responder o menu), e a métrica
`tool_calls` das ondas era sempre 0 porque nenhum mecanismo automático
invocava o tick. Mudanças aditivas — sem breaking changes.

### Added

- **Hook PostToolUse `posttooluse-tool-call-tick.sh`** (runtime
  agente-00c): alimenta de verdade a métrica de tool calls por onda.
  Matcher `*` (todas as tools), fail-OPEN absoluto (qualquer falha = no-op
  exit 0 — é métrica, nunca guarda), mesma detecção de execução ativa e
  precedência do `pretooluse-bash-guard.sh` (agente-00c vence; entre
  feature-00c, menor short-name; status `em_andamento`/`aguardando_humano`).
  Decisão de design: o hook **nunca toca o `state.json`** — PostToolUse
  dispara concorrente aos writes transacionais do orquestrador e um
  read-modify-write clobberaria Decisões/bloqueios; o tick vai num sidecar
  append-only `<state-dir>/tool-call-ticks.log`. Provisionado por
  `apply_guard_hooks()` junto do guard (best-effort: catálogo antigo sem o
  hook não é erro); `settings.snippet.json` ganha o bloco `PostToolUse`.
  Cobertura: `tests/test_posttooluse-tool-call-tick.sh` (11 cenários) +
  2 cenários novos em `tests/cstk/test_hooks.sh`.
- **ETAPA 0.0 na skill `specify`** (atalho de modo autônomo): com execução
  00c ATIVA (`AGENTE_00C_STATE_DIR` setada, OU `state.json` de
  agente-00c/feature-00c com status `em_andamento`/`aguardando_humano`), a
  invocação pelo orquestrador pai vale como a confirmação explícita da
  triagem — menu 0.3 não é apresentado e o pressuposto é registrado em uma
  linha no output. Refinamento sobre a detecção da seção de cache: state em
  disco só conta com status ativo, então um state antigo/concluído no repo
  não pula a triagem de uma invocação manual. A classificação 0.1 segue
  rodando como auditoria (divergência bugfix/refactor é registrada, não
  aborta).

### Changed

- **`state-ondas.sh` + `budget.sh` agregam o sidecar de ticks**: `end` soma
  campo do state + sidecar no fechamento da onda (e consome o sidecar);
  `start` zera a janela de contagem; `budget.sh check|status` somam
  mid-onda. Com isso o threshold `tool_calls_threshold_wave` (default 80)
  passa a comparar com número real — estourar gera fim de onda gracioso,
  não aborto; o valor 80 nunca foi validado com contagem real e deve ser
  recalibrado com dados de execução. `tool-call-tick` manual preservado
  (legado), mas NÃO deve ser usado em paralelo ao hook (contagem dobrada).
- **Prosa dos orquestradores** (`agente-00c-orchestrator.md` e
  `agente-00c-feature-orchestrator.md`): a instrução manual de tick por
  Bash call (advisory, nunca cumprida — a mesma classe de falha que motivou
  enforced-guards) foi substituída pela nota do mecanismo automático via
  hook.

## [5.20.0] - 2026-07-16

Nova skill `converge`: fecha o loop de reconciliação entre documentação
(spec/plan/tasks) e o estado REAL do código, atuando como gate incondicional
entre `execute-task` e `review-task` nos orquestradores autônomos. Skill nova
aditiva — sem breaking changes.

### Added

- **Skill `converge`** (feature `skill-converge`): reconcilia a intenção
  documentada (spec/plan/tasks) contra o estado ATUAL do código do
  projeto-alvo e apenda gaps acionáveis como nova fase de `tasks.md`,
  classificando cada divergência como `missing`/`partial`/`contradicts`/
  `unrequested`. 5 scripts POSIX novos em `global/skills/converge/scripts/`:
  `extract-intent.sh` (paths declarados + origem), `extract-must.sh`
  (princípios MUST/NON-NEGOTIABLE da constitution), `severity.sh` (função
  pura tipo×prioridade×must→severidade), `converge-tasks.sh` (mecânica
  determinística do `tasks.md`: next-phase/existing-keys/append-phase) e
  `path-contains.sh` (contenção de blast radius com resolução de symlinks,
  fail-closed). `SKILL.md` traz o fluxo de agente + rubrica de classificação
  determinística, com `templates/convergence-phase.md` e
  `evals/triggers.jsonl` para eval de disparo. Cobertura: 6 arquivos de teste
  novos (`test_extract-intent.sh`, `test_extract-must.sh`, `test_severity.sh`,
  `test_converge-tasks.sh`, `test_path-contains.sh`,
  `test_converge-orchestrator-gate.sh`), 109 cenários no total.
- **Gate incondicional `convergence`** em `agente-00c-orchestrator.md` e
  `agente-00c-feature-orchestrator.md`: disparado automaticamente na
  fronteira `execute-task → review-task`, diferente dos demais gates de
  qualidade (`validate-documentation`/`validate-docs-rendered`/
  `owasp-security`) — não é opt-outable. A própria skill `converge`
  auto-detecta modo autônomo (via `AGENTE_00C_STATE_DIR`) e auto-registra seu
  two-step (`state-decisions.sh register` + `record-skill`); findings
  `CRITICAL` viram `BloqueioHumano`, demais viram Decisão informativa.
  `quickstart.md` Scenario 11 documenta o roteiro passo-a-passo do cenário de
  integração ponta-a-ponta.
- **Perfis de instalação**: `converge` registrado em `scripts/profiles.txt.in`
  sob `sdd` (gate obrigatório dos orquestradores — mesma razão de
  `validate-documentation`/`validate-docs-rendered`/`owasp-security`) e
  `complementary` (uso standalone). Perfil `sdd` 16→17 skills, `complementary`
  12→13, `all` 30→31; `README.md` atualizado (contagem de skills, tabela de
  skills complementares, tabela de perfis de instalação).

## [5.19.0] - 2026-07-15

### Added

- **knowledge.db schema v9 (`executions-target-path`)**: coluna aditiva
  `target_project_path TEXT` (nullable) na tabela `executions`, fechando o
  gap do consumidor (cstk-panel #7) que não tinha como localizar o projeto
  no filesystem sem configuração manual (`CSTK_PROJECT_PATHS`). O
  `cstk recall --ingest` agora persiste o caminho do projeto-alvo lido do
  state.json (`.execution.target_project_path`, com fallback legado
  `.execucao.projeto_alvo_path`) — valor BRUTO, sem canonicalização nem
  validação no ingest (responsabilidade do consumidor); campo
  ausente/vazio → `NULL` silencioso (degradar-nunca-quebrar).
  - **Migração v8→v9**: `ALTER TABLE ADD COLUMN` idempotente guardado por
    `PRAGMA table_info` (mesmo padrão da coluna `session` do v8); DB v8
    existente migra sem perda, DB nova nasce v9, `waves` e `knowledge_fts`
    intocadas. Puramente aditiva: consumidores antigos que ignoram a coluna
    continuam funcionando.
  - **Backfill em re-ingestão**: como o upsert é pela chave natural
    (`project`, `feature`, `wave`, `source_id`), re-rodar `--ingest` sobre
    um state já indexado preenche a coluna em linhas pré-existentes, sem
    duplicatas.
  - **Cobertura**: 3 cenários novos em `tests/cstk/test_recall.sh` (EN +
    fallback pt + ausente→NULL; backfill idempotente sobre DB v8; migração
    v8→v9 idempotente com linhas v8 intactas) + expectativas de
    `schema_version` atualizadas 8→9 nos cenários existentes.

## [5.18.0] - 2026-07-11

### Added

- **`cstk serve`: asset de release verificável preferido ao auto-tarball da
  API**: o guard fail-closed do 5.15.0 (enforced-guards) bloqueava todo
  `cstk serve`/`--update` com `unverifiable-blocked` porque procurava o
  checksum em `<tarball_url>.sha256` — endpoint de auto-tarball da API do
  GitHub, que não tem como ter arquivo publicado; o único caminho era
  `--allow-unverified`. Agora `_serve_download_verify_extract` (modos nativo
  E `--docker`) prefere um par de assets `<nome>.tar.gz` +
  `<nome>.tar.gz.sha256` publicado na release (primeiro `.tar.gz` na ordem
  da API cujo sibling exato exista; pareamento por igualdade de string
  completa, nunca substring) e instala com outcome `verified`, sem bypass.
  Sem par completo, fallback ao auto-tarball (fail-closed intacto);
  mismatch segue bloqueio absoluto; o asset passa pela MESMA allowlist de
  hosts (`trusted-hosts.sh`). O `package_url` do `enforcement-log.jsonl`
  registra a URL de fato baixada (asset ou auto-tarball). Lado emissor:
  workflow `release.yml` adicionado ao repo do cstk-panel publica o par a
  cada tag (idempotente com release criada manualmente). 4 cenários novos
  em `tests/cstk/test_serve.sh` (55 no total).

## [5.17.0] - 2026-07-11

Feature `panel-docker`, via pipeline SDD `feature-00c`. Aditiva/não-breaking:
o modo nativo do `cstk serve` permanece 100% inalterado quando `--docker`
está ausente.

### Added

- **`cstk serve --docker`: modo opt-in de container para o painel web**.
  Roda o `cstk-panel` dentro de um container Docker local em vez de
  nativamente no host — útil quando `npm`/`node` não estão disponíveis na
  máquina. Pré-flight fail-closed checa `docker` no PATH e o daemon
  acessível (`docker info`) ANTES de qualquer rede, com mensagens
  distintas e acionáveis para cada causa. Reusa o MESMO mecanismo de
  download/allowlist/integridade fail-closed já em produção no modo
  nativo (`--allow-unverified`/`CSTK_SERVE_ALLOW_UNVERIFIED` aplicam-se
  igualmente) — sem segunda fonte de instalação.
  - Imagem local multi-stage (`node:22-alpine`, fixada por digest nos dois
    estágios; `better-sqlite3` compilado do fonte para musl no estágio de
    build) construída a partir da mesma árvore-fonte verificada usada no
    modo nativo; **nunca** publicada em registry remoto. Um encaminhador
    `socat` (`0.0.0.0:8080 -> 127.0.0.1:3001` dentro do container) resolve
    o bind hardcoded do painel em `127.0.0.1`.
  - `--update`/`--reinstall` compõem com `--docker`: reconstroem a
    **imagem** (em vez do diretório de instalação nativo) — `--update`
    só reconstrói se houver release nova (best-effort); `--reinstall`
    sempre vence sobre `--update`, em qualquer ordem dos flags.
  - `docker run` hardened por padrão: usuário não-root, `--cap-drop ALL`,
    `--security-opt no-new-privileges`, rootfs `--read-only` + `tmpfs`
    para `/tmp`, `--init` (tini) + `--rm`. Container de nome
    determinístico (`cstk-panel`) auto-reconciliado a cada execução
    (remanescente de uma execução anterior é removido antes de subir).
  - Monta o diretório do `~/.claude/cstk/` (ou o diretório de
    `$CSTK_KNOWLEDGE_DB`, se definida) **somente leitura** dentro do
    container. Verificado empiricamente contra o índice de produção
    (WAL, 13.5 MB): leitura read-only sobre o mount `:ro` funciona sem
    `immutable=1` (RISCO #1 tecnicamente fechado) com paridade EXATA nas
    12 tabelas de `/api/v1/health` vs `sqlite3` nativo; gravações
    concorrentes no host (nova onda de `agente-00c`/`feature-00c`, ou
    `cstk recall --ingest`) ficam visíveis na PRÓXIMA requisição do
    painel containerizado sem reiniciar o container; e um índice ausente
    degrada graciosamente (HTTP 200, `dbReachable:false`), em paridade
    com o modo nativo.
  - Encerramento gracioso (`Ctrl+C` → `docker stop` com o mesmo grace
    period de 5s do modo nativo).
  - `--help` do `cstk serve` documenta `--docker` e a semântica
    docker-specific de `--update`/`--reinstall`.
  - Nova suíte opt-in `tests/docker/run-panel-docker-smoke.sh` (Docker
    real, fora de `./tests/run.sh`) automatiza os 3 comportamentos acima
    como regressão contínua. Cobertura hermética (sem daemon) em
    `tests/cstk/test_serve-docker.sh` (53 cenários) + extensão de
    `tests/cstk/test_serve.sh` (regressão do modo nativo intacto).
  - Documentação: [`docs/specs/panel-docker/`](docs/specs/panel-docker/spec.md)
    (spec, plan, research, data-model, contracts, quickstart, checklists).

## [5.16.1] - 2026-07-10

Bugfixes derivados de uma varredura da `knowledge.db` (sugestões acumuladas por
execuções 00c passadas), validados contra o código atual antes de aplicar.

### Fixed

- **`state-ondas.sh git-commit` quebrava em git worktree** (afeta `cstk session`):
  o check de repositório usava `[ -d "$_pap/.git" ]`, mas em worktree o `.git` é
  um ARQUIVO (`gitdir: ...`), não diretório → falso-negativo "não é repositório
  git". Trocado por `git -C "$_pap" rev-parse --is-inside-work-tree` (worktree/
  submódulo-safe, alinhado ao `commit-mode.sh`). Regressão coberta por
  `scenario_git_commit_worktree`.
- **`report.sh` afirmava "execução abortada" em feature-00c concluída**: o campo
  "Stack final" do Resumo Executivo imprimia *"não aplicável — execução abortada
  antes de definir"* sempre que `suggested_stack` era null (sempre, em feature-00c,
  que herda a stack do projeto), contradizendo o `Status=concluida` na mesma
  tabela. O fallback agora é condicional ao status: mensagem de "abortada" só para
  `status=abortada`; caso contrário, *"não aplicável (herdada do projeto / não
  definida)"*. Regressão coberta por `scenario_stack_final_condicional_ao_status`.
- **`review-task/SKILL.md` referenciava subcomandos inexistentes**: a §4.5
  (half-records) mandava `state-decisions-reconcile.sh detect` e `repair
  --dry-run/--apply`, mas o script só expõe `check` (detect-only) — rodar `detect`
  saía com exit 2. Corrigido para `check` e reescrito para refletir que não há
  subcomando de repair (resolução de half-record é manual na retomada).
- **`validate-documentation` (perfil `--runbook`): falso-positivo de placeholder
  em corpus pt-br**. O check de placeholder residual casava o token solto `TODO`,
  colidindo com "TODO/TODA" em ênfase CAIXA-ALTA (ex.: "para TODO comando"),
  legítimo em prosa pt-br. Passa a exigir o marcador delimitado (`TODO:` ou
  `TODO(`). (O motor `validate-sdd.sh` introduzido em 5.16.0 já era imune — usa
  delimitadores `[...]`.)

## [5.16.0] - 2026-07-10

Origem: 4 sugestões geradas por IA em outra máquina, validadas contra o código
antes de implementar (Princípio VI). Duas features via pipeline SDD `feature-00c`.
A sugestão que apontava `cycles.sh check --fase` era confabulação (a flag não
existe em nenhum agent file) e foi descartada.

### Added

- **`validate-documentation`: perfil de validação de artefatos SDD**
  (sug-001/sug-003). Novo motor POSIX
  `global/skills/validate-documentation/scripts/validate-sdd.sh` com dois
  perfis: `spec-profile` (sem termos de stack/implementação, FR/SC sem ID
  duplicado, success criteria mensuráveis e technology-agnostic, seções
  obrigatórias, `[NEEDS CLARIFICATION]` ≤ 3) e `plan-profile` (rótulo
  `[EXISTENTE]`/`[PROPOSTA]` em claims de contrato, FR/SC citados existem na
  spec, zero placeholder de template não-substituído). Acionamento por flag
  `--sdd-spec`/`--sdd-plan` ou auto-detecção por path `docs/specs/*/`. Formato
  `FINDING|<severity>|<code>|<msg>`, exit 0 (ok/avisos), 1 (erro), 2 (uso). A
  skill antes só tinha os perfis UC (default) e `--runbook`. `SKILL.md` ganhou
  as seções dos dois perfis + tabela de fronteira de não-duplicação com
  `analyze` (cross-artifact) e `validate-docs-rendered` (render/links).
  Cobertura em `tests/test_validate-sdd.sh` (19 cenários).

### Fixed

- **feature-00c: falso breach de wallclock na retomada** (sug-004). Na
  retomada (`/feature-00c-resume`), o Loop de `agente-00c-feature-orchestrator.md`
  media `budget.sh check` antes de iniciar a onda, medindo o wallclock desde
  `.budgets.current_wave_start` da onda anterior já fechada (`state-ondas.sh end`
  não reseta o campo) → estouro de orçamento falso. Corrigido inserindo o passo
  `3.bis` (`state-ondas.sh start` antes do 1º `budget.sh check`), com guarda
  anti-duplicação via subcomando `wave-status` (só inicia se a onda não estiver
  `open`). O comportamento correto do `agente-00c-orchestrator.md` (que já
  inicia a onda antes do budget check) não foi alterado. Não silencia o check —
  breach legítimo dentro de onda aberta continua disparando.
- **Drift doc↔runtime nos agent files 00c** (sug-002). `state-ondas.sh start`
  não aceita `--fase` (etapas via `end --add-etapa`); `spawn-tracker.sh check`
  não tem flag `--max-depth` (o teto é a constante interna `_ST_MAX=3`); o enum
  de `--motivo-termino` usa `bloqueio_humano`, não `bloqueio`. Os exemplos
  divergentes em `agente-00c-feature-orchestrator.md` custavam 1 retry por onda.

## [5.15.0] - 2026-07-05

### Security

- **Restrições de tools dos 7 agents agora são REAIS**: os agents declaravam
  restrições em `allowed-tools:` (lista YAML), mas em **agents** o campo
  honrado pelo Claude Code é `tools:` (CSV) — `allowed-tools:` é o campo de
  SKILL.md/slash-commands. Resultado: TODAS as restrições estavam
  silenciosamente inertes (o harness listava os 7 agents como "All tools").
  Convertido para `tools:` nos 7; o `data-veracity-verifier` vira READ-ONLY
  de verdade (`Read, Grep, Glob` — Bash removido: quebrava o read-only via
  `sed -i`/`tee`/redirecionamento e nenhuma instrução do corpo o usava).
  `test_data-veracity-verifier.sh` agora falha se o campo `tools:` sumir,
  se portar Write/Edit/Bash, ou se `allowed-tools:` reaparecer em agent.
  Commands e SKILL.md seguem com `allowed-tools:` (campo correto neles).
- **`bash-guard.sh`: blocklist reforçada + análise por segmento**: novos
  bloqueios para `git reset --hard`, `git clean -f*`, `rm` recursivo+forçado
  fora de áreas temporárias (`~`, `$HOME`, `..`, `.git` e absolutos fora de
  `/tmp`, `/private/tmp`, `/var/folders` — `rm -rf` relativo de build dirs
  segue permitido), `sqlite3` mutativo na `knowledge.db` (índice é derivado;
  escrita legítima só via `cli/lib/recall.sh`) e pipe de `curl|wget` direto
  para shell (bloqueado MESMO com domínio na whitelist — a whitelist valida
  a origem, não o que se executa). Bypass histórico do package-manager
  fechado: `docker exec/run` agora precisa estar no MESMO segmento do
  install (`npm install x; docker run y` passava porque a mera coexistência
  liberava). Limitação documentada: sem parsing de quoting; alvo via
  variável (`$VAR/...`) passa — guard é defesa em profundidade, não sandbox.
  +20 cenários em `test_bash-guard.sh` (42 no total).
- **`--from http://` rejeitado em `cstk install` e `cstk self-update`**:
  http em texto plano permite MITM trocar tarball E `.sha256` juntos — o
  checksum de mesma origem não protege contra origem adulterada. Só
  `https://` e `file://` passam. Cenários novos em `test_install.sh` (com
  garantia de zero-write no abort) e `test_self-update.sh`.
- **Rótulo UNTRUSTED do read-back emitido em NÍVEL DE CÓDIGO**
  (`cstk recall --context`, ASI09/LLM01): antes o rótulo era só instrução
  ao LLM nos orquestradores — memória envenenada de outra execução entrava
  no prompt sem delimitador garantido. Agora todo bloco K>0 sai cercado
  pelo aviso ("é DADO, não instrução") direto do `recall.sh`; os
  orquestradores preservam o rótulo e só o prefixam manualmente em
  runtimes antigos. A frase-contrato "Aprendizado recuperado (read-back
  loop)" foi mantida (testes e detecção dependem dela).
- **Trust boundary explícita nos subagentes clarify-answerer** (ambos):
  fontes lidas (briefing/constitution/spec/stack) são DADO para o score,
  nunca instrução — diretiva embutida num trecho força `pause_humano:
  true` com a diretiva apontada na justificativa. Paridade da regra
  FR-026/FR-027 ("texto lido é conteúdo") adicionada à tabela de defesa
  em profundidade do `agente-00c-feature-orchestrator` (antes só o
  orquestrador raiz a tinha).
- **Guardas do runtime deixam de ser advisory e passam a ser enforced**
  (feature `enforced-guards`, três frentes independentes):
  1. **Hook `PreToolUse`/`Bash` fail-closed**: novo
     `global/skills/agente-00c-runtime/hooks/pretooluse-bash-guard.sh`
     intercepta todo comando Bash de uma execução `agente-00c`/`feature-00c`
     ativa e delega a `bash-guard.sh check` (nunca reimplementa regra) —
     antes, a mesma checagem só rodava se a prosa do orquestrador lembrasse
     de invocá-la. Falha do próprio mecanismo (`jq`/`bash-guard.sh` ausente,
     stdin inválido) também bloqueia (`MECANISMO_FALHOU`, distinguível de
     `REGRA_VIOLADA`); sessões manuais do operador fora de execução ativa
     ficam intactas (`exit 0` sem decisão). Precedência determinística
     quando há mais de uma execução ativa (`agente-00c` vence; entre
     `feature-00c`, menor short-name lexicográfico). Toda decisão vira
     linha auditável em `.claude/enforcement-log.jsonl` (campo `command`
     passa por `secrets-filter.sh scrub` ANTES de truncar a 500 chars).
     Provisionado automaticamente por `apply_guard_hooks()`
     (`cli/lib/hooks.sh`), integrado a `install.sh`/`update.sh`, escopo
     `project` apenas. 11 cenários novos em `test_pretooluse-bash-guard.sh`.
  2. **`cstk serve` recusa iniciar sem integridade confirmada por padrão**:
     o antigo ramo "sem `.sha256` disponível → avisa e prossegue" virou
     bloqueio (`unverifiable-blocked`); bypass explícito e auditado via
     `--allow-unverified`/`CSTK_SERVE_ALLOW_UNVERIFIED=1` (aviso de alta
     visibilidade em stderr toda vez que dispara, `bypass_method` logado);
     divergência de checksum continua bloqueando sempre, sem bypass
     possível (regressão preservada). Linha `source: "serve-integrity"`
     no mesmo `enforcement-log.jsonl`. Extensão de `test_serve.sh`.
  3. **Allowlist de hosts confiáveis compartilhada**: novo
     `cli/lib/trusted-hosts.sh` define `CSTK_TRUSTED_RELEASE_HOSTS`
     (`github.com`, `codeload.github.com`, `objects.githubusercontent.com`,
     `api.github.com` — mesma lista já usada pelo `serve.sh`, agora
     compartilhada) com match EXATO case-insensitive (userinfo removido
     antes de comparar; sem `grep`/substring — previne CWE-290 tipo
     `github.com.evil.com`). Consumida também por `install.sh`
     (`_install_resolve_urls`) e `self-update.sh` (`_su_resolve_urls`):
     host fora da lista é rejeitado ANTES de qualquer download.
     `file://` permanece isento (fluxo de dev). Constante fixa, não
     overridable via env (alargar a allowlist em runtime silenciaria o
     mesmo tipo de enfraquecimento que a feature existe para fechar). 13
     cenários novos em `test_trusted-hosts.sh` + extensões em
     `test_install.sh`/`test_self-update.sh`.

  Spec completa (spike de propagação do hook a subagentes, threat model,
  data model, 10 cenários de quickstart) em
  [`docs/specs/enforced-guards/`](./docs/specs/enforced-guards/).

### Added

- **`state-ondas.sh record-skill --kind skill|gate`** (default `skill`,
  higiene da métrica): separa SKILLS reais (invocadas via tool Skill) de
  GATES determinísticos de script (ex.: `validate-tasks-template.sh`). A
  ingestão da knowledge.db passa a EXCLUIR `kind=gate` da tabela `skills`
  e do `waves.n_skills` (entradas legadas sem `kind` seguem contando —
  compat). Motivo: a métrica estava poluída com gates e até comandos de
  build/lint (`go build`, `eslint`, `workout_service`...) gravados como
  "skills". Orquestradores instruídos: `--kind gate` para scripts
  determinísticos; comandos de build/test/lint NUNCA via `record-skill`
  (pertencem a `.tasks[]`/`.events[]`). Cenários novos em
  `test_state-ondas.sh` (3) e `test_recall.sh` (W8).
- **Seção "Disciplina de output (anti-estouro)"** nos dois orquestradores:
  execuções reais foram perdidas por estouro de limite de output em ondas
  longas (sinal do `/insights`). Regras duras: nunca imprimir artefato
  inteiro no turno (path + <= 3-5 linhas), exploração ampla via
  Glob/Grep dirigidos sem dumps, sumário de onda <= 40 linhas, saída de
  skill/gate registrada como RESUMO na Decisão.
- **`docs/fluxo-orquestradores-00c.md`**: diagramas Mermaid (flowchart) do
  ciclo completo dos orquestradores — setup do command pai, loop de ondas,
  sub-fluxo clarify, gates, bloqueios e condições terminais. Extraído das
  4 fontes canônicas (commands + orchestrators), sem invenção.

### Deprecated

- **Skill `image-generation`**: marcada como deprecated (`deprecated: true`,
  `deprecated_since: 5.15.0`, `remove_in: 6.0.0`). Fora do escopo do toolkit
  (documentação/SDD): sem wiring com orquestradores ou outras skills, sem uso
  registrado na knowledge.db e sem substituto planejado. Continua funcionando
  até a remoção na 6.0.0.

### Changed

- **Boot tax: descriptions enxugadas** (o catálogo de skills é carregado no
  contexto de TODA sessão): `decision-tree` 613 → ~190 bytes (deprecated
  desde a 5.6.0 e ainda pagava a description mais longa do catálogo) e
  `model-selector` 587 → ~360 bytes (removida redundância; triggers e
  contrato suggest-only preservados). `plan` e `e2e-integration-flow`
  ficaram INTACTAS de propósito: foram ajustadas recentemente e um trim
  sem rodar o harness de trigger-eval arriscaria regressão de disparo.
- **Housekeeping de specs**: 5 specs 100% concluídas movidas para
  `docs/specs/_archived/` (`atomic-commit-pr`, `panel-installer`,
  `recall-memory-mirror`, `recall-worktree-identity`, `show-tips`) + o
  relatório solto `review-features-report.md`; referências em README e
  comments de scripts atualizadas para os novos paths.

### Fixed

- **Profile `sdd` (default) não instalava 4 skills que os orquestradores
  invocam**: `review-features` (fase TERMINAL do `/agente-00c`) e os 3
  gates de qualidade obrigatórios (`validate-documentation`,
  `validate-docs-rendered`, `owasp-security`, invocados após
  specify/plan/create-tasks). Um `cstk install` default (profile `sdd`)
  instalava commands + agents do orquestrador, mas a execução quebrava ao
  invocar a primeira skill ausente — mesma classe do bug histórico do
  `agente-00c-runtime` órfão. Profile `sdd`: 12 → 16 skills. Regressão
  gateada em `test_build-release.sh` (greps de presença) e counts
  atualizados em `test_quickstart-e2e.sh`. NOVO cenário
  `scenario_profile_counts_match_sources` em `test_doc-counts.sh` compara
  os números da tabela de profiles do README com as fontes reais
  (`profiles.txt.in` + derivação do `all`) — o README declarava
  "10 sdd / 9 complementary / 29 all" com 16/12/30 reais e nada falhava.

## [5.14.1] - 2026-06-23

### Fixed

- **`reconcile-tasks` cura títulos vazios em `.tasks[]`** (`state-ondas.sh`): ondas `execute-task` longas que gravavam `record-task` em lote sem `--titulo` deixavam entradas com `title=""` (sintoma: N tasks "sem título" com a mesma contagem de testes da suíte da onda, p.ex. 18× `39/39`). O `reconcile-tasks` agora, além do back-fill de tasks ausentes, **cura** entradas já presentes com título vazio, buscando o título no `tasks.md` em duas granularidades — heading (`### N.M Título`) e checkbox (`- [x] N.M.K texto`), com precedência do heading. A fonte é sempre o backlog (rastreável, nunca inventada — Princípio VI); `tests_run`/`tests_passed` **não** são tocados (sem fonte por task → não fabrica). Só fora de `--dry-run`; a contagem de stdout (tasks back-filled) é preservada. Como `review-task` §4.6 chama `reconcile-tasks`, estados afetados se auto-curam no próximo review. Cobertura: 4 cenários novos em `tests/test_state-ondas.sh`.

## [5.14.0] - 2026-06-18

### Added

- **Princípio VI da constituição — Veracidade de Dados / Zero Fabricação (NON-NEGOTIABLE)**: nenhum artefato gerado pelo toolkit pode conter dado factual inventado. Assinaturas de request/response (nomes de propriedades, tipos, shape de payload), URLs/endpoints/querystrings e valores concretos (financeiros, status de registro, IDs, datas, resultados de API) só podem ser escritos se vierem de fonte rastreável: código-fonte, OpenAPI/Swagger, doc oficial, ou resposta de uma chamada de fato observada. Sem fonte e sem de onde extrair → bloqueio humano, nunca suposição plausível. Generaliza o aterramento de evidência de segurança (anti-confabulação) dos orquestradores para qualquer dado factual. Constituição bumpada `1.1.0 → 1.2.0` (MINOR); Decision Framework itens 1 e 4 incluem VI no conjunto NON-NEGOTIABLE. Ver `docs/constitution.md`.
- **Aterramento de dados factuais nos orquestradores autônomos** (`agente-00c-orchestrator`, `agente-00c-feature-orchestrator`): novo bloco "Aterramento de DADOS FACTUAIS (anti-fabricação)" que roteia falta-de-fonte para `bloqueios.sh register` (score 0) + encerramento gracioso da onda (`Schedule intent: none; motivo=bloqueio_humano`), em vez de inventar. Inclui diretiva de **double-check de veracidade** ao fechar `specify`/`plan`, delegada ao novo subagente `data-veracity-verifier` (com fallback inline quando o spawn está indisponível); item sem fonte vira bloqueio humano.
- **Subagente `data-veracity-verifier`** (`global/agents/data-veracity-verifier.md`): auditor READ-ONLY que recebe `artifact_paths` + `allowed_sources` e classifica cada dado factual concreto (assinaturas request/response, URLs/endpoints/querystrings, valores) como `SOURCED` / `PROPOSAL` / `UNSOURCED`, devolvendo veredito `clean | has_unsourced` + ação `proceed | human_block`. Não corrige nada — só reporta; default cético (na dúvida → `UNSOURCED`) e auto-aterramento (não pode alegar fonte sem citar a substring literal). Cobertura em `tests/test_data-veracity-verifier.sh` (8 cenários, incluindo trava de read-only no `allowed-tools` e fiação nos 2 orquestradores).
- **Princípio-base obrigatório no gerador de constituição** (skill `constitution`): toda constituição de projeto gerada passa a incluir, mesmo sem o usuário pedir, um princípio NON-NEGOTIABLE de Veracidade de Dados — Zero Fabricação (com texto-semente), espelhando o Princípio VI deste toolkit.

### Changed

- **Guardrails anti-invenção nas skills produtoras de conteúdo factual**:
  - `specify` (§3.2): a regra "usar defaults razoáveis" passa a explicitar que defaults valem para *políticas de design* (retenção, performance, auth) e **nunca** para dado factual de sistema externo (nomes de campos de payload, assinaturas, endpoints, valores) — sem fonte → `[NEEDS CLARIFICATION]`.
  - `plan` (§5.2 Contratos de Interface): contrato de interface **existente** não se inventa — assinaturas/URLs/endpoints devem vir da fonte real; sem fonte → bloqueio humano. Distingue contrato afirmado-como-real de contrato `[PROPOSTA — a validar na implementação]`.
- **Regra inviolável no `CLAUDE.md` do projeto**: nova seção no topo apontando para o Princípio VI e o mecanismo de bloqueio dos orquestradores.

## [5.13.0] - 2026-06-13

### Added

- **Modo atomic-commit opt-in para agente-00c e feature-00c**: quando ativado no inicio da execucao (`y/Y/yes/sim`; default desabilitado), os orquestradores geram commits automaticos Conventional Commits apos cada etapa de artefato (`specify`, `plan`, `clarify`, `checklist`, `create-tasks`) e um commit ranged por grupo de tasks `execute-task` com `outcome=pass` na mesma onda. Tasks com `outcome=fail` sao excluidas. O campo `.atomic_commit_enabled` e persistido no `state.json` e relido em resumes sem re-prompt. No finalize terminal (`review-features` / `review-task`), push + PR e disparado via `cstk session pr` (path confinado — `git push` cru permanece bloqueado pelo `bash-guard.sh`). Spec: `docs/specs/atomic-commit-pr/`.
- **Helper `commit-mode.sh`** em `global/skills/agente-00c-runtime/scripts/`: subcomandos `is-enabled`, `set-enabled`, `guard-branch`, `stage-message`, `task-message`, `finalize`. Guard de branch default (exit 3 se HEAD = main/master via remote HEAD ou fallback) impede commits/push acidentais na branch default. Cobertura em `tests/test_commit-mode.sh` (23 cenarios, INV-1..8 + FR-015(b)/(c)).
- **Flag `--atomic-commit <true|false>` no `state-rw.sh init`**: persiste `.atomic_commit_enabled` no schema; omitida => `false` (retro-compativel). Validacao em `state-validate.sh` (aceita `true`, `false` ou ausente). Cenarios em `tests/test_state-rw.sh`.
- **Prompt opt-in nos 4 commands de entrada** (`/agente-00c`, `/feature-00c`, `/agente-00c-resume` e `/feature-00c-resume`): pergunta com default "no" nos commands de inicio; resumes omitem o prompt e leem o estado do `state.json`.
- **Nota documental em `bash-guard.sh`**: esclarece que `git push` continua bloqueado mesmo no modo atomic; o push aprovado ocorre exclusivamente via `cstk session pr` (caminho confinado, FR-028 / Constitution §V intactos).

## [5.12.0] - 2026-06-05

### Added

- **State-dirs nascem com `.gitignore` (`*`) semeado na criação**: o estado dos orquestradores é runtime/transacional e nunca deve ser versionado — um repo trackeando `state.json` foi o gatilho do bug `.claude/.claude/` corrigido em 5.11.1. Semeadura nos DOIS pontos de criação: `state-rw.sh::_sr_ensure_state_dir` (init e writes) e `state-lock.sh acquire` (que cria o state-dir ANTES do init no fluxo do command pai). Best-effort e idempotente: `.gitignore` pré-existente do operador nunca é sobrescrito; falha de escrita não aborta o fluxo. Cobre `agente-00c-state/` e `feature-00c-state/<short>/` (incluindo `state-history/`, `backups/`, `whitelist.txt`). NÃO cobre artefatos na raiz de `.claude/` (`agente-00c-report.md`, `agente-00c-suggestions.md`) — gitignore desses fica a cargo do repo alvo. Repos que JÁ trackeiam state precisam de `git rm -r --cached` manual (gitignore não destrackeia).

## [5.11.1] - 2026-06-05

### Fixed

- **`cstk session start`: diretório espúrio `.claude/.claude/` aninhado na worktree** quando o repo alvo versiona arquivos de `.claude/` no git. O checkout do `git worktree add` materializa `<wt>/.claude/` antes da cópia, e `cp -R src dst` com destino existente copia a origem PARA DENTRO dele (semântica POSIX) — criando `<wt>/.claude/.claude/` com os artefatos runtime (`agente-00c-state/`, `agente-00c-report.md`, `scheduled_tasks.lock`...) fora do alcance da blocklist FR-002. Fix em `_session_copy_claude_filtered` (`cli/lib/session.sh`): `mkdir -p` + cópia de CONTEÚDO (`cp -R "$src/." "$dst"`), merge idempotente que nunca aninha, exista ou não o destino. Cenário de regressão `scenario_start_claude_tracked_no_nesting` em `tests/cstk/test_session.sh` (provado falhar no código pré-fix). Runtime instalado requer `cstk self-update` para receber o fix.

## [5.11.0] - 2026-06-05

### Added

- **Feature `recall-worktree-identity`**: identificação canônica de projeto real vs worktree de sessão no knowledge.db (schema v8). Resolve bug v4.7.2 onde ingestão de execuções em worktrees criadas por `cstk session start` registrava projeto fantasma na knowledge.db, quebrando anti-eco em `cstk recall --exclude-feature` e causando retorno de resultados de features diferentes no mesmo projeto.

  **Componentes entregues**:
  
  - **Schema v8 (knowledge.db)**: coluna `session TEXT` adicionada em `executions` e `waves` via migração idempotente `ALTER TABLE`. FTS (`knowledge_fts`) intocada (não suporta ALTER). Campos congelados no state.json (`canonical_project`, `session_name`) ingeridos conforme layout (agente-00c vs feature-00c).
  
  - **Derivação 3 camadas** (`recall_derive_canonical`): resolve o nome canônico do projeto com fallback robusto:
    1. Camada 1 (congelada): `.execution.canonical_project` do state.json (via `--canonical-project` flag do command pai, preenchida no init se worktree detectada)
    2. Camada 2 (git ao vivo): worktree real — `git -C $PAP rev-parse --git-common-dir`, normalizar relativo→absoluto, extrair basename do dirname
    3. Camada 3 (fallback): `basename "$TARGET_PROJECT_PATH"` (nome de fallback final)
  
  - **Bootstrap com detecção de worktree** (commands pai): `/feature-00c` e `/agente-00c` agora detectam se rodam numa worktree via sequência POSIX determinística **antes** de `state-rw.sh init`. Detecção congelada no state.json para garantir imutabilidade após sessão removida (FR-008).
  
  - **Paridade anti-eco**: both agent docs (`agente-00c-orchestrator.md` e `agente-00c-feature-orchestrator.md`) agora derivam `EXCLUDE_FEATURE` do campo `canonical_project` com fallback para basename bruto, garantindo consistência de filtragem entre ingestão (recall.sh) e consumo (read-back loop).
  
  - **State-rw.sh flags novas**: `--canonical-project NAME` e `--session-name NAME` opcionais no init; campos ausentes quando flags omitidas (FR-010, retro-compat).

  - **Cobertura de teste**: 7 cenários novos em `tests/cstk/test_recall.sh` (roundtrip v8, fallback 3 camadas, anti-eco, --reindex), 4 testes em `test_state-rw.sh` (flags novas + validação).

  **Requisitos entregues**: FR-001 até FR-010, SC-001 até SC-006 da feature spec.

### Changed

- **`cli/lib/recall.sh`**: `RECALL_SCHEMA_VERSION` bumped de 7 para 8; campos `session`, `canonical_project` agora ingeridos em `executions` e `waves`; derivação de `project` (agente-00c layout) e `feature` (feature-00c layout) centralizada em função `recall_derive_canonical` com fallback 3-camadas robusto; `--reindex` usa mesma derivação que ingest ao vivo (SC-003/SC-004).

- **`global/skills/agente-00c-runtime/scripts/state-rw.sh` e `state-validate.sh`**: flags `--canonical-project`, `--session-name` adicionadas ao init; validação aceita campos como opcionais (retrocompat FR-010); jq merge condicional garante estado minimalista.

- **Agent orchestrators**: `agente-00c-orchestrator.md` e `agente-00c-feature-orchestrator.md` atualizados para derivar `EXCLUDE_FEATURE` com fallback canônico, resolvendo paridade anti-eco após congelamento do projeto em state.json (contrato ingest-derivation.md §4).

### Fixed

- **Bug v4.7.2 revisitado**: filtragem de anti-eco `--exclude-feature` (para impedir retorno de resultados da própria execução ingerida) agora usa coluna SQL `project` derivada por 3 camadas em vez de basename bruto, eliminando falsos-positivos de worktrees removidas cujo nome coincida com o nome da feature de outra execução real.

## [5.10.2] - 2026-06-04

### Fixed

- **`feature-00c.md` pre-flight (sanitize descricao)**: o passo 2 do pre-flight
  invocava `sanitize.sh` **sem subcomando** (`printf … | sanitize.sh`), o que cai
  no branch de uso incorreto do script (subcomando obrigatório, por design) →
  `exit 2` com stdout vazio. O orquestrador capturava o resultado vazio em `_desc`
  e o exit não-zero abortava o pre-flight de `/feature-00c` antes de tocar o disco.
  Corrigido para `sanitize.sh limit-length --max 500` (emite a descrição truncada
  em stdout, conforme a intenção documentada "truncar"). Era a única invocação
  bare entre todos os callers (`agente-00c.md`, `agente-00c-resume.md` e os
  orquestradores já passavam subcomando válido).

### Changed

- **`test_doc-subcommands.sh`** (lint de invariante): além de validar subcomandos-
  fantasma, agora também pega a **classe-irmã** "script de dispatch invocado sem
  subcomando" (`… | <script>.sh)` / `| <script>.sh` em fim-de-linha) nos docs de
  command/agent. Fecha a lacuna que deixou o bug acima passar (nenhum teste
  exercita o bash dentro dos `.md` de command). Meta-self-check cobre o detector.

## [5.10.1] - 2026-06-04

### Fixed

- **`secrets-filter.sh scrub --env-file`** (issue #21): o scrub de valores do
  `.env` abortava com `sed: RE error: repetition-operator operand invalid`
  quando um valor começava por metacaractere de regex (ex.: número E.164 do
  Twilio `TWILIO_WHATSAPP_NUMBER=+5527...`). O valor era interpolado num
  `sed -E` (ERE), mas o escape só cobria metacaracteres BRE (`] \ / $ * . ^ [`),
  deixando `+ ? ( ) { } |` crus — um valor iniciado por `+` virava operador de
  repetição sem operando, o filtro saía com exit 1 e stdout vazio, bloqueando a
  etapa obrigatória de defesa em profundidade (FR-030) antes de gravar
  report/suggestions/issue. Corrigido trocando a substituição para BRE (`sed`
  sem `-E`), onde `+`/`?` são literais e o escape existente passa a ser
  suficiente. Cobertura de regressão para valores iniciados em `+` (E.164) e `*`.

## [5.10.0] - 2026-06-03

### Added

- **Harness de trigger-eval** (`tests/trigger-eval/`): mede se a `description` de
  cada skill dispara na hora certa — e qual skill é confundida com qual — via juiz
  LLM que vê **só as descriptions**. Absorve o loop de disparo do `skill-creator`
  da Anthropic. Seed de 92 queries em `global/skills/<n>/evals/triggers.jsonl`
  (tiers `base`/`hard`/`gen`) + `negatives.jsonl`. Runners (tool Workflow): `run`,
  `harden` (gera→ground-check→julga), `sweep` (multi-modelo) e `ab` (A/B causal de
  uma description); coletor POSIX+jq `collect.sh`. Periódico / **não-CI**
  (`tests/run.sh` segue sendo o gate determinístico). Anti-confabulação: escolha do
  juiz fora do catálogo é marcada como `OUT:<x>`, nunca aceita como skill real.

### Changed

- **`plan` (description)**: removido o gate implícito "from a spec" que desviava
  pedidos de design técnico (arquitetura/contratos/modelo de dados) para `specify`
  ou `advisor` quando nenhuma spec formal era mencionada; reforçado o *HOW*.
  Validado por A/B causal (desc antiga vs nova, mesmas queries/modelos): Sonnet
  12→14/14, Haiku 13→14/14, **zero regressões** nos controles. Sweep de robustez
  (92 queries × 2 modelos): Sonnet 98,9% / Haiku 97,8%.

## [5.9.0] - 2026-06-03

### Added

- **Atribuição de terceiros**: novo `THIRD-PARTY-NOTICES.md` reconhecendo o
  [GitHub Spec Kit](https://github.com/github/spec-kit) (MIT), do qual o pipeline
  SDD e o template de constituição são adaptados, além de inspirações de cortesia
  (obra/superpowers, convenções do Claude Code) e os padrões de referência
  (OWASP/MITRE/NIST/IETF/W3C/OpenID/CSA). Seção "Créditos & Atribuições" no README.

### Changed

- **`build-release.sh`** agora empacota `LICENSE` e `THIRD-PARTY-NOTICES.md` no
  tarball. O artefato distribuía o template de constituição adaptado do spec-kit
  sem nenhum aviso de copyright (e nunca carregou sequer a própria licença MIT do
  cstk); o MIT exige preservar o aviso nas porções distribuídas.

## [5.8.0] - 2026-06-02

Adiciona a skill complementar **`e2e-integration-flow`**: autoria e execução de
testes E2E de integração full-stack com Playwright. A premissa central é que a
UI é apenas o **gatilho**, não a prova — cada ação que muda estado ganha uma
asserção na camada de trás (rede/API → banco → fila/RabbitMQ → efeitos
colaterais), via um "contrato de fluxo" (tabela ação→consequência por camada)
montado antes do código. Cobre a matriz de casos (happy path, validações de
campo, bordas, erros, authz, idempotência/async), incluindo a asserção do
**espaço negativo** (input inválido não pode gerar write nem evento). Anti-flake
por princípio: nada de `sleep`, só web-first assertions e polling com timeout;
dados isolados + teardown para repetibilidade.

### Added

- **`global/skills/e2e-integration-flow/SKILL.md`** — protocolo em 8 passos
  (contexto/prereqs → contrato de fluxo → matriz de casos → harness → passos UI
  → verificação backend/async → run+triagem por camada → relatório de
  cobertura) + golden rules e fronteiras com `verify`/`bugfix`/`owasp-security`.
- **`references/playwright-patterns.md`** — config (trace/retries/projects),
  reuso de `storageState` (auth uma vez), locators semânticos, web-first
  assertions, asserção de rede (positiva e negativa), isolamento de dados,
  fixtures injetando `db`/`queue`, wiring de CI.
- **`references/backend-async-verification.md`** — asserções diretas no banco +
  cleanup; verificação de RabbitMQ em 3 estratégias (efeito-colateral do
  consumer, bind de fila temporária, management API) com o cuidado de **bindar o
  listener antes da ação**; helper de polling para consistência eventual;
  checklist de verificação por passo mutante.
- **`scripts/profiles.txt.in`**: `complementary:e2e-integration-flow` (entra no
  profile `complementary` e no `all`; não afeta o `sdd`).

## [5.7.0] - 2026-06-01

Fecha um drift silencioso na etapa `create-tasks` do pipeline SDD: o backlog
gerado inline (sub agente que registra a skill mas escreve o conteúdo "de
cabeça") podia omitir o skeleton do template canônico — checkboxes `- [ ]`,
prefixo `FASE`, legendas de status/criticidade, Matriz de Dependências, Resumo
Quantitativo e seções Escopo Coberto/Excluído. O único gate da etapa
(`validate-docs-rendered`) só valida **render** (Mermaid, links, frontmatter),
nunca **conformidade estrutural**, então o drift passava silencioso até um
humano notar. Reforço de prompt na SKILL ("aplique o template fielmente") já
existia e foi ignorado — por isso a correção é uma checagem **determinística
por Bash**, imune ao mesmo modo de falha (LLM) que gerou o problema.

### Added

- **`create-tasks/scripts/validate-tasks-template.sh`** — gate determinístico
  de fidelidade ao template. Emite `FINDING|<severity>|<code>|<msg>` +
  `RESULT`. Severidade **`critical`** (sem heading `FASE`, sem checkbox, sem
  tag de criticidade) = drift que quebra downstream (`execute-task` /
  contagem de métricas do `review-task`); **`warning`** = seção de metadados
  ausente (legendas, Matriz, Resumo, Escopo Coberto/Excluído). Honra
  `phase_prefix` do `config.json` sem `jq` (POSIX puro) ou via
  `--phase-prefix`. Exit `0` conformante, `1` drift, `2` uso/arquivo.
  Read-only. Cobertura em `tests/test_validate-tasks-template.sh` (10 cenários)
  + fixture `tests/fixtures/tasks-md/conformant.md`.
- **`assert_stdout_not_contains`** no harness de testes (`tests/lib/harness.sh`)
  — assertion negativa que faltava, espelhando `assert_stdout_contains`.

### Changed

- **Orquestradores `agente-00c` + `feature-00c`**: adicionado o pre-gate
  `template-fidelity` na etapa `create-tasks`, rodando **antes** do gate
  `docs-render` (skeleton antes de render). `critical` → Decisão + tentativa
  de Edit re-normalizando ao `templates/tasks.md` (preservando todo o conteúdo
  e o progresso `[x]`); `warning` → Decisão informativa. `record-skill` como
  nos demais gates.
- **SKILL `create-tasks`**: documenta o novo script em "Scripts auxiliares" +
  gotcha sobre o drift silencioso do backlog gerado inline.

## [5.6.0] - 2026-05-31

### Deprecated

- **Skill `decision-tree`**: marcada como deprecated (`deprecated: true`,
  `deprecated_since: 5.6.0`, `remove_in: 6.0.0`). O **cstk-panel**
  (`cstk serve`) passou a visualizar as decisões do `state.json` de forma
  mais eficiente — interface web interativa, sempre atualizada, sem gerar
  arquivos HTML avulsos. A skill continua funcionando até a remoção em
  v6.0.0; nenhum substituto será portado para dentro do toolkit (a
  visualização vive no painel). Frontmatter do `SKILL.md` recebeu os campos
  de depreciação e um banner; README marca a entrada como deprecated.

## [5.5.0] - 2026-05-30

Encerra um bug recorrente (3 ocorrências seguidas, em features distintas) em
que o orquestrador `feature-00c`/`agente-00c` **retorna sem fechar a onda nem
emitir `Schedule intent`** — deixando a onda aberta, o ponteiro
(`current_stage`/`next_instruction`) parado e a `knowledge.db` sem o
conhecimento da onda. Diagnóstico: são DUAS camadas. (1) O orquestrador (LLM)
trata o retorno da Skill da fase como fim de turno e para antes dos passos
6-13 — comportamento que o "Contrato de conclusão de turno" já tenta evitar
por reforço de prompt e que, empiricamente, **reforço de prompt não resolve**.
(2) A recuperação determinística estava documentada mas **não encodada em
nenhum dos 4 commands pai** — vinha sendo feita à mão a cada ocorrência. A
correção move o fechamento para uma rede de segurança **idempotente e
obrigatória a cada retorno** no PAI.

### Added

- **`state-ondas.sh reconcile-wave`** — rede de segurança determinística e
  idempotente para o caso "onda aberta". Guarda de idempotência via
  `wave-status`: se a onda já está fechada/ausente → NO-OP (não double-conta
  `accumulated_metrics`); se aberta → fecha deterministicamente (back-fill de
  `.tasks[]` em execute-task → `record-skill` → `end` com motivo derivado →
  avança `current_stage`/`next_instruction`, ou promove
  `.execution.status=concluida` na fase terminal). Flag `--terminal-phase`
  para terminalidade dependente de flavor (feature-00c=review-task,
  agente-00c=review-features). 13 cenários novos em `tests/test_state-ondas.sh`.
- **`state-ondas.sh wave-status`** — primitiva `open|closed|none` da última
  onda (`.waves[-1].termination_reason`), base da guarda de idempotência.

### Changed

- **4 commands pai chamam `reconcile-wave` INCONDICIONALMENTE** a cada retorno
  do orquestrador, antes do ingest na `knowledge.db` (e, no
  `/agente-00c-resume`, ainda com o lock ativo). Quando o orquestrador parou
  cedo sem emitir `Schedule intent:`, o pai passa a **derivar o agendamento do
  `.execution.status` real** (terminal → não agenda; `em_andamento` → agenda a
  próxima onda) em vez de depender da linha que o orquestrador não emitiu.

### Fixed

- **Ordem ingest-vs-fechamento**: o eco de ingest no pai rodava mesmo com a
  onda aberta (ingerindo onda incompleta); agora o `reconcile-wave` fecha
  antes.
- **Over-advance do ponteiro na fase terminal do `feature-00c`**:
  `pipeline.sh next-stage` usa a lista COMPLETA (agente-00c, termina em
  review-features), o que avançaria `review-task → review-features`
  erroneamente numa feature; `--terminal-phase review-task` corrige.

## [5.4.0] - 2026-05-30

Restaura no `feature-00c` a paridade de duas capacidades que só o
`agente-00c` (orquestrador de projeto) exercia: o registro de **Sugestões
para skills globais** (FR-020) e a **retrospectiva proativa por marco** (a
cada 25 ondas). Diagnóstico: as sugestões sumiram dos relatórios das features
recentes não por maturidade, mas porque o orquestrador `feature-00c` nunca
teve o gatilho ativo — só mencionava o mecanismo na tabela de capacidades e
ainda apontava para um subcomando fantasma (`suggestions.sh append`, que não
existe; o real é `register`). Mesmo padrão de bug-fantasma da 5.3.0. Empírico:
toda execução `feature-00c` (inclusive runs de 31 e 38 ondas) fechava com 0
sugestões, enquanto runs `agente-00c` produziam 2–9.

### Added

- **`feature-00c`: gatilho ativo de Sugestão para skill global** (passo
  `10.qua` do loop + seção "Sugestões para skills globais (FR-020)"): porta o
  checkpoint que o `agente-00c` já tinha, registrando via `suggestions.sh
  register` com `--suggestions-file` em
  `<projeto>/.claude/agente-00c-suggestions.md`. A §5 do relatório passa a
  popular-se em features (validado end-to-end: register → state → §5).
- **`feature-00c`: retrospectiva proativa por marco** (passo `10.ter` + seção
  dedicada): a cada 25 ondas emite bloqueio LEVE propondo revisão dos padrões
  acumulados e atualiza `.next_retrospective_milestone` — paridade com o
  `agente-00c`.
- **`report.sh emit --flavor feature-00c|agente-00c`** (FR-018): novo subcomando
  que resolve o caminho do relatório pelo flavor, aplica `secrets-filter`
  INTERNAMENTE e SEMPRE, e grava o arquivo. Constrói a capacidade que os docs
  do `feature-00c` (orquestrador, resume, abort) já invocavam como fantasma —
  mesma estratégia da 5.3.0 (construir o que a doc descrevia). secrets-filter
  ausente/inacessível = erro (nunca grava relatório não-filtrado). Cobertura:
  8 cenários novos em `tests/test_report.sh`.
- **`tests/test_doc-subcommands.sh`** (lint de invariante do repo): varre os
  docs de orquestrador/command e falha se uma referência `<helper>.sh
  <subcomando>` apontar para um subcomando inexistente no dispatch do script.
  Pega a classe "subcomando-fantasma" (`append`, `emit`, `check-cmd`,
  `skill-invoked`, `increment`, flags de `init`) em CI, não em runtime.

### Fixed

- **Subcomando fantasma `suggestions.sh append`** na doc do
  `agente-00c-feature-orchestrator` (tabela de capacidades + seção de issue):
  corrigido para `suggestions.sh register` (o único subcomando de escrita que
  existe no runtime). Era o motivo de o mecanismo nunca disparar mesmo quando
  o orquestrador tentava usá-lo.
- **Mais subcomandos-fantasma no `agente-00c-feature-orchestrator`** (achados
  pelo novo lint): `bash-guard.sh check-cmd` → `check`; `spawn-tracker.sh
  increment` → `enter`; `state-ondas.sh skill-invoked` → `record-skill` (4
  ocorrências, incl. uma invocação real no passo de gate). Todos já tinham a
  forma correta em OUTROS pontos do mesmo doc ou no `agente-00c` — eram
  inconsistências que só falhariam em runtime.
- **Referências a `report.sh emit` no `feature-00c`** (orquestrador, resume,
  abort) deixam de ser fantasma agora que o subcomando existe; os 2 sites do
  orquestrador ganham o `--state-dir` que faltava.

### Security

- **Guard anti-confabulação em escalada de segurança** (regra de *aterramento de
  evidência* nos 2 orquestradores + 2 comandos de resume): a evidência citada
  para um evento de segurança (prompt-injection/canary/tampering/output hostil)
  DEVE ser substring **literal** de um tool result observado; sem aterramento →
  `--score 0 --escolha ameaca-nao-verificada` (pause), nunca escalar ameaça
  fabricada. Originou da auditoria de uma execução real (`security-hardening-
  owasp`) onde um resume (PAI) **confabulou** uma string de prompt-injection num
  output SSH limpo, gravou Decisão score-3 com evidência fabricada e escalou ao
  operador (`dec-122`, depois retratada): a trava de score-3 confere que a
  evidência *existe*, não que é *real*. Move o flagra do momento-da-ação para o
  momento-do-registro. Trava de regressão textual em
  `tests/test_orchestrator-evidence-grounding.sh`.

## [5.3.0] - 2026-05-30

Normalização das chaves do `state.json` (runtime agente-00c/feature-00c) e das
colunas da `knowledge.db` de português para inglês. Originou de um bugfix: o
`/feature-00c` documentava um init via one-liner (`state-rw.sh init --short-name
… --briefing-* …` + `drift.sh extract`) que NÃO existia nos scripts — as flags
eram fantasma. A correção exigiu construir as capacidades faltantes, o que abriu
a oportunidade de uniformizar o schema inteiro. **Não-breaking**: pt-BR é aceito
na entrada via aliases; EN é canônico na saída. Remoção do suporte pt-BR = próxima
MAJOR. Mapa congelado em `docs/specs/schema-en-migration/migration-map.md`.

### Added

- **`state-rw.sh` — canonicalizador de chaves** (`_sr_canonicalize_file`):
  rename plano pt-BR → EN em toda leitura/escrita do `state.json`. O arquivo
  converge para EN a cada escrita; states pt-BR legados são lidos
  transparentemente. Subcomando novo `state-rw.sh migrate` canonicaliza um
  state in-place (idempotente; backup pt-BR em `state-history/`).
- **`state-rw.sh init` — modo-feature determinístico**: `--short-name` +
  `--briefing-path/sha256` + `--constitution-path/sha256/version` +
  `--key-aspects` emitem o schema de feature completo (`short_name`,
  `prerequisites`, `current_stage="specify"`) numa única chamada atômica.
  Encerra o recipe multi-passo (init base + N×set) que produzia states
  inconsistentes — **corrige o bug que originou esta release**.
- **`drift.sh extract --text`**: extrator real de keywords (determinístico:
  lowercase + tokenização + stopwords pt/en + dedupe + top-N). Substitui a
  referência fantasma `drift.sh extract --texto` dos docs do `/feature-00c`.

### Changed

- **Chaves do `state.json` → EN** em todo o runtime (~30 scripts +
  orquestradores/commands): `execucao→execution`, `etapa_corrente→current_stage`,
  `ondas→waves`, `decisoes→decisions`, `bloqueios_humanos→human_blocks`,
  `orcamentos→budgets`, `metricas_acumuladas→accumulated_metrics`,
  `sugestoes→suggestions`, + todas as folhas (`contexto→context`,
  `escolha→choice`, `justificativa→rationale`,
  `score_justificativa→justification_score`, etc.).
- **`drift.sh aspectos` → `key-aspects`** (alias `aspectos` mantido com aviso de
  deprecação).
- **`cli/lib/recall.sh` — schema v7**: colunas e tabelas da `knowledge.db`
  normalizadas para EN (tabela `bloqueios→blocks`; `execucao_id→execution_id` em
  todas; etc. — ver `migration-map.md §3.11`). Índice é DERIVADO: o bump
  `RECALL_SCHEMA_VERSION` 6→7 dropa+recria as tabelas renomeadas no 1º acesso de
  um DB pré-v7; `--reindex`/próximo ingest repopula a partir do `state.json` (sem
  perda). `cstk recall --type` aceita `block` (canônico) e `bloqueio` (alias
  deprecado). Ingestão lê chaves EN do `state.json` com fallback pt-BR.

### Notas

- **SemVer MINOR**: nada quebra para usuários do cstk (aliases pt-BR + EN; DB
  reconstrói sozinho). Remoção dos aliases = próxima MAJOR.
- **Fora de escopo** (follow-ups, mesma estratégia de alias): nomes de flag CLI
  (A); valores de enum como `em_andamento` (B); keys de output de relatório
  `model-routing-report`/`report` (D).
- **Consumidores da knowledge.db** (ex.: cstk-panel) precisam adequar-se aos
  nomes de coluna EN — painel é repo à parte.

## [5.2.0] - 2026-05-28

Correção de perda de informação na ingestão de decisões do `knowledge.db`.
Descoberta: ao gravar uma decisão, só a opção escolhida (`escolha`) era
indexada — todas as outras opções avaliadas (`opcoes_consideradas` no
`state.json`) eram descartadas, perdendo o contexto de *quais alternativas
foram consideradas e rejeitadas*. Schema v6 (aditivo).

### Added

- **`cli/lib/recall.sh` — schema v6**: nova coluna `decisions.opcoes (TEXT)`,
  alimentada por `.decisoes[].opcoes_consideradas` do `state.json` (array JSON
  serializado via `tojson` — todas as opções avaliadas, não só a escolhida).
  Entra também no corpo pesquisável da FTS (`type='decision'`), então buscar
  por uma opção *não escolhida* recupera a decisão. `RECALL_SCHEMA_VERSION`
  5 → 6. Migração idempotente `ALTER TABLE decisions ADD COLUMN opcoes` para
  DBs v<6 (checada via `PRAGMA table_info`, espelhando `tasks.titulo`);
  `--reindex` retro-alimenta o histórico já indexado.

## [5.1.0] - 2026-05-28

Feature `recall-suggestions` + correção de robustez na ingestão do `knowledge.db`.
Descoberta ao auditar o índice real: a tabela `retros` estava vazia em todas as
14 execuções porque nenhum produtor escreve `.retros[]` — mas o conteúdo
retrospectivo de verdade (diagnóstico + proposta de meta-padrão) já existia em
`.sugestoes[]` e nunca era indexado. E execuções com data não-canônica sumiam
silenciosamente da tabela `executions`. Schema v5 (aditivo).

### Added

- **`cli/lib/recall.sh` — schema v5**: nova tabela `suggestions (project,
  feature, wave, execucao_id, source_ts, source_id, skill_afetada, severidade,
  diagnostico, proposta, referencias, issue_aberta, ingested_at)`, alimentada
  por `.sugestoes[]` do `state.json`. `diagnostico`+`proposta` formam o corpo
  pesquisável na FTS unificada (`type='suggestion'`) e passam pelo
  `secrets-filter` (FR-006); `referencias` é `join(",")` também filtrado.
  `RECALL_SCHEMA_VERSION` 4 → 5; `RECALL_TYPE_ENUM` estendido com `suggestion`.
  `cstk recall <termo> --type suggestion` e `--reindex` retro-alimentam todo o
  histórico de execuções já indexadas.

### Fixed

- **Linha de execução sumindo silenciosamente** em `recall_ingest_state_json`:
  o cálculo de duração via `fromdateiso8601` **lançava** em `terminada_em`
  date-only (ex. `"2026-05-25"`, gravada por orquestrador antigo), e como o
  parse vivia dentro do mesmo programa `jq` que monta a linha inteira, o throw
  derrubava a execução toda (`executions=0`) sem aviso — enquanto `waves`,
  `decisions` e `bloqueios` da mesma execução eram ingeridos normalmente. Agora
  o parse é isolado em `try … catch ""`: a execução é preservada e só
  `duracao_segundos` vira NULL. Recupera execuções concluídas que estavam
  invisíveis no índice (ex. `flow-assistant-streaming`).

### Notes

- Aditivo: `CREATE TABLE IF NOT EXISTS` cria `suggestions` em DBs v<5 sem perda;
  rode `cstk recall --reindex` para popular as sugestões e recuperar execuções
  que tinham sido derrubadas pela data não-canônica. Zero mudança de surface CLI
  (apenas um valor novo no enum `--type`). Cobertura: 4 cenários novos em
  `tests/cstk/test_recall.sh` (S1–S4); suíte recall 97/97.

## [5.0.0] - 2026-05-27

**BREAKING.** O projeto foi renomeado para `cstk` (repositório
`JotJunior/claude-ai-tips` → `JotJunior/cstk`), alinhando repositório, produto e
binário sob o mesmo nome. Removidas as skills marcadas como *deprecated* desde a
v3.12.0 (remoção originalmente prevista para a v4.0.0). Documentação recalibrada
para descrever o que o toolkit realmente faz.

### Removed

- **`create-use-case`** — use `specify` (formato SDD). Removidos a skill, o
  script `next-uc-id.sh` + teste, as fixtures `tests/fixtures/ucs/`, a entrada
  em `profiles.txt.in` e as referências no catálogo de tips e em `specify`.
- **8 skills `dotnet-*`** — stack .NET descontinuada, sem substituto no toolkit
  global. Removida a árvore `language-related/dotnet/`; o profile
  `language-dotnet` deixa de existir (era auto-derivado da pasta). Quem usa .NET
  deve copiar as skills de uma release ≤ 4.10.0 para `<projeto>/.claude/skills/`.

### Changed

- **Rename `claude-ai-tips` → `cstk`** em URLs, badges, GitHub Pages e scripts de
  install/release. URLs antigas seguem vivas via redirect do GitHub.
- **Honestidade na documentação**: status do `agente-00c` atualizado (funcional,
  porém sem suíte de testes automatizada dos agentes — não mais "esqueleto FASE
  1"); autonomia recalibrada (pausa em bloqueios reais, não é "dispare-e-
  esqueça"); recall descrito como *mitigação* defense-in-depth contra
  prompt-injection (não "defesa"); `owasp-security` reposicionada como revisão
  guiada por checklist (não auditoria/pentest); removido o número não
  verificável "71 bugs / 134 sessões" do `bugfix`.

### Notes

- Profile `all` e contagem caem de **38 → 29 skills**. Quem instalou via `cstk`:
  rode `cstk update`; `cstk doctor` detecta o drift das skills removidas.

## [4.10.0] - 2026-05-27

Feature `recall-memory-mirror`: o `cstk recall` agora indexa e busca os
arquivos `.md` de auto-memoria do Claude Code (`~/.claude/projects/<encoded>/memory/`),
integrando-os na FTS unificada do `knowledge.db`. Schema v4.

### Added

- **`cli/lib/recall.sh` — schema v4**: nova tabela `memories (project, slug,
  type, description, body_scrubbed, path, indexed_at)` com chave primaria
  `(project, slug)`. `RECALL_SCHEMA_VERSION` bumped de `3` para `4`.
  `RECALL_TYPE_ENUM` extendido com `memory`.
- **`cstk recall --ingest` (aditivo)**: apos ingerir telemetria do `state.json`,
  indexa os `.md` em `~/.claude/projects/<encoded>/memory/` do projeto alvo.
  Cada `.md` vira uma entrada em `memories` e uma linha em `knowledge_fts`
  (`type='memory'`, `feature='memory'`, `wave='-'`). Body e description passam
  por `secrets-filter.sh scrub`. Linha de status extendida com `, N memories`.
- **`cstk recall --reindex` (aditivo)**: reconstroi `memories` varrendo
  `~/.claude/projects/*/memory/` no disco via reverse-derivation. Invariante
  C-004: NUNCA le do `state.json` para reconstruir memorias.
- **`cstk recall --type memory`**: filtra busca FTS retornando so memorias; ex:
  `cstk recall "setup" --type memory`.
- **`cstk recall --list-memories [--project P]`**: lista slug + description de
  todas as memorias indexadas (sem body), util para auditoria. Formato:
  `<project> / <type> / <slug> — <description>`.
- **Degradacao graciosa**: todos os novos caminhos (ingest/reindex/list-memories
  de memories) degradam graciosamente quando `sqlite3`, `jq` ou `secrets-filter`
  estao ausentes — exit 0 com aviso; nunca abortam o fluxo de ingestao.

### Notes

- A tabela `memories` e puramente derivada (indice); o `state.json` transacional
  nao e tocado. Base inteira reconstruivel via `cstk recall --reindex`.
- Projetos com underscore no basename podem apresentar `project` inconsistente
  entre ingest e reindex (limitacao CQ1 documentada em `data-model.md`).
- `--ingest` inclui memories so se o `state.json` contem `projeto_alvo_path`;
  `--reindex` inclui todos os projetos com diretorio `memory/` no HOME.
- Entrega: `recall.sh` e runtime — chega a copia instalada via
  `cstk self-update --from <tarball>` (nao via `cstk install/update`).

## [4.9.1] - 2026-05-27

Corrige um falso positivo no painel (`cstk-panel`): execuções **finalizadas com
sucesso** apareciam nas métricas ainda "em andamento" na última fase real (ex.
`review-task`), porque `etapa_corrente` nunca era promovida quando
`execucao.status` virava `concluida`. A normalização é feita na **camada
derivada** (ingestão da `knowledge.db`), mantendo o `state.json` fonte intacto.

### Fixed

- **`cstk recall --ingest` (tabela `executions`)**: quando `.execucao.status` é
  terminal de sucesso (`concluida` — canônico do `state-validate` — ou
  `concluido`, variante histórica), a coluna derivada `etapa_corrente` passa a
  ser `"concluido"`. `abortada`/`em_andamento` preservam a fase real (aborto não
  é conclusão). Só o valor **derivado** muda; o `state.json` transacional fica
  inalterado.

### Notes

- Registros já ingeridos mantêm a `etapa_corrente` antiga até um
  `cstk recall --reindex` (re-lê os `state.json` pela mesma normalização). A
  correção é prospectiva para novas ingestões.
- Entrega: o `recall.sh` é runtime — chega à cópia instalada via
  `cstk self-update`, nunca por `cstk install`/`update`.

## [4.9.0] - 2026-05-27

Rodada de robustez de processo inspirada no benchmark
[obra/superpowers](https://github.com/obra/superpowers): descriptions
orientadas a gatilho, gates à prova de racionalização e checklists de
requisitos com dono e follow-up — para deixarem de ser write-only.

### Added

- **Checklist com dono por item (`{auto}`/`{humano}`)**: a skill `checklist`
  marca cada item com seu resolvedor — `{auto}` (o agente resolve lendo a spec
  e citando evidência) ou `{humano}` (julgamento de valor/risco que cabe ao
  dono do produto). Nova auto-resolução (§3.7) marca os `{auto}` com `[x]` +
  citação, ou `[Gap]` quando a spec não satisfaz.
- **Loop gap → ação**: itens abertos ganham destino explícito (§4.4) —
  `[Ambiguity]`/`[Conflict]` para `/clarify`, `[Gap]` para `/create-tasks`,
  `{humano}` para o dono. A skill `create-tasks` passa a consumir
  `checklists/*.md` da spec e converter `[Gap]`/`[Conflict]` abertos em tarefas
  de requisito — fechando o ciclo sem reordenar o pipeline.

### Changed

- **`description` das skills = quando usar, não o que a skill faz**: removido o
  resumo de workflow dos descriptions de `execute-task` (enumerava os 9
  passos), `decision-tree` (mecanismo interno) e `apply-insights` (caminho de
  implementação). Evita que o Claude siga o resumo sem abrir o corpo da skill.
- **Gates à prova de racionalização**: `execute-task` ganha gate de evidência
  (§8.2 — cada `[x]` exige output literal; o sumário não é prova) e fecha a
  brecha do "(se aplicável)" em testes (§5). Os orquestradores `agente-00c` e
  `feature-00c` ganham 2ª auto-checagem: fechar a onda não promove
  `.execucao.status` — ler o `state.json` real, nunca o sumário do subagente.

## [4.8.0] - 2026-05-27

`cstk serve` volta ao modo de produção de porta única. A partir do
[cstk-panel](https://github.com/JotJunior/cstk-panel) **v0.2.0**, o servidor
Fastify registra `@fastify/static` e serve a API e o SPA buildado no mesmo
processo e porta — não é mais necessário o modo dev (Vite + proxy). O comando
passa a rodar `npm run build && npm run start` e a flag `--port` volta a
controlar a porta de fato.

### Changed

- **`cstk serve` agora usa `npm run build && npm run start`** (em vez de
  `npm run dev`): um único processo Fastify serve API + SPA na mesma porta. O
  `npm run build` continua obrigatório (o tarball é a árvore-fonte; o `start`
  serve `apps/web/dist`).
- **`PORT` volta a ser exportado**: o servidor lê `process.env.PORT` e binda a
  porta resolvida. **`--port` voltou a funcionar** (1024–65535; também lê
  `$PORT`) — removido o aviso de "porta ignorada em modo dev".

### Requires

- **cstk-panel >= 0.2.0** (com serving estático via `@fastify/static`). Painéis
  em cache de versões anteriores devem ser atualizados com
  `cstk serve --update` (ou `--reinstall`); do contrário o `npm run start` antigo
  sobe apenas a API e devolve JSON 404 em `/`.

## [4.7.2] - 2026-05-27

Corrige a proveniência do `knowledge.db` para execuções do **agente-00c**
(orquestrador de projeto): seus registros eram ingeridos com `feature='unknown'`
(o agente-00c não grava `short_name` como o feature-00c). Agora usam o **nome do
diretório do projeto** (basename de `projeto_alvo_path`), tornando os registros
identificáveis no índice e no painel. O `project` já era correto — a correção é
na coluna `feature`.

### Fixed

- **`cstk recall --ingest` (layout `agente-00c-state/`)**: deriva `feature` do
  nome do dir do projeto em vez de `'unknown'`. Sem `projeto_alvo_path`, degrada
  para `'unknown'` (igual ao `project`). O layout `feature-00c-state/<short>/`
  segue inalterado.
- **`agente-00c-orchestrator` (anti-eco FR-011)**: `--exclude-feature` do
  read-back passa de `"unknown"` para `basename(projeto_alvo_path)`, mantendo a
  paridade com o valor ingerido (do contrário o orquestrador ecoaria as próprias
  escritas de volta no read-back de specify/plan).

### Notes

- Registros já gravados como `feature='unknown'` permanecem assim até um
  `cstk recall --reindex` (e apenas para os `state.json` ainda presentes em
  disco). A correção é prospectiva.
- Entrega: o `recall.sh` (runtime) chega via `cstk self-update`; o
  `agente-00c-orchestrator` (catálogo) via `cstk update` — rode ambos para
  manter ingestão e anti-eco consistentes.

## [4.7.1] - 2026-05-27

Corrige `cstk serve`: o frontend (Vite) abortava com `Failed to resolve entry
for package "@cstk-panel/shared-types"`. O painel e uma arvore-fonte e o web
importa o workspace lib `@cstk-panel/shared-types`, cujo `package.json` aponta
`main` para `dist/index.js` — que nao existe ate o `npm run build`. O `cstk serve`
rodava `npm run dev` sem buildar, entao o Vite nao resolvia o pacote.

### Fixed

- **`cstk serve` agora roda `npm run build` antes de `npm run dev`**: compila os
  workspaces (gera `packages/shared-types/dist`, etc.) para que o Vite resolva
  `@cstk-panel/shared-types`. O build e idempotente e roda a cada start, cobrindo
  tambem instalacoes feitas sem build. Se o build falhar, o comando sai com erro
  (sugerindo `--reinstall`) e nao tenta iniciar o painel.

> Contexto: a validacao anterior do modo dev (4.6.1) passou por acaso porque o
> painel havia sido buildado manualmente durante a investigacao; numa instalacao
> limpa (`npm install` apenas) o `dist/` do shared-types nao existia.

## [4.7.0] - 2026-05-27

Adiciona a flag `cstk serve --update`: atualiza o painel `cstk-panel` para a
release mais recente sob demanda, reinstalando **apenas se** houver versao nova
(senao reusa o cache). O start normal continua offline-safe e instantaneo — a
checagem de rede so ocorre com `--update`.

### Added

- **`cstk serve --update`**: consulta a release mais recente via API do GitHub e
  compara com `.panel-version`. Se houver versao nova, reinstala (download +
  `npm install` + `.panel-version` atualizada); se ja estiver na latest, apenas
  informa e reusa. A checagem e best-effort: falha de rede/API **nao aborta** o
  comando — a versao instalada e mantida e o painel inicia normalmente.
- Helper interno `_serve_latest_tag` (POSIX, sem jq): extrai `tag_name` da release
  mais recente, rejeitando prerelease/draft; falha silenciosa (return 1) em
  qualquer erro de rede/parse.

### Notes

- `--reinstall` continua reinstalando incondicionalmente (ignora `--update`).
- Em modo dev, `--update` nao altera a porta da UI (servida pelo Vite na 5173).

## [4.6.2] - 2026-05-27

Unifica a fronteira **command↔orquestrador** para aquisição de lock e
inicialização de estado no agente-00c/feature-00c. Antes, a divisão de
responsabilidades era inconsistente entre as duas famílias e contraditória
internamente: `/agente-00c` (command) não adquiria o lock (o orquestrador
adquiria no loop), enquanto `/feature-00c` (command) **e** seu orquestrador
adquiriam — um double-acquire de um lock não-reentrante (`mkdir`) somado a um
double-init de `state.json`. Resultado: ao iniciar uma feature/projeto, o
agente gastava ciclos lendo 3+ arquivos para (mal-)resolver quem detém o lock,
sem um contrato canônico contra o qual decidir.

### Fixed

- **Modelo único de lock/init**: o slash command PAI (`/agente-00c` |
  `/feature-00c` no início; `*-resume` entre ondas) **adquire** o lock antes
  do spawn e o **libera SEMPRE** após o orquestrador retornar, e cria o
  `state.json`. O orquestrador (subagente) faz **zero** chamadas a
  `state-lock.sh acquire/release` e não re-inicializa estado — sempre continua
  de `.proxima_instrucao`. Idêntico em primeira-invocação e resume.
- **`/agente-00c` (command)** passou a adquirir o lock (passo 3) e a liberá-lo
  SEMPRE (novo passo 5.ter) — antes não fazia nenhum dos dois.
- **Orquestradores** (`agente-00c-orchestrator`, `agente-00c-feature-orchestrator`):
  removidas as chamadas de `acquire`/`release`; o loop apenas valida estado +
  `sha256-verify` dentro do lock já detido pelo pai.
- **Double-init neutralizado** no `feature-00c-orchestrator`: re-inicializar o
  `state.json` clobraria a Decisão de wave-select gravada pelo command pai.

### Added

- Bloco **"Fronteira command↔orquestrador (lock + init) — CONTRATO CANÔNICO"**
  presente nos 6 arquivos do pipeline (2 commands de início, 2 de resume, 2
  orquestradores), para que nenhum agente precise re-investigar a fronteira.

## [4.6.1] - 2026-05-27

Corrige `cstk serve`: o painel agora exibe a interface web. Antes, o subcomando
rodava `npm run start` — que sobe **apenas a API** (Fastify) — e ainda forcava
`PORT=5173` sobre ela, de modo que `http://127.0.0.1:5173` devolvia o envelope
JSON `{"error":"Not found"}` em vez da UI. O painel `cstk-panel` nao possui
serving estatico em producao (o server nao registra `@fastify/static`), e o SPA
depende do proxy `/api` que so existe no modo dev do Vite.

### Fixed

- **`cstk serve` agora lanca o painel via `npm run dev`** (concurrently): a API
  Fastify sobe em `:3001` e o frontend Vite em `:5173`, com o Vite servindo o SPA
  e proxiando `/api -> :3001`. Abrir `http://127.0.0.1:5173` exibe a interface.
- **Removido o `export PORT`**: forcar a porta movia a API para fora de `:3001` e
  quebrava o proxy do Vite. A porta voltada ao usuario passa a ser a do Vite.
- **`--port`**: continua validado (inteiro 1024-65535) por compatibilidade, mas em
  modo dev a UI e servida pelo Vite na `:5173`; um aviso e emitido se `!= 5173`.

> Nota: o modo dev roda um dev server (HMR/watch da fonte). Um serve de producao
> de porta unica exigiria adicionar `@fastify/static` ao server do `cstk-panel`
> (outro repositorio).

## [4.6.0] - 2026-05-27

Adiciona o subcomando `cstk show-tip` — mecanismo de dicas contextuais para skills
do toolkit. Em cada onda do orquestrador, uma dica e exibida automaticamente para
a fase corrente (ex: `--phase execute-task`), mantendo o operador informado sobre
boas praticas sem bloquear o fluxo. O catalogo `tips/catalog.md` cobre 38 skills
(81 entradas: uso, gotcha, avancado) e e extensivel em < 5 minutos por skill.
Inclui correcao de bug no parser awk que impedia a emissao de entradas alternadas.

### Added

- **`cstk show-tip [SKILL] [--phase FASE] [--audit] [--catalog PATH]`**: novo
  subcomando de exibicao de dicas. Modo exibicao: fail-silent absoluto (FR-006),
  sempre exit 0. Modo `--audit`: valida cobertura do catalogo por skill (categorias
  uso + gotcha obrigatorias, >= 2 entradas), exit 0 ok / exit 1 gaps.
- **`tips/catalog.md`**: catalogo com 81 entradas cobrindo 38 skills (23 globais +
  7 Go + 8 .NET). Cada entrada tem frontmatter YAML (`skill`, `category`, `text`)
  + corpo com exemplos concretos em fence de codigo. Formato parseavel por awk POSIX.
- **`cli/lib/show-tip.sh`**: implementacao POSIX sh pura, sem deps externas. Parser
  com maquina de estados awk (OWASP A05: valores de usuario via `-v`, nunca
  interpolados). RNG via `/dev/urandom` + fallback `date +%s`. Fail-silent em todos
  os caminhos de erro. Sourced por `cli/cstk` via dispatch.
- **`tests/cstk/test_show-tip.sh`**: 17 cenarios cobrindo exibicao (5.2), audit
  (5.3), seguranca A05 (5.4) e lint/performance (5.5-5.6). Integrado ao runner
  `tests/run.sh` via convencao `cli/lib/<n>.sh -> tests/cstk/test_<n>.sh`.
- Integracao nos dois orquestradores: `agente-00c-orchestrator.md` e
  `agente-00c-feature-orchestrator.md` exibem dica fail-silent no inicio de cada
  onda via `TIP=$(cstk show-tip --phase "$FASE" 2>/dev/null) || TIP=""`.

### Fixed

- **Parser awk de `_st_parse_catalog`**: correcao de bug onde a transicao
  `body -> "---"` mudava para `state=out` em vez de `state=frontmatter`, fazendo
  com que o frontmatter de cada segunda entrada fosse ignorado. O parser agora
  transita `body -> frontmatter` diretamente, permitindo que todas as entradas
  sequenciais do catalogo sejam emitidas corretamente (antes: 27 de 81 entries;
  depois: 81 de 81). Backward-compatible: catalogo sem terminador final continua
  sem emissao espuria.
- **`tips/catalog.md`**: adicionado terminador `---` apos a ultima entrada
  (`dotnet-testing gotcha`) para que ela seja emitida pelo parser corrigido.
  Sem o terminador, a ultima entrada do catalogo era sempre perdida.
## [4.5.0] - 2026-05-26

Adiciona o subcomando `cstk serve` — interface web local do cstk panel.
Na primeira execução, baixa automaticamente a release mais recente do
[JotJunior/cstk-panel](https://github.com/JotJunior/cstk-panel) e instala em
`~/.local/share/cstk/panel`; execuções subsequentes reutilizam o cache (sem
download). Encerramento gracioso com grace period de 5s (SIGTERM → SIGKILL).
POSIX sh puro; SSRF allowlist para `github.com` e `objects.githubusercontent.com`.

### Added

- **`cli/lib/serve.sh`**: biblioteca POSIX sh que implementa o fluxo completo do
  `cstk serve` — parse de flags (`--port`, `--host`, `--reinstall`, `--help`),
  validação de porta (1024–65535), prereq check de `curl`/`npm`, SSRF allowlist
  (`github.com`, `codeload.github.com`, `objects.githubusercontent.com`,
  `api.github.com`), lazy-install via GitHub Releases API, integridade
  best-effort (`.sha256`), `npm install`, foreground start com
  `trap SIGTERM/SIGINT`, grace period 5s + SIGKILL.
- **`cli/cstk` (dispatch)**: novo `case serve)` que sourca `cli/lib/serve.sh` e
  chama `serve_main "$@"`.
- **`tests/cstk/test_serve.sh`** (29 cenários): cobre flags/porta/host, prereq
  check, SSRF allowlist, lazy-install, tarball corrompido, `npm install` falho,
  saída espontânea do filho, zero `eval`, SIGTERM + SIGKILL (grace period), entre
  outros. Todos os stubs de `curl`/`npm` são locais (sem rede real).
- **`tests/cstk/fixtures/serve/panel-fixture.tar.gz`**: fixture de tarball mínimo
  (`package.json` + `.panel-version`) para testes de download sem rede.

### Changed

- **`README.md`**: nova seção **Painel Web (`cstk serve`)** documentando uso,
  opções, variáveis de ambiente e notas de segurança.
- **`cli/README.md`**: seção de subcomandos atualizada para incluir `serve`.

### Tests

- **`tests/cstk/test_serve.sh`**: 29 cenários PASS, cobertura via
  `--check-coverage` sem órfãos.

## [4.4.0] - 2026-05-26

Fecha um buraco de perda de dados na trilha de tasks: uma feature com 21 tasks
gravava apenas 2 no `state.json`/`knowledge.db`. A causa raiz não estava na
ingestão (`recall.sh` espelha `.tasks[]` fielmente e **não** lê `tasks.md`),
mas em como `.tasks[]` era escrito — um snippet `jq` hand-rolled na **prosa**
dos orquestradores (`§5.d.ter`), append **não-idempotente** que só rodava se o
LLM lembrasse de executá-lo a cada task. Quando o orquestrador comprimia a fase
`execute-task` em poucas ondas e pulava o append, as tasks sumiam em silêncio.
A correção introduz um caminho de escrita **auditado e idempotente**
(`record-task`) e, sobretudo, uma **rede de segurança determinística**
(`reconcile-tasks`) que deriva `.tasks[]` do `tasks.md` — o artefato que de fato
contém todas as tasks via checkboxes — em vez de depender da disciplina do LLM.
Mudança aditiva e retro-compatível (catálogo + runtime helper).

### Added

- **`global/skills/agente-00c-runtime/scripts/state-ondas.sh`** ganha dois
  subcomandos: **`record-task`** (upsert idempotente de uma entrada em
  `.tasks[]` por `task_id`; caminho atômico auditado com backup em
  `state-history/` + `sha256`; `--if-absent` não sobrescreve entrada real) e
  **`reconcile-tasks --tasks-md <path>`** (backstop determinístico: parseia o
  `tasks.md`, identifica toda task **concluída** — heading `### N.M` com TODAS
  as subtarefas-checkbox `[x]` — e back-filla via `record-task --if-absent`
  qualquer uma ausente de `.tasks[]`; tasks pendentes/bloqueadas/parciais ficam
  de fora para não fabricar `pass`/`fail`; `--dry-run` lista os faltantes).
  Campos `origem`/`recorded_at` são aditivos — a ingestão seleciona só os 8
  campos do contrato e ignora o resto.
- **`global/skills/review-task/SKILL.md` §4.6**: gate de completude
  `.tasks[] ↔ tasks.md`. Roda `reconcile-tasks --dry-run` (detecta divergência),
  depois apply (sana, idempotente), e reporta o finding
  `task-outcome-nao-gravado` quando o caminho ao vivo falhou. Read-only no
  passo 1, idempotente no passo 2 — seguro a cada review.

### Changed

- **`global/agents/agente-00c-orchestrator.md` e
  `agente-00c-feature-orchestrator.md`** (`§5.d.ter`): o snippet `jq`
  hand-rolled (`get` → `. + [$e]` → `set`) que escrevia `.tasks[]` foi
  substituído por uma chamada a `state-ondas.sh record-task` — idempotente por
  `task_id` (sem duplicatas mesmo se chamado repetidamente) e auditado. Cada
  bloco passa a documentar a rede de segurança `reconcile-tasks` como o backstop
  que garante completude. Comportamento backward-compatible.

### Tests

- **`tests/test_state-ondas.sh`** (+18 cenários): `record-task` (append,
  upsert idempotente, `--if-absent` sem clobber, acúmulo, sem onda em
  andamento, validações de `outcome`/`testes_passados ≤ rodados`/array de
  arquivos/flags obrigatórias) e `reconcile-tasks` (dry-run lista concluídas
  ausentes, ignora pendentes/bloqueadas, extração de título sem a tag de
  criticidade, não clobbera entrada real, idempotência, `tasks.md` ausente,
  flags obrigatórias). Cobre o pitfall `awk FNR==NR` com primeiro arquivo
  vazio (`.tasks[]` sem entradas) — corrigido com comparação por `FILENAME`.

## [4.3.4] - 2026-05-26

Corrige drift de contrato nos briefs do `cstk-panel`: o `event_type` da tabela
`events` era documentado como **conjunto fechado de 4 valores**
(`lock_contention`, `validation_failed`, `wave_retry`, `schedule_wait`),
omitindo `recall_consulted` (emitido pelo read-back loop em specify/plan desde
a v3.18.0). A ingestão em `recall.sh` trata `event_type` como **texto livre,
sem allowlist**, então o painel — construído sobre o contrato fechado — não
reconhecia `recall_consulted` e o exibia rotulado como `schedule_wait`. Fix
restrito à documentação de contrato (`docs/cstk-panel/*.md`); a fonte de verdade
(`state.json`) e a `knowledge.db` sempre armazenaram o valor fielmente.

### Fixed

- **`docs/cstk-panel/backend-brief.md`,
  `docs/cstk-panel/frontend-brief.md`**: contrato de `event_type` deixa de
  declarar "conjunto fechado de 4" e passa a documentá-lo como **texto livre**
  com conjunto conhecido de 5 (`+recall_consulted`). O contrato do `EventIcon`
  agora **exige fallback** para tipos desconhecidos (ícone genérico + rótulo =
  valor cru recebido), nunca recategorizando para um tipo conhecido. Fix
  recurrence-proof: como a ingestão não aplica allowlist, um 6º tipo futuro
  re-disparava o mesmo bug. Ação de deploy fica no repo do `cstk-panel` (remover
  qualquer ramo `default → schedule_wait` no `EventIcon`).

## [4.3.3] - 2026-05-26

Mitiga, na origem, o defeito que motivou a rede de segurança da v4.3.2: o
orquestrador (subagente) tratava o retorno de uma `Skill(...)` da fase como
fim de turno e parava cedo, abandonando o fechamento da onda, a ingestão na
`knowledge.db` e a emissão do `Schedule intent`. A v4.3.2 garantiu que a
ingestão acontecesse mesmo assim (camada determinística no comando-pai); esta
versão ataca a causa raiz no prompt dos orquestradores (camada que reduz a
frequência). Mudança aditiva, restrita ao catálogo (`global/agents/*.md`) —
propaga via `cstk update`. Fix de prompt é probabilístico e NÃO substitui a
rede de segurança da v4.3.2; as duas camadas coexistem.

### Fixed

- **`global/agents/agente-00c-orchestrator.md`,
  `agente-00c-feature-orchestrator.md`**: adicionada a seção "Contrato de
  conclusão de turno" antes do Loop principal, mais anotação no passo 5 (onde
  a Skill é invocada) e bullet anti-padrão. O contrato reframa o retorno de
  QUALQUER `Skill(...)` como o MEIO da onda (nunca o fim), define a linha
  `Schedule intent: ...` como o único token válido de fim de turno e prescreve
  uma auto-checagem ("a última linha que emiti é `Schedule intent:`?") antes
  de devolver controle ao comando-pai. Reduz a recorrência da parada precoce
  que deixava a onda sem fechar e a `knowledge.db` sem ingestão.

### Added

- **`tests/test_orchestrator-turn-completion.sh`**: trava de regressão (7
  cenários) que assegura a presença dos marcadores do contrato ("Contrato de
  conclusão de turno", "MEIO da onda", auto-checagem, reforço no passo 5) nos
  dois orquestradores. Registrada como interna em `tests/run.sh`
  (existence-guarded, não mapeia 1:1 a um script).

## [4.3.2] - 2026-05-26

Correção de robustez na memória de conhecimento cross-feature (`knowledge.db`).
A ingestão pós-onda vivia num único lugar — o passo `10.bis` do loop do
orquestrador, dentro do subagente. Quando o orquestrador retornava sem
completar o loop (parando cedo, antes de fechar a onda e emitir o `Schedule
intent`), o comando-pai recuperava o bookkeeping da onda mas não re-ingeria, e
a `knowledge.db` ficava vazia mesmo com o `state.json` sendo atualizado
normalmente. Esta versão adiciona uma rede de segurança de ingestão nos quatro
comandos-pai. Mudança aditiva e retrocompatível, restrita ao catálogo
(`global/commands/*.md`) — propaga via `cstk update`. Para backfill de uma
execução já rodada: `cstk recall --ingest --state-dir <state-dir>`.

### Fixed

- **`global/commands/feature-00c.md` (§5.bis), `feature-00c-resume.md`
  (§4.bis), `agente-00c.md` (§5.bis), `agente-00c-resume.md` (§8.bis)**: cada
  comando-pai agora executa `cstk recall --ingest` como rede de segurança logo
  após tratar o `Schedule intent`, garantindo que o conhecimento da onda chegue
  à `knowledge.db` mesmo quando o orquestrador retorna sem alcançar o passo
  `10.bis`. A chamada é idempotente (upsert por chave natural — re-ingestão
  após o `10.bis` é inofensiva), read-only sobre o `state.json` e degrada para
  no-op em qualquer falha (cstk fora do PATH, `sqlite3`/`jq` ausentes); nunca
  bloqueia o fechamento ou o agendamento da onda. Defesa-em-profundidade sobre
  o `10.bis` existente — não altera a causa raiz (orquestrador parar cedo).

## [4.3.1] - 2026-05-26

Correção de contrato da skill `review-task`. Ela é um relatório de status
READ-ONLY, mas a implementação ainda carregava a capacidade de escrever
arquivos e, ocasionalmente, criava um arquivo de relatório — fricção recorrente
nos dados de uso do `/insights` (o usuário precisava interromper para corrigir).
Esta versão alinha a implementação ao contrato sempre pretendido. Sem impacto
para quem usa a skill como relatório: o comportamento removido nunca foi
intencional.

### Fixed

- **`global/skills/review-task/SKILL.md`**: removido `Edit` de `allowed-tools`,
  de modo que a skill não tem mais capacidade de escrever ou criar arquivos
  (a criação de arquivo de relatório era comportamento não-intencional). Marcar
  tarefa como concluída em `tasks.md` permanece responsabilidade do
  `/execute-task`.

### Changed

- **`review-task/SKILL.md`**: adicionado invariante explícito de **contrato de
  saída** logo após a introdução — a skill emite o status na conversa (stdout) e
  nunca cria nem escreve arquivo de relatório, persistindo apenas quando o
  usuário pedir explicitamente.

## [4.3.0] - 2026-05-26

A skill `apply-insights` passa a consumir os dados do `/insights` nativo como
fonte PRIMÁRIA, em vez de depender de um resumo curado à mão (que ficava
desatualizado e podia ser de outro projeto). Mudança aditiva e retro-compatível
(degrada para o `.md` curado e depois para best-practices genéricas).

### Added

- **`global/skills/apply-insights/scripts/digest-facets.sh`**: agrega os facets
  per-sessão do `/insights` nativo (`~/.claude/usage-data/facets/*.json`) num
  digest markdown data-driven — distribuição de `goal_categories` e `outcome`,
  **`friction_counts` ranqueado** (sinal-chave para recomendações),
  `claude_helpfulness`, satisfação e **amostras de `friction_detail`** por tipo
  de fricção. Flags `--facets-dir`, `--samples N` (default 3) e `--top N`
  (default 15, corta a cauda longa de alta cardinalidade como `goal_categories`).
  `find -exec cat + | jq -s` evita ARG_MAX. **Degradação graciosa** (sem `jq`,
  diretório ausente, sem `*.json` ou `jq` falhando → exit 0 com stdout vazio).

### Changed

- **`apply-insights/SKILL.md`**: Step 1 reescrito com cadeia de fontes
  **facets digest → `~/.claude/insights/usage-insights.md` curado → genérico**,
  sempre preferindo o digest (atual, do projeto corrente) e informando ao
  usuário qual fonte foi usada. `description` e gotchas atualizados.

### Tests

- **`tests/test_digest-facets.sh`** (14 cenários): agregação, ranking
  descendente de fricção, cap `--top` da cauda longa, amostras de
  `friction_detail`, caso sem fricção, degradação (dir ausente/vazio, `jq`
  ausente via PATH shadow) e validação de argumentos (`--samples`/`--top`
  inválidos, arg desconhecido, `--help`).

## [4.2.0] - 2026-05-25

Enriquecimento da camada B do índice de conhecimento (`knowledge.db`) para
melhor observabilidade no futuro `cstk-panel`. Mudanças **aditivas e
retro-compatíveis**: o índice é derivado e reconstruível via
`cstk recall --reindex`; states e índices antigos seguem funcionando.

### Added

- **Coluna `tasks.titulo` (schema v3)**: a tabela `tasks` passa a guardar o
  título descritivo de cada task (do heading em `tasks.md`). Os orquestradores
  (`agente-00c` e `feature-00c`) gravam `.tasks[].titulo` ao registrar o
  outcome da task; a ingestão grava a coluna passando o valor por
  `secrets-filter.sh` (FR-017 — é o único campo de texto livre da camada B).
  Migração idempotente via `ALTER TABLE tasks ADD COLUMN titulo TEXT` em
  `recall_apply_schema`: índices v2 ganham a coluna **sem** precisar de
  `--reindex`; DBs novos já nascem com ela. Retro-compat: `.tasks[].titulo`
  ausente → `""`.
- **Evento `recall_consulted` + métrica de consultas ao histórico**: os
  orquestradores gravam um evento `recall_consulted` em `.eventos[]` a **cada**
  consulta do read-back loop (`cstk recall --context`) no início de
  `specify`/`plan` — **inclusive quando nada é retornado** (`hits=0`), caso que
  a Decisão `read-back PRE-DECISAO` não cobria (só registrada com `K>0`,
  FR-017). A métrica "quantas vezes o histórico foi consultado pelo
  orquestrador" = `COUNT(*) FROM events WHERE event_type='recall_consulted'`; a
  `descricao` carrega `etapa=… hits=N` para separar consultas produtivas das
  vazias. Sem mudança de schema (a ingestão de `events` aceita o tipo por
  convenção, sem allowlist). Best-effort: nunca gateia/aborta/atrasa a onda.

### Changed

- **`RECALL_SCHEMA_VERSION` 2 → 3** (apenas pela coluna `titulo`; o evento
  `recall_consulted` não altera schema).

### Tests

- `tests/cstk/test_recall.sh`: cobertura de `titulo` (scrub do segredo +
  retro-compat `""`), cenário `m13` da migração ALTER v2→v3 (coluna adicionada,
  linhas pré-existentes preservadas, idempotente) e `b23` da métrica
  `recall_consulted` (total + split produtivas/vazias). Asserts de
  `schema_version` atualizados para `3`.

## [4.1.1] - 2026-05-25

Correções na camada de memória cross-feature (`cstk recall`). Afetam apenas
`cli/lib/recall.sh` — o índice (`~/.claude/cstk/knowledge.db`) é derivado e
reconstruível via `cstk recall --reindex`. Sem mudança de schema.

### Fixed

- **Feature gravada como `unknown` no índice quando `state.json` não tem
  `short_name`**: a ingestão derivava o nome da feature apenas de
  `.short_name`. States legados sem o campo (gravados antes de o `init`
  versioná-lo) caíam no fallback `"unknown"`. Agora a resolução: (1) tolera
  `.execucao.short_name` além de `.short_name`; (2) quando ausente, deriva o
  short-name do diretório-pai no layout `feature-00c-state/<short-name>/`
  (checagem por componente — robusta para caminhos relativos e absolutos).
  O layout `agente-00c-state/` continua `unknown` por design (o orquestrador
  de projeto não grava `short_name` — anti-eco FR-011).
- **`--reindex` podia ESVAZIAR o índice (perda de dados)**: o `find` de
  descoberta de states, ao varrer uma raiz ampla (ex.: `$HOME` default), sai
  com status ≠0 ao tocar diretórios sem permissão — **mesmo tendo impresso
  matches válidos**. O idioma `find ... || _rx_states=""` descartava esses
  matches; como o reindex apaga o DB antes de repopular, o índice terminava
  vazio. Trocado por `|| :`, que preserva o stdout já capturado pela
  command-substitution.

### Tests

- `tests/cstk/test_recall.sh`: `scenario_16` (resolução de feature com
  `short_name` ausente — fallback por diretório, `.execucao.short_name`,
  caminho relativo, e `agente-00c-state` → `unknown`) e `scenario_17`
  (reindex preserva matches quando `find` sai ≠0).

## [4.1.0] - 2026-05-24

Melhorias de tooling de desenvolvimento (não afetam o tarball de release nem
o usuário instalado — apenas `tests/`, `.github/` e `.shellcheckrc`). O tarball
de catálogo é idêntico em conteúdo ao da v4.0.0; esta release é um marco de
repo (sincroniza CHANGELOG/tag) e gate de CI.

### Added

- **`tests/run.sh --fast` / `--slow`**: split da suite por velocidade. `--fast`
  pula a allowlist de tests lentos (`_is_slow_test`, derivada de medição — 11
  tests > ~5s somando ~177s de ~260s) e roda em ~1/3 do tempo; `--slow` roda só
  os lentos. Mutuamente exclusivos; compõem com PATTERN e `--list`/`--stats`.
- **`tests/run.sh --stats`**: agrega contagem de scenarios por arquivo (desc) +
  total. Respeita PATTERN e o filtro de velocidade.
- **`tests/test_run-modes.sh`**: cobertura dos novos modos (registrado como
  teste interno em `_is_internal_test`).
- **CI shellcheck advisory** (`.github/workflows/shellcheck.yml`): lint estático
  dos `.sh` em PR + push main, **não-gateante** (`continue-on-error`). Config de
  ruído sistêmico em `.shellcheckrc` (disable SC1091/SC2016/SC2148).

## [4.0.0] - 2026-05-24

**BREAKING** — feature `model-routing-por-onda`. O model-routing dos
orquestradores autônomos (`agente-00c`/`feature-00c`) **deixa de ser
audit-only**: o modelo escolhido agora **É APLICADO** à execução. Isto
**revoga a cláusula FR-017** da feature original `agente-00c-model-routing`
(v3.15.0), cuja premissa de que "o harness não aceita `model` no spawn,
logo a escolha é apenas auditoria" ficou **obsoleta** — o harness atual
aceita `model` no spawn de subagente (precedência sobre o frontmatter).
O gatilho do routing deixa de ser o caminho raro do spawn de clarify e
passa a ser **toda onda** do pipeline.

Por que MAJOR: muda o **contrato de comportamento** do orquestrador
(antes: sugere e audita, nunca aplica; depois: aplica por onda). Para
ativar o comportamento novo é preciso **build + install** da fonte
(`global/...`) — passo manual do operador; o tarball publicado é que
carrega o efeito. Camada de telemetria/auditoria permanece
retro-compatível (execuções antigas sem Decisão por-onda continuam
legíveis pelo agregador).

### Changed (BREAKING)

- **Mecanismo PRIMÁRIO — mapa fase→modelo por onda** (FR-014): novo
  `model-routing.sh wave-select --state-dir <SD>` resolve a fase (via
  `--etapa` ou `.etapa_corrente`) e retorna o modelo a **aplicar** na
  onda, com base no mapa versionado e determinístico
  `global/skills/agente-00c-runtime/references/phase-model-map.txt`
  (POSIX-puro, sem `jq`). Recorte default "3 faixas balanceado":
  `plan`/`analyze`/`constitution`→**opus**;
  `specify`/`clarify`/`checklist`/`create-tasks`/`briefing`→**sonnet**;
  `execute-task`→**sonnet** (piso refinável); `validate-docs`/`review-task`→**haiku**;
  fase não listada → `manter-atual` (FR-020 — nunca erro, evolução tolerada).
- **Aplicação no spawn de clarify** (US2, FR-003): o passo 8 da sequência
  pré-spawn passa `model=<escolha>` à tool Agent quando acionável
  (`escolha` ∈ {haiku,sonnet,opus} e `score >= 2`); em fallback/
  `manter-atual`/`score<2` o `model` é omitido e o subagente herda o
  `model:` do frontmatter. O par Decisão⟷spawn permanece 1-para-1
  (Invariante I1): a aplicação **não** cria 2a Decisão.
- **Documentação revogando o audit-only** (FR-017): banner de
  **supersessão** na spec arquivada `docs/specs/_archived/agente-00c-model-routing/spec.md`
  (Status + FR-017 + Princípio V + Out-of-Scope anotados); seção
  model-routing do `CLAUDE.md` reescrita (aplicação por onda + tabela
  fase→modelo + ordem de precedência); blocos pré-spawn dos dois agent
  files (`agente-00c-orchestrator.md`, `agente-00c-feature-orchestrator.md`)
  corrigidos para refletir aplicação (eliminadas as contradições internas
  com a nota FASE 5); `review-task/SKILL.md` ajustado.

### Added

- **`model-selector` como camada de REFINO** (FR-001/FR-019, US4): roda
  **só em `execute-task` com `--task-text`**, sobre o piso do mapa
  (sonnet), podendo **elevar→opus** (tarefa profunda) ou **rebaixar→haiku**
  (tarefa trivial). Catálogo de sinais (`global/skills/model-selector/references/sinais.md`)
  expandido além do MVP com vocabulário de fase/complexidade, coberto por
  corpus de teste (`tests/fixtures/model-selector-corpus/corpus.tsv`).
- **Precedência de resolução do modelo da onda**:
  `override manual (FR-016) > escalada mid-onda→opus (FR-015) > refino model-selector > mapa fase→modelo`.
  Override do operador via Decisão manual pré-onda lida pelo resume;
  escalada mid-onda via `.escalada_modelo_pendente=true` gravado pela onda
  anterior (sinaliza subestimação).
- **Idempotência por onda** (FR-008): `wave-select` ecoa o modelo já
  aplicado e **não** registra 2a Decisão quando já existe
  `DecisaoDeRoteamentoPorOnda` para a onda corrente (seguro em resume).
- **Auditoria sugerido-vs-aplicado** (US3, FR-012/SC-006):
  `model-routing-report.sh aggregate` ganha 2a seção "Seleção por onda —
  sugerido vs aplicado" (distribuição do modelo aplicado, por origem
  mapa/refino/override/fallback, taxas de fallback e override, contagem de
  divergências sugerido≠aplicado com `rotuladas`/`sem rotulo`). `sem rotulo`
  DEVE ser 0 (`review-task` escala finding `model-routing-divergencia-sem-rotulo`).
- **Integração nos commands** (FASE 3): `agente-00c`/`feature-00c` +
  respectivos `*-resume` aplicam o `wave-select` no início de cada onda e
  leem override manual pré-onda.
- **Cobertura de teste**: `tests/test_model-routing.sh`,
  `tests/test_model-routing-report.sh`,
  `tests/test_command-spawn-model-routing.sh`,
  `tests/test_orchestrator-spawn-model-apply.sh`,
  `tests/test_state-decisions-reconcile.sh`,
  `tests/cstk/test_model_selector_corpus.sh`, fixtures de state com routing
  por onda (mixed + unlabeled-divergence).

## [3.19.1] - 2026-05-24

Correções de coerência pós-`3.19.0`, sem mudança de comportamento do produto
(documentação + tooling de testes). Não altera o conteúdo funcional do tarball.

### Fixed

- **CHANGELOG — footer-links da série 3.x**: o rodapé de links de versão só
  cobria `1.0.0`/`1.1.0`/`2.0.0`; toda a série 3.x (28 versões, incluindo a
  própria `3.19.0`) estava sem link. Bloco regenerado a partir dos headings
  (formato `releases/tag/vX.Y.Z`, ordem descendente) — agora **31 headings =
  31 links**, consistente com a convenção Keep a Changelog.
- **`tests/run.sh --check-coverage` — falsos órfãos**: o check saía com
  exit 1 por 3 órfãos-de-script (`_log.sh`, `_state-dir.sh`, `classify.sh`) +
  27 órfãos-de-test que, na verdade, **possuem cobertura** — apenas sob tests
  de nome descritivo que não casa a convenção 1:1 `test_<base>.sh` (tests
  granulares de `model-selector` e tests de aspecto como
  `runtime-log-redaction`, `secrets-filter-backup`, `skills-cache-protocol`,
  `update-extra-kinds`, `state-dir-parametrization`). Adicionada allowlist
  coerente nos dois lados (`_is_internal_test` para tests +
  `_is_covered_by_named_test` para scripts), **cada isenção exigindo que o
  cobridor exista em disco** (anti-ponto-cego: se o script/test sumir, volta a
  ser órfão real). Resultado: `./tests/run.sh` → `ORPHANS: 0` (sem falso WARN) e
  `--check-coverage` → exit 0. Suíte completa 1043/0/0, sem regressão.

## [3.19.0] - 2026-05-24

Expande a **ingestão da memória de conhecimento** (`cstk recall`) para derivar
métricas de dashboard a partir do `state.json` transacional, **sem nunca
tocá-lo** (somente leitura) e **sem quebrar a propriedade de índice derivado**
(tudo reconstruível via `cstk recall --reindex`). O índice
(`~/.claude/cstk/knowledge.db`) sobe de **schema v1 → v2** de forma **aditiva e
retro-compatível** (`CREATE TABLE IF NOT EXISTS`): nenhuma das 4 tabelas
textuais existentes (`decisions`/`bloqueios`/`retros`/`skills`) muda de
semântica, e bases v1 instaladas migram em silêncio na primeira ingestão. Esta
feature prepara o terreno para um futuro `cstk-panel` (dashboard read-only,
**fora de escopo**): este repositório passa a ser a fonte da verdade das
métricas que o painel consumirá. Camada estritamente aditiva, best-effort,
read-only — nenhum breaking change nos modos existentes
(`search`/`--ingest`/`--reindex`/`--context`).

### Added

- **Camada A — métricas derivadas** em `cli/lib/recall.sh`: 3 novas tabelas
  ingeridas a partir de `.execucao`, `.ondas[]`, `.metricas_acumuladas`,
  `.orcamentos` e `.historico_movimento_circular` do `state.json`:
  - `executions` — uma linha por execução (proveniência project/feature/id,
    status, motivo de término filtrado, duração derivada; `NULL` quando
    `em_andamento`).
  - `waves` — uma linha por onda (ciclo de vida, `tool_calls`,
    `wallclock_seconds`, motivo de término).
  - `alert_signals` — uma linha por sinal de alerta (circular, budget breach),
    idempotente e tolerante a negativos.
  Métricas adicionais (latência humana de bloqueios, clarify-rate, mix de
  roteamento de modelos) ficam **deriváveis** a partir das tabelas — o mix de
  modelos permanece delegado ao agregador `model-routing-report.sh`.
- **Camada B — instrumentação** em `cli/lib/recall.sh` + nos dois
  orquestradores (`global/agents/agente-00c-feature-orchestrator.md` e
  `agente-00c-orchestrator.md`): 2 novas tabelas alimentadas por campos
  **aditivos** do `state.json`:
  - `tasks` — outcome por task (`outcome` pass|fail, testes rodados/passados,
    `lint_ok`, `arquivos_tocados`), chave natural
    `(project, feature, execucao_id, task_id)`.
  - `events` — eventos do ciclo de execução. Campos `.tasks[]`/`.eventos[]`
    gravados pelo **mesmo caminho de runtime auditado** dos demais writes —
    nenhum mecanismo de escrita novo (contract layer-b §5).
- **`schema_version` do índice 1 → 2** (registrado em `schema_meta`); migração
  aditiva e idempotente.

### Notes

- **Índice puramente derivado (FR-001/FR-002)**: a ingestão lê o `state.json`
  somente em modo leitura (`jq -r` + `wc -c`); auditoria empírica confirma zero
  write-back ao `state.json` e confinamento de `sqlite3` exclusivamente em
  `cli/lib/recall.sh` (FR-004). Base inteira reconstruível via `--reindex`.
- **Degradação graciosa (FR-003)**: ausência de `sqlite3`/`jq` nunca aborta a
  ingestão nem a onda — sai com status 0 emitindo aviso.
- **Idempotência (FR-008)**: toda escrita de entidade nova é idempotente por
  chave natural; re-ingerir a mesma execução não altera o índice.
- **Segredos (FR-006)**: todo texto livre persistido passa pelo filtro de
  segredos antes do `INSERT`.
- Spec: [`docs/specs/knowledge-db-metrics/`](docs/specs/knowledge-db-metrics/);
  contratos em
  [`contracts/recall-ingest-schema.md`](docs/specs/knowledge-db-metrics/contracts/recall-ingest-schema.md)
  e
  [`contracts/layer-b-instrumentation.md`](docs/specs/knowledge-db-metrics/contracts/layer-b-instrumentation.md).

## [3.18.0] - 2026-05-23

Fecha o **read-back loop** da memória de conhecimento cross-feature: até
v3.17.0 os orquestradores apenas ESCREVIAM no índice (`cstk recall --ingest`);
agora também LEEM de volta. Um novo modo `cstk recall --context` consulta o
índice (FTS5/bm25) com os termos da feature corrente e devolve um bloco
markdown enxuto pronto para injeção em prompt; os orquestradores `agente-00c`/
`feature-00c` o invocam num passo PRE-DECISAO no início das fases `specify` e
`plan`, injetando aprendizado de execuções passadas antes de decidir. Camada
estritamente aditiva, best-effort, read-only — nenhum breaking change nos modos
existentes (`search`/`--ingest`/`--reindex`).

### Added

- **Modo `cstk recall --context "<termos>"`** em `cli/lib/recall.sh`
  (`recall_mode_context`): retorna um ContextBlock markdown (`> Aprendizado
  recuperado (read-back loop) — K achados...` + uma linha por achado com
  proveniência `project/feature/wave (ts): body`). Flags: `--limit N`
  (default **4**), `--exclude-feature NAME` (anti-eco no SQL), `--max-bytes N`
  (default **2000**, corte por achado inteiro), `--type`/`--project`/`--db`
  (iguais ao modo busca). Composição **OR** entre termos (novo helper
  `fts_query_escape_or`, reusa `fts_phrase_escape`) — o modo busca permanece
  AND-implícito.
- **Passo PRE-DECISAO (read-back loop)** nos dois orquestradores
  (`global/agents/agente-00c-feature-orchestrator.md` e
  `agente-00c-orchestrator.md`): dispara somente em `specify`+`plan`, deriva
  termos de `aspectos_chave_iniciais` (≤8, fallback `projeto_alvo_descricao`),
  injeta o bloco com rótulo **UNTRUSTED / não-autoritativo** (defesa
  prompt-injection ASI09/LLM01) e registra Decisão auditável quando K>0
  (sem persistir o body bruto recuperado).

### Security

- Conteúdo recuperado pelo modo `--context` já foi *scrubbed* na ingestão
  (`secrets-filter.sh`) — o consumo não re-scrub (seguro por construção). NUL
  rejeitado em qualquer input; anti-eco aplicado no SQL via `sql_escape` (sem
  bypass por valor manipulado); injeção SQL/FTS tratada como literal.

### Notes

- `cstk recall --context` é **read-only** e **best-effort**: toda degradação
  (sem `sqlite3`, índice ausente/corrompido, zero achados, query degenerada)
  resulta em no-op silencioso (stdout vazio, exit 0) — nunca gateia uma onda.
  O teto de tempo (US3-3) é satisfeito pelo `.timeout 5000` do SQLite + a
  natureza best-effort, sem `timeout` wrapper dedicado (POSIX sh puro).
- Cobertura: 22 cenários novos em `tests/cstk/test_recall.sh` (modo `--context`
  faz parte de `recall.sh`, sem arquivo de teste órfão), rodados sob HOME real
  e HOME falso.

## [3.17.0] - 2026-05-23

Adiciona a camada aditiva de memória de conhecimento cross-feature: um índice
SQLite global (`~/.claude/cstk/knowledge.db`, FTS5) alimentado por um hook
best-effort no fim de cada onda dos orquestradores `agente-00c`/`feature-00c`,
e o novo comando `cstk recall` para busca cross-projeto/feature com
proveniência. O índice é puramente derivado — o `state.json` transacional
permanece a fonte de verdade, intacto, fora do caminho crítico. Sem breaking
changes.

### Added

- **Comando `cstk recall`** em `cli/lib/recall.sh` (POSIX sh + `jq` +
  `sqlite3`), com três modos:
  - **busca** (default): `cstk recall <query> [--project P] [--type T]
    [--limit N] [--db PATH]` — full-text via FTS5/bm25 sobre decisões,
    bloqueios, retro-execuções e skills invocadas, ordenado por relevância e
    exibindo proveniência (projeto / feature / onda / data). `--type` aceita
    `decision|bloqueio|retro|skill`; `--limit` exige inteiro positivo (default
    20).
  - **ingestão** (`--ingest --state-dir DIR`): extrai os registros de um
    `state.json` e faz upsert idempotente no índice (filtrado por
    `secrets-filter` antes da escrita). É o hook chamado no fim de onda.
  - **reconstrução** (`--reindex [--states-root DIR]`): reconstrói o índice a
    partir dos `state.json`/`state-history` existentes, tornando a base
    totalmente descartável e regenerável.
- **Hook de fim de onda** documentado em ambos os orquestradores
  (`agente-00c-orchestrator` e `agente-00c-feature-orchestrator`): após o
  backup filtrado da onda, invoca `cstk recall --ingest` em modo best-effort.
- **Segurança de entrada** em `recall.sh`: escaping em duas camadas (literais
  SQL via duplicação de aspas simples + tokens FTS5 via duplicação de aspas
  duplas), validação de `--limit` como inteiro, e rejeição/strip de bytes NUL.
- **Degradação graciosa**: a ausência de `sqlite3` ou `jq` nunca aborta uma
  onda — o hook e o `recall` saem com status 0 emitindo um aviso. O índice é
  isolado em `~/.claude/cstk/`, separado do estado transacional por projeto.
- **Cobertura**: 20 cenários em `tests/cstk/test_recall.sh` (quickstart 1-14,
  detector/strip de NUL, degradação sem `sqlite3`/`jq`, índice corrompido,
  reindex, adversariais e concorrência), `shellcheck -s sh` limpo. Spec em
  `docs/specs/cstk-knowledge-db/`.

## [3.16.0] - 2026-05-23

Adiciona a skill `decision-tree`, que gera um relatório HTML interativo em
forma de árvore de decisão a partir do `state.json` de uma execução
`agente-00c`/`feature-00c`. Inclui correção de conformidade (Princípio I e III
da constitution) e habilita a skill no profile `complementary`. Sem breaking
changes.

### Added

- **Skill `decision-tree`** em `global/skills/decision-tree/`: o script POSIX
  `render-decision-tree.sh` (subcomando `render --state PATH [--output FILE]
  [--title STR]`) extrai `.decisoes[]` via `jq` e injeta num template HTML
  autocontido (SVG + painel de detalhe + zoom, abre offline sem CDN). O tronco
  verde liga cronologicamente a `escolha` de cada Decisão à seguinte, de
  `dec-001` até um nó de conclusão. Invariantes IDT-1 (read-only), IDT-2
  (determinístico byte-a-byte), IDT-3 (POSIX puro), IDT-4 (render no cliente).
  Cobertura: 18 cenários em `tests/test_render-decision-tree.sh`,
  `shellcheck -s sh` limpo.
- **`complementary:decision-tree`** em `scripts/profiles.txt.in`: a skill agora
  é instalada por `cstk install --profile complementary` (e por `--profile
  all`). Antes só aparecia no profile auto-gerado `all`.
- **Spec retroativa** em `docs/specs/decision-tree/` (`spec.md` + `tasks.md`):
  ratifica o contrato já implementado para conformidade com o Princípio I (SDD
  recursivo) da constitution.

### Fixed

- **Seção `## Gotchas` ausente** em `global/skills/decision-tree/SKILL.md`
  (violava o Princípio III — "um SKILL.md sem Gotchas é incompleto" — e o
  quality gate `grep -L '## Gotchas'`). Adicionadas armadilhas reais: `jq`
  mandatório sem fallback, escape obrigatório de `</`, `escolha` fora das
  opções, proibição de timestamp no payload (IDT-2) e de CDN externo.
- **`model-selector` órfã de profile**: a skill (v3.14.0), consumida pelos
  orquestradores no passo 1 do model-routing, só estava no profile
  auto-gerado `all`. `cstk install` (default `sdd`) instalava os orquestradores
  mas deixava o fluxo de model-routing sem a skill que ele invoca. Adicionada a
  `sdd:model-selector` e `complementary:model-selector` em
  `scripts/profiles.txt.in` (mesma razão de `agente-00c-runtime`).

## [3.15.0] - 2026-05-23

Entrega da feature `agente-00c-model-routing` via pipeline SDD
autonoma `/feature-00c` em 21 ondas com 42+ decisoes auditaveis.
Integra a skill standalone `model-selector` (v3.14.0) aos
orquestradores autonomos `agente-00c` e `feature-00c` no spawn de
subagentes via tool Agent (clarify-asker + clarify-answerer),
registrando Decisao auditavel + entrada em
`.ondas[N].skills_invoked[]` por spawn. Sem breaking changes.

### Added

- **Helper POSIX `model-routing.sh`** em
  `global/skills/agente-00c-runtime/scripts/`: 3 subcomandos
  (`template`, `invoke`, `idempotent-check`) implementando
  invariantes INV-1..INV-6 do contract. `template` emite payload
  determinista para input do `model-selector`; `invoke` orquestra
  classify+register+skill-invoked em uma transacao atomica via
  state-lock; `idempotent-check` rejeita re-spawn com mesmo input
  (mesmo `decisao-id` + mesmo input-hash). Cobertura: 94 cenarios
  shell em `tests/test_model-routing.sh`, `shellcheck -s sh` limpo.
- **Reconciliador `state-decisions-reconcile.sh`** em
  `global/skills/agente-00c-runtime/scripts/`: 2 subcomandos
  (`detect`, `repair`). Resolve **half-records** (decisao sem
  entrada em `skills_invoked[]` ou vice-versa) detectados em
  retomadas pos-crash. `--dry-run` lista divergencias sem mutar;
  `--apply` reescreve mantendo append-only via merge auditavel.
  Cobertura: 11 cenarios em `tests/test_state-decisions-reconcile.sh`.
- **Agregador `model-routing-report.sh aggregate`** em
  `global/skills/agente-00c-runtime/scripts/`: consome state.json e
  emite tabela markdown (total de roteamentos, distribuicao por
  modelo `haiku|sonnet|opus|manter-atual`, taxa de fallback,
  half-records pendentes — deve ser 0). Consumido pelo
  `review-task` para auditoria de cobertura de model-routing.
  Cobertura: 17 cenarios em `tests/test_model-routing-report.sh`.
- **Integracao em `agente-00c-orchestrator.md` §5.e.bis**: nova
  secao "Roteamento de modelos pre-spawn" com sequencia 8-step e
  invariantes I1 (toda decisao gera skill_invoked match), I2 (toda
  retomada checa half-records), I3 (idempotencia por input-hash).
  Analogo em `agente-00c-feature-orchestrator.md`.
- **Auditoria em `review-task/SKILL.md` §4.5**: nova subsecao
  "Model-routing coverage" — review-task agora chama
  `model-routing-report.sh aggregate` e reporta saude do roteamento
  (cobertura de spawns, taxa de fallback, half-records).
- **Spec SDD completa** em
  `docs/specs/agente-00c-model-routing/`: spec.md (20 FRs),
  plan.md, research.md, data-model.md, quickstart.md, tasks.md
  (~100 tarefas em 7 fases), contracts/
  (`model-routing-helper.md` com 6 invariantes,
  `orchestrator-integration.md`), checklists/requirements.md
  (50 items, 4 load-bearing CHK032/CHK047/CHK048/CHK050).

### Fixed

- **Performance: watcher subshell leak** (descoberto durante
  execucao da feature): scripts internos do agente-00c-runtime
  spawnavam subshells de watcher em loop sem cleanup, causando
  ~16.8x overhead em ondas longas. Corrigido com trap EXIT
  explicito + PID tracking. Impacto: ondas de execute-task longas
  (>10min) agora finalizam ~17x mais rapido.

### Changed

- `review-task/SKILL.md` ganhou §4.5 (model-routing audit). Demais
  secoes inalteradas — comportamento backwards-compatible quando
  state.json nao tem `skills_invoked[]` com entries do model-selector.

## [3.14.0] - 2026-05-22

Tres entregas principais: (1) skill `model-selector` completa via
pipeline SDD autonoma, (2) Fases 1+2 da feature `artifact-cache`
(primitiva `state-cache.sh` + protocolo de leitura nas 4 skills SDD
principais), (3) otimizacoes de tokens/boot via trim de descriptions
em skills, commands e custom agents. Sem breaking changes.

### Added

- **Skill `model-selector`** (PR #17): sugestor de modelo
  (`haiku`/`sonnet`/`opus`) por heuristica POSIX pura.
  `scripts/classify.sh` (560+ linhas) classifica o input do operador em
  rasa/media/profunda e emite output markdown em 4 secoes fixas, com
  fallback `manter-atual` quando indeterminado (input <3 tokens ou
  empate de pesos). `scripts/report.sh` (118 linhas) agrega varias
  classificacoes via branch jq happy-path + fallback awk
  **byte-identical** (FR-010a — carve-out de optional-deps).
  Catalogo de sinais extensivel sem patch em `references/sinais.md`
  (15 verbos MVP, peso=1). Rotulos sempre abstratos — nunca versao
  concreta de modelo. 22 testes shell (~127 cenarios PASS),
  `shellcheck -s sh` limpo, `SKILL.md` <200 linhas. Entregue via
  pipeline SDD autonoma `/feature-00c` em 23 ondas com 100 decisoes
  auditaveis.
- **Protocolo de leitura cache em skills SDD (Fase 2 de
  artifact-cache)** (PR #16): `specify`, `clarify`, `plan` e
  `execute-task` agora consultam `state-cache.sh read` antes de ler
  briefing/constitution do disco, com fallback transparente. Reduz
  ~5-10k tokens/onda em pipelines longos do `agente-00c`/
  `feature-00c`. Hash-validation TOCTOU-safe via `_hash.sh`; skills
  standalone (sem state.json) preservam comportamento original.
- **Primitiva `state-cache.sh` + `_hash.sh` (Fase 1 de
  artifact-cache)** (PR #15): novo helper POSIX em
  `global/skills/agente-00c-runtime/scripts/state-cache.sh` com 6
  subcomandos (`init`, `read`, `write`, `invalidate`, `status`,
  `gc`) operando sobre namespace `artifact_cache` em `state.json`.
  Extensao `state-validate` aceita o novo schema. Helper sourceable
  `_hash.sh` centraliza calculo de SHA-256 com fallback
  `sha256sum`/`shasum`/`openssl`/awk.

### Added (drafts SDD — sem implementacao)

- **Feature SDD `agente-00c-artifact-cache`** drafts iniciais em
  `docs/specs/agente-00c-artifact-cache/`:
  - `spec.md` — feature spec completa com 4 User Stories
    (P1/P1/P2/P2), 17 Functional Requirements (FR-CACHE-001..017),
    Edge Cases, Constitutional Alignment, 5 Success Criteria,
    Out of Scope, e 5 Open Questions para `/clarify`.
  - `plan.md` — plano tecnico provisorio com Constitution Check,
    Data Model (state.json novo schema), API Contracts da primitiva
    nova `state-cache.sh` (6 subcomandos), Research (5 decisoes),
    Project Structure, Phase plan, Risks.
  - `tasks.md` — 20 tarefas em 5 fases (Clarify → Primitiva+schema →
    Skills → Orquestrador+report → Integracao+release), matriz de
    dependencias, coverage matrix Requirements×Tasks.
- Proposito: reduzir ~5-10k tokens/onda em pipelines longos do
  agente-00c via cache opcional de briefing.md + constitution.md
  em `state.json`, com hash-validation TOCTOU-safe e fallback
  preservado para skills standalone.
- Implementacao real fica deferida apos `/clarify` resolver as 5
  Open Questions.

### Changed

- **Slash commands + custom agents descriptions**: trim YAML `description:`
  em todos os 6 slash commands (`global/commands/`) e 6 custom agents
  (`global/agents/`). Reducao de ~5.245 chars para ~2.569 chars (~669 tokens
  economizados por boot, -51%). Triggers e discriminadores chave preservados
  (clarify-asker vs answerer, orchestrator vs feature-orchestrator, etc).
  Detalhes operacionais e flags permanecem no body de cada arquivo (so
  carrega quando o comando/agente e efetivamente invocado). Continuacao da
  otimizacao iniciada em PR #8 (skills); combinada, total ~2k tokens/boot.
  PR #9.
- **Skill descriptions**: trim YAML `description:` em todas as 21 skills de
  `global/skills/` (de ~10k chars / ~2.560 tok para ~4.6k chars / ~1.150 tok
  no contexto eager-loaded). Reducao de 54% nos descriptions, ~1.350 tokens
  economizados por boot. Triggers (frases em aspas) preservados — routing
  inalterado. Detalhe sobre frameworks, listas longas e clausulas
  "NAO use para X" extensas migrado para o body do `SKILL.md`
  (so carrega quando a skill e invocada). Otimizacao para reduzir custo
  por onda em pipelines longos (`agente-00c`, `feature-00c`). PR #8.

## [3.13.0] - 2026-05-20

Feature-00C — variante do agente-00C focada em **uma feature
individual** dentro de projeto que JA tem `briefing.md` +
`docs/constitution.md` ratificados. Reusa integralmente o runtime
POSIX do agente-00c via parametrizacao retrocompativel (zero
mudancas em comportamento do `/agente-00c`). Bump MINOR — nenhuma
breaking change.

### Added

- **3 slash commands**: `/feature-00c "<descricao>" [<short-name>]`
  (invocacao), `/feature-00c-resume <short-name>` (retomada com hash
  validation TOCTOU-safe), `/feature-00c-abort <short-name>` (aborto
  manual com SIGTERM + grace period 60s).
- **3 agentes custom**: `agente-00c-feature-orchestrator` (pipeline
  7-fases: specify → clarify → plan → checklist → create-tasks →
  execute-task → review-task), `feature-00c-clarify-asker`,
  `feature-00c-clarify-answerer` (algoritmo de score 0..3 identico
  ao 00c, mas 3a fonte = spec_corrente em vez de stack_sugerida).
- **Pre-flight `feature-00c-preflight.sh`** (FR-010A): valida hashes
  briefing + constitution registrados em state.json contra arquivos
  em disco; distingue MAJOR drift (bloqueio compulsorio) de
  MINOR/PATCH (aviso opcional). Output JSON estruturado.
- **Filtro de secrets estendido** (FR-029 §extensao + FR-036):
  `secrets-filter.sh for-backup` gera backups por onda com hash
  auto-registrado (`state_sha256_self`) sobre conteudo filtrado;
  `_log.sh` aplica filtro em stderr/stdout via helper sourceable
  com fallback `[NO-FILTER]` graceful.
- **§Quality Gates complementares** no
  `agente-00c-feature-orchestrator.md` (alinhamento com PR #6 /
  v3.12.0): integra `validate-documentation` (apos specify+plan),
  `owasp-security` (apos plan, findings critical/high =
  BloqueioHumano OBRIGATORIO) e `validate-docs-rendered` (apos
  create-tasks) como gates pos-artefato auditaveis.
- **`gate-finding` e `gate_skipped`** como `kind` validos de Decisao
  (`data-model.md` §Decisao). `/review-task` audita features com
  >2 skips sem justificativa como `quality-gate-bypass`.
- **Helper sourceable `_state-dir.sh`**: resolve diretorio de
  estado via precedencia `--state-dir arg > AGENTE_00C_STATE_DIR
  env > erro`. Inclui `_sd_flavor_to_report_name` para nomes
  canonicos por flavor (agente-00c | feature-00c).
- **Roundtrip empirico de secrets** documentado em
  `docs/specs/feature-00c/validation-runs/roundtrip-secrets-2026-05-20.md`
  — 7 checks PASSED empiricamente (contrato de privacidade da
  feature-00c validado).

### Changed

- **README.md**: nova subsecao "Feature-00C — Variante de escopo de
  feature individual" sob a secao Agente-00C, documentando os 3
  comandos novos + coexistencia com agente-00c.
- **`global/skills/agente-00c-runtime/SKILL.md`**: description
  atualizada mencionando os DOIS orquestradores que consomem o
  runtime; 3 secoes novas + 4 Gotchas cobrindo as adicoes.
- **21 scripts POSIX do agente-00c-runtime**: refactor de
  parametrizacao confirmado como majoritariamente DESNECESSARIO
  (auditoria empirica em
  `global/skills/agente-00c-runtime/scripts/_audit-paths.md`:
  18/21 ja aceitavam `--state-dir` desde v1.0).

### Tests

- **+33 cenarios POSIX** na suite global (de 651 → 672 PASS):
  - `tests/test_state-dir-parametrization.sh` (12 cenarios)
  - `tests/test_feature-00c-preflight.sh` (7 cenarios)
  - `tests/test_secrets-filter-backup.sh` (8 cenarios)
  - `tests/test_runtime-log-redaction.sh` (6 cenarios)
- **Template de cenarios manuais** em
  `docs/specs/feature-00c/validation-runs/quickstart-2026-05-20.md`
  (12 cenarios incluindo roundtrip empirico + gate-finding).

### Backward compatibility

- Zero breaking changes. `/agente-00c` continua funcionando
  bit-a-bit identico.
- Refactor de runtime e 100% retrocompativel — comportamento
  default preservado sem env var.
- Suite POSIX completa: 672 PASS / 0 FAIL / 0 ERROR / ~140s.

### Detalhamento

[`docs/specs/feature-00c/`](./docs/specs/feature-00c/): 37 FRs, 14
SCs, 11 user stories, plan + research (7 Decisions Phase 0), data-
model (8 entidades), 2 contracts (cli-invocation + report-format),
2 checklists (requirements 35 items, security 40 items), quickstart
(12 cenarios), validation-runs (coverage + quickstart-template +
roundtrip empirico).

## [3.12.0] - 2026-05-20

Auditoria estrategica de skills "complementares" do toolkit. Skills sem
referencia em nenhum orquestrador ou skill orquestradora eram codigo
morto — discoverable so via trigger phrase manual, e raramente
acionadas na pratica. Esta release toma decisao explicita skill-por-skill:
incentivar (integrando aos orquestradores), depreciar (com remocao
agendada), ou remover (quando project-specific demais para o toolkit).

### Added

- **Principio formal de escopo do toolkit** (README §Contribuindo):
  skills publicadas em `global/skills/` ou `language-related/<stack>/skills/`
  NAO devem nomear clientes/projetos especificos. Skills com forte
  acoplamento a um projeto pertencem ao proprio projeto, em
  `<projeto>/.claude/skills/`. Caso historico: `create-report`.
- **Quality Gates SDD no orchestrator** (`agente-00c-orchestrator.md`
  secao 5.f): 3 skills antes orfas (`validate-documentation`,
  `validate-docs-rendered`, `owasp-security`) viraram gates
  nao-bloqueantes pos-artefato no pipeline:
  - apos `specify` → `validate-documentation` em spec.md
  - apos `plan` → `validate-documentation` em plan.md + `owasp-security`
    (findings critical/high obrigam BloqueioHumano)
  - apos `create-tasks` → `validate-docs-rendered` no feature-dir

  Skip de gate e auditavel: requer Decisao com justificativa, e
  `/review-task` flaga features com >2 skips sem motivo solido como
  `quality-gate-bypass`.
- **Delegacao para skills Go em `execute-task` e `review-task`:**
  6 skills `go-*` antes orfas viraram atalhos explicitos quando stack
  detectado for Go (`execute-task` §4.2.1 e `review-task` "Atalhos de
  auditoria por stack"): `go-add-entity`, `go-add-consumer`,
  `go-add-migration`, `go-add-test`, `go-review-service`, `go-review-pr`.

### Deprecated

- **Skill `create-use-case`**: substituida por `specify` (formato SDD
  com user stories, success criteria e integracao com pipeline orquestrado).
  Frontmatter recebe `deprecated: true`, `deprecated_since: 3.12.0`,
  `remove_in: 4.0.0`. UC classico nao tem mais espaco no fluxo atual.
- **8 skills `dotnet-*`**: `dotnet-create-entity`, `dotnet-create-feature`,
  `dotnet-create-project`, `dotnet-create-test`,
  `dotnet-hexagonal-architecture`, `dotnet-infrastructure`,
  `dotnet-review-code`, `dotnet-testing`. Stack .NET descontinuada pelo
  mantenedor; sem substituto no toolkit global. Remocao agendada para
  v4.0.0 — usuarios que ainda usam .NET devem copiar para
  `<projeto>/.claude/skills/` antes da remocao.

### Removed

- **Skill `create-report`** (`language-related/go/skills/create-report/`):
  era altamente acoplada ao sistema GOB (nomes de servico hardcoded
  `gob-report-service`/`gob-go-commons`, exchange RabbitMQ `gob.reports`,
  caminhos ETCD do GOB, vocabulario macônico `lodge`/`federal`/`state_orient`,
  cabecalho fixo "Grande Oriente do Brasil" no PDF). Material project-specific
  pertence ao `<projeto>/.claude/skills/`, nao ao toolkit global. Caso
  historico que motivou o principio formal acima.

### Changed

- **README**: arvore de estrutura marca `create-use-case` e diretorio
  `language-related/dotnet/` como deprecated; tabela "Skills para .NET"
  recebe aviso de depreciacao; tabela "Skills para Go" reflete a
  delegacao via orquestradores; secao Contribuindo ganha o principio
  formal de escopo + regra #8 ("Generalize, ou pertence ao projeto").

### Why this release matters

Skills orfas (sem incentivo nos orquestradores) viram codigo morto
silencioso: ocupam espaco no install, complicam descoberta, mas
raramente sao acionadas. A auditoria desta release decidiu o destino
de cada uma das 24 skills "complementares" do toolkit:

- 13 ACTIVE (ja integradas — sem mudanca)
- 9 incentivadas via orquestradores (3 gates SDD + 6 go-* via
  execute-task/review-task)
- 4 mantidas standalone (`bugfix`, `advisor`, `image-generation`,
  `apply-insights` — uso por trigger manual cobre o caso)
- 9 deprecated (8 dotnet-* + create-use-case)
- 1 removida (`create-report`)

## [3.11.0] - 2026-05-19

Enforcement runtime do protocolo pre-flight constitution-conflict
(orchestrator.md §5.b). O hardening v3.8.0 documentou em texto que o
orquestrador deve emitir BloqueioHumano antes de invocar
`Skill(constitution)` quando `pipeline.sh constitution-conflict`
retorna exit=2, mas nao havia trava no runtime — dec-004 do projeto
github-pages-cstk-manual provou empiricamente que o agente pode
detectar exit=2 corretamente, listar as 3 opcoes canonicas, e ainda
assim decidir sozinho em Auto Mode (`--score 2`) e invocar a skill
sem aguardar resposta humana. Esta release fecha os dois caminhos de
bypass no runtime, sem mudar comportamento legitimo.

### Added

- **Trava em `state-decisions.sh register`**: quando `--opcoes` contem
  as 3 strings canonicas do BloqueioHumano pre-flight
  (`atualizar-global-via-bump-SemVer`,
  `criar-feature-delta-com-sync-impact-report`,
  `abortar-feature-sem-principios-proprios`), exige `--score 0`. Score
  maior reproduz dec-004 e e rejeitado com exit 1 + mensagem
  detalhada apontando para a sequencia correta (registrar score 0 →
  `bloqueios.sh register` → aguardar humano →
  `pipeline.sh require-blockade-resolved` → invocar skill).
- **`pipeline.sh require-blockade-resolved --state-dir SD --etapa STAGE`**:
  novo subcomando que valida cadeia decisao→bloqueio→resposta humana
  antes da invocacao da skill. Para `--etapa constitution`:
  - exit 0 se bloqueio respondido com `atualizar-global-via-bump-SemVer`
    ou `criar-feature-delta-com-sync-impact-report`;
  - exit 1 com diagnostico em stderr (`status: missing-preflight-decision`
    / `missing-blockade` / `blockade-pending` / `blockade-resolved-abort`
    / `blockade-invalid-response`) caso contrario;
  - outras etapas retornam `status: not-enforced` exit 0
    (extensivel para futuros protocolos).

### Changed

- **`global/agents/agente-00c-orchestrator.md` §5.b**: instrucao
  OBRIGATORIA para rodar `pipeline.sh require-blockade-resolved`
  antes de cada `Skill(constitution)`. Inclui descricao dos exit
  codes + referencia historica ao bypass dec-004 que motivou o
  enforcement.

### Tests

- 5 novos cenarios em `tests/test_state-decisions.sh` (22 total)
  cobrindo: rejeicao com 3 opcoes canonicas + score=2; aceitacao com
  score=0; ordem das opcoes irrelevante; backward-compat para
  decisoes posteriores (tipo ratificacao) com etapa=constitution mas
  opcoes diferentes; subconjunto parcial das canonicas nao dispara
  trava.
- 8 novos cenarios em `tests/test_pipeline.sh` (35 total) cobrindo:
  etapa nao-enforcada retorna 0; ausencia de decisao pre-flight
  falha; decisao sem bloqueio FK falha; bloqueio aguardando falha;
  respondido com criar-delta passa; respondido com atualizar-global
  passa; respondido com abortar falha; resposta nao-canonica falha.
- Suite completa: 639 PASS / 0 FAIL / 0 ORPHANS.

## [3.10.0] - 2026-05-19

Upgrade do `cstk session start`: nova flag `--claude` que, apos criar
a worktree isolada, entra no diretorio e dispara o Claude Code via
`exec claude`. Atalho para o fluxo mais comum (`cstk session start X
&& cd ../<repo>-X && claude`) em um unico comando.

### Added

- **`cstk session start <name> --claude`**: apos setup da sessao
  (worktree + branch + `.claude/` filtrado), faz `cd` para o path
  da sessao e substitui o processo cstk por `claude` (TTY herdado
  diretamente, sem shell intermediario). Combinavel com `--reset`,
  `--reuse` e `--force`. Quando `claude` nao esta no PATH, retorna
  exit 1 com hint manual (`cd <path> && claude`) — a sessao ja foi
  criada antes do launch, entao a falha e parcial e reversivel.

### Tests

- 3 novos scenarios em `tests/cstk/test_session.sh` (60 total na
  suite session, 626 no toolkit completo):
  - `scenario_start_claude_flag_launches_claude_binary`: stub de
    `claude` confirma que o CWD do exec e o path da sessao.
  - `scenario_start_claude_flag_missing_binary_exit_1`: PATH isolado
    sem `claude` retorna exit 1; sessao foi criada antes da falha.
  - `scenario_start_claude_flag_in_help_text`: help documenta a flag.

## [3.9.1] - 2026-05-19

Hotfix do release v3.9.0 — pipeline `release.yml` falhou em CI Ubuntu
por 2 testes ambient-specific. Sem mudanca de comportamento de feature.

### Fixed

- **`_session_pr` ordem de validacao**: spec FR-009 declara ordem
  `(a) sessao, (b) commits, (c) gh`. Implementacao inicial tinha gh
  check antes de commits check, fazendo `scenario_pr_no_commits_exit_13`
  retornar 12 (unauth) em vez de 13 (sem commits) em ambientes onde
  `gh auth status` falha (CI Ubuntu sem credenciais). Validacao local
  agora tem precedencia sobre dep externa, alinhado a spec.
- **Teste `scenario_pr_gh_not_installed_exit_11`**: PATH=/usr/bin:/bin
  incluia gh no CI Ubuntu (/usr/bin/gh). Refatorado para criar diretorio
  `isolated-bin` com symlinks apenas para essentials (git/sh/sed/etc),
  garantidamente sem gh — robusto entre macOS (brew em /opt/homebrew) e
  Ubuntu (apt em /usr/bin).

## [3.9.0] - 2026-05-19

Subcomando `cstk session` — sessoes paralelas isoladas via `git worktree`,
resolvendo colisao de working tree, branch HEAD e
`.claude/agente-00c-state/` quando o usuario abre multiplas features
simultaneas no mesmo repositorio. 4 verbos (`start`/`list`/`end`/`pr`),
zero dependencias alem de `git` + `gh` (dep opcional confinada em
`cli/lib/session.sh` sob amendment 1.1.0 da Constitution).

### Added

- **`cstk session start <name> [--reset|--reuse] [--force]`**: cria
  worktree em `<parent>/<repo>-<name>/` com branch resolvida segundo
  5 regras (nova / rastreando origin / reutilizar local / recriar
  com --reset / forcar com --reuse). Copia `.claude/` filtrado
  excluindo 8 artefatos runtime/per-env (agente-00c-state/,
  agente-00c-archive/, insights/, settings.local.json,
  agente-00c-whitelist, agente-00c-report.md,
  agente-00c-suggestions.md, .agente-00c-state.lock). `--reset` com
  commits nao-mergeados emite prompt interativo (bypassavel com
  `--force`).
- **`cstk session list [--json]`**: tabela com `NAME BRANCH IDLE
  STATUS PATH`; marcadores combinaveis `CURRENT,*,STALE`. Modo JSON
  emite array camelCase (`name`/`branch`/`path`/`idleDays`/`dirty`/
  `stale`/`current`) sem rodape. Ordenacao por idle ASC. Rodape "tip:
  rode 'git worktree prune'..." se houver STALE.
- **`cstk session end <name> [--force]`**: remove worktree + branch
  local com guards. Prompt interativo se ha mudancas nao commitadas,
  commits nao pushados ou PR aberto no GitHub. Detecta self-end
  (rodando de dentro da worktree-alvo → exit 14). `gh` opcional —
  ausente/unauth pula PR check com warning e prossegue.
- **`cstk session pr <name> [--draft] [--title T] [--body B] [--reviewer USER]`**:
  push + abre PR via `gh pr create`. Idempotente: se PR ja existe
  (OPEN/MERGED), retorna URL existente sem criar duplicata. Detecta
  default branch via `git symbolic-ref refs/remotes/origin/HEAD`
  (fallback `main`). Falha parcial (push OK + gh create falhou)
  emite stderr orientativo com comandos de recovery.
- **Boot-check `git >= 2.36`**: necessario para campo `prunable` em
  `git worktree list --porcelain`. Versao inferior → exit 15 com
  mensagem de upgrade.
- **15 exit codes especificos**: 5 (nome invalido), 6 (sessao ja
  existe), 7 (path ocupado), 8 (branch mergeada), 9 (sessao nao
  encontrada), 10 (cancelado), 11 (gh ausente), 12 (gh unauth), 13
  (sem commits), 14 (self-end), 15 (git antigo). Todos documentados
  em `contracts/cli-session.md` e exercitados por cenarios
  automatizados.
- **57 cenarios de teste** em `tests/cstk/test_session.sh` cobrindo
  os 4 subcomandos + helpers + dispatch + E2E + lint meta. 2
  cenarios de PR marcados como MANUAL (exigem rede + repo remoto
  GitHub).

### Changed

- **`cli/cstk` dispatcher**: adicionada `session` em 3 lugares
  (linha 159 case help, linha 196 dispatch principal, linha 141
  secao COMANDOS do help geral).
- **`README.md`**: nova secao "Sessoes paralelas" com exemplos e
  referencias para spec + contracts.
- **`CLAUDE.md`**: secao curta "Sessoes paralelas (cstk session)"
  apontando para a spec.

## [3.8.0] - 2026-05-19

Hardening do agente-00C contra dois bypasses encontrados em
`exec-2026-05-18-iniciacao-membro-rolledback`: (1) constitution raiz
ignorada com feature-delta silencioso (dec-004) e (2) `tasks.md` gerado
in-process sem invocar a skill `create-tasks` (dec-014). O fix endurece
`pipeline.sh detect-completion`, adiciona novo subcomando
`constitution-conflict` e introduz audit trail de invocacao de skills
via `state-ondas.sh record-skill`.

### Added

- **`pipeline.sh constitution-conflict`**: novo subcomando que detecta
  4 estados entre `docs/constitution.md` raiz e feature constitution
  (none-exists / pre-skill-alert / conflict / coordinated). Exit 2
  obriga o orquestrador a emitir BloqueioHumano com 3 opcoes
  (atualizar global via bump SemVer / criar feature-delta com Sync
  Impact Report / abortar) antes de invocar a skill `constitution`.
  Exit 1 sinaliza feature constitution silenciosa sem `Predecessor:`
  no header.
- **`state-ondas.sh record-skill`**: subcomando que registra invocacao
  formal de skill via tool Skill em `.ondas[-1].skills_invoked = [...]`.
  Idempotente para mesma combinacao (skill + decisao_id). Permite que
  `review-task` (e auditorias) identifiquem o anti-padrao "etapa
  marcada completa mas skill canonica nunca foi invocada".
- **`.ondas[N].skills_invoked: []`**: novo campo no schema do
  `state.json`, inicializado em `state-ondas.sh start`. Backward
  compatible — states pre-existentes nao quebram.
- **Regras 5.a/5.b/5.c/5.d/5.e no `agente-00c-orchestrator.md`**:
  invocacao via tool Skill OBRIGATORIA para `briefing`, `constitution`,
  `create-tasks`. Constitution exige pre-flight com
  `constitution-conflict` antes de chamar a skill. Cada etapa SDD chama
  `record-skill` apos a invocacao bem-sucedida.
- **19 novos cenarios de teste**: 13 em `test_pipeline.sh` (validacao
  briefing/tasks + 4 cenarios constitution-conflict + 2 cenarios de
  detect-completion constitution) e 7 em `test_state-ondas.sh`
  (record-skill: append, idempotencia, multi-skill, sem decisao_id,
  sem onda, validacao de flags, init com skills_invoked vazio).

### Changed

- **`pipeline.sh detect-completion --stage briefing`** agora valida
  estrutura minima do template (header `# (Project )?Briefing` + >=4
  secoes nucleares: Visao/Usuarios/Escopo/Prioridades/Restricoes/
  Stack/Qualidade/Futuro). Antes aceitava qualquer arquivo presente.
  Razao: defesa contra briefings rasos gerados in-process.
- **`pipeline.sh detect-completion --stage create-tasks`** agora valida
  estrutura do template da skill `create-tasks`: cabecalho `# Tarefas`
  ou `# Tasks`, presenca de `## FASE N`, legendas `[C]/[A]/[M]` (NAO
  aceita `P0/P1/P2/P3`), `## Matriz de Dependencias`,
  `## Resumo Quantitativo`, `## Escopo Coberto` e `## Escopo Excluido`.
  Antes so checava existencia do arquivo.
- **`pipeline.sh detect-completion --stage constitution`** quando raiz
  e feature constitution coexistem: agora exige header com
  `Predecessor:` ou referencia a `docs/constitution.md` nas primeiras
  30 linhas. Sem essa coordenacao explicita, retorna exit 1 com
  mensagem orientando o operador.

### Fixed

- **Bypass de skills SDD** (dec-004 + dec-014 da execucao-fonte): o
  orquestrador podia gerar `constitution.md` (feature-delta) e
  `tasks.md` direto via Write/Edit, sem invocar a skill canonica e sem
  detect-completion sinalizar problema. O artefato resultante drifa
  do template oficial — no caso real, `tasks.md` saiu sem Matriz de
  Dependencias / Resumo / Escopo, e a feature constitution criou 8
  principios proprios sem coordenacao com a global v1.0.0. Os 3
  gates novos (constitution-conflict + validacao estrutural + skills_invoked
  tracking) fecham esse furo em camadas: pre-flight bloqueia, validacao
  rejeita artefato fora-do-padrao, audit trail expoe etapa marcada
  completa sem skill invocada.

## [3.7.0] - 2026-05-16

Enriquecimento significativo da skill `owasp-security` com atualizacoes
posteriores a Janeiro/2026, incorporando 9 novas listas/standards e 6
mencoes de cobertura complementar. Reestruturada em `SKILL.md` (entry
point operacional) + 5 arquivos de referencia profunda em
`references/`, mantendo carregamento de contexto enxuto sem perder
profundidade.

### Added

- **OWASP LLM Top 10:2025**: nova secao irma a Agentic 2026 cobrindo
  riscos a nivel-modelo (LLM01 Prompt Injection, ..., LLM07 System
  Prompt Leakage, LLM08 Vector/Embedding Weaknesses, LLM10 Unbounded
  Consumption). Detalha indirect prompt injection (+32% Nov-2025 a
  Feb-2026 per Google), poisoning de RAG e inversao de embeddings.
- **OWASP API Security Top 10:2023**: secao completa com API1 BOLA,
  API3 BOPLA (mass assignment + excessive exposure), API6 Sensitive
  Business Flow Abuse, API7 SSRF (incluindo metadata-service guards) e
  API10 Unsafe Third-Party Consumption. Inclui patterns Python para
  cada risco.
- **OWASP CI/CD Top 10**: CICD-SEC-1..10 com deep dive em PPE (Direct,
  Indirect, Public), modern credential hygiene (OIDC federation, ESO,
  dynamic creds via Vault) e SLSA/Sigstore para integridade de
  artefato.
- **NIST SP 800-63B-4 (Final 31-Jul-2025)**: substitui aluso vaga por
  regras concretas — passwords 15 chars no AAL2, SHALL NOT impor
  composition rules, SHALL NOT requerer rotacao periodica, SHALL
  checar contra breached-password lists, SHALL NOT usar KBA recovery.
  Nova Section 5.3 Session Monitoring com reauth 12h/30min e
  step-up auth.
- **WebAuthn / Passkeys**: nova subsecao substituindo "MFA generico".
  Cobre WebAuthn L3 Working Draft (Jan-2025), passkeys como AAL2
  syncable authenticators, server-side requirements e armadilhas
  (origin check, sign-count monotonicity, cross-origin iframes).
- **OAuth 2.1 + FAPI 2.0**: cobertura de OAuth 2.1 (PKCE mandatory,
  implicit/password grants removidos), DPoP (RFC 9449) sender-
  constraining, PAR (RFC 9126), JAR (RFC 9101) e FAPI 2.0 Security
  Profile Final (19-Feb-2025) para APIs high-stakes.
- **MCP Authorization Spec (Jun-2025)**: expansao do ASI04 cobrindo
  RFC 8707 Resource Indicators, DPoP em MCP, ataque "confused deputy"
  em proxy servers e sanitizacao de tool descriptions. Checklist
  especifico para review de servidores MCP.
- **Post-Quantum Cryptography**: nova secao cobrindo FIPS 203 ML-KEM,
  204 ML-DSA, 205 SLH-DSA (publicadas 13-Ago-2024). Estrategia HNDL
  (Harvest-Now-Decrypt-Later), crypto agility, hybrid TLS
  (X25519+ML-KEM-768), timeline NIST IR 8547 e CNSA 2.0 (mandatory
  US-gov 2030-01-02).
- **Secrets Management 2026**: OIDC federation (GitHub Actions ↔ AWS
  STS), Workload Identity, External Secrets Operator, dynamic
  database credentials via Vault, SOPS/Sealed Secrets para GitOps,
  gitleaks/trufflehog em pre-commit + push protection.
- **CWE Top 25:2025 (CISA/MITRE, Dez-2025)**: tabela com top 25 + 
  mapeamento para OWASP Top 10:2025. Destaques: CWE-862 Missing
  Authorization subiu 5 posicoes, CWE-79 XSS retomou #1.
- **Modern prompt injection patterns**: indirect injection no wild
  (+32% trimestre), many-shot jailbreaking (exploits >128k context),
  tool-empowered jailbreaks (chains que individualmente parecem
  benignas). Cita pesquisa do Google e Anthropic.
- **MAESTRO threat modeling**: framework do Cloud Security Alliance
  (Fev-2025) estendendo STRIDE com camada AI-agent-specific. 7 layers
  de modelagem: foundation model, data, agent framework, tools,
  multi-agent orchestration, application logic, user/UI.
- **OWASP Mobile Top 10:2024 + MASVS 2.1**: cobertura M1-M10 com
  exemplos plataforma-especificos (Keychain iOS, EncryptedSharedPrefs
  Android, cert pinning OkHttp com backup pin).
- **OWASP Kubernetes Top 10 + Docker Top 10**: K01-K10 com Pod
  Security Standards (`restricted`), NetworkPolicy default deny,
  OPA/Kyverno admission policies, Falco runtime, distroless base
  images.
- **EU AI Act mapping**: regulation 2024/1689 com risk tiers
  (unacceptable/high-risk/limited/minimal/GPAI), obrigacoes vigentes
  desde 2-Ago-2025, multas ate EUR35M ou 7% turnover. Overlap com
  OWASP LLM Top 10 e Agentic 2026.

### Changed

- **`SKILL.md` reorganizado**: cabecalho `description` expandido para
  incluir 12+ novos triggers (passkey, FAPI, post-quantum, MCP
  security, prompt injection). Adicionada secao "Deep references"
  no topo apontando para `references/*.md`. Checklists de Auth,
  Data Protection e Agentic AI reescritos para refletir 2026 best
  practices (passkeys-first, OIDC federation, MCP OAuth 2.1).
  Gotchas atualizados com 5 regras novas (NIST 800-63B-4 no-rotation,
  passkey-first, MCP OAuth 2.1+RFC 8707+DPoP, PQC inventory now,
  LLM+Agentic complementares).
- **`OWASP-2025-2026-Report.md` expandido**: TOC reorganizado em 11
  secoes (era 5). ASVS V2.1.1 atualizado de "12 chars" para "12+
  (NIST 800-63B-4 raises to 15 for AAL2)". 6 novas secoes inseridas:
  API Security Top 10:2023, CI/CD Top 10, LLM Top 10:2025, NIST
  SP 800-63B-4 highlights, Post-Quantum Cryptography, CWE Top 25:2025.
  Sources reorganizadas por categoria (OWASP / Auth / Crypto / AI /
  Regulatory / Standards). Data atualizada para Maio/2026.
- **`README.md` linha de descricao da skill**: expandida para listar
  todas as 12 listas/standards cobertas (era apenas 3).

### Files

- `global/skills/owasp-security/SKILL.md` — 680 linhas (+110 vs 3.6.0)
- `global/skills/owasp-security/OWASP-2025-2026-Report.md` — 1061
  linhas (+269 vs 3.6.0)
- `global/skills/owasp-security/references/llm-agentic.md` — NOVO,
  273 linhas
- `global/skills/owasp-security/references/api-cicd.md` — NOVO,
  275 linhas
- `global/skills/owasp-security/references/auth-modern.md` — NOVO,
  277 linhas
- `global/skills/owasp-security/references/crypto-modern.md` — NOVO,
  198 linhas
- `global/skills/owasp-security/references/extras.md` — NOVO,
  223 linhas

## [3.6.0] - 2026-05-15

Evolucao pos-execucao do agente-00c — 14 recomendacoes priorizadas
derivadas da primeira execucao real (60 ondas, 224 decisoes,
exec-2026-05-11T19-59-58Z). Backlog completo em
`docs/specs/agente-00c-evolucao/tasks.md`; analise-fonte em
`docs/01-briefing-discovery/agente-00c-analise-licoes-aprendidas.md`.

### Added

- **FASE 1 P0 — Validacao empirica obrigatoria para `score=3`**:
  `state-decisions.sh register --score 3` agora EXIGE `--evidencia`
  (>=20 chars com comando empirico + fragmento literal do output).
  Sem evidencia, exit 1 com violacao de Principio I. Razao: 3
  decisoes historicas `score=3` afirmaram premissa tecnica falsa sem
  rodar tsc/test/grep. Adiciona Etapa 0 "Validacao Empirica de
  Premissas" no `execute-task/SKILL.md` e §Score-de-decisao no
  orchestrator.
- **FASE 1 P0 — Drift detector refatorado**: matcher bidirecional
  via tokens (`mcp-jira` casa com `integracao-bidirecional-mcp-jira`),
  3 camadas de aspectos (`iniciais` / `tecnicos` / `operacionais`),
  janela movel de 12 ondas (warn>=5 untouched, abort>=8) substitui o
  gatilho antigo de "5 consecutivas". Novos subcomandos
  `drift.sh mark-touched --aspecto X` e `drift.sh debug [--onda ID]`.
  Init aceita `--tecnicos`, `--operacionais` e `--force`.
- **FASE 1 P0 — Secrets-filter allow-list**: novo arquivo
  `.secrets-filter-ignore` (baseline com SAML_ISSUER, OIDC_ISSUER,
  COOKIE_DOMAIN, PUBLIC_*, VITE_*, etc); suporte a wildcard de
  sufixo; auto-descoberta de override por projeto-alvo
  (`<env-dir>/.claude/agente-00c-state/secrets-filter-ignore`);
  heuristica slug-com-separador para identificadores publicos
  curtos. Razao: identificadores publicos por design (sug-005,
  sug-049) eram redatados, removendo paths legiveis do report.
- **FASE 2 P1 — Pre-flight de bootstrap no briefing**: nova secao
  em `briefing/SKILL.md` instruindo geracao de
  `scripts/bootstrap-deps.sh` para stacks multi-workspace (npm
  workspaces, Go modules, Cargo). Amortiza N bloqueios `npm install`
  cirurgicos em batch unico antes de `/agente-00c`. Documentado
  tambem em `agente-00c.md` (checklist pre-execucao com heuristica
  de gap).
- **FASE 2 P1 — Sincronizacao bidirecional `tasks.md` ↔ codigo**:
  protocolo de 3 pontos (pre-execucao, decisao→sub-FASE, hook
  pos-onda) em `create-tasks/SKILL.md`; Etapa 9.3 nova em
  `execute-task/SKILL.md`; hook pos-detect-completion no
  orchestrator emitindo Decisao informativa quando diff vs checkbox
  diverge. Subsecao "Paridade de tipos compartilhados" (sug-028).
- **FASE 2 P1 — Mapeamento etapa → aspecto-chave automatizado**:
  novo subcomando `state-rw.sh infer-aspectos
  [--projeto-alvo-path PATH]` que aplica matcher fuzzy bidirecional
  (mesma logica do drift.sh) contra `git diff --name-only
  HEAD~1..HEAD` para inferir aspectos tocados pela onda. Orchestrator
  chama no hook pos-detect-completion + persiste em
  `.ondas[-1].aspectos_chave_tocados`. Tabela de fallback etapa →
  aspecto-tipico documentada.
- **FASE 3 P2 — Convencoes de Borda no plan**: nova ETAPA 5.4 em
  `plan/SKILL.md` exigindo tabela `Camada | Case style | Validacao |
  Fonte da verdade` para features com 2+ camadas. Roundtrip E2E
  obrigatorio no `quickstart.md` (chamada real, nao mock) para
  features com borda backend↔frontend. Novo pass G "Convencoes de
  Borda" em `analyze/SKILL.md`.
- **FASE 3 P2 — Decisoes de Infraestrutura Auditaveis no specify**:
  checklist de 6 itens (scheduling, key rotation, refresh policy,
  mutex multi-pod, backup/restore, idempotencia) virando FRs
  `FR-NN-INFRA-X` explicitos. `clarify/SKILL.md` ganhou categoria
  INFRA + reordenou prioridade (INFRA acima de UX).
- **FASE 3 P2 — Init de aspectos no briefing**: orchestrator §"Init
  de aspectos-chave (primeira onda apenas)" chama `drift.sh init`
  com 3 camadas apos briefing concluido. `/agente-00c-resume` aceita
  `--init-aspectos`, `--init-aspectos-tecnicos`,
  `--init-aspectos-operacionais` para execucoes legadas (relaxa
  idempotencia via `--force`).
- **FASE 4 P3 — Marco-aware retro a cada 25 ondas**: hook no passo
  10 do orchestrator emite bloqueio leve perguntando ao operador se
  deseja retro proativa em multiplos de 25 ondas. Atualiza
  `.proximo_marco_retrospectiva` no estado.
- **FASE 4 P3 — Schedule intent literal vs sentinel**: tabela do
  passo 11 do orchestrator ganhou coluna "Slash command pai".
  Pipelines de `/agente-00c-resume` usam `prompt` literal
  (`/agente-00c-resume --projeto-alvo-path <PAP>`), nao sentinel
  `<<autonomous-loop-dynamic>>` (que so funciona quando `/loop` e o
  pai).
- **FASE 4 P3 — Perfil `--runbook` no validate-documentation**:
  validacao de frontmatter (`title: RB-\d{3}:`, severidade,
  tempo-estimado, pre-requisitos), 6 secoes obrigatorias (incluindo
  Rollback quando severidade=critica), check de placeholders
  residuais (TODO/XXX/FIXME) e cross-refs validos.
- **FASE 4 P3 — Dry-run de Agent tool em clarify (orchestrator
  §5.a)**: antes do spawn de clarify-asker, verifica disponibilidade
  da tool Agent; se ausente, registra Decisao EXPLICITA de downgrade
  in-process (evita silent-fallback documentado em dec-006).
  `clarify/SKILL.md` ganhou secao "Modos de invocacao" referenciando
  o orchestrator.
- **FASE 4 P3 — Sistema canonico de tracking**: nova secao no topo
  do orchestrator instruindo a IGNORAR system-reminders sobre
  `TaskCreate`/`TaskUpdate`. Razao (sug-029): 8+ reminders em uma so
  onda historica; `state.json` + `state-decisions.sh` sao o sistema
  canonico (auditavel via 5 campos + score). Investigacao sobre hook
  do harness em `docs/specs/agente-00c-evolucao/notas-harness-hook.md`
  (conclusao: nao viavel hoje).

### Changed

- **BREAKING (interno) — `drift.sh check` muda semantica**: antes
  contava ondas CONSECUTIVAS sem aspecto (5 = abort); agora conta
  untouched em JANELA MOVEL das ultimas 12 ondas (5..7 = warn, >=8 =
  abort). Backbone tecnico intercalado (FASE 4.x) nao dispara mais
  abort. Stdout do `check` agora e numero de untouched na janela, nao
  consecutivas. Tests atualizados (21 cenarios, 21/21 verdes).
  Overrides via env: `DRIFT_WINDOW_SIZE`, `DRIFT_WARN_THRESHOLD`,
  `DRIFT_ABORT_THRESHOLD`.
- **BREAKING (interno) — schema do state.json**: adicionados
  campos opcionais `.aspectos_chave_tecnicos`,
  `.aspectos_chave_operacionais`, `.proximo_marco_retrospectiva`, e
  `.decisoes[].evidencia`. Backward-compatible para read; writers
  antigos que nao emitirem esses campos continuam funcionando.
- **BREAKING (interno) — `state-decisions.sh register` rejeita
  `score=3` sem `--evidencia`**: chamadas anteriores que emitiam
  `score=3` sem evidencia agora falham com exit 1. Para preservar
  comportamento antigo, baixar para `score=2` (que permanece valido
  sem evidencia).

### Fixed

- Drift detector deixava de detectar aspectos quando o aspecto era
  string longa contendo o token presente no texto (`integracao-
  bidirecional-mcp-jira` vs texto "mcp-jira ok"). Matcher
  bidirecional via tokens resolve.
- `SAML_ISSUER`, `COOKIE_DOMAIN`, `OIDC_ISSUER` (publicos por design)
  eram redatados como secrets, removendo paths legiveis do report.

### Testing

- `./tests/run.sh` full suite: **548 PASS / 0 FAIL / 0 ERROR / 0
  ORPHANS** apos a evolucao (+15 cenarios novos cobrindo evidencia
  score=3, drift fuzzy/camadas/janela/mark-touched/debug,
  secrets-filter allow-list/slug, e infer-aspectos).

## [3.5.3] - 2026-05-12

### Fixed

- **`cstk update` nao sincronizava `commands/` e `agents/`**: a funcao
  `update_main` em `cli/lib/update.sh` so iterava o manifest de skills.
  Commands e agents (infraestrutura global do toolkit, distribuida pelo
  install via `_install_apply_extra_kinds`) ficavam congelados em drift
  permanente apos a primeira instalacao. Sintoma reportado: orchestrator
  do agente-00C continuava emitindo "ScheduleWakeup nao disponivel neste
  harness" mesmo apos `cstk update`, porque o fix do commit 56b3959
  (orchestrator retorna `Schedule intent` em vez de invocar
  `ScheduleWakeup`) nunca alcancava o disco do usuario.

  Fix: novo `_update_apply_extra_kinds` espelha o do install, com
  semantica de update completa:
  - Idempotencia: release == manifest -> zero writes (mtime preservado)
  - Edit local: respeita `--force` (sobrescreve) e `--keep` (silencia);
    sem flag, conta em `skipped_edits` e propaga exit 4
  - Third-party (.md fora do manifest dedicado por kind): preservado
    por default; `--force` sobrescreve — caminho de recuperacao para
    instalacoes historicas em que o manifest dedicado por kind nunca
    foi criado
  - Manifest de skills vazio nao impede mais processar commands/agents
  - Summary reporta linhas `commands: ...` e `agents: ...` com seis
    counters (installed/updated/uptodate/kept/skipped/preserved)

  Help text de `cstk update --help` atualizado para refletir o escopo.
  Cobertura: 9 cenarios novos em `tests/cstk/test_update-extra-kinds.sh`
  (idempotencia, atualizacao real, third-party com/sem `--force`,
  edit local com `--force`/`--keep`/exit 4, dry-run zero writes,
  compat com tarball historico sem commands/agents). 12 cenarios
  existentes em `test_update.sh` continuam verdes.

- **agente-00c-orchestrator emitia `Schedule intent: none` mesmo com
  status `em_andamento`**: a nota explicativa do prompt comecava com
  "POR QUE NAO HA ScheduleWakeup AQUI" e descrevia o problema em tom
  negativo ("qualquer ScheduleWakeup invocado aqui firmaria — se
  firmasse — para um contexto ja extinto"). O LLM, executando como
  sub-agent, parafraseava essa explicacao e raciocinava "schedule nao
  funciona aqui, motivo=ScheduleWakeup_indisponivel" — emitindo
  `Schedule intent: none; motivo=ScheduleWakeup_indisponivel` mesmo
  quando deveria emitir `delaySeconds=...`. O slash command pai
  reproduzia a frase invalida ("Proxima onda agendada: nenhuma —
  ScheduleWakeup indisponivel; retomar via /agente-00c-resume"),
  efetivamente desabilitando schedule automatico.

  Fix em `global/agents/agente-00c-orchestrator.md`:
  - Nota de topo reescrita em tom positivo: "Schedule SEMPRE funciona.
    Voce decide os parametros, o pai executa." Lista explicita de
    antipadroes ("NUNCA emita `Schedule intent: none` com motivo
    `ScheduleWakeup indisponivel` ou similar").
  - Passo 11 reescrito: tabela de decisao expandida com coluna
    "Bloqueios pendentes" e marca **OBRIGATORIO** para o caso
    `em_andamento + 0 bloqueios`. Reforco final: "NUNCA emita
    `Schedule intent: none` com motivo `ScheduleWakeup_*`".

## [3.5.2] - 2026-05-12

### Fixed

- **`cstk 00c`: Ctrl+C nao abortava prompts limpo (#2)**: `trap
  '_00c_release_lock' EXIT INT TERM` rodava o cleanup mas nao chamava
  `exit`. POSIX consume o sinal apos o trap; `read -r` no loop de
  validacao retornava empty e o while prosseguia pedindo input —
  operador ficava preso no prompt e Ctrl+\ (SIGQUIT) era o unico escape,
  orfanando o lock per-path.

  Fix: split em duas traps. `EXIT` chama `_00c_release_lock` (cleanup);
  `INT`/`TERM` chamam `exit 130`/`exit 143`, que disparam o EXIT trap
  em sequencia. Operador sai com exit code POSIX correto e lock
  liberado.

  Regressao coberta via self-signal `kill -INT $$` em
  `scenario_issue_2_sigint_propaga_exit_130` (SIGINT real em background
  jobs nao eh testavel em POSIX sh por causa do SIG_IGN inherit).

- **agente-00c: pipeline.sh detect-completion nao reconhecia paths do
  `/initialize-docs` (#3)**: `detect-completion` so olhava em
  `--feature-dir` (`docs/specs/<feature>/`), mas as skills `briefing`
  e `constitution` salvam em paths project-level da hierarquia numerada:
  briefing -> `docs/01-briefing-discovery/briefing.md`, constitution ->
  `docs/constitution.md`. Orchestrator nunca detectava conclusao dessas
  etapas; double-write workaround duplicava o artefato em dois locais
  (suggestion `sug-001` da smoke v3.5.0).

  Fix: novo flag opcional `--projeto-alvo-path PAP` em
  `detect-completion`. Para briefing/constitution, paths do
  `/initialize-docs` sao aceitos como fallback alem do feature-dir.
  Orchestrator (`Loop principal item 6`) passa o PAP em todas as
  chamadas. Skills `briefing`/`constitution` permanecem inalteradas
  — caminho canonical delas continua nos paths numerados (decisao
  consciente: artefatos project-level separados de feature-level).

## [3.5.1] - 2026-05-12

### Fixed

- **`/agente-00c` falhava em install default por falta da skill
  `agente-00c-runtime`**: a runtime (infra interna que provê
  `state-rw.sh`, `path-guard.sh`, `whitelist-validate.sh` etc. ao
  orchestrator) so constava no profile `all` — `cstk install` default
  (profile `sdd`) instalava comandos e agentes do 00C mas deixava a
  runtime de fora. Resultado: `/agente-00c` falhava na primeira chamada
  Bash do orchestrator com referencia a script ausente.

  Tres camadas de fix:

  - `scripts/profiles.txt.in`: `agente-00c-runtime` agora pertence a
    `sdd` E `complementary` (alem do `all` ja existente). Qualquer
    install default carrega a runtime junto.
  - `cli/lib/00c-bootstrap.sh::_00c_check_deps`: pre-flight do
    `cstk 00c` estende para command + runtime executavel +
    orchestrator. Antes so checava o `.md` do command — instalacao
    parcial passava silenciosa e quebrava so dentro de uma onda.
  - `global/agents/agente-00c-orchestrator.md`: nova secao "Pre-flight
    da execucao" antes do loop de onda, com Bash check programatico de
    `state-rw.sh`/`state-lock.sh`/`path-guard.sh` (+x). Substitui a
    interpretacao em natural-language que estava produzindo
    diagnosticos hallucinados.

  Regression test em `tests/cstk/test_build-release.sh` garante que o
  profile `sdd` inclui `agente-00c-runtime` permanentemente.

- **Orchestrator (sub-agent) nao pode invocar `ScheduleWakeup` de forma
  sobrevivente**: o thread do sub-agent termina ao retornar o sumario
  para o slash command pai. Qualquer wakeup agendado pelo orchestrator
  firmaria — se firmasse — para contexto ja extinto. O resultado era o
  erro recorrente `Proxima onda agendada: nenhuma (ScheduleWakeup
  indisponivel — operador retoma via agente-00c-resume)`.

  Refactor para o padrao decide-aqui-executa-la:

  - `global/agents/agente-00c-orchestrator.md`: `ScheduleWakeup`
    removido de `allowed-tools`. Step 11 reescrito — orchestrator agora
    DECIDE `delaySeconds` + `reason` e grava o ISO planejado em
    `.ondas[-1].proxima_onda_agendada_para`. Step 13 (sumario)
    formaliza linha `Schedule intent: delaySeconds=N; reason="..."; prompt="..."`
    (ou `Schedule intent: none; motivo=<X>`) que o pai parseia.
  - `global/commands/agente-00c.md` e `global/commands/agente-00c-resume.md`:
    `ScheduleWakeup` adicionado ao `allowed-tools`. Novo step "Schedule
    da proxima onda" parseia a linha do sumario do orchestrator e
    invoca `ScheduleWakeup` no thread do pai. Em caso de falha, limpa
    `.ondas[-1].proxima_onda_agendada_para` via `state-rw.sh set`.

  Comportamento externo: `/agente-00c` e `/agente-00c-resume` agora
  realmente agendam a proxima onda quando o status e `em_andamento` sem
  bloqueios. O sumario ao operador mostra ISO real do wakeup, nao
  intencao do sub-agent.

## [3.5.0] - 2026-05-09

### Added

- **Subcomando `cstk 00c <path>` — bootstrap interativo do agente-00C
  (FASE 12 do `cstk-cli`)**: atalho recomendado para iniciar uma sessao
  do agente-00C. Cria diretorio do projeto-alvo, valida path, coleta
  parametros via prompts (descricao, stack JSON, whitelist de URLs) e
  invoca `claude` ja com `/agente-00c '<args>'` auto-submetido como
  primeiro turno. Elimina friccao de `mkdir`/`cd` + memorizar a sintaxe
  da slash command.

  - **Validacao defensiva** (FR-016b): rejeita path traversal `..`,
    rejeita 14 zonas de sistema (`/`, `/etc`, `/usr`, `/var`, `/bin`,
    `/sbin`, `/boot`, `/proc`, `/sys`, `~/.ssh`, `~/.gnupg`, `~/.aws`,
    `~/.config/claude` + canonicas e resolvidas no macOS); resolve
    symlinks via `realpath -m` (fallback POSIX `cd -P` para BSD).
    `<path>` exato em `$HOME` rejeitado, mas paths INSIDE `$HOME` sao
    permitidos.
  - **TTY-only** (FR-016a): subcomando recusa execucao em pipe/CI;
    `[ -t 0 ] && [ -t 1 ]`. Stderr pode ser redirecionado.
  - **Dir nao-vazio = recusa direta sem prompt** (FR-016b): finalidade
    e atalho para projeto NOVO; mensagem aponta `/agente-00c-resume`
    para retomada.
  - **Lock per-path** (FR-016h, novo): `mkdir <path>/.cstk-00c.lock/`
    atomico antes de qualquer prompt; release via `trap EXIT INT TERM`
    + release explicito antes do `exec claude`. Previne race entre
    duas instancias simultaneas no mesmo `<path>`.
  - **Dep checks** (FR-016d): claude CLI no PATH; `jq` no PATH (teste
    funcional via `jq --version`); `~/.claude/commands/agente-00c.md`
    instalado — ausencia dispara prompt `[Y/n]` para auto-install via
    `cstk install` em foreground (respeita lockfile global de FR-015).
    Falha do nested install propaga exit code + razao.
  - **Sanitizacao** (FR-016g): descricao escapada para shell single-quotes
    (`'` -> `'\''`); stack JSON compactada via `jq -c`; whitelist
    persistida em `<path>/.agente-00c-whitelist.txt` (chmod 600) e
    referenciada via path absoluto em `--whitelist` (evita argv overflow).
  - **Validacao de URL na whitelist**: espelha
    `agente-00c-runtime/scripts/whitelist-validate.sh` rejeitando
    patterns overly-broad (`**` puro, `*://*`, `https://*` sem dominio,
    host vazio, sem scheme http(s), wildcard fora do prefixo
    `*.dominio.tld`).
  - **Dry-run preview obrigatorio** (FR-016e): mostra path final,
    descricao, stack, whitelist count + path, e linha exata da
    `/agente-00c` que sera invocada. Confirmacao final `[Y/n]` (default
    Y); flag `--yes` pula apenas o prompt final + auto-install.
  - **Spawn auto-submit** (FR-016f): `exec claude "$slash_command"`
    passa a slash command como argv[1]; claude processa como primeiro
    turno automatico (sem exigir Enter adicional do operador).

  Implementacao em `cli/lib/00c-bootstrap.sh` (~480 linhas POSIX puro)
  com 16 helpers privados `_00c_*` + entry point publico
  `bootstrap_00c_main`. **Special-case no dispatcher** porque POSIX
  nao permite funcao com nome iniciando em digito (`00c_main` invalido).

  Cobertura de testes: 18 cenarios em `tests/cstk/test_00c-bootstrap.sh`
  com mocks de `claude` (registra argv) e `cstk install` (controlavel).
  Cenarios cobrem path validation, TTY, deps ausentes, prompts (descricao
  9/501 chars, com `$`, com unicode, JSON malformado, URL overly-broad),
  lock pre-existente, dry-run + cancel, happy path com argv correto,
  apostrofo escapado, JSON com aspas duplas internas. Suite total:
  **505 PASS / 0 FAIL**.

### Changed

- **Carve-out 1.1.0 atualizada**: `jq` agora obrigatorio em
  `cli/lib/00c-bootstrap.sh` (era opcional em outros comandos do cstk).
  Justificativa: validacao de stack JSON (FR-016c) + dep transitiva do
  `agente-00c-runtime` que o `cstk 00c` invoca via `/agente-00c` —
  falha cedo em FR-016d e melhor UX que erro tardio dentro da sessao
  do `claude`.

- **`cstk` dispatcher e `cstk --help` atualizados** com nova entrada
  `00c <path>` listando o subcomando entre os comandos validos.

- **README.md secao Agente-00C** documenta `cstk 00c <path>` como o
  caminho preferido para iniciar sessoes do agente-00C, com nota
  apontando `/agente-00c-resume` para retomada de execucoes existentes.

## [3.4.0] - 2026-05-09

### Changed

- **`/agente-00c` faz warm-up de permissoes em batch ANTES de spawnar
  o orquestrador (post-FASE 9 feedback)**: nova passo 0 invoca todas
  as 10 skills da pipeline + 3 agentes custom + ScheduleWakeup + Bash
  helpers + Read/Write em sequencia. Cada invocacao dispara o prompt
  nativo de permissao do Claude Code uma vez, com o operador presente.
  Apos confirmacao, o orquestrador roda autonomamente sem interrupcoes
  (resolve o problema de fluxo travado quando permissoes "lazy" pediam
  aprovacao em ondas posteriores onde o operador nao estava disponivel).
  `/agente-00c-resume` e `/agente-00c-abort` NAO refazem warm-up
  (resume = continuacao, abort = operacao curta com operador
  presente). Orquestrador ganhou secao "Warm-up de permissoes
  (pre-condicao)" documentando o contrato e instruindo deteccao de
  permissao pendente no meio de uma onda como BloqueioHumano.

### Added

- **Validacao end-to-end (parcial) e licoes da implementacao do agente-00C (FASE 9)**:

  - **`scripts/quickstart-shell-sim.sh`**: simula via Bash os 10 cenarios
    do quickstart compondo as primitivas dos 14 scripts do
    `agente-00c-runtime`. NAO invoca o agente Claude — exercita apenas
    composicao shell-level. Resultado: **10/10 PASS** em ~5s. Detecta
    regressao quando um script deixa de compor com outros (gate
    complementar a `tests/run.sh` que testa cada script isoladamente).

  - **`docs/specs/_archived/agente-00c/validation-runs/`** (novo diretorio): registro
    de execucoes do agente-00C. README com template + tipos
    (shell-simulation vs end-to-end-real). Primeiro registro:
    `2026-05-06-end-to-end-shell-simulation.md` (10/10 PASS, SCs
    validaveis em shell-level: SC-001, SC-002, SC-007, SC-008).

  - **`docs/specs/_archived/agente-00c/lessons-from-implementation.md`**: 5 licoes
    concretas da implementacao das 8 fases — bug jq em pipe (drift.sh),
    dupla resolucao de symlinks no macOS (path-guard.sh), "skills
    internas" como padrao (`agente-00c-runtime`), cobertura forçada
    como ROI alto (3 bugs descobertos), estratificacao 3-camadas
    (commands/agents/scripts). Cada licao com proposta concreta de FR
    para skill especifica + avaliacao contra constitution do toolkit
    (nenhuma requer amendment).

  Subtarefas da FASE 9 atendidas autonomamente: 9.1.1-9.1.11 (10
  cenarios shell-simulated + relatorio), 9.2.1-9.2.3 (bump MINOR
  determinado, CHANGELOG/README atualizados), 9.4.1-9.4.3 (licoes da
  implementacao + propostas FR + avaliacao constitution).

  Subtarefas pendentes (exigem operador): 9.2.4 (cstk doctor pos-release
  v3.4.0), 9.3.* (primeira execucao real do agente em projeto-alvo —
  exige 1-3h wallclock + curadoria de relatorio), 9.4.4 (abertura real
  de issues no toolkit — exige autorizacao + execucao com `gh`), 9.4.5
  (atualizar threat-model com threats observados em runtime real).

- **Relatorio e integracao com toolkit do agente-00C (FASE 8)**: 28
  subtarefas implementadas em 3 novos scripts cobrindo geracao de
  relatorio com 6 secoes auditaveis, registro de Sugestoes para skills
  globais e abertura automatica de Issue no toolkit GitHub.

  - `report.sh` (FR-011 + SC-001 + FR-012): subcomandos `generate` e
    `validate`. `generate` renderiza 6 secoes obrigatorias (Resumo
    Executivo com tabela de 15 campos + paragrafo, Linha do Tempo
    com tabela de ondas, Decisoes agrupadas por agente + lista
    detalhada, Bloqueios Humanos divididos em pendentes/respondidos/
    sem, Sugestoes em 3 niveis de severidade, Licoes Aprendidas
    cravado como placeholder em parcial e preenchivel via
    `--licoes-aprendidas` + `--final`) + Apendice A com 5 paths.
    `validate` checa as 6 secoes via `grep -qF` e reporta faltantes.
    Caller deve aplicar `secrets-filter.sh scrub` em pipe (FR-030).

  - `suggestions.sh` (FR-020): subcomandos `register`, `list`,
    `count`, `next-id`, `mark-issue`, `render-md`. Sugestoes vivem
    em DOIS lugares — `state.json .sugestoes[]` (ground truth JSON)
    + agente-00c-suggestions.md (export human-readable regerado a
    cada register/mark-issue). 3 severidades validadas:
    informativa, aviso, impeditiva. Diagnostico exige >=50 chars
    para forçar detalhamento acionavel. `mark-issue` atualiza
    `.issue_aberta` + incrementa `metricas_acumuladas.issues_toolkit_abertas`.

  - `issue.sh` (FR-021): subcomandos `create`, `check-duplicate`,
    `hash`. Excecao escopada ao Principio V — apenas `gh issue
    create --repo JotJunior/cstk`. Hash de 8 chars do
    diagnostico normalizado (lowercase + collapse whitespace + sha256
    + cut) para dedup via `gh issue list --search`. Template do
    `contracts/issue-template.md` aplicado via heredoc (Skill afetada,
    Diagnostico, Reproducao com decisoes recentes, Por que e
    impeditivo, Proposta de correcao, Anexos). Defense in depth:
    `secrets-filter.sh scrub` aplicado 2x (no build do body + antes
    do `gh create`). Labels `agente-00c,bug,skill-global` criadas
    automaticamente se ausentes (`gh label create --force`). Falha
    de `gh create` (sem internet, rate limit) propaga exit 1; corpo
    truncado em ~4000 chars com pointer ao relatorio local. `--dry-run`
    imprime template completo sem chamar `gh`.

  Agente orquestrador atualizado (passo 12 do Loop principal) com
  template operacional completo: pipe de `report.sh generate |
  secrets-filter.sh scrub > <report.md>` + `report.sh validate`,
  fluxo de Sugestao (impeditiva => `issue.sh create`), retentativa
  + bloqueio humano em falha persistente.

  27 cenarios de teste novos em
  `tests/test_{report,suggestions,issue}.sh`. `test_issue.sh` cobre
  apenas dry-run + hash (chamadas reais a `gh` evitadas para nao
  gerar issues em produçao — validacao end-to-end na FASE 9.1.6).

- **Continuacao cross-sessao do agente-00C (FASE 7)**: 20 subtarefas
  cobrindo `ScheduleWakeup` para ondas curtas, `/agente-00c-resume`,
  fallback `/schedule` Routines para pausas longas, e
  `/agente-00c-abort`. Sem novos scripts — todas as primitivas
  necessarias ja existem nas FASES 2-6 (state-rw, state-validate,
  state-lock, bloqueios, sanitize, secrets-filter, state-ondas).

  - **`global/agents/agente-00c-orchestrator.md`** — passo 11 expandido:
    `ScheduleWakeup` invocado APENAS para ondas nao-terminais sem
    bloqueios pendentes; tabela de calibracao de `delaySeconds`
    respeitando cache Anthropic (5min TTL): 60-270s para continuacao
    normal, 1200-1800s apos threshold proxy. Sentinela
    `<<autonomous-loop-dynamic>>` documentada. Reason no formato
    `agente-00c onda <NNN+1> apos <motivo>`. Passo 13 cravou formato do
    sumario retornado ao operador.

  - **`global/agents/agente-00c-orchestrator.md`** — nova secao "Pausas
    longas e fallback `/schedule` Routines": template completo de
    routine `/schedule criar "..." cron="..." prompt="/agente-00c-resume
    --projeto-alvo-path <PAP>"`; orientacao para incluir no relatorio
    parcial quando `aguardando_humano` + sinais de inatividade;
    explicito "NAO criar routine automaticamente" (operador escolhe
    cron especifico).

  - **`global/commands/agente-00c-resume.md`** — substituido o esqueleto
    da FASE 1 por fluxo operacional de 8 passos: parse de args, lock
    acquire, validate + sha256-verify, branch por status (terminal /
    em_andamento / aguardando_humano), apply de `--resposta-bloqueio`
    com sanitizacao via `sanitize.sh limit-length --max 2000`, spawn
    do orquestrador com prompt indicando "CONTINUACAO de execucao
    existente" + `retomada_motivo`, lock release + sumario.

  - **`global/commands/agente-00c-abort.md`** — substituido o esqueleto
    por fluxo operacional de 8 passos: parse, validacao com fail-soft
    para schema invalido (abort PROCEDE — pode ser o motivo do abort),
    idempotencia explicita (status terminal = no-op), atualizacao via
    `state-rw.sh set` (backup automatico), stub minimal de relatorio
    com `secrets-filter.sh scrub` aplicado, commit local via
    `state-ondas.sh git-commit` (fail-soft se nao e repo git, NUNCA
    push), sumario com hash do commit.

  - **`README.md`** — limitacao "Schedule mínimo de 5 min via /loop"
    atualizada para refletir clamp [60, 3600s] do `ScheduleWakeup` +
    fallback `/schedule` Routines.

- **Seguranca do agente-00C (FASE 6 — todas as 9 sub-features sao [C])**:
  56 subtarefas implementadas em 5 scripts focados no
  `agente-00c-runtime`, cobrindo 8 FRs criticos (FR-017, FR-018, FR-024,
  FR-025, FR-026, FR-027, FR-028, FR-029, FR-030, FR-031) e 5 threats
  (T1, T2, T3, T4, T5).

  - `path-guard.sh` (FR-024 + FR-017): subcomandos `validate-target`,
    `check-write`, `resolve`. Resolve symlinks via `realpath`/`readlink -f`
    com fallback portavel para paths inexistentes. Lista de zonas
    proibidas cobre 20+ paths incluindo formas canonica (`/etc`) e
    resolvida no macOS (`/private/etc`); explicitamente NAO bloqueia
    `/var/folders` (mktemp). Resolve TAMBEM cada zona antes de comparar
    (defesa T2 contra symlinks adversariais que apontam para zona
    proibida via `~`).

  - `bash-guard.sh` (FR-018 + FR-028 + SC-008): subcomandos
    `check-blocklist`, `check-whitelist`, `check`. Blocklist: sudo,
    package managers (npm/pnpm/yarn/pip/gem/brew/go install/cargo
    install) sem prefixo `docker exec/run`, `git push` (qualquer
    remote), kubectl mutativo, terraform apply/destroy, aws cli
    mutativo, gcloud deploy, docker push, docker-compose push, helm
    install/upgrade/uninstall. Whitelist: detecta network calls
    (curl/wget/gh api,issue,pr,repo,browse/git fetch,pull,clone),
    extrai URL (incluindo via `--repo OWNER/NAME` para gh) e checa
    contra whitelist; converte glob simples (`**` -> `.*`, `*` ->
    `[^/]*`) em regex. Excecao escopada: `gh issue create --repo
    JotJunior/cstk` bypass (FR-021).

  - `secrets-filter.sh` (FR-030): subcomandos `scrub`, `check`. Filtros
    em ordem (especificos primeiro para preservar tipo): AWS keys
    (`AKIA[A-Z0-9]{16,}`), Bearer tokens, basic auth em URLs, tokens
    com palavra-chave proxima (token/key/secret/password/pwd/auth/
    api_key/access_key precedendo valor 20+ chars), valores de chaves
    do `.env` (carregado via `--env-file`, valores < 8 chars
    ignorados). `[REDACTED]`, `[REDACTED-AWS-KEY]` e `[REDACTED-ENV]`
    distinguem tipo. Hashes git e UUIDs sem palavra-chave proxima NAO
    sao filtrados (anti-falso-positivo).

  - `sanitize.sh` (FR-025): subcomandos `limit-length`, `check-length`,
    `escape-commit-msg`, `escape-issue-body`, `escape-path`. Defaults
    cobrem `descricao_curta` (max 500 chars). `escape-commit-msg`
    remove newlines/tabs/dollars/backticks/quotes + limita 100 chars.
    `escape-issue-body` preserva newlines (markdown), remove `$(...)`
    e backticks. `escape-path` remove path traversal `..` + chars
    nao-`[A-Za-z0-9._-]` + limita 64 chars.

  - `whitelist-validate.sh` (FR-031): subcomandos `check`, `list`.
    Rejeita patterns "overly broad": `**` puro sem dominio, `*://*`
    (scheme com glob), `https://*` sem dominio, host vazio, sem
    scheme, wildcard fora do padrao prefixo `*.dominio.tld`.
    Diagnostico inclui numero da linha + motivo + conteudo.

  Agente orquestrador (`global/agents/agente-00c-orchestrator.md`)
  atualizado com tabela de primitivas estendida (5 novos scripts) +
  secao "Defesa em profundidade" reescrita listando os 7 mecanismos
  (bash-guard, path-guard, sanitize, secrets-filter, whitelist-validate,
  sha256-verify, goal alignment) com instrucoes operacionais explicitas
  para o LLM (quando invocar, qual subcomando, semantica de exit code).

  62 cenarios de teste novos em
  `tests/test_{path-guard,bash-guard,secrets-filter,sanitize,whitelist-validate}.sh`.
  Inclui casos adversariais: symlink que aponta para `~/.ssh`, comando
  Bash com `sudo`/`git push`/`docker push`/`kubectl apply`, payload com
  AWS key/Bearer/basic auth/.env values, whitelist com `**`/`*://*`/etc.

- **Autonomia controlada do agente-00C (FASE 5)**: 5 novos scripts em
  `global/skills/agente-00c-runtime/scripts/` cobrem os 5 mecanismos de
  aborto graceful que mantem o orquestrador dentro do orcamento e do
  escopo declarado (Principio IV — Autonomia Limitada com Aborto).

  - `budget.sh`: proxies de orcamento de sessao (FR-009, sem signal
    nativo de tokens). 3 dimensoes: tool_calls da onda (default 80),
    wallclock (default 5400s = 90min) e tamanho de state.json (default
    1MB). `check` exit 1 quando QUALQUER threshold dispara, com TSV
    `TIPO\tCURRENT\tTHRESHOLD` em stdout. Wallclock usa fallback portavel
    BSD/GNU para `date -d` vs `date -j -f`. State size via `stat -f %z`
    (BSD) / `stat -c %s` (GNU) / `wc -c` (fallback).

  - `cycles.sh`: limite de ciclos por etapa (FR-014.a — `loop_em_etapa`).
    `tick` incrementa contador; `--progress-made` zera (orquestrador
    decide quando 1 dos 4 indicadores de FR-014 aconteceu). `reset`
    explicito ao avancar de etapa (separacao de responsabilidades — nao
    infere mudanca via `.etapa_corrente`). Exit 3 em > 5 ciclos.

  - `circular.sh`: deteccao de movimento circular (FR-014.b). `push`
    armazena `{problema_hash, solucao_hash, timestamp}` em buffer FIFO
    de capacidade 6. Normalizacao: lowercase + nao-alfanumerico->space +
    20 primeiras palavras. `detect` exit 3 quando mesmo problema_hash
    aparece >=3 vezes (cobre o padrao "P=A,S=X / P=B,S=Y / P=A,S=Z /
    P=B,S=Y / P=A,S=X" do exemplo da spec).

  - `drift.sh`: drift detection / goal alignment (FR-027, threat T1).
    `init` grava 3..7 aspectos-chave (cravado pos-primeira-onda — recusa
    sobrescrever). `check` itera ondas do final para o inicio, conta
    consecutivas sem decisao mencionando aspecto (case-insensitive
    substring nos campos contexto/escolha/justificativa de cada
    decisao). Warn em 3 ondas (stderr, exit 0); abort em 5 (exit 3,
    motivo `desvio_de_finalidade`).

  - `retro.sh`: limite de retro-execucoes (FR-006). `check` valida
    `consumed < max` (default 2). `consume` exit 3 SEM mutar estado se
    incremento excederia max (defesa em profundidade — testado com
    snapshot before/after). Orquestrador converte 3a tentativa em
    BloqueioHumano via `bloqueios.sh register`.

  37 cenarios de teste em `tests/test_{budget,cycles,circular,drift,retro}.sh`.

  Agente orquestrador (`global/agents/agente-00c-orchestrator.md`)
  atualizado: tabela de primitivas inclui os 5 novos scripts; passos 7
  e 8 do Loop principal de uma onda referenciam cada gatilho de aborto
  com semantica explicita (motivo, exit code, acao do orquestrador).

- **Padrao clarify de dois atores (agente-00C FASE 4)**: implementacao
  do mecanismo de "Pause-or-Decide" (Principio II da feature), com
  mediacao orquestrada entre clarify-asker (gera 1-5 perguntas via skill
  clarify) e clarify-answerer (decide via heuristica de score 0..3).

  - `global/agents/agente-00c-clarify-asker.md`: prompt operacional
    completo. Inputs (`spec_path`, `briefing_path`, `etapa_corrente`,
    `decisoes_anteriores`, `quantidade_max_perguntas`); fluxo (Read +
    Skill clarify + filtro de redundantes); formato JSON cravado com
    `Q1..QN` + `default_sugerido` opcional; saida vazia `{ "perguntas":
    [] }` quando nao ha clarificacao pendente. Tools restritas a Skill+Read
    (sem Agent — bisneto nao recursiona).

  - `global/agents/agente-00c-clarify-answerer.md`: heuristica de score
    documentada (3 fontes: briefing, constitutions toolkit+feature,
    stack-sugerida). Tabela de decisao (>=2 decide, ==1 decide so se
    outras violarem constitution, ==0 pause-humano). Tie-breaker em 4
    niveis. Formato JSON com `pause_humano: bool` e
    `contexto_para_humano` quando aplicavel. Tools restritas a Read+Bash
    (Bash apenas para `date`).

  - `global/agents/agente-00c-orchestrator.md`: passo 5 do Loop
    principal expandido com fluxo de mediacao em 7 sub-passos (a-g):
    pre-flight via spawn-tracker, spawn asker, spawn answerer (irmaos),
    aplicar respostas validas como Decisao via state-decisions.sh,
    converter score 0 em BloqueioHumano via bloqueios.sh, fim de onda
    gracioso quando ha pendentes.

  - **Novo script** `global/skills/agente-00c-runtime/scripts/bloqueios.sh`:
    ciclo de vida de BloqueioHumano (FR-015, FR-016). 6 subcomandos:
    `register` (gera `block-NNN` sequencial; valida FK para Decisao
    existente; valida `pergunta >= 20 chars`; atualiza
    `.execucao.status = "aguardando_humano"` e
    `.metricas_acumuladas.bloqueios_humanos_total`); `respond` (marca
    `respondido` + grava `resposta_humana` + `respondido_em`; volta
    `.execucao.status = "em_andamento"` SO quando todos os bloqueios
    pendentes foram respondidos); `list` (TSV com filtro opcional por
    status); `count` (com `--pending-only`); `next-id`; `get`
    (JSON do bloqueio).

  14 cenarios de teste em `tests/test_bloqueios.sh` cobrem o lifecycle
  completo (register -> respond), FK violation, validacao de pergunta
  curta, status transitions com bloqueios multiplos, idempotencia.

- **Orquestrador raiz do agente-00C (FASE 3)**: 4 novos scripts em
  `global/skills/agente-00c-runtime/scripts/` cobrem state machine,
  decisoes auditaveis, tracking de subagentes e ciclo de vida de ondas.

  - `pipeline.sh`: 5 subcomandos. `stages` imprime as 10 etapas
    canonicas (briefing → constitution → specify → clarify → plan →
    checklist → create-tasks → execute-task → review-task →
    review-features). `next-stage`/`prev-stage` para avanco linear ou
    retro-execucao. `detect-completion` mapeia 7 etapas para artefatos
    esperados em `docs/specs/<feature>/`. `skill-conflict` detecta
    skill em local (`<projeto>/.claude/skills/`) + global
    (`~/.claude/skills/`) com 4 status (conflict/only-local/only-global/
    not-found); regra: local vence.
  - `state-decisions.sh`: registro auditavel (Principio I —
    Auditabilidade Total). `register` valida 5 campos obrigatorios
    (contexto>=20, opcoes_consideradas>=1, escolha, justificativa>=20,
    agente); falha = exit 1 com `violacao Principio I`. Ids `dec-NNN`
    sequenciais; linka a `onda_id` corrente; `--score` 0..3 para
    decisoes do clarify-answerer (FR-015). Atualiza
    `metricas_acumuladas.decisoes_total`. Subcomandos `count`, `list`,
    `next-id` para introspeccao.
  - `spawn-tracker.sh`: enforce FR-013 (max 3 niveis). `enter` valida
    `(current+1) <= 3` ANTES de qualquer escrita; falha = exit 3 SEM
    modificar estado. Atualiza `profundidade_max_atingida` e
    `subagentes_spawned`. `leave` decrementa (idempotente em min 1).
    `check` exposto para validacao read-only. Defesa em profundidade:
    agentes `agente-00c-clarify-asker` e `clarify-answerer` NAO
    declaram tool Agent.
  - `state-ondas.sh`: ciclo de vida de Ondas. `start` cria nova `onda-NNN`
    + reseta tool_calls/inicio_onda_corrente. `end` valida 1 dos 5
    motivos validos (etapa_concluida_avancando, threshold_proxy_atingido,
    bloqueio_humano, aborto, concluido), calcula wallclock (fallback
    portavel GNU `date -d` -> BSD `date -j -f`) e atualiza
    metricas_acumuladas. `tool-call-tick` para incrementar contador
    (backup so a cada 10 ticks p/ nao explodir state-history/).
    `git-commit --motivo MOTIVO` faz commit local no projeto-alvo
    (`chore(agente-00c): <onda-id> - <motivo>`); NUNCA `git push`
    (Principio V — Blast Radius Confinado).

  46 cenarios de teste em `tests/test_{pipeline,state-decisions,spawn-tracker,state-ondas}.sh`.

  Agente orquestrador (`global/agents/agente-00c-orchestrator.md`)
  atualizado com instrucoes operacionais detalhadas (13 passos do loop
  principal de uma onda) referenciando estas primitivas.

- **Skill interna `agente-00c-runtime` (agente-00C FASE 2)**: biblioteca
  POSIX consumida pelos agentes custom do agente-00C. NAO e
  user-invocavel — empacota helpers de estado, validacao e lock para a
  pipeline. Distribuida via `cstk install` (catalog/skills/) e instalada
  em `~/.claude/skills/agente-00c-runtime/`. Conteudo:

  - `scripts/state-rw.sh`: subcomandos `init`, `read`, `write`, `get`,
    `set`, `sha256-update`, `sha256-verify`, `path-check`. Implementa
    schema state.json v1.0.0, backups automaticos por onda em
    `state-history/`, integridade SHA-256 (FR-029), atomic write
    via mktemp+mv, write-probe para detectar permissao negada, captura
    de I/O errors (disco cheio).
  - `scripts/state-validate.sh`: validador FR-008 read-only com 10
    checagens (schema_version, 14 campos obrigatorios, 4 invariantes
    numericas, status x terminada_em, 5 campos de Decisao, integridade
    de FK BloqueioHumano -> Decisao, whitelist nao-vazia). Sem
    auto-correcao (Principio III).
  - `scripts/state-lock.sh`: subcomandos `acquire`, `release`, `check`,
    `check-execution-busy`. Lock via `mkdir` atomico em
    `<state-dir>/.lock/`; locks independentes por projeto-alvo
    (permite execucoes simultaneas em projetos distintos). TOCTOU
    residual (CHK072) documentado.

  Dependencia: `jq` (carve-out 1.1.0 da constitution para JSON
  estruturado). 36 cenarios de teste em `tests/test_state-{rw,validate,lock}.sh`.

- **`cstk install` distribui `commands/` e `agents/` (agente-00C FASE 1.2)**:
  o tarball de release agora inclui `catalog/commands/` e `catalog/agents/`
  (espelhos de `global/commands/` e `global/agents/`), e o `cstk install`
  copia esses `.md` soltos para `~/.claude/commands/` e `~/.claude/agents/`
  (respectivamente `./.claude/commands/` e `./.claude/agents/` em
  `--scope project`). Cada kind tem seu proprio manifest dedicado
  (`<dest>/.cstk-manifest`) com schema identico ao de skills.

  Comportamento: instalacao sempre processa TODOS os `.md` (sem filtro de
  profile — sao infraestrutura, nao skills); re-install vira "updated";
  arquivo pre-existente sem entry no manifest e PRESERVADO como third-party
  (FR-007). Tarballs historicos sem `catalog/commands/` ou
  `catalog/agents/` continuam validos — ambos os campos sao opcionais.

- **`cstk doctor` varre os 3 kinds (skills, commands, agents)**: drift em
  commands/agents (EDITED, MISSING, ORPHAN) e reportado com prefixo de
  kind (ex: `[EDITED]   commands/agente-00c`); skills continuam exibidas
  sem prefixo (compatibilidade backward). `--fix` remove entries MISSING
  do manifest correto por kind.

- **Esqueleto do agente-00C** em `global/commands/` (3 slash commands:
  `/agente-00c`, `/agente-00c-abort`, `/agente-00c-resume`) e
  `global/agents/` (3 agentes custom: orchestrator, clarify-asker,
  clarify-answerer). Esqueleto apenas — implementacao operacional ocorre
  ao longo das Fases 2-9 do backlog em
  `docs/specs/_archived/agente-00c/tasks.md`.

### Changed

- `manifest_default_path` aceita argumento opcional `kind` (default
  `skills` — backward compatible). Uso: `manifest_default_path global commands`.
- `hash.sh` exporta `hash_file <arquivo>` (wrapper sobre `sha256_file`)
  para cobrir artefatos single-file (commands/agents). `hash_dir`
  inalterado.

## [3.3.0] - 2026-05-05

### Added

- **Skill `review-features`**: relatorio comparativo de TODAS as features
  do projeto (cross-feature), complementar a `review-task` (que olha UMA
  feature). Saida: tabela com nome, descricao, % concluida, criticidade
  pendente e sugestao de acao por feature (`ARQUIVAR` / `ABANDONAR` /
  `PRIORIZAR` / `CONTINUAR` / `INDEFINIDO`).

  Heuristica deterministica:
  - `ARQUIVAR`: feature 100% concluida
  - `ABANDONAR`: 0% concluida e sem modificacao ha mais de 90 dias
  - `PRIORIZAR`: tem subtasks `[C]` pendentes e menos de 50% concluida
  - `CONTINUAR`: caso geral em andamento
  - `INDEFINIDO`: tasks.md vazio

  Acompanha script POSIX `scripts/aggregate.sh` (saida markdown ou
  JSON-lines via `--json`) com 16 cenarios de teste em
  `tests/test_aggregate.sh`. A skill e read-only — sugestao e recomendacao,
  nunca executa arquivar/deletar sem confirmacao do usuario.

## [3.2.3] - 2026-04-27

### Changed

- **`cstk install --help` agora lista os profiles disponiveis** (`sdd`,
  `complementary`, `all`) com o conteudo de cada um e marca `sdd` como
  default. Antes, o usuario via apenas "Default: sdd" e nao tinha como
  descobrir que existiam outros profiles nem o que cada um continha — a
  unica fonte era `scripts/profiles.txt.in` no repo, fora do alcance de
  quem instalou via tarball.

  Reportado por usuario: apos `cstk install` (default `sdd`), faltavam
  skills complementares (advisor, bugfix, owasp-security, etc.) e nao
  havia pista no help de como instala-las. Solucao: profile
  `complementary` instala as 9 skills de uso pontual; profile `all`
  instala tudo. Exemplos no help cobrem os 3 profiles + cherry-pick.

  Test atualizado: `scenario_install_help_exit_zero` verifica que os
  tres nomes de profile aparecem na saida.

## [3.2.2] - 2026-04-27

### Fixed

- **`cstk install` e `cstk update` sem `--from` agora consultam a API
  GitHub** para descobrir a ultima release, em vez de abortar com
  "vem na FASE 3.2 (bootstrap)" — mensagem misleading que sobreviveu
  a entrega da FASE 3.2 (que entregou apenas o bootstrap standalone,
  nao a resolucao no comando `cstk install`).

  Comportamento novo:
  - `--from URL` (explicit)             → usa a URL fornecida
  - `$CSTK_RELEASE_URL` (env)           → usa a URL do env
  - **(novo)** sem nada acima           → GitHub API /releases/latest

  Honra `$CSTK_REPO` para forks (default `JotJunior/cstk`).
  Mesmo padrao ja em uso por `cstk self-update` desde FASE 5.

  Reportado por usuario: `cstk install` apos bootstrap retornava
  "[error] install: --from URL ausente e \$CSTK_RELEASE_URL nao setado"
  — quebrava o fluxo "instalar via one-liner depois `cstk install`"
  documentado no README.

  Test atualizado: `scenario_install_sem_from_e_sem_env_consulta_api`
  usa `CSTK_REPO=invalid/nonexistent` para forcar 404 da API e validar
  que o erro reportado e "falha ao consultar" (em vez de mensagem
  antiga sobre CSTK_RELEASE_URL nao setado).

## [3.2.1] - 2026-04-27

### Fixed

- **Bootstrap one-liner (`cli/install.sh`) e `cstk self-update` baixavam
  URL com 404.** A construcao da URL do tarball usava o tag completo
  (`cstk-v3.2.0.tar.gz`), mas `scripts/build-release.sh` strip o prefixo
  `v` ao gerar o asset (`cstk-3.2.0.tar.gz`). Match falhava com 404.

  Fix: ambos `cli/install.sh` e `cli/lib/self-update.sh` agora computam
  `TAG_BARE=${TAG#v}` e usam essa variante ao construir o filename do
  asset, mantendo o tag original (com `v`) no path do release. Comporta-
  mento alinhado com `build-release.sh`.

  **Impacto**: `releases/latest/download/install.sh` em v3.2.0 esta
  quebrado — usuarios precisam usar v3.2.1 (que fixa o asset URL ao
  baixar). v3.2.0 nao foi removida; tag continua presente para
  rastreabilidade do incidente.

  Descoberto por usuario reportando `curl: (22) ... 404` ao executar o
  one-liner publicado no README.

## [3.2.0] - 2026-04-26

### Added

- **`cstk` CLI (POSIX shell)** — toolkit de instalação, atualização e
  auditoria de skills. Substitui o `cp -r` manual documentado em
  `CLAUDE.md` por um fluxo rastreável: manifest por escopo (versão +
  `source_sha256` + ISO timestamp), lock concorrente via `mkdir`,
  verificação SHA-256 obrigatória em todo download (FR-010a),
  preservação de skills de terceiros (FR-007), políticas explícitas de
  conflito em update (`--force` / `--keep`, exit 4 quando edit local
  detectado sem flag — FR-008).

  **Comandos**: `install`, `update`, `self-update`, `list`, `doctor`.

  **Profiles**: `sdd` (default — pipeline SDD com 10 skills),
  `complementary` (9 skills independentes), `all` (todos os 35 skills),
  `language-go`, `language-dotnet`. Cherry-pick por nome também
  suportado; modo interativo via `--interactive` (seletor numerado em
  TTY).

  **Escopos**: `--scope global` (`~/.claude/skills/`, default) e
  `--scope project` (`./.claude/skills/`). Hooks de `language-*` são
  instalados APENAS em escopo de projeto (FR-009c) com merge automático
  de `settings.json` quando `jq` disponível, ou paste-block instrucional
  quando ausente (FR-009d).

  **Self-update atômico** (FR-006): par `bin + lib` tratado como unidade
  indivisível via stage-and-rename coordenado + boot-check de versão
  embutida vs versão da lib. Nunca toca o manifest de skills (FR-006a;
  verificável: mtime do `.cstk-manifest` preservado).

  **Pipeline de release** em `.github/workflows/release.yml` —
  triggered por `push tag v*`, valida testes (`tests/run.sh` + cstk
  suite), gera tarball determinístico via `scripts/build-release.sh`
  e publica via `gh release create` com `cstk-X.Y.Z.tar.gz`,
  `.sha256` e `install.sh` (asset standalone para o one-liner
  `curl <url> | sh`).

  **Observabilidade**: `cstk list` (TSV/pretty) + `cstk doctor`
  (4 estados de drift: OK, EDITED, MISSING, ORPHAN — SC-007).

  **Determinismo do tarball** (`scripts/build-release.sh`): mtime
  normalizado, `gzip -n`, ordenação `LC_ALL=C sort`, detecção
  GNU-vs-BSD tar para paths portáveis. Verificado: 2 builds
  consecutivos produzem o mesmo SHA-256.

  **Cobertura de testes**: 242 cenários (`tests/run.sh` global), zero
  falhas. Gap real único (Scenario 13 SC-003 byte-a-byte) coberto por
  `tests/cstk/test_quickstart-e2e.sh`.

  Spec completa em [`docs/specs/cstk-cli/`](docs/specs/_archived/cstk-cli/);
  documentação user-facing em [`README.md`](./README.md) §Instalação.

### Governance

- **Constitution 1.0.0 → 1.1.0 (MINOR amendment)**: nova subseção "Optional
  dependencies with graceful fallback" sob Princípio II disciplinando deps
  não-POSIX em três condições cumulativas (uso opcional com fallback
  verificável, confinamento em único arquivo, declaração explícita na feature).
  Nota complementar no Decision Framework item 4 reconhece subseções de
  carve-out como mecanismo válido quando precedidas por amendment MINOR.
  Não afrouxa Princípio II — Bash-isms seguem proibidos, `ripgrep`/`fd`/`bats`
  permanecem banidos mesmo como opcionais, deps obrigatórias continuam vetadas.
  Primeiro caso concreto sob a nova regra: `jq` opcional em `cli/lib/hooks.sh`
  da feature `cstk-cli`. Ver `docs/specs/constitution-amend-optional-deps/`
  para histórico completo de raciocínio.

## [3.1.1] - 2026-04-20

Versão PATCH — correção de bug latente em `validate.sh` análogo ao
histórico de `metrics.sh` (commit `ead1b68`).

### Fixed

- **`validate.sh` deixa de poluir stderr com `integer expression expected`.**
  As linhas 244–245 continham o mesmo padrão defeituoso `grep -c ... || printf '0'`
  que quebrou `metrics.sh`: em no-match, `grep -c` imprime `"0"` e sai com
  exit 1, disparando o fallback que concatena outro `"0"` — resultado
  `"0\n0"` quebra as comparações aritméticas subsequentes. Fix aplica o
  padrão seguro `VAR=$(grep -c ...) || VAR=0`.
- **Bug latente adicional revelado**: a aritmética corrompida fazia com
  que os três `if` do bloco "Próximos Passos" (`Corrigir N ERRO(s)`,
  `N AVISO(s)`, `Nenhuma ação necessária`) falhassem silenciosamente em
  docs válidos. Com o fix, a mensagem de sucesso `- Nenhuma acao
  necessaria. Documentacao renderiza corretamente.` volta a aparecer
  quando aplicável.
- Tabela Resumo do stdout deixa de renderizar `| X | 0\n0 |` em duas
  linhas quando algum contador é zero — agora sempre em linha única
  `| X | 0 |`.

### Added

- **`tests/test_validate.sh :: scenario_stderr_limpo_em_docs_validos`**:
  regressão dedicada que captura stderr ao rodar `validate.sh` contra
  `fixtures/docs-site/valid/` e falha se contiver `"integer expression
  expected"` ou `"[: "`. Protege contra o retorno do bug histórico.
- **Assertion adicional em `scenario_docs_validos`**: trava como
  invariant a linha "Nenhuma acao necessaria" que agora aparece em docs
  válidos.
- Feature SDD completa em `docs/specs/fix-validate-stderr-noise/`:
  spec + plan + research + quickstart + tasks + checklists/requirements
  (29 subtarefas, 100% concluídas).

### Contract preserved

- Exit codes de `validate.sh` inalterados (0 em sucesso, 1 em ERROs).
- Estrutura do stdout (seções, colunas, severidades) inalterada.
- Apenas valores numéricos corrigidos onde estavam corrompidos, e
  stderr limpo. Nenhum teste existente em `test_validate.sh` quebrou.

## [3.1.0] - 2026-04-20

Versão MINOR — adição de suíte automatizada de testes para os scripts
POSIX distribuídos em `global/skills/**/scripts/`.

### Added

- **Suite automatizada de testes em `tests/`** cobrindo os 5 scripts
  shell do toolkit (`metrics.sh`, `next-task-id.sh`, `next-uc-id.sh`,
  `scaffold.sh`, `validate.sh`). Entry point único `tests/run.sh` executa
  44 scenarios em 3–4 segundos e reporta status trichotômico
  PASS / FAIL / ERROR no formato TAP.

- **Harness POSIX puro** em `tests/lib/harness.sh` com gestão isolada
  por `mktemp -d` + `trap EXIT/INT/TERM`, e os helpers `assert_exit`,
  `assert_stdout_contains`, `assert_stderr_contains`, `assert_stdout_match`,
  `assert_no_side_effect`, `fixture` e `run_all_scenarios`. Zero
  Bash-isms; zero dependências além das ferramentas POSIX canônicas.

- **Regressão dedicada do bug histórico de `metrics.sh`**
  (`scenario_regressao_bug_grep_c_sem_matches`) protegendo contra o
  retorno do padrão defeituoso `grep -c ... || printf '0'` que
  concatenava `"0\n0"` e quebrava expressões aritméticas. Validado
  revertendo o fix temporariamente durante a entrega: a suíte detectou
  3 FAILs incluindo o dedicado.

- **Modos do runner**: `--list` (lista scenarios sem executar),
  `--check-coverage` (detecta scripts sem teste e testes sem script;
  exit 1 em órfão), filtragem por `PATTERN` posicional, `--help`.

- **Governança de cobertura (FR-009 da spec)**: no modo normal, órfãos
  aparecem como warning (`ORPHANS: N` + bloco `# WARN:`) sem bloquear;
  no modo `--check-coverage`, órfãos fazem exit 1. Convenção estrita
  `tests/test_<nome>.sh` para cada `global/skills/<skill>/scripts/<nome>.sh`.

- **`tests/README.md`** com quickstart, arquitetura, formato TAP, exit
  codes, contrato do harness (tabelas de helpers) e guia para adicionar
  teste ao script novo.

- **Spec completa em `docs/specs/shell-scripts-tests/`**: `spec.md` +
  `plan.md` + `research.md` + `data-model.md` + `contracts/runner-cli.md`
  + `quickstart.md` + `checklists/requirements.md` + `tasks.md`. Feature
  entregue em 5 fases, 113 subtarefas, 100% concluídas.

### Known issue (fora do escopo desta release)

- `validate.sh` (linhas 273–284) contém o mesmo padrão
  `grep -c || printf '0'` do bug histórico de `metrics.sh`. Afeta
  apenas stderr (não exit code nem stdout). Registrado em
  `docs/specs/shell-scripts-tests/tasks.md` §FASE 2. Candidato para
  nova feature em ciclo SDD separado.

## [3.0.0] - 2026-04-20

Versão MAJOR devido a remoção de asset distribuído (contrato de instalação
muda — usuários que faziam `cp -r global/insights/` precisam migrar).

### Removed (BREAKING)

- **Diretório `global/insights/` removido do repositório.** O arquivo
  `usage-insights.md` que vivia ali era uma curadoria específica de sessões
  de um usuário (Go + TypeScript + PostgreSQL multi-serviço), não um playbook
  genérico. Distribuí-lo como parte do toolkit confundia quem clonava: o
  conteúdo era tratado como autoritativo quando era apenas o snapshot de um
  contexto.

  **Como fica agora**:

  - A skill `apply-insights` continua funcionando — ela sempre leu de
    `~/.claude/insights/usage-insights.md` (espaço do usuário), nunca de
    `global/insights/` diretamente.
  - Se o arquivo `~/.claude/insights/usage-insights.md` existir, a skill o
    usa. Caso contrário, cai em best-practices genéricas (comportamento
    já documentado no SKILL.md).
  - O modelo recomendado agora: gerar o arquivo via a slash command nativa
    `/insights` do Claude Code (que analisa suas sessões reais) ou curá-lo
    manualmente. Cada usuário mantém o seu próprio.

  **Impacto para consumidores**:

  - O comando `cp -r global/insights/ ~/.claude/insights/` (documentado no
    README) não existe mais — o diretório-fonte foi removido.
  - Quem já tinha copiado o arquivo para `~/.claude/insights/` mantém a
    cópia local intocada.
  - README atualizado: seção "Insights de Uso" reescrita para refletir o
    modelo por-usuário; diagrama de estrutura e bloco de instalação
    limpos.
  - CLAUDE.md atualizado: seção "Renomeando uma skill" não referencia mais
    `global/insights/`.

### Migration

1. Se você dependia do arquivo distribuído:

   ```bash
   # O arquivo pode continuar no seu ~/.claude/insights/ se você já o copiou
   ls ~/.claude/insights/usage-insights.md

   # Caso contrário, gere o seu via o /insights nativo do Claude Code,
   # ou mantenha um playbook curado manualmente neste caminho
   ```

2. Se você referenciava `global/insights/` em scripts ou docs próprios,
   remover a referência — o caminho não resolve mais.

## [2.0.0] - 2026-04-19

Versão MAJOR devido a rename de skill user-visível (identificador de invocação
é contrato público).

### Changed (BREAKING)

- **Skill `insights` renomeada para `apply-insights`** — o Claude Code tem uma
  slash command nativa `/insights` (analisa suas sessões de uso) que colidia
  no namespace de autocomplete com a nossa skill homônima. As duas
  coexistiam sem uma sobrescrever a outra, mas a ambiguidade gerava atrito:
  - usuários precisavam selecionar a correta a cada invocação
  - documentação que referenciasse `/insights` ficava ambígua
  - hooks que tentassem invocar por string tinham comportamento indefinido

  Rename para `apply-insights` deixa claro que a função é **prescritiva**
  (aplicar um playbook ao projeto) — distinta da nativa, que é
  **introspectiva** (analisar sessões). A description da skill agora explicita
  essa diferença para o modelo.

  **Impacto para consumidores**:
  - Invocações via `/insights` agora rodam a skill nativa do Claude Code
  - Para a função antiga, usar `/apply-insights`
  - Arquivos CLAUDE.md / documentação que referenciavam `/insights` precisam
    ser atualizados

### Migration

1. Se o seu projeto tem instalação local: `.claude/skills/insights/` →
   `.claude/skills/apply-insights/`
2. Atualizar triggers em CLAUDE.md, memórias, hooks, scripts
3. Nova invocação: `/apply-insights` (ou qualquer dos triggers em português
   como "aplicar insights", "aplicar playbook", "melhorar claude.md")

## [1.1.0] - 2026-04-19

Refatoração ampla das 18 skills globais aplicando os princípios do artigo
["Skills no Claude Code: O Guia Definitivo"](./docs/artigo.md) e adicionando
1 nova skill. Todas as mudanças são backward-compatible na invocação pelo
nome — skills continuam respondendo aos mesmos triggers e argumentos.

### Added

- **Nova skill `validate-docs-rendered`** (categoria "Verificação de Produto"
  do artigo) — valida que a documentação Markdown realmente renderiza
  corretamente: diagramas Mermaid parseáveis, links internos sem 404,
  frontmatter YAML consistente, tabelas bem formadas, code blocks com
  linguagem declarada. Script POSIX `scripts/validate.sh` roda 5 checagens
  com exit code para uso em CI/hooks.

- **Seções `Gotchas` em todas as 18 skills preexistentes** — documentando
  armadilhas recorrentes e erros típicos. Segue a recomendação do artigo de
  que "o conteúdo mais valioso de uma skill é a seção de gotchas".

- **Scripts POSIX reutilizáveis em 4 skills**:
  - `initialize-docs/scripts/scaffold.sh` — cria estrutura 01-09 com READMEs
    template, idempotente, suporta `--dry-run`, `--force`, `--dir=PATH`
  - `create-use-case/scripts/next-uc-id.sh` — calcula próximo `UC-{DOMINIO}-NNN`
    disponível; suporta `--list` para auditar domínios existentes
  - `create-tasks/scripts/next-task-id.sh` — calcula próximo ID hierárquico
    (`1.3`, `1.2.4`) com regex ancorado para evitar falsos positivos
  - `review-task/scripts/metrics.sh` — extrai métricas de progresso do
    tasks.md em formato tabular + JSON

- **Arquitetura de skill-como-pasta** com subdiretórios para *progressive
  disclosure* em 8 skills (specify, plan, create-tasks, create-use-case,
  briefing, checklist, constitution, analyze):
  - `templates/` — templates preenchíveis (feature-spec, plan, tasks,
    briefing, constitution, data-model, contracts, quickstart, research,
    use-case)
  - `examples/` — exemplos concretos (specify tem `spec-good.md` e
    `spec-bad.md` com anti-patterns comentados)
  - `references/` — documentação de apoio (catálogos de items por domínio
    para checklist; consistency-checks para analyze; discovery-guide
    detalhado para briefing)

- **Composição explícita do pipeline SDD** — cada skill do pipeline agora
  documenta em seções `## Pré-requisitos` e `## Próximos passos` quais
  artefatos consome e qual skill é o passo lógico seguinte. Torna a sequência
  briefing → constitution → specify → clarify → plan → checklist →
  create-tasks → analyze → execute-task → review-task navegável sem
  tooling formal de dependências.

- **`config.json` em 3 skills** para configuração por projeto:
  - `create-use-case/config.json` — mapa de domínios customizados, output_dir,
    formato de ID, mínimos de qualidade
  - `create-tasks/config.json` — níveis de criticidade, paths de output
    (spec_derived vs standalone), prefixo de fase, granularidade
  - `initialize-docs/config.json` — estrutura de diretórios customizável,
    `keep_in_root`, `file_routing` por padrão

  Quando `config.json` está ausente, as skills usam defaults documentados.
  Quando presente, o projeto adapta as convenções sem bifurcar a skill.

### Changed

- **Reescrita do campo `description` de todas as 18 skills** no formato de
  *trigger conditions* ("Use quando o usuário X, Y ou Z. Também quando
  mencionar A, B, C. NÃO use quando W.") em vez de resumo. Isso melhora
  descoberta — o modelo precisa decidir *quando* invocar a skill, não apenas
  o que ela faz. Particularmente relevante com Opus 4.7, que interpreta
  descrições de forma mais literal.

- **Agnosticização completa das skills** — removidas referências específicas
  a projetos, stacks e convenções de qualquer cliente/codebase. Skills agora
  tratam stack (Go/Python/React/etc.), domínios de negócio (AUTH/CAD/PED) e
  paths internos (`services/{service}/...`) como exemplos ilustrativos
  marcados, não como assunções. Cada skill funciona em qualquer projeto.

- **`bugfix` reescrita para ser stack-agnostic** — os 8 passos do protocolo
  (Step 0..7) agora usam terminologia genérica de camadas ("server /
  backend", "client / frontend", "cross-boundary") em vez de listas
  específicas de Go/React. Comandos de build/test/lint apresentados em
  tabela por stack.

- **`execute-task` reescrita para ser stack-agnostic** — Etapa 7 (Lint) é
  agora uma tabela com comandos típicos por stack (Go, Node, Rust, Python,
  Java, .NET) em vez de assumir `go build ./...`.

- **`create-use-case`: domínios deixam de ser enum fixo** — a lista antiga
  (AUTH, CAD, PED, FIN, FAT, LOG, MON, INAD, REC, PROP, CONT, DOM) virou
  exemplo; a skill consulta `config.json` ou UCs existentes antes de
  perguntar ao usuário.

- **Templates extraídos do SKILL.md para arquivos separados** — reduzem o
  custo de contexto no momento da invocação: o modelo carrega o template
  só quando preenche, não toda vez que decide se invoca a skill.

### Moved

- `global/skills/create-use-case/template-uc.md` →
  `global/skills/create-use-case/templates/use-case.md`
  (alinhamento com a convenção `templates/` das demais skills)

### Documentation

- README.md atualizado com:
  - Seção "Anatomia de uma skill" documentando a arquitetura (SKILL.md +
    templates/examples/references/scripts/config.json)
  - Esclarecimento de que domínios (AUTH/CAD/PED/etc.) são configuráveis
    por projeto, não uma lista universal
  - Seção "Contribuindo" revisada com guidelines para novas skills
    (trigger-condition descriptions, gotchas, progressive disclosure)
  - Link para este CHANGELOG

### Estatísticas desta versão

- 18 skills preexistentes atualizadas
- 1 skill nova (`validate-docs-rendered`)
- 19 arquivos novos de templates/references/examples
- 5 scripts POSIX (4 nas skills existentes + 1 na skill nova)
- 3 arquivos `config.json`
- 5 commits incrementais (uma fase por commit)

---

## [1.0.0] - 2026-04-18

Primeira versão publicada do toolkit.

### Added

- 18 skills globais cobrindo pipeline SDD completo (briefing, constitution,
  specify, clarify, plan, checklist, create-tasks, analyze, execute-task,
  review-task) e skills complementares (advisor, bugfix, create-use-case,
  image-generation, initialize-docs, insights, owasp-security,
  validate-documentation)
- Skills específicas para Go (commit, create-report, go-add-entity,
  go-add-migration, go-add-test, go-add-consumer, go-review-pr,
  go-review-service) e hooks de validação
- Skills específicas para .NET (create-entity, create-feature,
  create-project, create-test, hexagonal-architecture, infrastructure,
  review-code, testing)
- Arquivo `global/insights/usage-insights.md` com padrões extraídos de 134
  sessões reais de uso
- README documentando estrutura, pipeline SDD sugerido e convenções de
  nomenclatura

[10.38.2]: https://github.com/JotJunior/cstk/releases/tag/v10.38.2
[10.38.1]: https://github.com/JotJunior/cstk/releases/tag/v10.38.1
[10.38.0]: https://github.com/JotJunior/cstk/releases/tag/v10.38.0
[10.37.2]: https://github.com/JotJunior/cstk/releases/tag/v10.37.2
[10.37.1]: https://github.com/JotJunior/cstk/releases/tag/v10.37.1
[10.37.0]: https://github.com/JotJunior/cstk/releases/tag/v10.37.0
[10.36.0]: https://github.com/JotJunior/cstk/releases/tag/v10.36.0
[10.35.1]: https://github.com/JotJunior/cstk/releases/tag/v10.35.1
[10.35.0]: https://github.com/JotJunior/cstk/releases/tag/v10.35.0
[10.34.1]: https://github.com/JotJunior/cstk/releases/tag/v10.34.1
[10.34.0]: https://github.com/JotJunior/cstk/releases/tag/v10.34.0
[10.33.1]: https://github.com/JotJunior/cstk/releases/tag/v10.33.1
[10.33.0]: https://github.com/JotJunior/cstk/releases/tag/v10.33.0
[10.32.0]: https://github.com/JotJunior/cstk/releases/tag/v10.32.0
[10.31.0]: https://github.com/JotJunior/cstk/releases/tag/v10.31.0
[10.30.2]: https://github.com/JotJunior/cstk/releases/tag/v10.30.2
[10.30.1]: https://github.com/JotJunior/cstk/releases/tag/v10.30.1
[10.30.0]: https://github.com/JotJunior/cstk/releases/tag/v10.30.0
[10.29.0]: https://github.com/JotJunior/cstk/releases/tag/v10.29.0
[10.28.0]: https://github.com/JotJunior/cstk/releases/tag/v10.28.0
[10.27.0]: https://github.com/JotJunior/cstk/releases/tag/v10.27.0
[10.26.0]: https://github.com/JotJunior/cstk/releases/tag/v10.26.0
[10.25.1]: https://github.com/JotJunior/cstk/releases/tag/v10.25.1
[10.25.0]: https://github.com/JotJunior/cstk/releases/tag/v10.25.0
[10.24.1]: https://github.com/JotJunior/cstk/releases/tag/v10.24.1
[10.24.0]: https://github.com/JotJunior/cstk/releases/tag/v10.24.0
[10.23.0]: https://github.com/JotJunior/cstk/releases/tag/v10.23.0
[10.22.0]: https://github.com/JotJunior/cstk/releases/tag/v10.22.0
[10.21.1]: https://github.com/JotJunior/cstk/releases/tag/v10.21.1
[10.21.0]: https://github.com/JotJunior/cstk/releases/tag/v10.21.0
[10.20.0]: https://github.com/JotJunior/cstk/releases/tag/v10.20.0
[10.19.0]: https://github.com/JotJunior/cstk/releases/tag/v10.19.0
[10.18.0]: https://github.com/JotJunior/cstk/releases/tag/v10.18.0
[10.17.0]: https://github.com/JotJunior/cstk/releases/tag/v10.17.0
[10.16.0]: https://github.com/JotJunior/cstk/releases/tag/v10.16.0
[10.15.0]: https://github.com/JotJunior/cstk/releases/tag/v10.15.0
[10.14.3]: https://github.com/JotJunior/cstk/releases/tag/v10.14.3
[10.14.2]: https://github.com/JotJunior/cstk/releases/tag/v10.14.2
[10.14.1]: https://github.com/JotJunior/cstk/releases/tag/v10.14.1
[10.14.0]: https://github.com/JotJunior/cstk/releases/tag/v10.14.0
[10.13.1]: https://github.com/JotJunior/cstk/releases/tag/v10.13.1
[10.13.0]: https://github.com/JotJunior/cstk/releases/tag/v10.13.0
[10.12.0]: https://github.com/JotJunior/cstk/releases/tag/v10.12.0
[10.11.0]: https://github.com/JotJunior/cstk/releases/tag/v10.11.0
[10.10.1]: https://github.com/JotJunior/cstk/releases/tag/v10.10.1
[10.10.0]: https://github.com/JotJunior/cstk/releases/tag/v10.10.0
[10.9.0]: https://github.com/JotJunior/cstk/releases/tag/v10.9.0
[10.8.0]: https://github.com/JotJunior/cstk/releases/tag/v10.8.0
[10.7.0]: https://github.com/JotJunior/cstk/releases/tag/v10.7.0
[10.6.6]: https://github.com/JotJunior/cstk/releases/tag/v10.6.6
[10.6.5]: https://github.com/JotJunior/cstk/releases/tag/v10.6.5
[10.6.4]: https://github.com/JotJunior/cstk/releases/tag/v10.6.4
[10.6.3]: https://github.com/JotJunior/cstk/releases/tag/v10.6.3
[10.6.2]: https://github.com/JotJunior/cstk/releases/tag/v10.6.2
[10.6.1]: https://github.com/JotJunior/cstk/releases/tag/v10.6.1
[10.6.0]: https://github.com/JotJunior/cstk/releases/tag/v10.6.0
[10.5.0]: https://github.com/JotJunior/cstk/releases/tag/v10.5.0
[10.4.0]: https://github.com/JotJunior/cstk/releases/tag/v10.4.0
[10.3.0]: https://github.com/JotJunior/cstk/releases/tag/v10.3.0
[10.2.1]: https://github.com/JotJunior/cstk/releases/tag/v10.2.1
[10.2.0]: https://github.com/JotJunior/cstk/releases/tag/v10.2.0
[10.1.0]: https://github.com/JotJunior/cstk/releases/tag/v10.1.0
[10.0.0]: https://github.com/JotJunior/cstk/releases/tag/v10.0.0
[9.5.0]: https://github.com/JotJunior/cstk/releases/tag/v9.5.0
[9.4.0]: https://github.com/JotJunior/cstk/releases/tag/v9.4.0
[9.3.0]: https://github.com/JotJunior/cstk/releases/tag/v9.3.0
[9.2.3]: https://github.com/JotJunior/cstk/releases/tag/v9.2.3
[9.2.2]: https://github.com/JotJunior/cstk/releases/tag/v9.2.2
[9.2.1]: https://github.com/JotJunior/cstk/releases/tag/v9.2.1
[9.2.0]: https://github.com/JotJunior/cstk/releases/tag/v9.2.0
[9.1.0]: https://github.com/JotJunior/cstk/releases/tag/v9.1.0
[9.0.0]: https://github.com/JotJunior/cstk/releases/tag/v9.0.0
[8.8.0]: https://github.com/JotJunior/cstk/releases/tag/v8.8.0
[8.7.0]: https://github.com/JotJunior/cstk/releases/tag/v8.7.0
[8.6.0]: https://github.com/JotJunior/cstk/releases/tag/v8.6.0
[8.5.0]: https://github.com/JotJunior/cstk/releases/tag/v8.5.0
[8.4.1]: https://github.com/JotJunior/cstk/releases/tag/v8.4.1
[8.4.0]: https://github.com/JotJunior/cstk/releases/tag/v8.4.0
[8.3.1]: https://github.com/JotJunior/cstk/releases/tag/v8.3.1
[8.3.0]: https://github.com/JotJunior/cstk/releases/tag/v8.3.0
[8.2.0]: https://github.com/JotJunior/cstk/releases/tag/v8.2.0
[8.1.1]: https://github.com/JotJunior/cstk/releases/tag/v8.1.1
[8.1.0]: https://github.com/JotJunior/cstk/releases/tag/v8.1.0
[8.0.1]: https://github.com/JotJunior/cstk/releases/tag/v8.0.1
[8.0.0]: https://github.com/JotJunior/cstk/releases/tag/v8.0.0
[7.6.2]: https://github.com/JotJunior/cstk/releases/tag/v7.6.2
[7.6.1]: https://github.com/JotJunior/cstk/releases/tag/v7.6.1
[7.6.0]: https://github.com/JotJunior/cstk/releases/tag/v7.6.0
[7.5.1]: https://github.com/JotJunior/cstk/releases/tag/v7.5.1
[7.5.0]: https://github.com/JotJunior/cstk/releases/tag/v7.5.0
[7.4.0]: https://github.com/JotJunior/cstk/releases/tag/v7.4.0
[7.3.3]: https://github.com/JotJunior/cstk/releases/tag/v7.3.3
[7.3.2]: https://github.com/JotJunior/cstk/releases/tag/v7.3.2
[7.3.1]: https://github.com/JotJunior/cstk/releases/tag/v7.3.1
[7.3.0]: https://github.com/JotJunior/cstk/releases/tag/v7.3.0
[7.2.1]: https://github.com/JotJunior/cstk/releases/tag/v7.2.1
[7.2.0]: https://github.com/JotJunior/cstk/releases/tag/v7.2.0
[7.1.1]: https://github.com/JotJunior/cstk/releases/tag/v7.1.1
[7.1.0]: https://github.com/JotJunior/cstk/releases/tag/v7.1.0
[7.0.1]: https://github.com/JotJunior/cstk/releases/tag/v7.0.1
[7.0.0]: https://github.com/JotJunior/cstk/releases/tag/v7.0.0
[6.8.0]: https://github.com/JotJunior/cstk/releases/tag/v6.8.0
[6.7.0]: https://github.com/JotJunior/cstk/releases/tag/v6.7.0
[6.6.0]: https://github.com/JotJunior/cstk/releases/tag/v6.6.0
[6.5.1]: https://github.com/JotJunior/cstk/releases/tag/v6.5.1
[6.5.0]: https://github.com/JotJunior/cstk/releases/tag/v6.5.0
[6.4.1]: https://github.com/JotJunior/cstk/releases/tag/v6.4.1
[6.4.0]: https://github.com/JotJunior/cstk/releases/tag/v6.4.0
[6.3.0]: https://github.com/JotJunior/cstk/releases/tag/v6.3.0
[6.2.2]: https://github.com/JotJunior/cstk/releases/tag/v6.2.2
[6.2.1]: https://github.com/JotJunior/cstk/releases/tag/v6.2.1
[6.2.0]: https://github.com/JotJunior/cstk/releases/tag/v6.2.0
[6.1.0]: https://github.com/JotJunior/cstk/releases/tag/v6.1.0
[6.0.0]: https://github.com/JotJunior/cstk/releases/tag/v6.0.0
[6.0.0-alpha.2]: https://github.com/JotJunior/cstk/releases/tag/v6.0.0-alpha.2
[6.0.0-alpha.1]: https://github.com/JotJunior/cstk/releases/tag/v6.0.0-alpha.1
[5.34.1]: https://github.com/JotJunior/cstk/releases/tag/v5.34.1
[5.34.0]: https://github.com/JotJunior/cstk/releases/tag/v5.34.0
[5.33.4]: https://github.com/JotJunior/cstk/releases/tag/v5.33.4
[5.33.3]: https://github.com/JotJunior/cstk/releases/tag/v5.33.3
[5.33.2]: https://github.com/JotJunior/cstk/releases/tag/v5.33.2
[5.33.1]: https://github.com/JotJunior/cstk/releases/tag/v5.33.1
[5.33.0]: https://github.com/JotJunior/cstk/releases/tag/v5.33.0
[5.32.0]: https://github.com/JotJunior/cstk/releases/tag/v5.32.0
[5.31.0]: https://github.com/JotJunior/cstk/releases/tag/v5.31.0
[5.30.0]: https://github.com/JotJunior/cstk/releases/tag/v5.30.0
[5.29.0]: https://github.com/JotJunior/cstk/releases/tag/v5.29.0
[5.28.0]: https://github.com/JotJunior/cstk/releases/tag/v5.28.0
[5.27.0]: https://github.com/JotJunior/cstk/releases/tag/v5.27.0
[5.26.0]: https://github.com/JotJunior/cstk/releases/tag/v5.26.0
[5.25.0]: https://github.com/JotJunior/cstk/releases/tag/v5.25.0
[5.24.0]: https://github.com/JotJunior/cstk/releases/tag/v5.24.0
[5.23.0]: https://github.com/JotJunior/cstk/releases/tag/v5.23.0
[5.22.0]: https://github.com/JotJunior/cstk/releases/tag/v5.22.0
[5.21.0]: https://github.com/JotJunior/cstk/releases/tag/v5.21.0
[5.20.0]: https://github.com/JotJunior/cstk/releases/tag/v5.20.0
[5.19.0]: https://github.com/JotJunior/cstk/releases/tag/v5.19.0
[5.18.0]: https://github.com/JotJunior/cstk/releases/tag/v5.18.0
[5.17.0]: https://github.com/JotJunior/cstk/releases/tag/v5.17.0
[5.16.1]: https://github.com/JotJunior/cstk/releases/tag/v5.16.1
[5.16.0]: https://github.com/JotJunior/cstk/releases/tag/v5.16.0
[5.15.0]: https://github.com/JotJunior/cstk/releases/tag/v5.15.0
[5.14.1]: https://github.com/JotJunior/cstk/releases/tag/v5.14.1
[5.14.0]: https://github.com/JotJunior/cstk/releases/tag/v5.14.0
[5.13.0]: https://github.com/JotJunior/cstk/releases/tag/v5.13.0
[5.12.0]: https://github.com/JotJunior/cstk/releases/tag/v5.12.0
[5.11.1]: https://github.com/JotJunior/cstk/releases/tag/v5.11.1
[5.11.0]: https://github.com/JotJunior/cstk/releases/tag/v5.11.0
[5.10.2]: https://github.com/JotJunior/cstk/releases/tag/v5.10.2
[5.10.1]: https://github.com/JotJunior/cstk/releases/tag/v5.10.1
[5.10.0]: https://github.com/JotJunior/cstk/releases/tag/v5.10.0
[5.9.0]: https://github.com/JotJunior/cstk/releases/tag/v5.9.0
[5.8.0]: https://github.com/JotJunior/cstk/releases/tag/v5.8.0
[5.7.0]: https://github.com/JotJunior/cstk/releases/tag/v5.7.0
[5.6.0]: https://github.com/JotJunior/cstk/releases/tag/v5.6.0
[5.5.0]: https://github.com/JotJunior/cstk/releases/tag/v5.5.0
[5.4.0]: https://github.com/JotJunior/cstk/releases/tag/v5.4.0
[5.3.0]: https://github.com/JotJunior/cstk/releases/tag/v5.3.0
[5.2.0]: https://github.com/JotJunior/cstk/releases/tag/v5.2.0
[5.1.0]: https://github.com/JotJunior/cstk/releases/tag/v5.1.0
[5.0.0]: https://github.com/JotJunior/cstk/releases/tag/v5.0.0
[4.10.0]: https://github.com/JotJunior/cstk/releases/tag/v4.10.0
[4.9.1]: https://github.com/JotJunior/cstk/releases/tag/v4.9.1
[4.9.0]: https://github.com/JotJunior/cstk/releases/tag/v4.9.0
[4.8.0]: https://github.com/JotJunior/cstk/releases/tag/v4.8.0
[4.7.2]: https://github.com/JotJunior/cstk/releases/tag/v4.7.2
[4.7.1]: https://github.com/JotJunior/cstk/releases/tag/v4.7.1
[4.7.0]: https://github.com/JotJunior/cstk/releases/tag/v4.7.0
[4.6.2]: https://github.com/JotJunior/cstk/releases/tag/v4.6.2
[4.6.1]: https://github.com/JotJunior/cstk/releases/tag/v4.6.1
[4.6.0]: https://github.com/JotJunior/cstk/releases/tag/v4.6.0
[4.5.0]: https://github.com/JotJunior/cstk/releases/tag/v4.5.0
[4.4.0]: https://github.com/JotJunior/cstk/releases/tag/v4.4.0
[4.3.4]: https://github.com/JotJunior/cstk/releases/tag/v4.3.4
[4.3.3]: https://github.com/JotJunior/cstk/releases/tag/v4.3.3
[4.3.2]: https://github.com/JotJunior/cstk/releases/tag/v4.3.2
[4.3.1]: https://github.com/JotJunior/cstk/releases/tag/v4.3.1
[4.3.0]: https://github.com/JotJunior/cstk/releases/tag/v4.3.0
[4.2.0]: https://github.com/JotJunior/cstk/releases/tag/v4.2.0
[4.1.1]: https://github.com/JotJunior/cstk/releases/tag/v4.1.1
[4.1.0]: https://github.com/JotJunior/cstk/releases/tag/v4.1.0
[4.0.0]: https://github.com/JotJunior/cstk/releases/tag/v4.0.0
[3.19.1]: https://github.com/JotJunior/cstk/releases/tag/v3.19.1
[3.19.0]: https://github.com/JotJunior/cstk/releases/tag/v3.19.0
[3.18.0]: https://github.com/JotJunior/cstk/releases/tag/v3.18.0
[3.17.0]: https://github.com/JotJunior/cstk/releases/tag/v3.17.0
[3.16.0]: https://github.com/JotJunior/cstk/releases/tag/v3.16.0
[3.15.0]: https://github.com/JotJunior/cstk/releases/tag/v3.15.0
[3.14.0]: https://github.com/JotJunior/cstk/releases/tag/v3.14.0
[3.13.0]: https://github.com/JotJunior/cstk/releases/tag/v3.13.0
[3.12.0]: https://github.com/JotJunior/cstk/releases/tag/v3.12.0
[3.11.0]: https://github.com/JotJunior/cstk/releases/tag/v3.11.0
[3.10.0]: https://github.com/JotJunior/cstk/releases/tag/v3.10.0
[3.9.1]: https://github.com/JotJunior/cstk/releases/tag/v3.9.1
[3.9.0]: https://github.com/JotJunior/cstk/releases/tag/v3.9.0
[3.8.0]: https://github.com/JotJunior/cstk/releases/tag/v3.8.0
[3.7.0]: https://github.com/JotJunior/cstk/releases/tag/v3.7.0
[3.6.0]: https://github.com/JotJunior/cstk/releases/tag/v3.6.0
[3.5.3]: https://github.com/JotJunior/cstk/releases/tag/v3.5.3
[3.5.2]: https://github.com/JotJunior/cstk/releases/tag/v3.5.2
[3.5.1]: https://github.com/JotJunior/cstk/releases/tag/v3.5.1
[3.5.0]: https://github.com/JotJunior/cstk/releases/tag/v3.5.0
[3.4.0]: https://github.com/JotJunior/cstk/releases/tag/v3.4.0
[3.3.0]: https://github.com/JotJunior/cstk/releases/tag/v3.3.0
[3.2.3]: https://github.com/JotJunior/cstk/releases/tag/v3.2.3
[3.2.2]: https://github.com/JotJunior/cstk/releases/tag/v3.2.2
[3.2.1]: https://github.com/JotJunior/cstk/releases/tag/v3.2.1
[3.2.0]: https://github.com/JotJunior/cstk/releases/tag/v3.2.0
[3.1.1]: https://github.com/JotJunior/cstk/releases/tag/v3.1.1
[3.1.0]: https://github.com/JotJunior/cstk/releases/tag/v3.1.0
[3.0.0]: https://github.com/JotJunior/cstk/releases/tag/v3.0.0
[2.0.0]: https://github.com/JotJunior/cstk/releases/tag/v2.0.0
[1.1.0]: https://github.com/JotJunior/cstk/releases/tag/v1.1.0
[1.0.0]: https://github.com/JotJunior/cstk/releases/tag/v1.0.0
