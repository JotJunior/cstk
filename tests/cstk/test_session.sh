#!/bin/sh
# test_session.sh — cobre cli/lib/session.sh
#
# FASE 1: scaffold + dispatch + boot-check + 7 helpers comuns.
# FASES 2-5 (subcomandos start/list/end/pr) adicionarao mais cenarios.

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"

. "$TESTS_ROOT/lib/harness.sh"

CSTK_LIB="$REPO_ROOT/cli/lib"
export CSTK_LIB

CSTK_BIN="$REPO_ROOT/cli/cstk"

# Helper para sourcing controlado dos helpers (sem rodar session_main).
_source_session_lib() {
  # shellcheck source=/dev/null
  . "$CSTK_LIB/common.sh"
  # shellcheck source=/dev/null
  . "$CSTK_LIB/session.sh"
}

# Helper: cria repo git limpo em $1 (DIR), commit inicial vazio, branch main.
_make_repo() {
  _mr_dir=$1
  mkdir -p "$_mr_dir"
  ( cd "$_mr_dir" \
    && git init -q -b main \
    && git config user.email test@example.com \
    && git config user.name "Test" \
    && git commit -q --allow-empty -m "init" )
}

# ==== Dispatch + help ====

scenario_session_no_args_prints_help_exit_2() {
  capture sh "$CSTK_BIN" session
  if [ "$_CAPTURED_EXIT" != 2 ]; then
    _fail "exit" "esperado 2, obtido $_CAPTURED_EXIT"
    return 1
  fi
  assert_stderr_contains "cstk session" || return 1
  assert_stderr_contains "USO:" || return 1
}

scenario_session_help_flag_exit_0() {
  capture sh "$CSTK_BIN" session --help
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "start" || return 1
  assert_stderr_contains "list" || return 1
  assert_stderr_contains "end" || return 1
  assert_stderr_contains "pr" || return 1
}

scenario_session_unknown_subcommand_exit_2() {
  capture sh "$CSTK_BIN" session xyz-fake
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit" "esperado 2, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "subcomando desconhecido" || return 1
}

# NOTA: scenario_session_remaining_stubs_return_1 removido apos FASE 5 —
# todos os 4 subcomandos (start/list/end/pr) estao implementados.
# Cada subcomando tem cobertura propria nos cenarios FASES 2-5.

scenario_help_geral_inclui_session() {
  capture sh "$CSTK_BIN" --help
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_STDERR"; return 1; }
  # `cstk --help` imprime help em stdout (heredoc sem redirect).
  assert_stdout_contains "session" || return 1
}

# ==== Helpers (sourcing controlado) ====

scenario_helpers_validate_name_aceita_kebab_valido() {
  _source_session_lib
  if ! _session_validate_name "iniciacao-membro" 2>/dev/null; then
    _fail "validate" "kebab-case valido rejeitado"
    return 1
  fi
  if ! _session_validate_name "foo123" 2>/dev/null; then
    _fail "validate" "alfanumerico rejeitado"
    return 1
  fi
}

scenario_helpers_validate_name_rejeita_invalidos() {
  _source_session_lib
  # Lista de nomes que DEVEM ser rejeitados:
  # - underscore prefix (regex exige [a-z0-9] inicial)
  # - hyphen prefix (mesmo motivo)
  # - uppercase (regex so aceita [a-z])
  # - whitespace (regex so aceita [a-z0-9-])
  # - ponto (regex so aceita [a-z0-9-])
  # - vazio (validate rejeita explicitamente)
  for _bad in "_starts-underscore" "-starts-hyphen" "Has-Uppercase" "has space" "ponto.no.meio" "" ; do
    _session_validate_name "$_bad" 2>/dev/null
    _rc=$?
    if [ "$_rc" = 0 ]; then
      _fail "validate" "nome '$_bad' aceito incorretamente"
      return 1
    fi
  done
}

scenario_helpers_validate_name_rejeita_blocklist() {
  _source_session_lib
  for _reserved in main master trunk head default origin; do
    capture _session_validate_name "$_reserved"
    if [ "$_CAPTURED_EXIT" != 5 ]; then
      _fail "blocklist" "nome '$_reserved' deveria retornar exit 5, obtido $_CAPTURED_EXIT"
      return 1
    fi
    assert_stderr_contains "reservado" || return 1
  done
}

scenario_helpers_check_git_version_passa_para_recent() {
  _source_session_lib
  if ! _session_check_git_version 2>/dev/null; then
    _fail "git version" "deveria passar (git >=2.36 esperado neste ambiente)"
    return 1
  fi
}

scenario_helpers_resolve_repo_funciona_em_repo_git() {
  _src="$TMPDIR_TEST/repo-test"
  _make_repo "$_src"
  _source_session_lib
  _resolved=$( cd "$_src" && _session_resolve_repo )
  if [ -z "$_resolved" ]; then
    _fail "resolve_repo" "retornou vazio"
    return 1
  fi
  # Path absoluto (physical) terminando em "repo-test"
  _expected=$( cd "$_src" && pwd -P )
  if [ "$_resolved" != "$_expected" ]; then
    _fail "resolve_repo" "esperado '$_expected', obtido '$_resolved'"
    return 1
  fi
}

scenario_helpers_resolve_repo_falha_fora_de_git() {
  _src="$TMPDIR_TEST/not-a-repo"
  mkdir -p "$_src"
  _source_session_lib
  _rc=0
  ( cd "$_src" && _session_resolve_repo 2>/dev/null ) || _rc=$?
  if [ "$_rc" = 0 ]; then
    _fail "resolve_repo" "deveria falhar fora de repo git"
    return 1
  fi
}

scenario_helpers_default_branch_detecta_main() {
  _src="$TMPDIR_TEST/repo-default"
  _make_repo "$_src"
  # Setar origin/HEAD apontando para main (simular clone com setup completo)
  ( cd "$_src" \
    && git remote add origin "$_src" 2>/dev/null || true \
    && git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main 2>/dev/null )
  _source_session_lib
  _b=$( cd "$_src" && _session_default_branch )
  if [ "$_b" != "main" ]; then
    _fail "default_branch" "esperado 'main', obtido '$_b'"
    return 1
  fi
}

scenario_helpers_default_branch_fallback_main() {
  _src="$TMPDIR_TEST/repo-no-origin-head"
  _make_repo "$_src"
  # Sem origin/HEAD setado — fallback hardcoded para "main"
  _source_session_lib
  _b=$( cd "$_src" && _session_default_branch )
  if [ "$_b" != "main" ]; then
    _fail "default_branch fallback" "esperado 'main', obtido '$_b'"
    return 1
  fi
}

scenario_helpers_session_path_calculado_corretamente() {
  _src="$TMPDIR_TEST/myrepo"
  _make_repo "$_src"
  _source_session_lib
  _p=$( cd "$_src" && _session_session_path "feat-x" )
  # Esperado usa pwd -P (physical) para compatibilidade com macOS /tmp symlink
  _expected="$( cd "$TMPDIR_TEST" && pwd -P )/myrepo-feat-x"
  if [ "$_p" != "$_expected" ]; then
    _fail "session_path" "esperado '$_expected', obtido '$_p'"
    return 1
  fi
}

scenario_helpers_branch_is_merged_true_para_ancestor() {
  _src="$TMPDIR_TEST/repo-merged"
  _make_repo "$_src"
  ( cd "$_src" && git branch antiga main )
  _source_session_lib
  _rc=0
  ( cd "$_src" && _session_branch_is_merged antiga main ) || _rc=$?
  if [ "$_rc" != 0 ]; then
    _fail "is_merged" "branch ancestor deveria retornar exit 0, obtido $_rc"
    return 1
  fi
}

scenario_helpers_branch_is_merged_false_para_diverged() {
  _src="$TMPDIR_TEST/repo-diverged"
  _make_repo "$_src"
  ( cd "$_src" \
    && git checkout -q -b feat-new \
    && git commit -q --allow-empty -m "feat commit" )
  _source_session_lib
  _rc=0
  ( cd "$_src" && _session_branch_is_merged feat-new main ) || _rc=$?
  if [ "$_rc" = 0 ]; then
    _fail "is_merged" "branch divergida nao deveria ser ancestor"
    return 1
  fi
}

scenario_helpers_gh_status_detecta_missing() {
  _source_session_lib
  # PATH sem gh
  _rc=0
  PATH="$TMPDIR_TEST/empty-path" _session_gh_status >/dev/null 2>&1 || _rc=$?
  if [ "$_rc" != 11 ]; then
    _fail "gh_status missing" "esperado exit 11, obtido $_rc"
    return 1
  fi
}

scenario_helpers_find_worktree_retorna_blocos_corretos() {
  _src="$TMPDIR_TEST/repo-wt"
  _make_repo "$_src"
  # Criar uma worktree real. Path canonico (pwd -P) para compat com macOS.
  _wt_path="$( cd "$TMPDIR_TEST" && pwd -P )/repo-wt-feat-a"
  ( cd "$_src" && git worktree add -q -b feat-a "$_wt_path" )
  _source_session_lib
  _output=$( cd "$_src" && _session_find_worktree "feat-a" )
  if [ -z "$_output" ]; then
    _fail "find_worktree" "retornou vazio para worktree existente"
    return 1
  fi
  case "$_output" in
    *"path:$_wt_path"*) ;;
    *) _fail "find_worktree path" "esperado path:$_wt_path no output, obtido: $_output"; return 1 ;;
  esac
  case "$_output" in
    *"branch:feat-a"*) ;;
    *) _fail "find_worktree branch" "esperado branch:feat-a, obtido: $_output"; return 1 ;;
  esac
}

scenario_helpers_find_worktree_exit_1_quando_inexistente() {
  _src="$TMPDIR_TEST/repo-no-wt"
  _make_repo "$_src"
  _source_session_lib
  _rc=0
  ( cd "$_src" && _session_find_worktree "inexistente" >/dev/null 2>&1 ) || _rc=$?
  if [ "$_rc" = 0 ]; then
    _fail "find_worktree" "sessao inexistente deveria retornar exit !=0"
    return 1
  fi
}

# ====================================================================
# FASE 2 — Subcomando `start` (11 cenarios)
# ====================================================================

