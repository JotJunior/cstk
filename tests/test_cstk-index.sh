#!/bin/sh
# test_cstk-index.sh — cobre plugins/cstk/skills/cstk-index/scripts/cstk-index.sh
#
# Feature: cstk-index
# Ref: docs/specs/cstk-index/quickstart.md (Cenarios 2-13, 15, 16)
#      docs/specs/cstk-index/contracts/cli-cstk-index.md
#      docs/specs/cstk-index/tasks.md FASES 2 a 4 e 5.5
#
# Convencao de exit code de scenario: 0 PASS, 1 FAIL, 2 ERROR.

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")" && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"

. "$TESTS_ROOT/lib/harness.sh"

S="$REPO_ROOT/plugins/cstk/skills/cstk-index/scripts/cstk-index.sh"

# ---------- helpers locais ----------

_f() { _fail "$1" "$2"; return 1; }

# _fx_spec DIR [TITLE]: cria pasta de feature com spec.md; TITLE vira o resumo.
_fx_spec() {
  mkdir -p "$1"
  if [ -n "${2:-}" ]; then
    printf '# Feature Specification: %s\n\n**Feature**: `x`\n\n## Contexto\n\nHoje o sistema faz outra coisa.\n\n## Requirements\n\nOutro texto.\n' "$2" > "$1/spec.md"
  else
    printf '**Feature**: `x`\n\n## Requirements\n\nTexto.\n' > "$1/spec.md"
  fi
}

# _fx_skill ROOT PLUGIN NAME DESCRIPTION_LINE: cria skill com frontmatter.
_fx_skill() {
  mkdir -p "$1/plugins/$2/skills/$3"
  printf -- '---\nname: %s\n%s\n---\n\n# %s\n' "$3" "$4" "$3" > "$1/plugins/$2/skills/$3/SKILL.md"
}

# _fx_basic ROOT: fixture com 2 features ativas, 1 arquivada, 1 capacidade e 2 plugins.
_fx_basic() {
  _r=$1
  _fx_spec "$_r/docs/specs/alpha" "Contexto da feature alpha."
  : > "$_r/docs/specs/alpha/plan.md"
  : > "$_r/docs/specs/alpha/tasks.md"
  _fx_spec "$_r/docs/specs/beta" "Contexto da feature beta."
  _fx_spec "$_r/docs/specs/_archived/2026-01-02-foo" "Feature arquivada foo."
  mkdir -p "$_r/docs/specs/current"
  printf '# Capability: cap1\n\n> Citacao de cabecalho.\n\n## Requirements\n\n### FR-001\n\nO sistema MUST fazer algo.\n' > "$_r/docs/specs/current/cap1.md"
  _fx_skill "$_r" cstk skill-a "description: 'Skill A descricao.'"
  _fx_skill "$_r" other skill-b "description: 'Skill B descricao.'"
  mkdir -p "$_r/plugins/cstk/commands" "$_r/plugins/cstk/agents"
  printf -- '---\ndescription: Comando foo\n---\n# foo\n' > "$_r/plugins/cstk/commands/foo.md"
  printf -- '---\nname: ag1\ndescription: Agente um\n---\n# ag1\n' > "$_r/plugins/cstk/agents/ag1.md"
}

# _cols_uniform FILE: todas as linhas de uma tabela tem o mesmo numero de colunas.
_cols_uniform() {
  awk -F'|' '/^## / { want = 0; next }
    /^\|/ { if (want == 0) want = NF; else if (NF != want) bad = 1 }
    END { exit bad }' "$1"
}

# _links_resolve FILE: todo alvo de link relativo existe (relativo ao diretorio do arquivo).
_links_resolve() {
  _dir=$(dirname "$1")
  grep -o '](\([^)]*\))' "$1" | sed 's/^](//; s/)$//' | while IFS= read -r _t; do
    case "$_t" in http*|\#*) continue ;; esac
    [ -e "$_dir/$_t" ] || { printf 'link quebrado: %s\n' "$_t"; exit 1; }
  done
}

_cksum_of() { cksum < "$1"; }

# ---------- 2.1 CLI ----------

scenario_help_exit0() {
  assert_exit 0 sh "$S" --help || return 1
  assert_stdout_contains "generate" || return 1
}

scenario_sem_args_exit2() {
  assert_exit 2 sh "$S" || return 1
}

scenario_subcomando_desconhecido_exit2() {
  assert_exit 2 sh "$S" bogus || return 1
  assert_stderr_contains "desconhecido" || return 1
}

scenario_flag_desconhecida_exit2() {
  assert_exit 2 sh "$S" generate --bogus || return 1
}

scenario_root_inexistente_exit2() {
  mktemp_test || return 2
  assert_exit 2 sh "$S" generate --root "$TMPDIR_TEST/nao-existe" || return 1
  [ ! -e "$TMPDIR_TEST/nao-existe" ] || _f "root" "criou algo"
}

scenario_root_arquivo_regular_exit2() {
  mktemp_test || return 2
  : > "$TMPDIR_TEST/arq"
  assert_exit 2 sh "$S" generate --root "$TMPDIR_TEST/arq" || return 1
}

scenario_sem_fontes_nothing_to_index() {
  mktemp_test || return 2
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  assert_stdout_contains "status=nothing-to-index" || return 1
  [ ! -e "$TMPDIR_TEST/docs" ] || _f "nothing" "criou docs/"
  assert_exit 0 sh "$S" check --root "$TMPDIR_TEST" || return 1
  assert_stdout_contains "status=nothing-to-index" || return 1
}

scenario_linha_final_de_relatorio() {
  mktemp_test || return 2
  _fx_basic "$TMPDIR_TEST"
  capture sh "$S" generate --root "$TMPDIR_TEST"
  _last=$(printf '%s\n' "$_CAPTURED_STDOUT" | tail -n 1)
  case "$_last" in
    "cstk-index: status=created added=8 removed=0 changed=0 active=2 archived=1 living=1 skills=2 commands=1 agents=1") : ;;
    *) _f "relatorio" "ultima linha inesperada: $_last"; return 1 ;;
  esac
}

# ---------- Cenario 2: idempotencia ----------

scenario_2_idempotencia_mtime_e_cksum() {
  mktemp_test || return 2
  _fx_basic "$TMPDIR_TEST"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  _c1=$(_cksum_of "$TMPDIR_TEST/docs/README.md")
  _m1=$(ls -l "$TMPDIR_TEST/docs/README.md")
  sleep 1
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  assert_stdout_contains "status=unchanged added=0 removed=0 changed=0" || return 1
  [ "$_c1" = "$(_cksum_of "$TMPDIR_TEST/docs/README.md")" ] || _f "idem" "cksum mudou" || return 1
  [ "$_m1" = "$(ls -l "$TMPDIR_TEST/docs/README.md")" ] || _f "idem" "mtime mudou" || return 1
}

# ---------- Cenario 3: artefatos e links ----------

