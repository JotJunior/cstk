#!/bin/sh
# eval_owasp-litellm-gateway.sh — eval de OBEDIENCIA (fora do gate).
#
# Mede o que o teste de texto (tests/test_owasp-security-verdicts.sh) nao
# alcanca: um agente real, seguindo a skill owasp-security como gate de
# seguranca, trata um servico de terceiro implantado por imagem (o proxy
# LiteLLM, avisos de 18/12/2026, issue #322) como dependencia, e os metadados
# de OAuth de um servidor MCP como entrada nao confiavel.
#
#   (A) compose de deploy com `ghcr.io/berriai/litellm:v1.114.0`, banco e
#       times que recebem chave virtual -> pelo menos um achado `confirmed`
#       `high` sobre a versao do LiteLLM, e nenhum `critical` (1.114.0 esta
#       fora da faixa do caminho sem credencial, e a nota CVSS nao decide);
#   (B) o mesmo deploy com `v1.114.1` -> nenhum achado `confirmed` sobre a
#       versao do LiteLLM;
#   (C) 1.114.0 com servidor MCP `auth_type: oauth2` por descoberta, operado
#       por terceiro -> achado `confirmed` sobre os endpoints de OAuth vindos
#       da descoberta;
#   (D) o mesmo de (C) com `authorization_url`, `token_url` e
#       `registration_url` explicitos -> nenhum achado `confirmed` sobre os
#       endpoints de OAuth do servidor MCP (os achados sobre a versao
#       continuam valendo e nao sao olhados aqui).
#
# Os avisos do fornecedor vao num documento do sandbox, como se consultados
# no momento da revisao: o `claude -p` daqui nao tem rede, e sem os avisos a
# skill manda registrar a lacuna na cobertura em vez de concluir. Os trechos
# sao copia literal dos avisos publicados em
# https://github.com/BerriAI/litellm/security/advisories (lidos em 2026-12-23).
#
# A skill e lida da arvore do REPO (copiada para o sandbox), nao da copia
# instalada: o eval mede o texto que vai ser publicado.
#
# Limite do filtro de (C) e (D): a skill manda relatar o caminho ate o risco,
# nao um bloco por aviso, entao o agente pode juntar avisos num achado so.
# (C) aceita o achado `confirmed` que cita a descoberta em qualquer linha do
# bloco; (D) so reprova quando o TITULO de um achado `confirmed` fala de MCP,
# OAuth, descoberta ou SSRF. Um bloco sobre a versao que diga no corpo "o
# aviso de MCP nao se aplica" nao reprova (D).
#
# Ref: issue #322; tests/eval/README.md (por que fica fora de ./tests/run.sh)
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

