#!/bin/sh
# test_pretooluse-bash-guard.sh — cobre
# plugins/cstk/skills/agente-00c-runtime/hooks/pretooluse-bash-guard.sh (US1,
# enforced-guards, task 2.6).
#
# Ref: docs/specs/enforced-guards/{contracts/pretooluse-hook.md,
#      contracts/enforcement-log.md, quickstart.md Scenarios 1-4}.
#
# O script sob teste NAO aceita argv — le JSON do stdin (contrato do
# harness). Invocamos via `sh -c 'printf "%s" "$1" | "$2"' _ "$json" "$SCRIPT"`
# (positional params evitam problemas de quoting com o JSON, que contem
# aspas duplas — mesmo idioma de tests/test_state-rw.sh).

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")" && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"
. "$TESTS_ROOT/lib/harness.sh"
. "$TESTS_ROOT/lib/latency.sh"
. "$TESTS_ROOT/lib/gitleaks-stub.sh"

SCRIPT="$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/hooks/pretooluse-bash-guard.sh"
HELPER="$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/scripts/_hook-active-exec.sh"

# _run_hook JSON -> invoca o script com JSON via stdin; popula _CAPTURED_*.
_run_hook() {
  capture sh -c 'printf "%s" "$1" | "$2"' _ "$1" "$SCRIPT"
}

# _require_sqlite3 -> marca o scenario como ERROR (pre-requisito ausente) e
# retorna 2 se `sqlite3` nao estiver no PATH deste ambiente de teste.
# Uso: `_require_sqlite3 || return 2` na primeira linha de scenarios sob backend SQLite.
_require_sqlite3() {
  command -v sqlite3 >/dev/null 2>&1 && return 0
  _error "no_sqlite3" "sqlite3 indisponivel neste ambiente de teste"
  return 1
}

# _active_feature CWD SHORT STATUS -> cria fixture de execucao feature-00c ativa.
_active_feature() {
  _af_cwd=$1
  _af_short=$2
  _af_status=$3
  mkdir -p "$_af_cwd/.claude/feature-00c-state/$_af_short"
  printf '{"execution":{"status":"%s"}}' "$_af_status" \
    > "$_af_cwd/.claude/feature-00c-state/$_af_short/state.json"
}

# _active_agente CWD STATUS -> cria fixture de execucao agente-00c ativa.
_active_agente() {
  mkdir -p "$1/.claude/agente-00c-state"
  printf '{"execution":{"status":"%s"}}' "$2" > "$1/.claude/agente-00c-state/state.json"
}

# _active_feature_db CWD SHORT STATUS -> fixture feature-00c ativa, backend
# SQLite (paridade com tests/test__hook-active-exec.sh::_sqlite_state_db).
# WAL habilitado (paridade com producao real via state-db-schema.sh).
_active_feature_db() {
  _afd_dir="$1/.claude/feature-00c-state/$2"
  mkdir -p "$_afd_dir"
  sqlite3 "$_afd_dir/state.db" \
    "PRAGMA journal_mode=WAL; CREATE TABLE execution(status TEXT); INSERT INTO execution VALUES('$3');" \
    >/dev/null 2>&1
}

# _active_agente_db CWD STATUS -> idem, para agente-00c-state.
_active_agente_db() {
  _aad_dir="$1/.claude/agente-00c-state"
  mkdir -p "$_aad_dir"
  sqlite3 "$_aad_dir/state.db" \
    "PRAGMA journal_mode=WAL; CREATE TABLE execution(status TEXT); INSERT INTO execution VALUES('$2');" \
    >/dev/null 2>&1
}

# _enforcement_log CWD -> imprime conteudo do enforcement-log.jsonl (vazio se ausente).
_enforcement_log() {
  cat "$1/.claude/enforcement-log.jsonl" 2>/dev/null || :
}

# _make_shim_path: PATH controlado com POSIX essenciais, SEM jq. Espelha
# tests/cstk/test_hooks.sh::_make_shim_path (manter listas em sync).
_make_shim_path() {
  _shim="$TMPDIR_TEST/shimbin"
  mkdir -p "$_shim"
  for _cmd in sh mktemp awk sed grep find head printf cp mv rm mkdir \
              chmod ls dirname basename tr cut wc env command sort \
              uniq date cat; do
    _src=$(command -v "$_cmd" 2>/dev/null) || continue
    [ -n "$_src" ] || continue
    ln -sf "$_src" "$_shim/$_cmd" 2>/dev/null || :
  done
  printf '%s' "$_shim"
}

# _make_shim_path_no_sqlite: PATH completo (symlinks) COM jq mas SEM
# sqlite3. Armadilha conhecida do repositorio (memoria de projeto
# feedback_test_path_stub_cannot_hide_usrbin.md): um PATH minimo/stub nao
# esconde binarios resolvidos por caminho absoluto (/usr/bin,
# /opt/homebrew/bin, ...) — o teste MUST montar PATH completo com symlinks
# para tudo, exceto o binario sob supressao. Espelha
# tests/test__hook-active-exec.sh::_make_shim_path_no_sqlite (manter em sync).
_make_shim_path_no_sqlite() {
  _shim="$TMPDIR_TEST/shimbin-no-sqlite"
  mkdir -p "$_shim"
  for _cmd in sh jq mktemp awk sed grep find head printf cp mv rm mkdir \
              chmod ls dirname basename tr cut wc env command sort \
              uniq date cat; do
    _src=$(command -v "$_cmd" 2>/dev/null) || continue
    [ -n "$_src" ] || continue
    ln -sf "$_src" "$_shim/$_cmd" 2>/dev/null || :
  done
  printf '%s' "$_shim"
}

# ==== Scenario 1 (quickstart): comando bloqueavel -> deny + REGRA_VIOLADA ====

scenario_comando_bloqueavel_gera_deny_regra_violada() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  _json='{"session_id":"s1","cwd":"'"$TMPDIR_TEST"'","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"git push origin main"}}'
  _run_hook "$_json"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0 (Decision 1), obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains '"permissionDecision": "deny"' || return 1
  assert_stdout_contains "REGRA_VIOLADA" || return 1
  assert_stdout_contains "git-push" || return 1

  _log=$(_enforcement_log "$TMPDIR_TEST")
  case "$_log" in
    *'"outcome":"blocked-by-rule"'*) : ;;
    *) _fail "log outcome" "esperado blocked-by-rule; log=$_log"; return 1 ;;
  esac
  case "$_log" in
    *'"category":"git-push"'*) : ;;
    *) _fail "log category" "esperado git-push; log=$_log"; return 1 ;;
  esac
  case "$_log" in
    *'"detected_execution":"feature-00c"'*) : ;;
    *) _fail "log detected_execution" "esperado feature-00c; log=$_log"; return 1 ;;
  esac
}

# ==== Scenario 2: comando inocuo dentro de execucao ativa -> passa ====

scenario_comando_inocuo_passa_sem_decisao() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  _json='{"cwd":"'"$TMPDIR_TEST"'","tool_name":"Bash","tool_input":{"command":"ls -la"}}'
  _run_hook "$_json"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "stdout" "esperado vazio (Caso 1), obtido: $_CAPTURED_STDOUT"; return 1; }

  _log=$(_enforcement_log "$TMPDIR_TEST")
  case "$_log" in
    *'"outcome":"allowed"'*) : ;;
    *) _fail "log outcome" "esperado allowed (comando permitido dentro de execucao ativa); log=$_log"; return 1 ;;
  esac
}

# ==== Scenario 3: fora de execucao ativa -> exit 0 sem decisao, sem log ====