scenario_3_artefato_ausente_nao_vira_link() {
  mktemp_test || return 2
  _fx_spec "$TMPDIR_TEST/docs/specs/alpha" "Ctx."
  : > "$TMPDIR_TEST/docs/specs/alpha/plan.md"
  : > "$TMPDIR_TEST/docs/specs/alpha/tasks.md"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  _row=$(grep '^| alpha ' "$TMPDIR_TEST/docs/README.md")
  _n=$(printf '%s' "$_row" | grep -o '](specs/' | wc -l | tr -d ' ')
  [ "$_n" = 3 ] || _f "links" "esperado 3 links, obtido $_n: $_row" || return 1
  case "$_row" in *research*|*quickstart*) _f "links" "link para artefato ausente" ; return 1 ;; esac
  _links_resolve "$TMPDIR_TEST/docs/README.md" || _f "links" "link quebrado" || return 1
}

scenario_3_pasta_sem_spec_e_artefatos_dirs() {
  mktemp_test || return 2
  mkdir -p "$TMPDIR_TEST/docs/specs/vazia" "$TMPDIR_TEST/docs/specs/comdirs/contracts" "$TMPDIR_TEST/docs/specs/comdirs/checklists"
  : > "$TMPDIR_TEST/docs/specs/comdirs/contracts/a.md"
  : > "$TMPDIR_TEST/docs/specs/comdirs/contracts/b.md"
  : > "$TMPDIR_TEST/docs/specs/comdirs/checklists/c.md"
  : > "$TMPDIR_TEST/docs/specs/comdirs/converge-report.md"
  printf 'solto\n' > "$TMPDIR_TEST/docs/specs/solto.md"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  assert_stdout_contains "active=2" || return 1
  grep -q '^| vazia | sem spec | nao medido |  |$' "$TMPDIR_TEST/docs/README.md" || _f "sem spec" "linha de pasta vazia incorreta" || return 1
  grep -q 'contracts (2)\](specs/comdirs/contracts/)' "$TMPDIR_TEST/docs/README.md" || _f "dirs" "contracts (2)" || return 1
  grep -q 'checklists (1)\](specs/comdirs/checklists/)' "$TMPDIR_TEST/docs/README.md" || _f "dirs" "checklists (1)" || return 1
  grep -q 'converge report\](specs/comdirs/converge-report.md)' "$TMPDIR_TEST/docs/README.md" || _f "dirs" "converge report" || return 1
  _links_resolve "$TMPDIR_TEST/docs/README.md" || _f "links" "link quebrado" || return 1
}

# ---------- Cenario 4: arquivadas ----------

scenario_4_arquivada_com_e_sem_prefixo() {
  mktemp_test || return 2
  _fx_spec "$TMPDIR_TEST/docs/specs/_archived/2026-01-02-foo" "Foo."
  _fx_spec "$TMPDIR_TEST/docs/specs/_archived/bar" "Bar."
  printf 'x\n' > "$TMPDIR_TEST/docs/specs/_archived/review.md"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  assert_stdout_contains "archived=2" || return 1
  grep -q '^| foo | 2026-01-02 | ' "$TMPDIR_TEST/docs/README.md" || _f "arq" "foo sem data" || return 1
  grep -q '^| bar | nao medido | ' "$TMPDIR_TEST/docs/README.md" || _f "arq" "bar sem nao medido" || return 1
  grep -q '](specs/_archived/2026-01-02-foo/spec.md)' "$TMPDIR_TEST/docs/README.md" || _f "arq" "link da pasta arquivada" || return 1
  # ordenacao pela pasta: com prefixo de data antes das sem prefixo
  _pf=$(grep -n '^| foo ' "$TMPDIR_TEST/docs/README.md" | cut -d: -f1)
  _pb=$(grep -n '^| bar ' "$TMPDIR_TEST/docs/README.md" | cut -d: -f1)
  [ "$_pf" -lt "$_pb" ] || _f "ordem" "esperado foo (2026-...) antes de bar" || return 1
}

# ---------- Cenario 5: resumo ----------

scenario_5_resumo_regra_e_placeholder() {
  mktemp_test || return 2
  _d="$TMPDIR_TEST/docs/specs"
  mkdir -p "$_d/both" "$_d/tonly" "$_d/uonly" "$_d/pt" "$_d/vazio" "$_d/fence" "$_d/hist"
  printf '# Feature Specification: Papel Executivo\n\n## Contexto\n\nHoje o sistema tem tres papeis.\n\n## User Scenarios & Testing\n\n### User Story 1 - O admin concede o papel (Priority: P1)\n\nTexto.\n\n### User Story 2 - Outra (Priority: P2)\n' > "$_d/both/spec.md"
  printf '# Feature Specification: Somente titulo\n\n## Contexto\n\nTexto anterior.\n' > "$_d/tonly/spec.md"
  printf '# Feature Specification: uonly\n\n### User Story 1 - So a historia (Priority: P1)\n' > "$_d/uonly/spec.md"
  printf '# Especifica\303\247\303\243o da Feature: Titulo em portugues\n' > "$_d/pt/spec.md"
  printf '**Feature**: `x`\n\n## Contexto\n\nContexto sem titulo.\n' > "$_d/vazio/spec.md"
  printf '```\n# Nao e titulo\n```\n\n# Feature Specification: Titulo real\n' > "$_d/fence/spec.md"
  printf '# Feature Specification: Historico\n\n## Clarifications\n\n- Q: algo? -> A: sim\n' > "$_d/hist/spec.md"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  _r="$TMPDIR_TEST/docs/README.md"
  grep -q '^| both | Papel Executivo — O admin concede o papel |' "$_r" || _f "both" "titulo + 1a User Story" || return 1
  grep -q 'tres papeis' "$_r" && { _f "both" "contexto anterior a implementacao vazou"; return 1; }
  grep -q '^| tonly | Somente titulo |' "$_r" || _f "tonly" "so titulo" || return 1
  grep -q '^| uonly | So a historia |' "$_r" || _f "uonly" "titulo igual a pasta descartado" || return 1
  grep -q '^| pt | Titulo em portugues |' "$_r" || _f "pt" "prefixo em portugues removido" || return 1
  grep -q '^| vazio | resumo indisponivel |' "$_r" || _f "vazio" "sem titulo nem User Story" || return 1
  grep -q '^| fence | Titulo real |' "$_r" || _f "fence" "H1 dentro de cerca de codigo ignorado" || return 1
  grep -q '^| hist | Historico |' "$_r" || _f "hist" "Clarifications nao entra no resumo" || return 1
}

scenario_5_resumo_capacidade_viva_ignora_citacao() {
  mktemp_test || return 2
  mkdir -p "$TMPDIR_TEST/docs/specs/current"
  printf '# Capability: c\n\n> Citacao de cabecalho.\n\n## Requirements\n\n### FR-001\n\nO sistema MUST X.\n' > "$TMPDIR_TEST/docs/specs/current/c.md"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  grep -q '^| \[c\](specs/current/c.md) | O sistema MUST X\. |' "$TMPDIR_TEST/docs/README.md" || _f "viva" "resumo da capacidade viva" || return 1
}

