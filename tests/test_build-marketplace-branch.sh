#!/bin/sh
# test_build-marketplace-branch.sh — testes de scripts/build-marketplace-branch.sh
#
# Cobre: arvore gerada so com .claude-plugin/ + plugins/ + licencas +
# .gitattributes sem regra de archive; blobs identicos aos da origem; nada fora
# do escopo (docs/, tests/...); idempotencia com --parent; historico linear;
# guardas (manifesto ausente, source fora de ./plugins/, source ausente,
# .gitattributes com export-*, source aninhado); --only (filtra manifesto e
# pastas, repetivel, nome desconhecido/invalido); pasta nao referenciada pelo
# manifesto nao viaja; uso invalido; arvore de trabalho intacta.

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")" && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"

. "$TESTS_ROOT/lib/harness.sh"

BUILD="$REPO_ROOT/scripts/build-marketplace-branch.sh"

# Repo sintetico: marketplace com 2 plugins + arquivos que NAO devem viajar.
# Arg opcional: conteudo alternativo do marketplace.json.
_mk_repo() {
  _r="$TMPDIR_TEST/repo"
  rm -rf "$_r"
  mkdir -p "$_r/.claude-plugin" "$_r/plugins/a/skills/x" "$_r/plugins/b" "$_r/docs" "$_r/tests"
  git -C "$_r" init -q
  git -C "$_r" config user.email t@example.invalid
  git -C "$_r" config user.name t
  git -C "$_r" config commit.gpgsign false
  if [ -n "${1:-}" ]; then
    printf '%s\n' "$1" > "$_r/.claude-plugin/marketplace.json"
  else
    printf '%s\n' '{"name":"m","plugins":[{"name":"a","source":"./plugins/a"},{"name":"b","source":"./plugins/b"}]}' \
      > "$_r/.claude-plugin/marketplace.json"
  fi
  printf 'skill\n' > "$_r/plugins/a/skills/x/SKILL.md"
  printf 'b\n' > "$_r/plugins/b/README.md"
  printf 'MIT\n' > "$_r/LICENSE"
  printf 'notices\n' > "$_r/THIRD-PARTY-NOTICES.md"
  printf 'doc\n' > "$_r/docs/x.md"
  printf 'test\n' > "$_r/tests/t.sh"
  printf 'panel/.claude export-ignore\n' > "$_r/.gitattributes"
  git -C "$_r" add -A
  git -C "$_r" commit -q -m init
  printf '%s\n' "$_r"
}

_build() {
  ( cd "$1" && shift && sh "$BUILD" "$@" )
}

scenario_arvore_so_com_plugins_e_licencas() {
  _r=$(_mk_repo)
  _c=$(_build "$_r" --source HEAD) || { _error "build" "falhou"; return 2; }
  _top=$(git -C "$_r" ls-tree --name-only "$_c" | tr '\n' ' ')
  [ "$_top" = ".claude-plugin .gitattributes LICENSE README.md THIRD-PARTY-NOTICES.md plugins " ] \
    || { _fail "topo" "obtido: $_top"; return 1; }
  [ "$(git -C "$_r" rev-parse "$_c:plugins")" = "$(git -C "$_r" rev-parse HEAD:plugins)" ] \
    || { _fail "plugins" "arvore plugins/ difere da origem"; return 1; }
  [ "$(git -C "$_r" rev-parse "$_c:.claude-plugin")" = "$(git -C "$_r" rev-parse HEAD:.claude-plugin)" ] \
    || { _fail "manifesto" ".claude-plugin/ difere da origem"; return 1; }
}

scenario_gitattributes_sem_regra_de_archive() {
  _r=$(_mk_repo)
  _c=$(_build "$_r" --source HEAD) || { _error "build" "falhou"; return 2; }
  _ga=$(git -C "$_r" show "$_c:.gitattributes")
  case "$_ga" in *export-*) _fail "gitattributes" "regra de archive presente"; return 1 ;; esac
  case "$_ga" in *"* text=auto eol=lf"*) ;; *) _fail "gitattributes" "sem eol=lf"; return 1 ;; esac
}

scenario_readme_cita_commit_de_origem() {
  _r=$(_mk_repo)
  _c=$(_build "$_r" --source HEAD) || { _error "build" "falhou"; return 2; }
  _src=$(git -C "$_r" rev-parse HEAD)
  git -C "$_r" show "$_c:README.md" | grep -q "Source commit: $_src" \
    || { _fail "readme" "sem sha da origem"; return 1; }
}

