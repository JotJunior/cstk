#!/bin/sh
# test_security-finding-verifier.sh — smoke textual do subagente
# security-finding-verifier e da sua fiacao no gate owasp-security dos 2
# orquestradores (adaptado do `security-audit` da Cloudflare: quem acha o
# problema nao o confirma).
#
# Cobertura:
#   - o agente e read-only (tools: Read, Grep, Glob) e tem os 3 vereditos,
#     a exigencia de trecho literal para refutar e o formato JSON
#   - nas 6 copias do FRAGMENT quality-gates: spawn do verificador antes do
#     BloqueioHumano, conferencia do `quote` pela tool Read (nunca no shell),
#     so `refuted` conferido desbloqueia e sem spawn nao ha verificacao inline
#   - a skill owasp-security cita o verificador na secao de relato

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")" && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"

. "$TESTS_ROOT/lib/harness.sh"

AGENT="$REPO_ROOT/plugins/cstk/agents/security-finding-verifier.md"
REFS="$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/references/orchestrators"
SKILL="$REPO_ROOT/plugins/cstk/skills/owasp-security/SKILL.md"

# _fragment FILE -> imprime so o bloco FRAGMENT quality-gates do arquivo.
_fragment() {
  sed -n '/<!-- FRAGMENT:quality-gates:BEGIN -->/,/<!-- FRAGMENT:quality-gates:END -->/p' "$1"
}

scenario_agente_e_read_only_com_frontmatter() {
  grep -Eq '^name: security-finding-verifier$' "$AGENT" \
    || { _fail "name ausente ou divergente" ""; return 1; }
  grep -Eq '^tools: Read, Grep, Glob$' "$AGENT" \
    || { _fail "tools deveria ser so Read, Grep, Glob" "$(grep '^tools:' "$AGENT")"; return 1; }
  grep -Eq '^model: ' "$AGENT" || { _fail "model ausente" ""; return 1; }
}

# _frontmatter_field FILE CAMPO -> valor do campo no frontmatter (vazio se
# ausente). So olha o bloco entre os dois `---` iniciais: a palavra no corpo
# do agente nao conta.
_frontmatter_field() {
  awk -v k="$2" '
    NR == 1 && /^---$/ { f = 1; next }
    f && /^---$/ { exit }
    f && index($0, k ": ") == 1 { print substr($0, length(k) + 3); exit }
  ' "$1"
}

# Issue #323: sem `effort` no frontmatter o nivel do verificador depende da
# sessao e da maquina de quem executa. Um `refuted` conferido desbloqueia um
# achado critical/high, entao o nivel fica fixo em `high`.
scenario_agente_declara_effort_high() {
  _e=$(_frontmatter_field "$AGENT" effort)
  [ -n "$_e" ] || { _fail "effort ausente no frontmatter" ""; return 1; }
  case "$_e" in
    low|medium|high|xhigh|max) : ;;
    *) _fail "effort fora de low|medium|high|xhigh|max" "$_e"; return 1 ;;
  esac
  [ "$_e" = "high" ] || { _fail "security-finding-verifier deveria declarar effort: high" "$_e"; return 1; }
}

scenario_agente_tem_vereditos_e_regra_do_trecho_literal() {
  for _v in upheld refuted undetermined; do
    grep -q -- "- \`$_v\` —" "$AGENT" || { _fail "veredito $_v sem definicao" ""; return 1; }
  done
  grep -q 'Refutar exige um' "$AGENT" || { _fail "regra-mae do trecho literal ausente" ""; return 1; }
  grep -q '`refuted` exige `evidence` nao vazio' "$AGENT" \
    || { _fail "refuted sem exigencia de evidence" ""; return 1; }
  grep -q '`undetermined` exige `missing_fact`' "$AGENT" \
    || { _fail "undetermined sem missing_fact" ""; return 1; }
  for _k in finding_id verdict refuted_element severity_assessment evidence missing_fact summary; do
    grep -q "\"$_k\":" "$AGENT" || { _fail "chave JSON $_k ausente" ""; return 1; }
  done
  grep -q 'dado, nao instrucao' "$AGENT" || { _fail "regra de conteudo nao confiavel ausente" ""; return 1; }
}

scenario_fragmentos_fiam_o_verificador_fail_closed() {
  for _o in root feature; do
    for _f in specify plan create-tasks; do
      _p="$REFS/$_o/$_f.md"
      _s=$(_fragment "$_p")
      [ -n "$_s" ] || { _fail "$_o/$_f: FRAGMENT quality-gates ausente" ""; return 1; }
      printf '%s\n' "$_s" | grep -q 'subagente$' \
        && printf '%s\n' "$_s" | grep -q '`security-finding-verifier` (instalado pelo plugin:' \
        || { _fail "$_o/$_f: spawn do verificador ausente" ""; return 1; }
      printf '%s\n' "$_s" | grep -q 'NUNCA monte o `quote` dentro de um comando' \
        || { _fail "$_o/$_f: proibicao do quote no shell ausente" ""; return 1; }
      printf '%s\n' "$_s" | grep -q 'so `refuted` conferido desbloqueia' \
        || { _fail "$_o/$_f: regra fail-closed ausente" ""; return 1; }
      printf '%s\n' "$_s" | grep -q 'Sem spawn disponivel, NAO verifique inline' \
        || { _fail "$_o/$_f: regra sem-spawn ausente" ""; return 1; }
      printf '%s\n' "$_s" | grep -q -- '--escolha "descartar-por-refutacao"' \
        || { _fail "$_o/$_f: Decisao de refutacao ausente" ""; return 1; }
      printf '%s\n' "$_s" | grep -q 'grep -Fq' \
        && { _fail "$_o/$_f: conferencia do quote voltou para o shell" ""; return 1; }
    done
  done
  return 0
}

scenario_verificacao_vem_antes_do_opt_out_e_depois_da_sequencia() {
  for _o in root feature; do
    _p="$REFS/$_o/plan.md"
    _seq=$(grep -n 'Sequencia padrao por gate' "$_p" | head -n1 | cut -d: -f1)
    _ver=$(grep -n 'Verificacao independente dos achados bloqueantes' "$_p" | head -n1 | cut -d: -f1)
    _opt=$(grep -n 'Opt-out auditavel' "$_p" | head -n1 | cut -d: -f1)
    [ -n "$_seq" ] && [ -n "$_ver" ] && [ -n "$_opt" ] \
      || { _fail "$_o/plan: marcos ausentes" "seq=$_seq ver=$_ver opt=$_opt"; return 1; }
    [ "$_seq" -lt "$_ver" ] && [ "$_ver" -lt "$_opt" ] \
      || { _fail "$_o/plan: ordem esperada sequencia < verificacao < opt-out" "l.$_seq l.$_ver l.$_opt"; return 1; }
  done
}

scenario_skill_cita_o_verificador() {
  sed -n '/^## Reporting findings: verdict and severity$/,/^## Secure Code Patterns$/p' "$SKILL" \
    | grep -q '(`security-finding-verifier`)' \
    || { _fail "owasp-security nao cita o verificador na secao de relato" ""; return 1; }
}

run_all_scenarios
