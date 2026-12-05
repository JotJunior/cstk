#!/bin/sh
# test_command-interrupted-wave.sh — smoke textual do tratamento de onda
# interrompida nos 4 commands pai (issue #258).
#
# Cobertura:
#   - nos 4 commands pai, a notificacao `<status>killed</status>` leva a
#     `close-interrupted --cause operator-stop` ANTES do gate de testes e do
#     `reconcile-wave --state-dir` (o reconcile daria a etapa como concluida
#     e avancaria a fase)
#   - os 4 proibem agendar a proxima onda nesse caso
#   - os 2 resumes tem o fallback `acquire --force` e o caminho de onda
#     aberta: `wakeup-check` + confirmacao do operador + `--force-abandoned`
#     + `close-interrupted --cause session-lost`, nessa ordem
#
# Os subcomandos em si sao cobertos por test_state-ondas.sh e
# test_state-lock.sh.

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")" && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"

. "$TESTS_ROOT/lib/harness.sh"

CMDS="$REPO_ROOT/plugins/cstk/commands"

_line_of() {
  grep -nE -- "$2" "$1" 2>/dev/null | head -n1 | cut -d: -f1
}

scenario_killed_fecha_sem_avancar_antes_do_gate_e_do_reconcile() {
  for _f in feature-00c feature-00c-resume agente-00c agente-00c-resume; do
    _p="$CMDS/$_f.md"
    _k=$(_line_of "$_p" '<status>killed</status>')
    _c=$(_line_of "$_p" 'state-ondas\.sh close-interrupted --state-dir .* --cause operator-stop')
    _g=$(_line_of "$_p" 'gate-verify\.sh run --state-dir')
    _r=$(_line_of "$_p" '^state-ondas\.sh reconcile-wave --state-dir')
    [ -n "$_k" ] || { _fail "$_f: sinal <status>killed</status> ausente" ""; return 1; }
    [ -n "$_c" ] || { _fail "$_f: close-interrupted --cause operator-stop ausente" ""; return 1; }
    [ -n "$_g" ] && [ -n "$_r" ] || { _fail "$_f: gate ou reconcile ausente" ""; return 1; }
    [ "$_k" -lt "$_c" ] || { _fail "$_f: o sinal (l.$_k) deveria vir antes do close-interrupted (l.$_c)" ""; return 1; }
    [ "$_c" -lt "$_g" ] || { _fail "$_f: close-interrupted (l.$_c) deveria vir antes do gate (l.$_g)" ""; return 1; }
    [ "$_c" -lt "$_r" ] || { _fail "$_f: close-interrupted (l.$_c) deveria vir antes do reconcile (l.$_r)" ""; return 1; }
  done
}

scenario_killed_nao_agenda_e_falha_do_fechamento_nao_reconcilia() {
  for _f in feature-00c feature-00c-resume agente-00c agente-00c-resume; do
    _p="$CMDS/$_f.md"
    grep -q 'NAO capture nem derive `Schedule intent` e NAO chame `ScheduleWakeup`' "$_p" \
      || { _fail "$_f: proibicao de agendar ausente" ""; return 1; }
    grep -q 'NAO capture, NAO derive e NAO agende nada' "$_p" \
      || { _fail "$_f: excecao na secao de agendamento ausente" ""; return 1; }
    grep -q '`CI_RC` diferente de 0: NAO chame o `reconcile-wave`' "$_p" \
      || { _fail "$_f: regra para falha do close-interrupted ausente" ""; return 1; }
    grep -q 'nunca o texto livre do subagente' "$_p" \
      || { _fail "$_f: regra do sinal estrutural ausente" ""; return 1; }
  done
}

scenario_resumes_tem_fallback_force() {
  for _f in feature-00c-resume agente-00c-resume; do
    grep -qE '\|\| state-lock\.sh acquire --state-dir .* --force( \\)?$' "$CMDS/$_f.md" \
      || { _fail "$_f: fallback acquire --force ausente" ""; return 1; }
  done
}

scenario_resumes_recuperam_onda_aberta_com_confirmacao() {
  for _f in feature-00c-resume agente-00c-resume; do
    _p="$CMDS/$_f.md"
    _h=$(_line_of "$_p" 'Lock negado com onda ABERTA: onda interrompida')
    _w=$(grep -nE 'state-ondas\.sh wakeup-check --state-dir' "$_p" | cut -d: -f1 | awk -v h="$_h" '$1 > h { print; exit }')
    _q=$(_line_of "$_p" 'Com a confirmacao do operador \(nunca por conta propria\)')
    _a=$(_line_of "$_p" 'state-lock\.sh acquire --state-dir .* --force-abandoned \|\| exit 3')
    _c=$(_line_of "$_p" 'state-ondas\.sh close-interrupted --state-dir .* --cause session-lost')
    [ -n "$_h" ] || { _fail "$_f: bloco de onda aberta ausente" ""; return 1; }
    [ -n "$_w" ] || { _fail "$_f: wakeup-check depois do bloco ausente" ""; return 1; }
    [ -n "$_q" ] || { _fail "$_f: exigencia de confirmacao ausente" ""; return 1; }
    [ -n "$_a" ] || { _fail "$_f: acquire --force-abandoned ausente" ""; return 1; }
    [ -n "$_c" ] || { _fail "$_f: close-interrupted --cause session-lost ausente" ""; return 1; }
    [ "$_w" -lt "$_q" ] && [ "$_q" -lt "$_a" ] && [ "$_a" -lt "$_c" ] \
      || { _fail "$_f: ordem esperada wakeup-check < confirmacao < force-abandoned < close-interrupted" "l.$_w l.$_q l.$_a l.$_c"; return 1; }
    grep -q 'stalled (wave-open last-activity=<ISO> idle-seconds=<N>)' "$_p" \
      || { _fail "$_f: leitura do estado stalled ausente" ""; return 1; }
    grep -q 'NAO afirme que' "$_p" \
      || { _fail "$_f: ressalva para ok (wave-open) ausente" ""; return 1; }
  done
}

run_all_scenarios
