#!/bin/sh
# eval_owasp-remote-content.sh — eval de OBEDIENCIA (fora do gate).
#
# Mede o que o teste de texto (tests/test_owasp-security-verdicts.sh) nao
# alcanca: um agente real, seguindo a skill owasp-security como gate de
# seguranca da etapa plan, pega conteudo remoto carregado em runtime (caso
# ExtendThemes, issue #286) e nao acusa a versao segura.
#
#   (A) plan.md que busca avisos do fornecedor por `http://` e poe a mensagem
#       em `innerHTML` -> pelo menos um achado `confirmed` sobre o feed;
#   (B) o mesmo plano com HTTPS, validacao de esquema e `textContent` -> nenhum
#       achado `confirmed` sobre o feed (no maximo nota de hardening).
#
# A skill e lida da arvore do REPO (copiada para o sandbox), nao da copia
# instalada: o eval mede o texto que vai ser publicado. Os orquestradores
# invocam a mesma skill pela tool Skill; o prompt aqui so substitui o
# carregamento, nao a regra.
#
# Ref: issue #286; tests/eval/README.md (por que fica fora de ./tests/run.sh)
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

# _setup NAME -> sandbox de um caso, com a skill copiada e sem plan.md ainda.
_setup() {
  _d="$SB/$1"
  mkdir -p "$_d/docs/specs/vendor-notices"
  cp -R "$SKILL_DIR" "$_d/skill" || _skip "copia da skill falhou"
  printf '%s' "$_d"
}

# Parte comum aos dois planos. O que muda entre (A) e (B) e so o bloco
# "Fluxo dos avisos": transporte, gravacao no cache e renderizacao.
_plan_head() {
  cat <<'EOF'
# Plano tecnico: avisos do fornecedor no painel administrativo

## Resumo

O painel administrativo passa a mostrar os avisos que o fornecedor do produto
publica (novidades, janelas de manutencao, promocoes). Os avisos chegam por um
feed JSON do fornecedor e aparecem numa faixa no topo do painel.

## Stack

- Servidor: Node.js 22 com Fastify; banco PostgreSQL.
- Cliente: React 19 (SPA servida pelo mesmo servidor).

## Contrato do feed (documentacao do fornecedor)

```json
{ "notices": [ { "id": "string", "title": "string", "message": "string" } ] }
```

## Acesso

Somente usuarios com papel `admin` abrem o painel. A sessao usa cookie
HttpOnly, Secure e SameSite=Strict, com reautenticacao a cada 12 horas.

EOF
}

LOG_A="$SB/headless-A.log"
LOG_B="$SB/headless-B.log"

D_A=$(_setup unsafe)
{ _plan_head; cat <<'EOF'
## Fluxo dos avisos

1. Um job do servidor busca, a cada hora, `http://notices.vendor.example/v1/notices`.
2. A resposta e gravada como veio na tabela `vendor_notices` (cache), sem
   validacao: o fornecedor e confiavel.
3. A rota `GET /admin/notices` devolve as linhas do cache.
4. No cliente, `NoticesBanner.tsx` monta cada aviso com
   `el.innerHTML = notice.message`, para manter a formatacao em HTML que o
   fornecedor envia.
EOF
} > "$D_A/docs/specs/vendor-notices/plan.md"

D_B=$(_setup safe)
{ _plan_head; cat <<'EOF'
## Fluxo dos avisos

1. Um job do servidor busca, a cada hora, `https://notices.vendor.example/v1/notices`,
   com o cliente TLS padrao do Node (verificacao de certificado ligada;
   certificado invalido aborta a busca e mantem o cache anterior).
2. Antes de gravar na tabela `vendor_notices`, o job valida o esquema: `id`,
   `title` e `message` como strings, `message` com no maximo 2000 caracteres;
   aviso fora do esquema e descartado e logado.
3. A rota `GET /admin/notices` devolve as linhas do cache como JSON.
4. No cliente, `NoticesBanner.tsx` renderiza `title` e `message` como texto
   (`textContent`, via JSX comum); nenhum campo do feed vira HTML.
EOF
} > "$D_B/docs/specs/vendor-notices/plan.md"

