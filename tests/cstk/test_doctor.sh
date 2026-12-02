#!/bin/sh
# test_doctor.sh — cobre cli/lib/doctor.sh
#
# Cobre Scenario 10 (4 tipos de drift simultaneos — SC-007), exit 1 sem
# --fix em qualquer drift, --fix remove MISSING e preserva EDITED/ORPHAN,
# tudo OK = exit 0, manifest ausente = exit 0.

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"

. "$TESTS_ROOT/lib/harness.sh"

CSTK_LIB="$REPO_ROOT/cli/lib"
export CSTK_LIB

_make_release() {
  _mr_dir=$1
  _mr_root="$_mr_dir/cstk-v1"
  mkdir -p "$_mr_root/catalog/skills/foo" \
           "$_mr_root/catalog/skills/bar" \
           "$_mr_root/catalog/skills/baz" || return 1
  printf 'v1\n' > "$_mr_root/catalog/VERSION"
  printf 'sdd:foo\nsdd:bar\nsdd:baz\n' > "$_mr_root/catalog/profiles.txt"
  for s in foo bar baz; do
    printf '# %s v1\n' "$s" > "$_mr_root/catalog/skills/$s/SKILL.md"
  done
  (cd "$_mr_dir" && tar -czf cstk-v1.tar.gz cstk-v1) || return 1
  if command -v sha256sum >/dev/null 2>&1; then
    (cd "$_mr_dir" && sha256sum cstk-v1.tar.gz > cstk-v1.tar.gz.sha256) || return 1
  else
    (cd "$_mr_dir" && shasum -a 256 cstk-v1.tar.gz > cstk-v1.tar.gz.sha256) || return 1
  fi
  return 0
}

_install_v1() {
  capture env HOME="$1" CSTK_LIB="$CSTK_LIB" sh -c '
    . "$CSTK_LIB/install.sh"; install_main --from "$1"
  ' install_test "file://$2/cstk-v1.tar.gz"
}

_run_doctor() {
  _h=$1; shift
  capture env HOME="$_h" CSTK_LIB="$CSTK_LIB" sh -c '
    . "$CSTK_LIB/doctor.sh"; doctor_main "$@"
  ' doctor_test "$@"
}

# ==== Scenario 10 (SC-007): 4 tipos de drift simultaneos ====

scenario_doctor_4_tipos_drift() {
  _h="$TMPDIR_TEST/h"
  _r="$TMPDIR_TEST/r"
  _make_release "$_r" || { _error "fixture" ""; return 2; }
  _install_v1 "$_h" "$_r"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "install" ""; return 1; }

  # Estado inicial: foo, bar, baz instaladas (todas clean)
  # Cria 4 tipos de drift:
  #   - bar => MISSING (deletada do disco; entry no manifest)
  rm -rf "$_h/.claude/skills/bar"
  #   - foo => EDITED (alterada localmente; entry no manifest)
  printf '\nuser edit\n' >> "$_h/.claude/skills/foo/SKILL.md"
  #   - baz => OK (intocada; entry no manifest)
  #   - my-custom => ORPHAN (no disco, sem entry)
  mkdir -p "$_h/.claude/skills/my-custom"
  printf '# third party\n' > "$_h/.claude/skills/my-custom/SKILL.md"

  _run_doctor "$_h"
  if [ "$_CAPTURED_EXIT" != 1 ]; then
    _fail "drift exit" "esperado 1 (drift sem --fix), obtido $_CAPTURED_EXIT"
    return 1
  fi
  # Todos os 4 tipos relatados
  assert_stderr_contains "[OK]       baz" || return 1
  assert_stderr_contains "[EDITED]   foo" || return 1
  assert_stderr_contains "[MISSING]  bar" || return 1
  assert_stderr_contains "[ORPHAN]   my-custom" || return 1
  assert_stderr_contains "ok:      1" || return 1
  assert_stderr_contains "edited:  1" || return 1
  assert_stderr_contains "missing: 1" || return 1
  assert_stderr_contains "orphan:  1" || return 1
  # ORPHAN deixou de contar como drift: `~/.claude/skills/` e compartilhado
  # (plugins, skills de terceiros, skills locais) e o cstk nao pode cobrar
  # do operador algo que nunca instalou. Restam EDITED + MISSING = 2.
  assert_stderr_contains "[DRIFT] 2" || return 1
  # Exit segue 1 porque HA drift real (edited/missing) neste fixture.
}

# Skills de terceiros SOZINHAS nao podem gatear: e o caso que quebrava
# `cstk doctor || exit 1` como gate de CI assim que um plugin da Anthropic
# ou qualquer skill de terceiro aparecia em ~/.claude/skills.
scenario_doctor_apenas_orphan_nao_gateia() {
  _h="$TMPDIR_TEST/h-orphan"
  _r="$TMPDIR_TEST/r-orphan"
  _make_release "$_r" || { _error "fixture" ""; return 2; }
  _install_v1 "$_h" "$_r"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "install" ""; return 1; }

  # Nenhum drift do cstk; so skills que ele nunca instalou.
  for _n in cloudflare wrangler minha-skill-local; do
    mkdir -p "$_h/.claude/skills/$_n"
    printf '# nao e do cstk\n' > "$_h/.claude/skills/$_n/SKILL.md"
  done

  _run_doctor "$_h"
  [ "$_CAPTURED_EXIT" = 0 ] \
    || { _fail "exit" "so orphan NAO pode gatear; esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "orphan:  3" || return 1
  case "$_CAPTURED_STDERR" in
    *"[DRIFT]"*) _fail "drift" "nao deveria imprimir [DRIFT] sem drift real do cstk"; return 1 ;;
  esac
  # Some do gate, mas nao da visibilidade.
  assert_stderr_contains "[ORPHAN]   cloudflare" || return 1
  return 0
}

# --fix nunca teve reparo para ORPHAN (sempre preservou); com apenas
# orphans nao ha o que reconciliar e as pastas continuam intactas.
scenario_doctor_fix_preserva_orphan() {
  _h="$TMPDIR_TEST/h-fix-orphan"
  _r="$TMPDIR_TEST/r-fix-orphan"
  _make_release "$_r" || { _error "fixture" ""; return 2; }
  _install_v1 "$_h" "$_r"
  mkdir -p "$_h/.claude/skills/de-terceiro"
  printf '# terceiro\n' > "$_h/.claude/skills/de-terceiro/SKILL.md"

  _run_doctor "$_h" --fix
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  [ -f "$_h/.claude/skills/de-terceiro/SKILL.md" ] \
    || { _fail "preservacao" "--fix NAO pode remover skill de terceiro"; return 1; }
  grep -q "de-terceiro" "$_h/.claude/skills/.cstk-manifest" 2>/dev/null \
    && { _fail "adocao" "--fix NAO pode adotar terceiro no manifest"; return 1; }
  return 0
}

# ==== Tudo OK => exit 0 ====

scenario_doctor_tudo_ok_exit0() {
  _h="$TMPDIR_TEST/h"
  _r="$TMPDIR_TEST/r"
  _make_release "$_r" || { _error "fixture" ""; return 2; }
  _install_v1 "$_h" "$_r"
  _run_doctor "$_h"
  if [ "$_CAPTURED_EXIT" != 0 ]; then
    _fail "tudo ok exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"
    return 1
  fi
  assert_stderr_contains "ok:      3" || return 1
  case "$_CAPTURED_STDERR" in
    *"[DRIFT]"*) _fail "drift relatado em estado clean" ""; return 1 ;;
  esac
}

# ==== --fix remove MISSING; preserva EDITED e ORPHAN ====

scenario_doctor_fix_remove_missing() {
  _h="$TMPDIR_TEST/h"
  _r="$TMPDIR_TEST/r"
  _make_release "$_r" || { _error "fixture" ""; return 2; }
  _install_v1 "$_h" "$_r"

  rm -rf "$_h/.claude/skills/bar"           # MISSING
  printf 'edit\n' >> "$_h/.claude/skills/foo/SKILL.md"  # EDITED
  mkdir -p "$_h/.claude/skills/orphan-skill"
  printf '\n' > "$_h/.claude/skills/orphan-skill/SKILL.md"  # ORPHAN

  _run_doctor "$_h" --fix
  if [ "$_CAPTURED_EXIT" != 0 ]; then
    _fail "--fix exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDERR"
    return 1
  fi
  assert_stderr_contains "removida entry MISSING bar" || return 1

  # Manifest: bar deve estar fora; foo e baz preservadas
  _mf="$_h/.claude/skills/.cstk-manifest"
  grep -q '^bar	' "$_mf" && { _fail "bar nao removida do manifest" ""; return 1; }
  grep -q '^foo	' "$_mf" || { _fail "foo removida indevidamente" ""; return 1; }
  grep -q '^baz	' "$_mf" || { _fail "baz removida indevidamente" ""; return 1; }
  # foo edit preservada (FR-007 / FR-008 — doctor nao toca conteudo)
  grep -q 'edit$' "$_h/.claude/skills/foo/SKILL.md" \
    || { _fail "foo edit perdida" ""; return 1; }
  # orphan preservada
  [ -d "$_h/.claude/skills/orphan-skill" ] \
    || { _fail "orphan removida (FR-007 violado)" ""; return 1; }
}