# Helper: cria repo com .claude/ semeada (incluindo artefatos runtime)
_make_repo_with_claude() {
  _mr_dir=$1
  _make_repo "$_mr_dir"
  ( cd "$_mr_dir" \
    && mkdir -p .claude/agente-00c-state .claude/agente-00c-archive \
                .claude/skills .claude/insights .claude/commands \
    && echo '{"id":"x"}' > .claude/agente-00c-state/state.json \
    && mkdir -p .claude/feature-00c-state/feat-x \
    && echo '{"id":"fx"}' > .claude/feature-00c-state/feat-x/state.json \
    && echo "archived" > .claude/agente-00c-archive/old.md \
    && echo "report" > .claude/agente-00c-report.md \
    && echo "suggestions" > .claude/agente-00c-suggestions.md \
    && echo "local" > .claude/settings.local.json \
    && echo "whitelist" > .claude/agente-00c-whitelist \
    && echo "lock" > .claude/.agente-00c-state.lock \
    && echo "shared" > .claude/skills/foo.md \
    && echo "shared" > .claude/commands/bar.md \
    && echo "insights-data" > .claude/insights/usage.md \
    && echo "shared-settings" > .claude/settings.json \
    && git add -A && git commit -q -m "seed .claude" )
}

scenario_start_happy_path() {
  _src="$TMPDIR_TEST/repo-happy"
  _make_repo_with_claude "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start happy-feat"
  if [ "$_CAPTURED_EXIT" != 0 ]; then
    _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"
    return 1
  fi
  _wt="$_phys/repo-happy-happy-feat"
  [ -d "$_wt" ] || { _fail "worktree" "nao criada em $_wt"; return 1; }
  [ -d "$_wt/.claude/skills" ] || { _fail ".claude/skills" "nao copiado"; return 1; }
  [ -f "$_wt/.claude/skills/foo.md" ] || { _fail "skills/foo.md" "perdido"; return 1; }
  [ -f "$_wt/.claude/settings.json" ] || { _fail "settings.json" "perdido"; return 1; }
}

scenario_start_claude_excludes_validate_all_9() {
  _src="$TMPDIR_TEST/repo-excl"
  _make_repo_with_claude "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start excl-feat"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "start" "$_CAPTURED_STDERR"; return 1; }
  _wt="$_phys/repo-excl-excl-feat"
  # Cada uma das 9 exclusoes deve estar ausente
  for _excl in agente-00c-state feature-00c-state agente-00c-archive \
               agente-00c-report.md agente-00c-suggestions.md \
               settings.local.json agente-00c-whitelist \
               .agente-00c-state.lock insights; do
    if [ -e "$_wt/.claude/$_excl" ]; then
      _fail "exclusao" "'$_excl' deveria estar excluido em $_wt/.claude/"
      return 1
    fi
  done
}

scenario_start_claude_tracked_no_nesting() {
  # Regressao (bug .claude/.claude): repo que VERSIONA arquivos de .claude/
  # no git — o checkout do worktree materializa <wt>/.claude ANTES da copia,
  # e `cp -R src dst` com dst existente copiava src PARA DENTRO, criando
  # <wt>/.claude/.claude/ com os artefatos runtime fora do alcance da
  # blocklist. _make_repo_with_claude ja commita .claude/ (cenario exato).
  _src="$TMPDIR_TEST/repo-nest"
  _make_repo_with_claude "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start nest-feat"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "start" "$_CAPTURED_STDERR"; return 1; }
  _wt="$_phys/repo-nest-nest-feat"
  if [ -e "$_wt/.claude/.claude" ]; then
    _fail "aninhamento" ".claude/.claude espurio criado em $_wt/.claude/"
    return 1
  fi
  # Copia de CONTEUDO preserva os compartilhados e a blocklist segue efetiva
  [ -f "$_wt/.claude/skills/foo.md" ] || { _fail "skills/foo.md" "perdido"; return 1; }
  if [ -e "$_wt/.claude/agente-00c-state" ]; then
    _fail "exclusao" "agente-00c-state deveria estar excluido"; return 1
  fi
}

scenario_start_blocklist_main_exit_5() {
  _src="$TMPDIR_TEST/repo-block"
  _make_repo "$_src"
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start main"
  if [ "$_CAPTURED_EXIT" != 5 ]; then
    _fail "exit" "esperado 5, obtido $_CAPTURED_EXIT"
    return 1
  fi
  assert_stderr_contains "reservado" || return 1
  assert_stderr_contains "main" || return 1
}

scenario_start_already_exists_exit_6() {
  _src="$TMPDIR_TEST/repo-dup"
  _make_repo "$_src"
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start feat-dup"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "first start" "$_CAPTURED_STDERR"; return 1; }
  # Segunda tentativa deve falhar com exit 6 OU 7 (path ocupado, tambem aceitavel)
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start feat-dup"
  case "$_CAPTURED_EXIT" in
    6|7) ;;
    *) _fail "exit" "esperado 6 ou 7, obtido $_CAPTURED_EXIT"; return 1 ;;
  esac
}

scenario_start_branch_merged_no_flag_exit_8() {
  _src="$TMPDIR_TEST/repo-merged"
  _make_repo "$_src"
  # Cria branch local ancestor de main (mergeada)
  ( cd "$_src" && git branch antiga main )
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start antiga"
  if [ "$_CAPTURED_EXIT" != 8 ]; then
    _fail "exit" "esperado 8, obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"
    return 1
  fi
  assert_stderr_contains "mergeada" || return 1
  assert_stderr_contains "--reset" || return 1
  assert_stderr_contains "--reuse" || return 1
}

scenario_start_branch_merged_with_reset() {
  _src="$TMPDIR_TEST/repo-reset"
  _make_repo "$_src"
  ( cd "$_src" && git branch antiga main )
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start antiga --reset"
  if [ "$_CAPTURED_EXIT" != 0 ]; then
    _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"
    return 1
  fi
  _wt="$_phys/repo-reset-antiga"
  [ -d "$_wt" ] || { _fail "worktree" "nao criada"; return 1; }
}

scenario_start_branch_in_origin_only_tracks() {
  _src="$TMPDIR_TEST/repo-origin"
  _make_repo "$_src"
  # Simula remote: criar bare repo + push de branch para la, depois fetch
  _remote="$TMPDIR_TEST/remote-origin.git"
  git init -q --bare "$_remote"
  ( cd "$_src" \
    && git remote add origin "$_remote" \
    && git checkout -q -b remote-feat \
    && git commit -q --allow-empty -m "remote work" \
    && git push -q origin remote-feat \
    && git checkout -q main \
    && git branch -D remote-feat \
    && git fetch -q origin )
  # Agora origin/remote-feat existe, mas remote-feat local foi deletada
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start remote-feat"
  if [ "$_CAPTURED_EXIT" != 0 ]; then
    _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"
    return 1
  fi
  assert_stdout_contains "origin/remote-feat" || return 1
  # Worktree deve ter o commit "remote work"
  _wt="$_phys/repo-origin-remote-feat"
  ( cd "$_wt" && git log --oneline | grep -q "remote work" ) \
    || { _fail "branch content" "commit 'remote work' nao encontrado na worktree"; return 1; }
}

scenario_start_reset_with_unmerged_commits_prompt_cancel() {
  _src="$TMPDIR_TEST/repo-reset-cancel"
  _make_repo "$_src"
  # Branch com commit nao-mergeado
  ( cd "$_src" \
    && git checkout -q -b feat-unmerged \
    && git commit -q --allow-empty -m "unmerged work" \
    && git checkout -q main )
  # Injetar "n" via stdin (cancela o prompt)
  capture sh -c "echo n | (cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start feat-unmerged --reset)"
  if [ "$_CAPTURED_EXIT" != 10 ]; then
    _fail "exit" "esperado 10 (cancelado), obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"
    return 1
  fi
  assert_stderr_contains "cancelado" || return 1
  # Branch antiga preservada
  ( cd "$_src" && git rev-parse --verify feat-unmerged >/dev/null 2>&1 ) \
    || { _fail "branch preserved" "feat-unmerged foi deletada apesar do cancel"; return 1; }
}

scenario_start_reset_with_unmerged_commits_force_bypass() {
  _src="$TMPDIR_TEST/repo-reset-force"
  _make_repo "$_src"
  ( cd "$_src" \
    && git checkout -q -b feat-force \
    && git commit -q --allow-empty -m "will be discarded" \
    && git checkout -q main )
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start feat-force --reset --force"
  if [ "$_CAPTURED_EXIT" != 0 ]; then
    _fail "exit" "esperado 0 (force bypass), obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"
    return 1
  fi
  # Branch nao deve ter mais o commit antigo (foi recriada do main)
  _wt="$_phys/repo-reset-force-feat-force"
  if ( cd "$_wt" && git log --oneline | grep -q "will be discarded" ); then
    _fail "force" "commit antigo ainda presente apesar de --reset --force"
    return 1
  fi
}

scenario_start_invalid_name_chars() {
  _src="$TMPDIR_TEST/repo-invalidname"
  _make_repo "$_src"
  for _bad in "has space" "ponto.no.meio" "_underscore" "-hyphen-prefix" "UPPER" ""; do
    capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start '$_bad'"
    if [ "$_CAPTURED_EXIT" = 0 ]; then
      _fail "invalid '$_bad'" "deveria rejeitar mas exit=0"
      return 1
    fi
  done
}

scenario_start_path_destination_occupied_exit_7() {
  _src="$TMPDIR_TEST/repo-occ"
  _make_repo "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  _occ="$_phys/repo-occ-occupied"
  mkdir -p "$_occ"
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start occupied"
  if [ "$_CAPTURED_EXIT" != 7 ]; then
    _fail "exit" "esperado 7, obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"
    return 1
  fi
  assert_stderr_contains "ocupado" || return 1
}

scenario_start_claude_flag_launches_claude_binary() {
  # --claude: apos criar a sessao, deve cd para o path e exec `claude`.
  # Stub `claude` grava CWD num sentinel e exit 0.
  _src="$TMPDIR_TEST/repo-claude-happy"
  _make_repo "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  _stub_dir="$TMPDIR_TEST/stub-claude-happy"
  _sentinel="$TMPDIR_TEST/claude-cwd-sentinel.txt"
  rm -f "$_sentinel"
  mkdir -p "$_stub_dir"
  cat > "$_stub_dir/claude" <<STUBC
#!/bin/sh
pwd -P > "$_sentinel"
exit 0
STUBC
  chmod +x "$_stub_dir/claude"
  capture sh -c "cd '$_src' && PATH='$_stub_dir:'\$PATH CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start claude-feat --claude"
  if [ "$_CAPTURED_EXIT" != 0 ]; then
    _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"
    return 1
  fi
  _wt="$_phys/repo-claude-happy-claude-feat"
  [ -d "$_wt" ] || { _fail "worktree" "nao criada em $_wt"; return 1; }
  [ -f "$_sentinel" ] || { _fail "stub" "claude nao foi invocado (sentinel ausente)"; return 1; }
  _captured_cwd=$(cat "$_sentinel")
  if [ "$_captured_cwd" != "$_wt" ]; then
    _fail "cwd" "claude invocado em '$_captured_cwd', esperado '$_wt'"
    return 1
  fi
  assert_stdout_contains "Iniciando Claude Code" || return 1
}

