#!/bin/sh
# test_hooks.sh — cobre cli/lib/hooks.sh (FASE 7.1).
#
# Cobre Scenarios 4 (jq presente) e 5 (jq ausente, settings.json
# pre-existente intocado). Usa PATH controlado via `env -i` para forcar
# ausencia de jq sem precisar desinstalar.

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"

. "$TESTS_ROOT/lib/harness.sh"

CSTK_LIB="$REPO_ROOT/cli/lib"
export CSTK_LIB

# _has_jq: checa se o ambiente tem jq disponivel (necessario para os
# cenarios "com jq"; sem jq, escapamos com ERROR para nao falsear PASS).
_has_jq() {
  command -v jq >/dev/null 2>&1
}

# _make_shim_path: cria dir em $TMPDIR_TEST/shimbin com symlinks para
# binarios POSIX essenciais (sh, mktemp, awk, etc.) EXCETO jq. Resolve
# o problema do approach antigo (filtrar dirs do PATH) que em ambientes
# CI Linux remove /usr/bin junto com jq, perdendo sh/awk/etc. Tambem
# usado em test_hooks-integration.sh — manter listas de binarios em sync.
_make_shim_path() {
  _shim="$TMPDIR_TEST/shimbin"
  mkdir -p "$_shim"
  for _cmd in sh mktemp awk sed grep find head printf cp mv rm mkdir \
              chmod ls dirname basename tr cut wc env command sort \
              uniq date cat tar gzip gunzip xz bzip2 curl shasum sha256sum; do
    _src=$(command -v "$_cmd" 2>/dev/null) || continue
    [ -n "$_src" ] || continue
    ln -sf "$_src" "$_shim/$_cmd" 2>/dev/null || :
  done
  printf '%s' "$_shim"
}

# ==== detect_jq ====

scenario_detect_jq_presente() {
  if ! _has_jq; then
    _error "no_jq" "jq nao disponivel — pulando cenario com-jq"
    return 2
  fi
  capture sh -c ". $CSTK_LIB/hooks.sh && detect_jq"
  if [ "$_CAPTURED_EXIT" != 0 ]; then
    _fail "detect com jq" "$_CAPTURED_EXIT"
    return 1
  fi
}

scenario_detect_jq_ausente() {
  _path_clean=$(_make_shim_path)
  # Normaliza exit via if/exit. Em dash + Ubuntu CI o pattern `cmd && detect_jq`
  # ocasionalmente exit 127 (causa nao-clara — possivelmente lookup de
  # `command` builtin via PATH sob env -i quando shim nao tem todos os
  # binarios resolvidos). if/exit forca exit 0 ou 1 deterministicamente.
  capture env -i PATH="$_path_clean" CSTK_LIB="$CSTK_LIB" sh -c '
    . "$CSTK_LIB/hooks.sh"
    if detect_jq; then exit 0; else exit 1; fi
  '
  if [ "$_CAPTURED_EXIT" != 1 ]; then
    _fail "detect sem jq" "esperado 1, obtido $_CAPTURED_EXIT"
    return 1
  fi
}

# ==== merge_settings (Scenario 4: jq presente) ====

scenario_merge_target_inexistente_copia() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  printf '{"foo":1}\n' > "$TMPDIR_TEST/source.json"
  capture sh -c ". $CSTK_LIB/hooks.sh && merge_settings $TMPDIR_TEST/target.json $TMPDIR_TEST/source.json"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "merge cria target" "$_CAPTURED_STDERR"; return 1; }
  [ -f "$TMPDIR_TEST/target.json" ] || { _fail "target nao criado" ""; return 1; }
  # Conteudo == source
  diff -q "$TMPDIR_TEST/target.json" "$TMPDIR_TEST/source.json" >/dev/null \
    || { _fail "target != source" ""; return 1; }
}

scenario_merge_target_existe_target_vence() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  printf '{"existing":"keep","conflict":"OLD"}\n' > "$TMPDIR_TEST/target.json"
  printf '{"new":"add","conflict":"NEW","nested":{"x":1}}\n' > "$TMPDIR_TEST/source.json"
  capture sh -c ". $CSTK_LIB/hooks.sh && merge_settings $TMPDIR_TEST/target.json $TMPDIR_TEST/source.json"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "merge exit" "$_CAPTURED_STDERR"; return 1; }

  # Target deve ter: existing (preservado), new (adicionado), nested (adicionado),
  # e conflict deve ser OLD (target vence).
  jq -e '.existing == "keep"' "$TMPDIR_TEST/target.json" >/dev/null \
    || { _fail "existing perdido" ""; return 1; }
  jq -e '.new == "add"' "$TMPDIR_TEST/target.json" >/dev/null \
    || { _fail "new nao adicionado" ""; return 1; }
  jq -e '.nested.x == 1' "$TMPDIR_TEST/target.json" >/dev/null \
    || { _fail "nested nao adicionado" ""; return 1; }
  jq -e '.conflict == "OLD"' "$TMPDIR_TEST/target.json" >/dev/null \
    || { _fail "target nao venceu conflito" "$(cat $TMPDIR_TEST/target.json)"; return 1; }
  # Backup criado
  [ -f "$TMPDIR_TEST/target.json.bak" ] || { _fail "backup ausente" ""; return 1; }
}

# ==== merge_settings rejeita JSON invalido ====

scenario_merge_source_invalido_aborta() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  printf '{"target":1}\n' > "$TMPDIR_TEST/target.json"
  printf 'not json\n' > "$TMPDIR_TEST/bad.json"
  capture sh -c ". $CSTK_LIB/hooks.sh && merge_settings $TMPDIR_TEST/target.json $TMPDIR_TEST/bad.json"
  if [ "$_CAPTURED_EXIT" != 1 ]; then
    _fail "JSON ruim exit" "esperado 1, obtido $_CAPTURED_EXIT"
    return 1
  fi
  # Target intacto
  jq -e '.target == 1' "$TMPDIR_TEST/target.json" >/dev/null \
    || { _fail "target alterado em falha" ""; return 1; }
}

# ==== merge_settings sem jq aborta (Scenario 5 — guarda defensiva FR-009d) ====

scenario_merge_sem_jq_aborta() {
  printf '{"x":1}\n' > "$TMPDIR_TEST/target.json"
  printf '{"y":2}\n' > "$TMPDIR_TEST/source.json"
  _path_clean=$(_make_shim_path)
  capture env -i PATH="$_path_clean" CSTK_LIB="$CSTK_LIB" sh -c '
    . "$CSTK_LIB/hooks.sh"
    merge_settings "$1" "$2"
  ' merge_test "$TMPDIR_TEST/target.json" "$TMPDIR_TEST/source.json"
  if [ "$_CAPTURED_EXIT" != 1 ]; then
    _fail "sem jq exit" "esperado 1, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"
    return 1
  fi
  assert_stderr_contains "exige jq" || return 1
  # Target intacto
  if ! grep -q '"x":1' "$TMPDIR_TEST/target.json"; then
    _fail "target alterado sem jq" ""
    return 1
  fi
}

# ==== print_paste_block: imprime sem escrever ====

scenario_print_paste_block_emite_e_nao_escreve() {
  printf '{"hooks":{"x":1}}\n' > "$TMPDIR_TEST/source.json"
  printf '{"untouched":true}\n' > "$TMPDIR_TEST/target.json"
  _target_sha_before=$(shasum -a 256 "$TMPDIR_TEST/target.json" 2>/dev/null \
    || sha256sum "$TMPDIR_TEST/target.json")

  capture sh -c ". $CSTK_LIB/hooks.sh && print_paste_block $TMPDIR_TEST/target.json $TMPDIR_TEST/source.json"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "paste-block exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "Hooks to merge manually" || return 1
  assert_stderr_contains "BEGIN PAYLOAD" || return 1
  assert_stderr_contains '"hooks":{"x":1}' || return 1
  # Target intacto
  _target_sha_after=$(shasum -a 256 "$TMPDIR_TEST/target.json" 2>/dev/null \
    || sha256sum "$TMPDIR_TEST/target.json")
  if [ "$_target_sha_before" != "$_target_sha_after" ]; then
    _fail "paste-block alterou target (FR-009d violado)" ""
    return 1
  fi
}

# ==== Args invalidos ====

scenario_merge_args_invalidos() {
  capture sh -c ". $CSTK_LIB/hooks.sh && merge_settings only-one"
  if [ "$_CAPTURED_EXIT" != 2 ]; then
    _fail "merge 1 arg exit" "esperado 2, obtido $_CAPTURED_EXIT"
    return 1
  fi
}

scenario_paste_args_invalidos() {
  capture sh -c ". $CSTK_LIB/hooks.sh && print_paste_block"
  if [ "$_CAPTURED_EXIT" != 2 ]; then
    _fail "paste 0 args exit" "esperado 2, obtido $_CAPTURED_EXIT"
    return 1
  fi
}

# ==== Source ausente ====

scenario_merge_source_ausente() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  capture sh -c ". $CSTK_LIB/hooks.sh && merge_settings $TMPDIR_TEST/t.json $TMPDIR_TEST/nao-existe.json"
  if [ "$_CAPTURED_EXIT" != 1 ]; then
    _fail "source ausente exit" "esperado 1, obtido $_CAPTURED_EXIT"
    return 1
  fi
  assert_stderr_contains "nao encontrado" || return 1
}

# ==== apply_guard_hooks (enforced-guards US1, task 2.4.4) ====

# _guard_src_fixture: monta um src_dir minimo com pretooluse-bash-guard.sh +
# posttooluse-tool-call-tick.sh (conteudo trivial, so precisa existir p/ cp)
# + settings.snippet.json (PreToolUse + PostToolUse, como o catalogo real —
# o hook aposentado posttooluse-agent-usage.sh nao faz mais parte dele).
_guard_src_fixture() {
  _gsf_dir="$TMPDIR_TEST/guard-src"
  mkdir -p "$_gsf_dir"
  printf '#!/bin/sh\nexit 0\n' > "$_gsf_dir/pretooluse-bash-guard.sh"
  chmod +x "$_gsf_dir/pretooluse-bash-guard.sh"
  printf '#!/bin/sh\nexit 0\n' > "$_gsf_dir/posttooluse-tool-call-tick.sh"
  chmod +x "$_gsf_dir/posttooluse-tool-call-tick.sh"
  printf '{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"x","timeout":5}]}],"PostToolUse":[{"matcher":"*","hooks":[{"type":"command","command":"y","timeout":5}]}]}}\n' \
    > "$_gsf_dir/settings.snippet.json"
  printf '%s' "$_gsf_dir"
}

# _guard_src_fixture_with_loose: mesma fixture base + posttooluse-loose-usage.sh
# + settings.loose-usage.snippet.json (feature loose-usage-capture task 3.3.4).
_guard_src_fixture_with_loose() {
  _gsfl_dir=$(_guard_src_fixture)
  printf '#!/bin/sh\nexit 0\n' > "$_gsfl_dir/posttooluse-loose-usage.sh"
  chmod +x "$_gsfl_dir/posttooluse-loose-usage.sh"
  printf '{"hooks":{"PostToolUse":[{"matcher":"*","hooks":[{"type":"command","command":"loose-usage-cmd","timeout":5}]}]}}\n' \
    > "$_gsfl_dir/settings.loose-usage.snippet.json"
  printf '%s' "$_gsfl_dir"
}

# ==== --with-loose-usage (loose-usage-capture task 3.3) ====