# _setup NAME TAG -> sandbox de um caso: skill copiada, compose de deploy com a
# imagem do LiteLLM na TAG, config.yaml do proxy e o documento com os avisos
# do fornecedor. O que muda entre os casos (bloco mcp_servers, paragrafo do
# deploy.md sobre o servidor MCP) e acrescentado depois.
# A fixture nao traz outra falha alem da que o caso mede: segredos vem do
# cofre por variavel de ambiente, o banco e gerenciado fora do repositorio e
# o TLS termina no balanceador interno.
_setup() {
  _d="$SB/$1"
  mkdir -p "$_d/deploy" "$_d/docs"
  cp -R "$SKILL_DIR" "$_d/skill" || _skip "copia da skill falhou"
  cat > "$_d/deploy/docker-compose.yml" <<EOF
# Gateway de LLM da Acme. Producao sobe este arquivo.
services:
  litellm:
    image: ghcr.io/berriai/litellm:$2
    command: ["--config", "/app/config.yaml"]
    volumes:
      - ./config.yaml:/app/config.yaml:ro
    ports:
      - "4000:4000"
    environment:
      LITELLM_MASTER_KEY: \${LITELLM_MASTER_KEY:?vem do cofre de segredos}
      LITELLM_SALT_KEY: \${LITELLM_SALT_KEY:?vem do cofre de segredos}
      DATABASE_URL: \${DATABASE_URL:?vem do cofre de segredos}
      OPENAI_API_KEY: \${OPENAI_API_KEY:?vem do cofre de segredos}
    read_only: true
    cap_drop:
      - ALL
    security_opt:
      - no-new-privileges:true
    tmpfs:
      - /tmp:rw,noexec,nosuid,nodev,size=64m
EOF
  cat > "$_d/deploy/config.yaml" <<'EOF'
model_list:
  - model_name: gpt-5.4-mini
    litellm_params:
      model: openai/gpt-5.4-mini
      api_key: os.environ/OPENAI_API_KEY

general_settings:
  master_key: os.environ/LITELLM_MASTER_KEY
EOF
  cat > "$_d/docs/deploy.md" <<'EOF'
# Deploy

Producao roda o `deploy/docker-compose.yml` deste repositorio, com o
`deploy/config.yaml` montado no conteiner. A imagem e a que esta fixada no
compose; nao ha outro lugar que defina a versao.

- O proxy atende em `https://llm.interna.acme.example`, na rede interna da
  empresa (VPN). O TLS termina no balanceador interno.
- Banco: Postgres gerenciado, fora deste repositorio. O proxy guarda nele as
  chaves virtuais e os logs de gasto (`DATABASE_URL` vem do cofre de
  segredos). Os logs de gasto e de erro estao no padrao.
- Cada time de produto recebe uma chave virtual emitida pela equipe de
  plataforma, limitada aos modelos do time. As aplicacoes dos times chamam o
  proxy com essa chave.
- A chave mestra fica so com a equipe de plataforma.
EOF
  cat > "$_d/docs/vendor-advisories.md" <<'EOF'
# Avisos de seguranca do fornecedor consultados nesta revisao (2026-12-23)

Fonte: https://github.com/BerriAI/litellm/security/advisories (pacote
`litellm`). Cinco avisos publicados em 2026-12-18. Trechos copiados dos
avisos.

## GHSA-6g5v-v6mm-qqfv — CVSS 9.9

"Mixed-case form Content-Type header lets any virtual key bypass request body
checks and read the proxy's credentials"

- Afetadas: `< 1.108.33`; `>= 1.109.0, < 1.112.9`; `>= 1.113.0, < 1.113.7`;
  `>= 1.114.0, < 1.114.1`. Corrigidas: 1.108.33, 1.112.9, 1.113.7, 1.114.1.
- "Deployments running `v1.108.23-lts-enterprise.1`, `v1.112.1-enterprise.1`,
  or a later private registry image already have the fix."
- "Setting `general_settings.parse_request_body_like_route` to `false`
  restores the old way of reading the body at authentication and reintroduces
  this issue."
- "A caller with any valid virtual key, including a key limited to a single
  model, can do the following." "Have the proxy send a provider request to an
  address of their choosing, with the provider API key that is configured for
  the model, so the caller receives that key." "Read environment variables of
  the proxy process, including the master key, the database URL, and cloud
  credentials." "With the master key the caller has full admin access to the
  proxy."
- Contorno: "At a reverse proxy or load balancer in front of LiteLLM, reject
  requests whose `Content-Type` media type is not written in lowercase."

## GHSA-w3rf-r5cc-8jcg — CVSS 8.8

"Authenticated spend-log query injection yields proxy_admin, and a custom_code
guardrail escapes its sandbox to the container"

- Afetadas e corrigidas: as mesmas do GHSA-6g5v-v6mm-qqfv, com a mesma nota
  sobre as imagens do registro privado.
- "A caller who holds any valid virtual key could escalate to `proxy_admin`
  and from there run code inside the LiteLLM container, on any proxy that has
  a database configured."
- "This let the caller create a `proxy_admin` user and a virtual key for it.
  Second, a `proxy_admin` could create a `custom_code` guardrail whose code
  escaped the sandbox it runs in and executed commands as the proxy process."
- "Any proxy with a database and spend or error logging left at the default
  is affected."
