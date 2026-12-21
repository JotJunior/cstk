[English](./README.md) · **Português (pt-BR)**

# cstk

**Engenharia de software autônoma com trilha de auditoria.** Entra spec, sai
código verificado: estado persistente, decisões com autoridade limitada,
execução em ondas, custo medido. Roda sobre o
[Claude Code](https://claude.ai/code) e sobre o Codex CLI.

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

O que vem no cstk:

- um **pipeline de Spec-Driven Development** (briefing → review-features) em
  skills que também funcionam uma de cada vez;
- **orquestradores autônomos** (`/agente-00c`, `/feature-00c`) que rodam o
  pipeline de ponta a ponta e só pausam em bloqueio real;
- um **runtime de estado persistente** com retomada e aborto formais;
- **memória entre features**, **roteamento de modelo por onda** e **hooks de
  guarda enforced**;
- um **painel local de métricas** onde todo número é medido, nunca estimado.

> Mantido por uma pessoa e otimizado primeiro para o fluxo do mantenedor
> (microserviços em Go). Skills, hooks e CLI são de uso geral. O orquestrador
> autônomo está em uso de produção (as features deste repositório são
> construídas com ele), mas a interface ainda pode mudar entre versões major.

![Painel do cstk — detalhe de execução: timeline de 16 ondas com etapa, tool calls, tokens, wallclock e custo real por onda, decisões por score e skills mais invocadas](./docs/screenshots/panel-exec.png)

*Uma execução autônoma do `agente-00c` no painel web: timeline por onda com
custo real, scores de decisão e skills invocadas.*

## Comece aqui

| Trilha | Para quem | Onde ir |
|--------|-----------|---------|
| **Básica** | Produtividade no dia a dia: especificar, revisar, corrigir, documentar com algumas skills | Esta seção + [Skills Globais](#skills-globais) |
| **Avançada** | O orquestrador autônomo rodando o pipeline SDD inteiro | [Trilha avançada](#trilha-avançada-orquestrador-autônomo) |

```bash
# Instale o CLI e depois o catálogo default (uma vez por máquina)
curl -fsSL https://github.com/JotJunior/cstk/releases/latest/download/install.sh | sh
cstk install
```

Depois abra o Claude Code no seu projeto e descreva a intenção em linguagem
natural; a skill certa é invocada pelo contexto:

```text
"especifica essa feature: ..."    → specify         (ideia → spec)
"revisa a segurança desse código" → owasp-security
"corrige esse bug: ..."           → bugfix          (investigação multi-camada)
"me aconselhe sobre esse plano"   → advisor         (crítica estratégica)
```

**Captura de custo e tokens** exige duas variáveis de ambiente — sem API key,
sem Admin key, sem organização; funciona em plano de assinatura:

```bash
export CLAUDE_CODE_ENABLE_TELEMETRY=1
export OTEL_METRICS_EXPORTER=prometheus
```

Com elas, cada onda do orquestrador registra custo e tokens reais em
`.waves[N].otel_usage`; sem elas o campo fica `null`, nunca um zero
fabricado. Nada sai da máquina. Com mais de um processo do Claude Code ao
mesmo tempo, veja o launcher de porta por processo em
[Custo real por onda](./docs/agente-00c.pt-BR.md#custo-real-por-onda-otel-usagesh).

## Screenshots

| | |
|---|---|
| ![Visão geral do painel: cota do plano, custo real, tokens de subagentes, projetos ativos, execuções em andamento, mix de modelos](./docs/screenshots/panel-home.png) *Visão geral do painel (`cstk serve`): cota do plano, custo real, execuções em andamento, mix de modelos.* | ![Lista de tarefas de uma execução com outcome, testes e lint por tarefa](./docs/screenshots/panel-tasks.png) *Tarefas de uma execução: outcome, testes e lint por tarefa.* |
| ![cstk recall buscando na base de conhecimento cross-projeto pelo terminal](./docs/screenshots/cstk-recall.png) *`cstk recall`: memória full-text das execuções passadas, com proveniência.* | ![A skill review-features gerando relatório de portfólio de features dentro do Claude Code](./docs/screenshots/cstk-review-features.png) *`review-features`: relatório de portfólio entre features.* |
| ![cstk doctor reportando o catálogo instalado em sincronia, 32 OK, drift zero](./docs/screenshots/cstk-doctor.png) *`cstk doctor`: catálogo instalado auditado contra o manifest.* | |

## Estrutura

```
├── plugins/
│   ├── cstk/                 # Plugin default: 25 skills globais, 7 commands, agents,
│   │                         # hooks de guarda e o servidor MCP cstk-state
│   ├── cstk-language-go/     # Perfil Go: skills + hooks (docs/go-toolkit.md)
│   └── cstk-jira/            # Integração Jira Cloud: 3 skills + 2 hooks
├── .claude-plugin/marketplace.json   # Manifest do marketplace (3 entradas)
├── cli/                      # Binário cstk + libs POSIX (não vai no plugin)
└── docs/                     # Documentação por tópico (índice abaixo)
```

Instalado pelo CLI `cstk`, o catálogo vai para `~/.claude/skills/`,
`~/.claude/commands/` e `~/.claude/agents/`; instalado como plugin do Claude
Code, fica no caminho de instalação do próprio harness.

### Anatomia de uma skill

Cada skill é uma pasta com um `SKILL.md` de entrada e, quando precisa,
subpastas carregadas sob demanda, para o modelo pagar só pelo contexto que usa:

```
skills/<nome>/
├── SKILL.md       # Quando invocar, regras, gotchas
├── templates/     # Templates para preencher
├── examples/      # Casos concretos (good.md vs bad.md)
├── references/    # Documentação de apoio
├── scripts/       # Scripts POSIX determinísticos
└── config.json    # Configuração por projeto (opcional)
```

## Skills Globais

Skills em `plugins/cstk/skills/`, independentes de linguagem ou framework.
Duas são internas: `agente-00c-runtime` (o runtime POSIX dos orquestradores)
e `model-selector` (a heurística de roteamento de modelo).

### Pipeline SDD (Spec-Driven Development)

Sequência recomendada do discovery à implementação; fluxo e atalhos em
[docs/sdd-pipeline.pt-BR.md](./docs/sdd-pipeline.pt-BR.md).

| Skill | Trigger | Descrição |
|-------|---------|-----------|
| **cstk-init** | "cstk-init", "adotar o cstk neste projeto" | Adota o cstk em projeto existente: cria ou revisa briefing e constitution e registra as features existentes como specs reconstituídas; todo fato cita a fonte |
| **cstk-index** | "cstk-index", "índice da documentação" | Gera ou verifica `docs/README.md`, o índice das features e do catálogo do toolkit |
| **briefing** | "briefing", "discovery", "novo projeto" | Entrevista estruturada de discovery (visão, usuários, restrições, stack) |
| **constitution** | "constitution", "princípios do projeto" | Princípios imutáveis de governança |
| **specify** | "specify", "criar spec", "nova feature" | Descrição natural → feature spec (stories, requisitos, success criteria) |
| **clarify** | "clarify", "resolver ambiguidades" | Resolve ambiguidades da spec (máx. 5 perguntas) |
| **plan** | "plan", "plano técnico" | Plano de implementação: pesquisa, modelo de dados, contratos |
| **checklist** | "checklist", "quality gate" | Valida a qualidade dos requisitos; gaps viram tarefas |
| **create-tasks** | "criar tarefas", "criar backlog" | Backlog de tarefas por fases, com dependências e criticidade |
| **execute-task** | "executar tarefa", "execute task" | Executa uma tarefa pelo workflow obrigatório de 9 etapas |
| **converge** | "converge", "o código bate com a spec?" | Reconcilia spec/plan/tasks com o código atual; gaps viram nova fase de tarefas |
| **review-task** | "revisar tarefas", "status das tarefas" | Relatório de status com progresso e recomendações |

`analyze` não é etapa sequencial: é um cross-check read-only de
spec/plan/tasks/constitution, utilizável a partir de `create-tasks`.

### Skills Complementares

| Skill | Trigger | Descrição |
|-------|---------|-----------|
| **advisor** | "me aconselhe", "análise estratégica" | Crítica estratégica franca com plano de ação |
| **analyze** | "analyze", "analisar consistência" | Análise read-only de consistência entre artefatos |
| **bugfix** | "bugfix", "fix bug", "debug" | Protocolo de correção de bugs multi-camada |
| **e2e-integration-flow** | "e2e", "playwright", "validar fluxo completo" | Testes E2E full-stack (UI → API → banco → fila → efeitos colaterais) |
| **apply-insights** | "aplicar insights", "melhorar claude.md" | Aplica seu playbook de insights de uso (do `/insights` do Claude Code) ao CLAUDE.md, hooks e workflows |
| **presentation** | "apresentação do projeto", "deck executivo" | Deck HTML offline (slides, relatório, PDF) com a história do projeto a partir dos docs SDD |
| **reconcile-docs** | "a spec ficou desatualizada", "sincronizar docs com o código" | Atualiza a documentação da feature para refletir o código atual; nunca altera código |
| **owasp-security** | "security review", "OWASP" | Revisão de segurança guiada por checklist (OWASP Top 10:2025, ASVS 5.0, LLM/Agentic, NIST, OAuth 2.1); não substitui auditoria ou pentest |
| **review-features** | "status global", "comparar features" | Relatório de portfólio entre features (arquivar/abandonar/priorizar) |
| **validate-documentation** | "validar documentação", "verificar UC" | Valida um documento contra padrões estruturais |
| **validate-docs-rendered** | "validar renderização", "verificar diagramas" | Valida que o Markdown renderiza (Mermaid, links, frontmatter, tabelas) |

## Trilha avançada (orquestrador autônomo)

O `/agente-00c` conduz o pipeline SDD inteiro sobre um projeto-alvo, pausando
só em bloqueios reais; o `/feature-00c` faz o mesmo para uma feature de um
projeto existente, e o `--reopen` acrescenta um incremento a uma feature
concluída como um round novo e imutável. Subsistemas de apoio: roteamento de
modelo por onda, commits atômicos opt-in, hooks de guarda fail-closed,
sessões paralelas em worktrees, modo roadmap com levas paralelas de features
e memória entre features consultada antes de decidir.

| Tópico | Documento |
|--------|-----------|
| Orquestradores, roteamento de modelo, commits atômicos, guardas, custo por onda | [docs/agente-00c.pt-BR.md](./docs/agente-00c.pt-BR.md) |
| Sessões paralelas (`cstk session`) | [docs/cstk-session.pt-BR.md](./docs/cstk-session.pt-BR.md) |
| Modo roadmap e levas paralelas de features | [docs/agente-00c.pt-BR.md](./docs/agente-00c.pt-BR.md#modo-roadmap-e-levas-paralelas-de-features) |
| Memória de conhecimento (`cstk recall`) | [docs/cstk-recall.pt-BR.md](./docs/cstk-recall.pt-BR.md) |
| Consumo avulso e uso do plano (`cstk usage`, `cstk plan-usage`) | [docs/cstk-usage.pt-BR.md](./docs/cstk-usage.pt-BR.md) |
| Painel web de métricas (`cstk serve`) | [docs/cstk-serve.pt-BR.md](./docs/cstk-serve.pt-BR.md) |

<!-- --8<-- [start:install-section] -->
## Instalação

### Via CLI cstk (recomendado)

O `cstk` é um CLI em shell POSIX que baixa, verifica (SHA-256), instala e
atualiza o catálogo sem clonar o repositório.

```bash
curl -fsSL https://github.com/JotJunior/cstk/releases/latest/download/install.sh | sh

cstk install                         # perfil 'sdd' em ~/.claude/skills/
cstk install --profile all           # todas as skills (ver perfis abaixo)
cstk install advisor bugfix          # cherry-pick por nome
cstk install --scope project ...     # em ./.claude/ em vez de ~/.claude/
cstk install --cli=codex             # workflows, MCP e hooks do Codex
cstk update                          # releases novas, preservando edições locais
cstk doctor                          # drift entre manifest e disco
cstk self-update                     # o binário cstk e o cli/lib
```

`install` e `update` mexem só no catálogo (skills, commands, agents em
`~/.claude/`); o runtime (`cli/lib/*.sh` e o binário) só atualiza via
`cstk self-update`. `cstk install --interactive` oferece um seletor numerado,
e `--dry-run` mostra o plano de `install` e `update`. Detalhes do Codex:
[adapters/codex/README.md](adapters/codex/README.md).

### Via plugin do Claude Code (sem binário)

```text
/plugin marketplace add JotJunior/cstk
/plugin install cstk@cstk
/plugin install cstk-language-go@cstk   # opcional, projetos Go
/plugin install cstk-jira@cstk          # opcional, Jira Cloud
```

Skills, commands, hooks de guarda e o servidor MCP `cstk-state` ativam na
próxima sessão, sem passo por projeto. O plugin **não** instala o binário
`cstk`, então `recall`, `usage`, `mcp`, `session`, `serve` e `self-update`
continuam exigindo o CLI.

| | CLI `cstk` | Plugin |
|---|---|---|
| Instalação | one-liner de bootstrap + `cstk install` | `/plugin marketplace add` + `/plugin install` |
| Binário `cstk` | Sim | Não |
| Hooks de guarda | `cstk hooks install` por projeto | Automáticos |
| Integridade | SHA-256, fail-closed, allowlist fixa de hosts | Pin de commit gravado pelo harness + diálogo de instalação |
| Atualização | `cstk update` | `claude plugin marketplace update` + `claude plugin update`, depois reiniciar |

Os dois caminhos podem conviver: `cstk doctor` e `cstk hooks install`
detectam o plugin e não registram os hooks de guarda em dobro.

### Hooks do runtime por projeto (`cstk hooks`)

No caminho do CLI, os hooks do runtime 00c (guarda de Bash, métrica de tool
calls, aviso de onda perdida) só rodam num projeto depois que o
`cstk hooks install` os copia e registra nele. Rode de novo após upgrades que
toquem os hooks.

```bash
cstk hooks install            # .claude/hooks/ + .claude/settings.json
cstk hooks install --local    # registra no settings.local.json (repos de terceiros)
cstk hooks status             # onde cada hook está registrado
```

Opções, dedup com o plugin, cópias desatualizadas e `disableAllHooks`:
[docs/agente-00c.pt-BR.md](./docs/agente-00c.pt-BR.md#provisionando-os-hooks-do-runtime-num-projeto-cstk-hooks).

### Integração com Jira Cloud (`cstk-jira`)

Só como plugin (`/plugin install cstk-jira@cstk`). Converte uma feature
documentada (`spec.md` + `tasks.md`) num Epic com filhos Task/Sub-task, mantém
um board por projeto e sincroniza status durante execuções autônomas.

| Skill | Trigger | Descrição |
|-------|---------|-----------|
| **jira-setup** | "jira-setup", "configurar jira" | Setup único: site, project key, credencial, mapeamentos, board |
| **jira-convert** | "jira-convert", "converter para jira" | Feature → Epic/Task/Sub-task; pode rodar de novo, só cria o que falta |
| **jira-sync** | "jira-sync", "status do jira" | Fila de sync, conflitos e cards órfãos |

Comportamentos opcionais, cada um configurável: Fix Version por round ou
release, labels `phase-<N>`, links de dependência a partir do backlog,
criação de projeto só atrás de gate humano e um config compartilhado entre
worktrees. Os hooks levam os resultados das tasks para o Jira e bloqueiam
chamadas MCP destrutivas no Jira. Requer `jq` e um cliente HTTP; o token da
API fica fora do repositório, em
`${XDG_CONFIG_HOME:-$HOME/.config}/cstk-jira/credentials` (`0600`). Detalhes:
[docs/specs/cstk-jira/quickstart.md](docs/specs/cstk-jira/quickstart.md).

### Gauge de uso do plano (`cstk statusline`)

O `cstk statusline install` captura o gauge do plano do `/usage` (limites de
cinco horas e de sete dias) a partir do payload da statusline para a base de
conhecimento local; o `cstk plan-usage` o lê. Opt-in, 100% local, e um
comando de statusline já existente é preservado. Detalhes em
[docs/cstk-usage.pt-BR.md](./docs/cstk-usage.pt-BR.md).

Mais: [`cli/README.md`](./cli/README.md) (visão técnica e processo de
release). Copiar `plugins/cstk/skills/` à mão ainda funciona, mas não
rastreia versão nem detecta drift.
<!-- --8<-- [end:install-section] -->

<!-- --8<-- [start:profiles-section] -->
### Perfis de instalação

| Perfil | Conteúdo | Uso típico |
|--------|----------|------------|
| `sdd` | 19 skills: o pipeline SDD (briefing → review-features), runtime interno, model-selector, os 4 quality gates dos orquestradores, `cstk-init` e `cstk-index` | Instalação global default |
| `complementary` | 13 skills independentes (advisor, bugfix, e2e-integration-flow etc.) | Complementa o pipeline SDD |
| `all` | Todas as 32 skills (sdd + complementary + language-go) | Instalação completa |
| `language-go` | Skills + hooks específicos de Go (hooks só em `--scope project`) | Projetos Go |

Perfil default: `sdd`. Detalhes em `cstk install --help`.
<!-- --8<-- [end:profiles-section] -->

## Documentação por tópico

| Tópico | Documento |
|--------|-----------|
| Pipeline SDD: fluxo, quando usar cada skill, specs vivas | [docs/sdd-pipeline.pt-BR.md](./docs/sdd-pipeline.pt-BR.md) |
| Orquestradores autônomos (agente-00c / feature-00c) | [docs/agente-00c.pt-BR.md](./docs/agente-00c.pt-BR.md) |
| Sessões paralelas (`cstk session`) | [docs/cstk-session.pt-BR.md](./docs/cstk-session.pt-BR.md) |
| Memória de conhecimento (`cstk recall`) | [docs/cstk-recall.pt-BR.md](./docs/cstk-recall.pt-BR.md) |
| Consumo (`cstk usage`) | [docs/cstk-usage.pt-BR.md](./docs/cstk-usage.pt-BR.md) |
| Painel web (`cstk serve`) | [docs/cstk-serve.pt-BR.md](./docs/cstk-serve.pt-BR.md) |
| Skills e hooks de Go | [docs/go-toolkit.pt-BR.md](./docs/go-toolkit.pt-BR.md) |
| Integração com Jira Cloud | [docs/specs/cstk-jira/quickstart.md](docs/specs/cstk-jira/quickstart.md) |
| Convenções de nomenclatura | [docs/conventions.pt-BR.md](./docs/conventions.pt-BR.md) |
| Manual navegável | [jotjunior.github.io/cstk](https://jotjunior.github.io/cstk/) |

## Segurança

O cstk traz hooks que interceptam chamadas de ferramenta, uma guarda de Bash
fail-closed só durante execuções autônomas 00c e um CLI que recusa downloads
de release não verificados. Nada que o cstk registra sai da sua máquina.
Detalhes e como reportar uma vulnerabilidade: [SECURITY.md](./SECURITY.md).

## Contribuindo

Contribuições são bem-vindas; veja o [CONTRIBUTING.md](./CONTRIBUTING.md). As
skills publicadas aqui precisam ser genéricas (sem clientes, empresas ou
projetos específicos). Em resumo, para uma skill nova:

1. Siga a [anatomia de uma skill](#anatomia-de-uma-skill): `SKILL.md` enxuto,
   conteúdo pesado em subpastas.
2. Escreva a `description` como condição de gatilho, não como resumo, e
   documente os gotchas.
3. Use sh POSIX nos passos determinísticos; todo `.sh` novo precisa de um
   `tests/test_<nome>.sh`.
4. Teste no Claude Code antes de enviar.

## Versionamento, créditos e licença

[Semantic Versioning](https://semver.org/lang/pt-BR/); histórico no
[CHANGELOG.md](./CHANGELOG.md).

Parte do pipeline SDD é adaptada do
[GitHub Spec Kit](https://github.com/github/spec-kit) (MIT); o modelo de
specs vivas foi inspirado no [OpenSpec](https://github.com/Fission-AI/OpenSpec),
e outras skills no [obra/superpowers](https://github.com/obra/superpowers).
Avisos em [THIRD-PARTY-NOTICES.md](./THIRD-PARTY-NOTICES.md).

Licença MIT; veja o [LICENSE](./LICENSE).