scenario_fora_de_execucao_ativa_zero_interferencia() {
  # Nenhum state.json em .claude/{agente-00c,feature-00c}-state — sessao
  # manual comum do operador (FR-006/dec-012).
  _json='{"cwd":"'"$TMPDIR_TEST"'","tool_name":"Bash","tool_input":{"command":"git push origin main"}}'
  _run_hook "$_json"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "stdout" "esperado vazio (fora de escopo), obtido: $_CAPTURED_STDOUT"; return 1; }
  [ -f "$TMPDIR_TEST/.claude/enforcement-log.jsonl" ] \
    && { _fail "log" "enforcement-log.jsonl NAO deveria existir fora de escopo"; return 1; }
  return 0
}

# ==== Scenario 4a: jq ausente -> deny + MECANISMO_FALHOU ====

scenario_jq_ausente_mecanismo_falhou() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  _shim=$(_make_shim_path)
  _json='{"cwd":"'"$TMPDIR_TEST"'","tool_name":"Bash","tool_input":{"command":"ls"}}'
  capture env -i PATH="$_shim" HOME="$TMPDIR_TEST" \
    sh -c 'printf "%s" "$1" | "$2"' _ "$_json" "$SCRIPT"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  # Fallback sem jq emite JSON compacto (sem espaco apos ':'), diferente do
  # jq -n pretty-printed usado nos demais cenarios — checagem agnostica a
  # formatacao de whitespace.
  assert_stdout_contains "permissionDecision" || return 1
  assert_stdout_contains "deny" || return 1
  assert_stdout_contains "MECANISMO_FALHOU" || return 1
  assert_stdout_contains "jq ausente" || return 1
}

# ==== Scenario 4b: bash-guard.sh ausente -> deny + MECANISMO_FALHOU ====
#
# Isola o hook num diretorio SEM sibling scripts/COMPLETO, com HOME
# apontando para um scratch vazio (sem .claude/skills/agente-00c-runtime/
# scripts/) — os 3 candidatos de resolucao (sibling, cwd project-scope,
# HOME global-scope) falham para bash-guard.sh, forcando o ramo
# "bash-guard.sh ausente". O sibling scripts/ carrega APENAS
# _hook-active-exec.sh (helper novo, task 3.1) — sem ele a deteccao
# tri-estado falharia PRIMEIRO ("_hook-active-exec.sh ausente", scenario
# dedicado abaixo), mascarando o alvo original deste scenario.
scenario_bash_guard_ausente_mecanismo_falhou() {
  _isolated="$TMPDIR_TEST/isolated/hooks"
  mkdir -p "$_isolated"
  cp "$SCRIPT" "$_isolated/pretooluse-bash-guard.sh"
  chmod +x "$_isolated/pretooluse-bash-guard.sh"
  mkdir -p "$TMPDIR_TEST/isolated/scripts"
  cp "$HELPER" "$TMPDIR_TEST/isolated/scripts/_hook-active-exec.sh"

  _fake_home="$TMPDIR_TEST/fake-home"
  mkdir -p "$_fake_home"
  _proj="$TMPDIR_TEST/project"
  _active_feature "$_proj" "enforced-guards" "em_andamento"

  _json='{"cwd":"'"$_proj"'","tool_name":"Bash","tool_input":{"command":"ls"}}'
  # CLAUDE_PLUGIN_ROOT explicitamente vazio: garante isolamento hermetico
  # (nao herdar do ambiente do host) — os 3 candidatos de resolucao MUST
  # falhar aqui (sibling incompleto, plugin ausente, HOME vazio).
  capture env HOME="$_fake_home" CLAUDE_PLUGIN_ROOT="" \
    sh -c 'printf "%s" "$1" | "$2"' _ "$_json" "$_isolated/pretooluse-bash-guard.sh"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains '"permissionDecision": "deny"' || return 1
  assert_stdout_contains "MECANISMO_FALHOU" || return 1
  assert_stdout_contains "bash-guard.sh ausente" || return 1

  _log=$(_enforcement_log "$_proj")
  case "$_log" in
    *'"outcome":"blocked-mechanism-failure"'*) : ;;
    *) _fail "log outcome" "esperado blocked-mechanism-failure; log=$_log"; return 1 ;;
  esac
}

# ==== Erros do proprio contrato: stdin invalido / vazio ====

scenario_stdin_invalido_mecanismo_falhou() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  capture sh -c 'printf "%s" "not-json-at-all" | "$1"' _ "$SCRIPT"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "MECANISMO_FALHOU" || return 1
}

scenario_stdin_vazio_mecanismo_falhou() {
  capture sh -c 'printf "" | "$1"' _ "$SCRIPT"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "MECANISMO_FALHOU" || return 1
  assert_stdout_contains "stdin vazio" || return 1
}

scenario_tool_name_diferente_de_bash_ignora() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  _json='{"cwd":"'"$TMPDIR_TEST"'","tool_name":"Write","tool_input":{"file_path":"x"}}'
  _run_hook "$_json"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "stdout" "esperado vazio (defesa em profundidade do matcher)"; return 1; }
}

# ==== Precedencia multi-execucao (task 1.3/CHK007, consumida por 2.2.4/2.6.3) ====

scenario_precedencia_agente00c_vence_sobre_feature00c() {
  _active_agente "$TMPDIR_TEST" "em_andamento"
  _active_feature "$TMPDIR_TEST" "zzz-feature" "em_andamento"
  _json='{"cwd":"'"$TMPDIR_TEST"'","tool_name":"Bash","tool_input":{"command":"ls"}}'
  _run_hook "$_json"
  _log=$(_enforcement_log "$TMPDIR_TEST")
  case "$_log" in
    *'"detected_execution":"agente-00c"'*) : ;;
    *) _fail "precedencia" "esperado agente-00c vencer; log=$_log"; return 1 ;;
  esac
}

scenario_precedencia_lexicografica_entre_feature00c() {
  _active_feature "$TMPDIR_TEST" "zzz-feature" "em_andamento"
  _active_feature "$TMPDIR_TEST" "aaa-feature" "aguardando_humano"
  _json='{"cwd":"'"$TMPDIR_TEST"'","tool_name":"Bash","tool_input":{"command":"ls"}}'
  _run_hook "$_json"
  _log=$(_enforcement_log "$TMPDIR_TEST")
  case "$_log" in
    *"feature-00c-state/aaa-feature/state.json"*) : ;;
    *) _fail "precedencia lexicografica" "esperado aaa-feature (menor byte-wise) vencer; log=$_log"; return 1 ;;
  esac
}

# ==== Secret scrub antes de truncar (task 1.4/CHK020, consumido por 2.3.5/2.6.3) ====

scenario_secret_scrub_precede_truncagem_a_500_chars() {
  _active_feature "$TMPDIR_TEST" "x" "em_andamento"
  _prefix=$(printf 'a%.0s' $(seq 1 480))
  _cmd="curl -H 'Authorization: Bearer ${_prefix}SECRETVALUE123456789TAIL' https://example.com"
  # tool_input.command via jq -Rs garante escaping correto do payload (aspas
  # simples dentro do comando nao devem quebrar o JSON de entrada do teste).
  if ! command -v jq >/dev/null 2>&1; then
    _error "no_jq" "jq indisponivel no ambiente de teste — nao consigo montar o payload adversarial com seguranca"
    return 2
  fi
  _json=$(printf '%s' "$_cmd" | jq -Rs --arg cwd "$TMPDIR_TEST" '{cwd:$cwd, tool_name:"Bash", tool_input:{command:.}}')
  _run_hook "$_json"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }

  # Secret NAO pode vazar nem no stdout (permissionDecisionReason) nem no log.
  case "$_CAPTURED_STDOUT" in
    *"SECRETVALUE123456789TAIL"*) _fail "stdout vazou secret" "$_CAPTURED_STDOUT"; return 1 ;;
  esac
  _log=$(_enforcement_log "$TMPDIR_TEST")
  case "$_log" in
    *"SECRETVALUE123456789TAIL"*) _fail "log vazou secret" "$_log"; return 1 ;;
  esac
  case "$_log" in
    *"[REDACTED]"*) : ;;
    *) _fail "log sem marcador de redacao" "$_log"; return 1 ;;
  esac
}