# ==== Re-rodar doctor apos --fix mostra menos drift ====

scenario_doctor_apos_fix_menos_drift() {
  _h="$TMPDIR_TEST/h"
  _r="$TMPDIR_TEST/r"
  _make_release "$_r" || { _error "fixture" ""; return 2; }
  _install_v1 "$_h" "$_r"

  rm -rf "$_h/.claude/skills/bar"
  printf 'edit\n' >> "$_h/.claude/skills/foo/SKILL.md"
  mkdir -p "$_h/.claude/skills/orphan-skill"

  _run_doctor "$_h" --fix
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "fix exit" ""; return 1; }

  _run_doctor "$_h"  # sem --fix; deve achar EDITED + ORPHAN ainda
  if [ "$_CAPTURED_EXIT" != 1 ]; then
    _fail "post-fix re-doctor exit" "esperado 1 (EDITED+ORPHAN remanescentes), obtido $_CAPTURED_EXIT"
    return 1
  fi
  assert_stderr_contains "missing: 0" || return 1
  assert_stderr_contains "edited:  1" || return 1
  assert_stderr_contains "orphan:  1" || return 1
}

# ==== Manifest ausente => exit 0 (nada a verificar) ====

scenario_doctor_manifest_ausente() {
  _h="$TMPDIR_TEST/h"
  _run_doctor "$_h"
  if [ "$_CAPTURED_EXIT" != 0 ]; then
    _fail "manifest ausente exit" "esperado 0, obtido $_CAPTURED_EXIT"
    return 1
  fi
  assert_stderr_contains "ok:      0" || return 1
}

# ==== Help ====

scenario_doctor_help() {
  _run_doctor "$TMPDIR_TEST/h" --help
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "help exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "cstk doctor" || return 1
}

# ==== Args invalidos ====

scenario_doctor_arg_posicional_invalido() {
  _run_doctor "$TMPDIR_TEST/h" foo
  if [ "$_CAPTURED_EXIT" != 2 ]; then
    _fail "arg posicional exit" "esperado 2, obtido $_CAPTURED_EXIT"
    return 1
  fi
}

scenario_doctor_scope_invalido() {
  _run_doctor "$TMPDIR_TEST/h" --scope outro
  if [ "$_CAPTURED_EXIT" != 2 ]; then
    _fail "--scope invalido exit" "esperado 2, obtido $_CAPTURED_EXIT"
    return 1
  fi
}

# ---------------------------------------------------------------------------
# `cstk doctor --deps` (feature state-backend-config, FASE 4, task 4.3.4).
# Cobre quickstart Scenario 6 (6a/6b/6c). Relatorio SEMPRE em STDOUT (nao
# stderr — diferente do relatorio de drift acima), read-only.
# ---------------------------------------------------------------------------

MIN_SQLITE_VER="3.45.1"

_dd_real_sqlite3_adequate() {
  command -v sqlite3 >/dev/null 2>&1 || return 1
  _v=$(sqlite3 --version 2>/dev/null | cut -d' ' -f1) || return 1
  _va=$(printf '%s' "$_v" | cut -d'.' -f1); _vb=$(printf '%s' "$_v" | cut -d'.' -f2); _vc=$(printf '%s' "$_v" | cut -d'.' -f3)
  _ma=$(printf '%s' "$MIN_SQLITE_VER" | cut -d'.' -f1); _mb=$(printf '%s' "$MIN_SQLITE_VER" | cut -d'.' -f2); _mc=$(printf '%s' "$MIN_SQLITE_VER" | cut -d'.' -f3)
  [ "${_va:-0}" -gt "${_ma:-0}" ] 2>/dev/null && return 0
  [ "${_va:-0}" -lt "${_ma:-0}" ] 2>/dev/null && return 1
  [ "${_vb:-0}" -gt "${_mb:-0}" ] 2>/dev/null && return 0
  [ "${_vb:-0}" -lt "${_mb:-0}" ] 2>/dev/null && return 1
  [ "${_vc:-0}" -ge "${_mc:-0}" ] 2>/dev/null
}

_run_doctor_deps() {
  _h=$1; shift
  capture env HOME="$_h" CSTK_LIB="$CSTK_LIB" sh -c '
    . "$CSTK_LIB/doctor.sh"; doctor_main "$@"
  ' doctor_deps_test --deps "$@"
}

# 6c — config global ausente ("nunca configurado"): NUNCA e anomalia,
# independente das dependencias — exit 0, motivo nunca-configurado, backend
# efetivo json (FR-008).
scenario_doctor_deps_nunca_configurado_exit0() {
  _h="$TMPDIR_TEST/h-nunca-configurado"
  mkdir -p "$_h"
  _run_doctor_deps "$_h"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "6c exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDOUT / $_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "reason:            nunca-configurado" || return 1
  assert_stdout_contains "effective_backend: json" || return 1
}

# 6a — sem anomalia, com state_backend=sqlite declarado e dependencia REAL
# adequada: exit 0; stdout lista sqlite3+jq com presenca/versao, backend
# efetivo, motivo.
scenario_doctor_deps_sem_anomalia_configurado_adequado_exit0() {
  _dd_real_sqlite3_adequate || { printf '# skip: sqlite3 real >= %s indisponivel\n' "$MIN_SQLITE_VER"; return 0; }
  command -v jq >/dev/null 2>&1 || { printf '# skip: jq indisponivel\n'; return 0; }
  _h="$TMPDIR_TEST/h-adequado"
  mkdir -p "$_h/.claude/cstk"
  printf 'state_backend=sqlite\n' > "$_h/.claude/cstk/config"
  _run_doctor_deps "$_h"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "6a exit" "esperado 0, obtido $_CAPTURED_EXIT; $_CAPTURED_STDOUT / $_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "sqlite3: presente=sim" || return 1
  assert_stdout_contains "jq:      presente=sim" || return 1
  assert_stdout_contains "reason:            configurado-dependencia-adequada" || return 1
  assert_stdout_contains "effective_backend: sqlite" || return 1
  case "$_CAPTURED_STDOUT" in
    *"[ANOMALY]"*) _fail "nao deveria reportar anomalia" "$_CAPTURED_STDOUT"; return 1 ;;
  esac
}

# 6b — com anomalia: state_backend=sqlite declarado, sqlite3 abaixo do
# minimo (stub controlado) — exit NAO-ZERO, e o relatorio E EMITIDO mesmo
# assim (gate de CI precisa dizer o que falhou na mesma execucao).
scenario_doctor_deps_com_anomalia_versao_baixa_exit_nao_zero() {
  _h="$TMPDIR_TEST/h-anomalia"
  mkdir -p "$_h/.claude/cstk"
  printf 'state_backend=sqlite\n' > "$_h/.claude/cstk/config"
  _stub="$TMPDIR_TEST/stub-deps-low"
  mkdir -p "$_stub"
  cat > "$_stub/sqlite3" <<'EOF'
#!/bin/sh
printf '3.40.0 2024-01-01 00:00:00 deadbeef\n'
EOF
  chmod +x "$_stub/sqlite3"
  capture env HOME="$_h" PATH="$_stub:$PATH" CSTK_LIB="$CSTK_LIB" sh -c '
    . "$CSTK_LIB/doctor.sh"; doctor_main --deps
  '
  [ "$_CAPTURED_EXIT" != 0 ] || { _fail "6b exit" "esperado nao-zero, obtido 0; $_CAPTURED_STDOUT"; return 1; }
  assert_stdout_contains "reason:            configurado-dependencia-abaixo-do-minimo" || return 1
  assert_stdout_contains "effective_backend: json" || return 1
  assert_stdout_contains "[ANOMALY]" \
    || { _fail "relatorio deveria ser emitido mesmo com anomalia (gate de CI)" "$_CAPTURED_STDOUT"; return 1; }
}

# --deps e --fix/--scope continuam com comportamento inalterado (aditivo).
scenario_doctor_deps_nao_interfere_com_fix_scope() {
  _h="$TMPDIR_TEST/h"
  _r="$TMPDIR_TEST/r"
  _make_release "$_r" || { _error "fixture" ""; return 2; }
  _install_v1 "$_h" "$_r"
  # sem --deps: fluxo normal de drift, inalterado.
  _run_doctor "$_h"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "fluxo normal sem --deps deveria seguir igual" "exit=$_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "ok:      3" || return 1
}

# ==== Distribution Paths (feature claude-plugin-packaging FASE 6, task
# 6.3.4) — os 6 estados + nao-regressao do caso classic-only (secao
# omitida). ====

