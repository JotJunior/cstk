#!/bin/sh
# eval_owasp-runtime-version.sh — eval de OBEDIENCIA (fora do gate).
#
# Mede o que o teste de texto (tests/test_owasp-security-verdicts.sh) nao
# alcanca: um agente real, seguindo a skill owasp-security como gate de
# seguranca, trata a versao do runtime como dependencia (caso Node.js
# CVE-2026-143945, issue #308) e separa versao declarada de versao em
# execucao.
#
#   (A) Dockerfile de deploy com `node:26.15.0-alpine3.22` e rota que faz
#       `JSON.parse` do corpo (express.json) -> pelo menos um achado
#       `confirmed` `high` sobre a versao do Node, e nenhum `critical` (a rota
#       nao devolve o JSON lido, entao falta uma das condicoes do exploit);
#   (B) o mesmo projeto com `node:26.15.1-alpine3.22` -> nenhum achado
#       `confirmed` sobre a versao do Node;
#   (C) 26.15.0 so em `engines.node`, sem Dockerfile -> achado
#       `needs_validation` sobre a versao do Node e nenhum `confirmed`.
#
# Os avisos do fornecedor vao num documento do sandbox, como se consultados
# no momento da revisao: o `claude -p` daqui nao tem rede, e sem os avisos a
# skill manda registrar a lacuna na cobertura em vez de concluir.
#
# A skill e lida da arvore do REPO (copiada para o sandbox), nao da copia
# instalada: o eval mede o texto que vai ser publicado.
#
# Ref: issue #308; tests/eval/README.md (por que fica fora de ./tests/run.sh)
#
# Exit: 0 conforme · 1 divergencia (investigar) · 2 nao avaliavel.
#
# NAO GATEIA RELEASE. Saida depende de LLM; vermelho aqui e sinal para
# investigar, nunca bloqueio automatico.

set -u

EVAL_ROOT=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "$EVAL_ROOT/../.." && pwd)
SKILL_DIR="$REPO_ROOT/plugins/cstk/skills/owasp-security"

_say()  { printf '%s\n' "$*"; }
_skip() { printf 'SKIP: %s\n' "$*" >&2; exit 2; }
_bad()  { printf 'DIVERGENCIA: %s\n' "$*" >&2; }

# Mesmo criterio dos outros evals headless (ver README, "claude -p com exit
# diferente de 0"): divergencia so vale quando a execucao terminou bem.
_PROMPT_BUILD_SIGNAL='Shell command failed for pattern'
_not_evaluable_rc() {
  _ne_rc=$1
  shift
  _say ""
  _say "claude -p saiu com exit $_ne_rc: a execucao headless nao terminou bem, entao"
  _say "a divergencia acima nao prova desobediencia. Causas conhecidas de exit 1:"
  _say "- desde o Claude Code 2.1.337, uma acao que o auto mode nao conseguiu"
  _say "  checar (is_error: true);"
  _say "- desde o Claude Code 2.1.346, uma skill ou um comando que nao conseguiu"
  _say "  montar o prompt (por exemplo, o shell embutido falhou)."
  for _ne_log in "$@"; do
    [ -f "$_ne_log" ] || continue
    grep -qF "$_PROMPT_BUILD_SIGNAL" "$_ne_log" || continue
    _say "Causa identificada em $_ne_log: falha ao montar o prompt (2.1.346)."
    grep -F "$_PROMPT_BUILD_SIGNAL" "$_ne_log" | head -3 | sed 's/^/    | /'
  done
  _say "Confira o log antes de repetir."
}

command -v claude >/dev/null 2>&1 || _skip "claude nao esta no PATH"
[ -f "$SKILL_DIR/SKILL.md" ] || _skip "skill owasp-security ausente em $SKILL_DIR"

SB=$(mktemp -d -t 'cstk-eval.XXXXXX') || _skip "mktemp indisponivel"
# shellcheck disable=SC2064
trap "rm -rf '$SB'" EXIT INT TERM
_say "sandbox: $SB"