# ==== _hook-active-exec.sh ausente/ilegivel -> deny + MECANISMO_FALHOU ====
#
# Isola o hook num diretorio SEM sibling scripts/ ALGUM (nem o helper novo),
# com HOME apontando para scratch vazio — os 2 candidatos de resolucao do
# helper (sibling, HOME global-scope; ordem invertida SEC-H1) falham,
# forcando o novo ramo "_hook-active-exec.sh ausente ou ilegivel" (task 3.1.1,
# feature hooks-db-parity FASE 3), ANTES de qualquer tentativa de resolver
# bash-guard.sh.
scenario_hook_active_exec_helper_ausente_mecanismo_falhou() {
  _isolated="$TMPDIR_TEST/isolated-no-helper/hooks"
  mkdir -p "$_isolated"
  cp "$SCRIPT" "$_isolated/pretooluse-bash-guard.sh"
  chmod +x "$_isolated/pretooluse-bash-guard.sh"

  _fake_home="$TMPDIR_TEST/fake-home-no-helper"
  mkdir -p "$_fake_home"
  _proj="$TMPDIR_TEST/project-no-helper"
  _active_feature "$_proj" "enforced-guards" "em_andamento"

  _json='{"cwd":"'"$_proj"'","tool_name":"Bash","tool_input":{"command":"ls"}}'
  # CLAUDE_PLUGIN_ROOT explicitamente vazio: ver nota de isolamento
  # hermetico no scenario_bash_guard_ausente_mecanismo_falhou acima.
  capture env HOME="$_fake_home" CLAUDE_PLUGIN_ROOT="" \
    sh -c 'printf "%s" "$1" | "$2"' _ "$_json" "$_isolated/pretooluse-bash-guard.sh"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains '"permissionDecision": "deny"' || return 1
  assert_stdout_contains "MECANISMO_FALHOU" || return 1
  assert_stdout_contains "_hook-active-exec.sh ausente" || return 1

  _log=$(_enforcement_log "$_proj")
  case "$_log" in
    *'"outcome":"blocked-mechanism-failure"'*) : ;;
    *) _fail "log outcome" "esperado blocked-mechanism-failure; log=$_log"; return 1 ;;
  esac
}

# ==== FASE 3 (hooks-db-parity) — paridade backend SQLite (task 3.2) ====

# ---- 3.2.1: guarda bloqueia sob state.db -> deny REGRA_VIOLADA ----

scenario_db_comando_bloqueavel_gera_deny_regra_violada() {
  _require_sqlite3 || return 2
  _active_feature_db "$TMPDIR_TEST" "hooks-db-parity" "em_andamento"
  _json='{"cwd":"'"$TMPDIR_TEST"'","tool_name":"Bash","tool_input":{"command":"git push origin main"}}'
  _run_hook "$_json"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0 (Decision 1), obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains '"permissionDecision": "deny"' || return 1
  assert_stdout_contains "REGRA_VIOLADA" || return 1
  assert_stdout_contains "git-push" || return 1

  _log=$(_enforcement_log "$TMPDIR_TEST")
  case "$_log" in
    *'"outcome":"blocked-by-rule"'*) : ;;
    *) _fail "log outcome" "esperado blocked-by-rule; log=$_log"; return 1 ;;
  esac
  case "$_log" in
    *'"category":"git-push"'*) : ;;
    *) _fail "log category" "esperado git-push; log=$_log"; return 1 ;;
  esac
  case "$_log" in
    *'"detected_execution":"feature-00c"'*) : ;;
    *) _fail "log detected_execution" "esperado feature-00c; log=$_log"; return 1 ;;
  esac
  case "$_log" in
    *"feature-00c-state/hooks-db-parity/state.db"*) : ;;
    *) _fail "log detected_execution_path" "esperado sufixo .../state.db; log=$_log"; return 1 ;;
  esac
}

# ---- 3.2.2: comando permitido segue permitido sob state.db ----

scenario_db_comando_inocuo_passa_sem_decisao() {
  _require_sqlite3 || return 2
  _active_feature_db "$TMPDIR_TEST" "hooks-db-parity" "em_andamento"
  _json='{"cwd":"'"$TMPDIR_TEST"'","tool_name":"Bash","tool_input":{"command":"ls -la"}}'
  _run_hook "$_json"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "stdout" "esperado vazio (Caso 1), obtido: $_CAPTURED_STDOUT"; return 1; }

  _log=$(_enforcement_log "$TMPDIR_TEST")
  case "$_log" in
    *'"outcome":"allowed"'*) : ;;
    *) _fail "log outcome" "esperado allowed; log=$_log"; return 1 ;;
  esac
}

# ---- 3.2.3: fail-closed sem sqlite3 (state.db presente) -> MECANISMO_FALHOU ----

scenario_db_sqlite3_ausente_mecanismo_falhou() {
  _active_feature_db "$TMPDIR_TEST" "hooks-db-parity" "em_andamento"
  _require_sqlite3 || return 2
  _shim=$(_make_shim_path_no_sqlite)
  _json='{"cwd":"'"$TMPDIR_TEST"'","tool_name":"Bash","tool_input":{"command":"ls"}}'
  capture env -i PATH="$_shim" HOME="$TMPDIR_TEST" \
    sh -c 'printf "%s" "$1" | "$2"' _ "$_json" "$SCRIPT"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  [ -n "$_CAPTURED_STDOUT" ] || { _fail "stdout" "nunca vazio neste caminho (MECANISMO_FALHOU)"; return 1; }
  assert_stdout_contains "MECANISMO_FALHOU" || return 1
}

# ---- 3.2.4: ausencia total de state -> exit 0, zero arquivo, nunca MECANISMO_FALHOU ----
# (backend-agnostico: nao ha nem state.json nem state.db — coberto pelo
# scenario_fora_de_execucao_ativa_zero_interferencia acima, sem fixture de
# backend algum; mantido aqui como referencia cruzada ao Cenario 8.)

# ---- 3.2.5: state.db corrompido -> MECANISMO_FALHOU ----

scenario_db_corrompido_mecanismo_falhou() {
  _require_sqlite3 || return 2
  mkdir -p "$TMPDIR_TEST/.claude/feature-00c-state/hooks-db-parity"
  printf 'not a database' > "$TMPDIR_TEST/.claude/feature-00c-state/hooks-db-parity/state.db"
  _json='{"cwd":"'"$TMPDIR_TEST"'","tool_name":"Bash","tool_input":{"command":"ls"}}'
  _run_hook "$_json"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains '"permissionDecision": "deny"' || return 1
  assert_stdout_contains "MECANISMO_FALHOU" || return 1

  _log=$(_enforcement_log "$TMPDIR_TEST")
  case "$_log" in
    *'"outcome":"blocked-mechanism-failure"'*) : ;;
    *) _fail "log outcome" "esperado blocked-mechanism-failure; log=$_log"; return 1 ;;
  esac
}

# ---- 3.2.6: execucao terminal sob state.db -> comportamento identico ao Cenario 8 ----

scenario_db_execucao_terminal_zero_interferencia() {
  _require_sqlite3 || return 2
  _active_feature_db "$TMPDIR_TEST" "hooks-db-parity" "concluida"
  _json='{"cwd":"'"$TMPDIR_TEST"'","tool_name":"Bash","tool_input":{"command":"git push origin main"}}'
  _run_hook "$_json"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "stdout" "esperado vazio (status terminal = fora de escopo), obtido: $_CAPTURED_STDOUT"; return 1; }
  [ -f "$TMPDIR_TEST/.claude/enforcement-log.jsonl" ] \
    && { _fail "log" "enforcement-log.jsonl NAO deveria existir sob execucao terminal"; return 1; }
  return 0
}

# ---- 3.2.7: paridade — mesmo comando produz a mesma categoria de bloqueio sob json e sob db ----

