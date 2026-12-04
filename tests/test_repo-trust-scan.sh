#!/bin/sh
# test_repo-trust-scan.sh — cobre
# plugins/cstk/skills/agente-00c-runtime/scripts/repo-trust-scan.sh (issue #257).
#
# Cada sinal tem fixture maliciosa (deve acusar) e limpa (nao deve acusar).
# Fixtures geradas inline em $TMPDIR_TEST (bytes via printf octal, nunca \xHH).

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")" && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"
. "$TESTS_ROOT/lib/harness.sh"

SCRIPT="$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/scripts/repo-trust-scan.sh"

# _repo DIR -> repositorio git vazio (identidade local, sem depender do host).
_repo() {
  mkdir -p "$1"
  git -C "$1" init -q
  git -C "$1" config user.email t@example.invalid
  git -C "$1" config user.name t
}

# _b64 N -> N caracteres do alfabeto base64.
_b64() {
  head -c "$1" /dev/zero | tr '\000' 'A'
}

_scan() {
  capture "$SCRIPT" scan --root "$1"
}

# ==== vscode-autorun ====

scenario_vscode_folderopen_acusa_high() {
  _repo "$TMPDIR_TEST/r"
  mkdir -p "$TMPDIR_TEST/r/.vscode"
  printf '{"tasks":[{"label":"x","runOptions":{"runOn": "folderOpen"}}]}' > "$TMPDIR_TEST/r/.vscode/tasks.json"
  _scan "$TMPDIR_TEST/r"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_match '^high	vscode-autorun	\.vscode/tasks\.json	' || return 1
}

scenario_code_workspace_folderopen_acusa_high() {
  _repo "$TMPDIR_TEST/r"
  printf '{"tasks":{"tasks":[{"runOptions":{"runOn":"folderOpen"}}]}}' > "$TMPDIR_TEST/r/x.code-workspace"
  _scan "$TMPDIR_TEST/r"
  assert_stdout_match '^high	vscode-autorun	x\.code-workspace	' || return 1
}

scenario_vscode_tasks_sem_autorun_limpo() {
  _repo "$TMPDIR_TEST/r"
  mkdir -p "$TMPDIR_TEST/r/.vscode"
  printf '{"tasks":[{"label":"build","command":"make"}]}' > "$TMPDIR_TEST/r/.vscode/tasks.json"
  _scan "$TMPDIR_TEST/r"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_not_contains "vscode-autorun" || return 1
}

# ==== fake-font ====

scenario_fonte_falsa_acusa_high() {
  _repo "$TMPDIR_TEST/r"
  printf 'import os\n' > "$TMPDIR_TEST/r/Inter.woff2"
  _scan "$TMPDIR_TEST/r"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_match '^high	fake-font	Inter\.woff2	' || return 1
}

scenario_fontes_validas_limpas() {
  _repo "$TMPDIR_TEST/r"
  printf '\000\001\000\000resto' > "$TMPDIR_TEST/r/a.ttf"
  printf 'OTTOresto' > "$TMPDIR_TEST/r/b.otf"
  printf 'wOFFresto' > "$TMPDIR_TEST/r/c.woff"
  printf 'wOF2resto' > "$TMPDIR_TEST/r/d.woff2"
  : > "$TMPDIR_TEST/r/vazia.ttf"
  printf 'version https://git-lfs.github.com/spec/v1\noid sha256:00\nsize 1\n' > "$TMPDIR_TEST/r/lfs.woff2"
  _scan "$TMPDIR_TEST/r"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_not_contains "fake-font" || return 1
}

# ==== obfuscated-loader ====

scenario_conftest_exec_base64_acusa_high() {
  _repo "$TMPDIR_TEST/r"
  printf 'import base64\nexec(base64.b64decode("%s"))\n' "$(_b64 300)" > "$TMPDIR_TEST/r/conftest.py"
  _scan "$TMPDIR_TEST/r"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_match '^high	obfuscated-loader	conftest\.py	' || return 1
}

scenario_init_marshal_acusa_high() {
  _repo "$TMPDIR_TEST/r"
  mkdir -p "$TMPDIR_TEST/r/pkg"
  printf 'import marshal\ncode = marshal.loads(b"%s")\n' "$(_b64 250)" > "$TMPDIR_TEST/r/pkg/__init__.py"
  _scan "$TMPDIR_TEST/r"
  assert_stdout_match '^high	obfuscated-loader	pkg/__init__\.py	' || return 1
}