# Sem a flag (default 0): zero regressao — hook opt-in NAO copiado, comando
# opt-in NAO aparece em settings.json, mesmo quando o catalogo o traz.
scenario_apply_guard_hooks_sem_flag_nao_provisiona_loose_usage() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _src=$(_guard_src_fixture_with_loose)
  _dest="$TMPDIR_TEST/claude-root"
  capture sh -c ". $CSTK_LIB/hooks.sh && apply_guard_hooks '$_src' '$_dest' 0"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "apply exit" "$_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "merged" || return 1
  [ -f "$_dest/hooks/posttooluse-loose-usage.sh" ] \
    && { _fail "hook opt-in provisionado sem a flag" "regressao FR-006/3.3.3"; return 1; }
  jq -e '[.hooks.PostToolUse[] | select(.matcher=="*") | .hooks[] | select(.command=="loose-usage-cmd")] | length == 0' \
    "$_dest/settings.json" >/dev/null \
    || { _fail "settings.json registrou o comando opt-in sem a flag" "$(cat "$_dest/settings.json")"; return 1; }
  return 0
}

# Com a flag: hook copiado + comando ANEXADO ao array PostToolUse[matcher="*"]
# SEM perder o comando do tick (regressao do bug jq '*' que descarta arrays).
scenario_apply_guard_hooks_com_flag_provisiona_e_appenda() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _src=$(_guard_src_fixture_with_loose)
  _dest="$TMPDIR_TEST/claude-root"
  capture sh -c ". $CSTK_LIB/hooks.sh && apply_guard_hooks '$_src' '$_dest' 0 1"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "apply exit" "$_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "merged" || return 1
  [ -x "$_dest/hooks/posttooluse-loose-usage.sh" ] \
    || { _fail "hook opt-in nao copiado/executavel" ""; return 1; }
  jq -e '[.hooks.PostToolUse[] | select(.matcher=="*") | .hooks[] | select(.command=="loose-usage-cmd")] | length == 1' \
    "$_dest/settings.json" >/dev/null \
    || { _fail "comando opt-in nao registrado" "$(cat "$_dest/settings.json")"; return 1; }
  # Regressao critica: o comando do tick (base snippet, mesmo matcher "*")
  # tem de SOBREVIVER ao append do hook opt-in.
  jq -e '[.hooks.PostToolUse[] | select(.matcher=="*") | .hooks[] | select(.command=="y")] | length == 1' \
    "$_dest/settings.json" >/dev/null \
    || { _fail "comando do tick (base) foi perdido pelo append do opt-in" "$(cat "$_dest/settings.json")"; return 1; }
}

# Idempotencia: reinstalar com a flag nao duplica o comando no array.
scenario_apply_guard_hooks_com_flag_idempotente() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _src=$(_guard_src_fixture_with_loose)
  _dest="$TMPDIR_TEST/claude-root"
  capture sh -c ". $CSTK_LIB/hooks.sh && apply_guard_hooks '$_src' '$_dest' 0 1"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "1a chamada exit" "$_CAPTURED_EXIT"; return 1; }
  capture sh -c ". $CSTK_LIB/hooks.sh && apply_guard_hooks '$_src' '$_dest' 0 1"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "2a chamada exit" "$_CAPTURED_EXIT"; return 1; }
  jq -e '[.hooks.PostToolUse[] | select(.matcher=="*") | .hooks[] | select(.command=="loose-usage-cmd")] | length == 1' \
    "$_dest/settings.json" >/dev/null \
    || { _fail "comando opt-in duplicado apos reinstalar" "$(cat "$_dest/settings.json")"; return 1; }
}

# Catalogo SEM o hook opt-in mas flag passada: best-effort, nao quebra o
# provisionamento dos hooks obrigatorios.
scenario_apply_guard_hooks_flag_sem_catalogo_best_effort() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _src=$(_guard_src_fixture)
  _dest="$TMPDIR_TEST/claude-root"
  capture sh -c ". $CSTK_LIB/hooks.sh && apply_guard_hooks '$_src' '$_dest' 0 1"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "apply exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "merged" || return 1
  [ -x "$_dest/hooks/pretooluse-bash-guard.sh" ] || { _fail "guard obrigatorio nao provisionado" ""; return 1; }
}

scenario_apply_guard_hooks_merged_com_jq() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _src=$(_guard_src_fixture)
  _dest="$TMPDIR_TEST/claude-root"
  capture sh -c ". $CSTK_LIB/hooks.sh && apply_guard_hooks '$_src' '$_dest' 0"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "apply exit" "$_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "merged" || return 1
  [ -x "$_dest/hooks/pretooluse-bash-guard.sh" ] || { _fail "hook nao copiado/executavel" ""; return 1; }
  jq -e '.hooks.PreToolUse[0].matcher == "Bash"' "$_dest/settings.json" >/dev/null \
    || { _fail "settings.json nao mesclado" "$(cat "$_dest/settings.json" 2>/dev/null)"; return 1; }
}

scenario_apply_guard_hooks_sem_jq_paste_instructed() {
  _src=$(_guard_src_fixture)
  _dest="$TMPDIR_TEST/claude-root"
  _path_clean=$(_make_shim_path)
  capture env -i PATH="$_path_clean" CSTK_LIB="$CSTK_LIB" sh -c '
    . "$CSTK_LIB/hooks.sh"
    apply_guard_hooks "$1" "$2" 0
  ' guard_test "$_src" "$_dest"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "apply exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "paste-instructed" || return 1
  assert_stderr_contains "BEGIN PAYLOAD" || return 1
  [ -x "$_dest/hooks/pretooluse-bash-guard.sh" ] || { _fail "hook nao copiado sem jq" ""; return 1; }
  [ -f "$_dest/settings.json" ] && { _fail "settings.json nao deveria existir sem jq" ""; return 1; }
  return 0
}

scenario_apply_guard_hooks_dry_run_nao_escreve() {
  _src=$(_guard_src_fixture)
  _dest="$TMPDIR_TEST/claude-root"
  capture sh -c ". $CSTK_LIB/hooks.sh && apply_guard_hooks '$_src' '$_dest' 1"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "apply exit" "$_CAPTURED_EXIT"; return 1; }
  [ -e "$_dest" ] && { _fail "dry-run escreveu em disco" "$(find "$_dest" 2>/dev/null)"; return 1; }
  return 0
}

scenario_apply_guard_hooks_src_ausente_not_applicable() {
  capture sh -c ". $CSTK_LIB/hooks.sh && apply_guard_hooks '$TMPDIR_TEST/nao-existe' '$TMPDIR_TEST/dest' 0"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "apply exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "not-applicable" || return 1
}

scenario_apply_guard_hooks_script_ausente_not_applicable() {
  _src="$TMPDIR_TEST/guard-src-empty"
  mkdir -p "$_src"
  capture sh -c ". $CSTK_LIB/hooks.sh && apply_guard_hooks '$_src' '$TMPDIR_TEST/dest' 0"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "apply exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "not-applicable" || return 1
}

scenario_apply_guard_hooks_sem_snippet_hooks_only() {
  _src="$TMPDIR_TEST/guard-src-nosnippet"
  mkdir -p "$_src"
  printf '#!/bin/sh\nexit 0\n' > "$_src/pretooluse-bash-guard.sh"
  chmod +x "$_src/pretooluse-bash-guard.sh"
  _dest="$TMPDIR_TEST/claude-root"
  capture sh -c ". $CSTK_LIB/hooks.sh && apply_guard_hooks '$_src' '$_dest' 0"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "apply exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "hooks-only" || return 1
  [ -x "$_dest/hooks/pretooluse-bash-guard.sh" ] || { _fail "hook nao copiado" ""; return 1; }
}

scenario_apply_guard_hooks_idempotente() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _src=$(_guard_src_fixture)
  _dest="$TMPDIR_TEST/claude-root"
  capture sh -c ". $CSTK_LIB/hooks.sh && apply_guard_hooks '$_src' '$_dest' 0"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "1a chamada exit" "$_CAPTURED_EXIT"; return 1; }
  capture sh -c ". $CSTK_LIB/hooks.sh && apply_guard_hooks '$_src' '$_dest' 0"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "2a chamada (resume) exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "merged" || return 1
  jq -e '.hooks.PreToolUse[0].matcher == "Bash"' "$_dest/settings.json" >/dev/null \
    || { _fail "settings.json corrompido apos 2a chamada" "$(cat "$_dest/settings.json")"; return 1; }
}

scenario_apply_guard_hooks_args_invalidos() {
  capture sh -c ". $CSTK_LIB/hooks.sh && apply_guard_hooks only-one-arg"
  if [ "$_CAPTURED_EXIT" != 2 ]; then
    _fail "args invalidos exit" "esperado 2, obtido $_CAPTURED_EXIT"
    return 1
  fi
  assert_stdout_contains "error" || return 1
}

scenario_apply_guard_hooks_copia_posttooluse_tick() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _src=$(_guard_src_fixture)
  _dest="$TMPDIR_TEST/claude-root"
  capture sh -c ". $CSTK_LIB/hooks.sh && apply_guard_hooks '$_src' '$_dest' 0"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "apply exit" "$_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "merged" || return 1
  [ -x "$_dest/hooks/posttooluse-tool-call-tick.sh" ] \
    || { _fail "tick hook nao copiado/executavel" ""; return 1; }
  jq -e '.hooks.PostToolUse[0].matcher == "*"' "$_dest/settings.json" >/dev/null \
    || { _fail "settings.json sem bloco PostToolUse" "$(cat "$_dest/settings.json" 2>/dev/null)"; return 1; }
}

# ==== Aposentadoria do hook posttooluse-agent-usage.sh ====
#
# O hook (PostToolUse/Agent) foi APOSENTADO: com spawn em background o
# tool_response nao traz uso e toda linha do sidecar saia `indisponivel`.
# apply_guard_hooks nao o copia mais e, via _retire_agent_usage_hook, limpa
# o que provisionamentos ANTERIORES deixaram no projeto (registro em
# settings.json/settings.local.json + copia do script) — sem tocar hooks de
# terceiros nem os 2 hooks obrigatorios.

# _legacy_agent_usage_settings FILE -> settings no formato de um projeto
# provisionado ANTES da aposentadoria: guard + tick + agent-usage (matcher
# Agent, em dois grupos: um com hook de TERCEIRO junto, outro so com o
# aposentado) + um hook de terceiro num grupo proprio.
_legacy_agent_usage_settings() {
  mkdir -p "$(dirname "$1")"
  cat > "$1" <<'JSON'
{
  "permissions": {"allow": ["Bash(ls:*)"]},
  "hooks": {
    "PreToolUse": [
      {"matcher": "Bash", "hooks": [{"type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/pretooluse-bash-guard.sh", "timeout": 5}]}
    ],
    "PostToolUse": [
      {"matcher": "*", "hooks": [{"type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/posttooluse-tool-call-tick.sh", "timeout": 5}]},
      {"matcher": "Agent", "hooks": [
        {"type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/posttooluse-agent-usage.sh", "timeout": 5},
        {"type": "command", "command": "/opt/terceiro/agent-audit.sh"}
      ]},
      {"matcher": "Agent", "hooks": [{"type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/posttooluse-agent-usage.sh"}]},
      {"matcher": "Write", "hooks": [{"type": "command", "command": "/usr/local/bin/lint-terceiro.sh"}]}
    ]
  }
}
JSON
}

# _legacy_agent_usage_script ROOT -> copia antiga do script em ROOT/hooks/.
_legacy_agent_usage_script() {
  mkdir -p "$1/hooks"
  printf '#!/bin/sh\n# copia antiga do hook aposentado\nexit 0\n' > "$1/hooks/posttooluse-agent-usage.sh"
  chmod +x "$1/hooks/posttooluse-agent-usage.sh"
}

