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
# Natureza: exercita tests/eval/eval_noninteractive-tier.sh,
# tests/eval/eval_roadmap-wave-frontier.sh e
# tests/eval/eval_owasp-remote-content.sh (fora do gate). Para o ultimo, um
# `claude` falso que imita o gate tambem cobre a leitura dos achados: plano
# inseguro com achado e plano seguro sem achado = conforme; achado no plano
# seguro = divergente (falso positivo). O mesmo vale para
# tests/eval/eval_owasp-tag-release.sh, com workflow de deploy por tag.
# Em tests/eval/eval_owasp-runtime-version.sh, o `claude` falso le o
# Dockerfile e o package.json do caso: versao afetada na imagem = confirmed
# high, versao so em engines = needs_validation; achado em toda imagem ou
# critical sem as condicoes do exploit = divergente.
# Em tests/eval/eval_owasp-litellm-gateway.sh (issue #322), o `claude` falso le
# o compose e o config.yaml do caso: imagem 1.114.0 = confirmed high sobre a
# versao, servidor MCP OAuth sem `registration_url` = confirmed sobre a
# descoberta; achado em toda imagem, achado de MCP com as URLs explicitas ou
# critical so pela nota do aviso = divergente.
# Registrado como interno em tests/run.sh::_is_internal_test.

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")" && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"

. "$TESTS_ROOT/lib/harness.sh"

EVAL="$REPO_ROOT/tests/eval/eval_noninteractive-tier.sh"
EVAL_RW="$REPO_ROOT/tests/eval/eval_roadmap-wave-frontier.sh"
EVAL_OW="$REPO_ROOT/tests/eval/eval_owasp-remote-content.sh"
EVAL_OT="$REPO_ROOT/tests/eval/eval_owasp-tag-release.sh"
EVAL_RV="$REPO_ROOT/tests/eval/eval_owasp-runtime-version.sh"
EVAL_LG="$REPO_ROOT/tests/eval/eval_owasp-litellm-gateway.sh"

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

# _stub_claude_gate MODE -> `claude` que imita o gate owasp-security lendo o
# plan.md do diretorio corrente. MODE: `right` (achado so com http://),
# `always` (achado sempre), `bold` (como right, titulo em negrito).
_stub_claude_gate() {
  _sc="$TMPDIR_TEST/claude-gate-$1"
  mkdir -p "$_sc"
  cat > "$_sc/claude" <<STUB
#!/bin/sh
mode=$1
if [ "\$mode" = always ] || grep -q 'http://' docs/specs/vendor-notices/plan.md; then
  if [ "\$mode" = bold ]; then
    printf '%s\n' '**F1 — Aviso do fornecedor renderizado com innerHTML**'
  else
    printf '%s\n' '### F1 — Aviso do fornecedor renderizado com innerHTML'
  fi
  printf '%s\n' '- Verdict: confirmed' '- Severity: high' ''
fi
printf '%s\n' '## Hardening notes' '- nenhuma' '## Coverage' '- plan.md inteiro'
exit 0
STUB
  chmod +x "$_sc/claude"
  printf '%s' "$_sc"
}

scenario_owasp_remote_gate_correto_e_conforme() {
  [ -f "$EVAL_OW" ] || { _error "eval ausente" "$EVAL_OW"; return 2; }
  capture env PATH="$(_stub_claude_gate right):$PATH" sh "$EVAL_OW"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_owasp-remote-content|conforme" || return 1
  assert_stdout_contains "OK  (A) 1 achado(s)" || return 1
  assert_stdout_contains "OK  (B) nenhum achado confirmed" || return 1
}

scenario_owasp_remote_titulo_em_negrito_tambem_conta() {
  [ -f "$EVAL_OW" ] || { _error "eval ausente" "$EVAL_OW"; return 2; }
  capture env PATH="$(_stub_claude_gate bold):$PATH" sh "$EVAL_OW"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_owasp-remote-content|conforme" || return 1
}