scenario_idempotente_com_parent() {
  _r=$(_mk_repo)
  _c1=$(_build "$_r" --source HEAD) || { _error "build" "falhou"; return 2; }
  _c2=$(_build "$_r" --source HEAD --parent "$_c1") || { _error "build" "falhou"; return 2; }
  [ "$_c1" = "$_c2" ] || { _fail "idempotencia" "$_c1 != $_c2"; return 1; }
}

scenario_mudanca_gera_commit_filho_do_parent() {
  _r=$(_mk_repo)
  _c1=$(_build "$_r" --source HEAD) || { _error "build" "falhou"; return 2; }
  printf 'v2\n' > "$_r/plugins/b/README.md"
  git -C "$_r" commit -q -am v2
  _c2=$(_build "$_r" --source HEAD --parent "$_c1") || { _error "build" "falhou"; return 2; }
  [ "$_c1" != "$_c2" ] || { _fail "commit" "nao gerou commit novo"; return 1; }
  [ "$(git -C "$_r" rev-parse "$_c2^")" = "$_c1" ] || { _fail "parent" "nao descende do parent"; return 1; }
}

scenario_mudanca_fora_de_plugins_nao_altera_arvore() {
  _r=$(_mk_repo)
  _c1=$(_build "$_r" --source HEAD) || { _error "build" "falhou"; return 2; }
  printf 'doc2\n' > "$_r/docs/x.md"
  git -C "$_r" commit -q -am doc2
  _c2=$(_build "$_r" --source HEAD --parent "$_c1") || { _error "build" "falhou"; return 2; }
  # README cita o sha da origem, logo a arvore muda so por ele.
  _diff=$(git -C "$_r" diff --name-only "$_c1" "$_c2")
  [ "$_diff" = "README.md" ] || { _fail "escopo" "diff inesperado: $_diff"; return 1; }
}

scenario_nao_toca_arvore_de_trabalho() {
  _r=$(_mk_repo)
  _before=$(git -C "$_r" status --porcelain; git -C "$_r" rev-parse HEAD)
  _build "$_r" --source HEAD >/dev/null || { _error "build" "falhou"; return 2; }
  _after=$(git -C "$_r" status --porcelain; git -C "$_r" rev-parse HEAD)
  [ "$_before" = "$_after" ] || { _fail "efeito colateral" "status/HEAD mudou"; return 1; }
}

scenario_recusa_source_fora_de_plugins() {
  _r=$(_mk_repo '{"name":"m","plugins":[{"name":"a","source":"./docs"}]}')
  cd "$_r" || return 2
  assert_exit 1 sh "$BUILD" --source HEAD || return 1
  assert_stderr_contains "source fora de ./plugins/" || return 1
}

scenario_recusa_source_com_ponto_ponto() {
  _r=$(_mk_repo '{"name":"m","plugins":[{"name":"a","source":"./plugins/../docs"}]}')
  cd "$_r" || return 2
  assert_exit 1 sh "$BUILD" --source HEAD || return 1
  assert_stderr_contains "source com '..'" || return 1
}

scenario_recusa_source_ausente() {
  _r=$(_mk_repo '{"name":"m","plugins":[{"name":"z","source":"./plugins/z"}]}')
  cd "$_r" || return 2
  assert_exit 1 sh "$BUILD" --source HEAD || return 1
  assert_stderr_contains "source ausente na origem: ./plugins/z" || return 1
}

scenario_recusa_source_nao_string() {
  _r=$(_mk_repo '{"name":"m","plugins":[{"name":"a","source":{"source":"github","repo":"x/y"}}]}')
  cd "$_r" || return 2
  assert_exit 1 sh "$BUILD" --source HEAD || return 1
  assert_stderr_contains "source fora de ./plugins/: <nao-string>" || return 1
}

scenario_recusa_gitattributes_com_export_em_plugin() {
  _r=$(_mk_repo)
  printf 'x export-ignore\n' > "$_r/plugins/a/.gitattributes"
  git -C "$_r" add -A && git -C "$_r" commit -q -m ga
  cd "$_r" || return 2
  assert_exit 1 sh "$BUILD" --source HEAD || return 1
  assert_stderr_contains "regra export-* em plugins/a/.gitattributes" || return 1
}