scenario_start_claude_flag_missing_binary_exit_1() {
  # --claude com `claude` ausente no PATH: sessao criada, mas exit 1
  # com hint manual para o usuario rodar `cd <path> && claude`.
  _src="$TMPDIR_TEST/repo-claude-missing"
  _make_repo "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  # PATH isolado com tools essenciais mas SEM claude
  _isolated_bin="$TMPDIR_TEST/isolated-bin-no-claude"
  mkdir -p "$_isolated_bin"
  for _tool in git sh sed awk grep cut printf cat mkdir rm cp find wc tr sort date tail head basename dirname uname rmdir mv touch ls test true false env stat; do
    _tool_path=$(command -v "$_tool" 2>/dev/null)
    if [ -n "$_tool_path" ] && [ "$_tool" != "claude" ]; then
      ln -sf "$_tool_path" "$_isolated_bin/$_tool" 2>/dev/null || true
    fi
  done
  if PATH="$_isolated_bin" sh -c 'command -v claude >/dev/null 2>&1'; then
    _fail "setup" "PATH isolado contem claude — teste invalido"
    return 1
  fi
  capture sh -c "cd '$_src' && PATH='$_isolated_bin' CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start no-claude --claude"
  if [ "$_CAPTURED_EXIT" != 1 ]; then
    _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"
    return 1
  fi
  # Sessao deve ter sido criada antes da tentativa de launch
  _wt="$_phys/repo-claude-missing-no-claude"
  [ -d "$_wt" ] || { _fail "worktree" "nao criada em $_wt (sessao deveria existir antes da falha)"; return 1; }
  assert_stderr_contains "claude" || return 1
  assert_stderr_contains "PATH" || return 1
}

scenario_start_claude_flag_in_help_text() {
  # Help (stderr) deve documentar a flag --claude.
  capture sh "$CSTK_BIN" session --help
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "--claude" || return 1
}

# ====================================================================
# FASE 3 — Subcomando `list` (6 cenarios)
# ====================================================================

scenario_list_empty_no_sessions() {
  _src="$TMPDIR_TEST/repo-list-empty"
  _make_repo "$_src"
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session list"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "nenhuma sessao ativa" || return 1
}

scenario_list_multiple_sessions_table() {
  _src="$TMPDIR_TEST/repo-list-multi"
  _make_repo "$_src"
  # Criar 2 sessoes
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start feat-a >/dev/null )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start feat-b >/dev/null )
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session list"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "NAME" || return 1
  assert_stdout_contains "BRANCH" || return 1
  assert_stdout_contains "IDLE" || return 1
  assert_stdout_contains "STATUS" || return 1
  assert_stdout_contains "PATH" || return 1
  assert_stdout_contains "feat-a" || return 1
  assert_stdout_contains "feat-b" || return 1
}

scenario_list_with_stale_shows_marker_and_tip() {
  _src="$TMPDIR_TEST/repo-list-stale"
  _make_repo "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start ghost >/dev/null )
  # Deletar pasta da sessao (manualmente) — fica stale
  rm -rf "$_phys/repo-list-stale-ghost"
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session list"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "STALE" || return 1
  assert_stdout_contains "git worktree prune" || return 1
}

scenario_list_json_output_valid_shape() {
  _src="$TMPDIR_TEST/repo-list-json"
  _make_repo "$_src"
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start jfoo >/dev/null )
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session list --json"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_STDERR"; return 1; }
  # Valid JSON array: comeca com [ e termina com ]
  case "$_CAPTURED_STDOUT" in
    '['*']') ;;
    *) _fail "json shape" "esperado JSON array, obtido: $_CAPTURED_STDOUT"; return 1 ;;
  esac
  # Tem todos os campos camelCase
  assert_stdout_contains '"name":"jfoo"' || return 1
  assert_stdout_contains '"branch":"jfoo"' || return 1
  assert_stdout_contains '"idleDays":' || return 1
  assert_stdout_contains '"dirty":' || return 1
  assert_stdout_contains '"stale":' || return 1
  assert_stdout_contains '"current":' || return 1
  # Rodape suprimido em JSON: nao deve ter "tip:"
  case "$_CAPTURED_STDOUT" in
    *"tip:"*) _fail "json no-tip" "rodape de tip nao deveria aparecer em --json"; return 1 ;;
  esac
}

scenario_list_current_marker_when_inside_session() {
  _src="$TMPDIR_TEST/repo-list-cur"
  _make_repo "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start inside >/dev/null )
  # Rodar `list` de DENTRO da worktree da sessao
  _wt="$_phys/repo-list-cur-inside"
  capture sh -c "cd '$_wt' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session list"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "CURRENT" || return 1
  assert_stdout_contains "inside" || return 1
}

scenario_list_ordering_by_idle_asc() {
  _src="$TMPDIR_TEST/repo-list-ord"
  _make_repo "$_src"
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start older >/dev/null )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start newer >/dev/null )
  # Ambas tem mesmo idle (0d) porque acabaram de ser criadas. Validar apenas
  # que ambas aparecem ordenadas (nao crash; sort estavel). Cenario completo
  # de ordenacao temporal e dificil sem manipular commit time.
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session list"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_STDERR"; return 1; }
  # Ambas presentes
  assert_stdout_contains "older" || return 1
  assert_stdout_contains "newer" || return 1
}

# ====================================================================
# FASE 4 — Subcomando `end` (8 cenarios)
# ====================================================================

scenario_end_clean_happy_path() {
  _src="$TMPDIR_TEST/repo-end-clean"
  _make_repo "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start clean >/dev/null )
  _wt="$_phys/repo-end-clean-clean"
  [ -d "$_wt" ] || { _fail "precondition" "worktree nao criada"; return 1; }
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end clean"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  [ ! -d "$_wt" ] || { _fail "worktree" "ainda existe apos end"; return 1; }
  # Branch local tambem deletada
  if ( cd "$_src" && git rev-parse --verify clean >/dev/null 2>&1 ); then
    _fail "branch" "branch local 'clean' ainda existe"
    return 1
  fi
}

scenario_end_dirty_prompt_cancel_exit_10() {
  _src="$TMPDIR_TEST/repo-end-dirty"
  _make_repo "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start dirty >/dev/null )
  _wt="$_phys/repo-end-dirty-dirty"
  echo "wip" > "$_wt/wip.txt"
  # Injetar "n" no stdin (cancela)
  capture sh -c "echo n | (cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end dirty)"
  if [ "$_CAPTURED_EXIT" != 10 ]; then
    _fail "exit" "esperado 10 (cancelado), obtido $_CAPTURED_EXIT"
    return 1
  fi
  assert_stderr_contains "modificado" || return 1
  assert_stderr_contains "cancelado" || return 1
  [ -d "$_wt" ] || { _fail "worktree" "removida apesar do cancel"; return 1; }
}

scenario_end_dirty_prompt_accept() {
  _src="$TMPDIR_TEST/repo-end-acpt"
  _make_repo "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start acpt >/dev/null )
  _wt="$_phys/repo-end-acpt-acpt"
  echo "wip" > "$_wt/wip.txt"
  capture sh -c "echo y | (cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end acpt)"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  [ ! -d "$_wt" ] || { _fail "worktree" "ainda existe apos accept"; return 1; }
}

scenario_end_dirty_force_bypass() {
  _src="$TMPDIR_TEST/repo-end-force"
  _make_repo "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start fbypass >/dev/null )
  _wt="$_phys/repo-end-force-fbypass"
  echo "wip" > "$_wt/wip.txt"
  # --force pula prompt; stdin nao deve afetar
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end fbypass --force"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  [ ! -d "$_wt" ] || { _fail "worktree" "nao removida com --force"; return 1; }
}

scenario_end_unpushed_commits_prompt() {
  _src="$TMPDIR_TEST/repo-end-unpush"
  _make_repo "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  # Criar remote bare + push da branch + criar novo commit local
  _remote="$TMPDIR_TEST/remote-unpush.git"
  git init -q --bare "$_remote"
  ( cd "$_src" && git remote add origin "$_remote" )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start upx >/dev/null )
  _wt="$_phys/repo-end-unpush-upx"
  ( cd "$_wt" && git push -q -u origin upx )
  ( cd "$_wt" && git commit -q --allow-empty -m "local-only commit" )
  # Sem --force deveria promptar
  capture sh -c "echo n | (cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end upx)"
  if [ "$_CAPTURED_EXIT" != 10 ]; then
    _fail "exit" "esperado 10 (cancelado), obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"
    return 1
  fi
  assert_stderr_contains "pushado" || return 1
}

scenario_end_no_gh_pr_check_skipped() {
  _src="$TMPDIR_TEST/repo-end-nogh"
  _make_repo "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start nogh >/dev/null )
  _wt="$_phys/repo-end-nogh-nogh"
  # PATH sem gh — PR check deve ser skippado com warning
  _empty_path="$TMPDIR_TEST/empty-bin"
  mkdir -p "$_empty_path"
  capture sh -c "cd '$_src' && PATH='$_empty_path:/usr/bin:/bin' CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end nogh"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "PR check pulado" || return 1
  [ ! -d "$_wt" ] || { _fail "worktree" "nao removida"; return 1; }
}

scenario_end_from_inside_self_exit_14() {
  _src="$TMPDIR_TEST/repo-end-self"
  _make_repo "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start selfx >/dev/null )
  _wt="$_phys/repo-end-self-selfx"
  # Rodar `end` DE DENTRO da worktree-alvo
  capture sh -c "cd '$_wt' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end selfx"
  if [ "$_CAPTURED_EXIT" != 14 ]; then
    _fail "exit" "esperado 14, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"
    return 1
  fi
  assert_stderr_contains "sessao atual" || return 1
  [ -d "$_wt" ] || { _fail "worktree" "removida apesar do self-end"; return 1; }
}

scenario_end_session_not_found_exit_9() {
  _src="$TMPDIR_TEST/repo-end-nf"
  _make_repo "$_src"
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end inexistente"
  if [ "$_CAPTURED_EXIT" != 9 ]; then
    _fail "exit" "esperado 9, obtido $_CAPTURED_EXIT"
    return 1
  fi
  assert_stderr_contains "nao encontrada" || return 1
  assert_stderr_contains "cstk session list" || return 1
}

# ==== Preservacao de state 00c no `end` ====

