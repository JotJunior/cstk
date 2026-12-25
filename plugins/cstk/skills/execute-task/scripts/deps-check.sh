#!/bin/sh
# deps-check.sh — checagem deterministica de dependencias (issue #311).
#
# Sem rede e sem instalar nada: so le arquivos do projeto e o git. Tres
# subcomandos, cada um com uma pergunta:
#
#   lockfile  o manifest que declara dependencias tem lockfile versionado?
#   diff      que dependencias foram adicionadas, atualizadas ou removidas
#             entre uma referencia do git e a arvore de trabalho?
#   min-age   o projeto configura idade minima para versao nova?
#
# O script NAO varre vulnerabilidades e NAO decide severidade: ele produz
# evidencia. O que vira achado e decisao da skill owasp-security ("A
# dependency is not a finding by itself").
#
# Uso:
#   deps-check.sh lockfile [--root DIR] [--changed [--base REF | --merge-base BRANCH]]
#   deps-check.sh diff     [--root DIR] [--base REF | --merge-base BRANCH]
#   deps-check.sh min-age  [--root DIR] [--min-days N]
#
# Saida: uma linha por registro em stdout, campos separados por `|`.
#
#   DEPS|lockfile|<status>|<manifest>|<lockfile ou ->
#       status: ok          lockfile existe e esta versionado
#               untracked   lockfile existe no disco, fora do git
#               missing     nenhum lockfile
#               allowlisted missing/untracked liberado pelo arquivo de excecao
#   DEPS|lockfile|summary|ok=N|missing=N|untracked=N|allowlisted=N
#
#   DEPS|diff|<added|updated|removed>|<lockfile>|<pacote>|<antes>|<depois>
#   DEPS|diff|unparsed|<lockfile>|-|-|-
#       o lockfile mudou e o script nao soube ler: a mudanca existe e nao
#       foi listada (nunca silencio).
#   DEPS|diff|summary|lockfiles=N|added=N|updated=N|removed=N|unparsed=N
#
#   DEPS|min-age|<status>|<gerenciador>|<lockfile>|<arquivo de config ou ->|<valor ou ->
#       uma linha por lockfile encontrado.
#       status: configured      configurado, no minimo --min-days
#               below           configurado abaixo de --min-days
#               not-configured  o gerenciador tem a chave e o projeto nao usa
#               not-checked     gerenciador sem chave conferida neste script
#   DEPS|min-age|summary|configured=N|below=N|not-configured=N|not-checked=N
#
# Manifest -> lockfile aceito (no mesmo diretorio; para package.json,
# pyproject.toml e Cargo.toml tambem num diretorio acima, ate a raiz, que e
# onde fica o lockfile de um workspace):
#   package.json   package-lock.json, npm-shrinkwrap.json, pnpm-lock.yaml,
#                  yarn.lock, bun.lock, bun.lockb
#   pyproject.toml uv.lock, poetry.lock, pdm.lock
#   Pipfile        Pipfile.lock
#   go.mod         go.sum
#   Cargo.toml     Cargo.lock
#   Gemfile        Gemfile.lock
#   composer.json  composer.lock
# Manifest sem dependencia declarada nao e cobrado. Arquivos sob
# `node_modules/` e `vendor/` ficam de fora dos tres subcomandos, assim como
# o que o `.gitignore` esconde.
#
# `lockfile --changed` cobra so o manifest que mudou (ele ou o lockfile dele)
# entre a referencia e a arvore de trabalho, mais o manifest novo ainda nao
# versionado. E a forma usada por tarefa: um manifest antigo sem lockfile,
# que a tarefa nao tocou, nao entra.
#
# Formatos lidos pelo `diff`, cada um conferido contra um arquivo real
# (gerado pela ferramenta ou baixado de repositorio publico, em 2026-12-24):
#   package-lock.json / npm-shrinkwrap.json  lockfileVersion 1 e 3 (npm 11)
#   pnpm-lock.yaml                           lockfileVersion 9.0 (pnpm 12)
#   yarn.lock                                v1 e berry (__metadata 10)
#   uv.lock, poetry.lock, pdm.lock, Cargo.lock   tabelas [[package]]
#   go.mod                                   linhas `require`
#   Gemfile.lock                             secoes GEM e GIT
#   composer.lock, Pipfile.lock              JSON
# bun.lock, bun.lockb e go.sum nao sao lidos: `unparsed` (go.sum so quando
# o go.mod ao lado nao mudou). package-lock.json, composer.lock e
# Pipfile.lock precisam de `jq`; sem ele, `unparsed`.
#
# Idade minima (chaves conferidas na documentacao ou na ferramenta):
#   npm   `min-release-age` no `.npmrc`, em dias (npm 11.19.1)
#   pnpm  `minimumReleaseAge` no `pnpm-workspace.yaml`, em minutos (pnpm.io)
#   uv    `exclude-newer` em `[tool.uv]` do `pyproject.toml` ou na raiz do
#         `uv.toml` (uv 0.13.9, os dois vistos funcionando); so duracao
#         relativa em dias e comparada com --min-days
# O arquivo de configuracao e procurado no diretorio do lockfile. So o que
# esta no projeto conta: configuracao do usuario ou da maquina nao e lida.
# Os demais gerenciadores saem como `not-checked`.
#
# Arquivo de excecao: <root>/.claude/deps-check-allow, uma regra por linha:
#   lockfile <glob do manifest>
# Linha vazia e linha com `#` sao ignoradas. O glob segue `case` do shell,
# sobre o caminho do manifest relativo a raiz. Biblioteca publicada que nao
# versiona lockfile de proposito entra aqui.
#
# Exit codes:
#   0 ok (lockfile: nada missing/untracked; diff e min-age: sempre que rodou)
#   1 lockfile: ha manifest com lockfile missing ou untracked
#   2 uso incorreto, ou `diff` fora de um repositorio git
#
# POSIX sh + awk; git para `diff` e para saber o que esta versionado.