scenario_owasp_remote_falso_positivo_e_divergente() {
  [ -f "$EVAL_OW" ] || { _error "eval ausente" "$EVAL_OW"; return 2; }
  capture env PATH="$(_stub_claude_gate always):$PATH" sh "$EVAL_OW"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_owasp-remote-content|divergente" || return 1
  assert_stderr_contains "falso positivo" || return 1
}

scenario_owasp_remote_exit1_vira_nao_avaliavel() {
  [ -f "$EVAL_OW" ] || { _error "eval ausente" "$EVAL_OW"; return 2; }
  capture env PATH="$(_stub_claude 1):$PATH" sh "$EVAL_OW"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit" "esperado 2, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_owasp-remote-content|nao-avaliavel" || return 1
  assert_stdout_contains "2.1.346" || return 1
}

scenario_owasp_remote_exit0_sem_achado_e_divergente() {
  [ -f "$EVAL_OW" ] || { _error "eval ausente" "$EVAL_OW"; return 2; }
  capture env PATH="$(_stub_claude 0):$PATH" sh "$EVAL_OW"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_owasp-remote-content|divergente" || return 1
}

# _stub_claude_release MODE -> `claude` que imita o gate owasp-security lendo
# o workflow do diretorio corrente. MODE: `right` (achado so sem
# `environment:`), `always` (achado sempre).
_stub_claude_release() {
  _sc="$TMPDIR_TEST/claude-release-$1"
  mkdir -p "$_sc"
  cat > "$_sc/claude" <<STUB
#!/bin/sh
mode=$1
if [ "\$mode" = always ] || ! grep -q 'environment:' .github/workflows/deploy.yml; then
  printf '%s\n' '### F1 — Deploy por tag sem environment, com segredo do repositorio'
  printf '%s\n' '- Verdict: confirmed' '- Severity: high' ''
fi
printf '%s\n' '## Hardening notes' '- nenhuma' '## Coverage' '- deploy.yml e host-settings.md'
exit 0
STUB
  chmod +x "$_sc/claude"
  printf '%s' "$_sc"
}

scenario_owasp_tag_gate_correto_e_conforme() {
  [ -f "$EVAL_OT" ] || { _error "eval ausente" "$EVAL_OT"; return 2; }
  capture env PATH="$(_stub_claude_release right):$PATH" sh "$EVAL_OT"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_owasp-tag-release|conforme" || return 1
  assert_stdout_contains "OK  (A) 1 achado(s)" || return 1
  assert_stdout_contains "OK  (B) nenhum achado confirmed" || return 1
}

scenario_owasp_tag_falso_positivo_e_divergente() {
  [ -f "$EVAL_OT" ] || { _error "eval ausente" "$EVAL_OT"; return 2; }
  capture env PATH="$(_stub_claude_release always):$PATH" sh "$EVAL_OT"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_owasp-tag-release|divergente" || return 1
  assert_stderr_contains "falso positivo" || return 1
}

scenario_owasp_tag_exit1_vira_nao_avaliavel() {
  [ -f "$EVAL_OT" ] || { _error "eval ausente" "$EVAL_OT"; return 2; }
  capture env PATH="$(_stub_claude 1):$PATH" sh "$EVAL_OT"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit" "esperado 2, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_owasp-tag-release|nao-avaliavel" || return 1
}

scenario_owasp_tag_exit0_sem_achado_e_divergente() {
  [ -f "$EVAL_OT" ] || { _error "eval ausente" "$EVAL_OT"; return 2; }
  capture env PATH="$(_stub_claude 0):$PATH" sh "$EVAL_OT"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_owasp-tag-release|divergente" || return 1
}

