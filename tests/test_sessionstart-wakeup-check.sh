#!/bin/sh
# test_sessionstart-wakeup-check.sh — hook SessionStart que avisa, numa
# sessao nova, a onda agendada de agente-00c/feature-00c que nao disparou
# (issue #253).
#
# Cobre: aviso com onda vencida (agente + feature, cwd em subdiretorio),
# silencio em resume/clear, sem state, onda no prazo, onda aberta e status
# terminal; onda aberta sem tool call recente (issue #258: aviso com
# ressalva, silencio com tool call recente, blocos separados);
# short-name fora do formato ignorado; stderr sempre vazio;
# a copia provisionada em .claude/hooks/ nunca executa runtime plantado no
# repositorio; backend SQLite.

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")" && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"

. "$TESTS_ROOT/lib/harness.sh"

RUNTIME="$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime"
HOOK="$RUNTIME/hooks/sessionstart-wakeup-check.sh"
RW="$RUNTIME/scripts/state-rw.sh"
ONDAS="$RUNTIME/scripts/state-ondas.sh"
SCHEMA_SCRIPT="$RUNTIME/scripts/state-db-schema.sh"

if ! command -v jq >/dev/null 2>&1; then
  printf '# test_sessionstart-wakeup-check.sh: jq ausente — pulando suite\n'
  exit 0
fi

# _mk_wave_state DEST AT -> state.json com uma onda fechada e o horario da
# proxima gravado em AT + 60s. Montado fora do projeto e movido para DEST:
# dentro de <projeto>/.claude/ o `start` exige os opt-ins (invariante I-2),
# irrelevante para este hook.
_mk_wave_state() {
  _mws_tmp="$TMPDIR_TEST/mws.$$"
  rm -rf "$_mws_tmp"
  "$RW" init --state-dir "$_mws_tmp" --execucao-id exec-wk --projeto-alvo-path /tmp/p --descricao "wakeup" >/dev/null 2>&1 \
    || { _fail "fixture" "init falhou"; return 1; }
  "$ONDAS" start --state-dir "$_mws_tmp" >/dev/null 2>&1 || { _fail "fixture" "start falhou"; return 1; }
  "$ONDAS" end --state-dir "$_mws_tmp" --motivo-termino etapa_concluida_avancando >/dev/null 2>&1 \
    || { _fail "fixture" "end falhou"; return 1; }
  "$ONDAS" record-schedule --state-dir "$_mws_tmp" --delay-seconds 60 --now "$2" >/dev/null 2>&1 \
    || { _fail "fixture" "record-schedule falhou"; return 1; }
  mkdir -p "$(dirname "$1")"
  mv "$_mws_tmp" "$1"
}

# _run_hook CWD SOURCE [HOOK_PATH] -> capture do hook com o payload do harness.
_run_hook() {
  _rh_payload="$TMPDIR_TEST/payload.json"
  jq -nc --arg cwd "$1" --arg src "$2" \
    '{session_id:"s", cwd:$cwd, hook_event_name:"SessionStart", source:$src}' >"$_rh_payload"
  capture sh -c 'sh "$1" < "$2"' _ "${3:-$HOOK}" "$_rh_payload"
}

_proj() {
  _p="$TMPDIR_TEST/proj"
  mkdir -p "$_p/.git" "$_p/sub/dir"
  printf '%s' "$_p"
}

scenario_onda_vencida_avisa_agente_e_feature() {
  _p=$(_proj)
  _mk_wave_state "$_p/.claude/agente-00c-state" 2020-01-01T00:00:00Z || return 1
  _mk_wave_state "$_p/.claude/feature-00c-state/minha-feat" 2020-01-01T00:00:00Z || return 1
  _run_hook "$_p/sub/dir" startup
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "obtido $_CAPTURED_EXIT"; return 1; }
  [ -z "$_CAPTURED_STDERR" ] || { _fail "stderr" "esperado vazio: $_CAPTURED_STDERR"; return 1; }
  _sys=$(printf '%s' "$_CAPTURED_STDOUT" | jq -r '.systemMessage') \
    || { _fail "json" "stdout nao e JSON: $_CAPTURED_STDOUT"; return 1; }
  _ev=$(printf '%s' "$_CAPTURED_STDOUT" | jq -r '.hookSpecificOutput.hookEventName')
  _ctx=$(printf '%s' "$_CAPTURED_STDOUT" | jq -r '.hookSpecificOutput.additionalContext')
  [ "$_ev" = "SessionStart" ] || { _fail "hookEventName" "obtido $_ev"; return 1; }
  case "$_sys" in
    *"agente-00c: onda prevista para 2020-01-01T00:01:00Z"*"/agente-00c-resume"*) ;;
    *) _fail "aviso agente" "$_sys"; return 1 ;;
  esac
  case "$_sys" in
    *"feature-00c minha-feat:"*"/feature-00c-resume minha-feat"*) ;;
    *) _fail "aviso feature" "$_sys"; return 1 ;;
  esac
  case "$_sys" in *"claude --resume"*) ;; *) _fail "orientacao" "$_sys"; return 1 ;; esac
  case "$_ctx" in *"NAO retome"*) ;; *) _fail "instrucao ao modelo" "$_ctx"; return 1 ;; esac
}