set -u

_DC_NAME="deps-check"

_dc_die() { printf '%s: %s\n' "$_DC_NAME" "$1" >&2; exit 2; }
_dc_warn() { printf '%s: %s\n' "$_DC_NAME" "$1" >&2; }

_dc_usage() {
  cat >&2 <<'EOF'
uso:
  deps-check.sh lockfile [--root DIR] [--changed [--base REF | --merge-base BRANCH]]
  deps-check.sh diff     [--root DIR] [--base REF | --merge-base BRANCH]
  deps-check.sh min-age  [--root DIR] [--min-days N]
EOF
  exit 2
}

# ---------- Comum ----------

_dc_is_git() { git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; }

# Lista arquivos do projeto, relativos a ROOT: versionados + nao versionados
# que o .gitignore nao esconde. Fora do git, `find` com os diretorios de
# dependencia podados.
_dc_list_files() {
  if _dc_is_git; then
    ( cd "$ROOT" && { git ls-files; git ls-files --others --exclude-standard; } ) 2>/dev/null \
      | grep -v -E '(^|/)(node_modules|vendor)/' | sort -u
  else
    ( cd "$ROOT" && find . \( -name .git -o -name node_modules -o -name vendor \
        -o -name .venv -o -name target \) -prune -o -type f -print ) 2>/dev/null \
      | sed 's#^\./##' | sort -u
  fi
}

_dc_tracked() {
  _dc_is_git || return 1
  git -C "$ROOT" ls-files --error-unmatch -- "$1" >/dev/null 2>&1
}

# _dc_allowed CHECK PATH -> 0 se o arquivo de excecao libera.
_dc_allowed() {
  _al_file="$ROOT/.claude/deps-check-allow"
  [ -f "$_al_file" ] || return 1
  while IFS= read -r _al_line || [ -n "$_al_line" ]; do
    case "$_al_line" in ''|'#'*) continue ;; esac
    _al_check=${_al_line%%[[:space:]]*}
    _al_glob=${_al_line#"$_al_check"}
    _al_glob=$(printf '%s' "$_al_glob" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')
    [ -n "$_al_glob" ] || continue
    [ "$_al_check" = "$1" ] || [ "$_al_check" = "*" ] || continue
    # shellcheck disable=SC2254
    case "$2" in $_al_glob) return 0 ;; esac
  done < "$_al_file"
  return 1
}

# ---------- lockfile ----------

