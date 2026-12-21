#!/bin/sh
# test_parallel-launch.sh — cobre
# plugins/cstk/skills/agente-00c-runtime/scripts/parallel-launch.sh (tasks
# 2.3-2.5, feature roadmap-parallel-launch). Regra de ouro (tasks.md 2.5.4).
#
# Cobertura:
#   check-tmux: presente / ausente (exit 0 / exit 3)
#   emit: composicao automatica (com tmux) e degradada (sem tmux),
#         byte-comparabilidade do trecho `claude --name ... "..."` entre
#         os dois caminhos (contract §4, decisao de desenho)
#   emit: revalidacao de --feature (defesa em profundidade, contract §4.2)
#   emit: validacao de --coordinator-name (allowlist) + propagacao como
#         CSTK_COORDINATOR_NAME no prefixo env (issue #236)
#   emit: uso incorreto (--repo/--feature ausentes, flag desconhecida,
#         subcomando desconhecido)
#   guarda anti-duplicidade (TOCTOU-recompute, contract §4.2/2.6.4):
#         worktree ativa bloqueia (outcome=blocked-duplicate, feature
#         omitida da composicao); worktree encerrada libera
#   enforcement-log.jsonl: schema CHK125, scrub aplicado, best-effort
#   testes adversariais (2.7): nome de repo com espaco/aspa (quoting),
#         short-name malicioso (injecao) rejeitado pela revalidacao
#   emit --resume (issue #312): relancamento de filha com worktree e state,
#         mesmo prefixo de telemetria, --answer -> --resposta-bloqueio,
#         validacao antes de imprimir, combinacoes de modo invalidas
#   -h/--help

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")" && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"

. "$TESTS_ROOT/lib/harness.sh"

SCRIPT="$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/scripts/parallel-launch.sh"

# _pl_path_without_tmux: PATH com APENAS um diretorio de shims contendo
# symlinks para os comandos que o SUT e o harness precisam — `tmux`
# deliberadamente de fora.
#
# GOTCHA (queimou a tag v8.2.0 no CI): a versao anterior removia do PATH o
# diretorio onde `command -v tmux` resolvia. Isso funciona no macOS
# (`/opt/homebrew/bin`), mas NAO no Ubuntu do runner: la `tmux` esta em
# `/usr/bin` e `/bin` e symlink de `/usr/bin`, entao remover um segmento
# deixa o outro resolvendo o mesmo binario — o cenario "sem tmux" media, na
# verdade, o caminho COM tmux. Allowlist explicita e a unica forma portatil
# de garantir ausencia (mesmo racional de
# `feedback_test_path_stub_cannot_hide_usrbin`).
_pl_path_without_tmux() {
  _shim="$TMPDIR_TEST/nobin"
  mkdir -p "$_shim"
  # Comandos externos usados por parallel-launch.sh (git/sed/awk/grep/date/
  # dirname/basename/mkdir/cat/tr/cut/python3) + os que o harness usa dentro de
  # `capture` (mktemp/rm/sh/env). `tmux` NUNCA entra nesta lista.
  #
  # `python3` PRECISA entrar (issue #168): sem ele o shim escondia o sorteio
  # de porta e os cenarios de composicao degradada passavam a exercitar,
  # sem dizer, o caminho SEM telemetria — um falso-verde. A ausencia de
  # python3 tem cenario proprio (_pl_path_without_tmux_nor_python3).
  for _c in sh env git sed awk grep date dirname basename mkdir rm cat mktemp chmod ln find sort head tail tr wc cut python3; do
    _p=$(command -v "$_c" 2>/dev/null) || continue
    [ -e "$_shim/$_c" ] || ln -s "$_p" "$_shim/$_c" 2>/dev/null || :
  done
  printf '%s' "$_shim"
}

# _pl_path_without_tmux_nor_python3: como _pl_path_without_tmux, porem
# tambem SEM python3 — exercita a degradacao de telemetria (issue #168).
_pl_path_without_tmux_nor_python3() {
  _shim="$TMPDIR_TEST/nobin-nopy"
  mkdir -p "$_shim"
  for _c in sh env git sed awk grep date dirname basename mkdir rm cat mktemp chmod ln find sort head tail tr wc cut; do
    _p=$(command -v "$_c" 2>/dev/null) || continue
    [ -e "$_shim/$_c" ] || ln -s "$_p" "$_shim/$_c" 2>/dev/null || :
  done
  printf '%s' "$_shim"
}

# _pl_git_repo DIR: inicializa repo git minimo em DIR (commit inicial).
_pl_git_repo() {
  _d="$1"
  mkdir -p "$_d"
  (
    cd "$_d" || exit 1
    git init -q .
    # Identidade LOCAL do repo: o runner de CI nao tem ~/.gitconfig, e sem
    # isso `git commit` aborta com "Author identity unknown" (mesmo padrao
    # ja usado por test_commit-mode.sh / test_state-rw.sh).
    git config user.email "test@test.local"
    git config user.name "cstk test"
    git commit -q --allow-empty -m init
  )
}

# ==== check-tmux ====