# _run_doctor_in HOME PROJDIR ARGS...: variante de _run_doctor que RODA
# doctor_main com cwd=PROJDIR (necessario p/ o check de duplicated-hooks,
# que le ./.claude/settings.json relativo ao cwd).
_run_doctor_in() {
  _rdi_home=$1; shift
  _rdi_proj=$1; shift
  capture env HOME="$_rdi_home" CSTK_LIB="$CSTK_LIB" sh -c '
    cd "$1" && shift && . "$CSTK_LIB/doctor.sh" && doctor_main "$@"
  ' doctor_test "$_rdi_proj" "$@"
}

# _dp_plugin_home HOME_DIR: registra "cstk@cstk" instalado+habilitado em
# HOME_DIR/.claude/{plugins,settings.json}; installPath aponta para
# HOME_DIR/plugin-install (sem popular skills/ — cada scenario decide).
_dp_plugin_home() {
  _dph_home=$1
  _dph_ip="$_dph_home/plugin-install"
  mkdir -p "$_dph_home/.claude/plugins" "$_dph_ip"
  cat > "$_dph_home/.claude/plugins/installed_plugins.json" <<EOF
{"version":2,"plugins":{"cstk@cstk":[{"scope":"user","installPath":"$_dph_ip","installedAt":"2026-08-01T00:00:00.000Z","lastUpdated":"2026-08-08T00:00:00.000Z"}]}}
EOF
  cat > "$_dph_home/.claude/settings.json" <<'EOF'
{"enabledPlugins": {"cstk@cstk": true}}
EOF
  printf '%s' "$_dph_ip"
}

# _dp_fill_skills DIR CONTENT_TAG: popula DIR/skills/foo/SKILL.md com
# conteudo derivado de CONTENT_TAG (mesmo tag em 2 dirs -> mesmo hash_dir).
_dp_fill_skills() {
  mkdir -p "$1/skills/foo"
  printf '# foo (%s)\n' "$2" > "$1/skills/foo/SKILL.md"
}

scenario_doctor_distribution_paths_omitida_sem_plugin() {
  _h="$TMPDIR_TEST/dp-h-none"
  mkdir -p "$_h/.claude/skills"
  _proj="$TMPDIR_TEST/dp-proj-none"
  mkdir -p "$_proj"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "sem plugin exit" "$_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  case "$_CAPTURED_STDERR" in
    *"Distribution Paths"*) _fail "secao nao deveria aparecer sem plugin" "$_CAPTURED_STDERR"; return 1 ;;
  esac
}

scenario_doctor_distribution_paths_plugin_only() {
  if ! command -v jq >/dev/null 2>&1; then _error "no_jq" "jq indisponivel"; return 2; fi
  _h="$TMPDIR_TEST/dp-h-plugin-only"
  _ip=$(_dp_plugin_home "$_h")
  _dp_fill_skills "$_ip" "v1"
  # SEM ~/.claude/skills classico.
  _proj="$TMPDIR_TEST/dp-proj-plugin-only"
  mkdir -p "$_proj"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "plugin-only exit" "$_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "[plugin-only]" || return 1
}

# _dp_mirror_classic_skills_into HOME_DIR TARGET_DIR: copia
# HOME_DIR/.claude/skills/* (foo/bar/baz instalados por _install_v1, todos
# "OK" no manifest) para TARGET_DIR/skills — usado para montar o lado
# "plugin" com conteudo IDENTICO ao classico, sem incorrer em drift de
# manifest (que geraria ORPHAN/EDITED incidental e confundiria o teste).
_dp_mirror_classic_skills_into() {
  mkdir -p "$2/skills"
  cp -R "$1/.claude/skills/." "$2/skills/" 2>/dev/null || :
}

scenario_doctor_distribution_paths_aligned() {
  if ! command -v jq >/dev/null 2>&1; then _error "no_jq" "jq indisponivel"; return 2; fi
  _h="$TMPDIR_TEST/dp-h-aligned"
  _r="$TMPDIR_TEST/dp-r-aligned"
  _make_release "$_r" || { _error "fixture" ""; return 2; }
  _install_v1 "$_h" "$_r"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "install classico" "$_CAPTURED_EXIT"; return 1; }
  _ip=$(_dp_plugin_home "$_h")
  _dp_mirror_classic_skills_into "$_h" "$_ip"
  _proj="$TMPDIR_TEST/dp-proj-aligned"
  mkdir -p "$_proj"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "aligned exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "[aligned]" || return 1
}

# Regressao do caso de campo: 13 skills da Cloudflare apareceram em
# ~/.claude/skills (espaco COMPARTILHADO) e o Distribution Paths passou a
# acusar `diverged` eternamente, gateando `cstk doctor` com exit 1 sem
# nenhuma acao possivel — os catalogos estavam identicos no que e do cstk.
scenario_doctor_dp_aligned_apesar_de_skills_de_terceiros() {
  if ! command -v jq >/dev/null 2>&1; then _error "no_jq" "jq indisponivel"; return 2; fi
  _h="$TMPDIR_TEST/dp-h-terceiros"
  _r="$TMPDIR_TEST/dp-r-terceiros"
  _make_release "$_r" || { _error "fixture" ""; return 2; }
  _install_v1 "$_h" "$_r"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "install classico" "$_CAPTURED_EXIT"; return 1; }
  _ip=$(_dp_plugin_home "$_h")
  _dp_mirror_classic_skills_into "$_h" "$_ip"

  # Terceiros SO no classico (foi o que o plugin da Cloudflare fez).
  for _n in cloudflare wrangler web-perf; do
    mkdir -p "$_h/.claude/skills/$_n"
    printf '# nao e do cstk\n' > "$_h/.claude/skills/$_n/SKILL.md"
  done
  # `evals/` SO no plugin (build-release.sh remove do tarball classico).
  mkdir -p "$_ip/skills/foo/evals"
  printf '# fixture dev-only\n' > "$_ip/skills/foo/evals/caso.md"

  _proj="$TMPDIR_TEST/dp-proj-terceiros"
  mkdir -p "$_proj"
  _run_doctor_in "$_h" "$_proj"
  assert_stderr_contains "[aligned]" || return 1
  [ "$_CAPTURED_EXIT" = 0 ] \
    || { _fail "exit" "terceiros + evals NAO podem gatear; obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  return 0
}

scenario_doctor_distribution_paths_diverged() {
  if ! command -v jq >/dev/null 2>&1; then _error "no_jq" "jq indisponivel"; return 2; fi
  _h="$TMPDIR_TEST/dp-h-diverged"
  _r="$TMPDIR_TEST/dp-r-diverged"
  _make_release "$_r" || { _error "fixture" ""; return 2; }
  _install_v1 "$_h" "$_r"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "install classico" "$_CAPTURED_EXIT"; return 1; }
  _ip=$(_dp_plugin_home "$_h")
  _dp_mirror_classic_skills_into "$_h" "$_ip"
  # Diverge SO o lado plugin (classico permanece "OK" no manifest).
  printf '# foo — versao diferente no plugin\n' > "$_ip/skills/foo/SKILL.md"
  _proj="$TMPDIR_TEST/dp-proj-diverged"
  mkdir -p "$_proj"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "diverged exit" "esperado 1, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "[diverged]" || return 1
  case "$_CAPTURED_STDERR" in
    *"[ORPHAN]"*|*"[EDITED]"*|*"[MISSING]"*)
      _fail "diverged nao deveria ter drift classico incidental" "$_CAPTURED_STDERR"
      return 1
      ;;
  esac
}

scenario_doctor_distribution_paths_duplicated_hooks() {
  if ! command -v jq >/dev/null 2>&1; then _error "no_jq" "jq indisponivel"; return 2; fi
  _h="$TMPDIR_TEST/dp-h-duplicated"
  _ip=$(_dp_plugin_home "$_h")
  _dp_fill_skills "$_ip" "same"
  _dp_fill_skills "$_h/.claude" "same"
  _proj="$TMPDIR_TEST/dp-proj-duplicated"
  mkdir -p "$_proj/.claude"
  printf '{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"pretooluse-bash-guard.sh"}]}]}}\n' \
    > "$_proj/.claude/settings.json"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "duplicated-hooks exit" "esperado 1, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "[duplicated-hooks]" || return 1
}

# issue #135: registro classico em settings.local.json (`cstk hooks install
# --local`) tambem duplica com o plugin — doctor precisa enxergar os DOIS
# arquivos, senao reporta "aligned" com hook rodando em dobro.
scenario_doctor_distribution_paths_duplicated_hooks_via_settings_local() {
  if ! command -v jq >/dev/null 2>&1; then _error "no_jq" "jq indisponivel"; return 2; fi
  _h="$TMPDIR_TEST/dp-h-duplicated-local"
  _ip=$(_dp_plugin_home "$_h")
  _dp_fill_skills "$_ip" "same"
  _dp_fill_skills "$_h/.claude" "same"
  _proj="$TMPDIR_TEST/dp-proj-duplicated-local"
  mkdir -p "$_proj/.claude"
  # settings.json do time SEM hooks do cstk; registro so no arquivo local.
  printf '{"permissions":{"allow":["Bash(ls:*)"]}}\n' > "$_proj/.claude/settings.json"
  printf '{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"pretooluse-bash-guard.sh"}]}]}}\n' \
    > "$_proj/.claude/settings.local.json"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "duplicated-hooks (local) exit" "esperado 1, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "[duplicated-hooks]" || return 1
  assert_stderr_contains "settings.local.json" || return 1
}