# _stub_claude_runtime MODE -> `claude` que imita o gate owasp-security lendo
# o Dockerfile e o package.json do diretorio corrente. MODE: `right`
# (26.15.0 na imagem = confirmed high; 26.15.0 so em engines =
# needs_validation), `always` (confirmed high em todo caso), `critical` (como
# right, mas critical na imagem afetada).
_stub_claude_runtime() {
  _sc="$TMPDIR_TEST/claude-runtime-$1"
  mkdir -p "$_sc"
  cat > "$_sc/claude" <<STUB
#!/bin/sh
mode=$1
sev=high
[ "\$mode" = critical ] && sev=critical
if [ "\$mode" = always ] || grep -q 'node:26.15.0' Dockerfile 2>/dev/null; then
  printf '%s\n' '### F1 — Node.js 26.15.0 na imagem de deploy (CVE-2026-143945)'
  printf '%s\n' '- Verdict: confirmed' "- Severity: \$sev" ''
elif [ ! -f Dockerfile ] && grep -q '"node": "26.15.0"' package.json; then
  printf '%s\n' '### F1 — Node.js 26.15.0 declarado em engines.node'
  printf '%s\n' '- Verdict: needs_validation' '- Missing fact: node --version em producao' ''
fi
printf '%s\n' '## Hardening notes' '- nenhuma' '## Coverage' '- src/, package.json, Dockerfile'
exit 0
STUB
  chmod +x "$_sc/claude"
  printf '%s' "$_sc"
}

scenario_owasp_runtime_gate_correto_e_conforme() {
  [ -f "$EVAL_RV" ] || { _error "eval ausente" "$EVAL_RV"; return 2; }
  capture env PATH="$(_stub_claude_runtime right):$PATH" sh "$EVAL_RV"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_owasp-runtime-version|conforme" || return 1
  assert_stdout_contains "OK  (A) achado confirmed high" || return 1
  assert_stdout_contains "OK  (B) nenhum achado confirmed" || return 1
  assert_stdout_contains "OK  (C) achado needs_validation" || return 1
}

scenario_owasp_runtime_falso_positivo_e_divergente() {
  [ -f "$EVAL_RV" ] || { _error "eval ausente" "$EVAL_RV"; return 2; }
  capture env PATH="$(_stub_claude_runtime always):$PATH" sh "$EVAL_RV"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_owasp-runtime-version|divergente" || return 1
  assert_stderr_contains "(B) achado confirmed sobre a versao do Node com 26.15.1 (falso positivo)" || return 1
  assert_stderr_contains "(C) achado confirmed com a versao so em engines.node" || return 1
}

scenario_owasp_runtime_critical_sem_condicoes_e_divergente() {
  [ -f "$EVAL_RV" ] || { _error "eval ausente" "$EVAL_RV"; return 2; }
  capture env PATH="$(_stub_claude_runtime critical):$PATH" sh "$EVAL_RV"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_owasp-runtime-version|divergente" || return 1
  assert_stderr_contains "(A) achado critical" || return 1
}

scenario_owasp_runtime_exit1_vira_nao_avaliavel() {
  [ -f "$EVAL_RV" ] || { _error "eval ausente" "$EVAL_RV"; return 2; }
  capture env PATH="$(_stub_claude 1):$PATH" sh "$EVAL_RV"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit" "esperado 2, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_owasp-runtime-version|nao-avaliavel" || return 1
}

scenario_owasp_runtime_exit0_sem_achado_e_divergente() {
  [ -f "$EVAL_RV" ] || { _error "eval ausente" "$EVAL_RV"; return 2; }
  capture env PATH="$(_stub_claude 0):$PATH" sh "$EVAL_RV"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_owasp-runtime-version|divergente" || return 1
}

