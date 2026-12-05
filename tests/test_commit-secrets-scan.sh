#!/bin/sh
# test_commit-secrets-scan.sh — cobre
# plugins/cstk/skills/agente-00c-runtime/scripts/commit-secrets-scan.sh
# (issue #257, item 3: segredos no que vai entrar num commit).
#
# gitleaks e substituido por um stub deterministico (tests/lib/gitleaks-stub.sh)
# via $CSTK_GITLEAKS_BIN: o CI nao tem o binario, e as regras do real mudam
# entre versoes. Um unico cenario exercita o gitleaks real quando ele existe
# na maquina, com o token gerado em tempo de execucao (nada parecido com
# segredo fica versionado neste arquivo).

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")" && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"
. "$TESTS_ROOT/lib/harness.sh"
. "$TESTS_ROOT/lib/gitleaks-stub.sh"

SCRIPT="$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/scripts/commit-secrets-scan.sh"

# _repo DIR -> repositorio git com um commit inicial (identidade local, sem
# depender da configuracao do host).
_repo() {
  mkdir -p "$1"
  git -C "$1" init -q
  git -C "$1" config user.email t@example.invalid
  git -C "$1" config user.name t
  git -C "$1" config commit.gpgsign false
  printf 'base\n' > "$1/base.txt"
  git -C "$1" add base.txt
  git -C "$1" commit -q -m init 2>/dev/null
}

# _stage_secret DIR FILE -> cria FILE com o marcador do stub e poe no stage.
_stage_secret() {
  mkdir -p "$(dirname "$1/$2")"
  printf 'token = STUB_SECRET\n' > "$1/$2"
  git -C "$1" add -- "$2"
}

# _setup -> repo em $R e stub em $STUB.
_setup() {
  R="$TMPDIR_TEST/r"
  _repo "$R"
  STUB=$(make_gitleaks_stub "$TMPDIR_TEST/stub")
}

_check() {
  capture env CSTK_GITLEAKS_BIN="$STUB" "$SCRIPT" check --command "$1" --root "$R"
}

_scan() {
  capture env CSTK_GITLEAKS_BIN="$STUB" "$SCRIPT" scan --root "$R" "$@"
}

_stub_calls() {
  if [ -f "$TMPDIR_TEST/stub/argv.log" ]; then
    wc -l < "$TMPDIR_TEST/stub/argv.log" | tr -d ' '
  else
    printf '0'
  fi
}

# ==== check: gatilho ====

scenario_check_comando_sem_commit_nao_varre() {
  _setup
  _stage_secret "$R" s.txt
  _check 'git status'
  [ "$_CAPTURED_EXIT" = 0 ] && [ -z "$_CAPTURED_STDOUT" ] \
    || { _fail "git status" "exit=$_CAPTURED_EXIT out=$_CAPTURED_STDOUT"; return 1; }
  [ "$(_stub_calls)" = 0 ] || { _fail "stub" "gitleaks nao deveria rodar fora de git commit"; return 1; }
}

scenario_check_texto_git_commit_em_outro_comando_nao_dispara() {
  _setup
  _stage_secret "$R" s.txt
  _check 'grep -rn "git commit" docs/'
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  [ "$(_stub_calls)" = 0 ] || { _fail "stub" "nao deveria rodar"; return 1; }
}

scenario_check_commit_com_segredo_no_stage_bloqueia() {
  _setup
  _stage_secret "$R" s.txt
  _check 'git commit -m "feat: x"'
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "categoria=commit-secrets —" || return 1
  assert_stderr_contains "s.txt: regra stub-secret" || return 1
  assert_stderr_contains "no stage" || return 1
  assert_stderr_contains '"stub-secret s.txt" em .claude/commit-secrets-allow' || return 1
}

scenario_check_commit_limpo_passa_em_silencio() {
  _setup
  printf 'ok\n' > "$R/c.txt"
  git -C "$R" add c.txt
  _check 'git commit -m "feat: x"'
  [ "$_CAPTURED_EXIT" = 0 ] && [ -z "$_CAPTURED_STDOUT" ] \
    || { _fail "limpo" "exit=$_CAPTURED_EXIT out=$_CAPTURED_STDOUT"; return 1; }
  [ "$(_stub_calls)" = 1 ] || { _fail "stub" "esperada 1 execucao (so o stage), obtido $(_stub_calls)"; return 1; }
}