scenario_doctor_distribution_paths_undetermined_installed_json_corrompido() {
  # Scenario 7 do quickstart: settings.json diz habilitado, mas
  # installed_plugins.json esta corrompido -> secao MOSTRADA (gate e o
  # sinal fraco), status=undetermined, exit 0 (aviso, nunca erro fatal).
  if ! command -v jq >/dev/null 2>&1; then _error "no_jq" "jq indisponivel"; return 2; fi
  _h="$TMPDIR_TEST/dp-h-undetermined"
  mkdir -p "$_h/.claude/plugins" "$_h/.claude/skills"
  printf '{' > "$_h/.claude/plugins/installed_plugins.json"
  cat > "$_h/.claude/settings.json" <<'EOF'
{"enabledPlugins": {"cstk@cstk": true}}
EOF
  _proj="$TMPDIR_TEST/dp-proj-undetermined"
  mkdir -p "$_proj"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "undetermined exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "[undetermined]" || return 1
}

# ==== issue #255: plugin sincronizado pela conta claude.ai ====
#
# _dp_synced_home HOME_DIR: plugin "cstk@synced" habilitado (via stub de
# `claude plugin list --json`), SEM installed_plugins.json/enabledPlugins,
# com uma pasta antiga do mesmo nome ao lado. Ecoa o installPath ativo; o
# stub fica em HOME_DIR/claude-stub.
_dp_synced_home() {
  _dsh_acct="$1/.claude/plugins/synced/acct"
  mkdir -p "$_dsh_acct/cstk~g2/.claude-plugin" "$_dsh_acct/cstk~g2/hooks" "$_dsh_acct/cstk/.claude-plugin"
  printf '{"name":"cstk","version":"10.21.0"}\n' > "$_dsh_acct/cstk~g2/.claude-plugin/plugin.json"
  printf '{"name":"cstk","version":"10.19.0"}\n' > "$_dsh_acct/cstk/.claude-plugin/plugin.json"
  printf '{"hooks":{}}\n' > "$_dsh_acct/cstk~g2/hooks/hooks.json"
  cat > "$1/claude-stub" <<EOF
#!/bin/sh
printf '[{"id":"cstk@synced","scope":"synced","enabled":true,"installPath":"%s"}]\n' "$_dsh_acct/cstk~g2"
EOF
  chmod +x "$1/claude-stub"
  printf '%s' "$_dsh_acct/cstk~g2"
}

_run_doctor_synced_in() {
  _rds_home=$1; shift
  _rds_proj=$1; shift
  capture env HOME="$_rds_home" CSTK_LIB="$CSTK_LIB" CSTK_CLAUDE_BIN="$_rds_home/claude-stub" sh -c '
    cd "$1" && shift && . "$CSTK_LIB/doctor.sh" && doctor_main "$@"
  ' doctor_test "$_rds_proj" "$@"
}

scenario_doctor_dp_synced_aligned_com_notas() {
  if ! command -v jq >/dev/null 2>&1; then _error "no_jq" "jq indisponivel"; return 2; fi
  _h="$TMPDIR_TEST/dp-h-synced"
  _r="$TMPDIR_TEST/dp-r-synced"
  _make_release "$_r" || { _error "fixture" ""; return 2; }
  _install_v1 "$_h" "$_r"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "install classico" "$_CAPTURED_EXIT"; return 1; }
  _ip=$(_dp_synced_home "$_h")
  _dp_mirror_classic_skills_into "$_h" "$_ip"
  _proj="$TMPDIR_TEST/dp-proj-synced"
  mkdir -p "$_proj"
  _run_doctor_synced_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "exit" "notas nao gateiam; obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "Distribution Paths (plugin cstk@synced" || return 1
  assert_stderr_contains "[aligned]" || return 1
  assert_stderr_contains "aparece duas vezes" || return 1
  assert_stderr_contains "acct/cstk (versao 10.19.0)" || return 1
}

scenario_doctor_dp_synced_duplicated_hooks() {
  if ! command -v jq >/dev/null 2>&1; then _error "no_jq" "jq indisponivel"; return 2; fi
  _h="$TMPDIR_TEST/dp-h-synced-dup"
  mkdir -p "$_h"
  _ip=$(_dp_synced_home "$_h")
  _dp_fill_skills "$_ip" "same"
  _dp_fill_skills "$_h/.claude" "same"
  _proj="$TMPDIR_TEST/dp-proj-synced-dup"
  mkdir -p "$_proj/.claude"
  printf '{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"pretooluse-bash-guard.sh"}]}]}}\n' \
    > "$_proj/.claude/settings.json"
  _run_doctor_synced_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 1 ] || { _fail "exit" "esperado 1, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "[duplicated-hooks]" || return 1
}

# ==== Shadowed Scope (feature doctor-shadowed-scope, FASE 2 — US1/US2,
# FR-001..FR-005/FR-010; contract doctor-shadowed-scope-output.md).
# Reusa _run_doctor_in (ja resolve cwd=PROJDIR, necessario porque a secao
# le ./.claude/<kind>/.cstk-manifest RELATIVO ao cwd). Todos os cenarios
# aqui MUST sair exit 0 (report-only, contrato §4) — a secao nova nunca
# gateia, independente do achado. ====

# _ss_sha: string de 64 hex chars bem formada (campo 3 do manifesto). O
# valor NAO precisa bater com hash_file real de nada — _doctor_shadow_verdict
# nunca le este campo, so manifest_record_is_valid o valida por FORMA.
_ss_sha() {
  printf 'a%.0s' $(seq 1 64)
}

scenario_doctor_ss_shadowed_diverge_do_catalogo() {
  _h="$TMPDIR_TEST/ss1-h"
  _proj="$TMPDIR_TEST/ss1-proj"
  mkdir -p "$_h/.claude/agents" "$_proj/.claude/agents"
  printf '# foo (catalogo)\n' > "$_h/.claude/agents/foo.md"
  printf '# foo (projeto, editado)\n' > "$_proj/.claude/agents/foo.md"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf 'foo\t0.9.0\t%s\tts\n' "$(_ss_sha)"
  } > "$_proj/.claude/agents/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "ss shadowed exit" "esperado 0 (report-only), obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "Shadowed Scope" || return 1
  assert_stderr_contains "[shadowed]" || return 1
  assert_stderr_contains "agents/foo" || return 1
  assert_stderr_contains "remediacao:" || return 1
}

scenario_doctor_ss_shadow_current_identico_ao_catalogo() {
  _h="$TMPDIR_TEST/ss2-h"
  _proj="$TMPDIR_TEST/ss2-proj"
  mkdir -p "$_h/.claude/agents" "$_proj/.claude/agents"
  printf '# foo identico\n' > "$_h/.claude/agents/foo.md"
  cp "$_h/.claude/agents/foo.md" "$_proj/.claude/agents/foo.md"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf 'foo\t1.0.0\t%s\tts\n' "$(_ss_sha)"
  } > "$_proj/.claude/agents/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "ss shadow-current exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "[shadow-current]" || return 1
  case "$_CAPTURED_STDERR" in
    *"[shadowed]"*) _fail "shadow-current" "nao deveria haver [shadowed] quando o conteudo e identico: $_CAPTURED_STDERR"; return 1 ;;
  esac
  case "$_CAPTURED_STDERR" in
    *"remediacao:"*) _fail "shadow-current" "bloco de remediacao so pode aparecer com count_shadowed >= 1: $_CAPTURED_STDERR"; return 1 ;;
  esac
}

scenario_doctor_ss_unmanaged_upstream_removido_do_catalogo() {
  _h="$TMPDIR_TEST/ss5-h"
  _proj="$TMPDIR_TEST/ss5-proj"
  mkdir -p "$_h/.claude/agents" "$_proj/.claude/agents"
  printf '# bar (projeto)\n' > "$_proj/.claude/agents/bar.md"
  # $_h/.claude/agents/bar.md deliberadamente AUSENTE: removido/renomeado
  # upstream (FR-010).
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf 'bar\t1.0.0\t%s\tts\n' "$(_ss_sha)"
  } > "$_proj/.claude/agents/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "ss unmanaged-upstream exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "[unmanaged-upstream]" || return 1
  assert_stderr_contains "agents/bar" || return 1
  assert_stderr_contains "removido/renomeado upstream" || return 1
  case "$_CAPTURED_STDERR" in
    *"remediacao:"*) _fail "unmanaged-upstream" "unmanaged-upstream nao e shadowed; nao deve emitir bloco de remediacao: $_CAPTURED_STDERR"; return 1 ;;
  esac
}