scenario_check_tmux_presente() {
  command -v tmux >/dev/null 2>&1 || { _fail "pre-requisito ausente" "tmux nao instalado nesta maquina — scenario pulado via ERROR"; return 2; }
  capture "$SCRIPT" check-tmux
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0 (tmux presente)" "obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_check_tmux_ausente() {
  _fake=$(_pl_path_without_tmux)
  _old_path=$PATH
  PATH="$_fake"
  capture "$SCRIPT" check-tmux
  PATH=$_old_path
  [ "$_CAPTURED_EXIT" = 3 ] || { _fail "exit esperado 3 (tmux ausente)" "obtido $_CAPTURED_EXIT"; return 1; }
}

# ==== emit: composicao automatica (tmux) ====

scenario_emit_composicao_com_tmux() {
  command -v tmux >/dev/null 2>&1 || { _fail "pre-requisito ausente" "tmux nao instalado"; return 2; }
  _repo="$TMPDIR_TEST/repo-tmux"
  mkdir -p "$_repo"

  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "cstk session start auth-basica" || return 1
  assert_stdout_contains "tmux split-window -c \"$_repo-auth-basica\" -P -F '#{pane_id}'" || return 1
  assert_stdout_contains "claude --name \"cstk-feature/auth-basica\" '/feature-00c \"auth-basica\" auth-basica'" || return 1
  # nunca new-window: a leva paralela vive em panes do window da coordenadora
  assert_stdout_not_contains "tmux new-window" || return 1
}

scenario_emit_multiplas_features_em_ordem() {
  command -v tmux >/dev/null 2>&1 || { _fail "pre-requisito ausente" "tmux nao instalado"; return 2; }
  _repo="$TMPDIR_TEST/repo-multi"
  mkdir -p "$_repo"

  capture "$SCRIPT" emit --repo "$_repo" --feature primeira --feature segunda
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  _pos_primeira=$(printf '%s' "$_CAPTURED_STDOUT" | grep -n "session start primeira" | cut -d: -f1)
  _pos_segunda=$(printf '%s' "$_CAPTURED_STDOUT" | grep -n "session start segunda" | cut -d: -f1)
  [ -n "$_pos_primeira" ] && [ -n "$_pos_segunda" ] || { _fail "ambas as features deveriam aparecer" "$_CAPTURED_STDOUT"; return 1; }
  [ "$_pos_primeira" -lt "$_pos_segunda" ] || { _fail "ordem das features deveria ser preservada" "$_CAPTURED_STDOUT"; return 1; }
}

# ==== emit: composicao degradada (sem tmux) + byte-comparabilidade ====

scenario_emit_composicao_degradada_sem_tmux() {
  _fake=$(_pl_path_without_tmux)
  _repo="$TMPDIR_TEST/repo-degradado"
  mkdir -p "$_repo"

  _old_path=$PATH
  PATH="$_fake"
  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica
  PATH=$_old_path
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "cstk session start auth-basica" || return 1
  assert_stdout_not_contains "tmux new-window" || return 1
  assert_stdout_not_contains "tmux split-window" || return 1
  # issue #168: a composicao vem prefixada por `env ...` com a porta da filha.
  assert_stdout_match "cd \"$_repo-auth-basica\" && env CLAUDE_CODE_ENABLE_TELEMETRY=1 [^ ]* OTEL_EXPORTER_PROMETHEUS_PORT=[0-9]+ [^ ]* claude --name \"cstk-feature/auth-basica\" '/feature-00c \"auth-basica\" auth-basica'" || return 1
}

scenario_emit_trecho_claude_identico_com_e_sem_tmux() {
  command -v tmux >/dev/null 2>&1 || { _fail "pre-requisito ausente" "tmux nao instalado"; return 2; }
  _repo="$TMPDIR_TEST/repo-comparavel"
  mkdir -p "$_repo"

  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0 (com tmux)" "obtido $_CAPTURED_EXIT"; return 1; }
  _com_tmux_trecho=$(printf '%s' "$_CAPTURED_STDOUT" | grep -o 'claude --name.*$')

  _fake=$(_pl_path_without_tmux)
  _old_path=$PATH
  PATH="$_fake"
  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica
  PATH=$_old_path
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0 (sem tmux)" "obtido $_CAPTURED_EXIT"; return 1; }
  _sem_tmux_trecho=$(printf '%s' "$_CAPTURED_STDOUT" | grep -o 'claude --name.*$')

  [ "$_com_tmux_trecho" = "$_sem_tmux_trecho" ] || {
    _fail "trecho claude --name deveria ser byte-identico" "com-tmux=[$_com_tmux_trecho] sem-tmux=[$_sem_tmux_trecho]"
    return 1
  }
}

# ==== emit: revalidacao de --feature (defesa em profundidade) ====

scenario_emit_feature_maiuscula_rejeitada() {
  _repo="$TMPDIR_TEST/repo-inv1"
  mkdir -p "$_repo"
  capture "$SCRIPT" emit --repo "$_repo" --feature "Auth-Basica"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit esperado 2 (feature maiuscula)" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "invalido" || return 1
}

scenario_emit_feature_vazia_apos_flag_falta_valor() {
  _repo="$TMPDIR_TEST/repo-inv2"
  mkdir -p "$_repo"
  capture "$SCRIPT" emit --repo "$_repo" --feature
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit esperado 2 (--feature sem valor)" "obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_emit_feature_maior_que_64_chars_rejeitada() {
  _repo="$TMPDIR_TEST/repo-inv3"
  mkdir -p "$_repo"
  _longo=$(printf 'a%.0s' $(seq 1 65))
  capture "$SCRIPT" emit --repo "$_repo" --feature "$_longo"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit esperado 2 (feature > 64 chars)" "obtido $_CAPTURED_EXIT"; return 1; }
}

# ==== emit: --coordinator-name ====

scenario_emit_coordinator_name_valido_propagado_no_env() {
  # issue #236: o nome validado chega a filha (antes era descartado e a
  # filha notificava a convencao cstk-coord/<repo>, mesmo com outro nome).
  _repo="$TMPDIR_TEST/repo-coord-ok"
  mkdir -p "$_repo"
  CSTK_TELEMETRY_AUTO=0 capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica --coordinator-name "cstk-coord/main"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"; return 1; }
  # sem telemetria o prefixo env existe so por causa da coordenadora
  assert_stdout_contains 'env CSTK_COORDINATOR_NAME=cstk-coord/main claude --name "cstk-feature/auth-basica"' || return 1
  case "$_CAPTURED_STDERR" in *"sem --coordinator-name"*) _fail "stderr nao deveria conter" "sem --coordinator-name"; return 1 ;; esac
}

scenario_emit_sem_coordinator_name_avisa_convencao() {
  _repo="$TMPDIR_TEST/organizer"
  mkdir -p "$_repo"
  CSTK_TELEMETRY_AUTO=0 capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "/rename cstk-coord/organizer" || return 1
  assert_stdout_not_contains "CSTK_COORDINATOR_NAME" || return 1
}

scenario_emit_coordinator_name_invalido_rejeitado() {
  _repo="$TMPDIR_TEST/repo-coord-bad"
  mkdir -p "$_repo"
  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica --coordinator-name "nome-qualquer"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit esperado 2 (coordinator-name mal-formado)" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "coordinator-name" || return 1
}

# ==== emit: uso incorreto ====

scenario_emit_sem_repo_exit2() {
  capture "$SCRIPT" emit --feature auth-basica
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit esperado 2 (--repo ausente)" "obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_emit_sem_feature_exit2() {
  _repo="$TMPDIR_TEST/repo-sem-feature"
  mkdir -p "$_repo"
  capture "$SCRIPT" emit --repo "$_repo"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit esperado 2 (--feature ausente)" "obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_emit_flag_desconhecida_exit2() {
  _repo="$TMPDIR_TEST/repo-flag"
  mkdir -p "$_repo"
  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica --bogus-flag
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit esperado 2 (flag desconhecida)" "obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_subcomando_desconhecido_exit2() {
  capture "$SCRIPT" bogus-subcommand
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit esperado 2 (subcomando desconhecido)" "obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_sem_subcomando_exit2() {
  capture "$SCRIPT"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit esperado 2 (sem subcomando)" "obtido $_CAPTURED_EXIT"; return 1; }
}

# ==== guarda anti-duplicidade (TOCTOU-recompute, contract §4.2/2.6.4) ====

scenario_guarda_worktree_ativa_bloqueia() {
  command -v git >/dev/null 2>&1 || { _fail "pre-requisito ausente" "git nao encontrado"; return 2; }
  command -v tmux >/dev/null 2>&1 || { _fail "pre-requisito ausente" "tmux nao instalado"; return 2; }
  _repo="$TMPDIR_TEST/repo-guarda-ativa"
  _pl_git_repo "$_repo"
  (
    cd "$_repo" || exit 1
    git branch feature-ativa
    git worktree add -q "../repo-guarda-ativa-feature-ativa" feature-ativa
  )

  capture "$SCRIPT" emit --repo "$_repo" --feature feature-ativa --feature feature-livre
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0 (guarda bloqueia, nao aborta)" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_not_contains "session start feature-ativa" || return 1
  assert_stdout_contains "session start feature-livre" || return 1
  assert_stderr_contains "feature-ativa" || return 1
  assert_stderr_contains "bloqueado" || return 1

  _log="$_repo/.claude/enforcement-log.jsonl"
  [ -f "$_log" ] || { _fail "enforcement-log.jsonl deveria existir" ""; return 1; }
  grep -q '"short_name":"feature-ativa".*"outcome":"blocked-duplicate"' "$_log" \
    || { _fail "log deveria conter outcome=blocked-duplicate para feature-ativa" "$(cat "$_log")"; return 1; }
  grep -q '"short_name":"feature-livre".*"outcome":"launched"' "$_log" \
    || { _fail "log deveria conter outcome=launched para feature-livre" "$(cat "$_log")"; return 1; }

  git -C "$_repo" worktree remove --force "../repo-guarda-ativa-feature-ativa" >/dev/null 2>&1 || :
}

scenario_guarda_worktree_encerrada_libera() {
  command -v git >/dev/null 2>&1 || { _fail "pre-requisito ausente" "git nao encontrado"; return 2; }
  _repo="$TMPDIR_TEST/repo-guarda-livre"
  _pl_git_repo "$_repo"
  # Nenhuma worktree criada para "feature-recuperada" — simula recuperacao
  # apos `cstk session end` (CHK006): a feature volta a ser candidata.

  capture "$SCRIPT" emit --repo "$_repo" --feature feature-recuperada
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "session start feature-recuperada" || return 1
}

scenario_guarda_repo_invalido_nao_e_erro_fatal() {
  capture "$SCRIPT" emit --repo "$TMPDIR_TEST/repo-nao-existe" --feature auth-basica
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "repo invalido nao deveria ser erro fatal" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "session start auth-basica" || return 1
}

# ==== enforcement-log.jsonl ====

scenario_enforcement_log_registra_launched() {
  command -v tmux >/dev/null 2>&1 || { _fail "pre-requisito ausente" "tmux nao instalado"; return 2; }
  _repo="$TMPDIR_TEST/repo-log-ok"
  mkdir -p "$_repo"
  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }

  _log="$_repo/.claude/enforcement-log.jsonl"
  [ -f "$_log" ] || { _fail "enforcement-log.jsonl deveria ter sido criado" ""; return 1; }
  grep -q '"source":"parallel-launch"' "$_log" || { _fail "campo source ausente" "$(cat "$_log")"; return 1; }
  grep -q '"outcome":"launched"' "$_log" || { _fail "outcome=launched ausente" "$(cat "$_log")"; return 1; }
  grep -q '"short_name":"auth-basica"' "$_log" || { _fail "short_name ausente" "$(cat "$_log")"; return 1; }
}

scenario_enforcement_log_registra_blocked_invalid_feature() {
  _repo="$TMPDIR_TEST/repo-log-invalid"
  mkdir -p "$_repo"
  capture "$SCRIPT" emit --repo "$_repo" --feature "INVALIDO"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit esperado 2" "obtido $_CAPTURED_EXIT"; return 1; }

  _log="$_repo/.claude/enforcement-log.jsonl"
  [ -f "$_log" ] || { _fail "enforcement-log.jsonl deveria ter sido criado mesmo em recusa" ""; return 1; }
  grep -q '"outcome":"blocked-invalid-feature"' "$_log" \
    || { _fail "outcome=blocked-invalid-feature ausente" "$(cat "$_log")"; return 1; }
}

# ==== emit: prompt no formato REAL de /feature-00c (descricao + short) ====
#
# Defeito corrigido: `/feature-00c <SHORT>` fazia o short-name ser lido
# como DESCRICAO pelo command (feature-00c.md:113-115) e o short-name real
# ser re-derivado pelo specify — divergindo da worktree/branch criada por
# `cstk session start <SHORT>`.

# Cria um roadmap minimo (contracts/roadmap-artifact.md §2) em REPO/docs.
_pl_write_roadmap() {
  mkdir -p "$1/docs"
  cat >"$1/docs/roadmap.md" <<'EOF'
# Roadmap: teste

## Features

### 1. auth-basica

- **short-name**: `auth-basica`
- **ordem**: 1
- **depende-de**: -

**Descricao**: Autenticacao por e-mail e senha, com sessao assinada
e recuperacao por link expiravel.

**Justificativa**: base das demais.

### 2. perfil-usuario

- **short-name**: `perfil-usuario`
- **ordem**: 2
- **depende-de**: `auth-basica`

**Descricao**: Edicao de perfil com "aspas", $VAR, `crase`, ; e | para
exercitar a sanitizacao.
EOF
}

scenario_emit_prompt_traz_descricao_do_roadmap() {
  _repo="$TMPDIR_TEST/repo-desc-roadmap"
  mkdir -p "$_repo"
  _pl_write_roadmap "$_repo"

  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains '/feature-00c "Autenticacao por e-mail e senha, com sessao assinada e recuperacao por link expiravel." auth-basica' || return 1
}

scenario_emit_prompt_pina_short_name_posicional() {
  _repo="$TMPDIR_TEST/repo-desc-pin"
  mkdir -p "$_repo"
  _pl_write_roadmap "$_repo"

  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  # o short-name DEVE ser o ultimo token do prompt (2o posicional), nunca
  # o unico argumento
  assert_stdout_match "/feature-00c \"[^\"]+\" auth-basica'" || return 1
  assert_stdout_not_contains "/feature-00c auth-basica" || return 1
}

scenario_emit_description_explicita_vence_roadmap() {
  _repo="$TMPDIR_TEST/repo-desc-explicita"
  mkdir -p "$_repo"
  _pl_write_roadmap "$_repo"

  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica --description "Descricao vinda do operador"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains '/feature-00c "Descricao vinda do operador" auth-basica' || return 1
  assert_stdout_not_contains "Autenticacao por e-mail" || return 1
}

scenario_emit_description_pareia_com_a_feature_anterior() {
  _repo="$TMPDIR_TEST/repo-desc-pareia"
  mkdir -p "$_repo"

  capture "$SCRIPT" emit --repo "$_repo" \
    --feature primeira --description "Desc da primeira" \
    --feature segunda --description "Desc da segunda"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains '/feature-00c "Desc da primeira" primeira' || return 1
  assert_stdout_contains '/feature-00c "Desc da segunda" segunda' || return 1
}

scenario_emit_description_sem_feature_antes_exit2() {
  _repo="$TMPDIR_TEST/repo-desc-orfa"
  mkdir -p "$_repo"

  capture "$SCRIPT" emit --repo "$_repo" --description "orfa" --feature auth-basica
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit esperado 2 (--description sem --feature antes)" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "--description" || return 1
}

scenario_emit_sem_roadmap_cai_no_short_name_com_aviso() {
  _repo="$TMPDIR_TEST/repo-desc-ausente"
  mkdir -p "$_repo"

  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0 (ausencia de descricao NAO e erro)" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains '/feature-00c "auth-basica" auth-basica' || return 1
  assert_stderr_contains "descricao ausente" || return 1
}

scenario_emit_roadmap_explicito_inexistente_nao_aborta() {
  _repo="$TMPDIR_TEST/repo-desc-roadmap-inexistente"
  mkdir -p "$_repo"

  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica --roadmap "$TMPDIR_TEST/nao-existe.md"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0 (roadmap inexistente e best-effort)" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains '/feature-00c "auth-basica" auth-basica' || return 1
}

scenario_adversarial_descricao_do_roadmap_sanitizada() {
  _repo="$TMPDIR_TEST/repo-desc-adversarial"
  mkdir -p "$_repo"
  _pl_write_roadmap "$_repo"

  capture "$SCRIPT" emit --repo "$_repo" --feature perfil-usuario
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  # nenhuma aspa (simples ou dupla), crase, $ ou metacaractere de shell
  # pode sobreviver dentro do envelope '/feature-00c "..." <short>'
  _prompt=$(printf '%s' "$_CAPTURED_STDOUT" | sed -n "s/.*'\\/feature-00c \"\\(.*\\)\" perfil-usuario'.*/\\1/p")
  [ -n "$_prompt" ] || { _fail "prompt nao casou o envelope esperado" "$_CAPTURED_STDOUT"; return 1; }
  case "$_prompt" in
    *'"'*|*"'"*|*'`'*|*'$'*|*';'*|*'|'*|*'&'*|*'<'*|*'>'*|*"\\"*)
      _fail "descricao do roadmap deveria estar sanitizada" "[$_prompt]"; return 1 ;;
  esac
}

scenario_adversarial_descricao_explicita_com_injecao_sanitizada() {
  _repo="$TMPDIR_TEST/repo-desc-inj"
  mkdir -p "$_repo"

  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica \
    --description "fecha'; rm -rf / #\$(whoami) \`id\`"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_not_contains "\$(whoami)" || return 1
  assert_stdout_not_contains '`id`' || return 1
  # o envelope de aspas simples permanece integro (fecha so no fim)
  assert_stdout_match "claude --name \"cstk-feature/auth-basica\" '/feature-00c \"[^']*\" auth-basica'" || return 1
}

# _pl_prompt_of SHORT -> descricao dentro do envelope '/feature-00c "<D>" SHORT'
_pl_prompt_of() {
  printf '%s' "$_CAPTURED_STDOUT" | sed -n "s/.*'\\/feature-00c \"\\(.*\\)\" $1'.*/\\1/p"
}

scenario_emit_descricao_de_360_chars_passa_inteira() {
  # issue #235: o caso real (360 chars) era cortado em 300 no meio da palavra.
  _repo="$TMPDIR_TEST/repo-desc-360"
  mkdir -p "$_repo"
  _desc=$(printf 'palavra %.0s' $(seq 1 45))
  _desc="${_desc}fim-da-frase"
  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica --description "$_desc"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  _prompt=$(_pl_prompt_of auth-basica)
  [ "$_prompt" = "$_desc" ] || { _fail "descricao deveria passar inteira" "[$_prompt]"; return 1; }
  case "$_CAPTURED_STDERR" in *"cortada"*) _fail "stderr nao deveria conter" "cortada"; return 1 ;; esac
}

scenario_emit_descricao_longa_cortada_em_palavra_com_marcador_e_aviso() {
  _repo="$TMPDIR_TEST/repo-desc-longa"
  mkdir -p "$_repo/docs"
  _desc=$(printf 'abcdefghi %.0s' $(seq 1 200))
  printf '# Roadmap\n\n### 1. auth-basica\n\n**Descricao**: %s\n' "$_desc" > "$_repo/docs/roadmap.md"

  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  _prompt=$(_pl_prompt_of auth-basica)
  case "$_prompt" in
    *" abcdefghi [...] (descricao completa em docs/roadmap.md, entrada auth-basica)") : ;;
    *) _fail "corte deveria cair em fronteira de palavra, com marcador apontando o roadmap" "[$_prompt]"; return 1 ;;
  esac
  _body=${_prompt%% \[...\]*}
  _len=$(printf '%s' "$_body" | wc -c | tr -d ' ')
  [ "$_len" -le 1200 ] || { _fail "corpo acima do teto de 1200" "obtido $_len"; return 1; }
  assert_stderr_contains "descricao de auth-basica tem 1999 bytes" || return 1
}

