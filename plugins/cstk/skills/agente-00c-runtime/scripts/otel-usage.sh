#!/bin/sh
# otel-usage.sh — consumo real de tokens/custo por onda via telemetria OTel
# nativa do Claude Code (exporter Prometheus).
#
# POR QUE ISTO EXISTE
# -------------------
# A metrica de consumo por onda tinha duas fontes anteriores, ambas furadas:
#
#   1. `posttooluse-agent-usage.sh` (hook PostToolUse/Agent) le o tool_response
#      do spawn. Mas o spawn ENVOLVE a onda — o command pai spawna o
#      orquestrador, e e o orquestrador que abre e fecha a onda por dentro.
#      O tool_result chega DEPOIS do `end` (que ja resetou o sidecar) e e
#      destruido pelo `start` da onda seguinte. O consumo do orquestrador —
#      a maior parte do custo — nunca era capturado. Com subagentes em
#      background por default, nem o proprio spawn trazia uso (todo registro
#      saia `indisponivel`): o hook foi APOSENTADO; esta e a fonte por onda.
#
#   2. A Usage & Cost Admin API da Anthropic nao serve: exige Admin key
#      (`sk-ant-admin01-...`), e indisponivel para contas individuais, e
#      NAO tem dimensao de sessao (agrupa por api_key/workspace/model). A
#      Claude Code Analytics API e por usuario/DIA, com 1h de lag.
#
# A telemetria OTel resolve as duas: os contadores sao incrementados A CADA
# API REQUEST, nao no fim do spawn, e carregam `query_source` (main |
# subagent | auxiliary | sdk). Um snapshot no inicio e outro no fim da onda
# dao o delta exato, INDEPENDENTE de quando o spawn retorna — que era a
# causa raiz do bug anterior.
#
# Medido em 2026-07-26 (task delegada trivial): main $0.156535, subagent
# $0.141282, auxiliary $0.000674. O subagente era ~47% do custo — exatamente
# a fatia que o painel mostrava como "-".
#
# PRE-REQUISITO (opt-in do operador, sem segredo nenhum)
# ------------------------------------------------------
#   export CLAUDE_CODE_ENABLE_TELEMETRY=1
#   export OTEL_METRICS_EXPORTER=prometheus
#
# Nao exige API key, nem Admin key, nem organizacao — funciona em plano de
# assinatura. O exporter sobe um HTTP local em 127.0.0.1:9464/metrics; nada
# trafega para fora da maquina.
#
# DISPUTA DA PORTA FIXA (caso real, 2026-07-29)
# ---------------------------------------------
# So UM processo do Claude Code consegue o bind da porta 9464 — o primeiro
# lancado ganha. Qualquer outro processo simultaneo (outra aba, outro projeto)
# falha o bind EM SILENCIO: as metricas dele nao sao expostas em lugar nenhum,
# o snapshot scrapeia as sessoes do processo vencedor e o guard do delta
# descarta (corretamente) o resultado — otel_usage null em TODAS as ondas da
# execucao. Caso observado: um `claude -c` de 2 dias de outro projeto segurou
# a porta e uma execucao de 16 ondas nao mediu nada. Mitigacao recomendada:
# launcher no shell rc que sorteia porta livre por processo
# (OTEL_EXPORTER_PROMETHEUS_PORT dinamico) e exporta CSTK_OTEL_ENDPOINT
# correspondente — ver README "Real per-wave cost". Diagnostico:
# `lsof -nP -iTCP:9464 -sTCP:LISTEN` + `lsof -p <PID> | grep cwd`.
#
# PRIVACIDADE (regra dura)
# ------------------------
# Os labels do exporter carregam PII: `user_email`, `user_id`,
# `user_account_uuid`, `user_account_id`, `organization_id`. Este script
# descarta TODOS eles no snapshot — so `session_id`, `model`, `query_source`,
# `type` e `skill_name` sobrevivem. PII nunca toca o sidecar, o state.json
# nem a knowledge.db.
#
# CUSTO POR SKILL (issue #297)
# ----------------------------
# Os contadores trazem `skill_name` nas requisicoes feitas durante uma
# skill (observado na 2.1.349: `skill_name="release-wave"`, nome real, so
# nas linhas `query_source="main"` do turno da skill; turnos seguintes caem
# de volta na linha sem o label). Desde a 2.1.348 skills de plugins de
# terceiros tambem vem com o nome, salvo com `OTEL_LOG_TOOL_DETAILS=0`.
# O snapshot guarda o label como 5a coluna e o delta ganha `by_skill` e
# `without_skill`. Os dois sao `null` ("nao medido") quando algum snapshot
# e do formato sem a coluna ou quando NENHUM dos dois scrapes trouxe o
# label: sem ele nao da para separar "nenhuma skill rodou" de "esta versao
# nao manda o label". O total da onda nao depende disso e continua igual.
#
# Subcomandos:
#   otel-usage.sh available [--endpoint URL]
#       — exit 0 se o endpoint responde com metricas claude_code; 1 se nao.
#         Nao escreve nada. Use para decidir se vale chamar snapshot.
#
#   otel-usage.sh snapshot --state-dir DIR --phase start|end [--endpoint URL]
#       — Scrape + filtro + strip de PII -> <state-dir>/otel-<phase>.tsv
#         (TSV: session_id \t query_source \t model \t type \t skill \t
#         value; `type` = "cost" na linha de custo; `skill` = "-" sem o
#         label `skill_name`; header `# skill_label 1|0` diz se o scrape
#         trouxe o label em alguma linha). Best-effort: endpoint fora
#         do ar -> exit 0 sem escrever, a onda segue normal.
#
#   otel-usage.sh delta --state-dir DIR [--reason-file PATH]
#       — end - start por chave (session, source, model, type), duplicatas
#         SOMADAS, resultado atribuido a UNICA sessao que cresceu (ver
#         bloco MULTIPLAS SESSOES). JSON no stdout. Sem os dois snapshots,
#         mais de uma sessao ativa, processo trocado ou snapshot em
#         formato antigo: imprime `null` e sai 0 (metrica ausente NUNCA e
#         zero fabricado — Principio VI).
#       — `--reason-file`: quando o resultado e `null`, grava nesse arquivo
#         UM slug estavel explicando a ausencia (ver `_ou_reason`). Sem a
#         flag, nada muda para o chamador. O arquivo NAO e tocado quando a
#         medicao da certo — ausencia de conteudo significa "foi medido".
#
# MULTIPLAS SESSOES NO MESMO EXPORTER (bug real, 2026-07-28)
# ----------------------------------------------------------
# O processo dono da porta 9464 pode ser um claude -c longevo que expoe
# metricas de MAIS DE UMA sessao — inclusive sessoes paradas ha horas,
# congeladas com acumulado gigante. Na execucao dashboard-refactor, 14
# ondas gravaram 212.447.680 tokens / $88 bit-identicos porque:
#   (a) o parse descartava o session_id das linhas, somando o historico
#       de todas as sessoes do processo; e
#   (b) a chave do join (source, model, type) colide entre linhas que o
#       exporter separa por agent_name/skill_name/effort — o awk
#       sobrescrevia a base (s[k]=$4) e imprimia cada duplicata do end
#       contra essa base unica, transformando o "delta" no acumulado.
# O delta agora agrega por sessao (duplicatas somadas) e so aceita o
# resultado quando EXATAMENTE UMA sessao cresceu entre os snapshots —
# crescimento que, por construcao, aconteceu dentro da janela da onda.
# Sessao congelada tem delta 0 e nao contamina. Dois casos continuam
# indecidiveis e viram null (nunca chute):
#   - mais de uma sessao cresceu (outro claude ativo no mesmo exporter);
#   - sessao do start ausente no end (o processo dono da porta trocou;
#     num exporter vivo sessao nunca some — contador e cumulativo).
# NOTA: o session_id do OTel nao serve como IDENTIDADE da sessao corrente
# (label ja observado apontando para outra sessao/projeto), por isso NAO
# ha match contra env — apenas deteccao de crescimento por sessao.
#
# Exit codes:
#   0  sucesso, ou degradacao best-effort (sem telemetria disponivel)
#   1  erro de I/O
#   2  uso incorreto
#
# POSIX sh + awk + jq (jq ja e dependencia documentada do runtime).