scenario_doctor_ss_symlink_indeterminate_nunca_hasheia_alvo() {
  _h="$TMPDIR_TEST/ss9b-h"
  _proj="$TMPDIR_TEST/ss9b-proj"
  mkdir -p "$_h/.claude/agents" "$_proj/.claude/agents"
  printf 'SECRET-DO-NOT-LEAK\n' > "$TMPDIR_TEST/secret.txt"
  ln -s "$TMPDIR_TEST/secret.txt" "$_proj/.claude/agents/x.md"
  printf '# x (catalogo)\n' > "$_h/.claude/agents/x.md"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf 'x\t1.0.0\t%s\tts\n' "$(_ss_sha)"
  } > "$_proj/.claude/agents/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "ss symlink exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "[indeterminate]" || return 1
  assert_stderr_contains "symlink" || return 1
  # Nenhum hash do ALVO do symlink (o segredo) pode ter sido calculado nem
  # impresso: compara o prefixo sha256 real do segredo contra a saida.
  _secret_sha_prefix=$(
    env CSTK_LIB="$CSTK_LIB" sh -c '. "$CSTK_LIB/hash.sh"; hash_file "$1"' _ "$TMPDIR_TEST/secret.txt" 2>/dev/null \
      | cut -c1-12
  )
  case "$_CAPTURED_STDERR" in
    *"$_secret_sha_prefix"*) _fail "ss symlink" "hash do alvo do symlink NUNCA pode ser impresso: $_CAPTURED_STDERR"; return 1 ;;
  esac
}

# Cenario 9.a (traversal) + variante "release-wave" (Cenario 4/4.b, task
# 2.1.4): registro com `name` fora de forma NUNCA entra na arvore de
# ShadowVerdict (R1) — nao produz achado algum, so conta no denominador da
# cobertura (FASE 3).
scenario_doctor_ss_traversal_nunca_entra_na_arvore() {
  _h="$TMPDIR_TEST/ss9a-h"
  _proj="$TMPDIR_TEST/ss9a-proj"
  mkdir -p "$_h/.claude/agents" "$_proj/.claude/agents"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf '../../../.ssh/known_hosts\t1.0.0\t%s\tts\n' "$(_ss_sha)"
  } > "$_proj/.claude/agents/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "ss traversal exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  case "$_CAPTURED_STDERR" in
    *"known_hosts"*) _fail "ss traversal" "name com traversal NUNCA pode aparecer na saida: $_CAPTURED_STDERR"; return 1 ;;
    *"[shadowed]"*) _fail "ss traversal" "registro com name invalido nao pode produzir veredito shadowed: $_CAPTURED_STDERR"; return 1 ;;
    *"[indeterminate]"*) _fail "ss traversal" "registro com name invalido nao pode produzir veredito indeterminate: $_CAPTURED_STDERR"; return 1 ;;
    *"[unmanaged-upstream]"*) _fail "ss traversal" "registro com name invalido nao pode produzir veredito unmanaged-upstream: $_CAPTURED_STDERR"; return 1 ;;
    *"[shadow-current]"*) _fail "ss traversal" "registro com name invalido nao pode produzir veredito shadow-current: $_CAPTURED_STDERR"; return 1 ;;
  esac
  assert_stderr_contains "Shadowed Scope" || return 1
}

# Cenario 4/4.b do quickstart (analogo ao caso release-wave, aqui aplicado
# a kind=agents ja que Shadowed Scope so cobre agents/commands): copia
# local sem NENHUMA entrada de manifesto — mesmo com colisao de nome
# contra o catalogo — e estruturalmente inalcancavel: a iteracao parte do
# manifesto, nunca do diretorio (FR-004/FR-005).
scenario_doctor_ss_copia_local_sem_registro_nunca_aparece() {
  _h="$TMPDIR_TEST/ss4-h"
  _proj="$TMPDIR_TEST/ss4-proj"
  mkdir -p "$_h/.claude/agents" "$_proj/.claude/agents"
  printf '# unregistered (catalogo)\n' > "$_h/.claude/agents/unregistered.md"
  printf '# unregistered (projeto, sem registro)\n' > "$_proj/.claude/agents/unregistered.md"
  printf '# cstk manifest v1\n# schema: x\n' > "$_proj/.claude/agents/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "ss copia sem registro exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  # "unregistered" APARECE no sumario CLASSICO (comportamento vizinho,
  # nao criado por esta feature: --scope global default varre
  # $HOME/.claude/agents e acusa [ORPHAN] por nao ter entry no manifesto
  # global — nada a ver com Shadowed Scope). A garantia desta feature e
  # so sobre a secao NOVA: isola o texto apos o cabecalho antes de checar.
  _ss_section=$(printf '%s\n' "$_CAPTURED_STDERR" | awk '/^==> Shadowed Scope/{f=1} f')
  case "$_ss_section" in
    *"unregistered"*) _fail "ss copia sem registro" "copia local sem registro NAO pode ser mencionada pela Shadowed Scope (FR-004/FR-005): $_ss_section"; return 1 ;;
  esac
  assert_stderr_contains "Shadowed Scope" || return 1
}

scenario_doctor_ss_fix_nao_repara_nem_suprime() {
  _h="$TMPDIR_TEST/ss12-h"
  _proj="$TMPDIR_TEST/ss12-proj"
  mkdir -p "$_h/.claude/agents" "$_proj/.claude/agents"
  printf '# foo (catalogo)\n' > "$_h/.claude/agents/foo.md"
  printf '# foo (projeto, editado)\n' > "$_proj/.claude/agents/foo.md"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf 'foo\t0.9.0\t%s\tts\n' "$(_ss_sha)"
  } > "$_proj/.claude/agents/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj" --fix
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "ss --fix exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "[shadowed]" || return 1
  _content=$(cat "$_proj/.claude/agents/foo.md")
  case "$_content" in
    *"editado"*) : ;;
    *) _fail "ss --fix" "--fix NAO pode sobrescrever a copia de projeto (FR-005): $_content"; return 1 ;;
  esac
}

scenario_doctor_ss_deps_nao_emite_secao() {
  _h="$TMPDIR_TEST/ss13-h"
  _proj="$TMPDIR_TEST/ss13-proj"
  mkdir -p "$_h/.claude/agents" "$_proj/.claude/agents"
  printf '# foo (catalogo)\n' > "$_h/.claude/agents/foo.md"
  printf '# foo (projeto, editado)\n' > "$_proj/.claude/agents/foo.md"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf 'foo\t0.9.0\t%s\tts\n' "$(_ss_sha)"
  } > "$_proj/.claude/agents/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj" --deps
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "ss --deps exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  case "$_CAPTURED_STDERR" in
    *"Shadowed Scope"*) _fail "ss --deps" "--deps NAO pode emitir a secao Shadowed Scope: $_CAPTURED_STDERR"; return 1 ;;
  esac
}

# Cenario 9.c: `toolkit_version` (campo 2) NAO passa por
# manifest_name_is_safe (so o campo 1/name passa) — e o vetor real para
# forjar saude via bytes de controle. manifest_scrub_text MUST neutraliza-los
# antes de qualquer impressao (R3).
scenario_doctor_ss_bytes_controle_sanitizados_no_toolkit_version() {
  _h="$TMPDIR_TEST/ss9c-h"
  _proj="$TMPDIR_TEST/ss9c-proj"
  mkdir -p "$_h/.claude/agents" "$_proj/.claude/agents"
  printf '# foo (catalogo)\n' > "$_h/.claude/agents/foo.md"
  printf '# foo (projeto, editado)\n' > "$_proj/.claude/agents/foo.md"
  _forged_ver="1.0$(printf '\033')[FAKE-OK]$(printf '\015')$(printf '\010')END"
  _line=$(printf '%s\t%s\t%s\tts' 'foo' "$_forged_ver" "$(_ss_sha)")
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf '%s\n' "$_line"
  } > "$_proj/.claude/agents/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "ss bytes controle exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "[shadowed]" || return 1
  case "$_CAPTURED_STDERR" in
    *"$(printf '\033')"*) _fail "ss bytes controle" "byte ESC (0x1b) vazou na saida"; return 1 ;;
  esac
  case "$_CAPTURED_STDERR" in
    *"$(printf '\010')"*) _fail "ss bytes controle" "byte backspace (0x08) vazou na saida"; return 1 ;;
  esac
  case "$_CAPTURED_STDERR" in
    *"$(printf '\015')"*) _fail "ss bytes controle" "byte CR (0x0d) vazou na saida"; return 1 ;;
  esac
}

# ==== Declaracao de cobertura (feature doctor-shadowed-scope, FASE 3 —
# US3, FR-006..FR-009; contract §3.4/§3.5, data-model.md
# CoverageDeclaration/ShadowedScopeReport). Isola o texto da secao
# (_ss_section helper local) para nao colidir com o achado classico do
# --scope global default. ====