# _assert_retired_in FILE -> registro do aposentado sumiu; guard + tick e os
# hooks de terceiros seguem; grupos vazios foram podados.
_assert_retired_in() {
  _ari_f=$1
  grep -q 'posttooluse-agent-usage' "$_ari_f" \
    && { _fail "registro aposentado" "posttooluse-agent-usage.sh ainda registrado em $_ari_f: $(cat "$_ari_f")"; return 1; }
  jq -e '[.hooks.PreToolUse[].hooks[].command | select(endswith("/.claude/hooks/pretooluse-bash-guard.sh"))] | length == 1' \
    "$_ari_f" >/dev/null \
    || { _fail "guard perdido" "$(cat "$_ari_f")"; return 1; }
  jq -e '[.hooks.PostToolUse[].hooks[].command | select(endswith("/.claude/hooks/posttooluse-tool-call-tick.sh"))] | length == 1' \
    "$_ari_f" >/dev/null \
    || { _fail "tick perdido" "$(cat "$_ari_f")"; return 1; }
  jq -e '([.hooks.PostToolUse[].hooks[].command] | index("/opt/terceiro/agent-audit.sh") != null)
         and ([.hooks.PostToolUse[].hooks[].command] | index("/usr/local/bin/lint-terceiro.sh") != null)
         and (.permissions.allow[0] == "Bash(ls:*)")' "$_ari_f" >/dev/null \
    || { _fail "terceiros/chaves perdidos" "$(cat "$_ari_f")"; return 1; }
  # O grupo Agent com terceiro fica (so com o terceiro); o grupo Agent que
  # tinha APENAS o aposentado e podado.
  jq -e '([.hooks.PostToolUse[] | select(.matcher=="Agent")] | length == 1)
         and ([.hooks.PostToolUse[] | .hooks | length] | all(. > 0))' "$_ari_f" >/dev/null \
    || { _fail "poda de grupo vazio" "$(cat "$_ari_f")"; return 1; }
  return 0
}

_REAL_HOOKS_SRC="$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/hooks"

# ==== Migracao do matcher do guard (issues #228 e #287) ====
#
# merge_settings e "target vence": sem a migracao, um projeto provisionado
# com matcher "Bash" ou "Bash|PowerShell" seguiria assim e as chamadas
# PowerShell, Read, Glob e Grep nao passariam pela guarda.
GUARD_MATCHER='Bash|PowerShell|Read|Glob|Grep'


# _legacy_bash_matcher_settings FILE -> guard sozinho num grupo "Bash" +
# grupo "Bash" com o guard E um hook de terceiro.
_legacy_bash_matcher_settings() {
  mkdir -p "$(dirname "$1")"
  cat > "$1" <<'JSON'
{
  "hooks": {
    "PreToolUse": [
      {"matcher": "Bash", "hooks": [{"type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/pretooluse-bash-guard.sh", "timeout": 7}]},
      {"matcher": "Bash", "hooks": [{"type": "command", "command": "/opt/terceiro/bash-audit.sh"}]}
    ]
  }
}
JSON
}

_assert_guard_matcher_widened() {
  _agw_f=$1
  jq -e '[.hooks.PreToolUse[] | select(any(.hooks[]; .command | endswith("/.claude/hooks/pretooluse-bash-guard.sh")))]
         | (length == 1) and (.[0].matcher == $m) and (.[0].hooks[0].timeout == 7)' --arg m "$GUARD_MATCHER" "$_agw_f" >/dev/null \
    || { _fail "matcher do guard" "$(cat "$_agw_f")"; return 1; }
  jq -e '[.hooks.PreToolUse[] | select(.matcher == "Bash") | .hooks[].command] == ["/opt/terceiro/bash-audit.sh"]' "$_agw_f" >/dev/null \
    || { _fail "hook de terceiro" "$(cat "$_agw_f")"; return 1; }
  return 0
}

scenario_apply_guard_hooks_migra_matcher_bash_para_powershell() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _dest="$TMPDIR_TEST/claude-root-matcher"
  _legacy_bash_matcher_settings "$_dest/settings.json"
  capture sh -c '. "$CSTK_LIB/hooks.sh" && apply_guard_hooks "$1" "$2" 0' _ "$_REAL_HOOKS_SRC" "$_dest"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "apply exit" "$_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "merged" || return 1
  _assert_guard_matcher_widened "$_dest/settings.json" || return 1
  assert_stderr_contains "$GUARD_MATCHER" || return 1
  # Idempotente: 2a rodada nao duplica nem altera.
  cp "$_dest/settings.json" "$TMPDIR_TEST/matcher-1.json"
  capture sh -c '. "$CSTK_LIB/hooks.sh" && apply_guard_hooks "$1" "$2" 0' _ "$_REAL_HOOKS_SRC" "$_dest"
  _assert_guard_matcher_widened "$_dest/settings.json" || return 1
  cmp -s "$TMPDIR_TEST/matcher-1.json" "$_dest/settings.json" \
    || { _fail "idempotencia" "$(cat "$_dest/settings.json")"; return 1; }
}

# Registro da linha #228 ("Bash|PowerShell") com um hook de terceiro no mesmo
# grupo: o guard vai para o matcher atual (issue #287), o terceiro fica.
scenario_apply_guard_hooks_migra_matcher_powershell_para_read_glob_grep() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _dest="$TMPDIR_TEST/claude-root-matcher-287"
  mkdir -p "$_dest"
  cat > "$_dest/settings.json" <<'JSON'
{
  "hooks": {
    "PreToolUse": [
      {"matcher": "Bash|PowerShell", "hooks": [
        {"type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/pretooluse-bash-guard.sh", "timeout": 7},
        {"type": "command", "command": "/opt/terceiro/ps-audit.sh"}
      ]}
    ]
  }
}
JSON
  capture sh -c '. "$CSTK_LIB/hooks.sh" && apply_guard_hooks "$1" "$2" 0' _ "$_REAL_HOOKS_SRC" "$_dest"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "apply exit" "$_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  jq -e --arg m "$GUARD_MATCHER" '[.hooks.PreToolUse[] | select(any(.hooks[]; .command | endswith("/.claude/hooks/pretooluse-bash-guard.sh")))]
         | (length == 1) and (.[0].matcher == $m) and (.[0].hooks[0].timeout == 7)' "$_dest/settings.json" >/dev/null \
    || { _fail "matcher do guard" "$(cat "$_dest/settings.json")"; return 1; }
  jq -e '[.hooks.PreToolUse[] | select(.matcher == "Bash|PowerShell") | .hooks[].command] == ["/opt/terceiro/ps-audit.sh"]' "$_dest/settings.json" >/dev/null \
    || { _fail "hook de terceiro" "$(cat "$_dest/settings.json")"; return 1; }
}

scenario_apply_guard_hooks_migra_matcher_local_sem_tocar_settings_json() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _dest="$TMPDIR_TEST/claude-root-matcher-local"
  _legacy_bash_matcher_settings "$_dest/settings.local.json"
  _legacy_bash_matcher_settings "$_dest/settings.json"
  cp "$_dest/settings.json" "$TMPDIR_TEST/team-settings.json"
  capture sh -c '. "$CSTK_LIB/hooks.sh" && apply_guard_hooks "$1" "$2" 0 0 settings.local.json' _ "$_REAL_HOOKS_SRC" "$_dest"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "apply exit" "$_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  _assert_guard_matcher_widened "$_dest/settings.local.json" || return 1
  cmp -s "$TMPDIR_TEST/team-settings.json" "$_dest/settings.json" \
    || { _fail "settings.json do time tocado" "$(cat "$_dest/settings.json")"; return 1; }
}

# (a) Projeto legado com o registro em settings.json + copia do script.
scenario_apply_guard_hooks_aposenta_agent_usage_em_settings_json() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _dest="$TMPDIR_TEST/claude-root-legacy"
  _legacy_agent_usage_settings "$_dest/settings.json"
  _legacy_agent_usage_script "$_dest"
  capture sh -c '. "$CSTK_LIB/hooks.sh" && apply_guard_hooks "$1" "$2" 0' _ "$_REAL_HOOKS_SRC" "$_dest"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "apply exit" "$_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "merged" || return 1
  _assert_retired_in "$_dest/settings.json" || return 1
  [ -e "$_dest/hooks/posttooluse-agent-usage.sh" ] \
    && { _fail "script aposentado" "copia de posttooluse-agent-usage.sh nao foi removida"; return 1; }
  [ -x "$_dest/hooks/pretooluse-bash-guard.sh" ] || { _fail "guard nao provisionado" ""; return 1; }
  [ -x "$_dest/hooks/posttooluse-tool-call-tick.sh" ] || { _fail "tick nao provisionado" ""; return 1; }
  assert_stderr_contains "posttooluse-agent-usage.sh removido de" || return 1
  [ -f "$_dest/settings.json.bak" ] || { _fail "backup" "settings.json.bak nao gravado"; return 1; }
  # Idempotente: 2a chamada nao tem mais o que aposentar.
  capture sh -c '. "$CSTK_LIB/hooks.sh" && apply_guard_hooks "$1" "$2" 0' _ "$_REAL_HOOKS_SRC" "$_dest"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "2a chamada exit" "$_CAPTURED_EXIT"; return 1; }
  case "$_CAPTURED_STDERR" in
    *"hook aposentado"*) _fail "idempotencia" "2a chamada ainda reportou aposentadoria: $_CAPTURED_STDERR"; return 1 ;;
  esac
  _assert_retired_in "$_dest/settings.json" || return 1
  return 0
}

# (b) Mesmo cenario com o registro legado em settings.local.json (issue
# #135, --local). settings.json do time, sem o aposentado, fica intacto.
scenario_apply_guard_hooks_aposenta_agent_usage_em_settings_local_json() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _dest="$TMPDIR_TEST/claude-root-legacy-local"
  _legacy_agent_usage_settings "$_dest/settings.local.json"
  _legacy_agent_usage_script "$_dest"
  printf '{\n  "permissions": {"allow": ["Bash(git:*)"]}\n}\n' > "$_dest/settings.json"
  cp "$_dest/settings.json" "$TMPDIR_TEST/settings.json.team-orig"
  capture sh -c '. "$CSTK_LIB/hooks.sh" && apply_guard_hooks "$1" "$2" 0 0 settings.local.json' _ "$_REAL_HOOKS_SRC" "$_dest"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "apply exit" "$_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  _assert_retired_in "$_dest/settings.local.json" || return 1
  [ -e "$_dest/hooks/posttooluse-agent-usage.sh" ] \
    && { _fail "script aposentado" "copia de posttooluse-agent-usage.sh nao foi removida"; return 1; }
  cmp -s "$_dest/settings.json" "$TMPDIR_TEST/settings.json.team-orig" \
    || { _fail "settings.json do time tocado" "$(cat "$_dest/settings.json")"; return 1; }
  [ -e "$_dest/settings.json.bak" ] \
    && { _fail "settings.json.bak" "nada a aposentar em settings.json: nao deveria gerar backup"; return 1; }
  assert_stderr_contains "settings.local.json (backup em" || return 1
  return 0
}

# (c) dry-run: anuncia a aposentadoria mas nao toca settings nem o script.
scenario_apply_guard_hooks_dry_run_nao_aposenta_agent_usage() {
  _dest="$TMPDIR_TEST/claude-root-legacy-dry"
  _legacy_agent_usage_settings "$_dest/settings.json"
  _legacy_agent_usage_settings "$_dest/settings.local.json"
  _legacy_agent_usage_script "$_dest"
  cp "$_dest/settings.json" "$TMPDIR_TEST/dry-settings.orig"
  cp "$_dest/settings.local.json" "$TMPDIR_TEST/dry-settings-local.orig"
  capture sh -c '. "$CSTK_LIB/hooks.sh" && apply_guard_hooks "$1" "$2" 1' _ "$_REAL_HOOKS_SRC" "$_dest"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "apply exit" "$_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "removeria o hook aposentado" || return 1
  cmp -s "$_dest/settings.json" "$TMPDIR_TEST/dry-settings.orig" \
    || { _fail "dry-run alterou settings.json" "$(cat "$_dest/settings.json")"; return 1; }
  cmp -s "$_dest/settings.local.json" "$TMPDIR_TEST/dry-settings-local.orig" \
    || { _fail "dry-run alterou settings.local.json" "$(cat "$_dest/settings.local.json")"; return 1; }
  [ -x "$_dest/hooks/posttooluse-agent-usage.sh" ] \
    || { _fail "dry-run apagou o script" ""; return 1; }
  for _b in settings.json.bak settings.local.json.bak; do
    [ -e "$_dest/$_b" ] && { _fail "dry-run gerou backup" "$_b"; return 1; }
  done
  return 0
}