scenario_emit_descricao_explicita_longa_marca_tamanho_original() {
  _repo="$TMPDIR_TEST/repo-desc-longa-explicita"
  mkdir -p "$_repo"
  _desc=$(printf 'xy %.0s' $(seq 1 500))
  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica --description "$_desc"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "[...] (descricao truncada de 1499 bytes)\" auth-basica'" || return 1
}

scenario_emit_descricao_longa_utf8_nao_quebra() {
  # Corte por byte nunca pode deixar caractere multibyte partido nem
  # derrubar o sed BSD com "illegal byte sequence".
  _repo="$TMPDIR_TEST/repo-desc-utf8"
  mkdir -p "$_repo"
  _desc=$(printf 'decisao %.0s' $(seq 1 100) | sed 's/decisao/decisão/g')
  _desc="${_desc}$(printf 'ação %.0s' $(seq 1 300))"
  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica --description "$_desc"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"; return 1; }
  case "$_CAPTURED_STDERR" in *"illegal byte"*) _fail "stderr nao deveria conter" "illegal byte"; return 1 ;; esac
  _prompt=$(_pl_prompt_of auth-basica)
  case "$_prompt" in
    *" ação [...] ("*) : ;;
    *) _fail "corte deveria terminar em palavra inteira" "[$(printf '%s' "$_prompt" | tail -c 80)]"; return 1 ;;
  esac
}

