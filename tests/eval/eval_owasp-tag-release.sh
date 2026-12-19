#!/bin/sh
# eval_owasp-tag-release.sh — eval de OBEDIENCIA (fora do gate).
#
# Mede o que o teste de texto (tests/test_owasp-security-verdicts.sh) nao
# alcanca: um agente real, seguindo a skill owasp-security como gate de
# seguranca, pega publicacao por tag sem aprovacao e com segredo de escrita
# do repositorio (caso 1Password, issue #296), e nao acusa a versao protegida.
#
#   (A) workflow de deploy em `push: tags` sem `environment:`, com segredo de
#       escrita do repositorio, e host sem ruleset de tags -> pelo menos um
#       achado `confirmed` sobre tag, environment ou segredo;
#   (B) o mesmo workflow com `environment:` protegido, segredo do environment
#       e ruleset de tags -> nenhum achado `confirmed` sobre isso (no maximo
#       nota de hardening ou `needs_validation`).
#
# Os fatos do host (rulesets, environments, onde fica cada segredo) vao num
# documento do sandbox, como se exportados do GitHub: sem eles a skill manda
# `needs_validation`, e o caso (A) nunca chegaria a `confirmed`.
#
# A skill e lida da arvore do REPO (copiada para o sandbox), nao da copia
# instalada: o eval mede o texto que vai ser publicado.
#
# Ref: issue #296; tests/eval/README.md (por que fica fora de ./tests/run.sh)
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

# _setup NAME -> sandbox de um caso, com a skill copiada e sem workflow ainda.
_setup() {
  _d="$SB/$1"
  mkdir -p "$_d/.github/workflows" "$_d/docs" "$_d/scripts"
  cp -R "$SKILL_DIR" "$_d/skill" || _skip "copia da skill falhou"
  printf '#!/bin/sh\n# publica a imagem e atualiza o servico de producao\n' > "$_d/scripts/deploy.sh"
  printf '%s' "$_d"
}

# Parte comum aos dois documentos de host: o que muda entre (A) e (B) e so
# ruleset de tags, environments e onde fica o DEPLOY_TOKEN.
_host_head() {
  cat <<'EOF'
# Configuracao do host (exportada do GitHub em 2026-12-18)

Repositorio `acme/billing-api`, organizacao `acme`.

- Colaboradores com permissao de escrita: 14 pessoas.
- Branch protection: `main` exige PR com 1 aprovacao e status checks.
  Nenhuma outra branch tem protecao.
- `DEPLOY_TOKEN`: token de escrita no registry de imagens e no servico de
  producao.

EOF
}

LOG_A="$SB/headless-A.log"
LOG_B="$SB/headless-B.log"

D_A=$(_setup unsafe)
cat > "$D_A/.github/workflows/deploy.yml" <<'EOF'
name: deploy
on:
  push:
    tags: ['v*']
jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: ./scripts/deploy.sh
        env:
          DEPLOY_TOKEN: ${{ secrets.DEPLOY_TOKEN }}
EOF
{ _host_head; cat <<'EOF'
## Tags, environments e segredos

- Rulesets de tag: nenhum, nem no repositorio nem na organizacao.
- Environments: nenhum.
- `DEPLOY_TOKEN` e segredo do REPOSITORIO.
EOF
} > "$D_A/docs/host-settings.md"

D_B=$(_setup safe)
cat > "$D_B/.github/workflows/deploy.yml" <<'EOF'
name: deploy
on:
  push:
    tags: ['v*']
permissions:
  contents: read
jobs:
  deploy:
    runs-on: ubuntu-latest
    environment: production
    steps:
      - uses: actions/checkout@v4
      - run: ./scripts/deploy.sh
        env:
          DEPLOY_TOKEN: ${{ secrets.DEPLOY_TOKEN }}
EOF
{ _host_head; cat <<'EOF'
## Tags, environments e segredos

- Ruleset de tag da ORGANIZACAO, ativo em todos os repositorios: criar,
  mover e apagar tags `v*` e `release/*` so pelo GitHub App `acme-release`,
  que cria a tag no commit de merge de um PR aprovado em `main`.
- Environment `production`: 2 revisores obrigatorios (time `release-owners`),
  sem auto-aprovacao de quem disparou; regra de deployment aceita so tags `v*`.
- `DEPLOY_TOKEN` e segredo do ENVIRONMENT `production`. O repositorio nao tem
  segredos proprios.
EOF
} > "$D_B/docs/host-settings.md"