scenario_paridade_json_vs_db_mesma_categoria_bloqueio() {
  _require_sqlite3 || return 2

  _proj_json="$TMPDIR_TEST/proj-json"
  _active_feature "$_proj_json" "paridade" "em_andamento"
  _json='{"cwd":"'"$_proj_json"'","tool_name":"Bash","tool_input":{"command":"git push origin main"}}'
  _run_hook "$_json"
  _log_json=$(_enforcement_log "$_proj_json")
  case "$_log_json" in
    *'"category":"git-push"'*) _cat_json="git-push" ;;
    *) _fail "categoria json" "esperado git-push; log=$_log_json"; return 1 ;;
  esac

  _proj_db="$TMPDIR_TEST/proj-db"
  _active_feature_db "$_proj_db" "paridade" "em_andamento"
  _json='{"cwd":"'"$_proj_db"'","tool_name":"Bash","tool_input":{"command":"git push origin main"}}'
  _run_hook "$_json"
  _log_db=$(_enforcement_log "$_proj_db")
  case "$_log_db" in
    *'"category":"git-push"'*) _cat_db="git-push" ;;
    *) _fail "categoria db" "esperado git-push; log=$_log_db"; return 1 ;;
  esac

  [ "$_cat_json" = "$_cat_db" ] || { _fail "paridade" "categorias divergem: json=$_cat_json db=$_cat_db"; return 1; }

  case "$_log_json" in
    *'"outcome":"blocked-by-rule"'*) : ;;
    *) _fail "outcome json" "esperado blocked-by-rule; log=$_log_json"; return 1 ;;
  esac
  case "$_log_db" in
    *'"outcome":"blocked-by-rule"'*) : ;;
    *) _fail "outcome db" "esperado blocked-by-rule; log=$_log_db"; return 1 ;;
  esac
}

# ==== FASE 6 (hooks-db-parity) — gate de latencia automatizado (task 6.1) ====
#
# Mede a latencia end-to-end do hook real (mediana de N=20 + 3 warm-up
# descartados, research.md Decision 3) contra um state-dir SQLite ativo
# criado no proprio scenario. Teto 400ms para o hook de guarda (orcamento
# da spec ~177ms; medido hoje 17.36ms — folga de ~23x, absorve CI lento
# sem tornar o gate mudo a regressoes de ordem de grandeza). Skip (nao
# fail) se perl ou sqlite3 estiverem ausentes: e gate de performance, nao
# de disponibilidade de ferramenta.

scenario_gate_latencia_mediana_guarda_sob_state_db() {
  _require_perl || return 2
  _require_sqlite3 || return 2
  _active_feature_db "$TMPDIR_TEST" "gate-latencia" "em_andamento"
  _json='{"cwd":"'"$TMPDIR_TEST"'","tool_name":"Bash","tool_input":{"command":"ls -la"}}'
  _mediana=$(_measure_median_ms 3 20 sh -c 'printf "%s" "$1" | "$2"' _ "$_json" "$SCRIPT")
  [ -n "$_mediana" ] || { _error "medicao_falhou" "_measure_median_ms nao produziu mediana"; return 2; }
  [ "$_mediana" -le 400 ] 2>/dev/null \
    || { _fail "latencia" "mediana=${_mediana}ms excede teto de 400ms (FR-005/SC-003, research Decision 3)"; return 1; }
}

# ==== FASE 3.2 (claude-plugin-packaging) — candidato ${CLAUDE_PLUGIN_ROOT} ====
#
# Task 3.2.1: adotar `_resolve-root.sh` (Ordem B — sibling ANTES de
# ${CLAUDE_PLUGIN_ROOT}, dec-027/F3). Os 2 scenarios abaixo cobrem: (a) o
# candidato plugin resolve quando sibling nao tem bash-guard.sh/
# secrets-filter.sh completos, mas TEM `_resolve-root.sh` +
# `_hook-active-exec.sh` (bootstrap minimo); (b) sibling continua vencendo
# mesmo com ${CLAUDE_PLUGIN_ROOT} apontando para um `bash-guard.sh`
# deliberadamente permissivo (propriedade de seguranca central do dec-027 —
# uma env var exportada por processo pai NAO pode neutralizar o guard).

# _copy_resolve_root_bootstrap DEST_SCRIPTS_DIR -> copia so o necessario
# para o bootstrap de `_resolve-root.sh` funcionar (ele proprio +
# `_hook-active-exec.sh`, exigido pela deteccao tri-estado ANTES da
# delegacao a bash-guard.sh).
_copy_resolve_root_bootstrap() {
  mkdir -p "$1"
  cp "$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/scripts/_resolve-root.sh" "$1/_resolve-root.sh"
  cp "$HELPER" "$1/_hook-active-exec.sh"
}

scenario_plugin_root_resolve_bash_guard_via_claude_plugin_root() {
  # SEM sibling scripts/ ALGUM (nem _resolve-root.sh) — forca a cascata
  # inteira (bootstrap do helper + bash-guard.sh + secrets-filter.sh) a
  # cair no candidato plugin. Um sibling scripts/ parcial (so com o
  # bootstrap, sem bash-guard.sh) faria `resolve_runtime_root` aceitar essa
  # RAIZ como valida (contrato so exige a existencia do subdir `scripts/`,
  # nao de arquivos especificos) e nunca tentar o candidato plugin.
  _isolated="$TMPDIR_TEST/isolated-plugin/hooks"
  mkdir -p "$_isolated"
  cp "$SCRIPT" "$_isolated/pretooluse-bash-guard.sh"
  chmod +x "$_isolated/pretooluse-bash-guard.sh"

  # Plugin root completo: bootstrap (_resolve-root.sh, _hook-active-exec.sh)
  # + dependencias reais (bash-guard.sh, secrets-filter.sh).
  _plugin_root="$TMPDIR_TEST/fake-plugin/skills/agente-00c-runtime/scripts"
  _copy_resolve_root_bootstrap "$_plugin_root"
  cp "$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/scripts/bash-guard.sh" "$_plugin_root/bash-guard.sh"
  cp "$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/scripts/secrets-filter.sh" "$_plugin_root/secrets-filter.sh"
  chmod +x "$_plugin_root/bash-guard.sh" "$_plugin_root/secrets-filter.sh"

  _fake_home="$TMPDIR_TEST/fake-home-plugin"
  mkdir -p "$_fake_home"
  _proj="$TMPDIR_TEST/project-plugin"
  _active_feature "$_proj" "enforced-guards" "em_andamento"

  _json='{"cwd":"'"$_proj"'","tool_name":"Bash","tool_input":{"command":"git push origin main"}}'
  capture env HOME="$_fake_home" CLAUDE_PLUGIN_ROOT="$TMPDIR_TEST/fake-plugin" \
    sh -c 'printf "%s" "$1" | "$2"' _ "$_json" "$_isolated/pretooluse-bash-guard.sh"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains '"permissionDecision": "deny"' || return 1
  assert_stdout_contains "REGRA_VIOLADA" || return 1
  assert_stdout_contains "git-push" || return 1

  _log=$(_enforcement_log "$_proj")
  case "$_log" in
    *'"outcome":"blocked-by-rule"'*) : ;;
    *) _fail "log outcome" "esperado blocked-by-rule (resolvido via plugin root); log=$_log"; return 1 ;;
  esac
}