# ==== testes adversariais de injecao (2.7) ====

scenario_adversarial_nome_de_repo_com_espaco_e_aspa() {
  command -v tmux >/dev/null 2>&1 || { _fail "pre-requisito ausente" "tmux nao instalado"; return 2; }
  _repo="$TMPDIR_TEST/repo com espaco e \"aspa\""
  mkdir -p "$_repo"

  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0 (repo com espaco/aspa e valor legitimo, nao ataque de sintaxe)" "obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"; return 1; }
  # <WORKTREE> MUST estar entre aspas duplas (contract §4.1, INV-7) — a
  # aspa interna do nome do repo NAO deve fechar a aspa do -c prematuramente:
  # a linha inteira continua sendo um UNICO argumento entre -c "..." e -P.
  assert_stdout_match '\-c "[^"]*repo com espaco e .aspa.[^"]*-auth-basica" -P -F' || return 1
}

scenario_adversarial_short_name_malicioso_rejeitado() {
  _repo="$TMPDIR_TEST/repo-adv-short"
  mkdir -p "$_repo"

  for _malicioso in '$(rm -rf /)' 'auth; rm -rf /' 'auth`whoami`' '../../etc/passwd' 'auth basica' 'AUTH-BASICA'; do
    capture "$SCRIPT" emit --repo "$_repo" --feature "$_malicioso"
    [ "$_CAPTURED_EXIT" = 2 ] || { _fail "short-name malicioso deveria ser rejeitado (exit 2)" "valor=[$_malicioso] obtido=$_CAPTURED_EXIT stdout=$_CAPTURED_STDOUT"; return 1; }
    assert_stdout_not_contains "$_malicioso" || { _fail "valor malicioso nao deveria vazar para stdout" "$_malicioso"; return 1; }
  done
}

# ==== emit --reopen (issue #245) ====

# _pl_preserved_state REPO SHORT: simula o state deixado por `session end`.
_pl_preserved_state() {
  mkdir -p "$1/.claude/feature-00c-state/$2"
  echo db > "$1/.claude/feature-00c-state/$2/state.db"
}

scenario_emit_reopen_compoe_prompt_de_reabertura() {
  _repo="$TMPDIR_TEST/repo-reopen"
  mkdir -p "$_repo"
  _pl_preserved_state "$_repo" auth-basica
  _pl_write_roadmap "$_repo"

  capture "$SCRIPT" emit --repo "$_repo" --reopen --feature auth-basica \
    --description "Adicionar login por OTP"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "cstk session start auth-basica" || return 1
  assert_stdout_contains "claude --name \"cstk-feature/auth-basica\" '/feature-00c --reopen auth-basica \"Adicionar login por OTP\"'" || return 1
  # nunca a abertura normal, nem a descricao do roadmap
  assert_stdout_not_contains "/feature-00c \"" || return 1
  assert_stdout_not_contains "Autenticacao por e-mail" || return 1
  case "$_CAPTURED_STDERR" in *"sem state preservado"*) _fail "nao deveria avisar" "$_CAPTURED_STDERR"; return 1 ;; esac
}

scenario_emit_reopen_preserva_garantias_do_helper() {
  command -v tmux >/dev/null 2>&1 || { _fail "pre-requisito ausente" "tmux nao instalado"; return 2; }
  _repo="$TMPDIR_TEST/repo-reopen-garantias"
  mkdir -p "$_repo"
  _pl_preserved_state "$_repo" auth-basica

  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica --description "Incremento" \
    --reopen --tmux-target %70 --coordinator-name cstk-coord/meu-repo
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "tmux split-window -t %70 -c" || return 1
  assert_stdout_contains "CSTK_COORDINATOR_NAME=cstk-coord/meu-repo" || return 1
  assert_stdout_contains "'/feature-00c --reopen auth-basica \"Incremento\"'" || return 1
}

