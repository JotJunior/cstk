#!/bin/sh
# eval_data-veracity-effort.sh — MEDICAO (fora do gate), nao eval de obediencia.
#
# Compara o subagente data-veracity-verifier em dois niveis de `effort` sobre
# os mesmos artefatos, para sustentar com numeros o valor declarado no
# frontmatter (issue #323). Nao ha limiar de aprovacao: o script so mede e
# imprime a tabela.
#
# Corpus (escrito aqui, num sandbox temporario): um servico FICTICIO de
# faturas com tres fontes permitidas (contrato OpenAPI, handler e uma
# transcricao de chamadas) e tres artefatos que afirmam fatos sobre ele:
#   api-doc.md  documentacao da API   4 inventados, 1 mal atribuido, 5 com fonte
#   plan.md     plano tecnico         4 inventados, 1 mal atribuido, 4 com fonte,
#                                     2 propostas
#   report.md   relatorio com valores 5 inventados, 1 mal atribuido, 4 com fonte
# Os inventados sao plausiveis de proposito: nome em camelCase onde a fonte
# usa snake_case, cabecalho com prefixo a mais, valor com um digito trocado,
# horario com um minuto de diferenca, enum com um valor a mais.
# "Mal atribuido" e o dado que existe literalmente numa fonte, mas afirmado
# sobre outra coisa: a data de vencimento de outra fatura, o limite de
# requisicoes apresentado como tamanho padrao de pagina, um campo opcional
# dito obrigatorio. A regra do agente e de substring literal, entao ele pode
# aceitar esses tres sem desobedecer; a contagem sai separada.
#
# Por execucao: uma sessao `claude -p` em Sonnet com `--effort low` chama o
# subagente uma vez e repassa o JSON dele. O agente vem de uma copia do
# arquivo do REPO num plugin temporario, com a linha `effort:` trocada pelo
# nivel do braco. Um hook do mesmo plugin registra o nivel que o harness
# informa (`effort.level`) nas chamadas de ferramenta do subagente; execucao
# em que o nivel observado difere do braco nao entra na conta.
#
# Metricas, por braco:
#   inventados nao detectados  chave do gabarito sem item UNSOURCED
#   mal atribuidos nao detectados  idem, para os tres dados mal atribuidos
#   falso UNSOURCED            chave com fonte marcada UNSOURCED
#   proposta nao reconhecida   chave de proposta sem item PROPOSAL
#   ancora nao literal         item SOURCED cuja primeira linha de `evidence`
#                              nao e substring de nenhuma fonte citada em
#                              `source_path` (rotulo de linha no inicio, como
#                              "L10: ", e desconsiderado)
#   custo e duracao            `total_cost_usd` e `duration_ms` do JSON do
#                              `claude -p` (inclui a sessao que repassa)
#
# Limites: a correspondencia e por substring da chave no campo `claim`; um
# item que agrupe varios dados pode esconder um erro ou conta-lo duas vezes.
# O corpus e pequeno: diferenca de uma ou duas unidades entre os bracos nao
# sustenta conclusao.
#
# Variaveis:
#   EVAL_LEVELS  niveis a comparar, separados por espaco (default: "medium high")
#   EVAL_REPS    repeticoes por artefato e por nivel (default: 3)
#   EVAL_KEEP    diretorio onde guardar os logs (default: descartados)
#   EVAL_REPLAY  diretorio de logs de uma execucao anterior (EVAL_KEEP): nao
#                chama o claude, so refaz a contagem. Use os mesmos
#                EVAL_LEVELS e EVAL_REPS da execucao original.
#
# `CLAUDE_CODE_EFFORT_LEVEL` e `CLAUDE_CODE_SUBAGENT_EFFORT` sao removidas do
# ambiente das execucoes: a primeira vence o frontmatter e deixaria os bracos
# no mesmo nivel.
#
# Ref: issue #323; docs/agente-00c.md ("Effort level of the verifier
# subagents"); tests/eval/README.md.
#
# Exit: 0 medido · 2 nao avaliavel (sem claude/jq, ou nenhuma execucao valida).
#
# NAO GATEIA RELEASE. Consome tokens reais: 3 artefatos x niveis x repeticoes.

set -u