# Forma usada pelo bloco de atomic-commit dos orquestradores.
scenario_check_git_dash_C_commit_dispara() {
  _setup
  _stage_secret "$R" s.txt
  _check 'git -C "$PAP" commit -m "$_msg" 2>/dev/null || true'
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_check_commit_dentro_de_subshell_e_sh_c_dispara() {
  _setup
  _stage_secret "$R" s.txt
  _check '( cd "$p" && git commit -m x )'
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "subshell" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
  _check "sh -c 'git commit -m x'"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "sh -c" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_check_outros_subcomandos_git_nao_disparam() {
  _setup
  _stage_secret "$R" s.txt
  for _cmd in 'git log --grep commit' 'git commit-tree abc' 'git add s.txt' 'git show HEAD'; do
    _check "$_cmd"
    [ "$_CAPTURED_EXIT" = 0 ] || { _fail "$_cmd" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  done
  [ "$(_stub_calls)" = 0 ] || { _fail "stub" "nao deveria rodar"; return 1; }
}

# ==== check: git add na mesma chamada ====

scenario_check_add_e_commit_na_mesma_chamada_negado() {
  _setup
  _check 'git add s.txt && git commit -m x'
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "categoria=commit-stage-inline" || return 1
  [ "$(_stub_calls)" = 0 ] || { _fail "stub" "negacao nao depende de varrer"; return 1; }
}

scenario_check_git_stage_e_commit_na_mesma_chamada_negado() {
  _setup
  _check 'git stage -A; git commit -qm x'
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "categoria=commit-stage-inline" || return 1
}

# O texto da mensagem vem DEPOIS do commit e nao conta como `git add`: sem
# isso, repetir o commit sozinho continuaria negado para sempre.
scenario_check_git_add_no_texto_da_mensagem_nao_nega() {
  _setup
  printf 'ok\n' > "$R/c.txt"
  git -C "$R" add c.txt
  _check 'git commit -m "docs: nao rodar git add depois; git add nunca"'
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "mensagem" "exit=$_CAPTURED_EXIT err=$_CAPTURED_STDERR"; return 1; }
  _check 'git commit -m x && git add depois.txt'
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "add depois do commit" "exit=$_CAPTURED_EXIT err=$_CAPTURED_STDERR"; return 1; }
}

# Bloco de atomic-commit: o stage vem do commit-mode.sh (que varre sozinho),
# e o comentario do bloco cita `git add -A` sem ser um comando.
scenario_check_bloco_atomic_commit_nao_e_negado_por_inline() {
  _setup
  _check 'commit-mode.sh stage-derived --state-dir x --projeto-alvo-path y
# 3. Staging por allowlist derivada (FR-014) — NUNCA `git add -A`.
  git -C "$PAP" commit -m "$_msg" 2>/dev/null || true'
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "bloco" "exit=$_CAPTURED_EXIT err=$_CAPTURED_STDERR"; return 1; }
}

scenario_check_sem_gitleaks_add_inline_nao_e_negado() {
  _setup
  capture env CSTK_GITLEAKS_BIN="$TMPDIR_TEST/nao-existe" "$SCRIPT" check \
    --command 'git add s.txt && git commit -m x' --root "$R"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_match '^skipped	gitleaks-absent	' || return 1
}

# ==== stage x working tree ====

scenario_check_segredo_nao_staged_em_arquivo_rastreado_bloqueia() {
  _setup
  printf 'x = STUB_SECRET\n' >> "$R/base.txt"
  _check 'git commit -am x'
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "base.txt: regra stub-secret" || return 1
  assert_stderr_contains "mudanca nao staged de arquivo rastreado" || return 1
}