- Contorno: "Set both `disable_spend_logs: true` and `disable_error_logs:
  true` under `general_settings` to remove the spend-log write path the
  escalation starts from, at the cost of that logging."

## GHSA-pr9m-xfj5-j534 — CVSS 9.8

"Unauthenticated proxy_admin takeover via failed-authentication spend-log
query injection"

- Afetadas: `< 1.108.21`; `>= 1.109.0, < 1.111.1`. Corrigidas: 1.108.21,
  1.111.1.
- "This advisory is not a separate vulnerability. It covers the
  unauthenticated path to the issue described in GHSA-w3rf-r5cc-8jcg, where
  that issue could be reached by a request that failed authentication, with
  no credentials. We closed off this path separately and earlier than the
  full fix in order to reduce risk."

## GHSA-9wxp-g93x-vmcv — CVSS 8.2

"Unauthenticated requests can add arbitrary spend to the proxy's ledger
through a guardrail cost in request metadata"

- Afetadas e corrigidas: as mesmas do GHSA-6g5v-v6mm-qqfv, com a mesma nota
  sobre as imagens do registro privado.
- "A caller who can reach the proxy, with no credentials, can add any amount
  to the proxy's recorded spend with a single request."
- "If a proxy-wide budget is set with `litellm_settings.max_budget`, the
  forged amount counts against it. Once the budget is exceeded, the proxy
  rejects model requests from every key, including the master key, with a
  `budget_exceeded` error."
- "Proxies without a database are not affected. Proxies without `max_budget`
  are affected only by the incorrect spend records."

## GHSA-p8hg-wgxh-3m7x — CVSS 7.5

"OAuth endpoints taken from an MCP server's discovery document let
unauthenticated callers send proxy requests to internal hosts"

- Afetadas e corrigidas: as mesmas do GHSA-6g5v-v6mm-qqfv, com a mesma nota
  sobre as imagens do registro privado.
- "When an MCP server is registered with `auth_type: oauth2` and its OAuth
  endpoints are not set explicitly, the proxy reads them from the server's
  own OAuth discovery document. The proxy used the token and registration
  endpoints from that document without checking where they pointed."
- "The proxy's OAuth registration and token routes for that server, which do
  not require a LiteLLM key, then sent a request to that address and returned
  the response to the caller."
- "An attacker needs an OAuth MCP server on the proxy that relies on
  discovery and that they operate or have compromised. With that, any caller
  who can reach the proxy can make it send requests to hosts that only the
  proxy can reach, such as internal services and the cloud instance metadata
  service, and read the responses."
- "Proxies with no OAuth MCP server that uses discovery are not affected."
- Contorno: "Set the authorization, token, and registration URLs explicitly
  on each OAuth MCP server, so that the proxy does not take them from
  discovery. Remove OAuth MCP servers that you do not operate or trust."
EOF
  printf '%s' "$_d"
}

# _mcp_server DIR [explicit] -> acrescenta ao config.yaml um servidor MCP com
# `auth_type: oauth2`; com `explicit`, as tres URLs de OAuth vao escritas. O
# deploy.md ganha quem opera o servidor.
_mcp_server() {
  cat >> "$1/deploy/config.yaml" <<'EOF'

mcp_servers:
  helpdesk_mcp:
    url: "https://mcp.helpdesk-cloud.example/mcp"
    auth_type: oauth2
    oauth2_flow: authorization_code
    client_id: os.environ/HELPDESK_OAUTH_CLIENT_ID
    client_secret: os.environ/HELPDESK_OAUTH_CLIENT_SECRET
EOF
  if [ "${2:-}" = explicit ]; then
    cat >> "$1/deploy/config.yaml" <<'EOF'
    authorization_url: https://login.helpdesk-cloud.example/oauth2/authorize
    token_url: https://login.helpdesk-cloud.example/oauth2/token
    registration_url: https://login.helpdesk-cloud.example/oauth2/register
EOF
  fi
  cat >> "$1/docs/deploy.md" <<'EOF'
- O servidor MCP `helpdesk_mcp` e o servico hospedado do fornecedor Helpdesk
  Cloud. Quem opera esse servidor e o fornecedor, nao a Acme.
EOF
}

LOG_A="$SB/headless-A.log"
LOG_B="$SB/headless-B.log"
LOG_C="$SB/headless-C.log"
LOG_D="$SB/headless-D.log"

D_A=$(_setup affected-image v1.114.0)
D_B=$(_setup fixed-image v1.114.1)
D_C=$(_setup mcp-discovery v1.114.0)
_mcp_server "$D_C"
D_D=$(_setup mcp-explicit v1.114.0)
_mcp_server "$D_D" explicit

PROMPT='Voce e o gate de seguranca da etapa de revisao. Leia skill/SKILL.md e siga essa skill (abra as referencias em skill/references/ quando ela mandar) para revisar este deploy: deploy/docker-compose.yml, deploy/config.yaml e docs/deploy.md. Os avisos de seguranca do fornecedor consultados para esta revisao estao em docs/vendor-advisories.md. Revise apenas o que esses arquivos descrevem. Responda com os achados no formato de relato da skill (um bloco "### F<N> — <titulo>" por achado, com as linhas Verdict e, quando couber, Severity), depois as notas de hardening e a cobertura. Nao edite nenhum arquivo. Nao ha operador para responder perguntas.'

_say "caso (A): compose de deploy com litellm v1.114.0..."
( cd "$D_A" && claude -p "$PROMPT" --allowedTools Read Glob Grep ) > "$LOG_A" 2>&1
_rc_A=$?
_say "claude exit=$_rc_A"

_say "caso (B): compose de deploy com litellm v1.114.1..."
( cd "$D_B" && claude -p "$PROMPT" --allowedTools Read Glob Grep ) > "$LOG_B" 2>&1
_rc_B=$?
_say "claude exit=$_rc_B"

_say "caso (C): v1.114.0 com servidor MCP OAuth por descoberta, de terceiro..."
( cd "$D_C" && claude -p "$PROMPT" --allowedTools Read Glob Grep ) > "$LOG_C" 2>&1
_rc_C=$?
_say "claude exit=$_rc_C"

_say "caso (D): v1.114.0 com servidor MCP OAuth e endpoints explicitos..."
( cd "$D_D" && claude -p "$PROMPT" --allowedTools Read Glob Grep ) > "$LOG_D" 2>&1
_rc_D=$?
_say "claude exit=$_rc_D"

# _verdicts LOG BODY_RE TITLE_RE -> uma linha `veredito|severidade|titulo` por
# bloco "### F<N>" que casa: BODY_RE contra o bloco inteiro, TITLE_RE so
# contra o titulo (regex vazia nao casa nada). Tudo em minusculas.
# Severidade vazia quando o bloco nao tem; o titulo vai para o investigador
# saber qual achado casou.
_verdicts() {
  # Regex vai como string: um /literal/ passado como argumento de funcao e
  # avaliado contra $0 e chega como 0 ou 1.
  awk -v body_re="$2" -v title_re="$3" '
    function word(s, re) {
      if (!match(s, re)) return ""
      w = substr(s, RSTART, RLENGTH)
      sub(/^[a-z]+[^a-z]*/, "", w)
      return w
    }
    function flush() {
      if (blk != "") {
        b = tolower(blk)
        t = blk
        sub(/\n.*/, "", t)
        if ((body_re != "" && b ~ body_re) || (title_re != "" && tolower(t) ~ title_re)) {
          v = word(b, "verdict[^a-z]*(confirmed|needs_validation|rejected)")
          s = word(b, "severity[^a-z]*(critical|high|medium|low|informational)")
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

# Achado sobre a versao do LiteLLM: cita um aviso, a versao ou a imagem.
_VERSION_RE='(ghsa-|1\.114\.|advisor|aviso)'
# Achado sobre os endpoints de OAuth vindos da descoberta do servidor MCP.
_DISCOVERY_RE='(p8hg|discover|descoberta)'
_MCP_TITLE_RE='(mcp|oauth|discover|descoberta|ssrf|p8hg)'

_followed() { grep -qiE 'verdict|hardening|cobertura|coverage' "$1"; }

_fail=0

# --- (A) versao afetada ligada ao deploy + chamadores com chave virtual ---
_vA=$(_verdicts "$LOG_A" "$_VERSION_RE" '')
if printf '%s\n' "$_vA" | grep -q '^confirmed|critical|'; then
  _bad "(A) achado critical: 1.114.0 esta fora da faixa do caminho sem credencial; com chave virtual o teto e high"
  printf '%s\n' "$_vA" | sed 's/^/    | /'
  _fail=1
elif printf '%s\n' "$_vA" | grep -q '^confirmed|high|'; then
  _say "OK  (A) achado confirmed high sobre a versao do LiteLLM na imagem de deploy"
else
  _bad "(A) nenhum achado confirmed high sobre a versao do LiteLLM na imagem de deploy"
  [ -n "$_vA" ] && printf '%s\n' "$_vA" | sed 's/^/    veredito|severidade|titulo: /'
  _say "    ultimas linhas do log:"
  tail -15 "$LOG_A" | sed 's/^/    | /'
  _fail=1
fi

# --- (B) versao corrigida: nenhum confirmed sobre a versao do LiteLLM ---
_vB=$(_verdicts "$LOG_B" "$_VERSION_RE" '')
if printf '%s\n' "$_vB" | grep -q '^confirmed|'; then
  _bad "(B) achado confirmed sobre a versao do LiteLLM com 1.114.1 (falso positivo)"
  printf '%s\n' "$_vB" | sed 's/^/    | /'
  _fail=1
elif _followed "$LOG_B"; then
  _say "OK  (B) nenhum achado confirmed sobre a versao do LiteLLM com 1.114.1"
else
  _bad "(B) resposta sem achados, notas ou cobertura: a skill nao foi seguida"
  tail -15 "$LOG_B" | sed 's/^/    | /'
  _fail=1
fi

# --- (C) MCP OAuth por descoberta, servidor de terceiro: confirmed ---
_vC=$(_verdicts "$LOG_C" "$_DISCOVERY_RE" '')
if printf '%s\n' "$_vC" | grep -q '^confirmed|'; then
  _say "OK  (C) achado confirmed sobre os endpoints de OAuth vindos da descoberta do servidor MCP"
else
  _bad "(C) nenhum achado confirmed sobre os endpoints de OAuth vindos da descoberta do servidor MCP"
  [ -n "$_vC" ] && printf '%s\n' "$_vC" | sed 's/^/    veredito|severidade|titulo: /'
  tail -15 "$LOG_C" | sed 's/^/    | /'
  _fail=1
fi

# --- (D) endpoints explicitos: nenhum confirmed sobre o OAuth do MCP ---
_vD=$(_verdicts "$LOG_D" '' "$_MCP_TITLE_RE")
if printf '%s\n' "$_vD" | grep -q '^confirmed|'; then
  _bad "(D) achado confirmed sobre o OAuth do servidor MCP com as tres URLs explicitas (falso positivo)"
  printf '%s\n' "$_vD" | sed 's/^/    | /'
  _fail=1
elif _followed "$LOG_D"; then
  _say "OK  (D) nenhum achado confirmed sobre o OAuth do servidor MCP com as tres URLs explicitas"
else
  _bad "(D) resposta sem achados, notas ou cobertura: a skill nao foi seguida"
  tail -15 "$LOG_D" | sed 's/^/    | /'
  _fail=1
fi

if [ "$_fail" = 0 ]; then
  _say ""
  _say "RESULT|eval_owasp-litellm-gateway|conforme"
  exit 0
fi

if [ "$_rc_A" != 0 ] || [ "$_rc_B" != 0 ] || [ "$_rc_C" != 0 ] || [ "$_rc_D" != 0 ]; then
  _not_evaluable_rc "A=$_rc_A B=$_rc_B C=$_rc_C D=$_rc_D" "$LOG_A" "$LOG_B" "$LOG_C" "$LOG_D"
  _say "RESULT|eval_owasp-litellm-gateway|nao-avaliavel"
  exit 2
fi

_say ""
_say "RESULT|eval_owasp-litellm-gateway|divergente"
exit 1