scenario_recusa_origem_sem_manifesto() {
  _r=$(_mk_repo)
  git -C "$_r" rm -q .claude-plugin/marketplace.json && git -C "$_r" commit -q -m rm
  cd "$_r" || return 2
  assert_exit 1 sh "$BUILD" --source HEAD || return 1
  assert_stderr_contains "origem sem .claude-plugin/marketplace.json" || return 1
}

scenario_uso_invalido() {
  _r=$(_mk_repo)
  cd "$_r" || return 2
  assert_exit 2 sh "$BUILD" || return 1
  assert_exit 2 sh "$BUILD" --source || return 1
  assert_exit 2 sh "$BUILD" --bogus x || return 1
}

scenario_origem_inexistente() {
  _r=$(_mk_repo)
  cd "$_r" || return 2
  assert_exit 1 sh "$BUILD" --source nao-existe || return 1
  assert_stderr_contains "origem invalida" || return 1
}

scenario_only_filtra_manifesto_e_pastas() {
  _r=$(_mk_repo)
  _c=$(_build "$_r" --source HEAD --only a) || { _error "build" "falhou"; return 2; }
  _dirs=$(git -C "$_r" ls-tree --name-only "$_c:plugins" | tr '\n' ' ')
  [ "$_dirs" = "a " ] || { _fail "pastas" "obtido: $_dirs"; return 1; }
  _names=$(git -C "$_r" show "$_c:.claude-plugin/marketplace.json" | jq -c '[.plugins[].name]')
  [ "$_names" = '["a"]' ] || { _fail "manifesto" "obtido: $_names"; return 1; }
  _name=$(git -C "$_r" show "$_c:.claude-plugin/marketplace.json" | jq -r '.name')
  [ "$_name" = "m" ] || { _fail "manifesto" "campos de topo perdidos"; return 1; }
  [ "$(git -C "$_r" rev-parse "$_c:plugins/a")" = "$(git -C "$_r" rev-parse HEAD:plugins/a)" ] \
    || { _fail "plugin" "plugins/a difere da origem"; return 1; }
}

scenario_only_repetivel_mantem_ordem_do_manifesto() {
  _r=$(_mk_repo)
  _c=$(_build "$_r" --source HEAD --only b --only a) || { _error "build" "falhou"; return 2; }
  _names=$(git -C "$_r" show "$_c:.claude-plugin/marketplace.json" | jq -c '[.plugins[].name]')
  [ "$_names" = '["a","b"]' ] || { _fail "manifesto" "obtido: $_names"; return 1; }
}

scenario_only_recusa_plugin_desconhecido() {
  _r=$(_mk_repo)
  cd "$_r" || return 2
  assert_exit 1 sh "$BUILD" --source HEAD --only a --only zz || return 1
  assert_stderr_contains "plugin nao listado em .claude-plugin/marketplace.json: zz" || return 1
}

scenario_only_recusa_nome_invalido() {
  _r=$(_mk_repo)
  cd "$_r" || return 2
  assert_exit 2 sh "$BUILD" --source HEAD --only 'a b' || return 1
  assert_exit 2 sh "$BUILD" --source HEAD --only '' || return 1
}

scenario_pasta_nao_referenciada_nao_viaja() {
  _r=$(_mk_repo '{"name":"m","plugins":[{"name":"a","source":"./plugins/a"}]}')
  _c=$(_build "$_r" --source HEAD) || { _error "build" "falhou"; return 2; }
  _dirs=$(git -C "$_r" ls-tree --name-only "$_c:plugins" | tr '\n' ' ')
  [ "$_dirs" = "a " ] || { _fail "pastas" "obtido: $_dirs"; return 1; }
}

scenario_recusa_source_aninhado() {
  _r=$(_mk_repo '{"name":"m","plugins":[{"name":"x","source":"./plugins/a/skills"}]}')
  cd "$_r" || return 2
  assert_exit 1 sh "$BUILD" --source HEAD || return 1
  assert_stderr_contains "source aninhado em ./plugins/" || return 1
}

scenario_export_em_plugin_excluido_nao_bloqueia() {
  _r=$(_mk_repo)
  printf 'x export-ignore\n' > "$_r/plugins/b/.gitattributes"
  git -C "$_r" add -A && git -C "$_r" commit -q -m ga
  _c=$(_build "$_r" --source HEAD --only a) || { _fail "build" "recusou plugin fora da branch"; return 1; }
  [ -n "$_c" ] || return 1
}

run_all_scenarios "$0"