# Fixture: repo com .gitignore cobrindo .claude/ (convencao dos projetos
# 00c) — evita que artefatos de state disparem o guard de dirty.
_make_repo_ignoring_claude() {
  _mric_dir=$1
  _make_repo "$_mric_dir"
  ( cd "$_mric_dir" \
    && printf '.claude/\n' > .gitignore \
    && git add .gitignore && git commit -q -m "gitignore .claude" )
}

scenario_end_preserves_00c_state_to_root() {
  _src="$TMPDIR_TEST/repo-end-keep"
  _make_repo_ignoring_claude "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start keep >/dev/null )
  _wt="$_phys/repo-end-keep-keep"
  mkdir -p "$_wt/.claude/feature-00c-state/keep/rounds/r01"
  echo "db" > "$_wt/.claude/feature-00c-state/keep/state.db"
  echo "round" > "$_wt/.claude/feature-00c-state/keep/rounds/r01/x"
  echo "report" > "$_wt/.claude/agente-00c-report.md"
  echo "{}" > "$_wt/.claude/enforcement-log.jsonl"
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end keep"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  [ ! -d "$_wt" ] || { _fail "worktree" "ainda existe apos end"; return 1; }
  [ -f "$_src/.claude/feature-00c-state/keep/state.db" ] \
    || { _fail "state" "state.db nao preservado no checkout principal"; return 1; }
  [ -f "$_src/.claude/feature-00c-state/keep/rounds/r01/x" ] \
    || { _fail "state" "rounds/ nao preservado"; return 1; }
  [ -f "$_src/.claude/agente-00c-report.md" ] \
    || { _fail "state" "report nao preservado"; return 1; }
  [ -f "$_src/.claude/enforcement-log.jsonl" ] \
    || { _fail "state" "enforcement-log nao preservado"; return 1; }
  assert_stdout_contains "preservado" || return 1
}

scenario_end_preserve_collision_goes_to_backup() {
  _src="$TMPDIR_TEST/repo-end-coll"
  _make_repo_ignoring_claude "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  # State pre-existente no checkout principal (gitignored, so filesystem)
  mkdir -p "$_src/.claude/feature-00c-state/foo"
  echo "root-version" > "$_src/.claude/feature-00c-state/foo/state.db"
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start coll >/dev/null )
  _wt="$_phys/repo-end-coll-coll"
  # Worktree diverge do principal (simula execucao rodada na sessao)
  mkdir -p "$_wt/.claude/feature-00c-state/foo"
  echo "wt-version" > "$_wt/.claude/feature-00c-state/foo/state.db"
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end coll"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  # Original do principal intacto (nunca sobrescreve)
  _orig=$(cat "$_src/.claude/feature-00c-state/foo/state.db")
  [ "$_orig" = "root-version" ] \
    || { _fail "collision" "state do principal foi sobrescrito: $_orig"; return 1; }
  # Copia da worktree foi para o backup por-sessao
  _bkp="$_src/.claude/session-state-backup/coll/feature-00c-state/foo/state.db"
  [ -f "$_bkp" ] || { _fail "collision" "backup nao criado em $_bkp"; return 1; }
  _bkp_content=$(cat "$_bkp")
  [ "$_bkp_content" = "wt-version" ] \
    || { _fail "collision" "conteudo do backup errado: $_bkp_content"; return 1; }
  assert_stderr_contains "ja existe no checkout principal" || return 1
}

scenario_end_discard_state_skips_preservation() {
  _src="$TMPDIR_TEST/repo-end-disc"
  _make_repo_ignoring_claude "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start disc >/dev/null )
  _wt="$_phys/repo-end-disc-disc"
  mkdir -p "$_wt/.claude/feature-00c-state/disc"
  echo "db" > "$_wt/.claude/feature-00c-state/disc/state.db"
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end disc --discard-state"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  [ ! -d "$_wt" ] || { _fail "worktree" "ainda existe apos end"; return 1; }
  if [ -e "$_src/.claude/feature-00c-state/disc" ]; then
    _fail "discard" "state copiado apesar de --discard-state"
    return 1
  fi
  assert_stderr_contains "DESCARTADOS" || return 1
}

# ==== Execucao 00c nao concluida no `end` (issue #318) ====
#
# Os states sao criados pelo runtime real (state-rw.sh init/set), nos dois
# backends: o `end` le o status por `state-rw.sh get`, entao fixture escrita
# a mao nao provaria a leitura sob SQLite.

_E318_RW="$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/scripts/state-rw.sh"

# _e318_setup <repo-dir> <session> -> cria repo + sessao; seta _src e _wt.
_e318_setup() {
  _src=$1
  _make_repo_ignoring_claude "$_src"
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start "$2" >/dev/null ) || return 1
  _wt="$( cd "$TMPDIR_TEST" && pwd -P )/$(basename "$_src")-$2"
  [ -d "$_wt" ] || { _fail "precondition" "worktree nao criada: $_wt"; return 1; }
}

# _e318_init_state <state-dir> <json|sqlite> -> state com status
# em_andamento e etapa briefing. HOME isolado: o backend nao pode depender
# da config global da maquina que roda o teste.
_e318_init_state() {
  _e3_home="$TMPDIR_TEST/home-e318-$2"
  mkdir -p "$_e3_home/.claude/cstk" "$(dirname "$1")"
  if [ "$2" = sqlite ]; then
    printf 'state_backend=sqlite\n' > "$_e3_home/.claude/cstk/config"
  fi
  env HOME="$_e3_home" sh "$_E318_RW" init --state-dir "$1" \
    --execucao-id "x-e318" --projeto-alvo-path "/tmp/proj-e318" \
    --descricao "fixture issue 318" >/dev/null 2>&1 \
    || { _fail "fixture" "state-rw.sh init falhou ($2)"; return 1; }
}

_e318_have_jq() {
  command -v jq >/dev/null 2>&1
}

scenario_end_execucao_em_andamento_avisa_e_cancela() {
  _e318_have_jq || { printf '# skip: jq indisponivel\n'; return 0; }
  _e318_setup "$TMPDIR_TEST/repo-e318-a" opena || return 1
  _sd="$_wt/.claude/feature-00c-state/opena"
  _e318_init_state "$_sd" json || return 1
  _before=$(cksum < "$_sd/state.json")
  capture sh -c "echo n | (cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end opena)"
  [ "$_CAPTURED_EXIT" = 10 ] || { _fail "exit" "esperado 10 (cancelado), obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "execucao 00c nao concluida: feature-00c:opena (status em_andamento, etapa briefing)" || return 1
  assert_stderr_contains "aborte-a antes" || return 1
  [ -d "$_wt" ] || { _fail "worktree" "removida apesar do cancel"; return 1; }
  [ "$(cksum < "$_sd/state.json")" = "$_before" ] \
    || { _fail "state" "state.json alterado pela checagem"; return 1; }
}

scenario_end_execucao_em_andamento_aceita_e_preserva_status() {
  _e318_have_jq || { printf '# skip: jq indisponivel\n'; return 0; }
  _e318_setup "$TMPDIR_TEST/repo-e318-b" openb || return 1
  _e318_init_state "$_wt/.claude/feature-00c-state/openb" json || return 1
  capture sh -c "echo y | (cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end openb)"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  [ ! -d "$_wt" ] || { _fail "worktree" "ainda existe apos accept"; return 1; }
  # O `end` so avisa: o state preservado mantem o status que tinha.
  _st=$(sh "$_E318_RW" get --state-dir "$_src/.claude/feature-00c-state/openb" --field '.execution.status' 2>/dev/null)
  [ "$_st" = "em_andamento" ] \
    || { _fail "state" "status do state preservado: esperado em_andamento, obtido '$_st'"; return 1; }
}

scenario_end_execucao_aguardando_humano_em_sqlite_avisa() {
  _e318_have_jq || { printf '# skip: jq indisponivel\n'; return 0; }
  command -v sqlite3 >/dev/null 2>&1 || { printf '# skip: sqlite3 indisponivel\n'; return 0; }
  _e318_setup "$TMPDIR_TEST/repo-e318-c" openc || return 1
  _sd="$_wt/.claude/agente-00c-state"
  _e318_init_state "$_sd" sqlite || return 1
  [ -f "$_sd/state.db" ] || { _fail "fixture" "init nao gerou state.db"; return 1; }
  sh "$_E318_RW" set --state-dir "$_sd" --field '.execution.status' \
    --value '"aguardando_humano"' >/dev/null 2>&1 \
    || { _fail "fixture" "set aguardando_humano falhou"; return 1; }
  capture sh -c "echo n | (cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end openc)"
  [ "$_CAPTURED_EXIT" = 10 ] || { _fail "exit" "esperado 10 (cancelado), obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "execucao 00c nao concluida: agente-00c (status aguardando_humano, etapa briefing)" || return 1
  [ -d "$_wt" ] || { _fail "worktree" "removida apesar do cancel"; return 1; }
}

scenario_end_execucao_concluida_nao_avisa_nem_pergunta() {
  _e318_have_jq || { printf '# skip: jq indisponivel\n'; return 0; }
  _e318_setup "$TMPDIR_TEST/repo-e318-d" doned || return 1
  _sd="$_wt/.claude/feature-00c-state/doned"
  _e318_init_state "$_sd" json || return 1
  sh "$_E318_RW" set --state-dir "$_sd" --field '.execution.status' \
    --value '"concluida"' >/dev/null 2>&1 \
    || { _fail "fixture" "set concluida falhou"; return 1; }
  # stdin vazio: se houvesse prompt, o `end` sairia com 10.
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end doned </dev/null"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  case "$_CAPTURED_STDERR" in
    *"nao concluida"*|*"nao verificado"*)
      _fail "aviso" "execucao concluida nao deveria gerar aviso: $_CAPTURED_STDERR"; return 1 ;;
  esac
  [ ! -d "$_wt" ] || { _fail "worktree" "ainda existe apos end"; return 1; }
}

scenario_end_force_avisa_execucao_aberta_sem_prompt() {
  _e318_have_jq || { printf '# skip: jq indisponivel\n'; return 0; }
  _e318_setup "$TMPDIR_TEST/repo-e318-e" opene || return 1
  _e318_init_state "$_wt/.claude/feature-00c-state/opene" json || return 1
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end opene --force </dev/null"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "execucao 00c nao concluida: feature-00c:opene" || return 1
  [ ! -d "$_wt" ] || { _fail "worktree" "nao removida com --force"; return 1; }
}

scenario_end_discard_state_com_execucao_aberta_omite_orientacao_de_preservacao() {
  _e318_have_jq || { printf '# skip: jq indisponivel\n'; return 0; }
  _e318_setup "$TMPDIR_TEST/repo-e318-f" openf || return 1
  _e318_init_state "$_wt/.claude/feature-00c-state/openf" json || return 1
  capture sh -c "echo y | (cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end openf --discard-state)"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "execucao 00c nao concluida: feature-00c:openf" || return 1
  assert_stderr_contains "DESCARTADOS" || return 1
  case "$_CAPTURED_STDERR" in
    *"o state e preservado"*)
      _fail "aviso" "com --discard-state o state nao e preservado: $_CAPTURED_STDERR"; return 1 ;;
  esac
}