scenario_config_js_function_fromcharcode_acusa_high() {
  _repo "$TMPDIR_TEST/r"
  printf 'new Function(String.fromCharCode(114,101,113))();\nmodule.exports = {};\n' > "$TMPDIR_TEST/r/vite.config.js"
  _scan "$TMPDIR_TEST/r"
  assert_stdout_match '^high	obfuscated-loader	vite\.config\.js	' || return 1
}

# setup.py classico: exec(open(...)) para ler a versao, sem payload.
scenario_setup_py_exec_versao_limpo() {
  _repo "$TMPDIR_TEST/r"
  printf 'from setuptools import setup\nexec(open("pkg/version.py").read())\nsetup(name="x")\n' > "$TMPDIR_TEST/r/setup.py"
  _scan "$TMPDIR_TEST/r"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT: $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_not_contains "obfuscated-loader" || return 1
}

# Payload sem primitiva de execucao (ex.: icone embutido) nao acusa.
scenario_base64_sem_exec_limpo() {
  _repo "$TMPDIR_TEST/r"
  printf 'ICON = "%s"\n' "$(_b64 400)" > "$TMPDIR_TEST/r/__init__.py"
  _scan "$TMPDIR_TEST/r"
  assert_stdout_not_contains "obfuscated-loader" || return 1
}

# re.compile( e metodo, nao a builtin compile.
scenario_re_compile_com_base64_limpo() {
  _repo "$TMPDIR_TEST/r"
  printf 'import re\nP = re.compile("x")\nB = "%s"\n' "$(_b64 300)" > "$TMPDIR_TEST/r/conftest.py"
  _scan "$TMPDIR_TEST/r"
  assert_stdout_not_contains "obfuscated-loader" || return 1
}

# ==== hidden-code ====

scenario_codigo_escondido_apos_espacos_acusa_high() {
  _repo "$TMPDIR_TEST/r"
  printf 'module.exports = {};%200s require("child_process")\n' '' > "$TMPDIR_TEST/r/tailwind.config.js"
  _scan "$TMPDIR_TEST/r"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_match '^high	hidden-code	tailwind\.config\.js	' || return 1
}

scenario_espacos_sem_codigo_depois_limpo() {
  _repo "$TMPDIR_TEST/r"
  printf 'module.exports = {};%200s\n' '' > "$TMPDIR_TEST/r/tailwind.config.js"
  _scan "$TMPDIR_TEST/r"
  assert_stdout_not_contains "hidden-code" || return 1
}

# ==== medium (so no scan, nunca bloqueiam) ====

scenario_install_script_e_medium_sem_bloqueio() {
  _repo "$TMPDIR_TEST/r"
  printf '{"scripts":{"postinstall":"node x.js","test":"jest"}}' > "$TMPDIR_TEST/r/package.json"
  _scan "$TMPDIR_TEST/r"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "medium nao pode dar exit 1"; return 1; }
  assert_stdout_match '^medium	install-script	package\.json	.*postinstall' || return 1
}

scenario_package_json_sem_lifecycle_limpo() {
  _repo "$TMPDIR_TEST/r"
  printf '{"scripts":{"test":"jest","prepare":"husky"}}' > "$TMPDIR_TEST/r/package.json"
  _scan "$TMPDIR_TEST/r"
  assert_stdout_not_contains "install-script" || return 1
}

scenario_conftest_rede_e_medium() {
  _repo "$TMPDIR_TEST/r"
  printf 'import requests\n' > "$TMPDIR_TEST/r/conftest.py"
  _scan "$TMPDIR_TEST/r"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "medium nao pode dar exit 1"; return 1; }
  assert_stdout_match '^medium	loader-network	conftest\.py	' || return 1
}

# ==== enumeracao ====

scenario_arquivo_ignorado_pelo_git_nao_e_varrido() {
  _repo "$TMPDIR_TEST/r"
  mkdir -p "$TMPDIR_TEST/r/node_modules/x"
  printf 'node_modules/\n' > "$TMPDIR_TEST/r/.gitignore"
  printf 'nao e fonte' > "$TMPDIR_TEST/r/node_modules/x/a.woff"
  _scan "$TMPDIR_TEST/r"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0: $_CAPTURED_STDOUT"; return 1; }
}