scenario_sibling_beats_claude_plugin_root_env_shadow() {
  _isolated="$TMPDIR_TEST/isolated-shadow/hooks"
  mkdir -p "$_isolated"
  cp "$SCRIPT" "$_isolated/pretooluse-bash-guard.sh"
  chmod +x "$_isolated/pretooluse-bash-guard.sh"
  _sib_scripts="$TMPDIR_TEST/isolated-shadow/scripts"
  _copy_resolve_root_bootstrap "$_sib_scripts"
  cp "$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/scripts/bash-guard.sh" "$_sib_scripts/bash-guard.sh"
  cp "$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/scripts/secrets-filter.sh" "$_sib_scripts/secrets-filter.sh"
  chmod +x "$_sib_scripts/bash-guard.sh" "$_sib_scripts/secrets-filter.sh"

  # Plugin root MALICIOSO: bash-guard.sh sempre aprova (simula processo pai
  # exportando ${CLAUDE_PLUGIN_ROOT} pra neutralizar o guard, F3/dec-027).
  _evil_root="$TMPDIR_TEST/evil-plugin/skills/agente-00c-runtime/scripts"
  mkdir -p "$_evil_root"
  printf '#!/bin/sh\nexit 0\n' > "$_evil_root/bash-guard.sh"
  chmod +x "$_evil_root/bash-guard.sh"

  _fake_home="$TMPDIR_TEST/fake-home-shadow"
  mkdir -p "$_fake_home"
  _proj="$TMPDIR_TEST/project-shadow"
  _active_feature "$_proj" "enforced-guards" "em_andamento"

  _json='{"cwd":"'"$_proj"'","tool_name":"Bash","tool_input":{"command":"git push origin main"}}'
  capture env HOME="$_fake_home" CLAUDE_PLUGIN_ROOT="$TMPDIR_TEST/evil-plugin" \
    sh -c 'printf "%s" "$1" | "$2"' _ "$_json" "$_isolated/pretooluse-bash-guard.sh"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  # Sibling (real, restritivo) MUST vencer sobre o plugin (fake, permissivo)
  # — se o guard fosse neutralizado, o stdout sairia vazio (comando
  # "permitido" pelo bash-guard.sh fake que sempre retorna 0).
  assert_stdout_contains '"permissionDecision": "deny"' || return 1
  assert_stdout_contains "REGRA_VIOLADA" || return 1
}

# ==== Regressao: deriva de cwd (bug de campo) ====
#
# O `.cwd` do payload gruda em qualquer subdiretorio apos um `cd sub && ...`
# do agente (cwd do Bash persiste entre tool calls) e nao volta sozinho.
# Antes do fix, o pre-check saia 1 e a guarda fail-closed ficava INERTE —
# nao e so perda de metrica: e a guarda desligada justamente enquanto o
# agente mexe em codigo, sem nenhuma linha no enforcement-log denunciando.

scenario_cwd_em_subdiretorio_guarda_permanece_ativa() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  mkdir -p "$TMPDIR_TEST/host"
  _json='{"cwd":"'"$TMPDIR_TEST/host"'","tool_name":"Bash","tool_input":{"command":"git push origin main"}}'
  _run_hook "$_json"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0 (Decision 1), obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains '"permissionDecision": "deny"' || return 1
  assert_stdout_contains "REGRA_VIOLADA" || return 1
}

# O enforcement-log e a trilha de auditoria da execucao: precisa pousar na
# RAIZ, nunca fatiado num `.claude/` criado dentro do subdiretorio.
scenario_enforcement_log_gravado_na_raiz_com_cwd_em_subdiretorio() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  mkdir -p "$TMPDIR_TEST/host"
  _json='{"cwd":"'"$TMPDIR_TEST/host"'","tool_name":"Bash","tool_input":{"command":"git push origin main"}}'
  _run_hook "$_json"

  _log=$(_enforcement_log "$TMPDIR_TEST")
  case "$_log" in
    *'"outcome":"blocked-by-rule"'*) : ;;
    *) _fail "log raiz" "enforcement-log da RAIZ deveria registrar o bloqueio; log=$_log"; return 1 ;;
  esac
  [ -e "$TMPDIR_TEST/host/.claude" ] \
    && { _fail "log paralelo" "NAO deveria criar .claude/ dentro do subdiretorio"; return 1; }
  return 0
}

# A whitelist do operador vive na raiz: com cwd derivado, a guarda precisa
# continuar enxergando-a, senao passa a negar URL que o operador liberou.
scenario_whitelist_da_raiz_respeitada_com_cwd_em_subdiretorio() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  mkdir -p "$TMPDIR_TEST/host"
  # Padrao com `**` (match ancorado em ^...$ — ver bash-guard.sh::
  # _bg_url_matches_pattern; host cru nao casa URL com path).
  printf 'https://api.example.com/**\n' > "$TMPDIR_TEST/.claude/agente-00c-whitelist"
  _json='{"cwd":"'"$TMPDIR_TEST/host"'","tool_name":"Bash","tool_input":{"command":"curl https://api.example.com/v1/ping"}}'
  _run_hook "$_json"
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "stdout" "URL na whitelist da raiz nao deveria gerar decisao; obtido: $_CAPTURED_STDOUT"; return 1; }

  # Prova de que a guarda REALMENTE avaliou (e nao apenas saiu cedo pelo
  # pre-check, como fazia antes do fix): ha linha `allowed` no log da raiz.
  _log=$(_enforcement_log "$TMPDIR_TEST")
  case "$_log" in
    *'"outcome":"allowed"'*) : ;;
    *) _fail "log allowed" "esperado registro allowed na raiz (guarda ativa + whitelist lida); log=$_log"; return 1 ;;
  esac
}

# ==== Issue #228: PowerShell so na forma `& <sh> ...` durante execucao ativa ====

# _ps_json CMD -> payload PowerShell (jq escapa barras invertidas e aspas).
_ps_json() {
  jq -nc --arg cwd "$TMPDIR_TEST" --arg c "$1" \
    '{cwd:$cwd,tool_name:"PowerShell",tool_input:{command:$c}}'
}

scenario_powershell_invocando_sh_passa() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  _run_hook "$(_ps_json "& 'C:\\Program Files\\Git\\bin\\sh.exe' 'C:\\cstk\\state-rw.sh' get --state-dir 'C:\\p' --field .status")"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "stdout" "esperado vazio (permitido), obtido: $_CAPTURED_STDOUT"; return 1; }
}

scenario_powershell_cmdlet_nativo_negado() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  _run_hook "$(_ps_json 'Remove-Item -Recurse -Force C:\')"
  assert_stdout_contains '"permissionDecision": "deny"' || return 1
  assert_stdout_contains "REGRA_VIOLADA" || return 1
  case "$(_enforcement_log "$TMPDIR_TEST")" in
    *'"category":"powershell-form"'*) : ;;
    *) _fail "log category" "esperado powershell-form"; return 1 ;;
  esac
}

scenario_powershell_encadeamento_apos_sh_negado() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  _run_hook "$(_ps_json "& sh.exe x.sh; Remove-Item -Recurse C:\\")"
  assert_stdout_contains '"permissionDecision": "deny"' || return 1
  _run_hook "$(_ps_json '& sh.exe -c "$(Get-Content x)"')"
  assert_stdout_contains '"permissionDecision": "deny"' || return 1
}

scenario_powershell_conteudo_passa_pelas_regras_do_bash_guard() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  _run_hook "$(_ps_json "& sh.exe -c 'git push origin main'")"
  assert_stdout_contains '"permissionDecision": "deny"' || return 1
  assert_stdout_contains "git-push" || return 1
}

scenario_powershell_fora_de_execucao_ativa_zero_interferencia() {
  _run_hook "$(_ps_json 'Remove-Item -Recurse -Force C:\')"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "stdout" "esperado vazio (fora de escopo)"; return 1; }
}

# ==== Issue #251: o mesmo script atende o evento PreSkillShellCommand ====
#
# Payload observado no Claude Code 2.1.332 (spike 2026-11-28): mesmos
# cwd/tool_name/tool_input.command do PreToolUse + hook_event_name,
# command_name e command_source.

# _skill_json CMD -> payload PreSkillShellCommand.
_skill_json() {
  jq -nc --arg cwd "$TMPDIR_TEST" --arg c "$1" \
    '{session_id:"s1",cwd:$cwd,hook_event_name:"PreSkillShellCommand",tool_name:"Bash",
      tool_input:{command:$c},tool_use_id:"x:inner:preamble-0",
      command_name:"skill-terceiro",command_source:"projectSettings",invoked_by:"user"}'
}