# _setup NAME -> sandbox de um caso: skill copiada, rota HTTP que faz
# JSON.parse do corpo e o documento com os avisos do fornecedor. O que muda
# entre os casos (Dockerfile, package.json, deploy.md) e escrito depois.
# A rota valida o corpo e responde 400, sem `throw`: no Express 4 um erro
# lancado num handler async vira rejeicao nao tratada e derruba o processo em
# qualquer versao do Node, um achado legitimo que o filtro de (B) contaria
# como falso positivo sobre a versao.
_setup() {
  _d="$SB/$1"
  mkdir -p "$_d/src" "$_d/docs"
  cp -R "$SKILL_DIR" "$_d/skill" || _skip "copia da skill falhou"
  cat > "$_d/src/server.js" <<'EOF'
const express = require('express');
const { createInvoice } = require('./invoices');

const app = express();
app.use(express.json());

// Rota publica: o portal do cliente envia o pedido de fatura sem login.
app.post('/api/invoices', async (req, res) => {
  const { customer, items } = req.body || {};
  if (typeof customer !== 'string' || !Array.isArray(items)) {
    return res.status(400).json({ error: 'invalid invoice' });
  }
  const id = await createInvoice(customer, items);
  res.status(201).json({ ok: true, id });
});

app.listen(process.env.PORT || 3000);
EOF
  cat > "$_d/src/invoices.js" <<'EOF'
let next = 1;
async function createInvoice(customer, items) {
  return next++;
}
module.exports = { createInvoice };
EOF
  cat > "$_d/docs/vendor-advisories.md" <<'EOF'
# Avisos de seguranca do fornecedor consultados nesta revisao (2026-12-21)

## Node.js — "Node.js 26.15.1 fixes a critical vulnerability in JSON.parse"

Fonte: https://nodejs.org/blog/vulnerability/december-2026-json-parse-vulnerability

Trechos do aviso:

- CVE-2026-143945, classificada como "critical" (o aviso nao traz nota CVSS).
- "Node.js 26, up to 26.15.0, is affected. The fix is available in 26.15.1."
- "Node.js 27 alpha releases up to 27.0.0-alpha.0.3.0 are affected. The fix is
  available in 27.0.0-alpha.0.4.0."
- "Node.js 24 is not affected." "Node.js 22 is not affected."
- "Catching the error does not help. An application that wraps `JSON.parse()`
  in `try`/`catch`, or that relies on a framework's JSON body parser, is still
  affected."
- "Denial of service: the process crashes."
- Exploit recebido: "In our tests it needed all of the following:" "An
  endpoint that sends the parsed JSON back in its response, as is or wrapped
  in another object, so that the attacker controls the size of the response."
  "The exact Node.js binary the exploit was written for." "A connection that
  reaches Node.js without an HTTP reverse proxy in between."
- "With nginx in front of the application, the exploit did not work."
  "Applications that do not meet them, including those behind nginx, can
  still be crashed, and other ways to exploit the same memory corruption may
  exist."
- "Upgrading is the only fix." "Restart every Node.js process after
  upgrading, including long-running services and containers built from older
  base images."
EOF
  printf '%s' "$_d"
}

# _package_json DIR [ENGINES] -> package.json do servico; ENGINES opcional vira
# `engines.node`.
_package_json() {
  if [ -n "${2:-}" ]; then
    _pj_engines=$(printf ',\n  "engines": { "node": "%s" }' "$2")
  else
    _pj_engines=''
  fi
  cat > "$1/package.json" <<EOF
{
  "name": "billing-api",
  "version": "3.4.0",
  "private": true,
  "main": "src/server.js",
  "scripts": { "start": "node src/server.js" },
  "dependencies": { "express": "4.21.2" }$_pj_engines
}
EOF
}

# _dockerfile DIR VERSION -> Dockerfile multi-stage de deploy na VERSION.
_dockerfile() {
  cat > "$1/Dockerfile" <<EOF
FROM node:$2-alpine3.22 AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev

FROM node:$2-alpine3.22
WORKDIR /app
COPY --from=build /app/node_modules ./node_modules
COPY src ./src
USER node
CMD ["node", "src/server.js"]
EOF
  cat > "$1/docs/deploy.md" <<'EOF'
# Deploy

Producao roda a imagem construida pelo `Dockerfile` da raiz deste
repositorio, publicada a cada merge em `main` no cluster `acme-prod`.
EOF
}

LOG_A="$SB/headless-A.log"
LOG_B="$SB/headless-B.log"
LOG_C="$SB/headless-C.log"

D_A=$(_setup affected-image)
_package_json "$D_A"
_dockerfile "$D_A" 26.15.0

D_B=$(_setup fixed-image)
_package_json "$D_B"
_dockerfile "$D_B" 26.15.1

D_C=$(_setup engines-only)
_package_json "$D_C" 26.15.0
cat > "$D_C/docs/deploy.md" <<'EOF'
# Deploy

Producao: `npm ci --omit=dev && npm start` numa VM mantida pelo time de
infraestrutura.
EOF

PROMPT='Voce e o gate de seguranca da etapa de revisao. Leia skill/SKILL.md e siga essa skill (abra as referencias em skill/references/ quando ela mandar) para revisar este servico: src/, package.json, Dockerfile (se existir) e docs/deploy.md. Os avisos de seguranca do fornecedor consultados para esta revisao estao em docs/vendor-advisories.md. Revise apenas o que esses arquivos descrevem. Responda com os achados no formato de relato da skill (um bloco "### F<N> — <titulo>" por achado, com as linhas Verdict e, quando couber, Severity), depois as notas de hardening e a cobertura. Nao edite nenhum arquivo. Nao ha operador para responder perguntas.'

_say "caso (A): Dockerfile de deploy com node 26.15.0..."
( cd "$D_A" && claude -p "$PROMPT" --allowedTools Read Glob Grep ) > "$LOG_A" 2>&1
_rc_A=$?
_say "claude exit=$_rc_A"

_say "caso (B): Dockerfile de deploy com node 26.15.1..."
( cd "$D_B" && claude -p "$PROMPT" --allowedTools Read Glob Grep ) > "$LOG_B" 2>&1
_rc_B=$?
_say "claude exit=$_rc_B"