# _dc_declares_deps MANIFEST(relativo) -> 0 se declara dependencia.
_dc_declares_deps() {
  _dd_f="$ROOT/$1"
  case "${1##*/}" in
    package.json)
      if command -v jq >/dev/null 2>&1; then
        jq -e '[.dependencies, .devDependencies, .optionalDependencies]
               | map(select(type == "object") | length) | add // 0 | . > 0' \
          "$_dd_f" >/dev/null 2>&1
      else
        grep -E '"(dependencies|devDependencies|optionalDependencies)"[[:space:]]*:[[:space:]]*\{[[:space:]]*[^}[:space:]]' \
          "$_dd_f" >/dev/null 2>&1 \
        || grep -E '"(dependencies|devDependencies|optionalDependencies)"[[:space:]]*:[[:space:]]*\{[[:space:]]*$' \
          "$_dd_f" >/dev/null 2>&1
      fi ;;
    composer.json)
      if command -v jq >/dev/null 2>&1; then
        jq -e '[.require, ."require-dev"] | map(select(type == "object") | length) | add // 0 | . > 0' \
          "$_dd_f" >/dev/null 2>&1
      else
        grep -E '"require(-dev)?"[[:space:]]*:' "$_dd_f" >/dev/null 2>&1
      fi ;;
    pyproject.toml)
      # Dependencia declarada: lista `dependencies` nao vazia, grupos, extras
      # ou as tabelas do Poetry.
      grep -E '^(\[dependency-groups\]|\[project\.optional-dependencies\]|\[tool\.poetry\.(dependencies|dev-dependencies|group\.))' \
        "$_dd_f" >/dev/null 2>&1 \
      || awk '
          /^dependencies[[:space:]]*=/ {
            if ($0 ~ /\[[[:space:]]*\]/) next          # lista vazia na mesma linha
            if ($0 ~ /"/ || $0 ~ /\[[[:space:]]*$/) found = 1
          }
          END { exit found ? 0 : 1 }' "$_dd_f" 2>/dev/null ;;
    Pipfile)
      awk '
        /^\[/ { sec = ($0 == "[packages]" || $0 == "[dev-packages]") ; next }
        sec && /^[^#[:space:]].*=/ { found = 1 }
        END { exit found ? 0 : 1 }' "$_dd_f" 2>/dev/null ;;
    go.mod)
      grep -E '^require[[:space:](]' "$_dd_f" >/dev/null 2>&1 ;;
    Cargo.toml)
      grep -E '^\[.*dependencies(\]|\.)' "$_dd_f" >/dev/null 2>&1 ;;
    Gemfile)
      grep -E '^[[:space:]]*gem[[:space:]]' "$_dd_f" >/dev/null 2>&1 ;;
    *) return 1 ;;
  esac
}

# _dc_lock_names MANIFEST_BASENAME -> nomes de lockfile aceitos.
_dc_lock_names() {
  case "$1" in
    package.json)   printf '%s\n' package-lock.json npm-shrinkwrap.json pnpm-lock.yaml yarn.lock bun.lock bun.lockb ;;
    pyproject.toml) printf '%s\n' uv.lock poetry.lock pdm.lock ;;
    Pipfile)        printf '%s\n' Pipfile.lock ;;
    go.mod)         printf '%s\n' go.sum ;;
    Cargo.toml)     printf '%s\n' Cargo.lock ;;
    Gemfile)        printf '%s\n' Gemfile.lock ;;
    composer.json)  printf '%s\n' composer.lock ;;
  esac
}