scenario_resume_e_clear_ficam_em_silencio() {
  _p=$(_proj)
  _mk_wave_state "$_p/.claude/agente-00c-state" 2020-01-01T00:00:00Z || return 1
  for _src in resume clear compact fork ""; do
    _run_hook "$_p" "$_src"
    [ "$_CAPTURED_EXIT" = 0 ] && [ -z "$_CAPTURED_STDOUT" ] && [ -z "$_CAPTURED_STDERR" ] \
      || { _fail "source=$_src" "out='$_CAPTURED_STDOUT' err='$_CAPTURED_STDERR'"; return 1; }
  done
}

scenario_sem_state_sai_mudo() {
  _p=$(_proj)
  _run_hook "$_p" startup
  [ "$_CAPTURED_EXIT" = 0 ] && [ -z "$_CAPTURED_STDOUT" ] && [ -z "$_CAPTURED_STDERR" ] \
    || { _fail "sem state" "out='$_CAPTURED_STDOUT' err='$_CAPTURED_STDERR'"; return 1; }
}

scenario_onda_no_prazo_aberta_e_terminal_nao_avisam() {
  _p=$(_proj)
  _mk_wave_state "$_p/.claude/feature-00c-state/futura" 2099-01-01T00:00:00Z || return 1
  _mk_wave_state "$_p/.claude/feature-00c-state/aberta" 2020-01-01T00:00:00Z || return 1
  "$ONDAS" start --state-dir "$_p/.claude/feature-00c-state/aberta" >/dev/null 2>&1 \
    || { _fail "fixture" "reabrir onda falhou"; return 1; }
  _mk_wave_state "$_p/.claude/feature-00c-state/terminal" 2020-01-01T00:00:00Z || return 1
  "$RW" set --state-dir "$_p/.claude/feature-00c-state/terminal" \
    --field '.execution.status' --value '"aguardando_humano"' >/dev/null 2>&1 \
    || { _fail "fixture" "set status falhou"; return 1; }
  _run_hook "$_p" startup
  [ "$_CAPTURED_EXIT" = 0 ] && [ -z "$_CAPTURED_STDOUT" ] \
    || { _fail "sem aviso esperado" "out='$_CAPTURED_STDOUT'"; return 1; }
}

# _mk_open_wave DEST TICK_ISO -> state.json com uma onda ABERTA e a ultima
# tool call registrada em TICK_ISO no sidecar do hook de tick. Montado fora
# do projeto e movido, como _mk_wave_state.
_mk_open_wave() {
  _mow_tmp="$TMPDIR_TEST/mow.$$"
  rm -rf "$_mow_tmp"
  "$RW" init --state-dir "$_mow_tmp" --execucao-id exec-open --projeto-alvo-path /tmp/p --descricao "aberta" >/dev/null 2>&1 \
    || { _fail "fixture" "init falhou"; return 1; }
  "$ONDAS" start --state-dir "$_mow_tmp" >/dev/null 2>&1 || { _fail "fixture" "start falhou"; return 1; }
  printf '%s\n' "$2" > "$_mow_tmp/tool-call-ticks.log"
  mkdir -p "$(dirname "$1")"
  mv "$_mow_tmp" "$1"
}