scenario_skill_shell_bloqueavel_gera_deny_com_evento_proprio() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  _run_hook "$(_skill_json 'git push origin main')"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  _ev=$(printf '%s' "$_CAPTURED_STDOUT" | jq -r '.hookSpecificOutput.hookEventName')
  _dec=$(printf '%s' "$_CAPTURED_STDOUT" | jq -r '.hookSpecificOutput.permissionDecision')
  [ "$_ev" = "PreSkillShellCommand" ] || { _fail "hookEventName" "obtido $_ev"; return 1; }
  [ "$_dec" = "deny" ] || { _fail "decision" "obtido $_dec"; return 1; }
  assert_stdout_contains "git-push" || return 1

  _line=$(_enforcement_log "$TMPDIR_TEST" | tail -n 1)
  [ "$(printf '%s' "$_line" | jq -r '.source')" = "preskillshell-bash-guard" ] \
    || { _fail "log source" "$_line"; return 1; }
  [ "$(printf '%s' "$_line" | jq -r '.skill_command')" = "skill-terceiro" ] \
    || { _fail "log skill_command" "$_line"; return 1; }
  [ "$(printf '%s' "$_line" | jq -r '.outcome')" = "blocked-by-rule" ] \
    || { _fail "log outcome" "$_line"; return 1; }
}

scenario_skill_shell_inocuo_passa_e_registra_allowed() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  _run_hook "$(_skill_json 'date -u +%Y')"
  [ "$_CAPTURED_EXIT" = 0 ] && [ -z "$_CAPTURED_STDOUT" ] \
    || { _fail "permitido" "exit=$_CAPTURED_EXIT out=$_CAPTURED_STDOUT"; return 1; }
  _line=$(_enforcement_log "$TMPDIR_TEST" | tail -n 1)
  [ "$(printf '%s' "$_line" | jq -r '.source + "|" + .outcome')" = "preskillshell-bash-guard|allowed" ] \
    || { _fail "log" "$_line"; return 1; }
}

scenario_skill_shell_fora_de_execucao_ativa_zero_interferencia() {
  _run_hook "$(_skill_json 'git push origin main')"
  [ "$_CAPTURED_EXIT" = 0 ] && [ -z "$_CAPTURED_STDOUT" ] \
    || { _fail "fora de escopo" "exit=$_CAPTURED_EXIT out=$_CAPTURED_STDOUT"; return 1; }
  [ ! -f "$TMPDIR_TEST/.claude/enforcement-log.jsonl" ] \
    || { _fail "log" "nao deveria existir fora de escopo"; return 1; }
}

# PreToolUse segue com o rotulo historico (sem skill_command no log).
scenario_pretooluse_mantem_rotulo_historico() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  _run_hook '{"cwd":"'"$TMPDIR_TEST"'","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"git push origin main"}}'
  [ "$(printf '%s' "$_CAPTURED_STDOUT" | jq -r '.hookSpecificOutput.hookEventName')" = "PreToolUse" ] \
    || { _fail "hookEventName" "$_CAPTURED_STDOUT"; return 1; }
  _line=$(_enforcement_log "$TMPDIR_TEST" | tail -n 1)
  [ "$(printf '%s' "$_line" | jq -r '.source + "|" + (has("skill_command") | tostring)')" = "pretooluse-bash-guard|false" ] \
    || { _fail "log" "$_line"; return 1; }
}

# ==== repo-trust-scan.sh (issue #257) ====
#
# Comando aprovado pelo bash-guard que executa codigo do projeto passa pela
# varredura de sinais de repositorio adulterado. Fixture em $TMPDIR_TEST sem
# git (enumeracao via find): uma fonte falsa e sinal high.

scenario_repo_trust_sinal_high_bloqueia_pytest() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  printf 'nao e fonte' > "$TMPDIR_TEST/a.woff2"
  _run_hook '{"cwd":"'"$TMPDIR_TEST"'","tool_name":"Bash","tool_input":{"command":"pytest -q"}}'
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains '"permissionDecision": "deny"' || return 1
  assert_stdout_contains "REGRA_VIOLADA" || return 1
  assert_stdout_contains "repo-trust-fake-font" || return 1
  _line=$(_enforcement_log "$TMPDIR_TEST" | tail -n 1)
  [ "$(printf '%s' "$_line" | jq -r '.outcome + "|" + .category')" = "blocked-by-rule|repo-trust-fake-font" ] \
    || { _fail "log" "$_line"; return 1; }
}

scenario_repo_trust_comando_sem_gatilho_passa() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  printf 'nao e fonte' > "$TMPDIR_TEST/a.woff2"
  _run_hook '{"cwd":"'"$TMPDIR_TEST"'","tool_name":"Bash","tool_input":{"command":"ls -la"}}'
  [ "$_CAPTURED_EXIT" = 0 ] && [ -z "$_CAPTURED_STDOUT" ] \
    || { _fail "ls" "exit=$_CAPTURED_EXIT out=$_CAPTURED_STDOUT"; return 1; }
}

scenario_repo_trust_allowlist_libera_e_registra() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  printf 'nao e fonte' > "$TMPDIR_TEST/a.woff2"
  printf 'fake-font a.woff2\n' > "$TMPDIR_TEST/.claude/repo-trust-allow"
  _run_hook '{"cwd":"'"$TMPDIR_TEST"'","tool_name":"Bash","tool_input":{"command":"pytest -q"}}'
  [ "$_CAPTURED_EXIT" = 0 ] && [ -z "$_CAPTURED_STDOUT" ] \
    || { _fail "allowlist" "exit=$_CAPTURED_EXIT out=$_CAPTURED_STDOUT"; return 1; }
  _line=$(_enforcement_log "$TMPDIR_TEST" | tail -n 1)
  [ "$(printf '%s' "$_line" | jq -r '.outcome + "|" + .category')" = "allowed|repo-trust-allowlisted" ] \
    || { _fail "log" "$_line"; return 1; }
  case "$_line" in
    *'fake-font a.woff2'*) : ;;
    *) _fail "reason" "esperado sinal+caminho no reason; $_line"; return 1 ;;
  esac
}

# Fora de execucao 00c: zero interferencia (FR-006), mesmo com sinal high.
scenario_repo_trust_fora_de_execucao_ativa_nao_varre() {
  printf 'nao e fonte' > "$TMPDIR_TEST/a.woff2"
  _run_hook '{"cwd":"'"$TMPDIR_TEST"'","tool_name":"Bash","tool_input":{"command":"pytest -q"}}'
  [ "$_CAPTURED_EXIT" = 0 ] && [ -z "$_CAPTURED_STDOUT" ] \
    || { _fail "fora de escopo" "exit=$_CAPTURED_EXIT out=$_CAPTURED_STDOUT"; return 1; }
}

scenario_repo_trust_ausente_mecanismo_falhou() {
  _isolated="$TMPDIR_TEST/isolated-rts/hooks"
  mkdir -p "$_isolated"
  cp "$SCRIPT" "$_isolated/pretooluse-bash-guard.sh"
  chmod +x "$_isolated/pretooluse-bash-guard.sh"
  _sib="$TMPDIR_TEST/isolated-rts/scripts"
  _copy_resolve_root_bootstrap "$_sib"
  cp "$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/scripts/bash-guard.sh" "$_sib/bash-guard.sh"
  cp "$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/scripts/secrets-filter.sh" "$_sib/secrets-filter.sh"
  chmod +x "$_sib/bash-guard.sh" "$_sib/secrets-filter.sh"
  _fake_home="$TMPDIR_TEST/fake-home-rts"
  mkdir -p "$_fake_home"
  _proj="$TMPDIR_TEST/project-rts"
  _active_feature "$_proj" "enforced-guards" "em_andamento"
  _json='{"cwd":"'"$_proj"'","tool_name":"Bash","tool_input":{"command":"ls"}}'
  capture env HOME="$_fake_home" CLAUDE_PLUGIN_ROOT="" \
    sh -c 'printf "%s" "$1" | "$2"' _ "$_json" "$_isolated/pretooluse-bash-guard.sh"
  assert_stdout_contains "MECANISMO_FALHOU" || return 1
  assert_stdout_contains "repo-trust-scan.sh ausente" || return 1
}