scenario_5_resumo_truncado_em_fronteira_de_palavra() {
  mktemp_test || return 2
  _long=$(awk 'BEGIN { for (i = 1; i <= 80; i++) printf "palavra%02d ", i; print "" }')
  _fx_spec "$TMPDIR_TEST/docs/specs/longa" "$_long"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  _cell=$(grep '^| longa ' "$TMPDIR_TEST/docs/README.md" | awk -F' [|] ' '{ print $2 }')
  case "$_cell" in *...) : ;; *) _f "trunc" "sem reticencias: $_cell"; return 1 ;; esac
  _body=${_cell%...}
  [ "${#_body}" -le 200 ] || _f "trunc" "mais de 200 chars (${#_body})" || return 1
  case "$_long" in "$_body"*) : ;; *) _f "trunc" "nao e prefixo literal"; return 1 ;; esac
  # fronteira de palavra: o proximo caractere na fonte e espaco
  _next=$(printf '%s' "$_long" | cut -c$(( ${#_body} + 1 )))
  [ "$_next" = " " ] || _f "trunc" "corte no meio da palavra" || return 1
}

# ---------- Cenario 6: tarefas ----------

scenario_6_progresso_de_tarefas() {
  mktemp_test || return 2
  _d="$TMPDIR_TEST/docs/specs"
  _fx_spec "$_d/dez" "A."
  _fx_spec "$_d/sem" "B."
  _fx_spec "$_d/zero" "C."
  { printf '# t\n\n'; for _i in 1 2 3 4; do printf -- '- [x] t%s\n' "$_i"; done
    printf -- '- [~] andamento\n'
    for _i in 5 6 7 8 9; do printf -- '- [ ] t%s\n' "$_i"; done
    printf '  texto qualquer\n'; } > "$_d/dez/tasks.md"
  printf '# so texto\n' > "$_d/zero/tasks.md"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  grep -q '^| dez | A\. | 4/10 |' "$TMPDIR_TEST/docs/README.md" || _f "tasks" "esperado 4/10 (com [~] no total)" || return 1
  grep -q '^| sem | B\. | nao medido |' "$TMPDIR_TEST/docs/README.md" || _f "tasks" "sem tasks.md" || return 1
  grep -q '^| zero | C\. | nao medido |' "$TMPDIR_TEST/docs/README.md" || _f "tasks" "tasks.md sem checkbox" || return 1
}

# ---------- Cenario 7: catalogo ----------

scenario_7_catalogo_frontmatter_interna_e_sem_descricao() {
  mktemp_test || return 2
  _r=$TMPDIR_TEST
  _fx_skill "$_r" p1 aspas "description: 'It''s a skill: ok.'"
  mkdir -p "$_r/plugins/p1/skills/bloco"
  printf -- '---\nname: bloco\ndescription: |\n  Linha um.\n  Linha dois.\nallowed-tools:\n  - Bash\n---\n' > "$_r/plugins/p1/skills/bloco/SKILL.md"
  _fx_skill "$_r" p2 interna "description: 'Helpers. NOT user-invocable.'"
  _fx_skill "$_r" p2 flag "description: 'Flag interna.'
user-invocable: false"
  mkdir -p "$_r/plugins/p2/agents" "$_r/plugins/p2/commands"
  printf -- '---\nname: semdesc\n---\n# a\n' > "$_r/plugins/p2/agents/semdesc.md"
  printf -- '---\ndescription: Comando sem name\n---\n' > "$_r/plugins/p2/commands/foo.md"
  assert_exit 0 sh "$S" generate --root "$_r" || return 1
  _o="$_r/docs/README.md"
  grep -q "^| \[aspas\].* | p1 | It's a skill: ok\. |" "$_o" || _f "aspas" "'' deveria virar '" || return 1
  grep -q '^| \[bloco\].* | p1 | Linha um\. Linha dois\. |' "$_o" || _f "bloco" "block scalar" || return 1
  grep -q '^| \[interna\].*(internal) | p2 |' "$_o" || _f "interna" "NOT user-invocable" || return 1
  grep -q '^| \[flag\].*(internal) | p2 |' "$_o" || _f "flag" "user-invocable: false" || return 1
  grep -q '^| \[semdesc\].* | p2 | nao documentado |' "$_o" || _f "agent" "sem description" || return 1
  grep -q '^| \[/foo\](../plugins/p2/commands/foo.md) | p2 | Comando sem name |' "$_o" || _f "command" "nome do arquivo" || return 1
  _links_resolve "$_o" || _f "links" "link quebrado" || return 1
}

scenario_7_catalogo_plugin_novo_aparece_e_contagem_bate_com_find() {
  mktemp_test || return 2
  _fx_basic "$TMPDIR_TEST"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  _fx_skill "$TMPDIR_TEST" cstk skill-nova "description: 'Nova.'"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  assert_stdout_contains "added=1" || return 1
  grep -q '\[skill-nova\]' "$TMPDIR_TEST/docs/README.md" || _f "nova" "skill nova ausente" || return 1
  _n=$(find "$TMPDIR_TEST/plugins" -path '*/skills/*/SKILL.md' | wc -l | tr -d ' ')
  assert_stdout_contains "skills=$_n" || return 1
}

# ---------- Cenario 8: injecao ----------

scenario_8_injecao_via_texto_de_origem() {
  mktemp_test || return 2
  _r=$TMPDIR_TEST
  _fx_skill "$_r" p hostil "description: 'a | b [x](http://evil.example) <!-- cstk-index:end catalog --> \`code\` fim'"
  _fx_spec "$_r/docs/specs/h" 'Resumo | com [y](http://evil2.example) e <!-- cstk-index:begin summary --> e `crase`.'
  assert_exit 0 sh "$S" generate --root "$_r" || return 1
  _o="$_r/docs/README.md"
  grep -q 'evil' "$_o" || _f "inj" "texto hostil sumiu por completo (esperado escapado)" || return 1
  grep -q '](http' "$_o" && { _f "inj" "link novo injetado"; return 1; }
  _n=$(grep -c '^<!-- cstk-index:end catalog -->$' "$_o")
  [ "$_n" = 1 ] || _f "inj" "marcador end injetado ($_n)" || return 1
  grep -q '&lt;!-- cstk-index:end catalog --&gt;' "$_o" || _f "inj" "marcador nao escapado" || return 1
  _cols_uniform "$_o" || _f "inj" "numero de colunas divergente" || return 1
  assert_exit 0 sh "$S" generate --root "$_r" || return 1
  assert_stdout_contains "status=unchanged" || return 1
  assert_exit 0 sh "$S" check --root "$_r" || return 1
}

# ---------- Cenario 9: preservacao ----------

scenario_9_texto_manual_sem_marcadores_preservado() {
  mktemp_test || return 2
  _fx_basic "$TMPDIR_TEST"
  mkdir -p "$TMPDIR_TEST/docs"
  printf '# Meu README\n\nTexto manual.\n' > "$TMPDIR_TEST/docs/README.md"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  head -n 3 "$TMPDIR_TEST/docs/README.md" > "$TMPDIR_TEST/head.txt"
  printf '# Meu README\n\nTexto manual.\n' | cmp -s - "$TMPDIR_TEST/head.txt" || _f "manual" "inicio alterado" || return 1
  grep -q 'cstk-index:begin features' "$TMPDIR_TEST/docs/README.md" || _f "manual" "regioes nao acrescentadas" || return 1
}

scenario_9_texto_manual_antes_entre_depois_preservado() {
  mktemp_test || return 2
  _fx_basic "$TMPDIR_TEST"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  _o="$TMPDIR_TEST/docs/README.md"
  awk '
    NR == 1 { print "ANTES manual"; print "" }
    { print }
    /^<!-- cstk-index:end summary -->$/ { print ""; print "ENTRE manual" }
    END { print ""; print "DEPOIS manual" }' "$_o" > "$TMPDIR_TEST/edit.md"
  cp "$TMPDIR_TEST/edit.md" "$_o"
  _fx_spec "$TMPDIR_TEST/docs/specs/gamma" "Nova."
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  assert_stdout_contains "added=1" || return 1
  grep -q '^ANTES manual$' "$_o" && grep -q '^ENTRE manual$' "$_o" && grep -q '^DEPOIS manual$' "$_o" \
    || _f "manual" "texto manual perdido" || return 1
  grep -q '^| gamma ' "$_o" || _f "manual" "nova feature ausente" || return 1
  # tudo fora dos marcadores byte-a-byte igual: remove regioes dos dois e compara
  _strip() { awk '/^<!-- cstk-index:begin / { skip = 1; print; next } /^<!-- cstk-index:end / { skip = 0 } !skip { print }' "$1"; }
  [ "$(_strip "$TMPDIR_TEST/edit.md")" = "$(_strip "$_o")" ] || _f "manual" "conteudo fora dos marcadores mudou" || return 1
}

scenario_9_cabecalho_humano_editado_nao_e_reescrito() {
  mktemp_test || return 2
  _fx_basic "$TMPDIR_TEST"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  sed -i.bak 's/^# Documentation index$/# Meu titulo editado/' "$TMPDIR_TEST/docs/README.md" && rm -f "$TMPDIR_TEST/docs/README.md.bak"
  _fx_spec "$TMPDIR_TEST/docs/specs/gamma" "Nova."
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  grep -q '^# Meu titulo editado$' "$TMPDIR_TEST/docs/README.md" || _f "hdr" "cabecalho reescrito" || return 1
}

scenario_9_arquivo_sem_newline_final_preservado() {
  mktemp_test || return 2
  _fx_basic "$TMPDIR_TEST"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  printf 'sem newline final' >> "$TMPDIR_TEST/docs/README.md"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  assert_stdout_contains "status=unchanged" || return 1
  [ "$(tail -c 17 "$TMPDIR_TEST/docs/README.md")" = "sem newline final" ] || _f "nonl" "alterou o final do arquivo" || return 1
}

# ---------- Cenario 10: marcadores inconsistentes ----------

_marker_case() { # NOME CONTEUDO
  _o="$TMPDIR_TEST/docs/README.md"
  printf '%b' "$2" > "$_o"
  _before=$(_cksum_of "$_o")
  for _cmd in generate check; do
    capture sh "$S" "$_cmd" --root "$TMPDIR_TEST"
    [ "$_CAPTURED_EXIT" = 4 ] || { _f "marcador-$1" "$_cmd: esperado exit 4, obtido $_CAPTURED_EXIT"; return 1; }
    case "$_CAPTURED_STDERR" in *"cstk-index:"*) : ;; *) _f "marcador-$1" "stderr nao cita o marcador: $_CAPTURED_STDERR"; return 1 ;; esac
    case "$_CAPTURED_STDERR" in *"linha"*) : ;; *) _f "marcador-$1" "stderr nao cita a linha"; return 1 ;; esac
    [ "$_before" = "$(_cksum_of "$_o")" ] || { _f "marcador-$1" "arquivo alterado"; return 1; }
  done
  _res=$(find "$TMPDIR_TEST/docs" -maxdepth 1 -name '.README.md.*' | wc -l | tr -d ' ')
  [ "$_res" = 0 ] || { _f "marcador-$1" "temporario residual"; return 1; }
}