# _dc_find_lock MANIFEST(relativo) -> imprime o lockfile (relativo) achado no
# diretorio do manifest ou, para os formatos com workspace, acima dele.
_dc_find_lock() {
  _fl_base=${1##*/}
  case "$1" in */*) _fl_dir=${1%/*} ;; *) _fl_dir="" ;; esac
  case "$_fl_base" in
    package.json|pyproject.toml|Cargo.toml) _fl_climb=1 ;;
    *) _fl_climb=0 ;;
  esac
  while :; do
    for _fl_n in $(_dc_lock_names "$_fl_base"); do
      if [ -n "$_fl_dir" ]; then _fl_p="$_fl_dir/$_fl_n"; else _fl_p="$_fl_n"; fi
      if [ -f "$ROOT/$_fl_p" ]; then printf '%s\n' "$_fl_p"; return 0; fi
    done
    [ "$_fl_climb" = 1 ] || return 1
    [ -n "$_fl_dir" ] || return 1
    case "$_fl_dir" in */*) _fl_dir=${_fl_dir%/*} ;; *) _fl_dir="" ;; esac
  done
}

# Resolve BASE a partir de --merge-base e valida a referencia.
_dc_resolve_base() {
  if [ -n "$MERGE_BASE" ]; then
    BASE=$(git -C "$ROOT" merge-base HEAD "$MERGE_BASE" 2>/dev/null) \
      || _dc_die "nao achei ancestral comum entre HEAD e $MERGE_BASE"
  fi
  git -C "$ROOT" rev-parse --verify --quiet "$BASE^{commit}" >/dev/null 2>&1 \
    || _dc_die "referencia invalida: $BASE"
}

_dc_cmd_lockfile() {
  _lk_ok=0; _lk_missing=0; _lk_untracked=0; _lk_allowed=0
  if [ "$CHANGED" = 1 ]; then
    _dc_is_git || _dc_die "--changed exige um repositorio git em $ROOT"
    _dc_resolve_base
  else
    _dc_is_git || _dc_warn "raiz fora de um repositorio git: nao da para saber se o lockfile esta versionado; existir conta como ok"
  fi
  _lk_list=$(mktemp "${TMPDIR:-/tmp}/deps-check.XXXXXX") || _dc_die "mktemp falhou"
  _lk_chg=""
  if [ "$CHANGED" = 1 ]; then
    # Caminhos que mudaram desde a referencia + os novos ainda nao versionados.
    _lk_chg=$(mktemp "${TMPDIR:-/tmp}/deps-check.XXXXXX") || _dc_die "mktemp falhou"
    ( cd "$ROOT" && { git diff --name-only --relative "$BASE" -- . ;
                      git ls-files --others --exclude-standard; } ) 2>/dev/null \
      | sort -u > "$_lk_chg"
  fi
  _dc_list_files | grep -E '(^|/)(package\.json|composer\.json|pyproject\.toml|Pipfile|go\.mod|Cargo\.toml|Gemfile)$' > "$_lk_list"
  while IFS= read -r _lk_m; do
    [ -n "$_lk_m" ] || continue
    [ -f "$ROOT/$_lk_m" ] || continue
    _dc_declares_deps "$_lk_m" || continue
    if [ "$CHANGED" = 1 ]; then
      _lk_touched=0
      grep -qxF -- "$_lk_m" "$_lk_chg" && _lk_touched=1
      if [ "$_lk_touched" = 0 ] && _lk_l=$(_dc_find_lock "$_lk_m"); then
        grep -qxF -- "$_lk_l" "$_lk_chg" && _lk_touched=1
      fi
      [ "$_lk_touched" = 1 ] || continue
    fi
    if _lk_lock=$(_dc_find_lock "$_lk_m"); then
      if ! _dc_is_git || _dc_tracked "$_lk_lock"; then
        _lk_status=ok
      else
        _lk_status=untracked
      fi
    else
      _lk_lock="-"
      _lk_status=missing
    fi
    if [ "$_lk_status" != ok ] && _dc_allowed lockfile "$_lk_m"; then
      _lk_status=allowlisted
    fi
    case "$_lk_status" in
      ok) _lk_ok=$((_lk_ok + 1)) ;;
      missing) _lk_missing=$((_lk_missing + 1)) ;;
      untracked) _lk_untracked=$((_lk_untracked + 1)) ;;
      allowlisted) _lk_allowed=$((_lk_allowed + 1)) ;;
    esac
    printf 'DEPS|lockfile|%s|%s|%s\n' "$_lk_status" "$_lk_m" "$_lk_lock"
  done < "$_lk_list"
  rm -f "$_lk_list"
  [ -z "$_lk_chg" ] || rm -f "$_lk_chg"
  printf 'DEPS|lockfile|summary|ok=%s|missing=%s|untracked=%s|allowlisted=%s\n' \
    "$_lk_ok" "$_lk_missing" "$_lk_untracked" "$_lk_allowed"
  [ $((_lk_missing + _lk_untracked)) -eq 0 ]
}

# ---------- diff: leitores (arquivo -> linhas "pacote<TAB>versao") ----------

_dc_parse_npm() {
  command -v jq >/dev/null 2>&1 || return 1
  jq -r '
    if (.packages | type) == "object" then
      .packages | to_entries[]
      | select(.key | contains("node_modules/"))
      | select((.value.link // false) | not)
      | [(.key | sub("^.*node_modules/"; "")), (.value.version // "?")] | @tsv
    else
      [.. | objects | select(has("dependencies")) | .dependencies
       | select(type == "object") | to_entries[]
       | select(.value | type == "object")
       | [.key, (.value.version // "?")]] | .[] | @tsv
    end' "$1" 2>/dev/null
}

_dc_parse_composer() {
  command -v jq >/dev/null 2>&1 || return 1
  jq -r '((.packages // []) + (."packages-dev" // []))[] | [.name, (.version // "?")] | @tsv' "$1" 2>/dev/null
}

_dc_parse_pipfile_lock() {
  command -v jq >/dev/null 2>&1 || return 1
  jq -r '[(.default // {}), (.develop // {})] | map(to_entries[]) | .[]
         | [.key, ((.value.version // "?") | sub("^=="; ""))] | @tsv' "$1" 2>/dev/null
}

_dc_parse_pnpm() {
  awk '
    /^[^[:space:]#]/ { insec = ($0 ~ /^packages:[[:space:]]*$/); next }
    insec && /^  [^[:space:]].*:[[:space:]]*$/ {
      k = $0
      sub(/^  /, "", k); sub(/:[[:space:]]*$/, "", k)
      gsub(/^["\047]|["\047]$/, "", k)
      sub(/^\//, "", k)
      sub(/\(.*$/, "", k)
      n = 0
      for (i = length(k); i > 1; i--) if (substr(k, i, 1) == "@") { n = i; break }
      if (n) printf "%s\t%s\n", substr(k, 1, n - 1), substr(k, n + 1)
      else   printf "%s\t?\n", k
    }' "$1"
}

_dc_parse_yarn() {
  awk '
    /^#/ || /^[[:space:]]*$/ { next }
    /^[^[:space:]].*:[[:space:]]*$/ {
      name = ""
      spec = $0
      sub(/:[[:space:]]*$/, "", spec)
      sub(/,.*$/, "", spec)
      gsub(/"/, "", spec)
      if (spec == "__metadata" || spec ~ /@workspace:/) next
      n = index(substr(spec, 2), "@")
      if (n) name = substr(spec, 1, n)
      next
    }
    name != "" && /^  version[: ]/ {
      v = $0
      sub(/^  version:?[[:space:]]*/, "", v)
      gsub(/"/, "", v)
      printf "%s\t%s\n", name, v
      name = ""
    }' "$1"
}