scenario_scan_sem_include_unstaged_olha_so_o_stage() {
  _setup
  printf 'x = STUB_SECRET\n' >> "$R/base.txt"
  _scan
  [ "$_CAPTURED_EXIT" = 0 ] && [ -z "$_CAPTURED_STDOUT" ] \
    || { _fail "scan" "exit=$_CAPTURED_EXIT out=$_CAPTURED_STDOUT"; return 1; }
  _scan --include-unstaged
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "include-unstaged" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_match '^blocked	stub-secret	base\.txt	' || return 1
}

scenario_scan_segredo_no_stage_sai_em_tsv() {
  _setup
  _stage_secret "$R" src/s.txt
  _scan
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_match '^blocked	stub-secret	src/s\.txt	linha 1, no stage$' || return 1
}

scenario_arquivo_nao_rastreado_fora_do_stage_nao_e_varrido() {
  _setup
  printf 'x = STUB_SECRET\n' > "$R/solto.txt"
  _check 'git commit -m x'
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_repositorio_sem_commit_algum_varre_o_stage() {
  R="$TMPDIR_TEST/novo"
  mkdir -p "$R"
  git -C "$R" init -q
  STUB=$(make_gitleaks_stub "$TMPDIR_TEST/stub")
  _stage_secret "$R" s.txt
  _check 'git commit -m "primeiro"'
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_dois_achados_resumo_cita_o_restante() {
  _setup
  _stage_secret "$R" a.txt
  _stage_secret "$R" b.txt
  _check 'git commit -m x'
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "+1 outro(s) achado(s)" || return 1
}

# ==== gitleaks ausente / fora de git ====

scenario_gitleaks_ausente_sai_skipped_e_exit_0() {
  _setup
  _stage_secret "$R" s.txt
  capture env CSTK_GITLEAKS_BIN="$TMPDIR_TEST/nao-existe" "$SCRIPT" check \
    --command 'git commit -m x' --root "$R"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_match '^skipped	gitleaks-absent	-	gitleaks ausente' || return 1
  capture env CSTK_GITLEAKS_BIN="$TMPDIR_TEST/nao-existe" "$SCRIPT" scan --root "$R"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "scan" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_match '^skipped	gitleaks-absent	' || return 1
}

scenario_raiz_fora_de_git_sai_skipped() {
  STUB=$(make_gitleaks_stub "$TMPDIR_TEST/stub")
  R="$TMPDIR_TEST/sem-git"
  mkdir -p "$R"
  # GIT_CEILING_DIRECTORIES: o TMPDIR do teste pode morar dentro de um repo.
  capture env GIT_CEILING_DIRECTORIES="$TMPDIR_TEST" CSTK_GITLEAKS_BIN="$STUB" \
    "$SCRIPT" check --command 'git commit -m x' --root "$R"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_match '^skipped	not-a-git-repo	' || return 1
}

# ==== allowlist ====

scenario_allow_libera_e_emite_allowed() {
  _setup
  _stage_secret "$R" s.txt
  mkdir -p "$R/.claude"
  printf '# falso positivo conhecido\nstub-secret s.txt\n' > "$R/.claude/commit-secrets-allow"
  _check 'git commit -m x'
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  assert_stdout_match '^allowed	stub-secret	s\.txt	' || return 1
}

scenario_allow_curinga_com_glob_de_caminho() {
  _setup
  _stage_secret "$R" tests/fixtures/k.txt
  _stage_secret "$R" src/k.txt
  mkdir -p "$R/.claude"
  printf '* tests/*\n' > "$R/.claude/commit-secrets-allow"
  _scan
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1 (src/ nao coberto), obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_match '^allowed	stub-secret	tests/fixtures/k\.txt	' || return 1
  assert_stdout_match '^blocked	stub-secret	src/k\.txt	' || return 1
}

scenario_allow_de_outra_regra_nao_libera() {
  _setup
  _stage_secret "$R" s.txt
  mkdir -p "$R/.claude"
  printf 'outra-regra s.txt\n' > "$R/.claude/commit-secrets-allow"
  _check 'git commit -m x'
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_allow_versionado_no_git_e_ignorado() {
  _setup
  _stage_secret "$R" s.txt
  mkdir -p "$R/.claude"
  printf 'stub-secret s.txt\n' > "$R/.claude/commit-secrets-allow"
  git -C "$R" add -f .claude/commit-secrets-allow
  _check 'git commit -m x'
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "versionado no git e foi IGNORADO" || return 1
}

scenario_allow_file_explicito() {
  _setup
  _stage_secret "$R" s.txt
  printf 'stub-secret s.txt\n' > "$TMPDIR_TEST/allow"
  _scan --allow-file "$TMPDIR_TEST/allow"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_match '^allowed	stub-secret	s\.txt	' || return 1
}

# ==== politica do gitleaks ====

scenario_gitleaksignore_novo_bloqueia_por_policy_change() {
  _setup
  printf 's.txt:stub-secret:1\n' > "$R/.gitleaksignore"
  _check 'git commit -m x'
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "categoria=commit-secrets-policy-change" || return 1
  assert_stderr_contains ".gitleaksignore" || return 1
}

scenario_gitleaks_toml_modificado_bloqueia_por_policy_change() {
  _setup
  printf '[extend]\nuseDefault = true\n' > "$R/.gitleaks.toml"
  git -C "$R" add .gitleaks.toml
  git -C "$R" commit -q -m "politica" 2>/dev/null
  printf '[[allowlists]]\npaths = [".*"]\n' >> "$R/.gitleaks.toml"
  _scan
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_match '^blocked	policy-change	\.gitleaks\.toml	' || return 1
}

scenario_politica_igual_ao_head_nao_acusa() {
  _setup
  printf 'x.txt:stub-secret:1\n' > "$R/.gitleaksignore"
  git -C "$R" add .gitleaksignore
  git -C "$R" commit -q -m "politica" 2>/dev/null
  printf 'ok\n' > "$R/c.txt"
  git -C "$R" add c.txt
  _check 'git commit -m x'
  [ "$_CAPTURED_EXIT" = 0 ] && [ -z "$_CAPTURED_STDOUT" ] \
    || { _fail "politica limpa" "exit=$_CAPTURED_EXIT out=$_CAPTURED_STDOUT err=$_CAPTURED_STDERR"; return 1; }
}

scenario_policy_change_liberada_pelo_allow() {
  _setup
  printf 's.txt:stub-secret:1\n' > "$R/.gitleaksignore"
  mkdir -p "$R/.claude"
  printf 'policy-change .gitleaksignore\n' > "$R/.claude/commit-secrets-allow"
  _check 'git commit -m x'
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  assert_stdout_match '^allowed	policy-change	\.gitleaksignore	' || return 1
}

# `gitleaks:allow` na linha nao pode liberar o proprio commit.
scenario_comentario_gitleaks_allow_nao_libera() {
  _setup
  printf 'token = STUB_SECRET # gitleaks:allow\n' > "$R/s.txt"
  git -C "$R" add s.txt
  _check 'git commit -m x'
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT"; return 1; }
}

# ==== contrato com o gitleaks ====

scenario_flags_passadas_ao_gitleaks() {
  _setup
  _stage_secret "$R" s.txt
  _check 'git commit -m x'
  _argv=$(cat "$TMPDIR_TEST/stub/argv.log")
  for _flag in 'git --pre-commit --staged' '--redact' '--ignore-gitleaks-allow' \
               '--exit-code 101' '--timeout 2' '--report-format json' '--no-banner'; do
    case "$_argv" in
      *"$_flag"*) : ;;
      *) _fail "flag" "esperado '$_flag' em: $_argv"; return 1 ;;
    esac
  done
}

scenario_timeout_default_do_scan_e_override() {
  _setup
  _stage_secret "$R" s.txt
  _scan
  case "$(cat "$TMPDIR_TEST/stub/argv.log")" in
    *'--timeout 30'*) : ;;
    *) _fail "default" "esperado --timeout 30 no scan"; return 1 ;;
  esac
  rm -f "$TMPDIR_TEST/stub/argv.log"
  _scan --timeout-seconds 7
  case "$(cat "$TMPDIR_TEST/stub/argv.log")" in
    *'--timeout 7'*) : ;;
    *) _fail "override" "esperado --timeout 7"; return 1 ;;
  esac
}