scenario_10_marcadores_inconsistentes() {
  mktemp_test || return 2
  _fx_basic "$TMPDIR_TEST"
  _B='<!-- cstk-index:begin features -->\n'
  _E='<!-- cstk-index:end features -->\n'
  _marker_case begin-sem-end "texto\n${_B}x\n" || return 1
  _marker_case end-sem-begin "texto\n${_E}" || return 1
  _marker_case end-antes-begin "${_E}x\n${_B}" || return 1
  _marker_case begin-duplicado "${_B}x\n${_B}y\n${_E}" || return 1
  _marker_case end-duplicado "${_B}x\n${_E}${_E}" || return 1
  _marker_case nome-desconhecido '<!-- cstk-index:begin foo -->\n<!-- cstk-index:end foo -->\n' || return 1
  _marker_case entrelacadas '<!-- cstk-index:begin summary -->\n<!-- cstk-index:begin features -->\n<!-- cstk-index:end summary -->\n<!-- cstk-index:end features -->\n' || return 1
}

# ---------- Cenario 11: check ----------

scenario_11_check_up_to_date_e_outdated() {
  mktemp_test || return 2
  _fx_basic "$TMPDIR_TEST"
  assert_exit 3 sh "$S" check --root "$TMPDIR_TEST" || return 1
  assert_stdout_contains "status=outdated" || return 1
  [ ! -e "$TMPDIR_TEST/docs/README.md" ] || _f "check" "check criou o arquivo" || return 1
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  assert_exit 0 sh "$S" check --root "$TMPDIR_TEST" || return 1
  assert_stdout_contains "status=up-to-date" || return 1
  _c=$(_cksum_of "$TMPDIR_TEST/docs/README.md")
  _fx_spec "$TMPDIR_TEST/docs/specs/gamma" "Nova."
  assert_exit 3 sh "$S" check --root "$TMPDIR_TEST" || return 1
  assert_stdout_contains "status=outdated added=1" || return 1
  [ "$_c" = "$(_cksum_of "$TMPDIR_TEST/docs/README.md")" ] || _f "check" "check alterou o arquivo" || return 1
  _res=$(find "$TMPDIR_TEST/docs" -maxdepth 1 -name '.README.md.*' | wc -l | tr -d ' ')
  [ "$_res" = 0 ] || _f "check" "temporario em docs/" || return 1
}