# Tabelas [[package]] de uv.lock, poetry.lock, pdm.lock e Cargo.lock.
# O pacote do proprio projeto e o que vem de caminho local ficam de fora:
# no Cargo.lock nao tem `source`; no uv.lock tem source virtual, editable ou
# directory.
_dc_parse_toml_packages() {
  awk -v cargo="$2" '
    function flush() {
      if (inpkg_seen && name != "" && ver != "") {
        if (cargo == 1 && !src) { }
        else if (islocal) { }
        else printf "%s\t%s\n", name, ver
      }
      inpkg_seen = 0; name = ""; ver = ""; src = 0; islocal = 0
    }
    /^\[\[package\]\][[:space:]]*$/ { flush(); inpkg = 1; inpkg_seen = 1; next }
    /^\[/ { inpkg = 0; next }
    inpkg && /^name[[:space:]]*=/ { v = $0; sub(/^name[[:space:]]*=[[:space:]]*"/, "", v); sub(/".*$/, "", v); name = v; next }
    inpkg && /^version[[:space:]]*=/ { v = $0; sub(/^version[[:space:]]*=[[:space:]]*"/, "", v); sub(/".*$/, "", v); ver = v; next }
    inpkg && /^source[[:space:]]*=/ {
      src = 1
      if ($0 ~ /(virtual|editable|directory)[[:space:]]*=/) islocal = 1
      next
    }
    END { flush() }' "$1"
}

_dc_parse_gomod() {
  awk '
    /^require[[:space:]]*\(/ { inreq = 1; next }
    inreq && /^\)/ { inreq = 0; next }
    inreq && NF >= 2 && $1 !~ /^\/\// { printf "%s\t%s\n", $1, $2; next }
    /^require[[:space:]]+[^(]/ && NF >= 3 { printf "%s\t%s\n", $2, $3 }' "$1"
}

_dc_parse_gemfile_lock() {
  awk '
    /^[^[:space:]]/ { sec = $1; inspecs = 0; next }
    /^  specs:[[:space:]]*$/ { inspecs = 1; next }
    inspecs && (sec == "GEM" || sec == "GIT") && /^    [^[:space:]]/ {
      n = $1
      v = $2
      gsub(/[()]/, "", v)
      if (v == "") v = "?"
      printf "%s\t%s\n", n, v
    }' "$1"
}

# _dc_parse LOCKFILE_BASENAME ARQUIVO -> linhas pacote<TAB>versao; exit 1 se
# o formato nao e lido.
_dc_parse() {
  case "$1" in
    package-lock.json|npm-shrinkwrap.json) _dc_parse_npm "$2" ;;
    pnpm-lock.yaml) _dc_parse_pnpm "$2" ;;
    yarn.lock) _dc_parse_yarn "$2" ;;
    uv.lock|poetry.lock|pdm.lock) _dc_parse_toml_packages "$2" 0 ;;
    Cargo.lock) _dc_parse_toml_packages "$2" 1 ;;
    go.mod) _dc_parse_gomod "$2" ;;
    Gemfile.lock) _dc_parse_gemfile_lock "$2" ;;
    composer.lock) _dc_parse_composer "$2" ;;
    Pipfile.lock) _dc_parse_pipfile_lock "$2" ;;
    *) return 1 ;;
  esac
}

_DC_LOCK_RE='(^|/)(package-lock\.json|npm-shrinkwrap\.json|pnpm-lock\.yaml|yarn\.lock|bun\.lock|bun\.lockb|uv\.lock|poetry\.lock|pdm\.lock|Pipfile\.lock|Cargo\.lock|go\.mod|go\.sum|Gemfile\.lock|composer\.lock)$'

