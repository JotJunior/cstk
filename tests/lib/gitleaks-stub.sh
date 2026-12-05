# gitleaks-stub.sh — gitleaks falso e deterministico para os testes do gate
# de segredos no commit (commit-secrets-scan.sh, hook PreToolUse e
# commit-mode.sh stage-derived). Sourceable; nao e um teste.
#
# O CI nao tem gitleaks instalado, e o binario real mudaria de regra entre
# versoes. O stub implementa so o contrato que commit-secrets-scan.sh usa
# (medido no gitleaks 8.30.1): `git --pre-commit [--staged] ... --exit-code N
# --report-path P <raiz>`, relatorio JSON com RuleID/File/StartLine, exit N
# com achado, 0 sem achado, 1 em erro.
#
# Achado = linha ADICIONADA no diff contendo o marcador STUB_SECRET (regra
# `stub-secret`). `gitleaks:allow` na linha suprime o achado, a menos que
# --ignore-gitleaks-allow tenha sido passado (como no binario real).
#
# Arquivos de controle no diretorio do stub:
#   argv.log   uma linha por invocacao, com os argumentos recebidos
#   mode       `error`    -> stderr + exit 1, sem relatorio
#              `deadline` -> "context deadline exceeded" em stderr + exit 1
#              `garbage`  -> relatorio que nao e JSON + exit de achado
#              `empty`    -> relatorio `[]` + exit de achado
#
# Uso:
#   GITLEAKS_STUB=$(make_gitleaks_stub "$TMPDIR_TEST/stub")
#   CSTK_GITLEAKS_BIN="$GITLEAKS_STUB" <comando sob teste>

# make_gitleaks_stub DIR -> cria DIR/gitleaks e imprime o caminho.
make_gitleaks_stub() {
  mkdir -p "$1"
  cat > "$1/gitleaks" <<'STUB'
#!/bin/sh
_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
printf '%s\n' "$*" >> "$_dir/argv.log"
_staged=0
_ign=0
_rep=""
_code=1
_root=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --staged) _staged=1 ;;
    --ignore-gitleaks-allow) _ign=1 ;;
    --exit-code) _code=$2; shift ;;
    --report-path) _rep=$2; shift ;;
    --timeout|--report-format|--log-level) shift ;;
  esac
  _root=$1
  shift
done
_mode=$(cat "$_dir/mode" 2>/dev/null) || _mode=""
case "$_mode" in
  error) echo "stub: erro simulado" >&2; exit 1 ;;
  deadline) echo 'ERR failed to scan Git repository error="context deadline exceeded"' >&2; printf '[]' > "$_rep"; exit 1 ;;
  garbage) printf 'isto nao e json' > "$_rep"; exit "$_code" ;;
  empty) printf '[]' > "$_rep"; exit "$_code" ;;
esac
if [ "$_staged" = 1 ]; then
  _diff=$(git -C "$_root" diff --staged -U0 --no-ext-diff 2>/dev/null)
else
  _diff=$(git -C "$_root" diff -U0 --no-ext-diff 2>/dev/null)
fi
_body=$(printf '%s\n' "$_diff" | awk -v ign="$_ign" '
  /^\+\+\+ b\// { f = substr($0, 7); next }
  /^\+/ && /STUB_SECRET/ {
    if (!ign && /gitleaks:allow/) next
    n++
    printf "%s{\"RuleID\":\"stub-secret\",\"File\":\"%s\",\"StartLine\":%d}", (n > 1 ? "," : ""), f, n
  }')
printf '[%s]' "$_body" > "$_rep"
[ -n "$_body" ] || exit 0
exit "$_code"
STUB
  chmod +x "$1/gitleaks"
  printf '%s' "$1/gitleaks"
}