# Issue #258: terminal fechado no meio da onda deixa a onda aberta e sem
# agendamento a vencer; o sinal disponivel e a ultima tool call registrada.
scenario_onda_aberta_parada_avisa_com_ressalva() {
  _p=$(_proj)
  _mk_open_wave "$_p/.claude/agente-00c-state" 2020-01-01T00:00:00Z || return 1
  _mk_open_wave "$_p/.claude/feature-00c-state/parada" 2020-01-01T00:00:00Z || return 1
  _run_hook "$_p" startup
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "obtido $_CAPTURED_EXIT"; return 1; }
  [ -z "$_CAPTURED_STDERR" ] || { _fail "stderr" "esperado vazio: $_CAPTURED_STDERR"; return 1; }
  _sys=$(printf '%s' "$_CAPTURED_STDOUT" | jq -r '.systemMessage') \
    || { _fail "json" "stdout nao e JSON: $_CAPTURED_STDOUT"; return 1; }
  _ctx=$(printf '%s' "$_CAPTURED_STDOUT" | jq -r '.hookSpecificOutput.additionalContext')
  case "$_sys" in
    *"agente-00c: onda aberta, ultima tool call em 2020-01-01T00:00:00Z"*"/agente-00c-resume"*) ;;
    *) _fail "aviso agente" "$_sys"; return 1 ;;
  esac
  case "$_sys" in
    *"feature-00c parada: onda aberta"*"/feature-00c-resume parada"*) ;;
    *) _fail "aviso feature" "$_sys"; return 1 ;;
  esac
  # o aviso nao afirma que a onda morreu
  case "$_sys" in *"pode ter sido encerrada"*"comando longo em background"*) ;; *) _fail "ressalva" "$_sys"; return 1 ;; esac
  case "$_sys" in *"onda agendada que nao disparou"*) _fail "bloco de agendamento indevido" "$_sys"; return 1 ;; esac
  case "$_ctx" in *"NAO retome"*) ;; *) _fail "instrucao ao modelo" "$_ctx"; return 1 ;; esac
}

scenario_onda_aberta_com_tool_call_recente_nao_avisa() {
  _p=$(_proj)
  _mk_open_wave "$_p/.claude/feature-00c-state/viva" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" || return 1
  _run_hook "$_p" startup
  [ "$_CAPTURED_EXIT" = 0 ] && [ -z "$_CAPTURED_STDOUT" ] \
    || { _fail "sem aviso esperado" "out='$_CAPTURED_STDOUT'"; return 1; }
}

scenario_agendada_vencida_e_aberta_parada_saem_em_blocos_separados() {
  _p=$(_proj)
  _mk_wave_state "$_p/.claude/feature-00c-state/vencida" 2020-01-01T00:00:00Z || return 1
  _mk_open_wave "$_p/.claude/feature-00c-state/parada" 2020-01-01T00:00:00Z || return 1
  _run_hook "$_p" startup
  _sys=$(printf '%s' "$_CAPTURED_STDOUT" | jq -r '.systemMessage') \
    || { _fail "json" "stdout nao e JSON: $_CAPTURED_STDOUT"; return 1; }
  case "$_sys" in
    *"onda agendada que nao disparou"*"feature-00c vencida: onda prevista"*"onda aberta sem tool call recente"*"feature-00c parada: onda aberta"*) ;;
    *) _fail "dois blocos" "$_sys"; return 1 ;;
  esac
}

scenario_short_name_fora_do_formato_e_ignorado() {
  _p=$(_proj)
  _mk_wave_state "$_p/.claude/feature-00c-state/Bad Name" 2020-01-01T00:00:00Z || return 1
  _run_hook "$_p" startup
  [ "$_CAPTURED_EXIT" = 0 ] && [ -z "$_CAPTURED_STDOUT" ] \
    || { _fail "short-name invalido entrou no aviso" "out='$_CAPTURED_STDOUT'"; return 1; }
}

# A copia provisionada fica em <projeto>/.claude/hooks/: o "sibling"
# ../scripts/ ali e conteudo do repositorio. Sem runtime no plugin nem no
# HOME, o hook sai mudo em vez de executar o state-ondas.sh plantado.
scenario_copia_provisionada_nao_executa_runtime_do_repo() {
  _p=$(_proj)
  _mk_wave_state "$_p/.claude/agente-00c-state" 2020-01-01T00:00:00Z || return 1
  mkdir -p "$_p/.claude/hooks" "$_p/.claude/scripts"
  cp "$HOOK" "$_p/.claude/hooks/sessionstart-wakeup-check.sh"
  _marker="$TMPDIR_TEST/planted-ran"
  printf '#!/bin/sh\ntouch "%s"\necho "missed (scheduled-for=2020-01-01T00:00:00Z overdue-seconds=60)"\n' "$_marker" \
    >"$_p/.claude/scripts/state-ondas.sh"
  _home="$TMPDIR_TEST/empty-home"
  mkdir -p "$_home"
  _payload="$TMPDIR_TEST/payload-planted.json"
  jq -nc --arg cwd "$_p" '{cwd:$cwd, source:"startup"}' >"$_payload"
  capture env -u CLAUDE_PLUGIN_ROOT HOME="$_home" sh -c 'sh "$1" < "$2"' _ "$_p/.claude/hooks/sessionstart-wakeup-check.sh" "$_payload"
  [ ! -e "$_marker" ] || { _fail "runtime plantado executado" "$_marker existe"; return 1; }
  [ "$_CAPTURED_EXIT" = 0 ] && [ -z "$_CAPTURED_STDOUT" ] \
    || { _fail "esperado mudo" "out='$_CAPTURED_STDOUT'"; return 1; }
}