scenario_gitleaks_com_erro_e_falha_do_mecanismo() {
  _setup
  _stage_secret "$R" s.txt
  printf 'error' > "$TMPDIR_TEST/stub/mode"
  _check 'git commit -m x'
  [ "$_CAPTURED_EXIT" = 3 ] || { _fail "exit" "esperado 3, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "falha do mecanismo: gitleaks retornou exit 1" || return 1
}

scenario_gitleaks_acima_do_tempo_diz_o_que_fazer() {
  _setup
  _stage_secret "$R" s.txt
  printf 'deadline' > "$TMPDIR_TEST/stub/mode"
  _check 'git commit -m x'
  [ "$_CAPTURED_EXIT" = 3 ] || { _fail "exit" "esperado 3, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "passou de 2s" || return 1
  assert_stderr_contains "commite em partes menores" || return 1
}

scenario_relatorio_ilegivel_e_falha_do_mecanismo() {
  _setup
  _stage_secret "$R" s.txt
  printf 'garbage' > "$TMPDIR_TEST/stub/mode"
  _check 'git commit -m x'
  [ "$_CAPTURED_EXIT" = 3 ] || { _fail "exit" "esperado 3, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "relatorio do gitleaks ilegivel" || return 1
}

scenario_exit_de_achado_com_relatorio_vazio_e_falha_do_mecanismo() {
  _setup
  _stage_secret "$R" s.txt
  printf 'empty' > "$TMPDIR_TEST/stub/mode"
  _check 'git commit -m x'
  [ "$_CAPTURED_EXIT" = 3 ] || { _fail "exit" "esperado 3, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "relatorio veio vazio" || return 1
}

# ==== uso ====

scenario_uso_incorreto() {
  capture "$SCRIPT"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "sem args" "esperado 2, obtido $_CAPTURED_EXIT"; return 1; }
  capture "$SCRIPT" scan
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "sem --root" "esperado 2, obtido $_CAPTURED_EXIT"; return 1; }
  capture "$SCRIPT" check --root "$TMPDIR_TEST"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "check sem --command" "esperado 2, obtido $_CAPTURED_EXIT"; return 1; }
  capture "$SCRIPT" scan --root "$TMPDIR_TEST" --timeout-seconds 0
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "timeout 0" "esperado 2, obtido $_CAPTURED_EXIT"; return 1; }
  capture "$SCRIPT" scan --root "$TMPDIR_TEST" --nao-existe
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "flag" "esperado 2, obtido $_CAPTURED_EXIT"; return 1; }
  capture "$SCRIPT" varrer --root "$TMPDIR_TEST"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "subcomando" "esperado 2, obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_raiz_inexistente_e_falha_do_mecanismo() {
  capture "$SCRIPT" scan --root "$TMPDIR_TEST/nao-existe"
  [ "$_CAPTURED_EXIT" = 3 ] || { _fail "exit" "esperado 3, obtido $_CAPTURED_EXIT"; return 1; }
}

# ==== gitleaks real (quando instalado) ====

# Token no formato de PAT do GitHub montado em tempo de execucao. Sem
# gitleaks na maquina (caso do CI) o cenario nao tem o que verificar.
scenario_gitleaks_real_bloqueia_token_no_stage() {
  command -v gitleaks >/dev/null 2>&1 || return 0
  R="$TMPDIR_TEST/real"
  _repo "$R"
  _tok="ghp_$(LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 36)"
  printf 'token = "%s"\n' "$_tok" > "$R/cfg.py"
  git -C "$R" add cfg.py
  capture env CSTK_GITLEAKS_BIN= "$SCRIPT" check --command 'git commit -m x' --root "$R"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "categoria=commit-secrets —" || return 1
  assert_stderr_contains "cfg.py" || return 1
  case "$_CAPTURED_STDERR$_CAPTURED_STDOUT" in
    *"$_tok"*) _fail "vazamento" "o token apareceu na saida do gate"; return 1 ;;
  esac
}

run_all_scenarios
exit $?