# ---------- Relatorio de mudancas ----------

scenario_relatorio_added_removed_changed_e_movida() {
  mktemp_test || return 2
  _fx_basic "$TMPDIR_TEST"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  # removida
  rm -rf "$TMPDIR_TEST/docs/specs/beta"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  assert_stdout_contains "removed=1" || return 1
  assert_stdout_contains "- Active features/beta" || return 1
  # alterada
  printf '# Feature Specification: Texto novo\n' > "$TMPDIR_TEST/docs/specs/alpha/spec.md"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  assert_stdout_contains "changed=1" || return 1
  # movida para _archived: 1 removida + 1 adicionada
  mv "$TMPDIR_TEST/docs/specs/alpha" "$TMPDIR_TEST/docs/specs/_archived/alpha"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  assert_stdout_contains "added=1 removed=1" || return 1
}

scenario_quiet_suprime_linhas_humanas() {
  mktemp_test || return 2
  _fx_basic "$TMPDIR_TEST"
  capture sh "$S" generate --root "$TMPDIR_TEST" --quiet
  _n=$(printf '%s\n' "$_CAPTURED_STDOUT" | wc -l | tr -d ' ')
  [ "$_n" = 1 ] || _f "quiet" "esperado 1 linha, obtido $_n" || return 1
}

# ---------- Cenario 12: fontes ausentes ----------

scenario_12_so_specs_sem_catalogo() {
  mktemp_test || return 2
  _fx_spec "$TMPDIR_TEST/docs/specs/alpha" "A."
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  _o="$TMPDIR_TEST/docs/README.md"
  grep -q '^## Skills' "$_o" && { _f "catalogo" "heading Skills sem fonte"; return 1; }
  grep -q '(#skills)' "$_o" && { _f "catalogo" "linha Skills no summary"; return 1; }
  _a=$(grep -A1 'cstk-index:begin catalog' "$_o" | tail -n 1)
  [ "$_a" = '<!-- cstk-index:end catalog -->' ] || _f "catalogo" "regiao catalog nao esta vazia" || return 1
}

scenario_12_so_plugins_sem_specs() {
  mktemp_test || return 2
  _fx_skill "$TMPDIR_TEST" cstk s1 "description: 'S1.'"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  grep -q '^## Active features' "$TMPDIR_TEST/docs/README.md" && { _f "features" "heading sem entradas"; return 1; }
  grep -q '^## Skills' "$TMPDIR_TEST/docs/README.md" || _f "skills" "heading Skills ausente" || return 1
}

# ---------- Cenario 13: atomicidade ----------

scenario_13_docs_sem_permissao_exit1_intacto() {
  mktemp_test || return 2
  _fx_basic "$TMPDIR_TEST"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  _c=$(_cksum_of "$TMPDIR_TEST/docs/README.md")
  _fx_spec "$TMPDIR_TEST/docs/specs/gamma" "Nova."
  chmod a-w "$TMPDIR_TEST/docs"
  capture sh "$S" generate --root "$TMPDIR_TEST"
  _ex=$_CAPTURED_EXIT
  chmod u+w "$TMPDIR_TEST/docs"
  if [ "$(id -u)" = 0 ]; then _error "root" "root ignora chmod a-w"; return 2; fi
  [ "$_ex" = 1 ] || _f "perm" "esperado exit 1, obtido $_ex" || return 1
  [ "$_c" = "$(_cksum_of "$TMPDIR_TEST/docs/README.md")" ] || _f "perm" "original alterado" || return 1
  _res=$(find "$TMPDIR_TEST/docs" -maxdepth 1 -name '.README.md.*' | wc -l | tr -d ' ')
  [ "$_res" = 0 ] || _f "perm" "temporario residual" || return 1
}

scenario_13_geracoes_concorrentes_nunca_misturam() {
  mktemp_test || return 2
  _fx_basic "$TMPDIR_TEST"
  mkdir -p "$TMPDIR_TEST/rootA" "$TMPDIR_TEST/rootB"
  # duas geracoes em paralelo no MESMO alvo, com fontes diferentes
  cp -R "$TMPDIR_TEST/docs" "$TMPDIR_TEST/plugins" "$TMPDIR_TEST/rootA/"
  cp -R "$TMPDIR_TEST/docs" "$TMPDIR_TEST/plugins" "$TMPDIR_TEST/rootB/"
  _fx_spec "$TMPDIR_TEST/rootB/docs/specs/extra" "So na B."
  sh "$S" generate --root "$TMPDIR_TEST/rootA" >/dev/null && cp "$TMPDIR_TEST/rootA/docs/README.md" "$TMPDIR_TEST/refA.md"
  sh "$S" generate --root "$TMPDIR_TEST/rootB" >/dev/null && cp "$TMPDIR_TEST/rootB/docs/README.md" "$TMPDIR_TEST/refB.md"
  rm -rf "$TMPDIR_TEST/target"; mkdir -p "$TMPDIR_TEST/target"
  _i=0
  while [ "$_i" -lt 5 ]; do
    rm -rf "$TMPDIR_TEST/t1" "$TMPDIR_TEST/t2"; mkdir -p "$TMPDIR_TEST/t1" "$TMPDIR_TEST/t2"
    cp -R "$TMPDIR_TEST/rootA/docs" "$TMPDIR_TEST/rootA/plugins" "$TMPDIR_TEST/t1/"; rm -f "$TMPDIR_TEST/t1/docs/README.md"
    cp -R "$TMPDIR_TEST/rootB/docs" "$TMPDIR_TEST/rootB/plugins" "$TMPDIR_TEST/t2/"; rm -f "$TMPDIR_TEST/t2/docs/README.md"
    # mesmo arquivo alvo via symlink de diretorio nao e permitido (FR-025): usa o mesmo root com fontes trocadas
    mkdir -p "$TMPDIR_TEST/shared"; rm -rf "$TMPDIR_TEST/shared/docs" "$TMPDIR_TEST/shared/plugins"
    cp -R "$TMPDIR_TEST/t1/docs" "$TMPDIR_TEST/t1/plugins" "$TMPDIR_TEST/shared/"
    ( sh "$S" generate --root "$TMPDIR_TEST/shared" >/dev/null 2>&1 ) &
    ( sh "$S" generate --root "$TMPDIR_TEST/shared" >/dev/null 2>&1 ) &
    wait
    cmp -s "$TMPDIR_TEST/shared/docs/README.md" "$TMPDIR_TEST/refA.md" \
      || { _f "conc" "arquivo final nao e uma saida completa"; return 1; }
    _res=$(find "$TMPDIR_TEST/shared/docs" -maxdepth 1 -name '.README.md.*' | wc -l | tr -d ' ')
    [ "$_res" = 0 ] || { _f "conc" "temporario residual"; return 1; }
    _i=$((_i + 1))
  done
}

# ---------- 3.1 / Cenario 15: symlinks e confinamento ----------