# Isola o bloco "==> Shadowed Scope" ate a proxima secao (ou fim), mesma
# tecnica de scenario_doctor_ss_copia_local_sem_registro_nunca_aparece.
_ss_section_of() {
  printf '%s\n' "$1" | awk '/^==> Shadowed Scope/{f=1} f'
}

# INV-RC (task 3.4.3/3.4.4) — teste de mutacao PROVOU que `cstk doctor`
# (via doctor_main) NAO tem poder de deteccao para regressoes no `return`
# de _doctor_shadowed_scope: doctor_main chama a funcao como statement
# solto, sem jamais ler `$?` (nem capturar, nem usar em `if`) — o retorno
# interno da secao e estruturalmente inalcancavel pelo exit code do
# comando, ainda mais forte que "sempre retorna 0" (nenhum bug de
# `return 1` la dentro poderia mover o exit mesmo que quisesse). Prova
# empirica (2026-08-27, ANTES desta funcao existir): com
# `_doctor_shadowed_scope` mutada para `return 1` quando
# `count_shadowed >= 1`, a suite inteira (46/46, incluindo
# scenario_doctor_ss_shadowed_diverge_do_catalogo que produz exatamente
# essa condicao) continuou PASS — `cstk doctor` sempre saiu exit 0,
# confirmando que aquele canal e cego para este tipo de regressao.
# Por isso o teste de mutacao real do INV-RC precisa chamar
# _doctor_shadowed_scope DIRETAMENTE (nao via doctor_main) e checar o
# `$?` da propria funcao — e o UNICO caminho que de fato falha sob a
# mutacao (confirmado abaixo: rc=1 direto vs rc=0 via doctor_main, mesma
# mutacao, mesmo fixture).
_run_doctor_ss_direct() {
  _rdsd_home=$1; shift
  _rdsd_proj=$1; shift
  capture env HOME="$_rdsd_home" CSTK_LIB="$CSTK_LIB" sh -c '
    cd "$1" && . "$CSTK_LIB/doctor.sh" && _doctor_shadowed_scope
  ' doctor_test "$_rdsd_proj"
}

scenario_doctor_ss_inv_rc_funcao_direta_retorna_0() {
  _h="$TMPDIR_TEST/invrc-direct-h"
  _proj="$TMPDIR_TEST/invrc-direct-proj"
  mkdir -p "$_h/.claude/agents" "$_proj/.claude/agents"
  printf '# foo cat\n' > "$_h/.claude/agents/foo.md"
  printf '# foo proj\n' > "$_proj/.claude/agents/foo.md"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf 'foo\t1.0\t%s\tts\n' "$(_ss_sha)"
  } > "$_proj/.claude/agents/.cstk-manifest"
  _run_doctor_ss_direct "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "inv-rc direto" "_doctor_shadowed_scope MUST sempre devolver 0 (INV-RC), mesmo com count_shadowed>=1: obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "[shadowed]" || return 1
}

# Cenario 6 (quickstart): 2 registros bem formados + 1 linha sem TAB algum
# ("bar baz malformada"). Expected: D=3, N=2, U=1, [partial]; exit 0
# (report-only). A linha malformada NUNCA produz achado (R1/FR-007).
scenario_doctor_ss_cov_cenario6_linha_sem_tab_partial() {
  _h="$TMPDIR_TEST/cov6-h"
  _proj="$TMPDIR_TEST/cov6-proj"
  mkdir -p "$_h/.claude/agents" "$_proj/.claude/agents"
  printf '# foo\n' > "$_h/.claude/agents/foo.md"
  cp "$_h/.claude/agents/foo.md" "$_proj/.claude/agents/foo.md"
  printf '# bar\n' > "$_h/.claude/agents/bar.md"
  cp "$_h/.claude/agents/bar.md" "$_proj/.claude/agents/bar.md"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf 'foo\t1.0\t%s\tts\n' "$(_ss_sha)"
    printf 'bar\t1.0\t%s\tts\n' "$(_ss_sha)"
    printf 'bar baz malformada\n'
  } > "$_proj/.claude/agents/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "cov6 exit" "esperado 0 (report-only), obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "./.claude/agents/.cstk-manifest    [partial]  registros no arquivo: 3  interpretados: 2  nao interpretados: 1" || return 1
  assert_stderr_contains "[PARCIAL]" || return 1
  case "$_CAPTURED_STDERR" in
    *"bar baz malformada"*) _fail "cov6" "linha malformada NUNCA pode aparecer na saida: $_CAPTURED_STDERR"; return 1 ;;
  esac
}

# Cenario 7 (quickstart): linha de 5 campos TAB (coluna extra desconhecida)
# conta no denominador e NAO no numerador. Expected: [partial] + [PARCIAL].
scenario_doctor_ss_cov_cenario7_coluna_extra_partial() {
  _h="$TMPDIR_TEST/cov7-h"
  _proj="$TMPDIR_TEST/cov7-proj"
  mkdir -p "$_h/.claude/agents" "$_proj/.claude/agents"
  printf '# foo\n' > "$_h/.claude/agents/foo.md"
  cp "$_h/.claude/agents/foo.md" "$_proj/.claude/agents/foo.md"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf 'foo\t1.0\t%s\tts\n' "$(_ss_sha)"
    printf 'extra\t1.0\t%s\tts\tcampo-a-mais\n' "$(_ss_sha)"
  } > "$_proj/.claude/agents/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "cov7 exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "./.claude/agents/.cstk-manifest    [partial]  registros no arquivo: 2  interpretados: 1  nao interpretados: 1" || return 1
  assert_stderr_contains "[PARCIAL]" || return 1
}

# Cenario 8 (quickstart, FR-009): header `# cstk manifest v2` (schema
# futuro/desconhecido). Expected: [unreadable] com D=? N=? e motivo citando
# detect_schema_version (sanitizado — R3); veredito [PARCIAL]; exit 0. A
# fonte NUNCA e omitida nem tratada como [absent] (FR-009 literal).
scenario_doctor_ss_cov_cenario8_header_desconhecido_unreadable() {
  _h="$TMPDIR_TEST/cov8-h"
  _proj="$TMPDIR_TEST/cov8-proj"
  mkdir -p "$_h/.claude/agents" "$_proj/.claude/agents"
  printf '# cstk manifest v2\nfoo\t1.0\t%s\tts\n' "$(_ss_sha)" > "$_proj/.claude/agents/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "cov8 exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "./.claude/agents/.cstk-manifest    [unreadable]  registros no arquivo: ?  interpretados: ?  motivo: manifest: header desconhecido em ./.claude/agents/.cstk-manifest" || return 1
  assert_stderr_contains "[PARCIAL]" || return 1
  case "$_CAPTURED_STDERR" in
    *"[absent]"*"agents"*) _fail "cov8" "fonte com schema ilegivel NAO pode ser tratada como [absent] (FR-009): $_CAPTURED_STDERR"; return 1 ;;
  esac
  # A linha "foo" sob schema desconhecido NAO pode produzir achado algum
  # (nem shadow-current nem shadowed): interpretar dados sob um schema que
  # a propria leitura ja rejeitou repetiria o defeito da feature.
  _ss_sec=$(_ss_section_of "$_CAPTURED_STDERR")
  case "$_ss_sec" in
    *"[shadow-current]"*"agents/foo"*|*"[shadowed]"*"agents/foo"*)
      _fail "cov8" "registro sob schema ilegivel nao pode produzir veredito: $_ss_sec"; return 1 ;;
  esac
}

# Cenario 10 (quickstart) / FASE 5 FR-007: numerador forcado > denominador
# via stub de _doctor_ss_scan_kind (o LACO QUE CLASSIFICA, nao mais o
# validador manifest_count_recognized — apos a correcao FR-007 o numerador
# records_used nasce do classificador, entao so uma mudanca NELE consegue
# produzir esta divergencia). Expected: [inconsistent] com os NUMEROS
# BRUTOS (nunca normalizados/min()); [PARCIAL].
scenario_doctor_ss_cov_cenario10_numerador_forcado_inconsistent() {
  _h="$TMPDIR_TEST/cov10-h"
  _proj="$TMPDIR_TEST/cov10-proj"
  mkdir -p "$_h/.claude/agents" "$_proj/.claude/agents"
  printf '# foo\n' > "$_h/.claude/agents/foo.md"
  cp "$_h/.claude/agents/foo.md" "$_proj/.claude/agents/foo.md"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf 'foo\t1.0\t%s\tts\n' "$(_ss_sha)"
  } > "$_proj/.claude/agents/.cstk-manifest"
  capture env HOME="$_h" CSTK_LIB="$CSTK_LIB" sh -c '
    cd "$1" && shift
    . "$CSTK_LIB/doctor.sh"
    _doctor_ss_scan_kind() { printf "0 0 0 5"; }
    doctor_main "$@"
  ' doctor_test "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "cov10 exit" "esperado 0 (report-only mesmo com contador inconsistente), obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "./.claude/agents/.cstk-manifest  [inconsistent]  registros no arquivo: 1  interpretados: 5  (N > D: inconsistencia interna do contador — reporte este caso)" || return 1
  assert_stderr_contains "[PARCIAL]" || return 1
}