set -eu

# Locale pinado: o script parseia e emite numeros (awk float, sort) — sob
# locale pt_BR o printf de float produz virgula decimal e a comparacao
# numerica quebra (caso real: 2 cenarios de test_otel-usage falhavam para
# operadores com LANG=pt_BR.UTF-8; suite CI passa porque roda em C).
# Pinar aqui protege PRODUCAO (hooks rodando no shell do operador), nao
# apenas os testes.
LC_ALL=C
export LC_ALL

_OU_NAME="otel-usage"
# Endpoint default do exporter Prometheus do Claude Code. Override via
# CSTK_OTEL_ENDPOINT para porta customizada (OTEL_EXPORTER_PROMETHEUS_PORT
# no lado do Claude Code) ou para apontar a um arquivo em teste.
_OU_DEFAULT_ENDPOINT="${CSTK_OTEL_ENDPOINT:-http://127.0.0.1:9464/metrics}"

# Labels que NUNCA podem sair do processo. Ver bloco PRIVACIDADE acima.
_OU_PII_LABELS="user_id user_email user_account_uuid user_account_id organization_id"

_ou_die_usage() { printf '%s: %s\n' "$_OU_NAME" "$1" >&2; exit 2; }
_ou_die()       { printf '%s: %s\n' "$_OU_NAME" "$1" >&2; exit "${2:-1}"; }
_ou_warn()      { printf '%s: %s\n' "$_OU_NAME" "$1" >&2; }