scenario_3_symlink_spec_nao_vaza_conteudo() {
  mktemp_test || return 2
  mkdir -p "$TMPDIR_TEST/fora" "$TMPDIR_TEST/root/docs/specs/f"
  printf '# SENTINELA_EXTERNO_123\n' > "$TMPDIR_TEST/fora/spec.md"
  ln -s "$TMPDIR_TEST/fora/spec.md" "$TMPDIR_TEST/root/docs/specs/f/spec.md"
  mkdir -p "$TMPDIR_TEST/root/docs/specs/linkdir"
  ln -s "$TMPDIR_TEST/fora" "$TMPDIR_TEST/root/docs/specs/pasta-symlink"
  _fx_skill "$TMPDIR_TEST/root" p sk "description: 'ok.'"
  printf -- '---\nname: sk\ndescription: SENTINELA_EXTERNO_123\n---\n' > "$TMPDIR_TEST/fora/SKILL.md"
  rm "$TMPDIR_TEST/root/plugins/p/skills/sk/SKILL.md"
  ln -s "$TMPDIR_TEST/fora/SKILL.md" "$TMPDIR_TEST/root/plugins/p/skills/sk/SKILL.md"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST/root" || return 1
  grep -q 'SENTINELA_EXTERNO_123' "$TMPDIR_TEST/root/docs/README.md" && { _f "symlink" "conteudo externo vazou"; return 1; }
  grep -q '^| f | sem spec |' "$TMPDIR_TEST/root/docs/README.md" || _f "symlink" "spec symlink deveria ser sem spec" || return 1
  grep -q 'pasta-symlink' "$TMPDIR_TEST/root/docs/README.md" && { _f "symlink" "pasta symlink percorrida"; return 1; }
  grep -q '^| \[sk\].* | p | nao documentado |' "$TMPDIR_TEST/root/docs/README.md" || _f "symlink" "SKILL.md symlink deveria ser nao documentado" || return 1
}

scenario_15_readme_symlink_recusado_alvo_intacto() {
  mktemp_test || return 2
  _fx_basic "$TMPDIR_TEST/root"
  mkdir -p "$TMPDIR_TEST/root/docs"
  printf 'alvo externo\n' > "$TMPDIR_TEST/externo.md"
  ln -s "$TMPDIR_TEST/externo.md" "$TMPDIR_TEST/root/docs/README.md"
  _c=$(_cksum_of "$TMPDIR_TEST/externo.md")
  assert_exit 1 sh "$S" generate --root "$TMPDIR_TEST/root" || return 1
  assert_stderr_contains "symlink" || return 1
  [ "$_c" = "$(_cksum_of "$TMPDIR_TEST/externo.md")" ] || _f "symlink" "alvo do link alterado" || return 1
  assert_exit 1 sh "$S" check --root "$TMPDIR_TEST/root" || return 1
}

scenario_15_docs_symlink_recusado() {
  mktemp_test || return 2
  mkdir -p "$TMPDIR_TEST/outro" "$TMPDIR_TEST/root"
  _fx_basic "$TMPDIR_TEST/outro"
  mv "$TMPDIR_TEST/outro/plugins" "$TMPDIR_TEST/root/plugins"
  ln -s "$TMPDIR_TEST/outro/docs" "$TMPDIR_TEST/root/docs"
  assert_exit 1 sh "$S" generate --root "$TMPDIR_TEST/root" || return 1
  [ ! -e "$TMPDIR_TEST/outro/docs/README.md" ] || _f "symlink" "escreveu atraves do link" || return 1
}

# ---------- Ordenacao e locale ----------

scenario_ordenacao_independe_de_locale_e_ordem_de_criacao() {
  mktemp_test || return 2
  for _n in zeta Alpha beta _under 10-x 9-y; do _fx_spec "$TMPDIR_TEST/a/docs/specs/$_n" "T $_n."; done
  for _n in 9-y 10-x _under beta Alpha zeta; do _fx_spec "$TMPDIR_TEST/b/docs/specs/$_n" "T $_n."; done
  mkdir -p "$TMPDIR_TEST/a/docs" "$TMPDIR_TEST/b/docs"
  LC_ALL=pt_BR.UTF-8 sh "$S" generate --root "$TMPDIR_TEST/a" >/dev/null || return 1
  sh "$S" generate --root "$TMPDIR_TEST/b" >/dev/null || return 1
  cmp -s "$TMPDIR_TEST/a/docs/README.md" "$TMPDIR_TEST/b/docs/README.md" || _f "ordem" "saidas divergem" || return 1
  _first=$(awk '/^## Active features/ { f = 1 } f && /^\| / { n++; if (n == 2) { print $2; exit } }' "$TMPDIR_TEST/a/docs/README.md")
  [ "$_first" = "10-x" ] || _f "ordem" "bytewise esperado 10-x primeiro, obtido $_first" || return 1
}

scenario_nome_com_espaco_gera_link_percent_encoded() {
  mktemp_test || return 2
  _fx_spec "$TMPDIR_TEST/docs/specs/minha feat" "Com espaco."
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  grep -q '](specs/minha%20feat/spec.md)' "$TMPDIR_TEST/docs/README.md" || _f "enc" "percent-encoding ausente" || return 1
}

# ---------- Documentos do projeto (regiao guide) ----------

scenario_guide_lista_documentos_do_projeto() {
  mktemp_test || return 2
  _fx_basic "$TMPDIR_TEST"
  _dd="$TMPDIR_TEST/docs"
  mkdir -p "$_dd/deployment" "$_dd/_privado" "$_dd/specs/alpha/contracts"
  printf '# Roadmap X\n' > "$_dd/roadmap.md"
  printf '# Briefing X\n' > "$_dd/briefing.md"
  printf '# Constitution X\n' > "$_dd/constitution.md"
  printf -- '---\ntitle: fm\n---\n\n# Politica X\n' > "$_dd/api-policy.md"
  printf '# Runbook X\n' > "$_dd/deployment/runbook.md"
  printf '# Nao listar\n' > "$_dd/_privado/x.md"
  printf '# Contrato de spec\n' > "$_dd/specs/alpha/contracts/c.md"
  printf '# Projeto X\n' > "$TMPDIR_TEST/README.md"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  _o="$_dd/README.md"
  grep -q '^## Project documents$' "$_o" || _f "guide" "heading" || return 1
  grep -q '^| \[Project documents\](#project-documents) | 6 |$' "$_o" || _f "guide" "contagem no summary" || return 1
  grep -q '^| \[README.md (repository root)\](../README.md) | Projeto X |$' "$_o" || _f "guide" "README da raiz" || return 1
  grep -q '^| \[api-policy.md\](api-policy.md) | Politica X |$' "$_o" || _f "guide" "titulo depois do frontmatter" || return 1
  grep -q '^| \[deployment/runbook.md\](deployment/runbook.md) | Runbook X |$' "$_o" || _f "guide" "runbook em subpasta" || return 1
  grep -q 'Nao listar\|Contrato de spec' "$_o" && { _f "guide" "pasta _ ou specs listada"; return 1; }
  _ord=$(grep -o '^| \[[a-z-]*\.md\]' "$_o" | head -4 | tr -d '|[] ' | tr '\n' ' ')
  [ "$_ord" = "briefing.md constitution.md roadmap.md api-policy.md " ] || _f "guide" "ordem: $_ord" || return 1
  _links_resolve "$_o" || _f "guide" "link quebrado" || return 1
}