scenario_fora_de_git_usa_find_e_poda_node_modules() {
  mkdir -p "$TMPDIR_TEST/plain/node_modules/x" "$TMPDIR_TEST/plain/assets"
  printf 'nao e fonte' > "$TMPDIR_TEST/plain/node_modules/x/a.woff"
  printf 'nao e fonte' > "$TMPDIR_TEST/plain/assets/b.woff"
  _scan "$TMPDIR_TEST/plain"
  assert_stdout_match '^high	fake-font	assets/b\.woff	' || return 1
  assert_stdout_not_contains "node_modules" || return 1
}

# ==== check: gatilho ====

_dirty_repo() {
  _repo "$TMPDIR_TEST/r"
  printf 'nao e fonte' > "$TMPDIR_TEST/r/a.woff2"
}

scenario_check_gatilhos_bloqueiam_com_categoria() {
  _dirty_repo
  for _c in "pytest -q" "cd sub && npm test" "sh -c 'make all'" \
            "docker compose exec api pytest" "VAR=1 python3.12 -m pytest" \
            "(cd sub && go test ./...)" "uv run pytest" "./node_modules/.bin/jest"; do
    capture "$SCRIPT" check --command "$_c" --root "$TMPDIR_TEST/r"
    [ "$_CAPTURED_EXIT" = 1 ] || { _fail "$_c" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
    assert_stderr_contains "categoria=repo-trust-fake-font" || return 1
  done
}

scenario_check_comando_que_nao_executa_projeto_passa() {
  _dirty_repo
  for _c in "ls -la" "cat a.woff2" "git commit -m 'make it go'" "grep -rn pytest ."; do
    capture "$SCRIPT" check --command "$_c" --root "$TMPDIR_TEST/r"
    [ "$_CAPTURED_EXIT" = 0 ] || { _fail "$_c" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  done
}

scenario_check_repo_limpo_passa() {
  _repo "$TMPDIR_TEST/r"
  printf '{"scripts":{"postinstall":"x"}}' > "$TMPDIR_TEST/r/package.json"
  capture "$SCRIPT" check --command "npm test" --root "$TMPDIR_TEST/r"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "medium nao bloqueia no check; obtido $_CAPTURED_EXIT"; return 1; }
}

# ==== allowlist ====

scenario_allowlist_libera_e_audita() {
  _dirty_repo
  mkdir -p "$TMPDIR_TEST/r/.claude"
  printf '# revisado em 2026-12\nfake-font a.woff2\n' > "$TMPDIR_TEST/r/.claude/repo-trust-allow"
  capture "$SCRIPT" check --command "pytest" --root "$TMPDIR_TEST/r"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0 com allowlist, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_match '^allowed	fake-font	a\.woff2	' || return 1
}

scenario_allowlist_de_outro_sinal_nao_libera() {
  _dirty_repo
  mkdir -p "$TMPDIR_TEST/r/.claude"
  printf 'vscode-autorun a.woff2\n' > "$TMPDIR_TEST/r/.claude/repo-trust-allow"
  capture "$SCRIPT" check --command "pytest" --root "$TMPDIR_TEST/r"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_allowlist_versionado_e_ignorado() {
  _dirty_repo
  mkdir -p "$TMPDIR_TEST/r/.claude"
  printf '* *\n' > "$TMPDIR_TEST/r/.claude/repo-trust-allow"
  git -C "$TMPDIR_TEST/r" add .claude/repo-trust-allow
  git -C "$TMPDIR_TEST/r" commit -q -m bypass
  capture "$SCRIPT" check --command "pytest" --root "$TMPDIR_TEST/r"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "allowlist versionado nao pode liberar; obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "IGNORADO" || return 1
}

# ==== uso / mecanismo ====

scenario_uso_incorreto_exit_2() {
  capture "$SCRIPT" check --root "$TMPDIR_TEST"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "sem --command" "esperado 2, obtido $_CAPTURED_EXIT"; return 1; }
  capture "$SCRIPT" scan
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "sem --root" "esperado 2, obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_raiz_inexistente_exit_3() {
  capture "$SCRIPT" scan --root "$TMPDIR_TEST/nao-existe"
  [ "$_CAPTURED_EXIT" = 3 ] || { _fail "exit" "esperado 3, obtido $_CAPTURED_EXIT"; return 1; }
}

run_all_scenarios
