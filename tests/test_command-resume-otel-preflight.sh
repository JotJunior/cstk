#!/bin/sh
# test_command-resume-otel-preflight.sh — issue #312.
#
# Caso real: uma filha de leva paralela foi relancada a mao com
# /feature-00c-resume num pane de tmux, sem o exporter OTel; 18 ondas
# fecharam com otel_usage null e nenhum aviso, porque so os commands de
# INICIO rodavam `otel-usage.sh preflight`. Os 2 resumes passam a roda-lo.
#
# Natureza: assert TEXTUAL nos .md (a integracao e a instrucao embutida no
# command, consumida por um agente LLM). O subcomando em si e coberto por
# tests/test_otel-usage.sh. Registrado como interno em
# tests/run.sh::_is_internal_test (orphan-check).
#
# Cobertura:
#   - preflight aparece nos 2 resumes, best-effort (`|| :`), ANTES do
#     spawn do orquestrador (primeira mencao a subagent_type)
#   - os 2 resumes repassam port-conflict e exporter-down ao operador
#   - o feature-00c-resume aponta o relancamento por `emit --resume`

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")" && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"

. "$TESTS_ROOT/lib/harness.sh"

CMD_RES_FEAT="$REPO_ROOT/plugins/cstk/commands/feature-00c-resume.md"
CMD_RES_AGENTE="$REPO_ROOT/plugins/cstk/commands/agente-00c-resume.md"

_line_of() {
  grep -nE "$2" "$1" 2>/dev/null | head -n1 | cut -d: -f1
}

# _assert_preflight_before_spawn FILE -> preflight presente, best-effort,
# antes do spawn do orquestrador, com os dois status de alerta citados.
_assert_preflight_before_spawn() {
  _f="$1"
  [ -f "$_f" ] || { _error "arquivo ausente" "$_f"; return 2; }
  _ln_pf=$(_line_of "$_f" 'OT_OUT=\$\(otel-usage\.sh preflight')
  _ln_spawn=$(_line_of "$_f" 'subagent_type')
  [ -n "$_ln_pf" ] || { _fail "preflight-ausente" "otel-usage.sh preflight nao encontrado em $_f"; return 1; }
  [ -n "$_ln_spawn" ] || { _fail "ancora-ausente" "subagent_type nao encontrado em $_f"; return 1; }
  [ "$_ln_pf" -lt "$_ln_spawn" ] \
    || { _fail "ordem" "preflight (L$_ln_pf) depois do spawn (L$_ln_spawn) em $_f"; return 1; }
  grep -Eq 'OT_OUT=\$\(otel-usage\.sh preflight 2>&1\) \|\| :' "$_f" \
    || { _fail "best-effort" "preflight sem '|| :' em $_f"; return 1; }
  grep -q 'status=port-conflict' "$_f" \
    || { _fail "aviso" "port-conflict nao repassado em $_f"; return 1; }
  grep -q 'status=exporter-down' "$_f" \
    || { _fail "aviso" "exporter-down nao repassado em $_f"; return 1; }
}

scenario_resume_feature_roda_preflight() { _assert_preflight_before_spawn "$CMD_RES_FEAT"; }
scenario_resume_agente_roda_preflight() { _assert_preflight_before_spawn "$CMD_RES_AGENTE"; }

scenario_resume_feature_aponta_emit_resume() {
  grep -q 'parallel-launch.sh emit --resume' "$CMD_RES_FEAT" \
    || { _fail "remediacao" "feature-00c-resume.md nao cita parallel-launch.sh emit --resume"; return 1; }
}

run_all_scenarios