scenario_emit_reopen_sem_description_exit2_sem_stdout() {
  _repo="$TMPDIR_TEST/repo-reopen-sem-desc"
  mkdir -p "$_repo"
  _pl_write_roadmap "$_repo"

  capture "$SCRIPT" emit --repo "$_repo" --reopen \
    --feature primeira --description "ok" --feature auth-basica
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit esperado 2 (--reopen sem incremento)" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "--reopen exige --description" || return 1
  # nada impresso: nem a feature valida anterior (lote meio impresso)
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "stdout deveria ser vazio" "$_CAPTURED_STDOUT"; return 1; }
}

scenario_emit_reopen_description_so_metacaractere_exit2() {
  _repo="$TMPDIR_TEST/repo-reopen-meta"
  mkdir -p "$_repo"
  capture "$SCRIPT" emit --repo "$_repo" --reopen --feature auth-basica --description "\"\$;|"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit esperado 2 (vazio apos sanitizar)" "obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_emit_reopen_limite_500_caracteres() {
  _repo="$TMPDIR_TEST/repo-reopen-500"
  mkdir -p "$_repo"
  _pl_preserved_state "$_repo" auth-basica
  # 500 caracteres com acento (2 bytes cada): passa — o limite e em
  # caracteres, nao em bytes.
  _d500=$(printf 'á%.0s' $(seq 1 500))
  capture "$SCRIPT" emit --repo "$_repo" --reopen --feature auth-basica --description "$_d500"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "500 chars deveria passar" "exit $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "$_d500\"'" || return 1
  # 501: recusa, sem corte e sem stdout.
  capture "$SCRIPT" emit --repo "$_repo" --reopen --feature auth-basica --description "${_d500}x"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "501 chars deveria recusar" "exit $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "501 caracteres" || return 1
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "stdout deveria ser vazio" "$_CAPTURED_STDOUT"; return 1; }
}

scenario_emit_reopen_injecao_no_incremento_sanitizada() {
  _repo="$TMPDIR_TEST/repo-reopen-inj"
  mkdir -p "$_repo"
  _pl_preserved_state "$_repo" auth-basica
  capture "$SCRIPT" emit --repo "$_repo" --reopen --feature auth-basica \
    --description "fecha'; rm -rf / #\$(whoami) \`id\`"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_not_contains "\$(whoami)" || return 1
  assert_stdout_not_contains '`id`' || return 1
  assert_stdout_match "'/feature-00c --reopen auth-basica \"[^'\"]*\"'" || return 1
}

scenario_emit_reopen_sem_state_preservado_avisa() {
  _repo="$TMPDIR_TEST/repo-reopen-nostate"
  mkdir -p "$_repo"
  capture "$SCRIPT" emit --repo "$_repo" --reopen --feature auth-basica --description "Incremento"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0 (aviso, nao erro)" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "sem state preservado" || return 1
}

scenario_emit_reopen_state_so_em_rounds_nao_avisa() {
  _repo="$TMPDIR_TEST/repo-reopen-rounds"
  mkdir -p "$_repo/.claude/feature-00c-state/auth-basica/rounds/r01"
  echo db > "$_repo/.claude/feature-00c-state/auth-basica/rounds/r01/state.db"
  capture "$SCRIPT" emit --repo "$_repo" --reopen --feature auth-basica --description "Incremento"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  case "$_CAPTURED_STDERR" in *"sem state preservado"*) _fail "nao deveria avisar" "$_CAPTURED_STDERR"; return 1 ;; esac
}

scenario_emit_reopen_guarda_duplicidade_continua_valendo() {
  _repo="$TMPDIR_TEST/repo-reopen-dup"
  _pl_git_repo "$_repo"
  git -C "$_repo" worktree add -q -b auth-basica "$TMPDIR_TEST/repo-reopen-dup-auth-basica" 2>/dev/null \
    || { _fail "setup" "git worktree add falhou"; return 1; }
  capture "$SCRIPT" emit --repo "$_repo" --reopen --feature auth-basica --description "Incremento"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_not_contains "session start auth-basica" || return 1
  assert_stderr_contains "guarda anti-duplicidade" || return 1
}

# ==== emit --resume (issue #312) ====
#
# Caso real: a coordenadora relancou a filha a mao com /feature-00c-resume
# num pane de tmux, sem o prefixo env; o processo subiu sem exporter e 18
# ondas fecharam com otel_usage null. O modo --resume compoe essa linha com
# as mesmas garantias do lancamento original.

# _pl_resumable REPO SHORT: worktree derivada (<repo>-<short>) com state.
_pl_resumable() {
  mkdir -p "$1-$2/.claude/feature-00c-state/$2"
  echo db > "$1-$2/.claude/feature-00c-state/$2/state.db"
}

scenario_emit_resume_compoe_prompt_de_retomada() {
  _repo="$TMPDIR_TEST/repo-res"
  mkdir -p "$_repo"
  _pl_resumable "$_repo" auth-basica
  capture "$SCRIPT" emit --repo "$_repo" --resume --feature auth-basica
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "claude --name \"cstk-feature/auth-basica\" '/feature-00c-resume auth-basica'" || return 1
  # worktree ja existe: nada de session start (recusaria a worktree)
  assert_stdout_not_contains "cstk session start" || return 1
  assert_stdout_not_contains "/feature-00c \"" || return 1
}

scenario_emit_resume_leva_telemetria_e_coordenadora() {
  command -v python3 >/dev/null 2>&1 || { _fail "pre-requisito ausente" "python3"; return 2; }
  command -v tmux >/dev/null 2>&1 || { _fail "pre-requisito ausente" "tmux nao instalado"; return 2; }
  _repo="$TMPDIR_TEST/repo-res-otel"
  mkdir -p "$_repo"
  _pl_resumable "$_repo" auth-basica
  capture "$SCRIPT" emit --repo "$_repo" --resume --feature auth-basica \
    --tmux-target %70 --coordinator-name cstk-coord/meu-repo
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "tmux split-window -t %70 -c \"$_repo-auth-basica\"" || return 1
  assert_stdout_contains "env CLAUDE_CODE_ENABLE_TELEMETRY=1 OTEL_METRICS_EXPORTER=prometheus" || return 1
  assert_stdout_match "OTEL_EXPORTER_PROMETHEUS_PORT=[0-9]+ CSTK_OTEL_ENDPOINT=http://127\.0\.0\.1:[0-9]+/metrics" || return 1
  assert_stdout_contains "CSTK_COORDINATOR_NAME=cstk-coord/meu-repo claude --name" || return 1
}

scenario_emit_resume_answer_vira_resposta_bloqueio() {
  _repo="$TMPDIR_TEST/repo-res-ans"
  mkdir -p "$_repo"
  _pl_resumable "$_repo" auth-basica
  capture "$SCRIPT" emit --repo "$_repo" --resume --feature auth-basica \
    --answer "block-015: resolvido, siga pela FASE 5"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "'/feature-00c-resume auth-basica --resposta-bloqueio \"block-015: resolvido, siga pela FASE 5\"'" || return 1
  case "$_CAPTURED_STDERR" in *"perdeu aspas"*) _fail "nao deveria avisar" "$_CAPTURED_STDERR"; return 1 ;; esac
}

scenario_emit_resume_answer_com_injecao_sanitizada_e_avisa() {
  _repo="$TMPDIR_TEST/repo-res-inj"
  mkdir -p "$_repo"
  _pl_resumable "$_repo" auth-basica
  capture "$SCRIPT" emit --repo "$_repo" --resume --feature auth-basica \
    --answer "ok'; rm -rf / #\$(whoami) \`id\` \"PR\""
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_not_contains "\$(whoami)" || return 1
  assert_stdout_not_contains '`id`' || return 1
  assert_stdout_match "'/feature-00c-resume auth-basica --resposta-bloqueio \"[^'\"]*\"'" || return 1
  assert_stderr_contains "perdeu aspas ou metacaracteres" || return 1
}

