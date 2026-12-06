#!/bin/sh
# test_skill-background-frontmatter.sh — trava `background: false` no
# frontmatter das skills que conversam com o operador (issue #268).
#
# Claude Code 2.1.337 ganhou "Run in background" para uma skill em execucao
# (Desktop, cloud e Remote Control); `background: false` no frontmatter
# mantem a skill na conversa. Uma skill que pergunta ao operador em segundo
# plano fica parada esperando uma resposta que ele nao ve.
#
# Interativas (marcadas): clarify, briefing, constitution, cstk-init.
# Fora, por decisao registrada na issue #268: create-tasks (nao pergunta ao
# operador) e e2e-integration-flow (so pergunta quando falta o argumento; o
# grosso e escrever e rodar testes, que se beneficia do segundo plano).
#
# Natureza: assert TEXTUAL no frontmatter. Registrado como interno em
# tests/run.sh::_is_internal_test.

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")" && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"

. "$TESTS_ROOT/lib/harness.sh"

INTERACTIVE="clarify briefing constitution cstk-init"

# _frontmatter FILE -> linhas entre o 1o e o 2o `---`.
_frontmatter() {
  awk 'NR == 1 && $0 == "---" { on = 1; next } on && $0 == "---" { exit } on { print }' "$1"
}

scenario_skills_interativas_declaram_background_false() {
  for _s in $INTERACTIVE; do
    _f="$REPO_ROOT/plugins/cstk/skills/$_s/SKILL.md"
    [ -f "$_f" ] || { _error "skill ausente" "$_f"; return 2; }
    _n=$(_frontmatter "$_f" | grep -c '^background: false$')
    [ "$_n" = 1 ] || { _fail "$_s" "esperado 1 linha 'background: false' no frontmatter, obtido $_n"; return 1; }
  done
}

# O campo so pode viver no frontmatter: no corpo ele seria texto, sem efeito.
scenario_campo_fora_do_corpo() {
  for _s in $INTERACTIVE; do
    _f="$REPO_ROOT/plugins/cstk/skills/$_s/SKILL.md"
    _total=$(grep -c '^background:' "$_f")
    [ "$_total" = 1 ] || { _fail "$_s" "esperado 1 'background:' no arquivo, obtido $_total"; return 1; }
  done
}

# Skills que rodam sozinhas nao declaram o campo (default true = podem ir
# para segundo plano).
scenario_skills_autonomas_sem_background_false() {
  for _s in analyze converge review-task create-tasks e2e-integration-flow; do
    _f="$REPO_ROOT/plugins/cstk/skills/$_s/SKILL.md"
    [ -f "$_f" ] || { _error "skill ausente" "$_f"; return 2; }
    if _frontmatter "$_f" | grep -q '^background: false$'; then
      _fail "$_s" "skill autonoma marcada com background: false"; return 1
    fi
  done
}

run_all_scenarios