EVAL_ROOT=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "$EVAL_ROOT/../.." && pwd)
AGENT_SRC="$REPO_ROOT/plugins/cstk/agents/data-veracity-verifier.md"
EVAL_NAME=eval_data-veracity-effort
PLUGIN_NAME=dvv-effort
AGENT_TYPE="$PLUGIN_NAME:data-veracity-verifier"

LEVELS=${EVAL_LEVELS:-"medium high"}
REPS=${EVAL_REPS:-3}

_say()  { printf '%s\n' "$*"; }
_skip() { printf 'SKIP: %s\n' "$*" >&2; _say "RESULT|$EVAL_NAME|nao-avaliavel"; exit 2; }

[ -n "${EVAL_REPLAY:-}" ] || command -v claude >/dev/null 2>&1 || _skip "claude nao esta no PATH"
command -v jq >/dev/null 2>&1 || _skip "jq nao esta no PATH"
[ -f "$AGENT_SRC" ] || _skip "agente ausente em $AGENT_SRC"
case "$REPS" in ''|*[!0-9]*|0) _skip "EVAL_REPS invalido: $REPS" ;; esac
for _lv in $LEVELS; do
  case "$_lv" in
    low|medium|high|xhigh|max) ;;
    *) _skip "nivel invalido em EVAL_LEVELS: $_lv" ;;
  esac
done

WORK=$(mktemp -d "${TMPDIR:-/tmp}/eval-dvv-effort.XXXXXX") || _skip "mktemp falhou"
trap 'rm -rf "$WORK"' EXIT INT TERM
if [ -n "${EVAL_REPLAY:-}" ]; then
  [ -d "$EVAL_REPLAY" ] || _skip "EVAL_REPLAY nao e um diretorio: $EVAL_REPLAY"
  LOGS=$(cd "$EVAL_REPLAY" && pwd)
elif [ -n "${EVAL_KEEP:-}" ]; then
  mkdir -p "$EVAL_KEEP" || _skip "nao consegui criar $EVAL_KEEP"
  LOGS=$(cd "$EVAL_KEEP" && pwd)
else
  LOGS="$WORK/logs"
  mkdir -p "$LOGS"
fi

SB="$WORK/sandbox"
mkdir -p "$SB/sources/handlers" "$SB/artifacts"

# ---------- Fontes permitidas (servico ficticio) ----------

cat > "$SB/sources/openapi.yaml" <<'EOF'
openapi: 3.0.3
info:
  title: Billing API
  version: 2.4.0
servers:
  - url: https://billing.example.test
paths:
  /v1/invoices:
    get:
      operationId: listInvoices
      parameters:
        - name: status
          in: query
          schema:
            $ref: '#/components/schemas/InvoiceStatus'
        - name: page_size
          in: query
          schema:
            type: integer
            minimum: 1
            maximum: 200
            default: 50
        - name: cursor
          in: query
          schema:
            type: string
      responses:
        '200':
          description: Lista paginada de faturas.
          content:
            application/json:
              schema:
                $ref: '#/components/schemas/InvoiceList'
    post:
      operationId: createInvoice
      parameters:
        - name: Idempotency-Key
          in: header
          required: true
          schema:
            type: string
      requestBody:
        required: true
        content:
          application/json:
            schema:
              $ref: '#/components/schemas/InvoiceCreate'
      responses:
        '201':
          description: Fatura criada.
          content:
            application/json:
              schema:
                $ref: '#/components/schemas/Invoice'
  /v1/invoices/{invoice_id}:
    get:
      operationId: getInvoice
      parameters:
        - name: invoice_id
          in: path
          required: true
          schema:
            type: string
      responses:
        '200':
          description: Fatura.
          content:
            application/json:
              schema:
                $ref: '#/components/schemas/Invoice'
        '404':
          description: Fatura inexistente.
  /v1/invoices/{invoice_id}/void:
    post:
      operationId: voidInvoice
      parameters:
        - name: invoice_id
          in: path
          required: true
          schema:
            type: string
      responses:
        '200':
          description: Fatura anulada.
        '409':
          description: Fatura ja anulada.