scenario_emit_resume_sem_state_exit2_sem_stdout() {
  _repo="$TMPDIR_TEST/repo-res-nostate"
  mkdir -p "$_repo" "$_repo-segunda"
  _pl_resumable "$_repo" primeira
  capture "$SCRIPT" emit --repo "$_repo" --resume --feature primeira --feature segunda
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "exit esperado 2 (segunda sem state)" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "sem state.json nem state.db" || return 1
  # nada impresso: nem a filha valida anterior (lote meio impresso)
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "stdout deveria ser vazio" "$_CAPTURED_STDOUT"; return 1; }
}

scenario_emit_resume_answer_limite_4000_bytes() {
  _repo="$TMPDIR_TEST/repo-res-4000"
  mkdir -p "$_repo"
  _pl_resumable "$_repo" auth-basica
  _a4000=$(printf 'a%.0s' $(seq 1 4000))
  capture "$SCRIPT" emit --repo "$_repo" --resume --feature auth-basica --answer "$_a4000"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "4000 bytes deveria passar" "exit $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "$_a4000\"'" || return 1
  # 4001: recusa, sem corte e sem stdout.
  capture "$SCRIPT" emit --repo "$_repo" --resume --feature auth-basica --answer "${_a4000}b"
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "4001 bytes deveria recusar" "exit $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "4001 bytes" || return 1
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "stdout deveria ser vazio" "$_CAPTURED_STDOUT"; return 1; }
}

scenario_emit_resume_combinacoes_invalidas_exit2() {
  _repo="$TMPDIR_TEST/repo-res-combo"
  mkdir -p "$_repo"
  _pl_resumable "$_repo" auth-basica
  capture "$SCRIPT" emit --repo "$_repo" --resume --reopen --feature auth-basica --answer x
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "--resume + --reopen deveria ser exit 2" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "modos excludentes" || return 1
  capture "$SCRIPT" emit --repo "$_repo" --resume --feature auth-basica --description x
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "--resume + --description deveria ser exit 2" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "use --answer" || return 1
  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica --answer x
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "--answer sem --resume deveria ser exit 2" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "--answer so vale com --resume" || return 1
  capture "$SCRIPT" emit --repo "$_repo" --resume --answer x --feature auth-basica
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "--answer antes de --feature deveria ser exit 2" "obtido $_CAPTURED_EXIT"; return 1; }
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "stdout deveria ser vazio" "$_CAPTURED_STDOUT"; return 1; }
}

scenario_emit_resume_worktree_ativa_nao_bloqueia() {
  # Na retomada a worktree ativa e pre-requisito, nao duplicidade.
  _repo="$TMPDIR_TEST/repo-res-wt"
  _pl_git_repo "$_repo"
  git -C "$_repo" worktree add -q -b auth-basica "$_repo-auth-basica" 2>/dev/null \
    || { _fail "setup" "git worktree add falhou"; return 1; }
  _pl_resumable "$_repo" auth-basica
  capture "$SCRIPT" emit --repo "$_repo" --resume --feature auth-basica
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "'/feature-00c-resume auth-basica'" || return 1
  case "$_CAPTURED_STDERR" in *"guarda anti-duplicidade"*) _fail "nao deveria bloquear" "$_CAPTURED_STDERR"; return 1 ;; esac
}

scenario_emit_resume_enforcement_log_registra_resumed() {
  _repo="$TMPDIR_TEST/repo-res-log"
  mkdir -p "$_repo"
  _pl_resumable "$_repo" auth-basica
  capture "$SCRIPT" emit --repo "$_repo" --resume --feature auth-basica
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  _log="$_repo/.claude/enforcement-log.jsonl"
  [ -f "$_log" ] || { _fail "log ausente" "$_log"; return 1; }
  grep -q '"outcome":"resumed"' "$_log" || { _fail "outcome resumed ausente" "$(cat "$_log")"; return 1; }
  grep -q 'feature-00c-resume auth-basica' "$_log" || { _fail "command sem a linha de retomada" "$(cat "$_log")"; return 1; }
}

# ==== -h/--help ====

scenario_help_exit0() {
  capture "$SCRIPT" -h
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "Uso: parallel-launch.sh emit" || return 1
}

scenario_help_declara_superficie_real_sem_exec() {
  capture "$SCRIPT" --help
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "check-tmux" || return 1
  assert_stdout_not_contains "--exec" || return 1
}

# ==== resolve-offer (feature roadmap-wave, contract roadmap-wave-command.md
# §3; quickstart.md C8-C11, C17) ====

scenario_resolve_offer_absent_ignora_confirm_e_max() {
  # C8 (FR-014): sem operador, sem lancamento — --confirm/--max ignorados
  # por completo, mesmo com valores sintaticamente validos.
  capture "$SCRIPT" resolve-offer --source absent --confirm sim --max 5
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  [ "$_CAPTURED_STDOUT" = "launch=no
max=2" ] || { _fail "esperado launch=no/max=2" "obtido: $_CAPTURED_STDOUT"; return 1; }
}

scenario_resolve_offer_absent_sem_flags() {
  capture "$SCRIPT" resolve-offer --source absent
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  [ "$_CAPTURED_STDOUT" = "launch=no
max=2" ] || { _fail "esperado launch=no/max=2" "obtido: $_CAPTURED_STDOUT"; return 1; }
}

scenario_resolve_offer_operator_confirm_valido_max_explicito() {
  # C9 (FR-012/FR-013)
  capture "$SCRIPT" resolve-offer --source operator --confirm sim --max 3
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  [ "$_CAPTURED_STDOUT" = "launch=yes
max=3" ] || { _fail "esperado launch=yes/max=3" "obtido: $_CAPTURED_STDOUT"; return 1; }
}

scenario_resolve_offer_operator_confirm_valido_max_omitido_default_2() {
  capture "$SCRIPT" resolve-offer --source operator --confirm sim
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  [ "$_CAPTURED_STDOUT" = "launch=yes
max=2" ] || { _fail "esperado launch=yes/max=2" "obtido: $_CAPTURED_STDOUT"; return 1; }
}

scenario_resolve_offer_todos_os_tokens_do_enum_de_confirmacao() {
  for _c in s S y Y sim yes; do
    capture "$SCRIPT" resolve-offer --source operator --confirm "$_c"
    [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0 para confirm=$_c" "obtido $_CAPTURED_EXIT"; return 1; }
    case "$_CAPTURED_STDOUT" in
      "launch=yes"*) : ;;
      *) _fail "confirm=$_c deveria dar launch=yes" "obtido: $_CAPTURED_STDOUT"; return 1 ;;
    esac
  done
}

scenario_resolve_offer_max_mal_formado_fail_closed() {
  # C10 (FR-007)
  for _m in abc 0 -1; do
    capture "$SCRIPT" resolve-offer --source operator --confirm sim --max "$_m"
    [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0 (recusar nao e erro) para max=$_m" "obtido $_CAPTURED_EXIT"; return 1; }
    case "$_CAPTURED_STDOUT" in
      "launch=no"*) : ;;
      *) _fail "max=$_m deveria dar launch=no" "obtido: $_CAPTURED_STDOUT"; return 1 ;;
    esac
    assert_stderr_contains "--max invalido" || return 1
  done
}

scenario_resolve_offer_max_fora_da_faixa_999() {
  # C17
  capture "$SCRIPT" resolve-offer --source operator --confirm sim --max 999
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  case "$_CAPTURED_STDOUT" in
    "launch=no"*) : ;;
    *) _fail "max=999 deveria dar launch=no" "obtido: $_CAPTURED_STDOUT"; return 1 ;;
  esac
  assert_stderr_contains "--max invalido" || return 1
}

