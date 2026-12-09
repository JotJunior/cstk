#!/bin/sh
# test_eval-headless-exit.sh — o eval headless distingue "claude -p nao
# terminou bem" de divergencia (issue #267).
#
# Desde o Claude Code 2.1.337, `claude -p` sai com exit 1 (is_error: true)
# quando o auto mode nao conseguiu checar uma acao; e uma das causas de exit
# != 0, nao a unica (issue #278, verificado na 2.1.340). Um `claude` falso no PATH
# simula os dois desfechos sem gastar tokens: com exit 1 e asserções falhando,
# o eval sai 2 (nao avaliavel); com exit 0 e as mesmas asserções falhando,
# sai 1 (divergencia), como antes.
#
# Natureza: exercita tests/eval/eval_noninteractive-tier.sh (fora do gate).
# Registrado como interno em tests/run.sh::_is_internal_test.

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")" && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"

. "$TESTS_ROOT/lib/harness.sh"

EVAL="$REPO_ROOT/tests/eval/eval_noninteractive-tier.sh"

# _stub_claude RC -> diretorio com um `claude` que nada faz e sai com RC.
_stub_claude() {
  _sc="$TMPDIR_TEST/claude-rc-$1"
  mkdir -p "$_sc"
  printf '#!/bin/sh\nexit %s\n' "$1" > "$_sc/claude"
  chmod +x "$_sc/claude"
  printf '%s' "$_sc"
}

scenario_exit1_do_claude_vira_nao_avaliavel() {
  [ -f "$EVAL" ] || { _error "eval ausente" "$EVAL"; return 2; }
  capture env PATH="$(_stub_claude 1):$PATH" sh "$EVAL"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit" "esperado 2, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_noninteractive-tier|nao-avaliavel" || return 1
  assert_stdout_contains "2.1.337" || return 1
  assert_stdout_contains "Uma das causas possiveis" || return 1
}

scenario_exit0_com_falha_segue_divergente() {
  [ -f "$EVAL" ] || { _error "eval ausente" "$EVAL"; return 2; }
  capture env PATH="$(_stub_claude 0):$PATH" sh "$EVAL"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_noninteractive-tier|divergente" || return 1
}

run_all_scenarios
