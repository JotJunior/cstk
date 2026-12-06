#!/bin/sh
# test_owasp-security-verdicts.sh — smoke textual das regras de relato de
# achados da skill owasp-security (veredito + severidade).
#
# Cobertura:
#   - a secao `## Reporting findings: verdict and severity` existe, com os 3
#     vereditos e a regra de que so `confirmed` recebe severidade
#   - a escala tem os 5 niveis, e os niveis que o gate dos orquestradores usa
#     para bloquear (`critical`/`high`, referencias de fase plan.md) continuam
#     nela: renomear a escala desligaria o gate em silencio
#   - a atribuicao a skill da Cloudflare (MIT) esta nos dois THIRD-PARTY-NOTICES
#   - a regra de cadeia de suprimentos: dependencia nao e achado sozinha, CI e
#     codigo de autorizacao, checksum da mesma origem nao e integridade
#     independente; a referencia CICD-SEC-3 aponta para ela

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")" && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"

. "$TESTS_ROOT/lib/harness.sh"

SKILL="$REPO_ROOT/plugins/cstk/skills/owasp-security/SKILL.md"
REFS="$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/references/orchestrators"

# _section -> imprime so a secao de relato de achados da skill.
_section() {
  sed -n '/^## Reporting findings: verdict and severity$/,/^## Secure Code Patterns$/p' "$SKILL"
}

scenario_secao_tem_os_tres_vereditos_e_severidade_so_em_confirmed() {
  _s=$(_section)
  [ -n "$_s" ] || { _fail "secao ausente" "esperado '## Reporting findings: verdict and severity' antes de '## Secure Code Patterns'"; return 1; }
  for _v in confirmed needs_validation rejected; do
    printf '%s\n' "$_s" | grep -q -- "- \*\*\`$_v\`\*\*" \
      || { _fail "veredito $_v sem definicao" ""; return 1; }
  done
  printf '%s\n' "$_s" | grep -q 'Only `confirmed` findings get a severity' \
    || { _fail "regra de severidade so em confirmed ausente" ""; return 1; }
  printf '%s\n' "$_s" | grep -q 'Never give it a severity' \
    || { _fail "needs_validation sem a proibicao de severidade" ""; return 1; }
  printf '%s\n' "$_s" | grep -q 'exact missing fact' \
    || { _fail "needs_validation sem o fato exato que falta" ""; return 1; }
}

scenario_escala_cobre_os_niveis_que_o_gate_bloqueia() {
  _s=$(_section)
  for _lvl in critical high medium low informational; do
    printf '%s\n' "$_s" | grep -q "^| \`$_lvl\` |" \
      || { _fail "nivel $_lvl ausente da tabela de severidade" ""; return 1; }
  done
  for _o in root feature; do
    grep -Eq 'owasp-security.*`critical`/`high` (->|→) BloqueioHumano' "$REFS/$_o/plan.md" \
      || { _fail "$_o/plan.md: gate owasp-security nao bloqueia mais em critical/high" "atualize este teste e a escala juntos"; return 1; }
  done
}

scenario_formato_de_relato_e_atribuicao() {
  _s=$(_section)
  printf '%s\n' "$_s" | grep -q '^### F<N> — <short title>$' \
    || { _fail "formato de relato sem o cabecalho F<N>" ""; return 1; }
  printf '%s\n' "$_s" | grep -q 'THIRD-PARTY-NOTICES.md' \
    || { _fail "secao sem apontar a atribuicao" ""; return 1; }
  for _n in THIRD-PARTY-NOTICES.md THIRD-PARTY-NOTICES.pt-BR.md; do
    grep -q 'https://github.com/cloudflare/security-audit-skill' "$REPO_ROOT/$_n" \
      || { _fail "$_n sem a atribuicao a Cloudflare" ""; return 1; }
    grep -q 'Copyright (c) 2025-2026 Cloudflare, Inc.' "$REPO_ROOT/$_n" \
      || { _fail "$_n sem o aviso de copyright da licenca MIT" ""; return 1; }
  done
}

scenario_regras_de_dependencias_ci_e_release() {
  _s=$(_section)
  printf '%s\n' "$_s" | grep -q '^### Dependencies, CI and release$' \
    || { _fail "subsecao de cadeia de suprimentos ausente" ""; return 1; }
  for _r in 'A dependency is not a finding by itself' \
            'CI configuration is authorization code' \
            'Hosted facts are `needs_validation`'; do
    printf '%s\n' "$_s" | grep -q -- "$_r" \
      || { _fail "regra ausente: $_r" ""; return 1; }
  done
  _j=$(printf '%s\n' "$_s" | tr '\n' ' ')
  printf '%s\n' "$_j" | grep -q 'reports the path to the risk, not one *line per advisory' \
    || { _fail "regra de relatar o caminho, nao cada advisory, ausente" ""; return 1; }
  printf '%s\n' "$_j" | grep -q 'same location as the artifact is not *independent integrity' \
    || { _fail "regra do checksum da mesma origem ausente" ""; return 1; }
  grep -q 'Dependencies, CI and release' "$REPO_ROOT/plugins/cstk/skills/owasp-security/references/api-cicd.md" \
    || { _fail "api-cicd.md (CICD-SEC-3) sem apontar a regra" ""; return 1; }
}

run_all_scenarios