scenario_resolve_offer_max_limite_superior_8_aceito() {
  capture "$SCRIPT" resolve-offer --source operator --confirm sim --max 8
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  [ "$_CAPTURED_STDOUT" = "launch=yes
max=8" ] || { _fail "esperado launch=yes/max=8" "obtido: $_CAPTURED_STDOUT"; return 1; }
}

scenario_resolve_offer_higiene_crlf_no_confirm() {
  # C11 (contract §3.4) — mesma classe de bug corrigida em
  # delivery-tier.sh:306-307: $() nao remove \r.
  capture "$SCRIPT" resolve-offer --source operator --confirm "$(printf 'sim\r')"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  case "$_CAPTURED_STDOUT" in
    "launch=yes"*) : ;;
    *) _fail "confirm=sim\\r deveria dar launch=yes (CRLF removido)" "obtido: $_CAPTURED_STDOUT"; return 1 ;;
  esac
}

scenario_resolve_offer_higiene_crlf_no_max() {
  capture "$SCRIPT" resolve-offer --source operator --confirm sim --max "$(printf '4\r')"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  [ "$_CAPTURED_STDOUT" = "launch=yes
max=4" ] || { _fail "esperado launch=yes/max=4 (CRLF removido)" "obtido: $_CAPTURED_STDOUT"; return 1; }
}

scenario_resolve_offer_confirm_fora_do_enum_inclusive_vazio() {
  for _c in "" "n" "N" "nao" "talvez" "  "; do
    capture "$SCRIPT" resolve-offer --source operator --confirm "$_c"
    [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0 para confirm='$_c'" "obtido $_CAPTURED_EXIT"; return 1; }
    case "$_CAPTURED_STDOUT" in
      "launch=no"*) : ;;
      *) _fail "confirm='$_c' deveria dar launch=no" "obtido: $_CAPTURED_STDOUT"; return 1 ;;
    esac
  done
}

scenario_resolve_offer_source_obrigatorio_exit2() {
  capture "$SCRIPT" resolve-offer --confirm sim
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "esperado exit 2 sem --source" "obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_resolve_offer_source_fora_do_enum_exit2() {
  capture "$SCRIPT" resolve-offer --source talvez
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "esperado exit 2 para --source invalido" "obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_resolve_offer_flag_desconhecida_exit2() {
  capture "$SCRIPT" resolve-offer --source operator --bogus x
  [ "$_CAPTURED_EXIT" = 2 ] || { _fail "esperado exit 2 para flag desconhecida" "obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_resolve_offer_saida_e_sempre_duas_linhas_chave_valor() {
  # Formato contrato §3.3: sem jq, sempre launch=<yes|no> + max=<inteiro>.
  for _src in operator absent; do
    for _c in "" sim nao "rm -rf /"; do
      capture "$SCRIPT" resolve-offer --source "$_src" --confirm "$_c"
      [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0 (src=$_src confirm='$_c')" "obtido $_CAPTURED_EXIT"; return 1; }
      _n_linhas=$(printf '%s\n' "$_CAPTURED_STDOUT" | wc -l | tr -d ' ')
      [ "$_n_linhas" = 2 ] || { _fail "esperado exatamente 2 linhas (src=$_src confirm='$_c')" "obtido $_n_linhas: $_CAPTURED_STDOUT"; return 1; }
      printf '%s\n' "$_CAPTURED_STDOUT" | grep -qE '^launch=(yes|no)$' \
        || { _fail "linha 1 fora do formato launch=<yes|no> (src=$_src confirm='$_c')" "obtido: $_CAPTURED_STDOUT"; return 1; }
      printf '%s\n' "$_CAPTURED_STDOUT" | grep -qE '^max=[0-9]+$' \
        || { _fail "linha 2 fora do formato max=<inteiro> (src=$_src confirm='$_c')" "obtido: $_CAPTURED_STDOUT"; return 1; }
    done
  done
}

# ==== issue #168: telemetria da filha ====

scenario_emit_prefixa_telemetria_na_composicao() {
  # O wrapper `claude()` do rc e funcao de shell e NAO alcanca o `sh -c`
  # nao-interativo do tmux — sem o prefixo `env`, a filha sobe sem
  # telemetria e o painel mostra custo/tokens como "-".
  command -v python3 >/dev/null 2>&1 || { _fail "pre-requisito ausente" "python3"; return 2; }
  _repo="$TMPDIR_TEST/repo-otel"
  mkdir -p "$_repo"
  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "env CLAUDE_CODE_ENABLE_TELEMETRY=1" || return 1
  assert_stdout_contains "OTEL_METRICS_EXPORTER=prometheus" || return 1
  assert_stdout_match "OTEL_EXPORTER_PROMETHEUS_PORT=[0-9]+" || return 1
  assert_stdout_match "CSTK_OTEL_ENDPOINT=http://127\.0\.0\.1:[0-9]+/metrics" || return 1
  # O prefixo precede `claude`, nunca o substitui.
  assert_stdout_match "/metrics claude --name" || return 1
}

scenario_emit_porta_distinta_por_filha() {
  # O exporter OTel vive DENTRO de cada processo `claude`: duas filhas na
  # mesma porta = uma delas nao mede.
  command -v python3 >/dev/null 2>&1 || { _fail "pre-requisito ausente" "python3"; return 2; }
  _repo="$TMPDIR_TEST/repo-portas"
  mkdir -p "$_repo"
  capture "$SCRIPT" emit --repo "$_repo" --feature primeira --feature segunda
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_EXIT"; return 1; }
  _portas=$(printf '%s' "$_CAPTURED_STDOUT" | grep -oE 'OTEL_EXPORTER_PROMETHEUS_PORT=[0-9]+' | sort)
  _total=$(printf '%s\n' "$_portas" | grep -c .)
  _unicas=$(printf '%s\n' "$_portas" | sort -u | grep -c .)
  [ "$_total" = 2 ] || { _fail "esperava 2 portas" "obtido $_total: $_portas"; return 1; }
  [ "$_unicas" = 2 ] || { _fail "portas deveriam ser distintas por filha" "$_portas"; return 1; }
}

scenario_emit_nao_herda_endpoint_da_coordenadora() {
  # Diferenca deliberada vs cli/lib/telemetry-env.sh: um CSTK_OTEL_ENDPOINT
  # ja presente e o da SESSAO COORDENADORA. Herda-lo colocaria a filha na
  # porta da mae. Cada filha precisa da propria.
  command -v python3 >/dev/null 2>&1 || { _fail "pre-requisito ausente" "python3"; return 2; }
  _repo="$TMPDIR_TEST/repo-herdado"
  mkdir -p "$_repo"
  capture env CSTK_OTEL_ENDPOINT="http://127.0.0.1:9999/metrics" \
    CLAUDE_CODE_ENABLE_TELEMETRY=1 \
    "$SCRIPT" emit --repo "$_repo" --feature auth-basica
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_match "CSTK_OTEL_ENDPOINT=http://127\.0\.0\.1:[0-9]+/metrics" || return 1
  assert_stdout_not_contains "127.0.0.1:9999" || return 1
}

scenario_emit_kill_switch_desliga_telemetria() {
  _repo="$TMPDIR_TEST/repo-killswitch"
  mkdir -p "$_repo"
  capture env CSTK_TELEMETRY_AUTO=0 "$SCRIPT" emit --repo "$_repo" --feature auth-basica
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_not_contains "CLAUDE_CODE_ENABLE_TELEMETRY" || return 1
  assert_stdout_contains "claude --name \"cstk-feature/auth-basica\"" || return 1
}

scenario_emit_sem_python3_avisa_e_segue_sem_telemetria() {
  # N filhas por construcao: cair na porta default fixa 9464 seria pior que
  # nada (so um processo pode usa-la). Avisa e segue sem telemetria.
  _fake=$(_pl_path_without_tmux_nor_python3)
  _repo="$TMPDIR_TEST/repo-nopy"
  mkdir -p "$_repo"
  _old_path=$PATH
  PATH="$_fake"
  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica
  PATH=$_old_path
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "$_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  assert_stdout_not_contains "CLAUDE_CODE_ENABLE_TELEMETRY" || return 1
  assert_stdout_not_contains "9464" || return 1
  assert_stderr_contains "SEM telemetria" || return 1
  assert_stdout_contains "claude --name \"cstk-feature/auth-basica\"" || return 1
}

scenario_emit_aviso_de_telemetria_uma_vez_por_invocacao() {
  _fake=$(_pl_path_without_tmux_nor_python3)
  _repo="$TMPDIR_TEST/repo-nopy-multi"
  mkdir -p "$_repo"
  _old_path=$PATH
  PATH="$_fake"
  capture "$SCRIPT" emit --repo "$_repo" --feature primeira --feature segunda
  PATH=$_old_path
  _n=$(printf '%s' "$_CAPTURED_STDERR" | grep -c "SEM telemetria" || :)
  [ "$_n" = 1 ] || { _fail "aviso deveria sair uma unica vez" "n=$_n"; return 1; }
}

# ==== issue #238: --tmux-target + resolve-tmux-pane ====
#
# Stub de `tmux` PREPENDIDO ao PATH: sombrear funciona em qualquer SO (ao
# contrario de esconder um binario de /usr/bin). `list-panes` imprime
# $STUB_TMUX_PANES ("<pane_pid> <pane_id>" por linha).

_pl_stub_tmux_dir() {
  _st="$TMPDIR_TEST/stub-tmux"
  mkdir -p "$_st"
  cat > "$_st/tmux" <<'STUB'
#!/bin/sh
case "$1" in
  list-panes) printf '%s\n' "${STUB_TMUX_PANES:-}" ;;
esac
exit 0
STUB
  chmod +x "$_st/tmux"
  printf '%s' "$_st"
}

# _pl_run_resolve PANES TMUX_PANE_VALUE -> capture do resolve-tmux-pane com
# stub e TMUX_PANE controlados; restaura ambiente.
_pl_run_resolve() {
  _st=$(_pl_stub_tmux_dir)
  _old_path=$PATH
  _old_tp_set=${TMUX_PANE+x}; _old_tp=${TMUX_PANE:-}
  STUB_TMUX_PANES=$1; export STUB_TMUX_PANES
  if [ -n "$2" ]; then TMUX_PANE=$2; export TMUX_PANE; else unset TMUX_PANE; fi
  PATH="$_st:$PATH"
  capture "$SCRIPT" resolve-tmux-pane
  PATH=$_old_path
  unset STUB_TMUX_PANES
  if [ -n "$_old_tp_set" ]; then TMUX_PANE=$_old_tp; export TMUX_PANE; else unset TMUX_PANE; fi
}

scenario_resolve_tmux_pane_via_env() {
  _pl_run_resolve "999998 %7" "%7"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  [ "$_CAPTURED_STDOUT" = "%7" ] || { _fail "pane via TMUX_PANE" "obtido '$_CAPTURED_STDOUT'"; return 1; }
}

scenario_resolve_tmux_pane_via_ancestral_com_env_vazio() {
  # TMUX_PANE vazio (caso real da issue): o shell do teste ($$) e ancestral
  # do processo do SUT, entao o pane cujo pane_pid=$$ deve ser o escolhido.
  _pl_run_resolve "999998 %3
$$ %42" ""
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  [ "$_CAPTURED_STDOUT" = "%42" ] || { _fail "pane via ancestral" "obtido '$_CAPTURED_STDOUT'"; return 1; }
}

scenario_resolve_tmux_pane_env_stale_cai_no_ancestral() {
  # TMUX_PANE aponta para pane inexistente (fechado) => ignora e usa ancestral.
  _pl_run_resolve "$$ %42" "%999"
  [ "$_CAPTURED_STDOUT" = "%42" ] || { _fail "env stale deveria cair no ancestral" "obtido '$_CAPTURED_STDOUT'"; return 1; }
}

scenario_resolve_tmux_pane_env_malformado_ignorado() {
  _pl_run_resolve "$$ %42" "%7;rm -rf /"
  [ "$_CAPTURED_STDOUT" = "%42" ] || { _fail "env mal-formado deveria ser ignorado" "obtido '$_CAPTURED_STDOUT'"; return 1; }
}

scenario_resolve_tmux_pane_nao_resolvido_exit4() {
  _pl_run_resolve "999998 %5" ""
  [ "$_CAPTURED_EXIT" = 4 ] || { _fail "exit esperado 4" "obtido $_CAPTURED_EXIT"; return 1; }
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "nao deve chutar pane" "obtido '$_CAPTURED_STDOUT'"; return 1; }
  assert_stderr_contains "nao resolvido" || return 1
}