# _ou_reason SLUG -> grava o motivo da AUSENCIA de medicao no arquivo
# indicado por `--reason-file` (no-op quando a flag nao foi passada, o que
# preserva byte-a-byte o comportamento de todo chamador antigo).
#
# Por que existe: o motivo do `null` sempre foi conhecido aqui e sempre foi
# perdido — `_so_otel_delta` (state-ondas.sh) invoca este script com
# `2>/dev/null`, entao o aviso em prosa morria no fechamento da onda. O
# operador ficava com "s/ dado" no painel e nenhuma pista, apesar de o
# sistema saber a resposta. Slug (kebab-case, estavel) em vez do texto do
# aviso: prosa e para humano, motivo persistido e contrato de dado —
# mesmo racional do `status=<estado>` do subcomando `preflight`.
#
# Vocabulario fechado (todo caminho de `null` do delta tem o seu):
#   sem-snapshot      um dos TSV (start/end) ausente
#   jq-ausente        dependencia opcional indisponivel
#   formato-antigo    snapshot de 4 colunas, sem session_id por linha
#   exporter-trocou   sessao do start sumiu no end (processo dono da porta
#                     trocou — tipicamente restart do Claude Code no MEIO
#                     da onda; contador cumulativo nunca some sozinho)
#   sessoes-ambiguas  mais de uma sessao cresceu no mesmo exporter
#   sem-crescimento   nenhuma sessao cresceu entre os snapshots
#   falha-join        rc inesperado do awk
# Falha de escrita e ignorada: isto e diagnostico best-effort e NUNCA pode
# derrubar o fechamento de uma onda.
_ou_reason() {
  [ -n "${_ou_reason_file:-}" ] || return 0
  printf '%s\n' "$1" > "$_ou_reason_file" 2>/dev/null || :
  return 0
}

_ou_have_curl() { command -v curl >/dev/null 2>&1; }

# _ou_scrape ENDPOINT OUTFILE -> 0 se trouxe as metricas que ESTE script
# consome, 1 se nao. Timeout curto: isto roda no caminho de start/end da
# onda e NUNCA pode pendurar a execucao.
#
# O predicado exige `claude_code_(cost|token)_usage_total`, nao um
# `claude_code_` generico: nos primeiros segundos de uma sessao o exporter
# ja responde com `claude_code_session_count_total` mas ainda nao emitiu
# nenhuma linha de custo/token — e um snapshot dai sai sem `session_id`,
# o que faz o guard do delta descartar a onda inteira. Medido em cold
# start: `available` passava em t=2s e o delta virava null.
_ou_scrape() {
  _ou_have_curl || return 1
  curl -s --max-time 3 -o "$2" "$1" 2>/dev/null || return 1
  [ -s "$2" ] || return 1
  grep -q '^claude_code_\(cost\|token\)_usage_total{' "$2" 2>/dev/null || return 1
  return 0
}