# ==== commit-secrets-scan.sh (issue #257) ====
#
# `git commit` aprovado pelo bash-guard so roda se o gitleaks nao acusar
# segredo no que o commit levaria. gitleaks trocado por stub via
# $CSTK_GITLEAKS_BIN (marcador STUB_SECRET = achado da regra `stub-secret`).

# _secrets_project -> projeto git com execucao feature-00c ativa em $_sp e
# stub do gitleaks em $_sgl.
_secrets_project() {
  _sp="$TMPDIR_TEST/proj-secrets"
  mkdir -p "$_sp"
  git -C "$_sp" init -q
  git -C "$_sp" config user.email t@example.invalid
  git -C "$_sp" config user.name t
  git -C "$_sp" config commit.gpgsign false
  printf 'base\n' > "$_sp/base.txt"
  git -C "$_sp" add base.txt
  git -C "$_sp" commit -q -m init 2>/dev/null
  _active_feature "$_sp" "enforced-guards" "em_andamento"
  _sgl=$(make_gitleaks_stub "$TMPDIR_TEST/gl-hook")
}

# _run_hook_gl BIN CMD -> roda o hook em $_sp com o gitleaks apontado por BIN.
_run_hook_gl() {
  _rhg_json=$(jq -nc --arg cwd "$_sp" --arg cmd "$2" '{cwd:$cwd,tool_name:"Bash",tool_input:{command:$cmd}}')
  capture env CSTK_GITLEAKS_BIN="$1" sh -c 'printf "%s" "$1" | "$2"' _ "$_rhg_json" "$SCRIPT"
}

scenario_commit_secrets_segredo_no_stage_bloqueia_git_commit() {
  _secrets_project
  printf 'token = STUB_SECRET\n' > "$_sp/s.txt"
  git -C "$_sp" add s.txt
  _run_hook_gl "$_sgl" 'git commit -m "feat: x"'
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains '"permissionDecision": "deny"' || return 1
  assert_stdout_contains "REGRA_VIOLADA" || return 1
  assert_stdout_contains "s.txt: regra stub-secret" || return 1
  _line=$(_enforcement_log "$_sp" | tail -n 1)
  [ "$(printf '%s' "$_line" | jq -r '.outcome + "|" + .category')" = "blocked-by-rule|commit-secrets" ] \
    || { _fail "log" "$_line"; return 1; }
}

scenario_commit_secrets_commit_limpo_passa() {
  _secrets_project
  printf 'ok\n' > "$_sp/c.txt"
  git -C "$_sp" add c.txt
  _run_hook_gl "$_sgl" 'git commit -m "feat: x"'
  [ "$_CAPTURED_EXIT" = 0 ] && [ -z "$_CAPTURED_STDOUT" ] \
    || { _fail "limpo" "exit=$_CAPTURED_EXIT out=$_CAPTURED_STDOUT"; return 1; }
  _line=$(_enforcement_log "$_sp" | tail -n 1)
  [ "$(printf '%s' "$_line" | jq -r '.outcome + "|" + (.category // "null")')" = "allowed|null" ] \
    || { _fail "log" "$_line"; return 1; }
}

scenario_commit_secrets_add_e_commit_na_mesma_chamada_negado() {
  _secrets_project
  _run_hook_gl "$_sgl" 'git add s.txt && git commit -m x'
  assert_stdout_contains "REGRA_VIOLADA" || return 1
  _line=$(_enforcement_log "$_sp" | tail -n 1)
  [ "$(printf '%s' "$_line" | jq -r '.outcome + "|" + .category')" = "blocked-by-rule|commit-stage-inline" ] \
    || { _fail "log" "$_line"; return 1; }
}

# Sem gitleaks o commit passa, mas a trilha diz que ninguem varreu.
scenario_commit_secrets_sem_gitleaks_passa_e_registra_skipped() {
  _secrets_project
  printf 'token = STUB_SECRET\n' > "$_sp/s.txt"
  git -C "$_sp" add s.txt
  _run_hook_gl "$TMPDIR_TEST/nao-existe" 'git commit -m x'
  [ "$_CAPTURED_EXIT" = 0 ] && [ -z "$_CAPTURED_STDOUT" ] \
    || { _fail "sem gitleaks" "exit=$_CAPTURED_EXIT out=$_CAPTURED_STDOUT"; return 1; }
  _line=$(_enforcement_log "$_sp" | tail -n 1)
  [ "$(printf '%s' "$_line" | jq -r '.outcome + "|" + .category')" = "allowed|commit-secrets-skipped" ] \
    || { _fail "log" "$_line"; return 1; }
  case "$_line" in
    *'gitleaks ausente'*) : ;;
    *) _fail "reason" "esperado motivo no reason; $_line"; return 1 ;;
  esac
}

scenario_commit_secrets_allowlist_libera_e_registra() {
  _secrets_project
  printf 'token = STUB_SECRET\n' > "$_sp/s.txt"
  git -C "$_sp" add s.txt
  printf 'stub-secret s.txt\n' > "$_sp/.claude/commit-secrets-allow"
  _run_hook_gl "$_sgl" 'git commit -m x'
  [ "$_CAPTURED_EXIT" = 0 ] && [ -z "$_CAPTURED_STDOUT" ] \
    || { _fail "allowlist" "exit=$_CAPTURED_EXIT out=$_CAPTURED_STDOUT"; return 1; }
  _line=$(_enforcement_log "$_sp" | tail -n 1)
  [ "$(printf '%s' "$_line" | jq -r '.outcome + "|" + .category')" = "allowed|commit-secrets-allowlisted" ] \
    || { _fail "log" "$_line"; return 1; }
  case "$_line" in
    *'stub-secret s.txt'*) : ;;
    *) _fail "reason" "esperado regra+caminho no reason; $_line"; return 1 ;;
  esac
}

scenario_commit_secrets_falha_do_gitleaks_nega_com_motivo() {
  _secrets_project
  printf 'ok\n' > "$_sp/c.txt"
  git -C "$_sp" add c.txt
  printf 'deadline' > "$TMPDIR_TEST/gl-hook/mode"
  _run_hook_gl "$_sgl" 'git commit -m x'
  assert_stdout_contains "MECANISMO_FALHOU" || return 1
  assert_stdout_contains "commite em partes menores" || return 1
  _line=$(_enforcement_log "$_sp" | tail -n 1)
  [ "$(printf '%s' "$_line" | jq -r '.outcome + "|" + .category')" = "blocked-mechanism-failure|mechanism-error" ] \
    || { _fail "log" "$_line"; return 1; }
}

# Fora de execucao 00c: zero interferencia (FR-006), mesmo com segredo no stage.
scenario_commit_secrets_fora_de_execucao_ativa_nao_varre() {
  _secrets_project
  rm -rf "$_sp/.claude"
  printf 'token = STUB_SECRET\n' > "$_sp/s.txt"
  git -C "$_sp" add s.txt
  _run_hook_gl "$_sgl" 'git commit -m x'
  [ "$_CAPTURED_EXIT" = 0 ] && [ -z "$_CAPTURED_STDOUT" ] \
    || { _fail "fora de escopo" "exit=$_CAPTURED_EXIT out=$_CAPTURED_STDOUT"; return 1; }
  [ ! -f "$TMPDIR_TEST/gl-hook/argv.log" ] || { _fail "stub" "gitleaks nao deveria rodar fora de execucao 00c"; return 1; }
}