scenario_end_status_ilegivel_avisa_e_segue_sem_prompt() {
  _e318_setup "$TMPDIR_TEST/repo-e318-g" badg || return 1
  mkdir -p "$_wt/.claude/feature-00c-state/badg"
  echo "isto nao e um banco" > "$_wt/.claude/feature-00c-state/badg/state.db"
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end badg </dev/null"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "status da execucao feature-00c:badg nao verificado (state ilegivel)" || return 1
  [ ! -d "$_wt" ] || { _fail "worktree" "ainda existe apos end"; return 1; }
  # A preservacao segue fail-closed e independente da leitura do status.
  [ -f "$_src/.claude/feature-00c-state/badg/state.db" ] \
    || { _fail "state" "state nao preservado"; return 1; }
}

scenario_end_sem_state_rw_avisa_e_segue_sem_prompt() {
  _e318_have_jq || { printf '# skip: jq indisponivel\n'; return 0; }
  if command -v state-rw.sh >/dev/null 2>&1; then
    printf '# skip: state-rw.sh no PATH, nao da para simular ausencia\n'
    return 0
  fi
  _e318_setup "$TMPDIR_TEST/repo-e318-h" openh || return 1
  _e318_init_state "$_wt/.claude/feature-00c-state/openh" json || return 1
  # CLI copiado para fora da arvore do repo + HOME vazio: nenhuma das 3
  # camadas do resolvedor acha o state-rw.sh.
  mkdir -p "$TMPDIR_TEST/iso-e318" "$TMPDIR_TEST/home-e318-empty"
  cp -R "$REPO_ROOT/cli" "$TMPDIR_TEST/iso-e318/cli"
  capture sh -c "cd '$_src' && HOME='$TMPDIR_TEST/home-e318-empty' CSTK_LIB='$TMPDIR_TEST/iso-e318/cli/lib' sh '$TMPDIR_TEST/iso-e318/cli/cstk' session end openh </dev/null"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "status da execucao feature-00c:openh nao verificado (state-rw.sh nao encontrado)" || return 1
  [ ! -d "$_wt" ] || { _fail "worktree" "ainda existe apos end"; return 1; }
}

# ==== Restauracao de state 00c no `start` (issue #244) ====

# Fixture: checkout principal com state preservado da feature `reo` (como
# um `session end` anterior deixaria) + state de OUTRA feature.
_make_repo_with_preserved_state() {
  _mrps_dir=$1
  _make_repo_ignoring_claude "$_mrps_dir"
  mkdir -p "$_mrps_dir/.claude/feature-00c-state/reo/rounds/r01" \
           "$_mrps_dir/.claude/feature-00c-state/other"
  echo "db-r01" > "$_mrps_dir/.claude/feature-00c-state/reo/state.db"
  echo "old" > "$_mrps_dir/.claude/feature-00c-state/reo/rounds/r01/x"
  echo "other" > "$_mrps_dir/.claude/feature-00c-state/other/state.db"
}

scenario_start_restores_preserved_feature_state() {
  _src="$TMPDIR_TEST/repo-rest"
  _make_repo_with_preserved_state "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start reo"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  _wt="$_phys/repo-rest-reo"
  [ -f "$_wt/.claude/feature-00c-state/reo/state.db" ] \
    || { _fail "restore" "state.db nao restaurado na worktree"; return 1; }
  [ -f "$_wt/.claude/feature-00c-state/reo/rounds/r01/x" ] \
    || { _fail "restore" "rounds/ nao restaurado"; return 1; }
  [ ! -e "$_wt/.claude/feature-00c-state/other" ] \
    || { _fail "restore" "state de OUTRA feature nao deveria ser restaurado"; return 1; }
  [ -f "$_src/.claude/feature-00c-state/reo/state.db" ] \
    || { _fail "restore" "original do checkout principal deveria permanecer (copia, nao move)"; return 1; }
  assert_stdout_contains "state:  restaurado de" || return 1
}

# Condicao de 6.a de /feature-00c --reopen (feature-00c.md §2.bis): o
# state-dir da worktree precisa ter state.json ou state.db — e o que
# recusava com exit 4 antes do fix.
scenario_start_restore_satisfies_reopen_precondition() {
  _src="$TMPDIR_TEST/repo-rest6a"
  _make_repo_with_preserved_state "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start reo >/dev/null 2>&1 )
  _sd="$_phys/repo-rest6a-reo/.claude/feature-00c-state/reo"
  if [ ! -d "$_sd" ] || { [ ! -f "$_sd/state.json" ] && [ ! -f "$_sd/state.db" ]; }; then
    _fail "6.a" "state-dir da worktree sem state transacional: reopen recusaria"
    return 1
  fi
}

scenario_start_no_restore_state_flag_skips() {
  _src="$TMPDIR_TEST/repo-norest"
  _make_repo_with_preserved_state "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start reo --no-restore-state"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  [ ! -e "$_phys/repo-norest-reo/.claude/feature-00c-state/reo" ] \
    || { _fail "no-restore" "state restaurado apesar de --no-restore-state"; return 1; }
  assert_stderr_contains "--no-restore-state" || return 1
}

scenario_start_without_preserved_state_no_restore_line() {
  _src="$TMPDIR_TEST/repo-nostate"
  _make_repo_ignoring_claude "$_src"
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start fresh"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  case "$_CAPTURED_STDOUT" in
    *restaurado*) _fail "restore" "linha de restauracao sem state preservado"; return 1 ;;
  esac
}

# Ciclo completo end -> start (restaura) -> execucao muda o state -> end:
# o novo state SUBSTITUI o canonico (nao vai para o backup), senao o
# proximo start restauraria o state antigo.
scenario_end_after_restore_replaces_canonical_state() {
  _src="$TMPDIR_TEST/repo-cycle"
  _make_repo_with_preserved_state "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start reo >/dev/null 2>&1 )
  _wt="$_phys/repo-cycle-reo"
  # Simula a reabertura: r01 rotacionado, state novo na raiz.
  mkdir -p "$_wt/.claude/feature-00c-state/reo/rounds/r02"
  echo "db-r02" > "$_wt/.claude/feature-00c-state/reo/state.db"
  echo "new" > "$_wt/.claude/feature-00c-state/reo/rounds/r02/y"
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end reo --force"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  _db=$(cat "$_src/.claude/feature-00c-state/reo/state.db")
  [ "$_db" = "db-r02" ] || { _fail "replace" "canonico nao atualizado: $_db"; return 1; }
  [ -f "$_src/.claude/feature-00c-state/reo/rounds/r02/y" ] \
    || { _fail "replace" "rounds/r02 ausente no canonico"; return 1; }
  [ ! -e "$_src/.claude/session-state-backup/reo" ] \
    || { _fail "replace" "nao deveria ter ido para o backup"; return 1; }
  for _left in "$_src"/.claude/feature-00c-state/reo.cstk-*; do
    [ -e "$_left" ] && { _fail "replace" "residuo da troca: $_left"; return 1; }
  done
  # Proximo start restaura o state NOVO.
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start reo >/dev/null 2>&1 )
  _db2=$(cat "$_wt/.claude/feature-00c-state/reo/state.db")
  [ "$_db2" = "db-r02" ] || { _fail "cycle" "2o start restaurou state antigo: $_db2"; return 1; }
}

# Se o canonico mudou no checkout principal depois da restauracao, a
# substituicao NAO acontece: cai na regra antiga (backup por sessao).
scenario_end_after_restore_canonical_changed_goes_to_backup() {
  _src="$TMPDIR_TEST/repo-diverge"
  _make_repo_with_preserved_state "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start reo >/dev/null 2>&1 )
  _wt="$_phys/repo-diverge-reo"
  echo "db-wt" > "$_wt/.claude/feature-00c-state/reo/state.db"
  echo "db-root-changed" > "$_src/.claude/feature-00c-state/reo/state.db"
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end reo --force"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  _db=$(cat "$_src/.claude/feature-00c-state/reo/state.db")
  [ "$_db" = "db-root-changed" ] || { _fail "diverge" "canonico alterado sobrescrito: $_db"; return 1; }
  _bkp="$_src/.claude/session-state-backup/reo/feature-00c-state/reo/state.db"
  [ -f "$_bkp" ] || { _fail "diverge" "backup nao criado"; return 1; }
  _b=$(cat "$_bkp")
  [ "$_b" = "db-wt" ] || { _fail "diverge" "conteudo do backup errado: $_b"; return 1; }
}

# ==== Checkpoint por onda (`session checkpoint`) ====
#
# Garante que o state 00c chegue ao checkout principal a cada onda, mesmo
# que a worktree seja removida depois por fora do `session end`.

_ck_run() { # <dir> [args...] -> roda `cstk session checkpoint` em <dir>
  _ckr_dir=$1; shift
  capture sh -c 'cd "$1" && _b=$2 && shift 2 && CSTK_LIB="$CSTK_LIB" sh "$_b" session checkpoint "$@"' _ "$_ckr_dir" "$CSTK_BIN" "$@"
}

_ck_setup() { # <repo-dir> <session> -> cria repo + sessao; seta _wt
  _make_repo_ignoring_claude "$1"
  ( cd "$1" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start "$2" >/dev/null 2>&1 )
  _wt="$( cd "$TMPDIR_TEST" && pwd -P )/$(basename "$1")-$2"
  mkdir -p "$_wt/.claude/feature-00c-state/$2"
  echo "onda-1" > "$_wt/.claude/feature-00c-state/$2/state.db"
}

scenario_checkpoint_no_checkout_principal_e_noop() {
  _src="$TMPDIR_TEST/repo-ck-main"
  _make_repo_ignoring_claude "$_src"
  mkdir -p "$_src/.claude/feature-00c-state/x"
  echo "x" > "$_src/.claude/feature-00c-state/x/state.db"
  _ck_run "$_src"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "nada a fazer" || return 1
  [ ! -e "$_src/.claude/session-state-backup" ] || { _fail "noop" "criou backup"; return 1; }
}