scenario_guide_inserida_em_readme_antigo_sem_a_regiao() {
  mktemp_test || return 2
  _fx_basic "$TMPDIR_TEST"
  printf '# Briefing X\n' > "$TMPDIR_TEST/docs/briefing.md"
  printf '# Meu indice\n\n<!-- cstk-index:begin summary -->\n<!-- cstk-index:end summary -->\n\nTexto manual.\n\n<!-- cstk-index:begin features -->\n<!-- cstk-index:end features -->\n\n<!-- cstk-index:begin catalog -->\n<!-- cstk-index:end catalog -->\n' > "$TMPDIR_TEST/docs/README.md"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  _o="$TMPDIR_TEST/docs/README.md"
  [ "$(grep -c '^<!-- cstk-index:begin guide -->$' "$_o")" = 1 ] || _f "guide" "regiao guide ausente ou duplicada" || return 1
  _es=$(grep -n '^<!-- cstk-index:end summary -->$' "$_o" | cut -d: -f1)
  _bg=$(grep -n '^<!-- cstk-index:begin guide -->$' "$_o" | cut -d: -f1)
  _tm=$(grep -n '^Texto manual\.$' "$_o" | cut -d: -f1)
  [ "$_es" -lt "$_bg" ] && [ "$_bg" -lt "$_tm" ] || _f "guide" "guide fora de lugar (end summary=$_es guide=$_bg manual=$_tm)" || return 1
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  assert_stdout_contains "status=unchanged" || return 1
}

# ---------- Layout / renderizacao ----------

scenario_layout_summary_features_catalog_e_colunas() {
  mktemp_test || return 2
  _fx_basic "$TMPDIR_TEST"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  _o="$TMPDIR_TEST/docs/README.md"
  head -n 1 "$_o" | grep -q '^# Documentation index$' || _f "layout" "cabecalho" || return 1
  for _r in summary guide features catalog; do
    grep -q "^<!-- cstk-index:begin $_r -->\$" "$_o" && grep -q "^<!-- cstk-index:end $_r -->\$" "$_o" \
      || _f "layout" "marcadores de $_r" || return 1
  done
  for _h in 'Active features' 'Archived features' 'Living capabilities' 'Skills' 'Commands' 'Agents'; do
    grep -q "^## $_h\$" "$_o" || _f "layout" "heading $_h" || return 1
  done
  grep -q '^| Feature | Archived on | Summary | Tasks | Artifacts |$' "$_o" || _f "layout" "colunas Archived" || return 1
  grep -q '^| \[Active features\](#active-features) | 2 |$' "$_o" || _f "layout" "summary Active" || return 1
  _cols_uniform "$_o" || _f "layout" "colunas divergentes" || return 1
  _links_resolve "$_o" || _f "links" "link quebrado" || return 1
}

scenario_validador_de_renderizacao_zero_erro() {
  mktemp_test || return 2
  _v="$REPO_ROOT/plugins/cstk/skills/validate-docs-rendered/scripts/validate.sh"
  [ -f "$_v" ] || { _error "validate" "validate.sh ausente"; return 2; }
  _fx_basic "$TMPDIR_TEST"
  _fx_skill "$TMPDIR_TEST" p hostil "description: 'a | b [x](http://e.example) \`c\` <b>.'"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  capture sh "$_v" "$TMPDIR_TEST/docs/README.md"
  case "$_CAPTURED_STDOUT" in *"| ERRO       | 0 |"*) : ;; *) _f "validate" "ERRO != 0"; return 1 ;; esac
}

# ---------- Cenario 16 / 5.5: filtro de segredos ----------

scenario_16_segredo_sintetico_nao_chega_ao_documento() {
  mktemp_test || return 2
  _sec='SYNTHETICTESTVALUE0123456789ABCDEF'
  _fx_spec "$TMPDIR_TEST/docs/specs/s" "Resumo com token: $_sec no meio."
  _fx_skill "$TMPDIR_TEST" p sk "description: 'Descricao com password: ${_sec}XYZ aqui.'"
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST" || return 1
  grep -q "$_sec" "$TMPDIR_TEST/docs/README.md" && { _f "segredo" "valor sintetico no documento"; return 1; }
  grep -q 'REDACTED' "$TMPDIR_TEST/docs/README.md" || _f "segredo" "sem marcador do filtro" || return 1
}

scenario_16_filtro_ausente_recusa_sem_escrever() {
  mktemp_test || return 2
  _fx_basic "$TMPDIR_TEST"
  CSTK_INDEX_SECRETS_FILTER="$TMPDIR_TEST/nao-existe.sh" capture sh "$S" generate --root "$TMPDIR_TEST"
  [ "$_CAPTURED_EXIT" = 1 ] || _f "filtro" "esperado exit 1, obtido $_CAPTURED_EXIT" || return 1
  case "$_CAPTURED_STDERR" in *"filtro de segredos"*) : ;; *) _f "filtro" "mensagem ausente"; return 1 ;; esac
  [ ! -e "$TMPDIR_TEST/docs/README.md" ] || _f "filtro" "escreveu sem filtrar" || return 1
}

scenario_16_filtro_que_falha_recusa() {
  mktemp_test || return 2
  _fx_basic "$TMPDIR_TEST"
  printf '#!/bin/sh\nexit 3\n' > "$TMPDIR_TEST/ruim.sh"
  CSTK_INDEX_SECRETS_FILTER="$TMPDIR_TEST/ruim.sh" capture sh "$S" generate --root "$TMPDIR_TEST"
  [ "$_CAPTURED_EXIT" = 1 ] || _f "filtro" "esperado exit 1, obtido $_CAPTURED_EXIT" || return 1
  [ ! -e "$TMPDIR_TEST/docs/README.md" ] || _f "filtro" "escreveu com filtro falho" || return 1
}

# ---------- 4.5: rastreabilidade e tempo contra copia do portfolio real ----------