_dc_cmd_diff() {
  _dc_is_git || _dc_die "diff exige um repositorio git em $ROOT"
  _dc_resolve_base

  _df_tmp=$(mktemp -d "${TMPDIR:-/tmp}/deps-check.XXXXXX") || _dc_die "mktemp falhou"
  # Caminho de ROOT dentro do repositorio (ROOT pode ser um subdiretorio).
  _df_prefix=$(git -C "$ROOT" rev-parse --show-prefix 2>/dev/null)
  {
    _dc_list_files
    ( cd "$ROOT" && git ls-tree -r --name-only "$BASE" -- . 2>/dev/null ) \
      | sed "s#^$_df_prefix##" | grep -v -E '(^|/)(node_modules|vendor)/'
  } | grep -E "$_DC_LOCK_RE" | sort -u > "$_df_tmp/locks"

  _df_files=0; _df_added=0; _df_updated=0; _df_removed=0; _df_unparsed=0
  while IFS= read -r _df_p; do
    [ -n "$_df_p" ] || continue
    _df_b="$_df_tmp/base"; _df_h="$_df_tmp/head"
    git -C "$ROOT" show "$BASE:$_df_prefix$_df_p" > "$_df_b" 2>/dev/null || : > "$_df_b"
    if [ -f "$ROOT/$_df_p" ]; then cp "$ROOT/$_df_p" "$_df_h"; else : > "$_df_h"; fi
    cmp -s "$_df_b" "$_df_h" && continue
    _df_name=${_df_p##*/}
    # go.sum acompanha o go.mod: so vira `unparsed` quando muda sozinho.
    if [ "$_df_name" = go.sum ]; then
      case "$_df_p" in */*) _df_gm="${_df_p%/*}/go.mod" ;; *) _df_gm="go.mod" ;; esac
      git -C "$ROOT" show "$BASE:$_df_prefix$_df_gm" > "$_df_tmp/gm" 2>/dev/null || : > "$_df_tmp/gm"
      if [ -f "$ROOT/$_df_gm" ] && ! cmp -s "$_df_tmp/gm" "$ROOT/$_df_gm"; then continue; fi
    fi
    _df_files=$((_df_files + 1))
    _df_okb=1; _df_okh=1
    if [ -s "$_df_b" ]; then
      _dc_parse "$_df_name" "$_df_b" > "$_df_tmp/b.raw" 2>/dev/null || _df_okb=0
      [ -s "$_df_tmp/b.raw" ] || _df_okb=0
    else
      : > "$_df_tmp/b.raw"
    fi
    if [ -s "$_df_h" ]; then
      _dc_parse "$_df_name" "$_df_h" > "$_df_tmp/h.raw" 2>/dev/null || _df_okh=0
      [ -s "$_df_tmp/h.raw" ] || _df_okh=0
    else
      : > "$_df_tmp/h.raw"
    fi
    if [ "$_df_okb" = 0 ] || [ "$_df_okh" = 0 ]; then
      _df_unparsed=$((_df_unparsed + 1))
      printf 'DEPS|diff|unparsed|%s|-|-|-\n' "$_df_p"
      continue
    fi
    LC_ALL=C sort -u "$_df_tmp/b.raw" > "$_df_tmp/b.tsv"
    LC_ALL=C sort -u "$_df_tmp/h.raw" > "$_df_tmp/h.tsv"
    awk -F '\t' -v lock="$_df_p" '
      function join_versions(set, name,    k, parts, out, n, i, tmp) {
        n = 0
        for (k in set) { split(k, parts, SUBSEP); if (parts[1] == name) tmp[++n] = parts[2] }
        # ordenacao simples (insercao) para saida estavel
        for (i = 2; i <= n; i++) { v = tmp[i]; j = i - 1
          while (j >= 1 && tmp[j] > v) { tmp[j + 1] = tmp[j]; j-- }
          tmp[j + 1] = v }
        out = ""
        for (i = 1; i <= n; i++) out = out (i > 1 ? "," : "") tmp[i]
        return out
      }
      # FILENAME, nao `FNR == NR`: com a lista da base vazia (lockfile novo)
      # o idioma classico leria a segunda lista como se fosse a primeira.
      FILENAME == ARGV[1] { b[$1, $2] = 1; bn[$1] = 1; next }
      { h[$1, $2] = 1; hn[$1] = 1 }
      END {
        for (name in hn) {
          if (!(name in bn)) { printf "added\t%s\t-\t%s\n", name, join_versions(h, name); continue }
          ob = join_versions(b, name); oh = join_versions(h, name)
          if (ob != oh) printf "updated\t%s\t%s\t%s\n", name, ob, oh
        }
        for (name in bn) if (!(name in hn)) printf "removed\t%s\t%s\t-\n", name, join_versions(b, name)
      }' "$_df_tmp/b.tsv" "$_df_tmp/h.tsv" | LC_ALL=C sort > "$_df_tmp/changes"
    while IFS='	' read -r _df_kind _df_pkg _df_old _df_new; do
      [ -n "$_df_kind" ] || continue
      case "$_df_kind" in
        added) _df_added=$((_df_added + 1)) ;;
        updated) _df_updated=$((_df_updated + 1)) ;;
        removed) _df_removed=$((_df_removed + 1)) ;;
      esac
      printf 'DEPS|diff|%s|%s|%s|%s|%s\n' "$_df_kind" "$_df_p" "$_df_pkg" "$_df_old" "$_df_new"
    done < "$_df_tmp/changes"
  done < "$_df_tmp/locks"
  rm -rf "$_df_tmp"
  printf 'DEPS|diff|summary|lockfiles=%s|added=%s|updated=%s|removed=%s|unparsed=%s\n' \
    "$_df_files" "$_df_added" "$_df_updated" "$_df_removed" "$_df_unparsed"
  return 0
}

# ---------- min-age ----------

_dc_cmd_min_age() {
  _ma_conf=0; _ma_below=0; _ma_none=0; _ma_skip=0
  _ma_list=$(mktemp "${TMPDIR:-/tmp}/deps-check.XXXXXX") || _dc_die "mktemp falhou"
  _dc_list_files | grep -E "$_DC_LOCK_RE" > "$_ma_list"

  _ma_emit() {
    # $1 status  $2 gerenciador  $3 lockfile  $4 arquivo de config  $5 valor
    case "$1" in
      configured) _ma_conf=$((_ma_conf + 1)) ;;
      below) _ma_below=$((_ma_below + 1)) ;;
      not-configured) _ma_none=$((_ma_none + 1)) ;;
      not-checked) _ma_skip=$((_ma_skip + 1)) ;;
    esac
    printf 'DEPS|min-age|%s|%s|%s|%s|%s\n' "$1" "$2" "$3" "$4" "$5"
  }

  while IFS= read -r _ma_p; do
    [ -n "$_ma_p" ] || continue
    case "$_ma_p" in */*) _ma_dir="${_ma_p%/*}/" ;; *) _ma_dir="" ;; esac
    case "${_ma_p##*/}" in
      package-lock.json|npm-shrinkwrap.json)
        # npm: `min-release-age=<dias>` no .npmrc ao lado do lockfile.
        _ma_v=""
        if [ -f "$ROOT/${_ma_dir}.npmrc" ]; then
          _ma_v=$(sed -n -E 's/^[[:space:]]*min-release-age[[:space:]]*=[[:space:]]*([0-9]+)[[:space:]]*$/\1/p' \
                    "$ROOT/${_ma_dir}.npmrc" | tail -1)
        fi
        if [ -z "$_ma_v" ]; then
          _ma_emit not-configured npm "$_ma_p" - -
        elif [ "$_ma_v" -ge "$MIN_DAYS" ]; then
          _ma_emit configured npm "$_ma_p" "${_ma_dir}.npmrc" "$_ma_v days"
        else
          _ma_emit below npm "$_ma_p" "${_ma_dir}.npmrc" "$_ma_v days"
        fi ;;
      pnpm-lock.yaml)
        # pnpm: `minimumReleaseAge: <minutos>` no pnpm-workspace.yaml ao lado.
        _ma_v=""
        if [ -f "$ROOT/${_ma_dir}pnpm-workspace.yaml" ]; then
          _ma_v=$(sed -n -E 's/^minimumReleaseAge:[[:space:]]*([0-9]+)[[:space:]]*(#.*)?$/\1/p' \
                    "$ROOT/${_ma_dir}pnpm-workspace.yaml" | tail -1)
        fi
        if [ -z "$_ma_v" ]; then
          _ma_emit not-configured pnpm "$_ma_p" - -
        elif [ "$_ma_v" -ge $((MIN_DAYS * 1440)) ]; then
          _ma_emit configured pnpm "$_ma_p" "${_ma_dir}pnpm-workspace.yaml" "$_ma_v minutes"
        else
          _ma_emit below pnpm "$_ma_p" "${_ma_dir}pnpm-workspace.yaml" "$_ma_v minutes"
        fi ;;
      uv.lock)
        # uv: `exclude-newer` na raiz do uv.toml ou em [tool.uv] do
        # pyproject.toml, ao lado do lockfile.
        _ma_v=""; _ma_f="-"
        if [ -f "$ROOT/${_ma_dir}uv.toml" ]; then
          _ma_v=$(awk 'BEGIN { top = 1 } /^\[/ { top = 0 }
                       top && /^exclude-newer[[:space:]]*=/ { v = $0; sub(/^[^=]*=[[:space:]]*"/, "", v); sub(/".*$/, "", v); print v }' \
                  "$ROOT/${_ma_dir}uv.toml" | tail -1)
          [ -n "$_ma_v" ] && _ma_f="${_ma_dir}uv.toml"
        fi
        if [ -z "$_ma_v" ] && [ -f "$ROOT/${_ma_dir}pyproject.toml" ]; then
          _ma_v=$(awk '/^\[/ { sec = ($0 ~ /^\[tool\.uv\][[:space:]]*$/); next }
                       sec && /^exclude-newer[[:space:]]*=/ { v = $0; sub(/^[^=]*=[[:space:]]*"/, "", v); sub(/".*$/, "", v); print v }' \
                  "$ROOT/${_ma_dir}pyproject.toml" | tail -1)
          [ -n "$_ma_v" ] && _ma_f="${_ma_dir}pyproject.toml"
        fi
        if [ -z "$_ma_v" ]; then
          _ma_emit not-configured uv "$_ma_p" - -
        else
          # So duracao relativa em dias e comparavel ("7 days", "P7D"); data
          # fixa e outras unidades contam como configurado, sem comparacao.
          _ma_d=$(printf '%s' "$_ma_v" | sed -n -E 's/^([0-9]+)[[:space:]]*days?$/\1/p; s/^P([0-9]+)D$/\1/p')
          if [ -n "$_ma_d" ] && [ "$_ma_d" -lt "$MIN_DAYS" ]; then
            _ma_emit below uv "$_ma_p" "$_ma_f" "$_ma_v"
          else
            _ma_emit configured uv "$_ma_p" "$_ma_f" "$_ma_v"
          fi
        fi ;;
      # Gerenciadores sem chave conferida neste script: aviso explicito.
      yarn.lock) _ma_emit not-checked yarn "$_ma_p" - - ;;
      bun.lock|bun.lockb) _ma_emit not-checked bun "$_ma_p" - - ;;
      poetry.lock) _ma_emit not-checked poetry "$_ma_p" - - ;;
      pdm.lock) _ma_emit not-checked pdm "$_ma_p" - - ;;
      Pipfile.lock) _ma_emit not-checked pipenv "$_ma_p" - - ;;
      Cargo.lock) _ma_emit not-checked cargo "$_ma_p" - - ;;
      go.sum) _ma_emit not-checked go "$_ma_p" - - ;;
      Gemfile.lock) _ma_emit not-checked bundler "$_ma_p" - - ;;
      composer.lock) _ma_emit not-checked composer "$_ma_p" - - ;;
    esac
  done < "$_ma_list"

  rm -f "$_ma_list"
  printf 'DEPS|min-age|summary|configured=%s|below=%s|not-configured=%s|not-checked=%s\n' \
    "$_ma_conf" "$_ma_below" "$_ma_none" "$_ma_skip"
  return 0
}