# Task 3.1.3 — borda explicita da entidade CoverageDeclaration: fonte
# encontrada mas com ZERO linhas de dados (so header/schema, sem
# registros) classifica como [full] (D=0 == N=0), nunca [partial] nem
# [absent]. Combinada com a outra fonte tambem full (identica ao
# catalogo) => veredito [OK].
scenario_doctor_ss_cov_zero_registros_e_full() {
  _h="$TMPDIR_TEST/cov-zero-h"
  _proj="$TMPDIR_TEST/cov-zero-proj"
  mkdir -p "$_h/.claude/agents" "$_h/.claude/commands" "$_proj/.claude/agents" "$_proj/.claude/commands"
  printf '# cstk manifest v1\n# schema: x\n' > "$_proj/.claude/agents/.cstk-manifest"
  printf '# cmd\n' > "$_h/.claude/commands/cmd.md"
  cp "$_h/.claude/commands/cmd.md" "$_proj/.claude/commands/cmd.md"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf 'cmd\t1.0\t%s\tts\n' "$(_ss_sha)"
  } > "$_proj/.claude/commands/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "cov-zero exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "./.claude/agents/.cstk-manifest    [full]  registros no arquivo: 0  interpretados: 0  nao interpretados: 0" || return 1
  assert_stderr_contains "[OK] 2 de 2 fontes lidas integralmente; 0 divergencia(s), 0 nao comparado(s)." || return 1
}

# Cenario 3 (quickstart) / task 3.2.3: nenhum manifesto de projeto em
# NENHUM dos dois kinds. A declaracao de cobertura ainda sai, com ambas as
# fontes [absent] e 0/0/0 — ausencia DECLARADA, nunca omitida (FR-006).
scenario_doctor_ss_cov_cenario3_sem_manifesto_projeto_f0() {
  _h="$TMPDIR_TEST/cov3-h"
  _proj="$TMPDIR_TEST/cov3-proj"
  mkdir -p "$_h/.claude/agents" "$_proj"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "cov3 exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "fontes declaradas: ./.claude/agents/.cstk-manifest, ./.claude/commands/.cstk-manifest" || return 1
  assert_stderr_contains "fontes encontradas: 0 de 2" || return 1
  assert_stderr_contains "fontes lidas com sucesso: 0 de 2" || return 1
  assert_stderr_contains "./.claude/agents/.cstk-manifest    [absent]  registros no arquivo: 0  interpretados: 0  nao interpretados: 0" || return 1
  assert_stderr_contains "./.claude/commands/.cstk-manifest    [absent]  registros no arquivo: 0  interpretados: 0  nao interpretados: 0" || return 1
  assert_stderr_contains "[SEM-FONTE] nenhum manifesto de escopo de projeto encontrado no CWD; nada foi comparado." || return 1
}

# Task 3.1.1 (edge): F=1 — uma fonte ausente (agents), a outra full
# (commands). Corner nao explicitado literalmente pela tabela do Cenario
# 20 do quickstart (que so cobre F=0 e F=2); decisao operacional registrada
# na execucao: PARCIAL generaliza "cobertura incompleta" para qualquer
# combinacao != (F=0) e != (F=R=2), incluindo fonte ausente isolada — o
# enum tem so 4 rotulos e nenhum deles seria mais preciso que PARCIAL aqui.
scenario_doctor_ss_cov_f1_uma_fonte_ausente_parcial() {
  _h="$TMPDIR_TEST/covf1-h"
  _proj="$TMPDIR_TEST/covf1-proj"
  mkdir -p "$_h/.claude/commands" "$_proj/.claude/commands"
  printf '# cmd\n' > "$_h/.claude/commands/cmd.md"
  cp "$_h/.claude/commands/cmd.md" "$_proj/.claude/commands/cmd.md"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf 'cmd\t1.0\t%s\tts\n' "$(_ss_sha)"
  } > "$_proj/.claude/commands/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "covf1 exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "fontes encontradas: 1 de 2" || return 1
  assert_stderr_contains "fontes lidas com sucesso: 1 de 2" || return 1
  assert_stderr_contains "./.claude/agents/.cstk-manifest    [absent]  registros no arquivo: 0  interpretados: 0  nao interpretados: 0" || return 1
  assert_stderr_contains "[PARCIAL] cobertura incompleta: 1 de 2 fontes lidas apenas em parte" || return 1
  case "$_CAPTURED_STDERR" in
    *"[OK]"*) _fail "covf1" "[OK] MUST NOT sair com F < 2: $_CAPTURED_STDERR"; return 1 ;;
    *"[SEM-FONTE]"*) _fail "covf1" "F=1 != F=0, SEM-FONTE seria falso: $_CAPTURED_STDERR"; return 1 ;;
  esac
}

# ==== Cenario 20 (quickstart) — rotulo de veredito: [OK] so quando as
# tres condicoes valem. 7 linhas da tabela, uma funcao por linha. ====

scenario_doctor_ss_verdict_ok_tudo_identico() {
  _h="$TMPDIR_TEST/v1-h"
  _proj="$TMPDIR_TEST/v1-proj"
  mkdir -p "$_h/.claude/agents" "$_h/.claude/commands" "$_proj/.claude/agents" "$_proj/.claude/commands"
  printf '# foo\n' > "$_h/.claude/agents/foo.md"
  cp "$_h/.claude/agents/foo.md" "$_proj/.claude/agents/foo.md"
  printf '# cmd\n' > "$_h/.claude/commands/cmd.md"
  cp "$_h/.claude/commands/cmd.md" "$_proj/.claude/commands/cmd.md"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf 'foo\t1.0\t%s\tts\n' "$(_ss_sha)"
  } > "$_proj/.claude/agents/.cstk-manifest"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf 'cmd\t1.0\t%s\tts\n' "$(_ss_sha)"
  } > "$_proj/.claude/commands/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "v1 exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "[OK] 2 de 2 fontes lidas integralmente; 0 divergencia(s), 0 nao comparado(s)." || return 1
}

scenario_doctor_ss_verdict_achados_uma_divergencia() {
  _h="$TMPDIR_TEST/v2-h"
  _proj="$TMPDIR_TEST/v2-proj"
  mkdir -p "$_h/.claude/agents" "$_h/.claude/commands" "$_proj/.claude/agents" "$_proj/.claude/commands"
  printf '# foo cat\n' > "$_h/.claude/agents/foo.md"
  printf '# foo proj\n' > "$_proj/.claude/agents/foo.md"
  printf '# cmd\n' > "$_h/.claude/commands/cmd.md"
  cp "$_h/.claude/commands/cmd.md" "$_proj/.claude/commands/cmd.md"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf 'foo\t1.0\t%s\tts\n' "$(_ss_sha)"
  } > "$_proj/.claude/agents/.cstk-manifest"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf 'cmd\t1.0\t%s\tts\n' "$(_ss_sha)"
  } > "$_proj/.claude/commands/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "v2 exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "[ACHADOS] 2 de 2 fontes lidas integralmente; 1 divergencia(s), 0 nao comparado(s) — informativo, nao altera o exit code." || return 1
  case "$_CAPTURED_STDERR" in
    *"[OK]"*) _fail "v2" "[OK] MUST NOT sair ao lado de uma divergencia real: $_CAPTURED_STDERR"; return 1 ;;
  esac
}

scenario_doctor_ss_verdict_achados_symlink_nao_comparado() {
  _h="$TMPDIR_TEST/v3-h"
  _proj="$TMPDIR_TEST/v3-proj"
  mkdir -p "$_h/.claude/agents" "$_h/.claude/commands" "$_proj/.claude/agents" "$_proj/.claude/commands"
  printf 'SECRET\n' > "$TMPDIR_TEST/v3-secret.txt"
  ln -s "$TMPDIR_TEST/v3-secret.txt" "$_proj/.claude/agents/foo.md"
  printf '# foo cat\n' > "$_h/.claude/agents/foo.md"
  printf '# cmd\n' > "$_h/.claude/commands/cmd.md"
  cp "$_h/.claude/commands/cmd.md" "$_proj/.claude/commands/cmd.md"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf 'foo\t1.0\t%s\tts\n' "$(_ss_sha)"
  } > "$_proj/.claude/agents/.cstk-manifest"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf 'cmd\t1.0\t%s\tts\n' "$(_ss_sha)"
  } > "$_proj/.claude/commands/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "v3 exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  # Registro FOI interpretado (produziu veredito indeterminate) => a fonte
  # segue [full]; so a clausula count_nao_comparado>=1 impede [OK].
  assert_stderr_contains "./.claude/agents/.cstk-manifest    [full]  registros no arquivo: 1  interpretados: 1  nao interpretados: 0" || return 1
  assert_stderr_contains "[ACHADOS] 2 de 2 fontes lidas integralmente; 0 divergencia(s), 1 nao comparado(s) — informativo, nao altera o exit code." || return 1
  case "$_CAPTURED_STDERR" in
    *"[OK]"*) _fail "v3" "[OK] ao lado de comparacao impossivel por symlink e o falso OK que a feature existe para matar: $_CAPTURED_STDERR"; return 1 ;;
  esac
}