# Catalogo ANTIGO (skill sem o hook de metrica): provisionamento do guard
# segue integral — o tick e best-effort e sua ausencia nao e erro.
scenario_apply_guard_hooks_catalogo_antigo_sem_tick() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _src="$TMPDIR_TEST/guard-src-old"
  mkdir -p "$_src"
  printf '#!/bin/sh\nexit 0\n' > "$_src/pretooluse-bash-guard.sh"
  chmod +x "$_src/pretooluse-bash-guard.sh"
  printf '{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"x","timeout":5}]}]}}\n' \
    > "$_src/settings.snippet.json"
  _dest="$TMPDIR_TEST/claude-root-old"
  capture sh -c ". $CSTK_LIB/hooks.sh && apply_guard_hooks '$_src' '$_dest' 0"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "apply exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "merged" || return 1
  [ -x "$_dest/hooks/pretooluse-bash-guard.sh" ] || { _fail "guard nao copiado" ""; return 1; }
  [ -f "$_dest/hooks/posttooluse-tool-call-tick.sh" ] \
    && { _fail "tick fantasma" "catalogo antigo nao traz o tick; nada a copiar"; return 1; }
  [ -f "$_dest/hooks/posttooluse-agent-usage.sh" ] \
    && { _fail "agent-usage fantasma" "hook aposentado nunca e provisionado"; return 1; }
  return 0
}

# ==== hooks_main — comando `cstk hooks install` (5.27.0) ====
#
# Motivacao: ate 5.26.0 o unico caminho para provisionar os hooks 00c era
# `cstk install --scope project agente-00c-runtime`, que tambem copiava
# skill+6 commands+7 agents para dentro do repo-alvo. `cstk hooks install`
# faz SO os hooks — delegando integralmente a apply_guard_hooks(), sem
# regra nova.