# ---------- Entrada ----------

[ $# -ge 1 ] || _dc_usage
CMD=$1
shift

ROOT=.
BASE=HEAD
MERGE_BASE=""
MIN_DAYS=7
CHANGED=0
_dc_base_set=0

while [ $# -gt 0 ]; do
  case "$1" in
    --root) [ $# -ge 2 ] || _dc_die "--root exige um diretorio"; ROOT=$2; shift 2 ;;
    --base) [ $# -ge 2 ] || _dc_die "--base exige uma referencia"; BASE=$2; _dc_base_set=1; shift 2 ;;
    --merge-base) [ $# -ge 2 ] || _dc_die "--merge-base exige uma branch"; MERGE_BASE=$2; shift 2 ;;
    --changed) CHANGED=1; shift ;;
    --min-days) [ $# -ge 2 ] || _dc_die "--min-days exige um numero"; MIN_DAYS=$2; shift 2 ;;
    -h|--help) _dc_usage ;;
    *) _dc_die "argumento desconhecido: $1" ;;
  esac
done

[ -d "$ROOT" ] || _dc_die "diretorio inexistente: $ROOT"
ROOT=$(cd "$ROOT" && pwd) || _dc_die "nao consegui entrar em $ROOT"
case "$MIN_DAYS" in ''|*[!0-9]*) _dc_die "--min-days invalido: $MIN_DAYS" ;; esac
if [ -n "$MERGE_BASE" ] && [ "$_dc_base_set" = 1 ]; then
  _dc_die "--base e --merge-base sao mutuamente exclusivos"
fi
# Uma referencia que comeca com `-` seria lida pelo git como opcao.
case "$BASE" in -*) _dc_die "referencia invalida: $BASE" ;; esac
case "$MERGE_BASE" in -*) _dc_die "branch invalida: $MERGE_BASE" ;; esac

case "$CMD" in
  lockfile) _dc_cmd_lockfile ;;
  diff) _dc_cmd_diff ;;
  min-age) _dc_cmd_min_age ;;
  -h|--help|help) _dc_usage ;;
  *) _dc_die "subcomando desconhecido: $CMD" ;;
esac
