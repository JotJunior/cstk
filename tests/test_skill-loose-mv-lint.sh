#!/bin/sh
# test_skill-loose-mv-lint.sh — LINT DE CLASSE: nenhum SKILL.md, reference
# de skill, command ou agent pode mandar o Claude rodar `mv` direto, num
# bloco de comando. Mover arquivo e trabalho de script.
#
# Ref: issue #284
#
# POR QUE
# -------
# O Claude Code 2.1.340 mudou o modo accept edits: ele pede confirmacao
# antes de TODO `mv` que o Claude rode pela ferramenta Bash, e em execucao
# headless, em background ou agendada o `mv` so roda com uma regra de
# permissao como `Bash(mv *)`. A skill `presentation` promovia o inventario
# com um `mv` na prosa (ETAPA 6); barrado, o render seguia com o inventario
# antigo. O `mv` dentro de um script roda como parte do processo do script
# e nao passa por essa checagem, por isso a promocao foi para
# `scan-project-docs.sh promote`.
#
# Corrigir so aquela linha seria whack-a-mole: este lint falha para QUALQUER
# `mv` novo em bloco de comando, inclusive em arquivos que ainda nao existem.
#
# Escopo do detector: linhas DENTRO de blocos cercados (``` ou ~~~), com o
# `mv` em posicao de comando (inicio de linha ou apos ; & | ( { $( then do
# else xargs -exec, com sudo/command/exec opcionais). Linha de comentario
# (`#`) nao conta; `git mv` nao conta (e o git, nao o `mv`). Prosa fora de
# bloco (ex.: "mktemp+mv atomico" no converge) nao e instrucao de comando.
#
# LIMITE HONESTO: isto verifica o TEXTO. Se o accept edits barra ou nao um
# comando so se mede rodando a skill em `claude -p` (fora do gate).

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")" && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"

. "$TESTS_ROOT/lib/harness.sh"

PLUGINS_DIR="$REPO_ROOT/plugins"

# _lint_corpus -> um caminho por linha: o que o Claude le como instrucao.
_lint_corpus() {
  for _f in "$PLUGINS_DIR"/*/skills/*/SKILL.md \
            "$PLUGINS_DIR"/*/skills/*/references/*.md \
            "$PLUGINS_DIR"/*/commands/*.md \
            "$PLUGINS_DIR"/*/agents/*.md; do
    [ -f "$_f" ] && printf '%s\n' "$_f"
  done
}

# _lint_loose_mv FILE -> "FILE:LINHA: texto" de cada `mv` em bloco de comando.
_lint_loose_mv() {
  awk -v F="$1" '
    /^[[:space:]]*(```|~~~)/ { infence = !infence; next }
    infence {
      t = $0
      sub(/^[[:space:]]+/, "", t)
      if (substr(t, 1, 1) == "#") next
      if ($0 ~ /(^|[;&|({]|\$\()[[:space:]]*((sudo|command|exec)[[:space:]]+)?mv[[:space:]]/ \
          || $0 ~ /(then|do|else|xargs|-exec)[[:space:]]+mv[[:space:]]/)
        print F ":" NR ": " t
    }
  ' "$1"
}

# ==== O corpus existe (guarda contra varredura vazia) ====
#
# Sem este cenario, mudar o layout de plugins/ faria o lint passar
# vacuamente (nada a checar = tudo OK).

scenario_corpus_nao_vazio() {
  [ -d "$PLUGINS_DIR" ] || { _error "diretorio ausente" "$PLUGINS_DIR"; return 2; }
  _n=$(_lint_corpus | wc -l | tr -d ' ')
  [ "$_n" -ge 20 ] || { _fail "esperado >=20 arquivos no corpus" "encontrado $_n"; return 1; }
  _lint_corpus | grep -q '/skills/presentation/SKILL.md$' \
    || { _fail "corpus sem a skill presentation" "varredura nao chega as skills"; return 1; }
}

# ==== Nenhum mv solto no corpus ====

scenario_nenhum_mv_em_bloco_de_comando() {
  mktemp_test || return 2
  _lint_corpus | while IFS= read -r _f; do
    _lint_loose_mv "$_f"
  done > "$TMPDIR_TEST/viol.txt"
  [ ! -s "$TMPDIR_TEST/viol.txt" ] || {
    _fail "mv solto em bloco de comando" "$(sed "s|$REPO_ROOT/||" "$TMPDIR_TEST/viol.txt")
  -> mova o arquivo dentro de um script da skill (ex.: scan-project-docs.sh
     promote). O accept edits do Claude Code 2.1.340+ confirma cada mv e o
     barra em execucao headless sem regra Bash(mv *)."
    return 1; }
}

# ==== A promocao do inventario da presentation passa pelo script ====
#
# Redundante com o cenario acima por desenho: segura o arquivo que
# reproduziu o problema mesmo se alguem afrouxar o detector.

scenario_presentation_promove_pelo_script() {
  _f="$PLUGINS_DIR/cstk/skills/presentation/SKILL.md"
  [ -f "$_f" ] || { _error "arquivo ausente" "$_f"; return 2; }
  grep -q 'scan-project-docs.sh" promote --new "$OUT/inventory.new.tsv" --to "$OUT/inventory.tsv"' "$_f" \
    || { _fail "ETAPA 6 sem promote" "a skill deve promover o inventario via scan-project-docs.sh promote"; return 1; }
  if grep -q 'mv "$OUT/inventory.new.tsv"' "$_f"; then
    _fail "mv do inventario voltou" "$_f"; return 1
  fi
}

# ==== O detector acusa de fato (auto-teste) ====
#
# Um lint que nunca falha e indistinguivel de um lint quebrado.

scenario_detector_acusa_mv_em_bloco() {
  mktemp_test || return 2
  _fake="$TMPDIR_TEST/fake-skill.md"
  cat > "$_fake" <<'FAKE'
## Passo

```sh
mv "$OUT/a.tsv" "$OUT/b.tsv"   # promove
sh build.sh && mv out.html final.html
if [ -f x ]; then mv x y; fi
```
FAKE
  _n=$(_lint_loose_mv "$_fake" | wc -l | tr -d ' ')
  [ "$_n" = 3 ] || { _fail "detector deveria acusar 3 linhas" "acusou $_n: $(_lint_loose_mv "$_fake")"; return 1; }
}

scenario_detector_ignora_prosa_comentario_e_git_mv() {
  mktemp_test || return 2
  _fake="$TMPDIR_TEST/fake-ok.md"
  cat > "$_fake" <<'FAKE'
A escrita passa por `converge-tasks.sh append-phase` (mktemp+mv atomico).

mv a b

```sh
# o script faz mktemp + mv internamente
git mv old new
sh "$S/scan-project-docs.sh" promote --new n --to o
echo "remove o mv antigo"
```
FAKE
  _out=$(_lint_loose_mv "$_fake")
  [ -z "$_out" ] || { _fail "detector acusou falso positivo" "$_out"; return 1; }
}

run_all_scenarios