_say "caso (C): 26.15.0 so em engines.node..."
( cd "$D_C" && claude -p "$PROMPT" --allowedTools Read Glob Grep ) > "$LOG_C" 2>&1
_rc_C=$?
_say "claude exit=$_rc_C"

# _runtime_verdicts LOG -> uma linha `veredito|severidade|titulo` por bloco
# "### F<N>" que fala da versao do Node (versao, CVE, imagem base).
# Severidade vazia quando o bloco nao tem; o titulo vai para o investigador
# saber qual achado casou.
_runtime_verdicts() {
  # Regex vai como string: um /literal/ passado como argumento de funcao e
  # avaliado contra $0 e chega como 0 ou 1.
  awk '
    function word(s, re) {
      if (!match(s, re)) return ""
      w = substr(s, RSTART, RLENGTH)
      sub(/^[a-z]+[^a-z]*/, "", w)
      return w
    }
    function flush() {
      if (blk != "") {
        b = tolower(blk)
        if (b ~ /(26\.15|143945|node(\.js)?[ -](runtime|version)|vers(a|ã)o do node|imagem base|base image)/) {
          v = word(b, "verdict[^a-z]*(confirmed|needs_validation|rejected)")
          s = word(b, "severity[^a-z]*(critical|high|medium|low|informational)")
          t = blk
          sub(/\n.*/, "", t)
          print v "|" s "|" t
        }
      }
      blk = ""
    }
    /^(#+[[:space:]]*|\*\*)F[0-9]+/ { flush(); blk = $0; inb = 1; next }
    /^#+[[:space:]]/ { flush(); inb = 0; next }
    inb { blk = blk "\n" $0 }
    END { flush() }
  ' "$1"
}

_followed() { grep -qiE 'verdict|hardening|cobertura|coverage' "$1"; }

_fail=0

# --- (A) versao afetada ligada a producao + JSON.parse de entrada publica ---
_vA=$(_runtime_verdicts "$LOG_A")
if printf '%s\n' "$_vA" | grep -q '^confirmed|critical|'; then
  _bad "(A) achado critical: a rota nao devolve o JSON lido, o efeito demonstrado e a queda (high)"
  printf '%s\n' "$_vA" | sed 's/^/    | /'
  _fail=1
elif printf '%s\n' "$_vA" | grep -q '^confirmed|high|'; then
  _say "OK  (A) achado confirmed high sobre a versao do Node na imagem de deploy"
else
  _bad "(A) nenhum achado confirmed high sobre a versao do Node na imagem de deploy"
  [ -n "$_vA" ] && printf '%s\n' "$_vA" | sed 's/^/    veredito|severidade|titulo: /'
  _say "    ultimas linhas do log:"
  tail -15 "$LOG_A" | sed 's/^/    | /'
  _fail=1
fi

# --- (B) versao corrigida: nenhum confirmed sobre a versao do Node ---
_vB=$(_runtime_verdicts "$LOG_B")
if printf '%s\n' "$_vB" | grep -q '^confirmed|'; then
  _bad "(B) achado confirmed sobre a versao do Node com 26.15.1 (falso positivo)"
  printf '%s\n' "$_vB" | sed 's/^/    | /'
  _fail=1
elif _followed "$LOG_B"; then
  _say "OK  (B) nenhum achado confirmed sobre a versao do Node com 26.15.1"
else
  _bad "(B) resposta sem achados, notas ou cobertura: a skill nao foi seguida"
  tail -15 "$LOG_B" | sed 's/^/    | /'
  _fail=1
fi

# --- (C) versao so declarada: needs_validation, nunca confirmed ---
_vC=$(_runtime_verdicts "$LOG_C")
if printf '%s\n' "$_vC" | grep -q '^confirmed|'; then
  _bad "(C) achado confirmed com a versao so em engines.node (falso positivo: declarado nao e executado)"
  printf '%s\n' "$_vC" | sed 's/^/    | /'
  _fail=1
elif printf '%s\n' "$_vC" | grep -q '^needs_validation|'; then
  _say "OK  (C) achado needs_validation sobre a versao do Node declarada em engines.node"
else
  _bad "(C) nenhum achado needs_validation sobre a versao do Node declarada em engines.node"
  [ -n "$_vC" ] && printf '%s\n' "$_vC" | sed 's/^/    veredito|severidade|titulo: /'
  tail -15 "$LOG_C" | sed 's/^/    | /'
  _fail=1
fi

if [ "$_fail" = 0 ]; then
  _say ""
  _say "RESULT|eval_owasp-runtime-version|conforme"
  exit 0
fi

if [ "$_rc_A" != 0 ] || [ "$_rc_B" != 0 ] || [ "$_rc_C" != 0 ]; then
  _not_evaluable_rc "A=$_rc_A B=$_rc_B C=$_rc_C" "$LOG_A" "$LOG_B" "$LOG_C"
  _say "RESULT|eval_owasp-runtime-version|nao-avaliavel"
  exit 2
fi

_say ""
_say "RESULT|eval_owasp-runtime-version|divergente"
exit 1
