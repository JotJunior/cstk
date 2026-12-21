[English](./cstk-usage.md) · **Português (pt-BR)**

# Consumo avulso (`cstk usage`)

> **Trilha avançada** — opt-in, complementa a [Memória de conhecimento](./cstk-recall.pt-BR.md).

Rastreia o consumo de tokens/custo do Claude Code que acontece **fora** de
qualquer execução `agente-00c`/`feature-00c` — sessões interativas comuns.
Um hook `PostToolUse` escreve um sidecar TSV local por processo/segmento, com
throttle e silencioso por design (nunca bloqueia nem atrasa a sessão). O `cstk usage` lê esse sidecar mais a tabela
`loose_usage` do `knowledge.db` para reportar consumo por projeto/modelo, e
para comparar com o consumo de pipeline (orquestrador).

A captura exige **duas** coisas — instalar o hook não basta:

1. o hook em si, opt-in e default DESLIGADO:
   `cstk hooks install --with-loose-usage`;
2. **`CSTK_OTEL_ENDPOINT` exportada no ambiente do processo `claude`.** O
   hook gateia duro nessa variável e sai `0` mudo sem ela — ver
   [Requisitos](#requisitos) abaixo.

```bash
# 1. Habilitar o hook de captura (opt-in, default DESLIGADO)
cstk hooks install --with-loose-usage

# Listar consumo avulso por projeto/modelo
cstk usage
cstk usage --project meu-projeto --since 2026-08-01 --json

# Comparar consumo avulso vs pipeline para um projeto (mix + custo blended/Mtok)
cstk usage compare --project meu-projeto

# Podar segmentos do sidecar + linhas indexadas acima do TTL de retencao
cstk usage prune --dry-run
cstk usage prune --older-than-days 30
```

## Subcomandos

- `usage [--project P] [--since ISO] [--limit N] [--json] [--db PATH]` —
  uma seção por projeto, uma linha por modelo (modelo, tokens, custo,
  participação). Campo sem medição imprime `nao medido` (texto) / `null`
  (`--json`), nunca `0`.
- `usage compare [--project P] [--since ISO] [--json] [--db PATH]` —
  `loose` (de `loose_usage`) vs `pipeline` (de `wave_model_usage`) lado a
  lado; agregado por categoria, nunca via JOIN linha a linha (granularidades
  diferentes). Inclui `blended_cost_per_mtok`
  (`SUM(cost_usd)/SUM(total_tokens)*1e6`; `null` quando a soma é zero/ausente).
- `usage prune [--dry-run] [--older-than-days N] [--db PATH]` — remove
  segmentos **fechados** do sidecar mais antigos que o TTL
  (`CSTK_LOOSE_USAGE_RETENTION_DAYS`, default `90`) mais as linhas
  `loose_usage` correspondentes. Segmentos abertos nunca são elegíveis.
  `--dry-run` reporta a mesma seleção sem nenhum efeito colateral.

## Requisitos

`sqlite3`, `jq`, **mais as duas** condições abaixo:

- o hook instalado: `cstk hooks install --with-loose-usage` (opt-in, default
  DESLIGADO — nunca empacotado junto dos guard hooks obrigatórios);
- **`CSTK_OTEL_ENDPOINT` setada e não-vazia no ambiente do processo
  `claude`.**

A segunda é requisito duro, não conveniência para cenário multi-processo. O
`posttooluse-loose-usage.sh` a lê como primeiro passo e sai `0` em silêncio
quando ela está vazia:

```sh
_PLU_ENDPOINT="${CSTK_OTEL_ENDPOINT:-}"
[ -n "$_PLU_ENDPOINT" ] || exit 0
```

A variável é a âncora de identidade de processo do hook, e o gate é
*deliberado*: `OTEL_METRICS_EXPORTER` e `OTEL_EXPORTER_PROMETHEUS_PORT`
foram observadas **ausentes** no ambiente do subprocesso do hook, então
gatear por elas capturaria zero.

Vale notar a assimetria com o caminho de pipeline (custo por onda), que é o
motivo de um setup pela metade passar despercebido: o `otel-usage.sh` cai no
default `http://127.0.0.1:9464/metrics` quando `CSTK_OTEL_ENDPOINT` está
ausente, então o painel continua mostrando custo por onda normalmente — o
que dá a impressão de telemetria configurada — enquanto a captura avulsa
fica inerte.

A forma suportada de setá-la é o wrapper `claude()` de lançamento (`cstk
help telemetry` imprime o bloco pronto; ver
[Custo real por onda](./agente-00c.pt-BR.md#custo-real-por-onda-otel-usagesh)), que a exporta a cada lançamento.
Exportar à mão no rc do shell também funciona, desde que chegue ao processo
`claude`.

### Como conferir se a captura está de fato armada

O `guard-hooks-status.sh check --include-loose-usage` reporta o gate numa
5ª coluna TSV (issue #162):

```console
$ guard-hooks-status.sh check --projeto-alvo-path . --include-loose-usage
posttooluse-loose-usage.sh	present	registered	current	endpoint-unset
```

`endpoint-unset` significa hook provisionado que capturaria nada. O `cstk
setup` reporta a mesma condição como `loose usage: configured-inert`.

A leitura descreve o ambiente *daquela invocação*: rodando de um terminal
comum enquanto o wrapper exporta a variável só dentro do processo `claude`,
`endpoint-unset` é honesto sobre o seu terminal, mas não sobre o hook. Rode
de dentro da sessão (ou do mesmo shell de onde você lança o `claude`) para
uma leitura direta.

## Dados capturados

Apenas metadados de custo/token/modelo — `project`, `project_path`,
`process_key`, `segment_id`, `model`, `cost_usd`, `total_tokens`,
`segment_open`, `captured_at`, `ingested_at`. Não existe campo de conteúdo
de prompt/conversa no schema. Diretório/arquivos do sidecar usam permissão
restritiva (`chmod 700` em diretórios, `chmod 600` em arquivos), mesma
postura do `knowledge.db`.

### Por que spans de trace por requisição não são fonte (issue #252)

O Claude Code 2.1.331 adicionou `gen_ai.usage.*` aos spans de trace
`claude_code.llm_request`. Um spike na 2.1.332 (2026-11-28, `claude -p`
exportando OTLP `http/json` para um receptor local, com
`CLAUDE_CODE_ENABLE_TELEMETRY=1`, `CLAUDE_CODE_ENHANCED_TELEMETRY_BETA=1` e
`OTEL_TRACES_EXPORTER=otlp`) observou um span `claude_code.interaction` e
um `claude_code.llm_request` por chamada, este com `model`,
`gen_ai.response.model`, `input_tokens`, `output_tokens`,
`cache_read_tokens`, `cache_creation_tokens`, `gen_ai.usage.input_tokens`
(= input + leitura de cache + escrita de cache: 2 + 11 672 + 28 688 = 40 362
na amostra), `gen_ai.usage.output_tokens`,
`gen_ai.usage.cache_read.input_tokens`,
`gen_ai.usage.cache_write.input_tokens`, `effort`, `duration_ms` e
`request_id`. A página oficial de monitoramento ainda diz que o Claude Code
não emite `gen_ai.usage.*`; os spans observados dizem o contrário.

Decisão: **não adotado.** As métricas que o cstk já lê cobrem custo e
tokens por modelo, e os spans acrescentariam:

- um processo receptor vivo a sessão inteira (spans são empurrados pelo
  Claude Code, ao contrário do endpoint Prometheus que o cstk puxa),
  lançado pelo mesmo wrapper que define as variáveis de telemetria, já que
  arquivos de settings do repositório não definem variáveis de exporter
  OTel;
- dados de identidade em todo span (`user.email`, `user.account_uuid`,
  `organization.id`), que teriam de ser descartados antes de gravar
  qualquer coisa, numa captura cujo schema hoje não tem campo pessoal;
- uma armadilha de dupla contagem: `gen_ai.usage.input_tokens` inclui os
  tokens de cache e o `type=input` de `claude_code_token_usage_total` não,
  então as duas fontes nunca podem ser somadas nem comparadas sem
  normalizar.

O ganho seria atribuição por requisição e por subagente (`agent_id` /
`parent_agent_id`, ausentes na amostra de sessão única). Vale reavaliar se
surgir uma necessidade concreta que as métricas por onda não respondam.

### `OTEL_LOG_TOOL_NAMES` vs `OTEL_LOG_TOOL_DETAILS` (issue #297)

O Claude Code 2.1.352 adicionou `OTEL_LOG_TOOL_NAMES`, que registra nomes de
MCP, skill e plugin, sem os inputs das tools, nos eventos OpenTelemetry de
tool, `skill_activated` e `plugin_loaded`. `OTEL_LOG_TOOL_DETAILS=1` registra
também os inputs (comandos Bash, caminhos de arquivo, parâmetros).

O cstk não liga nenhuma das duas. São eventos de log, que só chegam a um
exporter de logs (`OTEL_LOGS_EXPORTER`): o mesmo custo de receptor vivo dos
spans de trace acima. O custo por skill de cada onda lê o label `skill_name`
dos contadores de métrica que o cstk já coleta, e esse label traz o nome da
skill sem variável extra (`docs/agente-00c.pt-BR.md`, "Custo real por onda").

### Comparação de custo através do Claude Code 2.1.349 (issue #295)

A partir da 2.1.349 as métricas OpenTelemetry também contam requisições em
background e respostas cortadas num gateway dos apps Claude. Totais de
consumo avulso e por onda medidos antes e depois dessa versão não são
diretamente comparáveis. A mesma versão separou o `cost_usd` dos eventos
`api_request` em um evento por tentativa; o cstk lê métricas, não esses
eventos, então essa mudança não o afeta.

## Gauge de uso do plano (`cstk statusline` + `cstk plan-usage`)

Desde a v7.2.0 o mesmo `knowledge.db` também guarda o **gauge de uso do
plano** que você vê no `/usage` — sem credencial OAuth, sem API key: o
Claude Code já envia `rate_limits.five_hour`/`seven_day` no payload da
`statusLine.command` a cada render, então o hook de captura
(`statusline-plan-usage.sh`) só lê o que já está passando e persiste na
tabela `plan_usage` (migração aditiva de schema 13→14).

```bash
# Habilitar a captura (opt-in, default DESLIGADO)
cstk statusline install

# A captura está ativa (e o settings.json válido)?
cstk statusline status

# Captura mais recente por escopo (five_hour / seven_day)
cstk plan-usage [--json] [--db PATH]

# Série temporal por escopo
cstk plan-usage history [--scope five_hour|seven_day] [--limit N] [--since ISO] [--json] [--db PATH]
```

- `statusline install` — escreve/atualiza `statusLine.command` em
  `~/.claude/settings.json` apontando para o hook de captura. Um comando de
  statusline customizado já existente é preservado em
  `CSTK_STATUSLINE_INNER_COMMAND` e encadeado como pass-through obrigatório
  do stdout — nunca sobrescrito em silêncio. Idempotente (rodar 2x não
  aninha wrapper sobre wrapper); desde a v7.2.1 também **repara** estado
  quebrado (`statusLine.type` ausente, que faz o harness descartar o arquivo
  inteiro) e preserva a permissão original do arquivo.
- `statusline status` — reporta o estado atual; imprime `INVALIDO` com a
  remediação (exit 1) quando o `settings.json` está num estado que o
  harness rejeitaria.
- `plan-usage` / `plan-usage history` — captura mais recente por escopo /
  série temporal; `history` reusa literalmente `--limit`/`--since` do
  `cstk usage` (sem convenção nova de paginação). Escopo sem medição
  imprime `nao medido` (texto) / `null` (`--json`) — nunca `0` fabricado.

Semântica da captura (Princípio VI): ausência TOTAL de `rate_limits` no
payload nunca gera linha; ausência PARCIAL de um campo dentro de um escopo
presente grava `NULL` explícito, nunca `0`. O throttle compara sempre contra
o **último registro persistido** daquele escopo, com tolerância de 2 casas
decimais em `used_percentage` — ruído de ponto flutuante do harness não gera
linha nova.

Spec: [`specs/plan-usage-capture/`](./specs/plan-usage-capture/)
([`contracts/cli-plan-usage.md`](./specs/plan-usage-capture/contracts/cli-plan-usage.md),
[`contracts/statusline-hook.md`](./specs/plan-usage-capture/contracts/statusline-hook.md),
[`data-model.md`](./specs/plan-usage-capture/data-model.md)).

## Documentação completa

- [`specs/_archived/2026-08-08-loose-usage-capture/spec.md`](./specs/_archived/2026-08-08-loose-usage-capture/spec.md) — user stories, FRs, success criteria
- [`specs/_archived/2026-08-08-loose-usage-capture/contracts/cli-usage.md`](./specs/_archived/2026-08-08-loose-usage-capture/contracts/cli-usage.md) — flags, exit codes, formatos de saída
- [`specs/_archived/2026-08-08-loose-usage-capture/contracts/hook-loose-usage.md`](./specs/_archived/2026-08-08-loose-usage-capture/contracts/hook-loose-usage.md) — contrato do hook de captura
- [`specs/_archived/2026-08-08-loose-usage-capture/data-model.md`](./specs/_archived/2026-08-08-loose-usage-capture/data-model.md) — schema + política de retenção