# A mesma copia provisionada acha o runtime pela instalacao classica.
scenario_copia_provisionada_usa_runtime_do_home() {
  _p=$(_proj)
  _mk_wave_state "$_p/.claude/agente-00c-state" 2020-01-01T00:00:00Z || return 1
  mkdir -p "$_p/.claude/hooks"
  cp "$HOOK" "$_p/.claude/hooks/sessionstart-wakeup-check.sh"
  _home="$TMPDIR_TEST/home-classic"
  mkdir -p "$_home/.claude/skills"
  ln -s "$RUNTIME" "$_home/.claude/skills/agente-00c-runtime"
  _payload="$TMPDIR_TEST/payload-home.json"
  jq -nc --arg cwd "$_p" '{cwd:$cwd, source:"startup"}' >"$_payload"
  capture env -u CLAUDE_PLUGIN_ROOT HOME="$_home" sh -c 'sh "$1" < "$2"' _ "$_p/.claude/hooks/sessionstart-wakeup-check.sh" "$_payload"
  case "$_CAPTURED_STDOUT" in
    *"/agente-00c-resume"*) ;;
    *) _fail "aviso via runtime do HOME" "out='$_CAPTURED_STDOUT' err='$_CAPTURED_STDERR'"; return 1 ;;
  esac
}

scenario_sqlite_onda_vencida_avisa() {
  command -v sqlite3 >/dev/null 2>&1 || return 0
  _p=$(_proj)
  _sd="$_p/.claude/feature-00c-state/feat-db"
  # Montado fora do projeto (start/end dentro de <projeto>/.claude exigem
  # os opt-ins, invariante I-2) e movido para o lugar.
  _sq_tmp="$TMPDIR_TEST/sq-tmp"
  mkdir -p "$_sq_tmp" "$(dirname "$_sd")"
  "$SCHEMA_SCRIPT" create --db "$_sq_tmp/state.db" >/dev/null 2>&1 || { _fail "schema" "create falhou"; return 1; }
  sqlite3 "$_sq_tmp/state.db" "
    PRAGMA foreign_keys=ON;
    INSERT INTO execution (id,schema_version,target_project_path,target_project_description,status,started_at,current_stage,next_instruction,external_urls_whitelist,circular_movement_history,initial_key_aspects,atomic_commit_enabled)
    VALUES ('exec-1','1.0.0','/tmp/p','desc','em_andamento','2020-01-01T00:00:00Z','plan','x','[]','[]','[]',0);
  " || { _fail "seed" "insert falhou"; return 1; }
  "$ONDAS" start --state-dir "$_sq_tmp" >/dev/null 2>&1 || { _fail "fixture" "start falhou"; return 1; }
  "$ONDAS" end --state-dir "$_sq_tmp" --motivo-termino etapa_concluida_avancando >/dev/null 2>&1 \
    || { _fail "fixture" "end falhou"; return 1; }
  "$ONDAS" record-schedule --state-dir "$_sq_tmp" --delay-seconds 60 --now 2020-01-01T00:00:00Z >/dev/null 2>&1 \
    || { _fail "fixture" "record-schedule falhou"; return 1; }
  mv "$_sq_tmp" "$_sd"
  _run_hook "$_p" startup
  case "$_CAPTURED_STDOUT" in
    *"feature-00c feat-db:"*"/feature-00c-resume feat-db"*) ;;
    *) _fail "aviso sqlite" "out='$_CAPTURED_STDOUT' err='$_CAPTURED_STDERR'"; return 1 ;;
  esac
}

run_all_scenarios "$0"
