#!/bin/sh
# cstk-index.sh — gera/verifica o indice navegavel docs/README.md
#
# Indice de features (ativas, arquivadas, capacidades vivas) e catalogo do
# toolkit (skills, commands, agents de todo plugins/*), derivado SO do disco
# (Constitution VI). POSIX sh + awk; sem dependencia externa alem do filtro de
# segredos da skill agente-00c-runtime (FR-026).
#
# USO:
#   cstk-index.sh generate [--root DIR] [--quiet]
#   cstk-index.sh check    [--root DIR]
#   cstk-index.sh --help
#
# EXIT:
#   0 ok (generate: created|updated|unchanged|nothing-to-index;
#          check: up-to-date|nothing-to-index)
#   1 erro de E/S, docs/README.md symlink ou filtro de segredos ausente/falho
#   2 uso incorreto (subcomando/flag desconhecida, --root invalido)
#   3 check: desatualizado (outdated)
#   4 marcadores inconsistentes (refused); nenhuma escrita
#
# Ultima linha do stdout (exits 0, 3, 4 e 1 apos a coleta):
#   cstk-index: status=<s> added=<n> removed=<n> changed=<n> active=<n> archived=<n> living=<n> skills=<n> commands=<n> agents=<n>
#
# Spec: docs/specs/cstk-index/ (contracts/cli-cstk-index.md)

set -eu
LC_ALL=C
export LC_ALL

# Resumo de feature (FR-003, revisao 2026-12-06): o titulo H1 da spec mais o
# titulo da primeira User Story, os dois escritos na propria spec e descrevendo
# o que a feature entrega. A secao de contexto descreve o estado ANTERIOR a
# implementacao ("Hoje o sistema tem tres papeis") e deixou de ser fonte.
SUMMARY_MAX=200

SELF_DIR=$(cd "$(dirname "$0")" && pwd)

# ---------------------------------------------------------------- mensagens
err() { printf 'cstk-index: erro: %s\n' "$*" >&2; }

usage() {
  cat <<'EOF'
Uso:
  cstk-index.sh generate [--root DIR] [--quiet]
  cstk-index.sh check    [--root DIR]
  cstk-index.sh --help

Gera ou verifica DIR/docs/README.md (indice de features e catalogo do toolkit).
Escreve somente em DIR/docs/README.md; regioes geradas ficam entre marcadores
`<!-- cstk-index:begin|end summary|guide|features|catalog -->`.

Exit: 0 ok | 1 erro de E/S, symlink ou filtro de segredos | 2 uso incorreto |
      3 (check) desatualizado | 4 marcadores inconsistentes.
EOF
}

# ------------------------------------------------------------------ estado
W=""
TMP_DOC=""
ADDED=0 REMOVED=0 CHANGED=0
N_ACTIVE=0 N_ARCHIVED=0 N_LIVING=0 N_SKILLS=0 N_COMMANDS=0 N_AGENTS=0
QUIET=0

cleanup() {
  [ -z "$W" ] || rm -rf "$W"
  [ -z "$TMP_DOC" ] || rm -f "$TMP_DOC"
}
trap cleanup EXIT
trap 'cleanup; exit 130' INT TERM HUP

# Unica funcao que imprime a linha final de relatorio (FR-009).
emit_report() {
  printf 'cstk-index: status=%s added=%s removed=%s changed=%s active=%s archived=%s living=%s skills=%s commands=%s agents=%s\n' \
    "$1" "$ADDED" "$REMOVED" "$CHANGED" "$N_ACTIVE" "$N_ARCHIVED" "$N_LIVING" \
    "$N_SKILLS" "$N_COMMANDS" "$N_AGENTS"
}