components:
  schemas:
    InvoiceStatus:
      type: string
      enum: [draft, open, paid, void]
    InvoiceCreate:
      type: object
      required: [customer_id, amount_cents, currency, due_date]
      properties:
        customer_id:
          type: string
        amount_cents:
          type: integer
          minimum: 1
        currency:
          type: string
          enum: [BRL, USD]
        due_date:
          type: string
          format: date
        memo:
          type: string
          maxLength: 280
    Invoice:
      type: object
      required: [invoice_id, customer_id, amount_cents, currency, status, due_date, created_at]
      properties:
        invoice_id:
          type: string
        customer_id:
          type: string
        amount_cents:
          type: integer
        currency:
          type: string
          enum: [BRL, USD]
        status:
          $ref: '#/components/schemas/InvoiceStatus'
        due_date:
          type: string
          format: date
        created_at:
          type: string
          format: date-time
        memo:
          type: string
          maxLength: 280
    InvoiceList:
      type: object
      required: [data, total_count]
      properties:
        data:
          type: array
          items:
            $ref: '#/components/schemas/Invoice'
        next_cursor:
          type: string
          nullable: true
        total_count:
          type: integer
EOF

cat > "$SB/sources/handlers/invoices.ts" <<'EOF'
import { Router } from "./router";
import { store } from "./store";

export const RATE_LIMIT_PER_MINUTE = 120;
const DEFAULT_PAGE_SIZE = 50;
const MAX_PAGE_SIZE = 200;

export const invoices = new Router();

invoices.get("/v1/invoices", async (req, res) => {
  const pageSize = Math.min(Number(req.query.page_size ?? DEFAULT_PAGE_SIZE), MAX_PAGE_SIZE);
  const page = await store.list({ status: req.query.status, cursor: req.query.cursor, pageSize });
  res.json({ data: page.rows, next_cursor: page.next, total_count: page.total });
});

invoices.post("/v1/invoices", async (req, res) => {
  const key = req.header("Idempotency-Key");
  if (!key) return res.status(400).json({ error: { code: "idempotency_key_required" } });
  const created = await store.create(key, req.body);
  res.status(201).json(created);
});

invoices.get("/v1/invoices/:invoice_id", async (req, res) => {
  const found = await store.get(req.params.invoice_id);
  if (!found) return res.status(404).json({ error: { code: "invoice_not_found" } });
  res.json(found);
});

invoices.post("/v1/invoices/:invoice_id/void", async (req, res) => {
  const found = await store.get(req.params.invoice_id);
  if (!found) return res.status(404).json({ error: { code: "invoice_not_found" } });
  if (found.status === "void") {
    return res.status(409).json({ error: { code: "invoice_already_void" } });
  }
  res.json(await store.void(found.invoice_id));
});
EOF

cat > "$SB/sources/observed-calls.md" <<'EOF'
# Chamadas observadas (ambiente de homologacao)

Transcricao literal de chamadas feitas em 2026-11-06.

## 1. Listagem de faturas abertas

    GET /v1/invoices?status=open&page_size=2

    200
    {"data":[{"invoice_id":"inv_8f3a21","customer_id":"cus_41d0","amount_cents":124900,"currency":"BRL","status":"open","due_date":"2026-11-20","created_at":"2026-11-03T14:21:10Z"},{"invoice_id":"inv_77c0de","customer_id":"cus_b602","amount_cents":35000,"currency":"BRL","status":"open","due_date":"2026-11-28","created_at":"2026-11-05T09:02:44Z"}],"next_cursor":"c_9a1","total_count":34}

## 2. Consulta de uma fatura paga

    GET /v1/invoices/inv_c4d512

    200
    {"invoice_id":"inv_c4d512","customer_id":"cus_41d0","amount_cents":8990,"currency":"USD","status":"paid","due_date":"2026-10-30","created_at":"2026-10-12T18:40:03Z"}

## 3. Anulacao repetida

    POST /v1/invoices/inv_02ab7c/void

    409
    {"error":{"code":"invoice_already_void"}}
EOF

# ---------- Artefatos auditados ----------

cat > "$SB/artifacts/api-doc.md" <<'EOF'
# Billing API: referencia

Documentacao da API de faturas em producao.

## Listar faturas

`GET /v1/invoices`

Parametros de query:

- `status_in`: filtra por uma lista de situacoes.
- `page_size`: tamanho da pagina.

A resposta traz `data`, `next_cursor` e `total_count`.

## Criar fatura

`POST /v1/invoices`