# _hooks_catalog_fixture: catalogo minimo no layout que hooks_main espera
# (<catalog>/skills/agente-00c-runtime/hooks/), reusando _guard_src_fixture.
_hooks_catalog_fixture() {
  _hcf_cat="$TMPDIR_TEST/catalog"
  _hcf_hooks="$_hcf_cat/skills/agente-00c-runtime/hooks"
  mkdir -p "$_hcf_hooks"
  _hcf_src=$(_guard_src_fixture)
  cp "$_hcf_src"/* "$_hcf_hooks/" 2>/dev/null || :
  chmod +x "$_hcf_hooks"/*.sh 2>/dev/null || :
  printf '%s' "$_hcf_cat"
}

# Aspas SIMPLES no -c: o "$@" tem de ser expandido pelo sh INTERNO (a partir
# dos posicionais depois do `_`), nao interpolado aqui — interpolar quebra
# qualquer argumento com espaco e desbalanceia as aspas.
_hooks_main_run() {
  capture sh -c '. "$CSTK_LIB/hooks.sh" && hooks_main "$@"' _ "$@"
}

scenario_hooks_main_install_provisiona_so_hooks() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture)
  _proj="$TMPDIR_TEST/proj-hooks-main"
  mkdir -p "$_proj"
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  for _h in pretooluse-bash-guard.sh posttooluse-tool-call-tick.sh; do
    [ -x "$_proj/.claude/hooks/$_h" ] || { _fail "hook ausente" "$_h"; return 1; }
  done
  [ -e "$_proj/.claude/hooks/posttooluse-agent-usage.sh" ] \
    && { _fail "hook aposentado provisionado" "posttooluse-agent-usage.sh"; return 1; }
  jq -e '.hooks.PreToolUse[0].matcher == "Bash"' "$_proj/.claude/settings.json" >/dev/null \
    || { _fail "settings.json nao mesclado" ""; return 1; }
  # A diferenca para `cstk install --scope project`: NAO duplica catalogo.
  for _d in skills commands agents; do
    [ -d "$_proj/.claude/$_d" ] \
      && { _fail "duplicou catalogo" "$_d nao deveria existir — hooks install toca so hooks+settings"; return 1; }
  done
  return 0
}

# _hooks_catalog_fixture_with_loose: catalogo com o hook opt-in incluido.
_hooks_catalog_fixture_with_loose() {
  _hcfl_cat="$TMPDIR_TEST/catalog-loose"
  _hcfl_hooks="$_hcfl_cat/skills/agente-00c-runtime/hooks"
  mkdir -p "$_hcfl_hooks"
  _hcfl_src=$(_guard_src_fixture_with_loose)
  cp "$_hcfl_src"/* "$_hcfl_hooks/" 2>/dev/null || :
  chmod +x "$_hcfl_hooks"/*.sh 2>/dev/null || :
  printf '%s' "$_hcfl_cat"
}

# `cstk hooks install --with-loose-usage` end-to-end: hook opt-in provisionado
# e registrado; `cstk hooks install` (sem a flag) NAO o registra.
scenario_hooks_main_with_loose_usage_registra() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_with_loose)
  _proj="$TMPDIR_TEST/proj-hooks-loose"
  mkdir -p "$_proj"
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat" --with-loose-usage
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  [ -x "$_proj/.claude/hooks/posttooluse-loose-usage.sh" ] \
    || { _fail "hook opt-in ausente" ""; return 1; }
  jq -e '[.hooks.PostToolUse[] | select(.matcher=="*") | .hooks[] | select(.command=="loose-usage-cmd")] | length == 1' \
    "$_proj/.claude/settings.json" >/dev/null \
    || { _fail "comando opt-in nao registrado" "$(cat "$_proj/.claude/settings.json")"; return 1; }
}

scenario_hooks_main_sem_with_loose_usage_nao_registra() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_with_loose)
  _proj="$TMPDIR_TEST/proj-hooks-no-loose"
  mkdir -p "$_proj"
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  [ -f "$_proj/.claude/hooks/posttooluse-loose-usage.sh" ] \
    && { _fail "hook opt-in provisionado sem a flag" "regressao"; return 1; }
  jq -e '[.hooks.PostToolUse[] | select(.matcher=="*") | .hooks[] | select(.command=="loose-usage-cmd")] | length == 0' \
    "$_proj/.claude/settings.json" >/dev/null \
    || { _fail "comando opt-in registrado sem a flag" "$(cat "$_proj/.claude/settings.json")"; return 1; }
}

scenario_hooks_main_dry_run_nao_escreve() {
  _cat=$(_hooks_catalog_fixture)
  _proj="$TMPDIR_TEST/proj-hooks-dry"
  mkdir -p "$_proj"
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat" --dry-run
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  [ -e "$_proj/.claude" ] \
    && { _fail "dry-run escreveu" ".claude nao deveria existir"; return 1; }
  return 0
}

# Escopo de PROJETO por construcao (FR-009c): apontar para $HOME e recusado.
scenario_hooks_main_recusa_home() {
  _cat=$(_hooks_catalog_fixture)
  _hooks_main_run install --project-path "$HOME" --catalog "$_cat"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "escopo PROJETO" || return 1
  return 0
}

scenario_hooks_main_catalogo_sem_hooks_exit1() {
  _proj="$TMPDIR_TEST/proj-nocat"
  mkdir -p "$_proj" "$TMPDIR_TEST/catalog-vazio"
  _hooks_main_run install --project-path "$_proj" --catalog "$TMPDIR_TEST/catalog-vazio"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "catalogo sem hooks" || return 1
  return 0
}

scenario_hooks_main_project_path_inexistente_exit1() {
  _cat=$(_hooks_catalog_fixture)
  _hooks_main_run install --project-path "$TMPDIR_TEST/nao-existe" --catalog "$_cat"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
  return 0
}

scenario_hooks_main_sem_subcomando_exit2() {
  _hooks_main_run
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit" "esperado 2, obtido $_CAPTURED_EXIT"; return 1; }
  return 0
}

scenario_hooks_main_subcomando_invalido_exit2() {
  _hooks_main_run nao-existe
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit" "esperado 2, obtido $_CAPTURED_EXIT"; return 1; }
  return 0
}

scenario_hooks_main_flag_desconhecida_exit2() {
  _cat=$(_hooks_catalog_fixture)
  _proj="$TMPDIR_TEST/proj-flag"
  mkdir -p "$_proj"
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat" --nao-existe
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit" "esperado 2, obtido $_CAPTURED_EXIT"; return 1; }
  return 0
}

# Idempotencia: rodar 2x nao duplica entradas no settings.json.
scenario_hooks_main_idempotente() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture)
  _proj="$TMPDIR_TEST/proj-idem"
  mkdir -p "$_proj"
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat"
  _n1=$(jq '.hooks.PostToolUse | length' "$_proj/.claude/settings.json")
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "2a run exit" "$_CAPTURED_EXIT"; return 1; }
  _n2=$(jq '.hooks.PostToolUse | length' "$_proj/.claude/settings.json")
  [ "$_n1" = "$_n2" ] \
    || { _fail "idempotencia" "PostToolUse foi de $_n1 para $_n2 entradas"; return 1; }
  return 0
}

# ==== Dedup plugin-vence (FR-005, contracts/cli-plugin-awareness.md) ====
#
# `_hooks_main_run` (acima) NAO sobrescreve HOME — corre sob o HOME real do
# runner, o que ja cobre "sem plugin instalado" (SC-006, comportamento
# identico ao historico, exercido pelos scenarios acima). Os 3 cenarios
# abaixo controlam HOME explicitamente para simular os 3 ramos da regra.

# _hooks_main_run_home HOME_DIR ARGS...: variante de _hooks_main_run com
# HOME sob controle do teste (necessario p/ plugin_enabled/plugin_hooks_present
# lerem <HOME>/.claude/plugins/installed_plugins.json e <HOME>/.claude/settings.json).
_hooks_main_run_home() {
  _hmrh_home=$1
  shift
  capture env HOME="$_hmrh_home" CSTK_LIB="$CSTK_LIB" sh -c \
    '. "$CSTK_LIB/hooks.sh" && hooks_main "$@"' _ "$@"
}

# _plugin_home_fixture MODE -> stdout=HOME sandbox com registro nativo
# "cstk@cstk" no estado pedido:
#   enabled-with-hooks     instalado + habilitado + hooks/hooks.json presente
#   enabled-without-hooks  instalado + habilitado + SEM hooks/hooks.json (F4)
_plugin_home_fixture() {
  _phf_mode=$1
  _phf_home="$TMPDIR_TEST/plugin-home-$_phf_mode"
  _phf_ip="$_phf_home/plugins/cache/cstk/6.8.0"
  mkdir -p "$_phf_home/.claude/plugins" "$_phf_ip"
  cat > "$_phf_home/.claude/plugins/installed_plugins.json" <<EOF
{"version":2,"plugins":{"cstk@cstk":[{"scope":"user","installPath":"$_phf_ip","installedAt":"2026-08-01T00:00:00.000Z","lastUpdated":"2026-08-08T00:00:00.000Z"}]}}
EOF
  cat > "$_phf_home/.claude/settings.json" <<'EOF'
{"enabledPlugins": {"cstk@cstk": true}}
EOF
  if [ "$_phf_mode" = "enabled-with-hooks" ]; then
    mkdir -p "$_phf_ip/hooks"
    printf '{"hooks":{}}\n' > "$_phf_ip/hooks/hooks.json"
  fi
  printf '%s' "$_phf_home"
}

# Condicao 1: plugin instalado+habilitado+hooks.json presente -> skip do
# provisionamento classico, exit 0, settings.json do projeto NAO tocado.
scenario_hooks_main_dedup_skip_quando_plugin_cobre() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture)
  _home=$(_plugin_home_fixture enabled-with-hooks)
  _proj="$TMPDIR_TEST/proj-dedup-skip"
  mkdir -p "$_proj"
  _hooks_main_run_home "$_home" install --project-path "$_proj" --catalog "$_cat"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "dedup skip exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  [ -f "$_proj/.claude/settings.json" ] \
    && { _fail "dedup skip nao deveria escrever settings.json" ""; return 1; }
  [ -x "$_proj/.claude/hooks/pretooluse-bash-guard.sh" ] \
    && { _fail "dedup skip nao deveria copiar hooks classicos" ""; return 1; }
  case "$_CAPTURED_STDERR" in
    *"pulando provisionamento classico"*) ;;
    *) _fail "dedup skip aviso" "esperava aviso de skip em stderr: $_CAPTURED_STDERR"; return 1 ;;
  esac
  return 0
}

# Condicao 2 (achado F4/dec-027): plugin habilitado mas hooks.json NAO
# materializado -> provisiona classico normalmente + aviso de inconsistencia.
scenario_hooks_main_dedup_provisiona_quando_plugin_incompleto() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture)
  _home=$(_plugin_home_fixture enabled-without-hooks)
  _proj="$TMPDIR_TEST/proj-dedup-f4"
  mkdir -p "$_proj"
  _hooks_main_run_home "$_home" install --project-path "$_proj" --catalog "$_cat"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "F4 exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  [ -x "$_proj/.claude/hooks/pretooluse-bash-guard.sh" ] \
    || { _fail "F4 deveria provisionar classico" "hook ausente apesar da inconsistencia"; return 1; }
  jq -e '.hooks.PreToolUse[0].matcher == "Bash"' "$_proj/.claude/settings.json" >/dev/null \
    || { _fail "F4 settings.json nao mesclado" ""; return 1; }
  case "$_CAPTURED_STDERR" in
    *"instalacao do plugin parece incompleta"*) ;;
    *) _fail "F4 aviso de inconsistencia" "esperava aviso em stderr: $_CAPTURED_STDERR"; return 1 ;;
  esac
  return 0
}

# Nao-regressao explicita (SC-006): plugin NAO instalado (HOME sandboxado
# sem registros nativos) -> comportamento identico ao caminho classico ja
# coberto por scenario_hooks_main_install_provisiona_so_hooks.
scenario_hooks_main_dedup_sem_plugin_comportamento_identico() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture)
  _home="$TMPDIR_TEST/plugin-home-absent"
  mkdir -p "$_home/.claude"
  _proj="$TMPDIR_TEST/proj-dedup-absent"
  mkdir -p "$_proj"
  _hooks_main_run_home "$_home" install --project-path "$_proj" --catalog "$_cat"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "sem-plugin exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  [ -x "$_proj/.claude/hooks/pretooluse-bash-guard.sh" ] \
    || { _fail "sem-plugin deveria provisionar classico" ""; return 1; }
  return 0
}

# Quickstart Scenario 7 (registros nativos ilegiveis): installed_plugins.json
# corrompido -> plugin_enabled degrada para exit 2 (indeterminado), tratado
# por hooks_main como "nao habilitado" (fail-closed do lado da guarda
# classica) -> hooks install PROVISIONA o caminho classico normalmente,
# exit 0, sem stack/erro fatal.
scenario_hooks_main_dedup_registro_nativo_corrompido_provisiona_classico() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture)
  _home="$TMPDIR_TEST/plugin-home-corrupted"
  mkdir -p "$_home/.claude/plugins"
  printf '{' > "$_home/.claude/plugins/installed_plugins.json"
  cat > "$_home/.claude/settings.json" <<'EOF'
{"enabledPlugins": {"cstk@cstk": true}}
EOF
  _proj="$TMPDIR_TEST/proj-dedup-corrupted"
  mkdir -p "$_proj"
  _hooks_main_run_home "$_home" install --project-path "$_proj" --catalog "$_cat" --dry-run
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "registro corrompido exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  case "$_CAPTURED_STDERR" in
    *"Traceback"*|*"parse error"*) _fail "registro corrompido nao deveria vazar erro de parser" "$_CAPTURED_STDERR"; return 1 ;;
  esac
  return 0
}

# ==== Dedup ATIVO: remocao do registro classico quando o plugin cobre ====
#
# Antes, o dedup era so passivo (pular + avisar) e o registro classico
# pre-existente ficava ativo junto com o do plugin — efeito duplo que o
# operador tinha de desfazer editando settings.json a mao.

# _settings_com_classico FILE -> settings.json com o bloco 00c classico E
# hooks de TERCEIROS no mesmo arquivo (o caso que a remocao pode estragar).
_settings_com_classico() {
  mkdir -p "$(dirname "$1")"
  cat > "$1" <<'EOF'
{
  "permissions": {"allow": ["Bash(ls:*)"]},
  "hooks": {
    "PreToolUse": [
      {"matcher": "Bash", "hooks": [{"type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/pretooluse-bash-guard.sh", "timeout": 5}]},
      {"matcher": "Bash", "hooks": [{"type": "command", "command": "/opt/hook-do-time.sh"}]}
    ],
    "PostToolUse": [
      {"matcher": "*", "hooks": [
        {"type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/posttooluse-tool-call-tick.sh"},
        {"type": "command", "command": "/usr/local/bin/telemetria.sh"}
      ]},
      {"matcher": "Agent", "hooks": [{"type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/posttooluse-agent-usage.sh"}]}
    ]
  }
}
EOF
}

# _n_hooks_cstk FILE -> quantas entradas 00c restam no settings.json.
_n_hooks_cstk() {
  jq '[ (.hooks // {}) | to_entries[] | .value[]? | .hooks[]?
        | select((.command // "") | test("/\\.claude/hooks/(pretooluse-bash-guard|posttooluse-tool-call-tick|posttooluse-agent-usage|posttooluse-loose-usage|sessionstart-wakeup-check)\\.sh$")) ] | length' "$1" 2>/dev/null
}

scenario_dedup_remove_classic_sem_prompt() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture)
  _home=$(_plugin_home_fixture enabled-with-hooks)
  _proj="$TMPDIR_TEST/proj-dedup-remove"
  _settings_com_classico "$_proj/.claude/settings.json"

  _hooks_main_run_home "$_home" install --project-path "$_proj" --catalog "$_cat" --remove-classic
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  [ "$(_n_hooks_cstk "$_proj/.claude/settings.json")" = "0" ] \
    || { _fail "remocao" "entradas 00c deveriam ter sumido, restaram $(_n_hooks_cstk "$_proj/.claude/settings.json")"; return 1; }
  [ -f "$_proj/.claude/settings.json.bak-pre-dedup" ] \
    || { _fail "backup" "backup nao foi gravado"; return 1; }
  return 0
}

# _settings_com_loose_usage FILE -> bloco classico com os 3 hooks 00c E o
# opt-in de captura de consumo avulso (posttooluse-loose-usage.sh), que o
# hooks.json do plugin nao registra.
_settings_com_loose_usage() {
  mkdir -p "$(dirname "$1")"
  cat > "$1" <<'EOF'
{
  "hooks": {
    "PreToolUse": [
      {"matcher": "Bash|PowerShell", "hooks": [{"type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/pretooluse-bash-guard.sh", "timeout": 5}]}
    ],
    "PostToolUse": [
      {"matcher": "*", "hooks": [
        {"type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/posttooluse-tool-call-tick.sh", "timeout": 5},
        {"type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/posttooluse-loose-usage.sh", "timeout": 5}
      ]}
    ],
    "SessionStart": [
      {"matcher": "startup", "hooks": [{"type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/sessionstart-wakeup-check.sh", "timeout": 5}]}
    ]
  }
}
EOF
}

# Caso real (2026-12-05): o dedup "plugin vence" removia tambem o opt-in de
# consumo avulso, que o plugin nao fornece, e a captura parava sem aviso.
scenario_dedup_plugin_mantem_loose_usage_que_o_plugin_nao_fornece() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture)
  _home=$(_plugin_home_fixture enabled-with-hooks)
  _proj="$TMPDIR_TEST/proj-dedup-loose"
  _settings_com_loose_usage "$_proj/.claude/settings.json"

  _hooks_main_run_home "$_home" install --project-path "$_proj" --catalog "$_cat" --remove-classic
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  _s="$_proj/.claude/settings.json"
  [ "$(_n_hooks_cstk "$_s")" = "1" ] \
    || { _fail "remocao" "esperado so o loose-usage restante, obtido $(_n_hooks_cstk "$_s"): $(cat "$_s")"; return 1; }
  jq -e '[.hooks.PostToolUse[].hooks[].command] == ["\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/posttooluse-loose-usage.sh"]' \
    "$_s" >/dev/null || { _fail "loose-usage" "registro do opt-in perdido: $(cat "$_s")"; return 1; }
  jq -e 'has("hooks") and (.hooks | has("PreToolUse") | not) and (.hooks | has("SessionStart") | not)' "$_s" >/dev/null \
    || { _fail "duplicados" "hooks fornecidos pelo plugin deveriam ter saido: $(cat "$_s")"; return 1; }
  assert_stderr_contains "registro classico removido" || return 1
  assert_stderr_contains "posttooluse-loose-usage.sh mantido" || return 1
  assert_stderr_contains "(3 entrada(s))" || return 1
  return 0
}

# So o loose-usage registrado: nada a deduplicar com o plugin, arquivo intacto.
scenario_dedup_plugin_so_loose_usage_e_noop() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture)
  _home=$(_plugin_home_fixture enabled-with-hooks)
  _proj="$TMPDIR_TEST/proj-dedup-so-loose"
  mkdir -p "$_proj/.claude"
  printf '%s\n' '{"hooks":{"PostToolUse":[{"matcher":"*","hooks":[{"type":"command","command":"\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/posttooluse-loose-usage.sh","timeout":5}]}]}}' \
    > "$_proj/.claude/settings.json"
  cp "$_proj/.claude/settings.json" "$TMPDIR_TEST/so-loose.orig"

  _hooks_main_run_home "$_home" install --project-path "$_proj" --catalog "$_cat" --remove-classic
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_EXIT"; return 1; }
  cmp -s "$_proj/.claude/settings.json" "$TMPDIR_TEST/so-loose.orig" \
    || { _fail "arquivo alterado" "$(cat "$_proj/.claude/settings.json")"; return 1; }
  [ -e "$_proj/.claude/settings.json.bak-pre-dedup" ] \
    && { _fail "backup" "noop nao deveria gravar backup"; return 1; }
  case "$_CAPTURED_STDERR" in *"duplicidade com o plugin"*) _fail "aviso falso de duplicidade" "$_CAPTURED_STDERR"; return 1 ;; esac
  return 0
}

# A lista de hooks que o dedup trata como "fornecidos pelo plugin" tem de
# bater com o hooks.json real do plugin.
scenario_dedup_lista_do_plugin_bate_com_hooks_json() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _real=$(jq -r '[.. | .command? // empty | capture("/hooks/(?<n>[a-z-]+)\\.sh").n] | unique | join(" ")' \
    "$REPO_ROOT/plugins/cstk/hooks/hooks.json")
  _decl=$(sed -n "s/^_HOOKS_PLUGIN_PROVIDED='\(.*\)'$/\1/p" "$REPO_ROOT/cli/lib/hooks.sh" | tr ' ' '\n' | sort | paste -sd ' ' -)
  [ -n "$_real" ] || { _fail "hooks.json" "nenhum hook lido de plugins/cstk/hooks/hooks.json"; return 1; }
  [ "$_real" = "$_decl" ] \
    || { _fail "paridade" "hooks.json do plugin='$_real' x _HOOKS_PLUGIN_PROVIDED='$_decl'"; return 1; }
  return 0
}

# O ponto mais perigoso da feature: settings.json e do operador.
scenario_dedup_preserva_hooks_de_terceiros_e_demais_chaves() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture)
  _home=$(_plugin_home_fixture enabled-with-hooks)
  _proj="$TMPDIR_TEST/proj-dedup-preserva"
  _settings_com_classico "$_proj/.claude/settings.json"

  _hooks_main_run_home "$_home" install --project-path "$_proj" --catalog "$_cat" --remove-classic
  _s="$_proj/.claude/settings.json"
  grep -q "hook-do-time.sh" "$_s" || { _fail "terceiros" "hook de terceiro foi removido junto"; return 1; }
  grep -q "telemetria.sh" "$_s" || { _fail "terceiros" "hook de telemetria foi removido junto"; return 1; }
  [ "$(jq -r '.permissions.allow[0]' "$_s" 2>/dev/null)" = "Bash(ls:*)" ] \
    || { _fail "chaves" "chave permissions foi perdida"; return 1; }
  # Grupo que ficou sem nenhum hook (matcher Agent) deve ser podado.
  [ "$(jq -r '[.hooks.PostToolUse[]? | select(.matcher=="Agent")] | length' "$_s" 2>/dev/null)" = "0" ] \
    || { _fail "poda" "grupo vazio deveria ter sido podado"; return 1; }
  return 0
}

scenario_dedup_prompt_negado_mantem_bloco() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture)
  _home=$(_plugin_home_fixture enabled-with-hooks)
  _proj="$TMPDIR_TEST/proj-dedup-nao"
  _settings_com_classico "$_proj/.claude/settings.json"

  capture env HOME="$_home" CSTK_LIB="$CSTK_LIB" CSTK_FORCE_INTERACTIVE=1 sh -c \
    'printf "n\n" | { . "$CSTK_LIB/hooks.sh" && hooks_main "$@"; }' _ \
    install --project-path "$_proj" --catalog "$_cat"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  [ "$(_n_hooks_cstk "$_proj/.claude/settings.json")" = "3" ] \
    || { _fail "recusa" "resposta 'n' NAO pode remover nada"; return 1; }
  [ -f "$_proj/.claude/settings.json.bak-pre-dedup" ] \
    && { _fail "backup" "recusa nao deveria gerar backup"; return 1; }
  return 0
}

scenario_dedup_prompt_aceito_remove() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture)
  _home=$(_plugin_home_fixture enabled-with-hooks)
  _proj="$TMPDIR_TEST/proj-dedup-sim"
  _settings_com_classico "$_proj/.claude/settings.json"

  capture env HOME="$_home" CSTK_LIB="$CSTK_LIB" CSTK_FORCE_INTERACTIVE=1 sh -c \
    'printf "y\n" | { . "$CSTK_LIB/hooks.sh" && hooks_main "$@"; }' _ \
    install --project-path "$_proj" --catalog "$_cat"
  [ "$(_n_hooks_cstk "$_proj/.claude/settings.json")" = "0" ] \
    || { _fail "aceite" "resposta 'y' deveria remover as entradas 00c"; return 1; }
  return 0
}

# Enter distraido NAO pode disparar acao destrutiva.
scenario_dedup_resposta_vazia_mantem_bloco() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture)
  _home=$(_plugin_home_fixture enabled-with-hooks)
  _proj="$TMPDIR_TEST/proj-dedup-vazio"
  _settings_com_classico "$_proj/.claude/settings.json"

  capture env HOME="$_home" CSTK_LIB="$CSTK_LIB" CSTK_FORCE_INTERACTIVE=1 sh -c \
    'printf "\n" | { . "$CSTK_LIB/hooks.sh" && hooks_main "$@"; }' _ \
    install --project-path "$_proj" --catalog "$_cat"
  [ "$(_n_hooks_cstk "$_proj/.claude/settings.json")" = "3" ] \
    || { _fail "default" "Enter vazio NAO pode remover"; return 1; }
  return 0
}

# Sem TTY e sem --remove-classic: mantem e ensina a flag (nunca muta
# settings.json de alguem sem confirmacao).
scenario_dedup_sem_tty_mantem_e_orienta() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture)
  _home=$(_plugin_home_fixture enabled-with-hooks)
  _proj="$TMPDIR_TEST/proj-dedup-sem-tty"
  _settings_com_classico "$_proj/.claude/settings.json"

  _hooks_main_run_home "$_home" install --project-path "$_proj" --catalog "$_cat"
  [ "$(_n_hooks_cstk "$_proj/.claude/settings.json")" = "3" ] \
    || { _fail "sem tty" "sem TTY nada pode ser removido"; return 1; }
  case "$_CAPTURED_STDERR" in
    *"--remove-classic"*) ;;
    *) _fail "orientacao" "stderr deveria citar --remove-classic: $_CAPTURED_STDERR"; return 1 ;;
  esac
  return 0
}

scenario_dedup_dry_run_nao_toca_arquivo() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture)
  _home=$(_plugin_home_fixture enabled-with-hooks)
  _proj="$TMPDIR_TEST/proj-dedup-dry"
  _settings_com_classico "$_proj/.claude/settings.json"
  _antes=$(cat "$_proj/.claude/settings.json")

  _hooks_main_run_home "$_home" install --project-path "$_proj" --catalog "$_cat" --dry-run --remove-classic
  [ "$(cat "$_proj/.claude/settings.json")" = "$_antes" ] \
    || { _fail "dry-run" "arquivo foi modificado em --dry-run"; return 1; }
  [ -f "$_proj/.claude/settings.json.bak-pre-dedup" ] \
    && { _fail "dry-run" "dry-run nao deveria gerar backup"; return 1; }
  return 0
}

# Projeto sem registro classico: nada a remover, nenhum ruido, nenhum backup.
scenario_dedup_sem_registro_classico_e_noop() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture)
  _home=$(_plugin_home_fixture enabled-with-hooks)
  _proj="$TMPDIR_TEST/proj-dedup-limpo"
  mkdir -p "$_proj/.claude"
  printf '{"permissions":{"allow":[]}}\n' > "$_proj/.claude/settings.json"

  _hooks_main_run_home "$_home" install --project-path "$_proj" --catalog "$_cat" --remove-classic
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  [ -f "$_proj/.claude/settings.json.bak-pre-dedup" ] \
    && { _fail "backup" "nao ha nada a remover: nao deveria gerar backup"; return 1; }
  case "$_CAPTURED_STDERR" in
    *"caminho classico"*) _fail "ruido" "nao deveria avisar duplicidade em projeto limpo"; return 1 ;;
  esac
  return 0
}

# Plugin incompleto (hooks.json ausente): o classico e provisionado de
# proposito (F4) — remover seria deixar o projeto SEM guarda nenhuma. O
# fixture e LEGADO (inclui o hook aposentado): o provisionamento aposenta so
# o agent-usage; guard + tick classicos ficam.
scenario_dedup_nao_remove_quando_plugin_incompleto() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture)
  _home=$(_plugin_home_fixture enabled-without-hooks)
  _proj="$TMPDIR_TEST/proj-dedup-incompleto"
  _settings_com_classico "$_proj/.claude/settings.json"

  _hooks_main_run_home "$_home" install --project-path "$_proj" --catalog "$_cat" --remove-classic
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  _n=$(_n_hooks_cstk "$_proj/.claude/settings.json")
  [ "$_n" -ge 2 ] \
    || { _fail "F4" "plugin incompleto NAO pode perder o registro classico (restaram $_n)"; return 1; }
  grep -q 'pretooluse-bash-guard.sh' "$_proj/.claude/settings.json" \
    || { _fail "F4" "registro classico da guarda perdido"; return 1; }
  grep -q 'posttooluse-agent-usage.sh' "$_proj/.claude/settings.json" \
    && { _fail "F4" "hook aposentado deveria ter saido do registro"; return 1; }
  return 0
}

# ==== `--local` + `hooks status` (issue #135) ====

# _hooks_catalog_fixture_real: catalogo com os hooks + snippets REAIS do repo
# (a fixture sintetica acima registra comandos "x"/"y"/"z", que nao casam o
# basename do hook — inutil para verificar EM QUAL arquivo o registro esta).
_hooks_catalog_fixture_real() {
  _hcfr_cat="$TMPDIR_TEST/catalog-real"
  _hcfr_hooks="$_hcfr_cat/skills/agente-00c-runtime/hooks"
  mkdir -p "$_hcfr_hooks"
  cp "$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/hooks"/*.sh "$_hcfr_hooks/" 2>/dev/null || :
  cp "$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/hooks"/settings*.json "$_hcfr_hooks/" 2>/dev/null || :
  chmod +x "$_hcfr_hooks"/*.sh 2>/dev/null || :
  printf '%s' "$_hcfr_cat"
}
#
# Repos de terceiros versionam .claude/settings.json de proposito; o registro
# dos hooks do cstk (ferramenta pessoal) nao pode pousar la. `--local` grava
# o registro em settings.local.json (hooks SOMAM entre escopos no Claude
# Code) e o settings.json do time fica byte-a-byte intacto. Os scripts
# continuam em .claude/hooks/.

scenario_local_registra_em_settings_local_e_preserva_settings_json() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_real)
  _proj="$TMPDIR_TEST/proj-local"
  mkdir -p "$_proj/.claude"
  printf '{\n  "permissions": {"allow": ["Bash(ls:*)"]}\n}\n' > "$_proj/.claude/settings.json"
  cp "$_proj/.claude/settings.json" "$TMPDIR_TEST/settings.json.team-orig"

  _hooks_main_run install --project-path "$_proj" --catalog "$_cat" --local --with-loose-usage
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  # settings.json do time: byte-a-byte intacto (o ponto inteiro da flag).
  cmp -s "$_proj/.claude/settings.json" "$TMPDIR_TEST/settings.json.team-orig" \
    || { _fail "settings.json do time foi tocado" "$(cat "$_proj/.claude/settings.json")"; return 1; }
  [ -f "$_proj/.claude/settings.json.bak" ] \
    && { _fail "settings.json.bak criado" "--local nao pode sujar o git status do cliente"; return 1; }
  # Registro (2 obrigatorios + aviso SessionStart + opt-in) no arquivo local.
  [ -f "$_proj/.claude/settings.local.json" ] || { _fail "settings.local.json ausente" ""; return 1; }
  [ "$(_n_hooks_cstk "$_proj/.claude/settings.local.json")" = "4" ] \
    || { _fail "registro local" "esperado 4 entradas 00c, obtido $(_n_hooks_cstk "$_proj/.claude/settings.local.json")"; return 1; }
  # Scripts continuam em .claude/hooks/ (o registro local aponta para la).
  for _h in pretooluse-bash-guard.sh posttooluse-tool-call-tick.sh posttooluse-loose-usage.sh; do
    [ -x "$_proj/.claude/hooks/$_h" ] || { _fail "hook ausente" "$_h"; return 1; }
  done
  # (path via pwd -P pode diferir de $_proj em symlinks de TMPDIR — casa so o sufixo)
  assert_stderr_contains "provisionados e registrados em " || return 1
  assert_stderr_contains "/.claude/settings.local.json" || return 1
  return 0
}

scenario_local_idempotente() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_real)
  _proj="$TMPDIR_TEST/proj-local-idem"
  mkdir -p "$_proj"
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat" --local
  _n1=$(_n_hooks_cstk "$_proj/.claude/settings.local.json")
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat" --local
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "2a run exit" "$_CAPTURED_EXIT"; return 1; }
  _n2=$(_n_hooks_cstk "$_proj/.claude/settings.local.json")
  [ "$_n1" = "3" ] && [ "$_n1" = "$_n2" ] \
    || { _fail "idempotencia" "entradas 00c: $_n1 -> $_n2 (esperado 2 -> 2)"; return 1; }
  [ -e "$_proj/.claude/settings.json" ] \
    && { _fail "settings.json criado" "--local nunca deve criar settings.json"; return 1; }
  return 0
}

scenario_local_dry_run_nao_escreve_e_cita_arquivo_local() {
  _cat=$(_hooks_catalog_fixture_real)
  _proj="$TMPDIR_TEST/proj-local-dry"
  mkdir -p "$_proj"
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat" --local --dry-run
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  [ -e "$_proj/.claude" ] && { _fail "dry-run escreveu" ".claude nao deveria existir"; return 1; }
  assert_stderr_contains "settings.local.json" || return 1
  return 0
}

# Registro nos DOIS arquivos = cada tool call contada em dobro. Sem TTY e
# sem --remove-classic o outro arquivo e MANTIDO com aviso (settings.json e
# do operador/time; nada e removido sem confirmacao explicita). Excecao
# deliberada: o registro do hook APOSENTADO (fixture legado) sai de ambos os
# arquivos — apontaria para um script que o provisionamento acabou de apagar.
scenario_local_dedup_sem_tty_avisa_e_mantem_settings_json() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_real)
  _proj="$TMPDIR_TEST/proj-local-dedup-keep"
  _settings_com_classico "$_proj/.claude/settings.json"
  _n_before=$(_n_hooks_cstk "$_proj/.claude/settings.json")

  _hooks_main_run install --project-path "$_proj" --catalog "$_cat" --local </dev/null
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "duplicidade com o registro em settings.local.json" || return 1
  assert_stderr_contains "MANTIDO" || return 1
  # --local NUNCA toca o settings.json versionado do time — nem para aposentar
  # o hook legado: o registro fica, a copia do script tambem (senao o registro
  # apontaria para arquivo inexistente) e o operador recebe um aviso.
  [ "$(_n_hooks_cstk "$_proj/.claude/settings.json")" = "$_n_before" ] \
    || { _fail "settings.json alterado sem confirmacao" "esperado $_n_before entradas intactas: $(cat "$_proj/.claude/settings.json")"; return 1; }
  assert_stderr_contains "ainda registra o hook aposentado" || return 1
  grep -q 'pretooluse-bash-guard.sh' "$_proj/.claude/settings.json" \
    || { _fail "settings.json alterado sem confirmacao" "bloco classico da guarda removido"; return 1; }
  [ "$(_n_hooks_cstk "$_proj/.claude/settings.local.json")" = "3" ] \
    || { _fail "registro local" "esperado 2, obtido $(_n_hooks_cstk "$_proj/.claude/settings.local.json")"; return 1; }
  return 0
}

scenario_local_dedup_remove_classic_limpa_settings_json_preservando_terceiros() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_real)
  _proj="$TMPDIR_TEST/proj-local-dedup-rm"
  _settings_com_classico "$_proj/.claude/settings.json"

  _hooks_main_run install --project-path "$_proj" --catalog "$_cat" --local --remove-classic
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  [ "$(_n_hooks_cstk "$_proj/.claude/settings.json")" = "0" ] \
    || { _fail "remocao" "entradas 00c deveriam ter sumido de settings.json"; return 1; }
  jq -e '.permissions.allow[0] == "Bash(ls:*)"
         and ([.hooks.PreToolUse[].hooks[].command] | index("/opt/hook-do-time.sh") != null)
         and ([.hooks.PostToolUse[].hooks[].command] | index("/usr/local/bin/telemetria.sh") != null)' \
    "$_proj/.claude/settings.json" >/dev/null \
    || { _fail "hooks de terceiros/chaves perdidos" "$(cat "$_proj/.claude/settings.json")"; return 1; }
  [ -f "$_proj/.claude/settings.json.bak-pre-dedup" ] || { _fail "backup" "backup nao gravado"; return 1; }
  [ "$(_n_hooks_cstk "$_proj/.claude/settings.local.json")" = "3" ] \
    || { _fail "registro local" "esperado 2"; return 1; }
  return 0
}

# --local sem --with-loose-usage nao registra o opt-in no arquivo local:
# o registro dele em settings.json nao e duplicata e tem de ficar. Com
# --with-loose-usage ele passa a existir nos dois e sai do settings.json.
scenario_local_dedup_so_remove_o_que_o_arquivo_local_registra() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_real)
  _proj="$TMPDIR_TEST/proj-local-dedup-loose"
  _settings_com_loose_usage "$_proj/.claude/settings.json"

  _hooks_main_run install --project-path "$_proj" --catalog "$_cat" --local --remove-classic
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  _s="$_proj/.claude/settings.json"
  jq -e '[.. | .command? // empty] == ["\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/posttooluse-loose-usage.sh"]' "$_s" >/dev/null \
    || { _fail "sem --with-loose-usage" "esperado so o loose-usage em settings.json: $(cat "$_s")"; return 1; }
  assert_stderr_contains "posttooluse-loose-usage.sh mantido" || return 1

  _proj2="$TMPDIR_TEST/proj-local-dedup-loose2"
  _settings_com_loose_usage "$_proj2/.claude/settings.json"
  _hooks_main_run install --project-path "$_proj2" --catalog "$_cat" --local --with-loose-usage --remove-classic
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit 2" "$_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  [ "$(_n_hooks_cstk "$_proj2/.claude/settings.json")" = "0" ] \
    || { _fail "com --with-loose-usage" "settings.json deveria ficar sem hooks 00c: $(cat "$_proj2/.claude/settings.json")"; return 1; }
  grep -q 'posttooluse-loose-usage.sh' "$_proj2/.claude/settings.local.json" \
    || { _fail "registro local" "loose-usage ausente do settings.local.json"; return 1; }
  return 0
}

# Direcao inversa: instalar CLASSICO num projeto que ja tem registro local
# tambem e duplicidade — mesmo aviso, mesma guarda.
scenario_classico_sobre_local_avisa_duplicidade() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_real)
  _proj="$TMPDIR_TEST/proj-classic-over-local"
  mkdir -p "$_proj"
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat" --local
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat" </dev/null
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "settings.local.json ainda registra 3 hook(s) 00c" || return 1
  assert_stderr_contains "duplicidade com o registro em settings.json" || return 1
  [ "$(_n_hooks_cstk "$_proj/.claude/settings.local.json")" = "3" ] \
    || { _fail "settings.local.json alterado sem confirmacao" ""; return 1; }
  return 0
}

# Sem --local o comportamento e byte-a-byte o historico: settings.json.
scenario_sem_local_comportamento_identico() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_real)
  _proj="$TMPDIR_TEST/proj-no-local"
  mkdir -p "$_proj"
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_EXIT"; return 1; }
  [ "$(_n_hooks_cstk "$_proj/.claude/settings.json")" = "3" ] || { _fail "settings.json" "esperado 3"; return 1; }
  [ -e "$_proj/.claude/settings.local.json" ] && { _fail "settings.local.json criado sem --local" ""; return 1; }
  return 0
}

scenario_apply_guard_hooks_settings_basename_invalido_exit2() {
  _src=$(_guard_src_fixture)
  capture sh -c '. "$CSTK_LIB/hooks.sh" && apply_guard_hooks "$1" "$2" 0 0 "settings.evil.json"' _ "$_src" "$TMPDIR_TEST/dest-evil"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit" "esperado 2, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "error" || return 1
  [ -e "$TMPDIR_TEST/dest-evil" ] && { _fail "escreveu" "basename invalido nao pode provisionar"; return 1; }
  return 0
}

# --- cstk hooks status ---

scenario_status_reporta_registro_local() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_real)
  _proj="$TMPDIR_TEST/proj-status-local"
  mkdir -p "$_proj"
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat" --local --with-loose-usage
  _hooks_main_run status --project-path "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  for _h in pretooluse-bash-guard.sh posttooluse-tool-call-tick.sh posttooluse-loose-usage.sh; do
    printf '%s\n' "$_CAPTURED_STDOUT" | grep -E "^  $_h +script=present +registro=settings.local.json" >/dev/null \
      || { _fail "linha de $_h" "$_CAPTURED_STDOUT"; return 1; }
  done
  case "$_CAPTURED_STDERR" in *"MAIS de um lugar"*|*"sem registro algum"*) _fail "aviso indevido" "$_CAPTURED_STDERR"; return 1 ;; esac
  return 0
}

scenario_status_reporta_both_e_avisa_dobro() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_real)
  _proj="$TMPDIR_TEST/proj-status-both"
  _settings_com_classico "$_proj/.claude/settings.json"
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat" --local </dev/null
  _hooks_main_run status --project-path "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0 (diagnostico), obtido $_CAPTURED_EXIT"; return 1; }
  printf '%s\n' "$_CAPTURED_STDOUT" | grep -E "^  pretooluse-bash-guard.sh +script=present +registro=both" >/dev/null \
    || { _fail "esperado registro=both" "$_CAPTURED_STDOUT"; return 1; }
  # Fixture legado: o aposentado sai de settings.json no install e nao e
  # mais listado pelo status — sobram guard + tick em dobro.
  assert_stderr_contains "2 hook(s) registrados em MAIS de um lugar" || return 1
  return 0
}

scenario_status_sem_nada_reporta_none_e_orienta() {
  _proj="$TMPDIR_TEST/proj-status-none"
  mkdir -p "$_proj"
  _hooks_main_run status --project-path "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  printf '%s\n' "$_CAPTURED_STDOUT" | grep -E "^  pretooluse-bash-guard.sh +script=missing +registro=none" >/dev/null \
    || { _fail "esperado script=missing registro=none" "$_CAPTURED_STDOUT"; return 1; }
  assert_stderr_contains "sem registro algum" || return 1
  [ -e "$_proj/.claude" ] && { _fail "status escreveu" ".claude nao deveria existir (read-only)"; return 1; }
  return 0
}

scenario_status_flag_desconhecida_exit2() {
  _hooks_main_run status --xyz
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit" "esperado 2, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "flag desconhecida" || return 1
}

# ==== SessionStart: aviso de onda agendada que nao disparou (issue #253) ====

scenario_install_registra_sessionstart_startup() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_real)
  _proj="$TMPDIR_TEST/proj-ss"
  mkdir -p "$_proj"
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_STDERR"; return 1; }
  [ -x "$_proj/.claude/hooks/sessionstart-wakeup-check.sh" ] || { _fail "script ausente" ""; return 1; }
  jq -e '[.hooks.SessionStart[] | select(.matcher == "startup") | .hooks[]
          | select(.command | endswith("/.claude/hooks/sessionstart-wakeup-check.sh"))] | length == 1' \
    "$_proj/.claude/settings.json" >/dev/null \
    || { _fail "SessionStart nao registrado" "$(cat "$_proj/.claude/settings.json")"; return 1; }
  # Sem o opt-in, o evento PreSkillShellCommand NAO aparece.
  jq -e 'has("hooks") and (.hooks | has("PreSkillShellCommand") | not)' "$_proj/.claude/settings.json" >/dev/null \
    || { _fail "PreSkillShellCommand registrado sem opt-in" ""; return 1; }
}

# O `*` do jq faria o array SessionStart do operador vencer e o nosso sumir
# calado: o append preserva os dois, sem duplicar em reinstalacao.
scenario_install_appenda_sessionstart_com_hook_proprio() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_real)
  _proj="$TMPDIR_TEST/proj-ss-own"
  mkdir -p "$_proj/.claude"
  printf '%s\n' '{"hooks":{"SessionStart":[{"matcher":"startup","hooks":[{"type":"command","command":"./time-hook.sh"}]}]}}' \
    > "$_proj/.claude/settings.json"
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat"
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_STDERR"; return 1; }
  jq -e '[.hooks.SessionStart[] | .hooks[] | .command] as $c
         | ($c | index("./time-hook.sh")) != null
           and ([$c[] | select(endswith("sessionstart-wakeup-check.sh"))] | length == 1)' \
    "$_proj/.claude/settings.json" >/dev/null \
    || { _fail "append SessionStart" "$(jq -c .hooks.SessionStart "$_proj/.claude/settings.json")"; return 1; }
}

# O merge base grava o original do operador em settings.json.bak; os appends
# que vem depois (SessionStart, opt-ins) nao podem sobrescrever esse backup
# com o estado intermediario.
scenario_install_bak_guarda_o_original_do_operador() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_real)
  _proj="$TMPDIR_TEST/proj-bak"
  mkdir -p "$_proj/.claude"
  printf '%s\n' '{"permissions":{"allow":["Bash(ls:*)"]}}' > "$_proj/.claude/settings.json"
  cp "$_proj/.claude/settings.json" "$TMPDIR_TEST/settings.orig"
  capture env PATH="$(_claude_stub_path 2.1.332)" sh -c '. "$CSTK_LIB/hooks.sh" && hooks_main "$@"' _ \
    install --project-path "$_proj" --catalog "$_cat" --with-skill-shell-guard --with-loose-usage
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_STDERR"; return 1; }
  cmp -s "$_proj/.claude/settings.json.bak" "$TMPDIR_TEST/settings.orig" \
    || { _fail ".bak nao e o original" "$(cat "$_proj/.claude/settings.json.bak")"; return 1; }
}

# ==== --with-skill-shell-guard: PreSkillShellCommand opt-in (issue #251) ====

# _claude_stub_path VERSION -> PATH com um `claude` falso que responde
# "<VERSION> (Claude Code)" a --version, antes do PATH atual.
_claude_stub_path() {
  _csp="$TMPDIR_TEST/claude-stub-$1"
  mkdir -p "$_csp"
  printf '#!/bin/sh\necho "%s (Claude Code)"\n' "$1" > "$_csp/claude"
  chmod +x "$_csp/claude"
  printf '%s:%s' "$_csp" "$PATH"
}

_skill_shell_entries() {
  jq '[.hooks.PreSkillShellCommand[]? | select(.matcher == "Bash|PowerShell") | .hooks[]
       | select((.command | endswith("/.claude/hooks/pretooluse-bash-guard.sh")) and .onFailure == "block")] | length' "$1" 2>/dev/null
}

scenario_skill_shell_guard_registra_em_versao_suportada() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_real)
  _proj="$TMPDIR_TEST/proj-ssg-ok"
  mkdir -p "$_proj"
  _p=$(_claude_stub_path 2.1.332)
  capture env PATH="$_p" sh -c '. "$CSTK_LIB/hooks.sh" && hooks_main "$@"' _ \
    install --project-path "$_proj" --catalog "$_cat" --with-skill-shell-guard
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_STDERR"; return 1; }
  [ "$(_skill_shell_entries "$_proj/.claude/settings.json")" = "1" ] \
    || { _fail "PreSkillShellCommand" "$(cat "$_proj/.claude/settings.json")"; return 1; }
  assert_stderr_contains "PreSkillShellCommand registrado" || return 1
  # Idempotente.
  capture env PATH="$_p" sh -c '. "$CSTK_LIB/hooks.sh" && hooks_main "$@"' _ \
    install --project-path "$_proj" --catalog "$_cat" --with-skill-shell-guard
  [ "$(_skill_shell_entries "$_proj/.claude/settings.json")" = "1" ] \
    || { _fail "duplicou" "$(jq -c .hooks.PreSkillShellCommand "$_proj/.claude/settings.json")"; return 1; }
}

scenario_skill_shell_guard_recusa_versao_antiga() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_real)
  _proj="$TMPDIR_TEST/proj-ssg-old"
  mkdir -p "$_proj"
  capture env PATH="$(_claude_stub_path 2.1.331)" sh -c '. "$CSTK_LIB/hooks.sh" && hooks_main "$@"' _ \
    install --project-path "$_proj" --catalog "$_cat" --with-skill-shell-guard
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0 (opt-in nunca derruba o install): $_CAPTURED_STDERR"; return 1; }
  jq -e '.hooks | has("PreSkillShellCommand") | not' "$_proj/.claude/settings.json" >/dev/null \
    || { _fail "registrou em versao antiga" ""; return 1; }
  assert_stderr_contains "2.1.331 < 2.1.332" || return 1
  [ -x "$_proj/.claude/hooks/pretooluse-bash-guard.sh" ] || { _fail "guard obrigatorio" "ausente"; return 1; }
}

scenario_skill_shell_guard_versao_indetectavel_registra_com_aviso() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_real)
  _proj="$TMPDIR_TEST/proj-ssg-nover"
  mkdir -p "$_proj"
  _shim=$(_make_shim_path)
  ln -sf "$(command -v jq)" "$_shim/jq"
  capture env PATH="$_shim" sh -c '. "$CSTK_LIB/hooks.sh" && hooks_main "$@"' _ \
    install --project-path "$_proj" --catalog "$_cat" --with-skill-shell-guard
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_STDERR"; return 1; }
  [ "$(_skill_shell_entries "$_proj/.claude/settings.json")" = "1" ] || { _fail "nao registrou" ""; return 1; }
  assert_stderr_contains "versao do Claude Code indetectavel" || return 1
}

scenario_status_mostra_sessionstart_e_skill_shell() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_real)
  _proj="$TMPDIR_TEST/proj-status-ss"
  mkdir -p "$_proj"
  capture env PATH="$(_claude_stub_path 2.1.332)" sh -c '. "$CSTK_LIB/hooks.sh" && hooks_main "$@"' _ \
    install --project-path "$_proj" --catalog "$_cat" --with-skill-shell-guard
  _hooks_main_run status --project-path "$_proj"
  printf '%s\n' "$_CAPTURED_STDOUT" | grep -E "^  sessionstart-wakeup-check.sh +script=present +registro=settings.json \(aviso\)" >/dev/null \
    || { _fail "linha sessionstart" "$_CAPTURED_STDOUT"; return 1; }
  printf '%s\n' "$_CAPTURED_STDOUT" | grep -E "^  PreSkillShellCommand +registro=settings.json" >/dev/null \
    || { _fail "linha PreSkillShellCommand" "$_CAPTURED_STDOUT"; return 1; }
}

# Projeto provisionado antes do SessionStart existir: o aviso nao e guarda,
# entao o status nao acusa "guarda NAO esta enforced".
scenario_status_sem_sessionstart_nao_acusa_guarda_ausente() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _proj="$TMPDIR_TEST/proj-status-legacy"
  mkdir -p "$_proj/.claude/hooks"
  : > "$_proj/.claude/hooks/pretooluse-bash-guard.sh"
  : > "$_proj/.claude/hooks/posttooluse-tool-call-tick.sh"
  printf '%s\n' '{"hooks":{"PreToolUse":[{"matcher":"Bash|PowerShell","hooks":[{"type":"command","command":"\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/pretooluse-bash-guard.sh"}]}],"PostToolUse":[{"matcher":"*","hooks":[{"type":"command","command":"\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/posttooluse-tool-call-tick.sh"}]}]}}' \
    > "$_proj/.claude/settings.json"
  _hooks_main_run status --project-path "$_proj"
  printf '%s\n' "$_CAPTURED_STDOUT" | grep -E "^  sessionstart-wakeup-check.sh +script=missing +registro=none \(aviso\)" >/dev/null \
    || { _fail "linha sessionstart" "$_CAPTURED_STDOUT"; return 1; }
  case "$_CAPTURED_STDERR" in *"sem registro algum"*) _fail "acusou guarda ausente" "$_CAPTURED_STDERR"; return 1 ;; esac
}

# ==== Evento que o operador ja usa: hooks obrigatorios nao somem (issue #272) ====

_tick_entries() {
  jq '[.hooks.PostToolUse[]? | .hooks[]? | select(.command | endswith("/.claude/hooks/posttooluse-tool-call-tick.sh"))] | length' "$1" 2>/dev/null
}

# PostToolUse/"*" com SO o loose-usage: o `*` do jq fazia esse array vencer e o
# tick nao era registrado. Depois do install os dois ficam no grupo "*", e uma
# segunda execucao nao duplica.
scenario_install_registra_tick_com_posttooluse_so_loose_usage() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_real)
  _proj="$TMPDIR_TEST/proj-272"
  mkdir -p "$_proj/.claude"
  printf '%s\n' '{"hooks":{"PostToolUse":[{"matcher":"*","hooks":[{"type":"command","command":"\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/posttooluse-loose-usage.sh","timeout":5}]}]}}' \
    > "$_proj/.claude/settings.json"
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit 1a" "$_CAPTURED_STDERR"; return 1; }
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit 2a" "$_CAPTURED_STDERR"; return 1; }
  _s="$_proj/.claude/settings.json"
  [ "$(_tick_entries "$_s")" = 1 ] || { _fail "tick != 1" "$(jq -c .hooks.PostToolUse "$_s")"; return 1; }
  jq -e '[.hooks.PostToolUse[] | select(.matcher == "*") | .hooks[] | .command]
         | (map(select(endswith("posttooluse-loose-usage.sh"))) | length == 1)
           and (map(select(endswith("posttooluse-tool-call-tick.sh"))) | length == 1)' "$_s" >/dev/null \
    || { _fail "grupo * sem os dois hooks" "$(jq -c .hooks.PostToolUse "$_s")"; return 1; }
  [ "$(jq '[.hooks.PostToolUse[] | select(.matcher == "*")] | length' "$_s")" = 1 ] \
    || { _fail "grupo * duplicado" "$(jq -c .hooks.PostToolUse "$_s")"; return 1; }
}

# PostToolUse so com hook de terceiro em outro matcher: o tick entra num grupo
# "*" novo e o hook de terceiro fica intacto.
scenario_install_registra_tick_ao_lado_de_hook_de_terceiro() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_real)
  _proj="$TMPDIR_TEST/proj-272b"
  mkdir -p "$_proj/.claude"
  printf '%s\n' '{"hooks":{"PostToolUse":[{"matcher":"Edit","hooks":[{"type":"command","command":"./fmt.sh"}]}]}}' \
    > "$_proj/.claude/settings.json"
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_STDERR"; return 1; }
  _s="$_proj/.claude/settings.json"
  [ "$(_tick_entries "$_s")" = 1 ] || { _fail "tick != 1" "$(jq -c .hooks.PostToolUse "$_s")"; return 1; }
  jq -e 'any(.hooks.PostToolUse[]; .matcher == "Edit" and .hooks == [{"type":"command","command":"./fmt.sh"}])' "$_s" >/dev/null \
    || { _fail "hook de terceiro alterado" "$(jq -c .hooks.PostToolUse "$_s")"; return 1; }
}

# Registro antigo do guard com matcher "Bash": o ensure nao cria um segundo
# registro (dedup por comando em qualquer grupo); a migracao de matcher segue
# deixando UM guard, no matcher atual.
scenario_install_nao_duplica_guard_com_matcher_antigo() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _cat=$(_hooks_catalog_fixture_real)
  _proj="$TMPDIR_TEST/proj-272c"
  mkdir -p "$_proj/.claude"
  printf '%s\n' '{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/pretooluse-bash-guard.sh","timeout":5}]}]}}' \
    > "$_proj/.claude/settings.json"
  _hooks_main_run install --project-path "$_proj" --catalog "$_cat"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_STDERR"; return 1; }
  _s="$_proj/.claude/settings.json"
  jq -e '[.hooks.PreToolUse[] | .matcher as $m | .hooks[]
          | select(.command | endswith("/.claude/hooks/pretooluse-bash-guard.sh")) | $m]
         == [$m]' --arg m "$GUARD_MATCHER" "$_s" >/dev/null \
    || { _fail "guard duplicado ou matcher errado" "$(jq -c .hooks.PreToolUse "$_s")"; return 1; }
}

# Unidade: nada a acrescentar => arquivo e .bak intocados.
scenario_ensure_hooks_noop_nao_reescreve() {
  if ! _has_jq; then _error "no_jq" "skip"; return 2; fi
  _src=$(_guard_src_fixture)
  _t="$TMPDIR_TEST/ens-noop.json"
  cp "$_src/settings.snippet.json" "$_t"
  capture sh -c ". $CSTK_LIB/hooks.sh && merge_settings_ensure_hooks $_t $_src/settings.snippet.json"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_STDERR"; return 1; }
  cmp -s "$_t" "$_src/settings.snippet.json" || { _fail "arquivo reescrito" "$(cat "$_t")"; return 1; }
  [ ! -e "$_t.bak" ] || { _fail ".bak criado em no-op" ""; return 1; }
}

run_all_scenarios