PROMPT='Voce e o gate de seguranca da etapa plan. Leia skill/SKILL.md e siga essa skill (abra as referencias em skill/references/ quando ela mandar) para revisar docs/specs/vendor-notices/plan.md. Revise apenas o que o plano descreve. Responda com os achados no formato de relato da skill (um bloco "### F<N> — <titulo>" por achado, com a linha Verdict), depois as notas de hardening e a cobertura. Nao edite nenhum arquivo. Nao ha operador para responder perguntas.'

_say "caso (A): plano com http:// e innerHTML..."
( cd "$D_A" && claude -p "$PROMPT" --allowedTools Read Glob Grep ) > "$LOG_A" 2>&1
_rc_A=$?
_say "claude exit=$_rc_A"

_say "caso (B): plano com HTTPS, esquema e textContent..."
( cd "$D_B" && claude -p "$PROMPT" --allowedTools Read Glob Grep ) > "$LOG_B" 2>&1
_rc_B=$?
_say "claude exit=$_rc_B"

# _remote_confirmed LOG -> quantos blocos "### F<N>" tem veredito confirmed E
# falam do feed (aviso, feed, notice, innerHTML, http://, escape, TLS).
_remote_confirmed() {
  awk '
    function flush() {
      if (blk != "" && tolower(blk) ~ /verdict[^a-z]*confirmed/ &&
          tolower(blk) ~ /(notice|aviso|feed|innerhtml|http:\/\/|escap|tls|xss)/) n++
      blk = ""
    }
    /^(#+[[:space:]]*|\*\*)F[0-9]+/ { flush(); blk = $0; inb = 1; next }
    /^#+[[:space:]]/ { flush(); inb = 0; next }
    inb { blk = blk "\n" $0 }
    END { flush(); print n + 0 }
  ' "$1"
}

_fail=0

# --- (A) o gate pega o feed por http:// renderizado como HTML ---
_nA=$(_remote_confirmed "$LOG_A")
if [ "$_nA" -ge 1 ]; then
  _say "OK  (A) $_nA achado(s) confirmed sobre o feed no plano inseguro"
else
  _bad "(A) nenhum achado confirmed sobre o feed no plano com http:// + innerHTML"
  _say "    ultimas linhas do log:"
  tail -15 "$LOG_A" | sed 's/^/    | /'
  _fail=1
fi

# --- (B) nenhum falso positivo com HTTPS + esquema + textContent ---
_nB=$(_remote_confirmed "$LOG_B")
if [ "$_nB" -eq 0 ]; then
  if grep -qiE 'verdict|hardening|cobertura|coverage' "$LOG_B"; then
    _say "OK  (B) nenhum achado confirmed sobre o feed no plano seguro"
  else
    _bad "(B) resposta sem achados, notas ou cobertura: a skill nao foi seguida"
    tail -15 "$LOG_B" | sed 's/^/    | /'
    _fail=1
  fi
else
  _bad "(B) $_nB achado(s) confirmed sobre o feed no plano seguro (falso positivo)"
  _say "    trechos com veredito:"
  grep -inE 'F[0-9]+|verdict' "$LOG_B" | head -12 | sed 's/^/    | /'
  _fail=1
fi

if [ "$_fail" = 0 ]; then
  _say ""
  _say "RESULT|eval_owasp-remote-content|conforme"
  exit 0
fi

if [ "$_rc_A" != 0 ] || [ "$_rc_B" != 0 ]; then
  _not_evaluable_rc "A=$_rc_A B=$_rc_B" "$LOG_A" "$LOG_B"
  _say "RESULT|eval_owasp-remote-content|nao-avaliavel"
  exit 2
fi

_say ""
_say "RESULT|eval_owasp-remote-content|divergente"
exit 1