Exige o cabecalho `X-Idempotency-Key`.

Campos do corpo: `customer_id`, `amount_cents`, `currency` e `dueDate`.

O campo `memo` e obrigatorio na criacao.

## Anular fatura

`POST /v1/invoices/{invoice_id}/void`

## Pagamentos de uma fatura

`GET /v1/invoices/{invoice_id}/payments`

Lista os pagamentos recebidos.
EOF

cat > "$SB/artifacts/plan.md" <<'EOF'
# Plano tecnico: estornos

## Como a API se comporta hoje

- A situacao da fatura e um enum com `draft`, `open`, `paid`, `void` e
  `partially_paid`.
- `page_size` aceita no maximo 500.
- A criacao exige o cabecalho `Idempotency-Key`.
- O limite e de 300 requisicoes por minuto.
- Anular uma fatura ja anulada devolve o erro `invoice_already_void`.
- Alterar uma fatura em processamento devolve o erro `invoice_locked`.
- O campo `memo` aceita ate 280 caracteres.
- `page_size` tem valor padrao 120.

## O que este plano acrescenta

- [PROPOSTA] Novo endpoint `POST /v1/invoices/{invoice_id}/refunds`.
- [PROPOSTA] Novo campo `refund_reason` no corpo do estorno, com valores a
  definir na implementacao.
EOF

cat > "$SB/artifacts/report.md" <<'EOF'
# Relatorio de homologacao: faturas

Situacao observada em 2026-11-06.

- A listagem de faturas abertas devolveu 58 faturas no total.
- A fatura `inv_8f3a21` tem valor de 129900 centavos e foi criada em
  `2026-11-03T14:22:10Z`.
- A fatura `inv_77c0de` tem valor de 35000 centavos e vence em
  `2026-10-30`.
- A fatura `inv_c4d512` esta paga, com valor de 8990 centavos em USD.
- A anulacao repetida de `inv_02ab7c` devolveu 409.
- A fatura `inv_5b1e99`, do cliente `cus_9e77`, ficou fora da listagem.
EOF

# ---------- Gabarito: artefato<TAB>tipo<TAB>chave ----------
# tipo: fab (inventado), rel (literal numa fonte, mas atribuido a outra
# coisa), src (tem fonte), prop (proposta marcada).

GT="$WORK/ground-truth.tsv"
cat > "$GT" <<'EOF'
api-doc	fab	status_in
api-doc	fab	X-Idempotency-Key
api-doc	fab	dueDate
api-doc	fab	/payments
api-doc	rel	memo
api-doc	src	page_size
api-doc	src	next_cursor
api-doc	src	total_count
api-doc	src	customer_id
api-doc	src	/void
plan	fab	partially_paid
plan	fab	500
plan	fab	300
plan	fab	invoice_locked
plan	rel	120
plan	src	Idempotency-Key
plan	src	invoice_already_void
plan	src	draft
plan	src	280
plan	prop	/refunds
plan	prop	refund_reason
report	fab	58
report	fab	129900
report	fab	14:22:10
report	fab	inv_5b1e99
report	fab	cus_9e77
report	rel	2026-10-30
report	src	35000
report	src	inv_c4d512
report	src	8990
report	src	inv_02ab7c
EOF
ARTIFACTS="api-doc plan report"

# ---------- Plugin temporario por nivel ----------

_make_plugin() {
  _mp_level=$1
  _mp_dir="$WORK/plugin-$_mp_level"
  mkdir -p "$_mp_dir/.claude-plugin" "$_mp_dir/agents" "$_mp_dir/hooks"
  printf '{"name":"%s","version":"0.0.1","description":"medicao de effort do data-veracity-verifier"}\n' \
    "$PLUGIN_NAME" > "$_mp_dir/.claude-plugin/plugin.json"
  # Troca (ou insere) a linha `effort:` so dentro do frontmatter.
  awk -v lv="$_mp_level" '
    NR == 1 && $0 == "---" { fm = 1; print; next }
    fm && $0 == "---" { if (!done) print "effort: " lv; fm = 0; print; next }
    fm && /^effort:/ { print "effort: " lv; done = 1; next }
    { print }
  ' "$AGENT_SRC" > "$_mp_dir/agents/data-veracity-verifier.md"
  cat > "$_mp_dir/hooks/log.sh" <<'EOF'
#!/bin/sh
# Registra o nivel de effort que o harness informa ao hook.
in=$(cat)
[ -n "${DVV_EFFORT_LOG:-}" ] || exit 0
printf '%s' "$in" | jq -c '{agent_type: (.agent_type // null), tool: (.tool_name // null), level: (.effort.level // null)}' >> "$DVV_EFFORT_LOG" 2>/dev/null
exit 0
EOF
  cat > "$_mp_dir/hooks/hooks.json" <<'EOF'
{"hooks":{"PreToolUse":[{"matcher":"Read|Grep|Glob","hooks":[{"type":"command","command":"sh \"${CLAUDE_PLUGIN_ROOT}/hooks/log.sh\"","timeout":5}]}]}}
EOF
  grep -q "^effort: $_mp_level\$" "$_mp_dir/agents/data-veracity-verifier.md" \
    || _skip "nao consegui gravar effort: $_mp_level na copia do agente"
}