# ------------------------------------------------------------ biblioteca awk
# Funcoes de texto reutilizadas pelos scripts awk (contagem em bytes: LC_ALL=C).
AWK_LIB='
function init_ord(   i) {
  for (i = 1; i < 256; i++) ORD[sprintf("%c", i)] = i
}
# normalize_text: tab/CR -> espaco, colapsa espacos, trim.
function normalize_text(t) {
  gsub(/[\t\r]/, " ", t)
  gsub(/  +/, " ", t)
  sub(/^ /, "", t); sub(/ $/, "", t)
  return t
}
# truncate_words: fronteira de palavra; "..." so quando truncou.
function truncate_words(t, max,   cut, i, c) {
  if (length(t) <= max) return t
  cut = substr(t, 1, max)
  if (substr(t, max + 1, 1) != " ") {
    i = max
    while (i > 0 && substr(cut, i, 1) != " ") i--
    if (i > 0) cut = substr(cut, 1, i - 1)
    else {
      # sem espaco: corte duro, sem deixar byte UTF-8 parcial
      while (length(cut) > 0) {
        c = substr(cut, length(cut), 1)
        if (ORD[c] >= 128) cut = substr(cut, 1, length(cut) - 1); else break
      }
    }
  }
  sub(/ +$/, "", cut)
  return cut "..."
}
# escape_md: ordem exata da Decision 6 (& primeiro).
function escape_md(t) {
  gsub(/&/, "\\&amp;", t)
  gsub(/</, "\\&lt;", t)
  gsub(/>/, "\\&gt;", t)
  gsub(/\|/, "\\&#124;", t)
  gsub(/\[/, "\\&#91;", t)
  gsub(/\]/, "\\&#93;", t)
  gsub(/`/, "\\&#96;", t)
  return t
}
# url_encode_path: percent-encode de todo byte fora de [A-Za-z0-9._~/-].
function url_encode_path(p,   out, i, c) {
  out = ""
  for (i = 1; i <= length(p); i++) {
    c = substr(p, i, 1)
    if (c ~ /[A-Za-z0-9._~\/-]/) out = out c
    else out = out sprintf("%%%02X", ORD[c])
  }
  return out
}
'

# ------------------------------------------------------------ guardas de leitura
# read_regular_file: so arquivo regular nao-symlink e lido (S1, FR-017).
read_regular_file() { [ -f "$1" ] && [ ! -L "$1" ]; }
# real_dir: diretorio real (nao symlink).
real_dir() { [ -d "$1" ] && [ ! -L "$1" ]; }

# --------------------------------------------------------- extratores (awk)
# Resumo de capacidade viva: primeiro paragrafo de prosa. $1 = arquivo. Saida:
# texto em uma linha (vazio quando nao ha paragrafo utilizavel). Conteudo
# tratado como dado.
extract_summary() {
  awk '
  BEGIN { infence = 0; incomment = 0; inlist = 0; para = ""; done_cap = 0 }
  function flush() {
    if (para == "") return
    if (!done_cap) { cap = para; done_cap = 1 }
    para = ""
  }
  {
    line = $0
    sub(/\r$/, "", line)
    if (infence) { if (line ~ /^(```|~~~)/) infence = 0; next }
    if (line ~ /^(```|~~~)/) { flush(); infence = 1; next }
    if (incomment) { if (line ~ /-->/) incomment = 0; next }
    if (line ~ /^[[:space:]]*<!--/) { flush(); if (line !~ /-->/) incomment = 1; next }
    if (line ~ /^[[:space:]]*$/) { flush(); inlist = 0; next }
    if (line ~ /^#+[[:space:]]/ || line ~ /^#+$/) { flush(); inlist = 0; next }
    if (line ~ /^>/) { flush(); next }
    if (line ~ /^[[:space:]]*([-*+]|[0-9]+[.)])[[:space:]]/) { flush(); inlist = 1; next }
    if (line ~ /^[[:space:]]*\|/) { flush(); next }
    if (line ~ /^(---+|\*\*\*+|___+)[[:space:]]*$/) { flush(); next }
    if (line ~ /^\*\*[^*]+\*\*:/) { flush(); next }
    if (inlist && line ~ /^[[:space:]]/) next
    if (line ~ /^(    |\t)/) { flush(); next }
    inlist = 0
    t = line; gsub(/^[[:space:]]+|[[:space:]]+$/, "", t)
    para = (para == "" ? t : para " " t)
  }
  END { flush(); print cap }' "$1" | tr '\t\r' '  ' | awk "$AWK_LIB"'{ print normalize_text($0) }'
}

# Resumo de feature (FR-003). $1 = spec.md; $2 = nome da pasta. Saida:
# "<titulo> — <primeira User Story>", so um dos dois quando o outro falta, ou
# vazio. Titulo = 1o H1 sem o prefixo de template ("Feature Specification:");
# titulo igual ao nome da pasta nao informa nada e e descartado. User Story =
# 1o heading "User Story N - <texto>" sem o numero e sem "(Priority: ...)".
extract_feature_summary() {
  awk -v dir="$2" '
  function norm(t) { t = tolower(t); gsub(/[-_`]/, " ", t); gsub(/[[:space:]]+/, " ", t); gsub(/^ | $/, "", t); return t }
  BEGIN { infence = 0; incomment = 0; title = ""; us = ""; got_t = 0; got_u = 0 }
  {
    line = $0
    sub(/\r$/, "", line)
    if (infence) { if (line ~ /^(```|~~~)/) infence = 0; next }
    if (line ~ /^(```|~~~)/) { infence = 1; next }
    if (incomment) { if (line ~ /-->/) incomment = 0; next }
    if (line ~ /^[[:space:]]*<!--/) { if (line !~ /-->/) incomment = 1; next }
    if (!got_t && line ~ /^#[[:space:]]/) {
      t = line; sub(/^#[[:space:]]+/, "", t); sub(/[[:space:]]+$/, "", t)
      lt = tolower(t)
      if (match(lt, /^(feature specification|feature spec|especificacao( da| de)? (feature|funcionalidade)|especificação( da| de)? (feature|funcionalidade)|spec)[[:space:]]*(:|—|-)[[:space:]]*/))
        t = substr(t, RLENGTH + 1)
      title = t; got_t = 1; next
    }
    if (!got_u && line ~ /^#+[[:space:]]+(User Story|Historia de Usuario|História de Usuário)[[:space:]]/) {
      u = line; sub(/^#+[[:space:]]+/, "", u)
      sub(/^(User Story|Historia de Usuario|História de Usuário)[[:space:]]*[0-9]*[[:space:]]*(-|—|:)?[[:space:]]*/, "", u)
      sub(/[[:space:]]*\((Priority|Prioridade)[^)]*\)[[:space:]]*$/, "", u)
      sub(/[[:space:]]+$/, "", u)
      us = u; got_u = 1
    }
  }
  END {
    if (title != "" && norm(title) == norm(dir)) title = ""
    if (title != "" && us != "") print title " — " us
    else if (title != "") print title
    else print us
  }' "$1" | tr '\t\r' '  ' | awk "$AWK_LIB"'{ print normalize_text($0) }'
}

# Progresso de tarefas (FR-008): imprime "<feito>/<total>" ou vazio.
count_tasks() {
  awk '
  /^[[:space:]]*[-*+] \[[ xX~]\]/ { t++; if ($0 ~ /^[[:space:]]*[-*+] \[[xX]\]/) d++ }
  END { if (t > 0) printf "%d/%d\n", d + 0, t }' "$1"
}

# Frontmatter (FR-005, FR-006). Saida: name TAB description TAB user-invocable.
parse_frontmatter() {
  awk '
  function unq(v) {
    if (v ~ /^'"'"'.*'"'"'$/ && length(v) >= 2) { v = substr(v, 2, length(v) - 2); gsub(/'"''"'/, "'"'"'", v) }
    else if (v ~ /^".*"$/ && length(v) >= 2) { v = substr(v, 2, length(v) - 2); gsub(/\\"/, "\"", v); gsub(/\\\\/, "\\", v) }
    return v
  }
  function trim(v) { gsub(/^[[:space:]]+|[[:space:]]+$/, "", v); return v }
  NR == 1 { if ($0 !~ /^---[[:space:]]*$/) exit; infm = 1; next }
  infm && /^---[[:space:]]*$/ { exit }
  infm {
    line = $0; sub(/\r$/, "", line)
    if (line ~ /^[A-Za-z_][A-Za-z0-9_-]*:/) {
      key = line; sub(/:.*/, "", key)
      val = line; sub(/^[A-Za-z_][A-Za-z0-9_-]*:[[:space:]]*/, "", val)
      val = trim(val)
      block = 0
      if (key == "description" && val ~ /^[|>][-+0-9]*$/) { block = 1; val = "" }
      if (key == "name") name = unq(val)
      else if (key == "user-invocable") inv = trim(val)
      else if (key == "description") { desc = (block ? "" : unq(val)); indesc = 1; plain = (!block && val !~ /^['"'"'"]/); next }
      indesc = 0
    } else if (indesc && line ~ /^[[:space:]]/) {
      if (block || plain) { c = trim(line); desc = (desc == "" ? c : desc " " c) }
    } else if (line ~ /^[[:space:]]*$/) {
      # linha vazia dentro de block scalar: ignora
    } else { indesc = 0 }
  }
  END { gsub(/\t/, " ", name); gsub(/\t/, " ", desc); printf "%s\t%s\t%s\n", name, desc, inv }' "$1"
}

# --------------------------------------------------------- filtro de segredos
# Localiza secrets-filter.sh (FR-026): override de teste > skill irma >
# projeto > global. Imprime o caminho ou nada.
locate_secrets_filter() {
  if [ -n "${CSTK_INDEX_SECRETS_FILTER+x}" ]; then
    [ -f "$CSTK_INDEX_SECRETS_FILTER" ] && printf '%s\n' "$CSTK_INDEX_SECRETS_FILTER"
    return 0
  fi
  for c in \
    "$SELF_DIR/../../agente-00c-runtime/scripts/secrets-filter.sh" \
    "$ROOT/.claude/skills/agente-00c-runtime/scripts/secrets-filter.sh" \
    "${CLAUDE_PLUGIN_ROOT:-/nonexistent}/skills/agente-00c-runtime/scripts/secrets-filter.sh" \
    "${HOME:-/nonexistent}/.claude/skills/agente-00c-runtime/scripts/secrets-filter.sh"; do
    if [ -f "$c" ]; then printf '%s\n' "$c"; return 0; fi
  done
  return 0
}

# scrub_lines IN OUT: passa cada linha de IN pelo filtro; fail-closed (exit 1).
# Passada em lote; se a contagem de linhas divergir (filtro consumiu linhas),
# refaz texto a texto. Linha vazia permanece vazia.
scrub_lines() {
  _si=$1; _so=$2
  if [ ! -s "$_si" ]; then : > "$_so"; return 0; fi
  if [ -z "$FILTER" ]; then
    err "filtro de segredos (secrets-filter.sh da skill agente-00c-runtime) nao encontrado; geracao recusada (FR-026)"
    return 1
  fi
  _snl=$(wc -l < "$_si" | tr -d ' ')
  if sh "$FILTER" scrub < "$_si" > "$_so" 2>/dev/null; then
    _sno=$(wc -l < "$_so" | tr -d ' ')
    [ "$_sno" = "$_snl" ] && return 0
  fi
  : > "$_so"
  while IFS= read -r _sl || [ -n "$_sl" ]; do
    if [ -z "$_sl" ]; then printf '\n' >> "$_so"; continue; fi
    if ! printf '%s\n' "$_sl" | sh "$FILTER" scrub 2>/dev/null | head -n 1 >> "$_so"; then
      err "filtro de segredos falhou; geracao recusada (FR-026)"
      return 1
    fi
  done < "$_si"
  _sno=$(wc -l < "$_so" | tr -d ' ')
  if [ "$_sno" != "$_snl" ]; then
    err "filtro de segredos devolveu numero de linhas inesperado; geracao recusada (FR-026)"
    return 1
  fi
  return 0
}

# finalize_texts RAW COLUMN OUT_RAW: extrai a coluna COLUMN de RAW, filtra
# segredos, trunca (SUMMARY_MAX) e escapa; reinsere na coluna e grava OUT_RAW.
finalize_texts() {
  _raw=$1; _col=$2; _out=$3
  if [ ! -s "$_raw" ]; then : > "$_out"; return 0; fi
  awk -F'\t' -v c="$_col" '{ print $c }' "$_raw" > "$W/col.in"
  scrub_lines "$W/col.in" "$W/col.scrubbed" || return 1
  awk "$AWK_LIB"'BEGIN { init_ord() } { print escape_md(truncate_words(normalize_text($0), '"$SUMMARY_MAX"')) }' \
    "$W/col.scrubbed" > "$W/col.out"
  awk -F'\t' -v OFS='\t' -v c="$_col" 'NR == FNR { t[FNR] = $0; next } { $c = t[FNR]; print }' \
    "$W/col.out" "$_raw" > "$_out"
}

# ------------------------------------------------------------------ coleta
# features.raw: group TAB dir TAB name TAB archived_on TAB tasks TAB artifacts TAB hasspec TAB summary
collect_features() {
  _group=$1; _base=$2
  real_dir "$_base" || return 0
  find "$_base" -mindepth 1 -maxdepth 1 -type d | sort | while IFS= read -r _d; do
    _dir=${_d##*/}
    case "$_dir" in .*) continue ;; esac
    if [ "$_group" = active ]; then
      case "$_dir" in _archived|current) continue ;; esac
    fi
    _name=$_dir; _on="nao medido"
    if [ "$_group" = archived ]; then
      case "$_dir" in
        [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-?*)
          _on=$(printf '%s' "$_dir" | cut -c1-10)
          _name=$(printf '%s' "$_dir" | cut -c12-)
          ;;
      esac
    fi
    _arts=""
    for _f in spec.md plan.md tasks.md research.md data-model.md quickstart.md; do
      read_regular_file "$_d/$_f" && _arts="$_arts $_f"
    done
    if real_dir "$_d/contracts"; then
      _n=$(find "$_d/contracts" -maxdepth 1 -type f -name '*.md' | wc -l | tr -d ' ')
      _arts="$_arts contracts:$_n"
    fi
    if real_dir "$_d/checklists"; then
      _n=$(find "$_d/checklists" -maxdepth 1 -type f -name '*.md' | wc -l | tr -d ' ')
      _arts="$_arts checklists:$_n"
    fi
    read_regular_file "$_d/converge-report.md" && _arts="$_arts converge-report.md"
    _arts=${_arts# }
    _has=0; _sum=""
    if read_regular_file "$_d/spec.md"; then _has=1; _sum=$(extract_feature_summary "$_d/spec.md" "$_name"); fi
    _tasks=""
    if read_regular_file "$_d/tasks.md"; then _tasks=$(count_tasks "$_d/tasks.md"); fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$_group" "$_dir" "$_name" "$_on" "$_tasks" "$_arts" "$_has" "$_sum"
  done
}

# living.raw: file TAB name TAB summary
collect_living() {
  real_dir "$1" || return 0
  find "$1" -mindepth 1 -maxdepth 1 -type f -name '*.md' | sort | while IFS= read -r _f; do
    _file=${_f##*/}
    read_regular_file "$_f" || continue
    _sum=$(extract_summary "$_f")
    printf '%s\t%s\t%s\n' "$_file" "${_file%.md}" "$_sum"
  done
}

# Titulo de um documento: 1o H1 (fora de frontmatter e de bloco de codigo).
doc_title() {
  awk '
  NR == 1 && $0 == "---" { fm = 1; next }
  fm { if ($0 == "---") fm = 0; next }
  /^(```|~~~)/ { infence = !infence; next }
  infence { next }
  /^#[[:space:]]/ { t = $0; sub(/^#[[:space:]]+/, "", t); sub(/\r$/, "", t); print t; exit }' "$1" \
    | tr '\t\r' '  ' | awk "$AWK_LIB"'{ print normalize_text($0) }'
}

# guide.raw: rank TAB relpath (a partir de docs/) TAB titulo
# Documentos de entrada do projeto (FR-027): README/CONTRIBUTING da raiz,
# briefing/constitution/roadmap e demais .md da raiz de docs/, e os .md de um
# nivel em subpastas de docs/ (runbooks, contratos, politicas), menos specs/.
collect_guide() {
  for _f in README.md CONTRIBUTING.md; do
    read_regular_file "$ROOT/$_f" || continue
    printf '0\t../%s\t%s\n' "$_f" "$(doc_title "$ROOT/$_f")"
  done
  real_dir "$DOCS" || return 0
  find "$DOCS" -mindepth 1 -maxdepth 1 -type f -name '*.md' | sort | while IFS= read -r _f; do
    _b=${_f##*/}
    [ "$_b" = README.md ] && continue
    read_regular_file "$_f" || continue
    case "$_b" in briefing.md) _rk=1 ;; constitution.md) _rk=2 ;; roadmap.md) _rk=3 ;; *) _rk=4 ;; esac
    printf '%s\t%s\t%s\n' "$_rk" "$_b" "$(doc_title "$_f")"
  done
  find "$DOCS" -mindepth 1 -maxdepth 1 -type d | sort | while IFS= read -r _d; do
    _n=${_d##*/}
    case "$_n" in specs|.*|_*) continue ;; esac
    real_dir "$_d" || continue
    find "$_d" -mindepth 1 -maxdepth 1 -type f -name '*.md' | sort | while IFS= read -r _f; do
      read_regular_file "$_f" || continue
      printf '5\t%s/%s\t%s\n' "$_n" "${_f##*/}" "$(doc_title "$_f")"
    done
  done
}

# catalog.raw: rank TAB kind TAB plugin TAB name TAB internal TAB relpath TAB description
collect_catalog() {
  real_dir "$1" || return 0
  find "$1" -mindepth 1 -maxdepth 1 -type d | sort | while IFS= read -r _p; do
    _plugin=${_p##*/}
    if real_dir "$_p/skills"; then
      find "$_p/skills" -mindepth 1 -maxdepth 1 -type d | sort | while IFS= read -r _s; do
        _dir=${_s##*/}
        [ -e "$_s/SKILL.md" ] || [ -L "$_s/SKILL.md" ] || continue
        emit_catalog_item 1 skill "$_plugin" "$_dir" "$_s/SKILL.md" "plugins/$_plugin/skills/$_dir/SKILL.md"
      done
    fi
    if real_dir "$_p/commands"; then
      find "$_p/commands" -mindepth 1 -maxdepth 1 \( -type f -o -type l \) -name '*.md' | sort | while IFS= read -r _c; do
        _file=${_c##*/}
        emit_catalog_item 2 command "$_plugin" "${_file%.md}" "$_c" "plugins/$_plugin/commands/$_file"
      done
    fi
    if real_dir "$_p/agents"; then
      find "$_p/agents" -mindepth 1 -maxdepth 1 \( -type f -o -type l \) -name '*.md' | sort | while IFS= read -r _a; do
        _file=${_a##*/}
        emit_catalog_item 3 agent "$_plugin" "${_file%.md}" "$_a" "plugins/$_plugin/agents/$_file"
      done
    fi
  done
}

# emit_catalog_item RANK KIND PLUGIN FALLBACK_NAME FILE RELPATH
emit_catalog_item() {
  _rank=$1; _kind=$2; _pl=$3; _fb=$4; _file=$5; _rel=$6
  _nm=""; _ds=""; _inv=""
  if read_regular_file "$_file"; then
    _fm=$(parse_frontmatter "$_file")
    _nm=$(printf '%s' "$_fm" | cut -f1)
    _ds=$(printf '%s' "$_fm" | cut -f2)
    _inv=$(printf '%s' "$_fm" | cut -f3)
  fi
  [ "$_kind" = command ] && _nm=$_fb
  [ -n "$_nm" ] || _nm=$_fb
  _int=0
  if [ "$_kind" = skill ]; then
    [ "$_inv" = false ] && _int=1
    case "$_ds" in *"NOT user-invocable"*) _int=1 ;; esac
  fi
  [ "$_kind" = command ] && _nm="/$_nm"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$_rank" "$_kind" "$_pl" "$_nm" "$_int" "$_rel" "$_ds"
}

# --------------------------------------------------------------- renderizacao
render_features_region() {
  _o=$1
  : > "$_o"
  _first=1
  # Active
  if [ "$N_ACTIVE" -gt 0 ]; then
    [ "$_first" = 1 ] || printf '\n' >> "$_o"; _first=0
    printf '## Active features\n\n| Feature | Summary | Tasks | Artifacts |\n|---------|---------|-------|-----------|\n' >> "$_o"
    render_feature_rows active >> "$_o"
  fi
  if [ "$N_ARCHIVED" -gt 0 ]; then
    [ "$_first" = 1 ] || printf '\n' >> "$_o"; _first=0
    printf '## Archived features\n\n| Feature | Archived on | Summary | Tasks | Artifacts |\n|---------|-------------|---------|-------|-----------|\n' >> "$_o"
    render_feature_rows archived >> "$_o"
  fi
  if [ "$N_LIVING" -gt 0 ]; then
    [ "$_first" = 1 ] || printf '\n' >> "$_o"; _first=0
    printf '## Living capabilities\n\n| Capability | Summary |\n|------------|---------|\n' >> "$_o"
    awk -F'\t' "$AWK_LIB"'BEGIN { init_ord() }
      {
        s = ($3 == "" ? "resumo indisponivel" : $3)
        printf "| [%s](%s) | %s |\n", escape_md($2), url_encode_path("specs/current/" $1), s
      }' "$W/living.proc"
  fi >> "$_o"
}

render_feature_rows() {
  awk -F'\t' -v g="$1" "$AWK_LIB"'BEGIN { init_ord() }
    $1 == g {
      dir = $2; name = escape_md($3); on = $4; tasks = ($5 == "" ? "nao medido" : $5)
      base = "specs/" (g == "archived" ? "_archived/" : "") dir "/"
      if ($7 == "1") s = ($8 == "" ? "resumo indisponivel" : $8); else s = "sem spec"
      n = split($6, A, " "); arts = ""
      for (i = 1; i <= n; i++) {
        a = A[i]
        if (a ~ /^contracts:/) { lab = "contracts (" substr(a, 11) ")"; tgt = "contracts/" }
        else if (a ~ /^checklists:/) { lab = "checklists (" substr(a, 12) ")"; tgt = "checklists/" }
        else {
          tgt = a; lab = a
          sub(/\.md$/, "", lab)
          if (lab == "data-model") lab = "data model"
          if (lab == "converge-report") lab = "converge report"
        }
        l = "[" lab "](" url_encode_path(base tgt) ")"
        arts = (arts == "" ? l : arts " · " l)
      }
      if (g == "archived") printf "| %s | %s | %s | %s | %s |\n", name, on, s, tasks, arts
      else printf "| %s | %s | %s | %s |\n", name, s, tasks, arts
    }' "$W/features.proc"
}

render_guide_region() {
  _o=$1
  : > "$_o"
  [ "$N_DOCS" -gt 0 ] || return 0
  printf '## Project documents\n\n| Document | Title |\n|----------|-------|\n' >> "$_o"
  awk -F'\t' "$AWK_LIB"'BEGIN { init_ord() }
    {
      lab = $2; if (lab ~ /^\.\.\//) { lab = substr(lab, 4) " (repository root)" }
      t = ($3 == "" ? "sem titulo" : $3)
      printf "| [%s](%s) | %s |\n", escape_md(lab), url_encode_path($2), t
    }' "$W/guide.proc" >> "$_o"
}

render_catalog_region() {
  _o=$1
  : > "$_o"
  _first=1
  for _k in skill command agent; do
    case $_k in
      skill) _n=$N_SKILLS; _h=Skills; _c=Skill ;;
      command) _n=$N_COMMANDS; _h=Commands; _c=Command ;;
      agent) _n=$N_AGENTS; _h=Agents; _c=Agent ;;
    esac
    [ "$_n" -gt 0 ] || continue
    [ "$_first" = 1 ] || printf '\n' >> "$_o"; _first=0
    printf '## %s\n\n| %s | Plugin | Description |\n|%s|--------|-------------|\n' "$_h" "$_c" "$(printf '%s' "$_c" | sed 's/./-/g')--" >> "$_o"
    awk -F'\t' -v k="$_k" "$AWK_LIB"'BEGIN { init_ord() }
      $2 == k {
        d = ($7 == "" ? "nao documentado" : $7)
        mark = ($5 == "1" ? " (internal)" : "")
        printf "| [%s](%s)%s | %s | %s |\n", escape_md($4), url_encode_path("../" $6), mark, escape_md($3), d
      }' "$W/catalog.proc" >> "$_o"
  done
}

render_summary_region() {
  _o=$1
  : > "$_o"
  _any=0
  for _r in "Project documents:$N_DOCS:project-documents" "Active features:$N_ACTIVE:active-features" "Archived features:$N_ARCHIVED:archived-features" \
            "Living capabilities:$N_LIVING:living-capabilities" "Skills:$N_SKILLS:skills" \
            "Commands:$N_COMMANDS:commands" "Agents:$N_AGENTS:agents"; do
    _label=${_r%%:*}; _rest=${_r#*:}; _cnt=${_rest%%:*}; _anchor=${_rest#*:}
    [ "$_cnt" -gt 0 ] || continue
    if [ "$_any" = 0 ]; then
      printf '| Group | Entries |\n|-------|---------|\n' >> "$_o"; _any=1
    fi
    printf '| [%s](#%s) | %s |\n' "$_label" "$_anchor" "$_cnt" >> "$_o"
  done
}

# ---------------------------------------------------------------- marcadores
# validate_markers FILE: imprime "begin|end NAME LINE" validados; em caso de
# inconsistencia imprime a mensagem em stderr e retorna 4.
validate_markers() {
  awk '
  BEGIN { status = 0 }
  /^<!-- cstk-index:(begin|end) [^ ]* -->$/ {
    s = $0; sub(/^<!-- cstk-index:/, "", s); sub(/ -->$/, "", s)
    split(s, P, " "); kind = P[1]; name = P[2]
    if (name != "summary" && name != "guide" && name != "features" && name != "catalog") {
      printf "marcador com nome de regiao desconhecido na linha %d: %s\n", NR, $0 > "/dev/stderr"; status = 4; exit
    }
    if (kind == "begin") {
      if (name in seen_b) { printf "marcador begin duplicado na linha %d: %s\n", NR, $0 > "/dev/stderr"; status = 4; exit }
      if (open != "") { printf "regioes aninhadas/entrelacadas: begin na linha %d dentro de %s: %s\n", NR, open, $0 > "/dev/stderr"; status = 4; exit }
      seen_b[name] = NR; open = name
    } else {
      if (name in seen_e) { printf "marcador end duplicado na linha %d: %s\n", NR, $0 > "/dev/stderr"; status = 4; exit }
      if (!(name in seen_b)) { printf "marcador end sem begin (ou antes do begin) na linha %d: %s\n", NR, $0 > "/dev/stderr"; status = 4; exit }
      if (open != name) { printf "marcador end fora de ordem na linha %d: %s\n", NR, $0 > "/dev/stderr"; status = 4; exit }
      seen_e[name] = NR; open = ""
    }
    next
  }
  END {
    if (status == 0 && open != "") { printf "marcador begin sem end (regiao %s, begin na linha %d)\n", open, seen_b[open] > "/dev/stderr"; status = 4 }
    exit status
  }' "$1"
}

# compose OLD(or empty) NEWFILE: monta o documento final.
compose_document() {
  _old=$1; _new=$2
  if [ ! -f "$_old" ]; then
    {
      printf '# Documentation index\n\n'
      printf 'Sections between `cstk-index` markers are generated by `/cstk-index`; edit outside them.\n'
      for _r in summary guide features catalog; do
        printf '\n<!-- cstk-index:begin %s -->\n' "$_r"
        [ ! -s "$W/$_r.body" ] || cat "$W/$_r.body"
        printf '<!-- cstk-index:end %s -->\n' "$_r"
      done
    } > "$_new"
    return 0
  fi
  _nonl=0
  if [ -s "$_old" ] && [ "$(tail -c 1 "$_old" | od -An -c | tr -d ' ')" != '\n' ]; then _nonl=1; fi
  awk -v nonl="$_nonl" -v wdir="$W" '
  function emit_body(r,   line, f) {
    f = wdir "/" r ".body"
    while ((getline line < f) > 0) print line
    close(f)
  }
  function emit_region(r) {
    print "<!-- cstk-index:begin " r " -->"
    emit_body(r)
    print "<!-- cstk-index:end " r " -->"
    done_r[r] = 1
  }
  BEGIN { skipping = ""; nreg = split("summary guide features catalog", R, " ") }
  {
    lines[NR] = $0
    if ($0 ~ /^<!-- cstk-index:begin (summary|guide|features|catalog) -->$/) {
      r = $0; sub(/^<!-- cstk-index:begin /, "", r); sub(/ -->$/, "", r); present[r] = 1
    }
  }
  END {
    total = NR
    for (i = 1; i <= total; i++) {
      l = lines[i]
      if (skipping != "") {
        if (l == "<!-- cstk-index:end " skipping " -->") {
          skipping = ""; print l; lastprinted = i
          # Regiao nova ausente do arquivo entra logo depois da regiao que a
          # precede na ordem canonica (ex.: guide depois de summary).
          for (k = 1; k <= nreg; k++) if (R[k] == cur) break
          for (k = k + 1; k <= nreg && !(R[k] in present) && !(R[k] in done_r); k++) { print ""; emit_region(R[k]) }
        }
        continue
      }
      if (l ~ /^<!-- cstk-index:begin (summary|guide|features|catalog) -->$/) {
        r = l; sub(/^<!-- cstk-index:begin /, "", r); sub(/ -->$/, "", r)
        cur = r; done_r[r] = 1
        print l; emit_body(r); skipping = r; lastprinted = i
        continue
      }
      if (i == total && nonl == 1) { printf "%s", l; lastprinted = i; unterminated = 1 }
      else { print l; lastprinted = i }
    }
    missing = 0
    for (k = 1; k <= nreg; k++) if (!(R[k] in done_r)) missing = 1
    if (missing) {
      if (unterminated) printf "\n"
      if (total > 0) print ""
      first = 1
      for (k = 1; k <= nreg; k++) {
        r = R[k]
        if (r in done_r) continue
        if (!first) print ""
        first = 0
        emit_region(r)
      }
    }
  }' "$_old" > "$_new"
}

# region_rows FILE REGION: imprime "key<TAB>row" das linhas de entrada de uma
# regiao (features|catalog) de FILE (que pode nao existir).
region_rows() {
  [ -f "$1" ] || return 0
  awk -v region="$2" '
  BEGIN { inreg = 0 }
  $0 == "<!-- cstk-index:begin " region " -->" { inreg = 1; next }
  $0 == "<!-- cstk-index:end " region " -->" { inreg = 0; next }
  !inreg { next }
  /^## / { head = $0; sub(/^## /, "", head); hdr = 1; next }
  /^\|[- |]*\|$/ && $0 ~ /^\|-/ { next }
  /^\| / {
    if (hdr) { hdr = 0; next }
    row = $0
    n = split(row, C, "|")
    c1 = C[2]; c2 = C[3]
    gsub(/^ +| +$/, "", c1); gsub(/^ +| +$/, "", c2)
    if (region == "features") { key = head "/" c1; if (head == "Archived features") key = key "@" c2 }
    else key = head "/" c1 "/" c2
    printf "%s\t%s\n", key, row
  }' "$1"
}

# ---------------------------------------------------------------------- main
CMD=""
ROOT=.
case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  generate|check) CMD=$1; shift ;;
  "") usage >&2; exit 2 ;;
  *) err "subcomando desconhecido: $1"; usage >&2; exit 2 ;;
esac
while [ $# -gt 0 ]; do
  case "$1" in
    --root)
      [ $# -ge 2 ] || { err "--root exige um valor"; exit 2; }
      ROOT=$2; shift 2 ;;
    --quiet)
      [ "$CMD" = generate ] || { err "--quiet so vale para generate"; exit 2; }
      QUIET=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) err "flag desconhecida: $1"; usage >&2; exit 2 ;;
  esac
done

# FR-025: --root canonicalizado (diretorio fisico); inexistente/nao-diretorio = exit 2.
if [ ! -d "$ROOT" ]; then
  err "--root inexistente ou nao e diretorio: $ROOT"
  exit 2
fi
ROOT=$(cd -P "$ROOT" && pwd)
DOCS=$ROOT/docs
README=$DOCS/README.md
SPECS=$DOCS/specs
PLUGINS=$ROOT/plugins

# FR-025: docs/ ou docs/README.md symlink -> recusa (exit 1), sem seguir o link.
if [ -L "$DOCS" ] || [ -L "$README" ]; then
  err "docs/ ou docs/README.md e symlink; recusado sem seguir o link (FR-025)"
  emit_report error
  exit 1
fi

HAS_SPECS=0; HAS_PLUGINS=0
real_dir "$SPECS" && HAS_SPECS=1
real_dir "$PLUGINS" && HAS_PLUGINS=1
if [ "$HAS_SPECS" = 0 ] && [ "$HAS_PLUGINS" = 0 ]; then
  emit_report nothing-to-index
  exit 0
fi

W=$(mktemp -d "${TMPDIR:-/tmp}/cstk-index.XXXXXX") || { err "nao foi possivel criar diretorio temporario"; exit 1; }

# Marcadores do arquivo existente validados ANTES de qualquer trabalho (FR-015).
if [ -f "$README" ]; then
  if ! validate_markers "$README" 2> "$W/marker.err"; then
    while IFS= read -r _m; do err "$_m"; done < "$W/marker.err"
    emit_report refused
    exit 4
  fi
fi

FILTER=$(locate_secrets_filter)

# Coleta.
{ collect_features active "$SPECS"; collect_features archived "$SPECS/_archived"; } > "$W/features.raw"
collect_living "$SPECS/current" > "$W/living.raw"
collect_catalog "$PLUGINS" > "$W/catalog.raw"
collect_guide > "$W/guide.raw"

# Ordenacao deterministica (LC_ALL=C) pela chave de ordenacao (dir_name / file / kind,plugin,name).
sort -t "$(printf '\t')" -k1,1 -k2,2 "$W/features.raw" > "$W/features.sorted"
sort -t "$(printf '\t')" -k1,1 "$W/living.raw" > "$W/living.sorted"
sort -t "$(printf '\t')" -k1,1n -k3,3 -k4,4 "$W/catalog.raw" > "$W/catalog.sorted"
sort -t "$(printf '\t')" -k1,1n -k2,2 "$W/guide.raw" > "$W/guide.sorted"

# Filtro de segredos + truncamento + escape dos textos copiados (FR-018, FR-026).
finalize_texts "$W/features.sorted" 8 "$W/features.proc" || { emit_report error; exit 1; }
finalize_texts "$W/living.sorted" 3 "$W/living.proc" || { emit_report error; exit 1; }
finalize_texts "$W/catalog.sorted" 7 "$W/catalog.proc" || { emit_report error; exit 1; }
finalize_texts "$W/guide.sorted" 3 "$W/guide.proc" || { emit_report error; exit 1; }

N_ACTIVE=$(awk -F'\t' '$1 == "active"' "$W/features.proc" | wc -l | tr -d ' ')
N_ARCHIVED=$(awk -F'\t' '$1 == "archived"' "$W/features.proc" | wc -l | tr -d ' ')
N_LIVING=$(wc -l < "$W/living.proc" | tr -d ' ')
N_SKILLS=$(awk -F'\t' '$2 == "skill"' "$W/catalog.proc" | wc -l | tr -d ' ')
N_COMMANDS=$(awk -F'\t' '$2 == "command"' "$W/catalog.proc" | wc -l | tr -d ' ')
N_AGENTS=$(awk -F'\t' '$2 == "agent"' "$W/catalog.proc" | wc -l | tr -d ' ')
N_DOCS=$(wc -l < "$W/guide.proc" | tr -d ' ')

if [ $((N_ACTIVE + N_ARCHIVED + N_LIVING + N_SKILLS + N_COMMANDS + N_AGENTS)) -eq 0 ] && [ ! -f "$README" ]; then
  emit_report nothing-to-index
  exit 0
fi

render_summary_region "$W/summary.body"
render_guide_region "$W/guide.body"
render_features_region "$W/features.body"
render_catalog_region "$W/catalog.body"

compose_document "$README" "$W/new.md"

# Diff de entradas (FR-009): chave -> linha, antiga x nova.
{ region_rows "$README" features; region_rows "$README" catalog; } > "$W/old.rows"
{ region_rows "$W/new.md" features; region_rows "$W/new.md" catalog; } > "$W/new.rows"
awk -F'\t' '
  FILENAME == ARGV[1] { old[$1] = $2; next }
  { seen[$1] = 1
    if (!($1 in old)) print "+\t" $1
    else if (old[$1] != $2) print "~\t" $1 }
  END { for (k in old) if (!(k in seen)) print "-\t" k }' "$W/old.rows" "$W/new.rows" | sort > "$W/diff.txt"
ADDED=$(awk -F'\t' '$1 == "+"' "$W/diff.txt" | wc -l | tr -d ' ')
REMOVED=$(awk -F'\t' '$1 == "-"' "$W/diff.txt" | wc -l | tr -d ' ')
CHANGED=$(awk -F'\t' '$1 == "~"' "$W/diff.txt" | wc -l | tr -d ' ')

print_diff() {
  [ "$QUIET" = 1 ] && return 0
  awk -F'\t' '{ printf "%s %s\n", $1, $2 }' "$W/diff.txt"
}

if [ "$CMD" = check ]; then
  if [ -f "$README" ] && cmp -s "$README" "$W/new.md"; then
    emit_report up-to-date
    exit 0
  fi
  print_diff
  emit_report outdated
  exit 3
fi

# generate
if [ -f "$README" ] && cmp -s "$README" "$W/new.md"; then
  emit_report unchanged
  exit 0
fi

STATUS=updated
[ -f "$README" ] || STATUS=created
print_diff

mkdir -p "$DOCS" 2>/dev/null || { err "nao foi possivel criar $DOCS"; emit_report error; exit 1; }
if ! TMP_DOC=$(mktemp "$DOCS/.README.md.cstk-index.XXXXXX" 2>/dev/null); then
  TMP_DOC=""
  err "sem permissao de escrita em $DOCS"
  emit_report error
  exit 1
fi
if [ -f "$README" ]; then
  cp -p "$README" "$TMP_DOC" 2>/dev/null || true
else
  chmod 644 "$TMP_DOC" 2>/dev/null || true
fi
if ! cat "$W/new.md" > "$TMP_DOC" 2>/dev/null || ! mv -f "$TMP_DOC" "$README" 2>/dev/null; then
  err "falha ao escrever $README (arquivo original preservado)"
  emit_report error
  exit 1
fi
TMP_DOC=""
emit_report "$STATUS"
exit 0