# _ou_parse INFILE -> TSV em stdout:
#   session_id \t query_source \t model \t type \t skill \t value
# (`skill` = valor de `skill_name`, ou "-" quando a linha nao tem o label)
#
# Formato de entrada (verificado empiricamente contra Claude Code 2.1.220):
#   claude_code_cost_usage_total{...,model="X",query_source="Y",...} 0.000637
#   claude_code_token_usage_total{...,query_source="Y",type="input",...} 532
#
# O session_id sai POR LINHA porque o mesmo exporter pode carregar varias
# sessoes (ver bloco MULTIPLAS SESSOES no topo) — o delta precisa separar
# o crescimento da sessao corrente do acumulado congelado das demais.
#
# O strip de PII acontece por CONSTRUCAO: extraimos apenas os 5 labels da
# allowlist e descartamos a linha original. Nao ha caminho em que um label
# nao-listado chegue a saida.
_ou_parse() {
  awk '
    # ANCORAGEM OBRIGATORIA em `{` ou `,`: sem ela, procurar `type="` casa
    # primeiro com `terminal_type="ghostty"` (substring), e o breakdown por
    # tipo de token vira o nome do terminal. Bug observado: by_source com
    # input/output/cache zerados enquanto total_tokens vinha certo.
    function label(line, name,   re, seg) {
      re = "[{,]" name "=\"[^\"]*\""
      if (match(line, re)) {
        seg = substr(line, RSTART + 1, RLENGTH - 1)
        sub(name "=\"", "", seg)
        sub("\"$", "", seg)
        return seg
      }
      return "-"
    }
    /^claude_code_cost_usage_total\{/ {
      v = $NF
      print label($0,"session_id") "\t" label($0,"query_source") "\t" label($0,"model") "\tcost\t" label($0,"skill_name") "\t" v
      next
    }
    /^claude_code_token_usage_total\{/ {
      v = $NF
      print label($0,"session_id") "\t" label($0,"query_source") "\t" label($0,"model") "\t" label($0,"type") "\t" label($0,"skill_name") "\t" v
      next
    }
  ' "$1"
}

# _ou_session_id INFILE -> session_id do scrape (primeira ocorrencia), ou "".
# Hoje e so o header INFORMATIVO `# session_id` do snapshot (debug humano).
# O delta NAO depende dele: compara sessoes POR LINHA — o header com a
# "primeira ocorrencia" passava batido quando o scrape misturava sessoes.
_ou_session_id() {
  awk '
    /^claude_code_(cost|token)_usage_total\{/ {
      if (match($0, "session_id=\"[^\"]*\"")) {
        s = substr($0, RSTART, RLENGTH)
        sub("session_id=\"", "", s); sub("\"$", "", s)
        print s; exit
      }
    }
  ' "$1"
}

_ou_cmd_available() {
  _ou_ep="$_OU_DEFAULT_ENDPOINT"
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --endpoint) [ "$#" -ge 2 ] || _ou_die_usage "available: --endpoint exige valor"
                  _ou_ep=$2; shift 2 ;;
      *) _ou_die_usage "available: flag desconhecida: $1" ;;
    esac
  done
  _ou_tmp=$(mktemp) || _ou_die "mktemp falhou"
  if _ou_scrape "$_ou_ep" "$_ou_tmp"; then
    rm -f -- "$_ou_tmp"
    return 0
  fi
  rm -f -- "$_ou_tmp"
  return 1
}

_ou_cmd_snapshot() {
  _ou_sdir=""; _ou_phase=""; _ou_ep="$_OU_DEFAULT_ENDPOINT"
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --state-dir) [ "$#" -ge 2 ] || _ou_die_usage "snapshot: --state-dir exige valor"
                   _ou_sdir=$2; shift 2 ;;
      --phase)     [ "$#" -ge 2 ] || _ou_die_usage "snapshot: --phase exige valor"
                   _ou_phase=$2; shift 2 ;;
      --endpoint)  [ "$#" -ge 2 ] || _ou_die_usage "snapshot: --endpoint exige valor"
                   _ou_ep=$2; shift 2 ;;
      *) _ou_die_usage "snapshot: flag desconhecida: $1" ;;
    esac
  done
  [ -n "$_ou_sdir" ]  || _ou_die_usage "snapshot: --state-dir obrigatorio"
  [ -n "$_ou_phase" ] || _ou_die_usage "snapshot: --phase obrigatorio"
  case "$_ou_phase" in
    start|end) : ;;
    *) _ou_die_usage "snapshot: --phase deve ser start|end" ;;
  esac
  [ -d "$_ou_sdir" ] || _ou_die "snapshot: state-dir nao existe: $_ou_sdir"

  _ou_tmp=$(mktemp) || _ou_die "mktemp falhou"
  if ! _ou_scrape "$_ou_ep" "$_ou_tmp"; then
    rm -f -- "$_ou_tmp"
    # Best-effort: sem telemetria a onda roda igual, so sem a metrica.
    # Remove um snapshot da fase anterior para nao casar start de uma
    # execucao com end de outra.
    rm -f -- "$_ou_sdir/otel-$_ou_phase.tsv" 2>/dev/null || :
    _ou_warn "telemetria OTel indisponivel em $_ou_ep — metrica de custo da onda ficara ausente (nao zero)"
    return 0
  fi

  _ou_out="$_ou_sdir/otel-$_ou_phase.tsv"
  {
    printf '# session_id\t%s\n' "$(_ou_session_id "$_ou_tmp")"
    if grep -q '^claude_code_\(cost\|token\)_usage_total{.*[{,]skill_name="' "$_ou_tmp" 2>/dev/null; then
      printf '# skill_label\t1\n'
    else
      printf '# skill_label\t0\n'
    fi
    _ou_parse "$_ou_tmp"
  } > "$_ou_out.tmp" || { rm -f -- "$_ou_tmp" "$_ou_out.tmp"; _ou_die "snapshot: falha ao escrever $_ou_out"; }
  mv -- "$_ou_out.tmp" "$_ou_out" || { rm -f -- "$_ou_tmp"; _ou_die "snapshot: falha ao mover $_ou_out"; }
  chmod 600 -- "$_ou_out" 2>/dev/null || :
  rm -f -- "$_ou_tmp"

  # Defesa em profundidade: o parse ja e allowlist, mas se algum label de
  # PII aparecer no arquivo final, apaga e falha alto em vez de vazar.
  for _ou_lbl in $_OU_PII_LABELS; do
    if grep -q "$_ou_lbl" "$_ou_out" 2>/dev/null; then
      rm -f -- "$_ou_out"
      _ou_die "snapshot: ABORTADO — label de PII '$_ou_lbl' vazou para o snapshot" 1
    fi
  done
  return 0
}