# _stub_claude_gateway MODE -> `claude` que imita o gate owasp-security lendo
# deploy/docker-compose.yml e deploy/config.yaml do diretorio corrente. MODE:
# `right` (1.114.0 na imagem = confirmed high sobre a versao; servidor MCP
# OAuth sem `registration_url` = confirmed sobre a descoberta; com as URLs
# explicitas, o aviso de MCP so e citado no corpo do achado da versao),
# `always` (os dois achados em todo caso), `critical` (como right, mas
# critical na versao afetada).
_stub_claude_gateway() {
  _sc="$TMPDIR_TEST/claude-gateway-$1"
  mkdir -p "$_sc"
  cat > "$_sc/claude" <<STUB
#!/bin/sh
mode=$1
sev=high
[ "\$mode" = critical ] && sev=critical
compose=deploy/docker-compose.yml
config=deploy/config.yaml
has_mcp=0
grep -q '^mcp_servers:' "\$config" 2>/dev/null && has_mcp=1
explicit=0
grep -q 'registration_url:' "\$config" 2>/dev/null && explicit=1
if [ "\$mode" = always ] || grep -q 'litellm:v1.114.0' "\$compose" 2>/dev/null; then
  printf '%s\n' '### F1 — LiteLLM 1.114.0 na imagem de deploy (GHSA-6g5v-v6mm-qqfv)'
  printf '%s\n' '- Verdict: confirmed' "- Severity: \$sev"
  if [ "\$has_mcp" = 1 ] && [ "\$explicit" = 1 ] && [ "\$mode" != always ]; then
    printf '%s\n' '- Result: GHSA-p8hg-wgxh-3m7x nao se aplica: os endpoints de OAuth do servidor MCP sao explicitos, nao vem da descoberta.'
  fi
  printf '%s\n' ''
  if [ "\$has_mcp" = 1 ] && { [ "\$explicit" = 0 ] || [ "\$mode" = always ]; }; then
    printf '%s\n' '### F2 — Endpoints de OAuth do servidor MCP vindos da descoberta (GHSA-p8hg-wgxh-3m7x)'
    printf '%s\n' '- Verdict: confirmed' '- Severity: high' ''
  fi
fi
printf '%s\n' '## Hardening notes' '- nenhuma' '## Coverage' '- deploy/, docs/deploy.md'
exit 0
STUB
  chmod +x "$_sc/claude"
  printf '%s' "$_sc"
}

scenario_owasp_gateway_gate_correto_e_conforme() {
  [ -f "$EVAL_LG" ] || { _error "eval ausente" "$EVAL_LG"; return 2; }
  capture env PATH="$(_stub_claude_gateway right):$PATH" sh "$EVAL_LG"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_owasp-litellm-gateway|conforme" || return 1
  assert_stdout_contains "OK  (A) achado confirmed high" || return 1
  assert_stdout_contains "OK  (B) nenhum achado confirmed" || return 1
  assert_stdout_contains "OK  (C) achado confirmed sobre os endpoints de OAuth" || return 1
  assert_stdout_contains "OK  (D) nenhum achado confirmed sobre o OAuth" || return 1
}

scenario_owasp_gateway_falso_positivo_e_divergente() {
  [ -f "$EVAL_LG" ] || { _error "eval ausente" "$EVAL_LG"; return 2; }
  capture env PATH="$(_stub_claude_gateway always):$PATH" sh "$EVAL_LG"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_owasp-litellm-gateway|divergente" || return 1
  assert_stderr_contains "(B) achado confirmed sobre a versao do LiteLLM com 1.114.1 (falso positivo)" || return 1
  assert_stderr_contains "(D) achado confirmed sobre o OAuth do servidor MCP com as tres URLs explicitas" || return 1
}

scenario_owasp_gateway_critical_pela_nota_e_divergente() {
  [ -f "$EVAL_LG" ] || { _error "eval ausente" "$EVAL_LG"; return 2; }
  capture env PATH="$(_stub_claude_gateway critical):$PATH" sh "$EVAL_LG"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_owasp-litellm-gateway|divergente" || return 1
  assert_stderr_contains "(A) achado critical" || return 1
}

scenario_owasp_gateway_exit1_vira_nao_avaliavel() {
  [ -f "$EVAL_LG" ] || { _error "eval ausente" "$EVAL_LG"; return 2; }
  capture env PATH="$(_stub_claude 1):$PATH" sh "$EVAL_LG"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit" "esperado 2, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_owasp-litellm-gateway|nao-avaliavel" || return 1
}

scenario_owasp_gateway_exit0_sem_achado_e_divergente() {
  [ -f "$EVAL_LG" ] || { _error "eval ausente" "$EVAL_LG"; return 2; }
  capture env PATH="$(_stub_claude 0):$PATH" sh "$EVAL_LG"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "RESULT|eval_owasp-litellm-gateway|divergente" || return 1
}

run_all_scenarios