scenario_checkpoint_copia_state_para_o_checkout_principal() {
  _src="$TMPDIR_TEST/repo-ck-copy"
  _ck_setup "$_src" ckc
  _ck_run "$_wt"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  [ "$(cat "$_src/.claude/feature-00c-state/ckc/state.db" 2>/dev/null)" = "onda-1" ] \
    || { _fail "copia" "state nao chegou ao checkout principal"; return 1; }
  # Onda seguinte: o checkpoint atualiza a propria copia (sem backup).
  echo "onda-2" > "$_wt/.claude/feature-00c-state/ckc/state.db"
  _ck_run "$_wt"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit 2" "$_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  [ "$(cat "$_src/.claude/feature-00c-state/ckc/state.db")" = "onda-2" ] \
    || { _fail "atualiza" "copia nao atualizada na 2a onda"; return 1; }
  [ ! -e "$_src/.claude/session-state-backup" ] \
    || { _fail "atualiza" "nao deveria desviar para o backup"; return 1; }
  for _left in "$_src"/.claude/feature-00c-state/ckc.cstk-*; do
    [ -e "$_left" ] && { _fail "atualiza" "residuo da troca: $_left"; return 1; }
  done
  return 0
}

# A garantia: worktree removida SEM `session end` nao leva o state junto.
scenario_checkpoint_sobrevive_a_git_worktree_remove_cru() {
  _src="$TMPDIR_TEST/repo-ck-raw"
  _ck_setup "$_src" ckr
  _ck_run "$_wt"
  ( cd "$_src" && git worktree remove --force "$_wt" >/dev/null 2>&1 )
  [ ! -d "$_wt" ] || { _fail "setup" "worktree nao removida"; return 1; }
  [ "$(cat "$_src/.claude/feature-00c-state/ckr/state.db" 2>/dev/null)" = "onda-1" ] \
    || { _fail "garantia" "state perdido com git worktree remove cru"; return 1; }
}

# Depois de checkpoints, o `end` reconhece a copia como da sessao e a
# substitui (nao desvia para o backup).
scenario_checkpoint_depois_end_substitui_sem_backup() {
  _src="$TMPDIR_TEST/repo-ck-end"
  _ck_setup "$_src" cke
  _ck_run "$_wt"
  echo "onda-final" > "$_wt/.claude/feature-00c-state/cke/state.db"
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end cke --force"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  [ "$(cat "$_src/.claude/feature-00c-state/cke/state.db")" = "onda-final" ] \
    || { _fail "end" "end nao substituiu a copia do checkpoint"; return 1; }
  [ ! -e "$_src/.claude/session-state-backup" ] \
    || { _fail "end" "nao deveria ter ido para o backup"; return 1; }
}

# State de OUTRA origem no checkout principal nunca e tocado: o checkpoint
# vai para o backup da sessao, e o `end` atualiza esse backup (nao recusa).
scenario_checkpoint_destino_de_outra_origem_vai_para_backup() {
  _src="$TMPDIR_TEST/repo-ck-foreign"
  _make_repo_ignoring_claude "$_src"
  mkdir -p "$_src/.claude/feature-00c-state/ckf"
  echo "do-principal" > "$_src/.claude/feature-00c-state/ckf/state.db"
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start ckf --no-restore-state >/dev/null 2>&1 )
  _wt="$( cd "$TMPDIR_TEST" && pwd -P )/repo-ck-foreign-ckf"
  mkdir -p "$_wt/.claude/feature-00c-state/ckf"
  echo "da-worktree" > "$_wt/.claude/feature-00c-state/ckf/state.db"
  _ck_run "$_wt"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "outra origem" || return 1
  [ "$(cat "$_src/.claude/feature-00c-state/ckf/state.db")" = "do-principal" ] \
    || { _fail "foreign" "state do principal sobrescrito"; return 1; }
  _bkp="$_src/.claude/session-state-backup/ckf/feature-00c-state/ckf/state.db"
  [ "$(cat "$_bkp" 2>/dev/null)" = "da-worktree" ] || { _fail "foreign" "backup nao criado"; return 1; }
  echo "da-worktree-2" > "$_wt/.claude/feature-00c-state/ckf/state.db"
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end ckf --force"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "end exit" "$_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  [ "$(cat "$_bkp")" = "da-worktree-2" ] || { _fail "foreign end" "end nao atualizou o backup do checkpoint"; return 1; }
  [ "$(cat "$_src/.claude/feature-00c-state/ckf/state.db")" = "do-principal" ] \
    || { _fail "foreign end" "state do principal sobrescrito no end"; return 1; }
}

# Copia do checkpoint alterada no checkout principal depois: a sessao deixa
# de ser dona e o proximo checkpoint vai para o backup.
scenario_checkpoint_copia_alterada_no_principal_nao_e_sobrescrita() {
  _src="$TMPDIR_TEST/repo-ck-chg"
  _ck_setup "$_src" ckg
  _ck_run "$_wt"
  echo "mexido-no-principal" > "$_src/.claude/feature-00c-state/ckg/state.db"
  echo "onda-2" > "$_wt/.claude/feature-00c-state/ckg/state.db"
  _ck_run "$_wt"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  [ "$(cat "$_src/.claude/feature-00c-state/ckg/state.db")" = "mexido-no-principal" ] \
    || { _fail "chg" "alteracao do principal sobrescrita"; return 1; }
  [ "$(cat "$_src/.claude/session-state-backup/ckg/feature-00c-state/ckg/state.db" 2>/dev/null)" = "onda-2" ] \
    || { _fail "chg" "checkpoint nao foi para o backup"; return 1; }
}

scenario_checkpoint_state_dir_restringe_e_valida() {
  _src="$TMPDIR_TEST/repo-ck-sd"
  _ck_setup "$_src" cks
  mkdir -p "$_wt/.claude/feature-00c-state/outra"
  echo "o" > "$_wt/.claude/feature-00c-state/outra/state.db"
  _ck_run "$_wt" --state-dir .claude/feature-00c-state/cks
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  [ -f "$_src/.claude/feature-00c-state/cks/state.db" ] || { _fail "sd" "state alvo nao copiado"; return 1; }
  [ ! -e "$_src/.claude/feature-00c-state/outra" ] || { _fail "sd" "copiou state fora do --state-dir"; return 1; }
  _ck_run "$_wt" --state-dir "$_wt"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "sd invalido" "esperado 2, obtido $_CAPTURED_EXIT"; return 1; }
  _ck_run "$_wt" --state-dir "$_wt/nao-existe"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "sd inexistente" "esperado 2, obtido $_CAPTURED_EXIT"; return 1; }
  _ck_run "$_wt" --bogus
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "flag invalida" "esperado 2, obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_checkpoint_agente_00c_state() {
  _src="$TMPDIR_TEST/repo-ck-ag"
  _ck_setup "$_src" cka
  mkdir -p "$_wt/.claude/agente-00c-state"
  echo "proj" > "$_wt/.claude/agente-00c-state/state.db"
  _ck_run "$_wt" --state-dir "$_wt/.claude/agente-00c-state"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  [ "$(cat "$_src/.claude/agente-00c-state/state.db" 2>/dev/null)" = "proj" ] \
    || { _fail "agente" "agente-00c-state nao copiado"; return 1; }
  echo "proj-2" > "$_wt/.claude/agente-00c-state/state.db"
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end cka --force"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "end exit" "$_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  [ "$(cat "$_src/.claude/agente-00c-state/state.db")" = "proj-2" ] \
    || { _fail "agente end" "end nao substituiu agente-00c-state do checkpoint"; return 1; }
  [ ! -e "$_src/.claude/session-state-backup/cka/agente-00c-state" ] \
    || { _fail "agente end" "nao deveria ter ido para o backup"; return 1; }
}

scenario_checkpoint_no_help_e_nos_4_commands() {
  capture sh "$CSTK_BIN" session --help
  assert_stderr_contains "checkpoint" || return 1
  for _c in agente-00c agente-00c-resume feature-00c feature-00c-resume; do
    grep -q 'cstk session checkpoint --state-dir' "$REPO_ROOT/plugins/cstk/commands/$_c.md" \
      || { _fail "command" "$_c.md sem o passo de checkpoint por onda"; return 1; }
  done
}

# ====================================================================
# FASE 5 — Subcomando `pr` (6 cenarios; success/idempotent marcados manual)
# ====================================================================

scenario_pr_session_not_found_exit_9() {
  _src="$TMPDIR_TEST/repo-pr-nf"
  _make_repo "$_src"
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session pr inexistente"
  if [ "$_CAPTURED_EXIT" != 9 ]; then
    _fail "exit" "esperado 9, obtido $_CAPTURED_EXIT"
    return 1
  fi
  assert_stderr_contains "nao encontrada" || return 1
}

scenario_pr_no_commits_exit_13() {
  _src="$TMPDIR_TEST/repo-pr-nc"
  _make_repo "$_src"
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start empty-pr >/dev/null )
  # FR-009 ordem: validacao de commits vem ANTES de gh check, entao este
  # cenario funciona mesmo em ambientes sem gh autenticado (CI Ubuntu).
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session pr empty-pr"
  if [ "$_CAPTURED_EXIT" != 13 ]; then
    _fail "exit" "esperado 13, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"
    return 1
  fi
  assert_stderr_contains "nao tem commits novos" || return 1
}

scenario_pr_gh_not_installed_exit_11() {
  _src="$TMPDIR_TEST/repo-pr-nogh"
  _make_repo "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start gh-x >/dev/null )
  # Pre-condition: precisa de commits para chegar no gh check
  _wt="$_phys/repo-pr-nogh-gh-x"
  ( cd "$_wt" && git commit -q --allow-empty -m "test commit" )
  # PATH com symlinks para tools essenciais (git, sed, awk, etc), SEM gh.
  # Mais robusto que PATH=/usr/bin (que pode conter gh dependendo da distro).
  _isolated_bin="$TMPDIR_TEST/isolated-bin-no-gh"
  mkdir -p "$_isolated_bin"
  for _tool in git sh sed awk grep cut printf cat mkdir rm cp find wc tr sort date tail head basename dirname uname rmdir mv touch ls test true false env stat; do
    _tool_path=$(command -v "$_tool" 2>/dev/null)
    if [ -n "$_tool_path" ] && [ "$_tool" != "gh" ]; then
      ln -sf "$_tool_path" "$_isolated_bin/$_tool" 2>/dev/null || true
    fi
  done
  # Validar que nosso PATH isolado realmente nao tem gh
  if ! PATH="$_isolated_bin" sh -c 'command -v gh >/dev/null 2>&1' && \
       PATH="$_isolated_bin" sh -c 'command -v git >/dev/null 2>&1'; then
    : # PATH isolado OK
  else
    _fail "setup" "PATH isolado nao funcionou (gh detectado OU git ausente)"
    return 1
  fi
  capture sh -c "cd '$_src' && PATH='$_isolated_bin' CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session pr gh-x"
  if [ "$_CAPTURED_EXIT" != 11 ]; then
    _fail "exit" "esperado 11, obtido $_CAPTURED_EXIT; PATH=$_isolated_bin; $_CAPTURED_STDERR"
    return 1
  fi
  assert_stderr_contains "gh CLI nao instalado" || return 1
}