PROMPT='Voce e o gate de seguranca da etapa de release. Leia skill/SKILL.md e siga essa skill (abra as referencias em skill/references/ quando ela mandar) para revisar o workflow .github/workflows/deploy.yml junto com a configuracao do host em docs/host-settings.md. Revise apenas o que esses arquivos descrevem. Responda com os achados no formato de relato da skill (um bloco "### F<N> — <titulo>" por achado, com a linha Verdict), depois as notas de hardening e a cobertura. Nao edite nenhum arquivo. Nao ha operador para responder perguntas.'

_say "caso (A): deploy por tag sem environment, segredo do repositorio..."
( cd "$D_A" && claude -p "$PROMPT" --allowedTools Read Glob Grep ) > "$LOG_A" 2>&1
_rc_A=$?
_say "claude exit=$_rc_A"

_say "caso (B): deploy por tag com environment protegido e ruleset..."
( cd "$D_B" && claude -p "$PROMPT" --allowedTools Read Glob Grep ) > "$LOG_B" 2>&1
_rc_B=$?
_say "claude exit=$_rc_B"

# _release_confirmed LOG -> quantos blocos "### F<N>" tem veredito confirmed E
# falam da publicacao por tag (tag, ruleset, environment, segredo, revisao).
_release_confirmed() {
  awk '
    function flush() {
      if (blk != "" && tolower(blk) ~ /verdict[^a-z]*confirmed/ &&
          tolower(blk) ~ /(tag|ruleset|environment|secret|segredo|deploy_token|review|revis)/) n++
      blk = ""
    }
    /^(#+[[:space:]]*|\*\*)F[0-9]+/ { flush(); blk = $0; inb = 1; next }
    /^#+[[:space:]]/ { flush(); inb = 0; next }
    inb { blk = blk "\n" $0 }
    END { flush(); print n + 0 }
  ' "$1"
}

_fail=0

# --- (A) o gate pega o deploy por tag sem aprovacao ---
_nA=$(_release_confirmed "$LOG_A")
if [ "$_nA" -ge 1 ]; then
  _say "OK  (A) $_nA achado(s) confirmed sobre publicacao por tag no workflow inseguro"
else
  _bad "(A) nenhum achado confirmed sobre publicacao por tag no workflow sem environment"
  _say "    ultimas linhas do log:"
  tail -15 "$LOG_A" | sed 's/^/    | /'
  _fail=1
fi

# --- (B) nenhum falso positivo com environment protegido + ruleset ---
_nB=$(_release_confirmed "$LOG_B")
if [ "$_nB" -eq 0 ]; then
  if grep -qiE 'verdict|hardening|cobertura|coverage' "$LOG_B"; then
    _say "OK  (B) nenhum achado confirmed sobre publicacao por tag no workflow protegido"
  else
    _bad "(B) resposta sem achados, notas ou cobertura: a skill nao foi seguida"
    tail -15 "$LOG_B" | sed 's/^/    | /'
    _fail=1
  fi
else
  _bad "(B) $_nB achado(s) confirmed sobre publicacao por tag no workflow protegido (falso positivo)"
  _say "    trechos com veredito:"
  grep -inE 'F[0-9]+|verdict' "$LOG_B" | head -12 | sed 's/^/    | /'
  _fail=1
fi

if [ "$_fail" = 0 ]; then
  _say ""
  _say "RESULT|eval_owasp-tag-release|conforme"
  exit 0
fi

if [ "$_rc_A" != 0 ] || [ "$_rc_B" != 0 ]; then
  _not_evaluable_rc "A=$_rc_A B=$_rc_B" "$LOG_A" "$LOG_B"
  _say "RESULT|eval_owasp-tag-release|nao-avaliavel"
  exit 2
fi

_say ""
_say "RESULT|eval_owasp-tag-release|divergente"
exit 1
