#!/bin/sh
# test_eval-headless-exit.sh — os evals headless distinguem "claude -p nao
# terminou bem" de divergencia (issues #267 e #290).
#
# Causas conhecidas de exit 1 do `claude -p`: desde o Claude Code 2.1.337, o
# auto mode que nao conseguiu checar uma acao (is_error: true; issue #278,
# verificado na 2.1.340); desde a 2.1.346, a skill ou o comando que nao
# conseguiu montar o prompt, com `Shell command failed for pattern` no stdout
# em saida texto (medido na 2.1.346). Um `claude` falso no PATH simula os
# desfechos sem gastar tokens: com exit 1 e asserções falhando, o eval sai 2
# (nao avaliavel); com exit 0 e as mesmas asserções falhando, sai 1
# (divergencia), como antes.
#
# Natureza: exercita tests/eval/eval_noninteractive-tier.sh e
# tests/eval/eval_roadmap-wave-frontier.sh (fora do gate).
# Registrado como interno em tests/run.sh::_is_internal_test.

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")" && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"

. "$TESTS_ROOT/lib/harness.sh"

EVAL="$REPO_ROOT/tests/eval/eval_noninteractive-tier.sh"
EVAL_RW="$REPO_ROOT/tests/eval/eval_roadmap-wave-frontier.sh"

# _stub_claude RC -> diretorio com um `claude` que nada faz e sai com RC.
_stub_claude() {
  _sc="$TMPDIR_TEST/claude-rc-$1"
  mkdir -p "$_sc"
  printf '#!/bin/sh\nexit %s\n' "$1" > "$_sc/claude"
  chmod +x "$_sc/claude"
  printf '%s' "$_sc"
}

# _stub_claude_prompt_build -> `claude` que imita a falha ao montar o prompt
# da 2.1.346 em saida texto (linha observada) e sai com 1.
_stub_claude_prompt_build() {
  _sc="$TMPDIR_TEST/claude-prompt-build"
  mkdir -p "$_sc"
  cat > "$_sc/claude" <<'STUB'
#!/bin/sh
printf '%s\n' 'Shell command failed for pattern "!`false`": '
exit 1
STUB
  chmod +x "$_sc/claude"
  printf '%s' "$_sc"
}

# _fake_home -> HOME com o catalogo minimo que o eval do /roadmap-wave exige
# para nao pular (exit 2 por SKIP, que mascararia o resultado).
_fake_home() {
  _fh="$TMPDIR_TEST/home"
  mkdir -p "$_fh/.claude/commands" "$_fh/.claude/skills/agente-00c-runtime/scripts"
  : > "$_fh/.claude/commands/roadmap-wave.md"
  : > "$_fh/.claude/skills/agente-00c-runtime/scripts/parallel-launch.sh"
  printf '%s' "$_fh"
}

scenario_exit1_do_claude_vira_nao_avaliavel() {
  [ -f "$EVAL" ] || { _error "eval ausente" "$EVAL"; return 2; }
  capture env PATH="$(_stub_claude 1):$PATH" sh "$EVAL"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit" "esperado 2, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_noninteractive-tier|nao-avaliavel" || return 1
  assert_stdout_contains "2.1.337" || return 1
  assert_stdout_contains "2.1.346" || return 1
  assert_stdout_contains "montar o prompt" || return 1
  assert_stdout_contains "Causas conhecidas de exit 1" || return 1
  assert_stdout_not_contains "Causa identificada" || return 1
}

scenario_falha_ao_montar_prompt_cita_a_causa() {
  [ -f "$EVAL" ] || { _error "eval ausente" "$EVAL"; return 2; }
  capture env PATH="$(_stub_claude_prompt_build):$PATH" sh "$EVAL"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit" "esperado 2, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_noninteractive-tier|nao-avaliavel" || return 1
  assert_stdout_contains "falha ao montar o prompt (2.1.346)" || return 1
  assert_stdout_contains "Shell command failed for pattern" || return 1
}

scenario_exit0_com_falha_segue_divergente() {
  [ -f "$EVAL" ] || { _error "eval ausente" "$EVAL"; return 2; }
  capture env PATH="$(_stub_claude 0):$PATH" sh "$EVAL"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_noninteractive-tier|divergente" || return 1
}

scenario_roadmap_wave_exit1_vira_nao_avaliavel() {
  [ -f "$EVAL_RW" ] || { _error "eval ausente" "$EVAL_RW"; return 2; }
  capture env HOME="$(_fake_home)" PATH="$(_stub_claude 1):$PATH" sh "$EVAL_RW"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit" "esperado 2, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_roadmap-wave-frontier|nao-avaliavel" || return 1
  assert_stdout_contains "2.1.337" || return 1
  assert_stdout_contains "2.1.346" || return 1
}

scenario_roadmap_wave_falha_ao_montar_prompt_cita_a_causa() {
  [ -f "$EVAL_RW" ] || { _error "eval ausente" "$EVAL_RW"; return 2; }
  capture env HOME="$(_fake_home)" PATH="$(_stub_claude_prompt_build):$PATH" sh "$EVAL_RW"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit" "esperado 2, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_roadmap-wave-frontier|nao-avaliavel" || return 1
  assert_stdout_contains "falha ao montar o prompt (2.1.346)" || return 1
}

scenario_roadmap_wave_exit0_com_falha_segue_divergente() {
  [ -f "$EVAL_RW" ] || { _error "eval ausente" "$EVAL_RW"; return 2; }
  capture env HOME="$(_fake_home)" PATH="$(_stub_claude 0):$PATH" sh "$EVAL_RW"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_roadmap-wave-frontier|divergente" || return 1
}

run_all_scenarios