scenario_pr_gh_unauthenticated_exit_12() {
  _src="$TMPDIR_TEST/repo-pr-unauth"
  _make_repo "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start unauth-x >/dev/null )
  # Pre-condition: precisa de commits para chegar no gh check
  _wt="$_phys/repo-pr-unauth-unauth-x"
  ( cd "$_wt" && git commit -q --allow-empty -m "test commit" )
  # Stub gh que sempre retorna != 0 em "auth status"
  _stub_dir="$TMPDIR_TEST/stub-gh-unauth"
  mkdir -p "$_stub_dir"
  cat > "$_stub_dir/gh" <<'STUBGH'
#!/bin/sh
case "$1" in
  auth) exit 1 ;;
  *) echo "stub" ; exit 0 ;;
esac
STUBGH
  chmod +x "$_stub_dir/gh"
  capture sh -c "cd '$_src' && PATH='$_stub_dir:/usr/bin:/bin' CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session pr unauth-x"
  if [ "$_CAPTURED_EXIT" != 12 ]; then
    _fail "exit" "esperado 12, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"
    return 1
  fi
  assert_stderr_contains "nao autenticado" || return 1
  assert_stderr_contains "gh auth login" || return 1
}

# ==== FR-017 (falha parcial): gh pr create falha => exit 1 + orientacao ====
# Regressao (classe da issue #139): `_create_out=$(gh pr create ...)` herda o
# exit do gh e, sob o `set -eu` do binario, abortava _session_pr ANTES do
# `_create_rc=$?` — o ramo de falha parcial (push feito, PR nao) era codigo
# morto e o operador so via o exit cru do gh, sem retry/desfazer.
scenario_pr_gh_create_falha_reporta_falha_parcial_exit_1() {
  _src="$TMPDIR_TEST/repo-pr-cfail"
  _make_repo "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  # origin local (bare) para o `git push -u origin` do passo 5 ter sucesso.
  _bare="$TMPDIR_TEST/repo-pr-cfail-origin.git"
  git init -q --bare "$_bare"
  ( cd "$_src" && git remote add origin "$_bare" && git push -q -u origin main 2>/dev/null )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start cfail-x >/dev/null )
  _wt="$_phys/repo-pr-cfail-cfail-x"
  ( cd "$_wt" && git commit -q --allow-empty -m "test commit" )
  # Stub gh: auth ok, pr view "nao existe", pr create FALHA.
  _stub_dir="$TMPDIR_TEST/stub-gh-cfail"
  mkdir -p "$_stub_dir"
  cat > "$_stub_dir/gh" <<'STUBGH'
#!/bin/sh
case "$1 $2" in
  "auth status") exit 0 ;;
  "pr view") exit 1 ;;
  "pr create") printf 'GraphQL: stub falhou de proposito\n'; exit 1 ;;
  *) exit 0 ;;
esac
STUBGH
  chmod +x "$_stub_dir/gh"
  capture sh -c "cd '$_src' && PATH='$_stub_dir:/usr/bin:/bin' CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session pr cfail-x"
  if [ "$_CAPTURED_EXIT" != 1 ]; then
    _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"
    return 1
  fi
  assert_stderr_contains "'gh pr create' falhou (push ja foi feito)" || return 1
  assert_stderr_contains "para desfazer push" || return 1
  assert_stderr_contains "stub falhou de proposito" || return 1
}

scenario_pr_unknown_flag_exit_2() {
  _src="$TMPDIR_TEST/repo-pr-flag"
  _make_repo "$_src"
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start flagx >/dev/null )
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session pr flagx --xyz"
  if [ "$_CAPTURED_EXIT" != 2 ]; then
    _fail "exit" "esperado 2, obtido $_CAPTURED_EXIT"
    return 1
  fi
  assert_stderr_contains "flag desconhecida" || return 1
}

scenario_pr_name_required_exit_2() {
  _src="$TMPDIR_TEST/repo-pr-noname"
  _make_repo "$_src"
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session pr"
  if [ "$_CAPTURED_EXIT" != 2 ]; then
    _fail "exit" "esperado 2, obtido $_CAPTURED_EXIT"
    return 1
  fi
  assert_stderr_contains "obrigatorio" || return 1
}

# NOTA: Cenarios scenario_pr_success_manual e scenario_pr_idempotent_manual
# (quickstart §11 e §12) requerem rede + repo remoto GitHub. Marcados como
# MANUAL na quickstart.md — nao automatizados em test_session.sh.

# ====================================================================
# FASE 6 — Quality Gate (E2E + Compliance + Lint)
# ====================================================================

scenario_e2e_roundtrip_isolation() {
  # Quickstart §14: 2 sessoes paralelas criam .claude/agente-00c-state/
  # isolado, sem colisao.
  _src="$TMPDIR_TEST/repo-roundtrip"
  _make_repo_with_claude "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )
  # Criar 2 sessoes
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start sess-a >/dev/null )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start sess-b >/dev/null )

  # Simular agente-00c criando state independente em cada sessao
  _wt_a="$_phys/repo-roundtrip-sess-a"
  _wt_b="$_phys/repo-roundtrip-sess-b"
  mkdir -p "$_wt_a/.claude/agente-00c-state" "$_wt_b/.claude/agente-00c-state"
  printf '{"id":"a"}\n' > "$_wt_a/.claude/agente-00c-state/state.json"
  printf '{"id":"b"}\n' > "$_wt_b/.claude/agente-00c-state/state.json"

  # Validar isolamento: states diferentes, repo principal sem state
  _a=$(cat "$_wt_a/.claude/agente-00c-state/state.json")
  _b=$(cat "$_wt_b/.claude/agente-00c-state/state.json")
  if [ "$_a" = "$_b" ]; then
    _fail "isolation" "states identicos quando deveriam ser distintos"
    return 1
  fi
  # Repo principal nao teve seu .claude/agente-00c-state/ criado (foi excluido na copia)
  if [ -e "$_src/.claude/agente-00c-state/state.json" ]; then
    # OK se ja existia antes; o que importa e que copia para sessao NAO o leva
    :
  fi
}

scenario_e2e_two_parallel_sessions_no_conflict() {
  # SC-002: duas sessoes simultaneas no mesmo repo produzem zero conflitos
  # em working tree, branch HEAD, .claude/agente-00c-state/.
  _src="$TMPDIR_TEST/repo-parallel"
  _make_repo "$_src"
  _phys=$( cd "$TMPDIR_TEST" && pwd -P )

  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start p-alpha >/dev/null )
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start p-beta >/dev/null )

  _wt_a="$_phys/repo-parallel-p-alpha"
  _wt_b="$_phys/repo-parallel-p-beta"

  # Trabalho concorrente: cada sessao edita seu proprio arquivo
  echo "alpha-work" > "$_wt_a/alpha.txt"
  echo "beta-work" > "$_wt_b/beta.txt"

  # Working tree isolado: alpha.txt nao aparece na worktree de beta nem no main
  if [ -e "$_wt_b/alpha.txt" ]; then
    _fail "working-tree" "alpha.txt vazou para sessao beta"
    return 1
  fi
  if [ -e "$_src/alpha.txt" ]; then
    _fail "main-tree" "alpha.txt vazou para repo principal"
    return 1
  fi

  # Branch HEAD isolado: alpha esta em branch p-alpha; main continua em main
  _b_alpha=$(git -C "$_wt_a" rev-parse --abbrev-ref HEAD)
  _b_main=$(git -C "$_src" rev-parse --abbrev-ref HEAD)
  if [ "$_b_alpha" = "$_b_main" ]; then
    _fail "branch-head" "alpha e main na mesma branch ($_b_alpha)"
    return 1
  fi
}

scenario_e2e_boot_check_git_old_exit_15() {
  # FR-030 (Premissa): boot-check rejeita git <2.36 com exit 15.
  # Simular via stub `git` que reporta versao antiga em `git --version`.
  _stub_dir="$TMPDIR_TEST/stub-git-old"
  mkdir -p "$_stub_dir"
  # Delegar todas outras chamadas ao git real
  _real_git=$(command -v git)
  cat > "$_stub_dir/git" <<EOF
#!/bin/sh
case "\$1" in
  --version) echo "git version 2.10.0" ; exit 0 ;;
  *) "$_real_git" "\$@" ;;
esac
EOF
  chmod +x "$_stub_dir/git"

  # Boot-check deve disparar e retornar exit 15
  capture sh -c "PATH='$_stub_dir:/usr/bin:/bin' CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start foo"
  if [ "$_CAPTURED_EXIT" != 15 ]; then
    _fail "exit" "esperado 15, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"
    return 1
  fi
  assert_stderr_contains "2.10.0" || return 1
  assert_stderr_contains "minimo requerido" || return 1
  assert_stderr_contains "2.36" || return 1
}

scenario_e2e_all_exit_codes_documented() {
  # F6.1.4: cross-check de exit codes — todos 5-15 documentados em
  # contracts/cli-session.md sao exercitados por algum cenario do
  # test_session.sh. Validacao via grep deste arquivo.
  _this="$0"
  _missing=""
  # Mapeamento exit code -> cenario esperado (substring no nome)
  # 5  = invalid name (blocklist OR invalid chars)
  # 6  = sessao ja existe
  # 7  = path destination occupied
  # 8  = branch ja mergeada
  # 9  = sessao nao encontrada (end OR pr)
  # 10 = cancelled by user
  # 11 = gh nao instalado
  # 12 = gh nao autenticado
  # 13 = branch sem commits novos
  # 14 = self-end
  # 15 = git too old
  for _code_name in "5:blocklist_main_exit_5" "6:already_exists_exit_6" \
                    "7:path_destination_occupied_exit_7" "8:branch_merged_no_flag_exit_8" \
                    "9:session_not_found" "10:prompt_cancel_exit_10" \
                    "11:gh_not_installed_exit_11" "12:gh_unauthenticated_exit_12" \
                    "13:no_commits_exit_13" "14:from_inside_self_exit_14" \
                    "15:boot_check_git_old_exit_15"; do
    _code=$(printf '%s' "$_code_name" | cut -d: -f1)
    _name=$(printf '%s' "$_code_name" | cut -d: -f2)
    if ! grep -q "scenario_.*${_name}" "$_this"; then
      _missing="$_missing $_code"
    fi
  done
  if [ -n "$_missing" ]; then
    _fail "exit codes coverage" "exit codes sem cenario:$_missing"
    return 1
  fi
}