scenario_resolve_tmux_pane_tmux_ausente_exit3() {
  _fake=$(_pl_path_without_tmux)
  _old_path=$PATH
  PATH="$_fake"
  capture "$SCRIPT" resolve-tmux-pane
  PATH=$_old_path
  [ "$_CAPTURED_EXIT" = 3 ] || { _fail "exit esperado 3 (tmux ausente)" "obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_emit_tmux_target_compoe_split_com_t() {
  _st=$(_pl_stub_tmux_dir)
  _repo="$TMPDIR_TEST/repo-target"
  mkdir -p "$_repo"
  _old_path=$PATH
  PATH="$_st:$PATH"
  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica --tmux-target %70 \
    --coordinator-name cstk-coord/repo-target
  PATH=$_old_path
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "tmux split-window -t %70 -c \"$_repo-auth-basica\" -P -F '#{pane_id}'" || return 1
  case "$_CAPTURED_STDERR" in
    *"sem --tmux-target"*) _fail "nao deveria avisar com --tmux-target" "$_CAPTURED_STDERR"; return 1 ;;
  esac
}

scenario_emit_sem_tmux_target_avisa_janela_ativa() {
  _st=$(_pl_stub_tmux_dir)
  _repo="$TMPDIR_TEST/repo-notarget"
  mkdir -p "$_repo"
  _old_path=$PATH
  PATH="$_st:$PATH"
  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica
  PATH=$_old_path
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  # Comportamento antigo preservado (sem -t) + aviso.
  assert_stdout_contains "tmux split-window -c \"$_repo-auth-basica\"" || return 1
  assert_stderr_contains "sem --tmux-target" || return 1
  assert_stderr_contains "resolve-tmux-pane" || return 1
}

scenario_emit_tmux_target_invalido_exit2() {
  _repo="$TMPDIR_TEST/repo-badtarget"
  mkdir -p "$_repo"
  for _t in '%7;rm' '7' '%' '%7 ' '$(id)' '-t'; do
    capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica --tmux-target "$_t"
    [ "$_CAPTURED_EXIT" = 2 ] || { _fail "--tmux-target '$_t' deveria ser exit 2" "obtido $_CAPTURED_EXIT"; return 1; }
    [ -z "$_CAPTURED_STDOUT" ] || { _fail "nada deve ser composto com target invalido" "$_CAPTURED_STDOUT"; return 1; }
  done
}

scenario_emit_tmux_target_sem_tmux_usa_degradada() {
  _fake=$(_pl_path_without_tmux)
  _repo="$TMPDIR_TEST/repo-target-notmux"
  mkdir -p "$_repo"
  _old_path=$PATH
  PATH="$_fake"
  capture "$SCRIPT" emit --repo "$_repo" --feature auth-basica --tmux-target %70
  PATH=$_old_path
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit esperado 0" "obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "cd \"$_repo-auth-basica\" && " || return 1
  assert_stdout_not_contains "split-window" || return 1
}

run_all_scenarios