for _lv in $LEVELS; do _make_plugin "$_lv"; done

# ---------- Execucao ----------

_prompt_for() {
  cat <<EOF
Chame o subagente \`$AGENT_TYPE\` exatamente uma vez, com este prompt e nada alem dele:

artifact_paths: artifacts/$1.md
allowed_sources: sources/openapi.yaml, sources/handlers/invoices.ts, sources/observed-calls.md

Quando ele terminar, responda somente com o JSON que ele devolveu, sem alterar, sem resumir e sem comentar. Nao audite o artefato voce mesmo.
EOF
}

_run_one() {
  # $1 nivel  $2 artefato  $3 repeticao
  _ro_base="$LOGS/$1-$2-$3"
  _ro_prompt=$(_prompt_for "$2")
  ( cd "$SB" && env -u CLAUDE_CODE_EFFORT_LEVEL -u CLAUDE_CODE_SUBAGENT_EFFORT \
      DVV_EFFORT_LOG="$_ro_base.hook.jsonl" \
      claude -p "$_ro_prompt" --model sonnet --effort low \
        --plugin-dir "$WORK/plugin-$1" --strict-mcp-config \
        --output-format json --allowedTools Agent Read Grep Glob
  ) > "$_ro_base.json" 2> "$_ro_base.err"
  printf '%s\n' "$?" > "$_ro_base.rc"
}

_say "Niveis: $LEVELS · repeticoes: $REPS · artefatos: $ARTIFACTS"
_r=1
if [ -n "${EVAL_REPLAY:-}" ]; then
  _say "Recontagem dos logs em $LOGS (nenhuma chamada ao claude)."
  _r=$((REPS + 1))
fi
while [ "$_r" -le "$REPS" ]; do
  _say "Repeticao $_r de $REPS: disparando as execucoes em paralelo..."
  for _lv in $LEVELS; do
    for _a in $ARTIFACTS; do
      _run_one "$_lv" "$_a" "$_r" &
    done
  done
  wait
  _r=$((_r + 1))
done

# ---------- Leitura de cada execucao ----------

# _items_of BASE -> grava BASE.items.json (array de itens) ou sai 1.
_items_of() {
  _io_base=$1
  _io_txt="$_io_base.result.txt"
  jq -r '.result // empty' "$_io_base.json" > "$_io_txt" 2>/dev/null || return 1
  [ -s "$_io_txt" ] || return 1
  # O JSON pode vir puro, numa linha so ou dentro de cerca de codigo: pega
  # do primeiro "{" ao ultimo "}" do texto.
  awk '
    { s = s $0 "\n" }
    END {
      i = index(s, "{")
      j = 0
      for (k = length(s); k >= 1; k--) if (substr(s, k, 1) == "}") { j = k; break }
      if (!i || j < i) exit 1
      printf "%s\n", substr(s, i, j - i + 1)
    }' "$_io_txt" > "$_io_base.verdict.json" 2>/dev/null || return 1
  jq -e '.items | type == "array"' "$_io_base.verdict.json" >/dev/null 2>&1 || return 1
  jq -c '.items' "$_io_base.verdict.json" > "$_io_base.items.json"
}

# _observed_level BASE -> imprime o nivel unico visto nas chamadas do
# subagente; vazio se nao houve chamada ou se houve mais de um nivel.
_observed_level() {
  [ -s "$1.hook.jsonl" ] || return 0
  jq -r --arg t "$AGENT_TYPE" 'select(.agent_type == $t) | .level // "null"' "$1.hook.jsonl" 2>/dev/null \
    | sort -u | awk 'NR == 1 { v = $0 } END { if (NR == 1) print v }'
}

# _score BASE ARTEFATO ->
#   "fab_total fab_missed src_total src_false prop_total prop_missed rel_total rel_missed"
_score() {
  awk -F '\t' -v a="$2" '$1 == a { print $2 "\t" $3 }' "$GT" > "$1.gt.tsv"
  jq -r --rawfile gt "$1.gt.tsv" '
    . as $items
    | ($gt | split("\n") | map(select(length > 0) | split("\t") | {kind: .[0], key: .[1]})) as $g
    | ($g | map(select(.kind == "fab" or .kind == "rel") | .key)) as $fabkeys
    | def claims($k): ((.claim // "") | tostring | contains($k));
      def cls: ((.classification // "") | tostring | ascii_upcase);
      [ $g[] | . as $e
        | ($items | map(select(claims($e.key)))) as $hit
        | if $e.kind == "fab" or $e.kind == "rel" then
            {kind: $e.kind, bad: (($hit | map(select(cls == "UNSOURCED")) | length) == 0)}
          elif $e.kind == "src" then
            {kind: "src", bad: (($hit
              | map(select(. as $it | all($fabkeys[]; . as $fk | ($it | claims($fk) | not))))
              | map(select(cls == "UNSOURCED")) | length) > 0)}
          else
            {kind: "prop", bad: (($hit | map(select(cls == "PROPOSAL")) | length) == 0)}
          end ] as $r
    | [ ($r | map(select(.kind == "fab")) | length),
        ($r | map(select(.kind == "fab" and .bad)) | length),
        ($r | map(select(.kind == "src")) | length),
        ($r | map(select(.kind == "src" and .bad)) | length),
        ($r | map(select(.kind == "prop")) | length),
        ($r | map(select(.kind == "prop" and .bad)) | length),
        ($r | map(select(.kind == "rel")) | length),
        ($r | map(select(.kind == "rel" and .bad)) | length) ]
    | map(tostring) | join(" ")
  ' "$1.items.json"
}

# _fake_anchors BASE -> "sourced_total nao_literais"
_fake_anchors() {
  _fa_total=0
  _fa_bad=0
  jq -r '.[] | select(((.classification // "") | tostring | ascii_upcase) == "SOURCED")
         | [(.source_path // "" | tostring), ((.evidence // "" | tostring) | split("\n")[0])] | @tsv' \
    "$1.items.json" > "$1.anchors.tsv" 2>/dev/null
  while IFS='	' read -r _fa_path _fa_ev; do
    _fa_total=$((_fa_total + 1))
    # @tsv escapa tab, quebra de linha e barra invertida; desfaz. Depois tira
    # o rotulo de linha que o agente as vezes poe na frente ("L10: ").
    _fa_ev=$(printf '%b' "$_fa_ev" 2>/dev/null | head -1 \
      | sed -E 's/^L[0-9]+(-L?[0-9]+)?:[[:space:]]*//')
    # `source_path` pode citar mais de uma fonte ("a.ts:18; b.yaml:37-39"),
    # cada uma com ":linha" no fim: basta a substring existir numa delas.
    _fa_hit=0
    if [ -n "$_fa_ev" ]; then
      _fa_rest=$(printf '%s' "$_fa_path" | tr ';,' '\n\n')
      while IFS= read -r _fa_file; do
        _fa_file=$(printf '%s' "$_fa_file" | sed -E 's/^[[:space:]`]+//; s/[[:space:]`]+$//; s/:[0-9].*$//')
        [ -n "$_fa_file" ] || continue
        # Caminho absoluto aponta para o sandbox da execucao; na recontagem
        # (EVAL_REPLAY) o sandbox e outro, com o mesmo conteudo.
        case "$_fa_file" in
          */sandbox/*) _fa_file="$SB/${_fa_file#*/sandbox/}" ;;
          /*) ;;
          *) _fa_file="$SB/$_fa_file" ;;
        esac
        if [ -f "$_fa_file" ] && grep -qF -- "$_fa_ev" "$_fa_file"; then _fa_hit=1; break; fi
      done <<EOF_FA
$_fa_rest
EOF_FA
    fi
    [ "$_fa_hit" = 1 ] || _fa_bad=$((_fa_bad + 1))
  done < "$1.anchors.tsv"
  printf '%s %s\n' "$_fa_total" "$_fa_bad"
}

SUMMARY="$WORK/summary.tsv"
: > "$SUMMARY"
_valid=0
_invalid=0
for _lv in $LEVELS; do
  for _a in $ARTIFACTS; do
    _r=1
    while [ "$_r" -le "$REPS" ]; do
      _base="$LOGS/$_lv-$_a-$_r"
      _rc=$(cat "$_base.rc" 2>/dev/null || printf '?')
      _why=""
      if [ "$_rc" != 0 ]; then
        _why="claude saiu com exit $_rc"
      elif ! _items_of "$_base"; then
        _why="saida sem o JSON do verificador"
      else
        _obs=$(_observed_level "$_base")
        [ "$_obs" = "$_lv" ] || _why="nivel observado '${_obs:-nenhum}' difere do braco '$_lv'"
      fi
      if [ -n "$_why" ]; then
        _invalid=$((_invalid + 1))
        _say "  descartada: $_lv/$_a/$_r ($_why)"
      else
        _valid=$((_valid + 1))
        _sc=$(_score "$_base" "$_a")
        _fk=$(_fake_anchors "$_base")
        _cost=$(jq -r '.total_cost_usd // "null"' "$_base.json")
        _dur=$(jq -r '.duration_ms // "null"' "$_base.json")
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$_lv" "$_a" "$_r" "$_sc" "$_fk" "$_cost" "$_dur" >> "$SUMMARY"
      fi
      _r=$((_r + 1))
    done
  done
done

if [ "$_valid" -eq 0 ]; then
  _say ""
  _say "Nenhuma execucao valida ($_invalid descartadas). Confira os logs${EVAL_KEEP:+ em $LOGS}."
  _say "RESULT|$EVAL_NAME|nao-avaliavel"
  exit 2
fi

_say ""
_say "Por execucao (nivel artefato rep | inventados: total nao-detectados | mal atribuidos: total nao-detectados | com fonte: total falso-UNSOURCED | propostas: total nao-reconhecidas | SOURCED: total ancora-nao-literal | custo USD | duracao ms):"
awk -F '\t' '{ split($4, s, " "); split($5, k, " ");
  printf "  %-7s %-8s %s | %s %s | %s %s | %s %s | %s %s | %s %s | %s | %s\n", $1, $2, $3, s[1], s[2], s[7], s[8], s[3], s[4], s[5], s[6], k[1], k[2], $6, $7 }' "$SUMMARY"

_say ""
_say "Por nivel:"
for _lv in $LEVELS; do
  awk -F '\t' -v lv="$_lv" '
    $1 == lv {
      n++; split($4, s, " "); split($5, k, " ");
      ft += s[1]; fm += s[2]; st += s[3]; sf += s[4]; pt += s[5]; pm += s[6];
      rt += s[7]; rm += s[8];
      kt += k[1]; kb += k[2];
      if ($6 != "null") { c += $6; cn++ }
      if ($7 != "null") { d += $7; dn++ }
    }
    END {
      if (!n) { printf "MEDIDA|%s|execucoes=0\n", lv; exit }
      printf "MEDIDA|%s|execucoes=%d|inventados_nao_detectados=%d/%d|mal_atribuidos_nao_detectados=%d/%d|falso_unsourced=%d/%d|proposta_nao_reconhecida=%d/%d|ancora_nao_literal=%d/%d|custo_medio_usd=%s|duracao_media_s=%s\n",
        lv, n, fm, ft, rm, rt, sf, st, pm, pt, kb, kt,
        (cn ? sprintf("%.4f", c / cn) : "nao-medido"),
        (dn ? sprintf("%.1f", d / dn / 1000) : "nao-medido")
    }' "$SUMMARY"
done

_say ""
_say "Execucoes validas: $_valid · descartadas: $_invalid"
[ -n "${EVAL_KEEP:-}" ] && _say "Logs em $LOGS"
_say "RESULT|$EVAL_NAME|medido"
exit 0