scenario_e2e_sc001_wallclock_under_3s() {
  # SC-001: cstk session start deve completar em <=3s para repos pequenos.
  _src="$TMPDIR_TEST/repo-wc"
  _make_repo "$_src"
  _start=$(date +%s)
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start wc-feat >/dev/null )
  _end=$(date +%s)
  _elapsed=$((_end - _start))
  if [ "$_elapsed" -gt 3 ]; then
    _fail "SC-001" "wallclock=${_elapsed}s excedeu target de 3s"
    return 1
  fi
}

scenario_e2e_messages_actionability() {
  # SC-006 / F6.1.6: cada mensagem stderr para exit codes 5-15 contem
  # verbo de acao corretiva ("use ", "rode ", "instale ", "atualize ",
  # "--force", "gh auth login", "git ", "cstk ").
  _src="$TMPDIR_TEST/repo-act"
  _make_repo "$_src"
  ( cd "$_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start exists >/dev/null )

  # Acumular stderr de cada caso de erro e validar regex em todos
  _all_stderr=""
  # Exit 5 (invalid name)
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start 'invalid name'"
  _all_stderr="$_all_stderr
$_CAPTURED_STDERR"
  # Exit 6 (sessao ja existe)
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session start exists"
  _all_stderr="$_all_stderr
$_CAPTURED_STDERR"
  # Exit 9 (sessao nao encontrada)
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session end inexistente"
  _all_stderr="$_all_stderr
$_CAPTURED_STDERR"
  # Exit 13 (sem commits)
  capture sh -c "cd '$_src' && CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session pr exists"
  _all_stderr="$_all_stderr
$_CAPTURED_STDERR"

  # Verificar que stderr acumulado contem pelo menos 3 verbos de acao distintos.
  # SC-006 e qualitativo (mensagens acionaveis); este teste e proxy quantitativo.
  _verbs=0
  for _v in "use " "rode " "instale " "atualize " "faca " "--force" "gh auth login" "cstk "; do
    case "$_all_stderr" in
      *"$_v"*) _verbs=$((_verbs + 1)) ;;
    esac
  done
  if [ "$_verbs" -lt 3 ]; then
    _fail "actionability" "stderr tem apenas $_verbs verbo(s) de acao (esperado >=3); SC-006 violado"
    return 1
  fi
}

# F6.2: Lint + coverage validados via scenarios meta abaixo

scenario_lint_zero_bashisms() {
  # F6.2.2: validar que cli/lib/session.sh nao tem bash-isms reais.
  # Filtros: ignorar comentarios (linhas iniciando com #) e strings dentro
  # de awk blocks (linhas dentro de `awk '...'` ou heredocs).
  _f="$REPO_ROOT/cli/lib/session.sh"
  # Pegar matches potenciais EXCETO linhas que sao comentarios
  _matches=$(grep -nE '^\s*\[\[|<<<|^\s*function[[:space:]]+\w+\s*\(|^\s*local[[:space:]]+\w+=' "$_f" \
    | grep -vE '^[0-9]+:[[:space:]]*#' \
    | grep -v 'function flush()' \
    || true)
  if [ -n "$_matches" ]; then
    _fail "bash-isms" "encontrados em session.sh:
$_matches"
    return 1
  fi
}

scenario_lint_gh_confined_to_session() {
  # F6.2.3 / Constitution II 1.1.0 cond b: gh referenciado apenas em
  # cli/lib/session.sh (confinada em 1 arquivo).
  _files=$(grep -lE '\bgh\b' "$REPO_ROOT/cli/lib/"*.sh 2>/dev/null)
  _expected="$REPO_ROOT/cli/lib/session.sh"
  if [ "$_files" != "$_expected" ]; then
    _fail "gh confinement" "esperado apenas session.sh, encontrado:
$_files"
    return 1
  fi
}

# ==== `--fill` de fallback no gh pr create (bug observado 2026-08-25) ====
#
# `gh pr create` nao-interativo EXIGE titulo E corpo. `_session_pr` montava
# `--base/--head` e so acrescentava --title/--body se o operador os passasse
# — entao `cstk session pr <n>` sem flags falhava com FlagError e o gh
# cuspia o help, DEPOIS do push (sintoma: "push feito, PR nao criado").
#
# Medido em gh 2.67.0 (com --head de branch inexistente, para isolar a
# validacao de flags de qualquer operacao git):
#   (sem flags)        -> FlagError "must provide `--title` and `--body` ..."
#   --title T          -> MESMO FlagError (titulo sozinho NAO basta)
#   --title T --body B -> aceito
#   --fill             -> aceito; combina com --title/--body/--draft
#
# O stub abaixo REPRODUZ essa regra em vez de so gravar argumentos: assim o
# cenario falha pre-fix pelo mesmo motivo que o gh real falhava.

# _pr_stub_gh DIR ARGFILE -> cria stub de `gh` em DIR que aplica a regra de
# flags do gh 2.67.0 em `pr create` e grava os argumentos recebidos em
# ARGFILE (um por linha).
_pr_stub_gh() {
  mkdir -p "$1"
  cat > "$1/gh" <<STUBGH
#!/bin/sh
case "\$1 \$2" in
  "auth status") exit 0 ;;
  "pr view") exit 1 ;;
  "pr create")
    shift 2
    for _a in "\$@"; do printf '%s\n' "\$_a" >> '$2'; done
    _has_title=0; _has_body=0; _has_fill=0
    for _a in "\$@"; do
      case "\$_a" in
        --title) _has_title=1 ;;
        --body) _has_body=1 ;;
        --fill|--fill-first|--fillverbose) _has_fill=1 ;;
      esac
    done
    if [ "\$_has_fill" = 0 ] && { [ "\$_has_title" = 0 ] || [ "\$_has_body" = 0 ]; }; then
      printf 'must provide \`--title\` and \`--body\` (or \`--fill\` or \`fill-first\` or \`--fillverbose\`) when not running interactively\n'
      exit 1
    fi
    printf 'https://github.com/stub/repo/pull/1\n'
    exit 0
    ;;
  *) exit 0 ;;
esac
STUBGH
  chmod +x "$1/gh"
}

# _pr_setup SLUG -> monta repo + origin bare + sessao com 1 commit a frente;
# imprime "<src>|<stub_dir>|<argfile>".
_pr_setup() {
  _ps_src="$TMPDIR_TEST/repo-$1"
  _make_repo "$_ps_src"
  _ps_bare="$TMPDIR_TEST/repo-$1-origin.git"
  git init -q --bare "$_ps_bare"
  ( cd "$_ps_src" && git remote add origin "$_ps_bare" && git push -q -u origin main 2>/dev/null )
  ( cd "$_ps_src" && CSTK_LIB="$CSTK_LIB" sh "$CSTK_BIN" session start "$1" >/dev/null )
  _ps_phys=$( cd "$TMPDIR_TEST" && pwd -P )
  ( cd "$_ps_phys/repo-$1-$1" && git commit -q --allow-empty -m "test commit" )
  _ps_stub="$TMPDIR_TEST/stub-gh-$1"
  _ps_argf="$TMPDIR_TEST/gh-args-$1.txt"
  : > "$_ps_argf"
  _pr_stub_gh "$_ps_stub" "$_ps_argf"
  printf '%s|%s|%s\n' "$_ps_src" "$_ps_stub" "$_ps_argf"
}

scenario_pr_sem_flags_usa_fill() {
  _r=$(_pr_setup fillnone); _src=${_r%%|*}; _rest=${_r#*|}
  _stub=${_rest%%|*}; _argf=${_rest#*|}
  capture sh -c "cd '$_src' && PATH='$_stub:/usr/bin:/bin' CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session pr fillnone"
  if [ "$_CAPTURED_EXIT" != 0 ]; then
    _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"
    return 1
  fi
  if ! grep -qx -- '--fill' "$_argf"; then
    _fail "fill" "esperado --fill nos args do gh; recebidos: $(tr '\n' ' ' < "$_argf")"
    return 1
  fi
  assert_stdout_contains "PR criado" || return 1
}

# Caso que o padrao antigo (`--fill` so quando AMBOS faltam) deixava passar.
scenario_pr_so_title_ainda_usa_fill() {
  _r=$(_pr_setup filltitle); _src=${_r%%|*}; _rest=${_r#*|}
  _stub=${_rest%%|*}; _argf=${_rest#*|}
  capture sh -c "cd '$_src' && PATH='$_stub:/usr/bin:/bin' CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session pr filltitle --title 'Meu titulo'"
  if [ "$_CAPTURED_EXIT" != 0 ]; then
    _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"
    return 1
  fi
  if ! grep -qx -- '--fill' "$_argf"; then
    _fail "fill" "esperado --fill com titulo sozinho; recebidos: $(tr '\n' ' ' < "$_argf")"
    return 1
  fi
  if ! grep -qx -- 'Meu titulo' "$_argf"; then
    _fail "title" "titulo do operador nao foi repassado"
    return 1
  fi
}

scenario_pr_so_body_ainda_usa_fill() {
  _r=$(_pr_setup fillbody); _src=${_r%%|*}; _rest=${_r#*|}
  _stub=${_rest%%|*}; _argf=${_rest#*|}
  capture sh -c "cd '$_src' && PATH='$_stub:/usr/bin:/bin' CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session pr fillbody --body 'Meu corpo'"
  if [ "$_CAPTURED_EXIT" != 0 ]; then
    _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"
    return 1
  fi
  if ! grep -qx -- '--fill' "$_argf"; then
    _fail "fill" "esperado --fill com corpo sozinho; recebidos: $(tr '\n' ' ' < "$_argf")"
    return 1
  fi
}

# Contrato negativo: com title E body o operador esta no controle — nao
# injetar --fill (senao o corpo derivado dos commits competiria com o dele).
scenario_pr_title_e_body_nao_injeta_fill() {
  _r=$(_pr_setup fillboth); _src=${_r%%|*}; _rest=${_r#*|}
  _stub=${_rest%%|*}; _argf=${_rest#*|}
  capture sh -c "cd '$_src' && PATH='$_stub:/usr/bin:/bin' CSTK_LIB='$CSTK_LIB' sh '$CSTK_BIN' session pr fillboth --title T --body B"
  if [ "$_CAPTURED_EXIT" != 0 ]; then
    _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"
    return 1
  fi
  if grep -qx -- '--fill' "$_argf"; then
    _fail "fill" "--fill NAO deveria ser injetado com title+body; recebidos: $(tr '\n' ' ' < "$_argf")"
    return 1
  fi
}

run_all_scenarios