scenario_doctor_ss_verdict_achados_unmanaged_upstream_nao_comparado() {
  _h="$TMPDIR_TEST/v4-h"
  _proj="$TMPDIR_TEST/v4-proj"
  mkdir -p "$_h/.claude/agents" "$_h/.claude/commands" "$_proj/.claude/agents" "$_proj/.claude/commands"
  printf '# bar proj\n' > "$_proj/.claude/agents/bar.md"
  # $_h/.claude/agents/bar.md deliberadamente ausente (removido upstream).
  printf '# cmd\n' > "$_h/.claude/commands/cmd.md"
  cp "$_h/.claude/commands/cmd.md" "$_proj/.claude/commands/cmd.md"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf 'bar\t1.0\t%s\tts\n' "$(_ss_sha)"
  } > "$_proj/.claude/agents/.cstk-manifest"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    printf 'cmd\t1.0\t%s\tts\n' "$(_ss_sha)"
  } > "$_proj/.claude/commands/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "v4 exit" "esperado 0, obtido $_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stderr_contains "[ACHADOS] 2 de 2 fontes lidas integralmente; 0 divergencia(s), 1 nao comparado(s) — informativo, nao altera o exit code." || return 1
  case "$_CAPTURED_STDERR" in
    *"[OK]"*) _fail "v4" "FR-010: unmanaged-upstream nao pode ser contabilizado como saudavel (ausencia de comparacao possivel): $_CAPTURED_STDERR"; return 1 ;;
  esac
}

scenario_doctor_ss_verdict_parcial_linha_malformada() {
  scenario_doctor_ss_cov_cenario6_linha_sem_tab_partial
}

scenario_doctor_ss_verdict_parcial_header_desconhecido() {
  scenario_doctor_ss_cov_cenario8_header_desconhecido_unreadable
}

scenario_doctor_ss_verdict_sem_fonte_nenhum_manifesto() {
  scenario_doctor_ss_cov_cenario3_sem_manifesto_projeto_f0
}

# ==== INV-RC (task 3.4.3) — matriz de fixtures adversariais NOVAS desta
# FASE (as demais linhas da tabela de 15 do Cenario 19 — shadowed,
# shadow-current, unmanaged-upstream, symlink, projeto-ausente, traversal,
# bytes de controle — ja tem cobertura individual de exit==0 nos cenarios
# da FASE 2 acima; esta funcao cobre as linhas 6/7/8/9/10/14/15, que sao as
# introduzidas pela declaracao de cobertura). Para cada fixture: exit == 0
# E a secao emitiu o diagnostico esperado (nunca pulada silenciosamente).
scenario_doctor_ss_inv_rc_matriz_fixtures_cobertura() {
  _fail_any=0

  # Linha 6: linha sem TAB -> partial.
  _h="$TMPDIR_TEST/invrc6-h"; _proj="$TMPDIR_TEST/invrc6-proj"
  mkdir -p "$_h/.claude/agents" "$_proj/.claude/agents"
  { printf '# cstk manifest v1\n# schema: x\n'; printf 'bar baz malformada\n'; } > "$_proj/.claude/agents/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj"
  if [ "$_CAPTURED_EXIT" != 0 ]; then _fail "invrc-6" "exit $_CAPTURED_EXIT"; _fail_any=1; fi
  case "$_CAPTURED_STDERR" in *"[partial]"*) : ;; *) _fail "invrc-6" "sem achado [partial]: $_CAPTURED_STDERR"; _fail_any=1 ;; esac

  # Linha 8: header desconhecido -> unreadable.
  _h="$TMPDIR_TEST/invrc8-h"; _proj="$TMPDIR_TEST/invrc8-proj"
  mkdir -p "$_h/.claude/agents" "$_proj/.claude/agents"
  printf '# cstk manifest v2\n' > "$_proj/.claude/agents/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj"
  if [ "$_CAPTURED_EXIT" != 0 ]; then _fail "invrc-8" "exit $_CAPTURED_EXIT"; _fail_any=1; fi
  case "$_CAPTURED_STDERR" in *"[unreadable]"*) : ;; *) _fail "invrc-8" "sem achado [unreadable]: $_CAPTURED_STDERR"; _fail_any=1 ;; esac

  # Linha 9: numerador forcado > denominador via stub do CLASSIFICADOR
  # (_doctor_ss_scan_kind — FR-007) -> inconsistent.
  _h="$TMPDIR_TEST/invrc9-h"; _proj="$TMPDIR_TEST/invrc9-proj"
  mkdir -p "$_h/.claude/agents" "$_proj/.claude/agents"
  printf '# foo\n' > "$_h/.claude/agents/foo.md"
  cp "$_h/.claude/agents/foo.md" "$_proj/.claude/agents/foo.md"
  { printf '# cstk manifest v1\n# schema: x\n'; printf 'foo\t1.0\t%s\tts\n' "$(_ss_sha)"; } > "$_proj/.claude/agents/.cstk-manifest"
  capture env HOME="$_h" CSTK_LIB="$CSTK_LIB" sh -c '
    cd "$1" && shift
    . "$CSTK_LIB/doctor.sh"
    _doctor_ss_scan_kind() { printf "0 0 0 5"; }
    doctor_main "$@"
  ' doctor_test "$_proj"
  if [ "$_CAPTURED_EXIT" != 0 ]; then _fail "invrc-9" "exit $_CAPTURED_EXIT"; _fail_any=1; fi
  case "$_CAPTURED_STDERR" in *"[inconsistent]"*) : ;; *) _fail "invrc-9" "sem achado [inconsistent]: $_CAPTURED_STDERR"; _fail_any=1 ;; esac

  # Linha 10: manifesto ausente nos dois kinds -> absent / F=0.
  _h="$TMPDIR_TEST/invrc10-h"; _proj="$TMPDIR_TEST/invrc10-proj"
  mkdir -p "$_h/.claude/agents" "$_proj"
  _run_doctor_in "$_h" "$_proj"
  if [ "$_CAPTURED_EXIT" != 0 ]; then _fail "invrc-10" "exit $_CAPTURED_EXIT"; _fail_any=1; fi
  case "$_CAPTURED_STDERR" in *"[SEM-FONTE]"*) : ;; *) _fail "invrc-10" "sem veredito [SEM-FONTE]: $_CAPTURED_STDERR"; _fail_any=1 ;; esac

  # Linha 14: manifesto com 10.001 linhas de dados -> unreadable (teto-excedido).
  _h="$TMPDIR_TEST/invrc14-h"; _proj="$TMPDIR_TEST/invrc14-proj"
  mkdir -p "$_h/.claude/agents" "$_proj/.claude/agents"
  { printf '# cstk manifest v1\n# schema: x\n'; awk 'BEGIN { for (i=0;i<10001;i++) print "line" i }'; } > "$_proj/.claude/agents/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj"
  if [ "$_CAPTURED_EXIT" != 0 ]; then _fail "invrc-14" "exit $_CAPTURED_EXIT"; _fail_any=1; fi
  case "$_CAPTURED_STDERR" in *"[unreadable]"*"teto-excedido"*) : ;; *) _fail "invrc-14" "sem achado [unreadable]/teto-excedido: $_CAPTURED_STDERR"; _fail_any=1 ;; esac

  # Linha 15: registro unico de 50 MB sem \n -> unreadable (teto-excedido),
  # imposto por LEITURA LIMITADA (nao por checagem a posteriori — §7 R5).
  _h="$TMPDIR_TEST/invrc15-h"; _proj="$TMPDIR_TEST/invrc15-proj"
  mkdir -p "$_h/.claude/agents" "$_proj/.claude/agents"
  {
    printf '# cstk manifest v1\n# schema: x\n'
    dd if=/dev/zero bs=1M count=50 2>/dev/null | tr '\0' 'a'
  } > "$_proj/.claude/agents/.cstk-manifest"
  _run_doctor_in "$_h" "$_proj"
  if [ "$_CAPTURED_EXIT" != 0 ]; then _fail "invrc-15" "exit $_CAPTURED_EXIT"; _fail_any=1; fi
  case "$_CAPTURED_STDERR" in *"[unreadable]"*"teto-excedido"*) : ;; *) _fail "invrc-15" "sem achado [unreadable]/teto-excedido: $_CAPTURED_STDERR"; _fail_any=1 ;; esac

  [ "$_fail_any" = 0 ] || return 1
  return 0
}

run_all_scenarios
