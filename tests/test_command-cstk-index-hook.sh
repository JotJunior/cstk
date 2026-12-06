#!/bin/sh
# test_command-cstk-index-hook.sh — smoke textual sobre os 4 commands pai
# (feature-00c, feature-00c-resume, agente-00c, agente-00c-resume) que
# integram a regeneracao automatica de docs/README.md (cstk-index).
#
# Feature: cstk-index
# Ref: docs/specs/cstk-index/contracts/orchestrator-hook.md (H1-H3)
#      docs/specs/cstk-index/quickstart.md Cenario 14
#      docs/specs/cstk-index/tasks.md FASE 6 (6.4)
#
# Natureza: assert TEXTUAL nos .md (a integracao e a instrucao embutida no
# proprio command, consumida por um agente LLM). Registrado como interno em
# tests/run.sh::_is_internal_test (mesmo padrao de test_command-wave-summary.sh).

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")" && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"

. "$TESTS_ROOT/lib/harness.sh"

CMDS="feature-00c feature-00c-resume agente-00c agente-00c-resume"

_cmd_path() { printf '%s/plugins/cstk/commands/%s.md' "$REPO_ROOT" "$1"; }

# _section FILE -> imprime a secao de regeneracao do indice (do heading ate o
# proximo heading `### `/`## `).
_section() {
  awk '/^### [0-9a-z.]+ Regeneracao automatica do indice docs\/README\.md/ { on = 1; print; next }
       on && /^(### |## )/ { exit }
       on { print }' "$1"
}

_line_of() { grep -nE "$2" "$1" 2>/dev/null | head -n1 | cut -d: -f1; }

scenario_secao_existe_com_condicao_de_disparo() {
  for _c in $CMDS; do
    _f=$(_cmd_path "$_c")
    [ -f "$_f" ] || { _error "arquivo ausente" "$_f"; return 2; }
    _s=$(_section "$_f")
    [ -n "$_s" ] || { _fail "secao" "$_c: secao de regeneracao do indice ausente"; return 1; }
    for _p in 'concluida:concluido' 'concluida:concluido_roadmap' \
              '\.execution\.status' '\.execution\.termination_reason' \
              'generate --root "\$_ci_root" --quiet'; do
      printf '%s\n' "$_s" | grep -qE -- "$_p" || { _fail "condicao" "$_c: '$_p' ausente na secao"; return 1; }
    done
  done
}

scenario_posicao_apos_cleanup_ou_lock_e_antes_da_apresentacao() {
  for _c in $CMDS; do
    _f=$(_cmd_path "$_c")
    _ln=$(_line_of "$_f" '^### [0-9a-z.]+ Regeneracao automatica do indice')
    [ -n "$_ln" ] || { _fail "posicao" "$_c: secao ausente"; return 1; }
    case "$_c" in
      feature-00c)
        _a=$(_line_of "$_f" '^### 6\. Cleanup'); _b=$(_line_of "$_f" '^## Exit codes') ;;
      feature-00c-resume)
        _a=$(_line_of "$_f" '^### 5\. Cleanup'); _b=$(_line_of "$_f" '^## Exit codes') ;;
      agente-00c)
        _a=$(_line_of "$_f" '^### 5\.ter Liberacao do lock'); _b=$(_line_of "$_f" '^### 6\. Apresentacao do resultado') ;;
      agente-00c-resume)
        _a=$(_line_of "$_f" '^### 8\.ter Encerramento do servidor MCP'); _b=$(_line_of "$_f" '^### 9\. Apresentar resultado ao operador') ;;
    esac
    [ -n "$_a" ] && [ -n "$_b" ] || { _fail "posicao" "$_c: ancoras ausentes (a=$_a b=$_b)"; return 1; }
    [ "$_a" -lt "$_ln" ] && [ "$_ln" -lt "$_b" ] \
      || { _fail "posicao" "$_c: secao na linha $_ln fora do intervalo ($_a, $_b)"; return 1; }
  done
}

scenario_asserts_negativos_sem_commit_e_sem_escrita_de_estado() {
  for _c in $CMDS; do
    _s=$(_section "$(_cmd_path "$_c")")
    # a secao so cita git add/commit na forma de proibicao ("NUNCA cria commit")
    printf '%s\n' "$_s" | grep -qE 'git (add|commit)' && { _fail "h1" "$_c: secao contem git add/commit"; return 1; }
    printf '%s\n' "$_s" | grep -qE 'state-rw\.sh (set|write)|state-ondas\.sh|state-decisions\.sh' \
      && { _fail "h2" "$_c: secao escreve estado"; return 1; }
    printf '%s\n' "$_s" | grep -qE '^[[:space:]]*(exit|return)[[:space:]]' && { _fail "h2" "$_c: secao propaga exit"; return 1; }
    printf '%s\n' "$_s" | grep -q 'NUNCA propaga o exit' || { _fail "h2" "$_c: regra de nao-propagacao ausente"; return 1; }
  done
}

scenario_script_ausente_e_exit_diferente_de_zero_viram_linha_visivel() {
  for _c in $CMDS; do
    _s=$(_section "$(_cmd_path "$_c")")
    printf '%s\n' "$_s" | grep -q 'indice nao regenerado (skill cstk-index nao instalada)' \
      || { _fail "visivel" "$_c: linha de script ausente nao encontrada"; return 1; }
    printf '%s\n' "$_s" | grep -q 'indice nao regenerado (exit \$_ci_rc)' \
      || { _fail "visivel" "$_c: linha de exit != 0 nao encontrada"; return 1; }
  done
}

scenario_texto_normativo_identico_nos_4_commands() {
  _ref=""
  for _c in $CMDS; do
    _body=$(_section "$(_cmd_path "$_c")" | sed '1d')
    if [ -z "$_ref" ]; then _ref=$_body; continue; fi
    [ "$_ref" = "$_body" ] || { _fail "identico" "$_c: texto normativo diverge dos demais"; return 1; }
  done
}

scenario_prompts_base_dos_orquestradores_nao_citam_cstk_index() {
  for _a in agente-00c-orchestrator agente-00c-feature-orchestrator; do
    grep -q 'cstk-index' "$REPO_ROOT/plugins/cstk/agents/$_a.md" \
      && { _fail "paridade" "$_a.md foi editado (paridade congelada)"; return 1; }
  done
  return 0
}

run_all_scenarios "$0"