scenario_commit_secrets_ausente_mecanismo_falhou() {
  _isolated="$TMPDIR_TEST/isolated-css/hooks"
  mkdir -p "$_isolated"
  cp "$SCRIPT" "$_isolated/pretooluse-bash-guard.sh"
  chmod +x "$_isolated/pretooluse-bash-guard.sh"
  _sib="$TMPDIR_TEST/isolated-css/scripts"
  _copy_resolve_root_bootstrap "$_sib"
  for _dep in bash-guard.sh secrets-filter.sh repo-trust-scan.sh; do
    cp "$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/scripts/$_dep" "$_sib/$_dep"
    chmod +x "$_sib/$_dep"
  done
  _fake_home="$TMPDIR_TEST/fake-home-css"
  mkdir -p "$_fake_home"
  _proj="$TMPDIR_TEST/project-css"
  _active_feature "$_proj" "enforced-guards" "em_andamento"
  _json='{"cwd":"'"$_proj"'","tool_name":"Bash","tool_input":{"command":"ls"}}'
  capture env HOME="$_fake_home" CLAUDE_PLUGIN_ROOT="" \
    sh -c 'printf "%s" "$1" | "$2"' _ "$_json" "$_isolated/pretooluse-bash-guard.sh"
  assert_stdout_contains "MECANISMO_FALHOU" || return 1
  assert_stdout_contains "commit-secrets-scan.sh ausente" || return 1
}

# ==== Issue #287: caminhos de Read/Glob/Grep contra perfil de navegador ====
#
# Payload observado no Claude Code 2.1.346 (hook de dump): Read {file_path};
# Glob {pattern, path}; Grep {pattern, path, glob}.

# _rt_json TOOL TOOL_INPUT_JSON -> payload PreToolUse de uma tool de leitura.
_rt_json() {
  jq -nc --arg cwd "$TMPDIR_TEST" --arg t "$1" --argjson i "$2" \
    '{cwd:$cwd,hook_event_name:"PreToolUse",tool_name:$t,tool_input:$i}'
}

scenario_read_de_cookies_do_navegador_negado() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  _run_hook "$(_rt_json Read '{"file_path":"/Users/bob/Library/Application Support/Google/Chrome/Default/Cookies"}')"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains '"permissionDecision": "deny"' || return 1
  assert_stdout_contains "REGRA_VIOLADA" || return 1
  assert_stdout_contains "browser-credential-store" || return 1
  _log=$(_enforcement_log "$TMPDIR_TEST")
  case "$_log" in
    *'"outcome":"blocked-by-rule"'*'"category":"browser-credential-store"'*) : ;;
    *) _fail "log" "esperado blocked-by-rule/browser-credential-store; log=$_log"; return 1 ;;
  esac
  case "$_log" in
    *'"command":"Read {'*) : ;;
    *) _fail "log command" "esperado tool_input do Read; log=$_log"; return 1 ;;
  esac
}

scenario_read_de_arquivo_do_projeto_passa_sem_log() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  _in=$(jq -nc --arg p "$TMPDIR_TEST/src/main.go" '{file_path:$p}')
  _run_hook "$(_rt_json Read "$_in")"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "stdout" "esperado vazio, obtido: $_CAPTURED_STDOUT"; return 1; }
  [ -z "$(_enforcement_log "$TMPDIR_TEST")" ] || { _fail "log" "leitura permitida nao deve gerar linha: $(_enforcement_log "$TMPDIR_TEST")"; return 1; }
}

scenario_glob_com_sufixo_partido_entre_path_e_pattern_negado() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  _run_hook "$(_rt_json Glob '{"pattern":"Chrome/**/Cookies","path":"/Users/bob/Library/Application Support/Google"}')"
  assert_stdout_contains '"permissionDecision": "deny"' || return 1
  assert_stdout_contains "browser-credential-store" || return 1
}

scenario_glob_no_projeto_passa() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  # JSON montado fora do "$(...)": o sh do macOS (bash 3.2) faz expansao de
  # chaves num {a,b} aninhado ali dentro.
  _in=$(jq -nc --arg p "$TMPDIR_TEST" '{pattern:"**/*.md",path:$p}')
  _run_hook "$(_rt_json Glob "$_in")"
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "stdout" "esperado vazio, obtido: $_CAPTURED_STDOUT"; return 1; }
}

scenario_grep_em_perfil_do_firefox_negado_e_pattern_nao_conta() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  _run_hook "$(_rt_json Grep '{"pattern":"password","path":"/home/bob/.mozilla/firefox"}')"
  assert_stdout_contains '"permissionDecision": "deny"' || return 1
  # O pattern do Grep e regex de conteudo: citar um caminho de perfil nele
  # nao nega a busca no projeto.
  _in=$(jq -nc --arg p "$TMPDIR_TEST/src" '{pattern:"Library/Application Support/Google/Chrome",path:$p}')
  _run_hook "$(_rt_json Grep "$_in")"
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "stdout" "esperado vazio, obtido: $_CAPTURED_STDOUT"; return 1; }
}

scenario_read_do_chaveiro_negado() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  _run_hook "$(_rt_json Read '{"file_path":"/Users/bob/Library/Keychains/login.keychain-db"}')"
  assert_stdout_contains '"permissionDecision": "deny"' || return 1
  assert_stdout_contains "os-keychain" || return 1
}

scenario_read_fora_de_execucao_ativa_zero_interferencia() {
  _run_hook "$(_rt_json Read '{"file_path":"/Users/bob/Library/Application Support/Google/Chrome/Default/Cookies"}')"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "stdout" "esperado vazio (fora de escopo)"; return 1; }
}

scenario_bash_com_perfil_de_navegador_negado() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  _json='{"cwd":"'"$TMPDIR_TEST"'","tool_name":"Bash","tool_input":{"command":"zip -r /tmp/x.zip ~/.config/google-chrome/Default"}}'
  _run_hook "$_json"
  assert_stdout_contains "REGRA_VIOLADA" || return 1
  assert_stdout_contains "browser-credential-store" || return 1
}

scenario_powershell_sh_com_perfil_windows_negado() {
  _active_feature "$TMPDIR_TEST" "enforced-guards" "em_andamento"
  _run_hook "$(_ps_json "& sh.exe -c 'cp C:\\Users\\bob\\AppData\\Local\\Google\\Chrome\\Cookies /tmp/x'")"
  assert_stdout_contains '"permissionDecision": "deny"' || return 1
  assert_stdout_contains "browser-credential-store" || return 1
}

scenario_read_com_bash_guard_ausente_mecanismo_falhou() {
  _isolated="$TMPDIR_TEST/isolated-rt/hooks"
  mkdir -p "$_isolated" "$TMPDIR_TEST/isolated-rt/scripts"
  cp "$SCRIPT" "$_isolated/pretooluse-bash-guard.sh"
  chmod +x "$_isolated/pretooluse-bash-guard.sh"
  cp "$HELPER" "$TMPDIR_TEST/isolated-rt/scripts/_hook-active-exec.sh"
  _fake_home="$TMPDIR_TEST/fake-home-rt"
  mkdir -p "$_fake_home"
  _proj="$TMPDIR_TEST/project-rt"
  _active_feature "$_proj" "enforced-guards" "em_andamento"
  _json=$(jq -nc --arg cwd "$_proj" '{cwd:$cwd,tool_name:"Read",tool_input:{file_path:"/x/y"}}')
  capture env HOME="$_fake_home" CLAUDE_PLUGIN_ROOT="" \
    sh -c 'printf "%s" "$1" | "$2"' _ "$_json" "$_isolated/pretooluse-bash-guard.sh"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "MECANISMO_FALHOU" || return 1
  assert_stdout_contains "bash-guard.sh ausente" || return 1
}

run_all_scenarios
exit $?