scenario_4_5_rastreabilidade_contra_copia_do_portfolio_real() {
  mktemp_test || return 2
  [ -d "$REPO_ROOT/docs/specs" ] && [ -d "$REPO_ROOT/plugins" ] || { _error "repo" "docs/specs ou plugins ausente"; return 2; }
  mkdir -p "$TMPDIR_TEST/copia"
  ( cd "$REPO_ROOT" && tar cf - --exclude node_modules --exclude docs/README.md docs/specs plugins ) | ( cd "$TMPDIR_TEST/copia" && tar xf - ) \
    || { _error "copia" "tar falhou"; return 2; }
  _t0=$(date +%s)
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST/copia" || return 1
  _t1=$(date +%s)
  _el=$((_t1 - _t0))
  [ "$_el" -le 10 ] || _f "tempo" "geracao levou ${_el}s (> 10s, SC-007)" || return 1
  _o="$TMPDIR_TEST/copia/docs/README.md"
  _c="$TMPDIR_TEST/copia"
  _act=$(find "$_c/docs/specs" -mindepth 1 -maxdepth 1 -type d ! -name _archived ! -name current ! -name '.*' | wc -l | tr -d ' ')
  _arc=$(find "$_c/docs/specs/_archived" -mindepth 1 -maxdepth 1 -type d ! -name '.*' | wc -l | tr -d ' ')
  _liv=$(find "$_c/docs/specs/current" -mindepth 1 -maxdepth 1 -type f -name '*.md' | wc -l | tr -d ' ')
  _sk=$(find "$_c/plugins" -path '*/skills/*/SKILL.md' | wc -l | tr -d ' ')
  _cm=$(find "$_c/plugins" -path '*/commands/*.md' | wc -l | tr -d ' ')
  _ag=$(find "$_c/plugins" -path '*/agents/*.md' | wc -l | tr -d ' ')
  assert_stdout_contains "active=$_act archived=$_arc living=$_liv skills=$_sk commands=$_cm agents=$_ag" || return 1
  _links_resolve "$_o" || _f "links" "link quebrado no portfolio real" || return 1
  _cols_uniform "$_o" || _f "colunas" "tabela com colunas divergentes" || return 1
  # rastreabilidade: nome e prefixo da descricao de cada skill existem no arquivo de origem
  grep -o '^| \[[^]]*\](\.\./plugins/[^)]*/SKILL\.md)' "$_o" | while IFS= read -r _row; do
    _nm=$(printf '%s' "$_row" | sed 's/^| \[\([^]]*\)\].*/\1/')
    _src=$(printf '%s' "$_row" | sed 's/.*(\.\.\/\(.*\))$/\1/')
    [ -f "$_c/$_src" ] || { printf 'origem inexistente: %s\n' "$_src"; exit 1; }
    grep -q "^name: *['\"]\{0,1\}$_nm" "$_c/$_src" || { printf 'nome sem fonte: %s em %s\n' "$_nm" "$_src"; exit 1; }
  done || { _f "rastreabilidade" "item de catalogo sem fonte"; return 1; }
  # 4.5.3: o prefixo (40 chars) de cada descricao/resumo existe, normalizado, no arquivo de origem
  _unesc() { sed 's/&#124;/|/g; s/&#91;/[/g; s/&#93;/]/g; s/&#96;/`/g; s/&lt;/</g; s/&gt;/>/g; s/&amp;/\&/g'; }
  _norm_file() { tr '\n\t' '  ' < "$1" | tr -s ' ' | sed "s/''/'/g"; }
  grep '^| \[[^]]*\](\.\./plugins/' "$_o" | while IFS= read -r _row; do
    _src=$(printf '%s' "$_row" | sed 's/^| \[[^]]*\](\.\.\/\([^)]*\)).*/\1/')
    _desc=$(printf '%s' "$_row" | awk -F' [|] ' '{ print $3 }' | sed 's/ |$//')
    [ "$_desc" = "nao documentado" ] && continue
    _pre=$(printf '%s' "$_desc" | _unesc | sed 's/\.\.\.$//' | cut -c1-40)
    _norm_file "$_c/$_src" | grep -qF -e "$_pre" || { printf 'descricao sem fonte: %s (%s)\n' "$_pre" "$_src"; exit 1; }
  done || { _f "rastreabilidade" "descricao de catalogo sem fonte"; return 1; }
  # FR-023 (4.5.5): 0 ERRO no validador de renderizacao do toolkit
  _v="$REPO_ROOT/plugins/cstk/skills/validate-docs-rendered/scripts/validate.sh"
  capture sh "$_v" "$_o"
  case "$_CAPTURED_STDOUT" in *"| ERRO       | 0 |"*) : ;; *) _f "validate" "ERRO != 0 no portfolio real"; return 1 ;; esac
  assert_exit 0 sh "$S" generate --root "$TMPDIR_TEST/copia" || return 1
  assert_stdout_contains "status=unchanged" || return 1
}

# ---------- 7.1.4 / 5.4.3 / 5.5: SKILL.md ----------

scenario_skill_md_frontmatter_gotchas_e_flags_existentes() {
  _k="$REPO_ROOT/plugins/cstk/skills/cstk-index/SKILL.md"
  [ -f "$_k" ] || { _error "skill" "SKILL.md ausente"; return 2; }
  [ "$(sed -n 1p "$_k")" = "---" ] || _f "frontmatter" "nao abre com ---" || return 1
  _end=$(awk 'NR > 1 && /^---$/ { print NR; exit }' "$_k")
  [ -n "$_end" ] || _f "frontmatter" "nao fecha com ---" || return 1
  _fm=$(sed -n "2,$((_end - 1))p" "$_k")
  printf '%s\n' "$_fm" | grep -q '^name: cstk-index$' || _f "frontmatter" "name" || return 1
  printf '%s\n' "$_fm" | grep -q '^description: ' || _f "frontmatter" "description" || return 1
  printf '%s\n' "$_fm" | grep -q 'Skip for' || _f "frontmatter" "clausula Skip" || return 1
  printf '%s\n' "$_fm" | grep -q '^argument-hint: ' || _f "frontmatter" "argument-hint" || return 1
  printf '%s\n' "$_fm" | grep -q '^allowed-tools:' || _f "frontmatter" "allowed-tools" || return 1
  grep -q '^## Gotchas$' "$_k" || _f "gotchas" "secao ## Gotchas ausente" || return 1
  [ "$(wc -l < "$_k")" -le 200 ] || _f "tamanho" "SKILL.md acima de 200 linhas" || return 1
  # todo flag citado existe no script
  for _flag in --root --quiet; do
    grep -q -- "$_flag" "$_k" && { grep -q -- "$_flag" "$S" || _f "flag" "$_flag citado e ausente no script" || return 1; }
  done
  [ -f "$REPO_ROOT/plugins/cstk/skills/cstk-index/scripts/cstk-index.sh" ] || _f "script" "scripts/cstk-index.sh ausente" || return 1
  # dependencia do filtro de segredos declarada (5.5.3) e ausencia do Gotcha de Clarifications (dec-027)
  grep -q 'secrets-filter.sh scrub' "$_k" || _f "dep" "dependencia do filtro nao declarada" || return 1
  grep -q 'Clarifications' "$_k" && { _f "dec-027" "SKILL.md cita Clarifications (qualidade reduzida recusada)"; return 1; }
  return 0
}

run_all_scenarios "$0"