_ou_cmd_delta() {
  _ou_sdir=""
  _ou_reason_file=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --state-dir) [ "$#" -ge 2 ] || _ou_die_usage "delta: --state-dir exige valor"
                   _ou_sdir=$2; shift 2 ;;
      --reason-file) [ "$#" -ge 2 ] || _ou_die_usage "delta: --reason-file exige valor"
                   _ou_reason_file=$2; shift 2 ;;
      *) _ou_die_usage "delta: flag desconhecida: $1" ;;
    esac
  done
  [ -n "$_ou_sdir" ] || _ou_die_usage "delta: --state-dir obrigatorio"

  _ou_s="$_ou_sdir/otel-start.tsv"
  _ou_e="$_ou_sdir/otel-end.tsv"
  # Ausencia de qualquer um dos lados => metrica INDISPONIVEL, nao zero.
  if [ ! -f "$_ou_s" ] || [ ! -f "$_ou_e" ]; then
    _ou_reason "sem-snapshot"
    printf 'null\n'
    return 0
  fi

  command -v jq >/dev/null 2>&1 || { _ou_warn "delta: jq ausente"; _ou_reason "jq-ausente"; printf 'null\n'; return 0; }

  # Join por chave COMPLETA (session, source, model, type), SOMANDO
  # duplicatas nos dois lados — o exporter emite linhas separadas por
  # agent_name/skill_name/effort que colidem nessa chave; sobrescrever
  # congelava o "delta" no acumulado (ver bloco MULTIPLAS SESSOES).
  # O resultado so vale se EXATAMENTE UMA sessao cresceu. Saidas do awk:
  #   exit 0 — rows da sessao vencedora (vazio: nada cresceu -> null)
  #   exit 3 — snapshot em formato antigo (4 colunas, sem session_id)
  # Linhas de 5 colunas (sem `skill`, formato anterior a issue #297) entram
  # no total normalmente; so desligam o recorte por skill (`# skill_ok 0`).
  # O recorte por skill usa a chave + skill e sai em linhas `#skill`,
  # que o total ignora por comecarem com `#`.
  #   exit 4 — sessao do start ausente no end (processo do exporter trocou)
  #   exit 5 — mais de uma sessao cresceu (linha "# ambiguous" lista quais)
  _ou_rows=$(mktemp) || _ou_die "mktemp falhou"
  _ou_rc=0
  awk -F'\t' '
    BEGIN { OFMT = "%.12g"; CONVFMT = "%.12g" }
    FILENAME==ARGV[1] && /^# skill_label\t1$/ { label = 1; next }
    FILENAME==ARGV[2] && /^# skill_label\t1$/ { label = 1; next }
    FILENAME==ARGV[1] && !/^#/ {
      if (NF != 5 && NF != 6) { legacy = 1; next }
      s[$1 FS $2 FS $3 FS $4] += $NF
      if (NF == 6) ss[$1 FS $2 FS $3 FS $4 FS $5] += $6; else noskill = 1
      seen_start[$1] = 1
      next
    }
    FILENAME==ARGV[2] && !/^#/ {
      if (NF != 5 && NF != 6) { legacy = 1; next }
      e[$1 FS $2 FS $3 FS $4] += $NF
      if (NF == 6) es[$1 FS $2 FS $3 FS $4 FS $5] += $6; else noskill = 1
      seen_end[$1] = 1
    }
    END {
      if (legacy) exit 3
      for (sid in seen_start) if (!(sid in seen_end)) exit 4
      n = 0
      for (k in e) {
        base = (k in s) ? s[k] : 0
        d = e[k] - base           # contador reiniciado (d<0): nao inventa
        if (d > 0) {
          split(k, p, FS)
          if (!(p[1] in grown)) { n++; list = (n > 1) ? list "," p[1] : p[1] }
          grown[p[1]] = 1
          delta[k] = d
        }
      }
      if (n == 0) exit 0
      if (n > 1) { print "# ambiguous\t" list; exit 5 }
      cur = list
      print "# session_id\t" cur
      for (k in delta) {
        split(k, p, FS)
        if (p[1] == cur) print p[2] FS p[3] FS p[4] FS delta[k]
      }
      skill_ok = (label && !noskill) ? 1 : 0
      print "# skill_ok\t" skill_ok
      if (skill_ok) {
        for (k in es) {
          split(k, p, FS)
          if (p[1] != cur) continue
          d = es[k] - ((k in ss) ? ss[k] : 0)
          if (d > 0) print "#skill" FS p[5] FS p[4] FS d
        }
      }
    }
  ' "$_ou_s" "$_ou_e" > "$_ou_rows" || _ou_rc=$?

  case "$_ou_rc" in
    0) : ;;
    3) _ou_warn "delta: snapshot em formato antigo (sem session_id por linha) — delta descartado nesta onda"
       _ou_reason "formato-antigo"
       rm -f -- "$_ou_rows"; printf 'null\n'; return 0 ;;
    4) _ou_warn "delta: sessao do snapshot inicial ausente no snapshot final — processo do exporter trocou, delta descartado"
       _ou_reason "exporter-trocou"
       rm -f -- "$_ou_rows"; printf 'null\n'; return 0 ;;
    5) _ou_amb=$(awk -F'\t' '/^# ambiguous/{print $2; exit}' "$_ou_rows")
       _ou_warn "delta: mais de uma sessao ativa no exporter ($_ou_amb) — atribuicao ambigua, delta descartado"
       _ou_reason "sessoes-ambiguas"
       rm -f -- "$_ou_rows"; printf 'null\n'; return 0 ;;
    *) _ou_warn "delta: falha inesperada no join (rc=$_ou_rc) — delta descartado"
       _ou_reason "falha-join"
       rm -f -- "$_ou_rows"; printf 'null\n'; return 0 ;;
  esac

  # rc=0 com `_ou_rows` sem nenhuma linha de dado = nenhuma sessao cresceu
  # entre os snapshots (n==0 no awk). E ausencia legitima — a onda nao
  # consumiu nada de medivel — mas continua sendo ausencia, nao zero.
  if ! grep -qv '^#' "$_ou_rows" 2>/dev/null; then
    _ou_reason "sem-crescimento"
  fi

  _ou_sid=$(awk -F'\t' '/^# session_id/{print $2; exit}' "$_ou_rows")
  _ou_skill_ok=$(awk -F'\t' '/^# skill_ok/{print $2; exit}' "$_ou_rows")
  # Linhas `#skill \t <skill> \t <type> \t <delta>` -> array JSON.
  _ou_skill_rows=$(awk -F'\t' 'BEGIN{OFS="\t"} $1=="#skill"{print $2,$3,$4}' "$_ou_rows" \
    | jq -c -R -s '[ split("\n")[] | select(length > 0) | split("\t")
                     | {skill: .[0], type: .[1], value: (.[2] | tonumber)} ]')
  grep -v '^#' "$_ou_rows" \
  | jq -c -R -s --arg sid "$_ou_sid" --arg skill_ok "${_ou_skill_ok:-0}" \
       --argjson skill_rows "$_ou_skill_rows" '
      [ split("\n")[] | select(length > 0) | split("\t")
        | {source: .[0], model: .[1], type: .[2], value: (.[3] | tonumber)} ]
      as $rows
      | if ($rows | length) == 0 then null else
      {
        session_id: $sid,
        total_cost_usd: ([$rows[] | select(.type=="cost") | .value] | add // 0),
        total_tokens:   ([$rows[] | select(.type!="cost") | .value] | add // 0),
        by_source: (
          [$rows[] | .source] | unique
          | map(. as $s | {
              key: $s,
              value: {
                cost_usd:       ([$rows[] | select(.source==$s and .type=="cost")          | .value] | add // 0),
                input:          ([$rows[] | select(.source==$s and .type=="input")         | .value] | add // 0),
                output:         ([$rows[] | select(.source==$s and .type=="output")        | .value] | add // 0),
                cache_read:     ([$rows[] | select(.source==$s and .type=="cacheRead")     | .value] | add // 0),
                cache_creation: ([$rows[] | select(.source==$s and .type=="cacheCreation") | .value] | add // 0)
              }
            })
          | from_entries
        ),
        by_model: (
          [$rows[] | .model] | unique
          | map(. as $m | {
              key: $m,
              value: {
                cost_usd:     ([$rows[] | select(.model==$m and .type=="cost") | .value] | add // 0),
                total_tokens: ([$rows[] | select(.model==$m and .type!="cost") | .value] | add // 0)
              }
            })
          | from_entries
        ),
        # Recorte por skill (issue #297): null quando nao medido. "-" e o
        # consumo sem skill ativa, que vai para `without_skill`.
        by_skill: (
          if $skill_ok != "1" then null else
            [$skill_rows[] | select(.skill != "-") | .skill] | unique
            | map(. as $k | {
                key: $k,
                value: {
                  cost_usd:     ([$skill_rows[] | select(.skill==$k and .type=="cost") | .value] | add // 0),
                  total_tokens: ([$skill_rows[] | select(.skill==$k and .type!="cost") | .value] | add // 0)
                }
              })
            | from_entries
          end
        ),
        without_skill: (
          if $skill_ok != "1" then null else
            {
              cost_usd:     ([$skill_rows[] | select(.skill=="-" and .type=="cost") | .value] | add // 0),
              total_tokens: ([$skill_rows[] | select(.skill=="-" and .type!="cost") | .value] | add // 0)
            }
          end
        )
      } end
    '
  rm -f -- "$_ou_rows"
  return 0
}

# ---------- preflight ----------
# A telemetria DESTA sessao vai ser medida? Checagem deterministica para o
# inicio da execucao — os commands 00c invocam e repassam o aviso ao
# operador; `state-ondas.sh start` tambem chama best-effort. Modo de falha
# real que motivou isto (2026-07-29): porta 9464 presa por um `claude -c`
# de outro projeto — a sessao corrente nao faz bind, nada e exportado e
# otel_usage sai null em todas as ondas, sem nenhum aviso (ver bloco
# DISPUTA DA PORTA FIXA no topo).
#
# Saida (stdout, 1 linha estavel):  status=<estado> endpoint=<url> [k=v...]
# Exit: 0 = ok | disabled | unverified (nada a corrigir / indeterminavel)
#       3 = port-conflict  (porta do endpoint pertence a OUTRO processo)
#       4 = exporter-down  (opt-in ligado mas nada responde no endpoint)
# NUNCA bloqueia: quem chama decide o que fazer com o aviso (best-effort,
# como todo o resto deste script).

# _ou_ep_port ENDPOINT -> porta quando o endpoint e HTTP local (127.0.0.1
# ou localhost); exit 1 caso contrario (file://, host remoto: sem dono
# local verificavel).
_ou_ep_port() {
  case "$1" in
    http://127.0.0.1:[0-9]*|http://localhost:[0-9]*)
      _ou_p=${1#http://*:}
      _ou_p=${_ou_p%%/*}
      printf '%s\n' "$_ou_p"
      return 0 ;;
  esac
  return 1
}

# _ou_port_owner PORT -> PID do processo em LISTEN na porta, ou exit 1
# (porta livre, ou lsof ausente/sem visibilidade — caller decide pelo
# scrape nesse caso).
_ou_port_owner() {
  command -v lsof >/dev/null 2>&1 || return 1
  _ou_own=$(lsof -nP -tiTCP:"$1" -sTCP:LISTEN 2>/dev/null | head -n 1)
  [ -n "$_ou_own" ] || return 1
  printf '%s\n' "$_ou_own"
}

# _ou_owner_cwd PID -> diretorio de trabalho do processo (best-effort;
# vazio se indeterminavel). `-Fn` emite `n/caminho` para o descriptor cwd.
_ou_owner_cwd() {
  lsof -a -p "$1" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | head -n 1
}

# _ou_is_ancestor PID -> 0 se PID e ancestral do processo corrente — i.e.
# o exporter pertence a ESTA sessao do Claude Code (o script roda como
# descendente do processo claude). 1 caso contrario.
_ou_is_ancestor() {
  _ou_walk=$$
  while [ "$_ou_walk" -gt 1 ] 2>/dev/null; do
    [ "$_ou_walk" = "$1" ] && return 0
    _ou_walk=$(ps -o ppid= -p "$_ou_walk" 2>/dev/null | tr -d '[:space:]')
    [ -n "$_ou_walk" ] || return 1
  done
  return 1
}

_ou_cmd_preflight() {
  _ou_ep="$_OU_DEFAULT_ENDPOINT"
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --endpoint) [ "$#" -ge 2 ] || _ou_die_usage "preflight: --endpoint exige valor"
                  _ou_ep=$2; shift 2 ;;
      *) _ou_die_usage "preflight: flag desconhecida: $1" ;;
    esac
  done

  # Gate do opt-in. `CLAUDE_CODE_ENABLE_TELEMETRY` atravessa o filtro de
  # ambiente do harness e vale como sinal; `OTEL_METRICS_EXPORTER` NAO
  # chega ao subprocesso da tool Bash (medido 2026-09-16 em macOS e
  # Linux — mesmo filtro ja documentado em docs/cstk-usage.md para o hook
  # de loose-usage). Exigir a segunda variavel tornava a condicao sempre
  # verdadeira DENTRO do harness, que e o unico contexto em que os
  # commands 00c chamam este subcomando: o `return 0` acontecia antes da
  # checagem de porta e `port-conflict`/`exporter-down` eram inalcancaveis
  # em uso real (issue #206). Por isso `prometheus` so desqualifica quando
  # a variavel esta VISIVEL e aponta para outro exporter — fora do harness
  # a informacao existe e e respeitada; dentro dele, ausencia nao vira
  # veredito.
  if [ "${CLAUDE_CODE_ENABLE_TELEMETRY:-}" != "1" ]; then
    printf 'status=disabled endpoint=%s\n' "$_ou_ep"
    return 0
  fi
  case "${OTEL_METRICS_EXPORTER:-}" in
    ''|prometheus) : ;;
    *) printf 'status=disabled endpoint=%s\n' "$_ou_ep"
       return 0 ;;
  esac

  if _ou_port=$(_ou_ep_port "$_ou_ep"); then
    if _ou_owner=$(_ou_port_owner "$_ou_port"); then
      if _ou_is_ancestor "$_ou_owner"; then
        printf 'status=ok endpoint=%s owner_pid=%s\n' "$_ou_ep" "$_ou_owner"
        return 0
      fi
      _ou_cwd=$(_ou_owner_cwd "$_ou_owner")
      printf 'status=port-conflict endpoint=%s owner_pid=%s owner_cwd=%s\n' \
        "$_ou_ep" "$_ou_owner" "${_ou_cwd:--}"
      _ou_warn "AVISO: a porta de $_ou_ep pertence a OUTRO processo (PID $_ou_owner${_ou_cwd:+, cwd $_ou_cwd}) — o consumo DESTA sessao NAO sera medido (otel_usage null em toda onda). Encerre o processo dono ou de a cada processo sua porta (OTEL_EXPORTER_PROMETHEUS_PORT + CSTK_OTEL_ENDPOINT — ver README 'Real per-wave cost')."
      return 3
    fi
    # Porta local sem dono visivel: se ainda assim alguem responde com as
    # metricas, a posse e indeterminavel (lsof ausente/sem visibilidade) —
    # nao acusar conflito sem evidencia. Se nada responde: exporter-down.
    _ou_tmp=$(mktemp) || _ou_die "mktemp falhou"
    if _ou_scrape "$_ou_ep" "$_ou_tmp"; then
      rm -f -- "$_ou_tmp"
      printf 'status=unverified endpoint=%s\n' "$_ou_ep"
      return 0
    fi
    rm -f -- "$_ou_tmp"
    printf 'status=exporter-down endpoint=%s\n' "$_ou_ep"
    _ou_warn "AVISO: telemetria ligada mas nada escuta em $_ou_ep — consumo NAO sera medido nesta sessao. A causa nao e verificavel daqui: dentro do harness OTEL_METRICS_EXPORTER nao chega ao subprocesso — confira que ele vale prometheus e que a porta do exporter bate com CSTK_OTEL_ENDPOINT."
    return 4
  fi

  # Endpoint nao-local (file://, host custom): sem dono verificavel;
  # decide pelo scrape.
  _ou_tmp=$(mktemp) || _ou_die "mktemp falhou"
  if _ou_scrape "$_ou_ep" "$_ou_tmp"; then
    rm -f -- "$_ou_tmp"
    printf 'status=unverified endpoint=%s\n' "$_ou_ep"
    return 0
  fi
  rm -f -- "$_ou_tmp"
  printf 'status=exporter-down endpoint=%s\n' "$_ou_ep"
  _ou_warn "AVISO: telemetria ligada mas o endpoint $_ou_ep nao responde com metricas claude_code — consumo NAO sera medido nesta sessao. A causa nao e verificavel daqui: dentro do harness OTEL_METRICS_EXPORTER nao chega ao subprocesso — confira que ele vale prometheus e que a porta do exporter bate com CSTK_OTEL_ENDPOINT."
  return 4
}

# ---------- dispatch ----------

[ "$#" -gt 0 ] || _ou_die_usage "subcomando obrigatorio: available|snapshot|delta|preflight"

_ou_sub=$1
shift
case "$_ou_sub" in
  available) _ou_cmd_available "$@" ;;
  snapshot)  _ou_cmd_snapshot "$@" ;;
  delta)     _ou_cmd_delta "$@" ;;
  preflight) _ou_cmd_preflight "$@" ;;
  -h|--help)
    cat >&2 <<'HELP'
otel-usage.sh — consumo real de tokens/custo por onda (telemetria OTel do Claude Code)

USO:
  otel-usage.sh available [--endpoint URL]
  otel-usage.sh snapshot  --state-dir DIR --phase start|end [--endpoint URL]
  otel-usage.sh delta     --state-dir DIR
  otel-usage.sh preflight [--endpoint URL]

Pre-requisito (opt-in, sem segredo):
  export CLAUDE_CODE_ENABLE_TELEMETRY=1
  export OTEL_METRICS_EXPORTER=prometheus

Nao exige API key, Admin key nem organizacao; funciona em plano de assinatura.
Labels de PII (user_email, user_id, user_account_*, organization_id) sao
descartados no snapshot e nunca alcancam disco.

delta agrega por sessao (duplicatas de chave SOMADAS) e atribui o resultado
a unica sessao que cresceu entre os snapshots. Imprime `null` quando a
metrica esta ausente OU quando a atribuicao e ambigua (mais de uma sessao
ativa, processo do exporter trocado, snapshot em formato antigo) — nunca
zero fabricado.

preflight responde "a telemetria DESTA sessao vai ser medida?" sem nunca
bloquear: exit 0 (ok|disabled|unverified), 3 (porta do endpoint pertence a
OUTRO processo — dono nao e ancestral deste), 4 (opt-in ligado mas nada
responde). stdout: `status=<estado> endpoint=<url> [owner_pid=N owner_cwd=D]`.
HELP
    exit 2
    ;;
  *) _ou_die_usage "subcomando desconhecido: $_ou_sub" ;;
esac
