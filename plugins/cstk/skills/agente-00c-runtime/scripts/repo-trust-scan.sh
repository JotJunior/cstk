#!/bin/sh
# repo-trust-scan.sh — varredura de sinais de repositorio adulterado antes de
# executar codigo do proprio projeto (issue #257, campanha PolinRider).
#
# Tripwire, nao sandbox: procura sinais de ALTA confianca de que o
# repositorio carrega um loader plantado, para que uma execucao autonoma 00c
# pare e peca revisao humana antes de rodar `pytest`, `npm test`, `make`...
# Sinais heuristicos de baixa confianca viram so aviso (severidade medium) e
# nunca bloqueiam.
#
# Sinais (severidade):
#   vscode-autorun      high   .vscode/tasks.json ou *.code-workspace com
#                              "runOn": "folderOpen" (tarefa que roda ao
#                              abrir a pasta no editor)
#   fake-font           high   .woff/.woff2/.ttf/.otf cujo cabecalho nao e
#                              de fonte (ponteiro git-lfs e arquivo vazio
#                              sao ignorados)
#   obfuscated-loader   high   conftest.py/setup.py/__init__.py ou arquivo
#                              de configuracao JS (*.config.{js,cjs,mjs,ts},
#                              .*rc.{js,cjs}) com primitiva de execucao
#                              dinamica (exec/eval/compile/marshal.loads/
#                              new Function) E payload codificado (bloco
#                              base64 >= 200 chars, fromCharCode, >= 40
#                              escapes \xNN seguidos)
#   hidden-code         high   mesmos arquivos com codigo depois de >= 150
#                              espacos/tabs na mesma linha (payload empurrado
#                              para fora da tela)
#   install-script      medium package.json com scripts preinstall/install/
#                              postinstall
#   loader-network      medium conftest.py/setup.py importando cliente de
#                              rede (urllib.request, requests, socket,
#                              http.client)
#
# Arquivos varridos: `git ls-files --cached --others --exclude-standard`
# quando a raiz e um work tree git (rapido e ignora node_modules/.venv
# ignorados); fora de git, `find` podando node_modules, .git, .venv, venv,
# vendor, dist, build, target. Limitacao: nome de arquivo que o git imprime
# entre aspas (quebra de linha, aspas, barra invertida) nao e varrido.
#
# Bypass auditado (por sinal e caminho): <root>/.claude/repo-trust-allow,
# uma entrada por linha no formato `<sinal|*> <glob-de-caminho>` (caminho
# relativo a raiz; `#` inicia comentario). O arquivo e IGNORADO quando esta
# versionado no git — um commit adulterado nao pode trazer o proprio bypass.
# Achado liberado pelo allowlist sai como linha `allowed` (auditavel).
#
# Subcomandos:
#   repo-trust-scan.sh scan --root DIR [--allow-file FILE]
#       Lista todos os achados (high, medium, allowed) em TSV no stdout:
#       <severidade>\t<sinal>\t<caminho>\t<detalhe>
#       Exit 0 sem achado high nao liberado; 1 com achado high.
#
#   repo-trust-scan.sh check --command CMD --root DIR [--allow-file FILE]
#       Usado pelo pretooluse-bash-guard.sh durante execucao 00c ativa. So
#       varre quando CMD executa codigo do projeto (pytest, tox, nox, make,
#       jest/vitest/mocha/tsx/ts-node, npm/npx/pnpm/yarn/bun/node/deno, go,
#       cargo, pip, uv, poetry, pdm, hatch, python); demais comandos saem 0 sem ler disco. Achado high
#       nao liberado => exit 1 + motivo em stderr no formato do bash-guard
#       (`categoria=repo-trust-<sinal>`). Achados liberados saem no stdout
#       (linhas `allowed`) para o hook registrar no enforcement-log.
#
# Exit codes:
#   0 OK (ou comando que nao executa codigo do projeto)
#   1 achado high nao liberado
#   2 uso incorreto
#   3 falha do mecanismo (raiz inexistente/ilegivel)
#
# POSIX sh + grep -E + od. jq opcional (so para ler package.json).

set -eu

_RTS_NAME="repo-trust-scan"

_rts_die_usage() { printf '%s: %s\n' "$_RTS_NAME" "$1" >&2; exit 2; }
_rts_die_mech() { printf '%s: falha do mecanismo: %s\n' "$_RTS_NAME" "$1" >&2; exit 3; }

# Ferramentas cujo comando executa codigo do projeto (hooks de teste,
# lifecycle scripts, setup.py, conftest.py, __init__.py, configs JS).
_RTS_TOOLS='pytest|py\.test|tox|nox|jest|vitest|mocha|tsx|ts-node|make|gmake|npm|npx|pnpm|yarn|bun|node|deno|go|cargo|pip|pip3|uv|uvx|poetry|pdm|hatch|python[0-9.]*'

# ---------- Gatilho ----------

# _rts_is_trigger CMD -> 0 se algum segmento do comando comeca com uma
# ferramenta de _RTS_TOOLS (aceitando VAR=val, caminho relativo/absoluto
# ao binario e wrapper de container `docker [compose] exec|run ...`).
# Aspas e `sh -c`/`$(`/`(` sao desmontados antes do split para que
# `sh -c 'pytest'` e `(cd x && pytest)` tambem disparem.
_rts_is_trigger() {
  printf '%s' "$1" \
    | sed -E \
        -e 's#[$<>]\(# ; #g' \
        -e 's#(^|[[:space:];|&(])(sh|bash|zsh|dash|ksh)([[:space:]]+-[A-Za-z]+)*[[:space:]]+-[A-Za-z]*c[A-Za-z]*([[:space:]]|$)#\1 ; #g' \
    | tr "'\"()" '    ' \
    | tr ';|&' '\n\n\n' \
    | grep -E "^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*([^[:space:]]*/)?(${_RTS_TOOLS})([[:space:]]|$)|^[[:space:]]*docker([[:space:]]+compose|-compose)?[[:space:]]+(exec|run)[[:space:]].*[[:space:]]([^[:space:]]*/)?(${_RTS_TOOLS})([[:space:]]|$)" \
      >/dev/null 2>&1
}

# ---------- Enumeracao de arquivos ----------

# _rts_list_files ROOT -> caminhos relativos a ROOT, um por linha.
_rts_list_files() {
  if git -C "$1" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git -C "$1" -c core.quotePath=false ls-files --cached --others --exclude-standard 2>/dev/null \
      | grep -v '^"' || :
  else
    (cd "$1" && find . \
      \( -name node_modules -o -name .git -o -name .venv -o -name venv \
         -o -name vendor -o -name dist -o -name build -o -name target \) -prune \
      -o -type f -print 2>/dev/null) | sed 's#^\./##'
  fi
}

# ---------- Allowlist ----------

# _rts_load_allow FILE ROOT -> imprime entradas validas "<sinal> <glob>".
# Arquivo versionado no git e ignorado (aviso em stderr).
_rts_load_allow() {
  _la_file=$1
  _la_root=$2
  [ -n "$_la_file" ] && [ -f "$_la_file" ] || return 0
  if git -C "$_la_root" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
     && git -C "$_la_root" ls-files --error-unmatch -- "$_la_file" >/dev/null 2>&1; then
    printf '%s: aviso - %s esta versionado no git e foi IGNORADO (o bypass precisa ficar fora do repositorio; adicione-o ao .gitignore)\n' \
      "$_RTS_NAME" "$_la_file" >&2
    return 0
  fi
  sed -e 's/#.*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "$_la_file" 2>/dev/null \
    | awk 'NF == 2 { print $1 " " $2 }'
}

# _rts_is_allowed SIGNAL PATH -> 0 se alguma entrada do allowlist cobre.
_rts_is_allowed() {
  [ -n "$_RTS_ALLOW" ] || return 1
  _ia_sig=$1
  _ia_path=$2
  _ia_old_ifs=$IFS
  IFS='
'
  for _ia_line in $_RTS_ALLOW; do
    _ia_esig=${_ia_line%% *}
    _ia_glob=${_ia_line#* }
    if [ "$_ia_esig" = "*" ] || [ "$_ia_esig" = "$_ia_sig" ]; then
      # shellcheck disable=SC2254 # glob do allowlist e intencional
      case "$_ia_path" in
        $_ia_glob) IFS=$_ia_old_ifs; return 0 ;;
      esac
    fi
  done
  IFS=$_ia_old_ifs
  return 1
}

# ---------- Emissao ----------

_RTS_HIGH=0
_RTS_FIRST_HIGH=""

# _rts_finding SEVERITY SIGNAL PATH DETAIL
_rts_finding() {
  if _rts_is_allowed "$2" "$3"; then
    printf 'allowed\t%s\t%s\t%s\n' "$2" "$3" "$4"
    return 0
  fi
  if [ "$1" = "high" ]; then
    _RTS_HIGH=$((_RTS_HIGH + 1))
    [ -n "$_RTS_FIRST_HIGH" ] || _RTS_FIRST_HIGH="$2	$3	$4"
  fi
  # check: so o resumo do bloqueio (stderr) e as linhas `allowed` saem.
  [ "$_RTS_MODE" = "check" ] && return 0
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4"
}

# ---------- Sinais ----------

# _rts_grep_list ERE < lista -> imprime arquivos (da lista) que casam ERE.
_rts_grep_list() {
  tr '\n' '\000' | xargs -0 grep -lE -- "$1" 2>/dev/null || :
}

_rts_scan() {
  _sc_root=$1
  _sc_tmp=$(mktemp -d 2>/dev/null) || _rts_die_mech "mktemp indisponivel"
  # shellcheck disable=SC2064 # expande o caminho agora, de proposito
  trap "rm -rf '$_sc_tmp'" EXIT INT TERM

  _rts_list_files "$_sc_root" > "$_sc_tmp/all"
  cd "$_sc_root" || _rts_die_mech "raiz ilegivel: $_sc_root"

  # vscode-autorun
  grep -E '(^|/)\.vscode/tasks\.json$|\.code-workspace$' "$_sc_tmp/all" > "$_sc_tmp/vscode" || :
  if [ -s "$_sc_tmp/vscode" ]; then
    _rts_grep_list '"runOn"[[:space:]]*:[[:space:]]*"folderOpen"' < "$_sc_tmp/vscode" > "$_sc_tmp/vscode.hit"
    while IFS= read -r _f; do
      [ -n "$_f" ] || continue
      _rts_finding high vscode-autorun "$_f" 'tarefa com runOn=folderOpen executa ao abrir a pasta no editor'
    done < "$_sc_tmp/vscode.hit"
  fi

  # fake-font
  grep -Ei '\.(woff2?|ttf|otf)$' "$_sc_tmp/all" > "$_sc_tmp/fonts" || :
  while IFS= read -r _f; do
    [ -n "$_f" ] && [ -f "$_f" ] && [ -s "$_f" ] || continue
    _magic=$(head -c 4 "$_f" 2>/dev/null | od -An -tx1 | tr -d ' \n')
    case "$_magic" in
      00010000|4f54544f|74727565|74797031|74746366|774f4646|774f4632) : ;;
      76657273)
        # "vers": ponteiro git-lfs nao materializado
        head -c 64 "$_f" 2>/dev/null | grep -q 'git-lfs' \
          || _rts_finding high fake-font "$_f" "cabecalho nao e de fonte (bytes iniciais: $_magic)"
        ;;
      *) _rts_finding high fake-font "$_f" "cabecalho nao e de fonte (bytes iniciais: $_magic)" ;;
    esac
  done < "$_sc_tmp/fonts"

  # obfuscated-loader / hidden-code
  grep -E '(^|/)(conftest|setup|__init__)\.py$|(^|/)[^/]*\.config\.(js|cjs|mjs|ts)$|(^|/)\.[^/]*rc\.(js|cjs)$' \
    "$_sc_tmp/all" > "$_sc_tmp/loaders" || :
  if [ -s "$_sc_tmp/loaders" ]; then
    _rts_grep_list '(^|[^A-Za-z0-9_.])(exec|eval|compile)[[:space:]]*\(|marshal\.loads|new[[:space:]]+Function[[:space:]]*\(' \
      < "$_sc_tmp/loaders" | sort -u > "$_sc_tmp/exec"
    _rts_grep_list '[A-Za-z0-9+/]{200,}={0,2}|fromCharCode|(\\x[0-9A-Fa-f]{2}){40,}' \
      < "$_sc_tmp/loaders" | sort -u > "$_sc_tmp/payload"
    comm -12 "$_sc_tmp/exec" "$_sc_tmp/payload" > "$_sc_tmp/obf"
    while IFS= read -r _f; do
      [ -n "$_f" ] || continue
      _rts_finding high obfuscated-loader "$_f" 'execucao dinamica (exec/eval/compile/marshal/new Function) junto de payload codificado'
    done < "$_sc_tmp/obf"

    _rts_grep_list '[[:blank:]]{150,}[^[:blank:]]' < "$_sc_tmp/loaders" > "$_sc_tmp/hidden"
    while IFS= read -r _f; do
      [ -n "$_f" ] || continue
      _rts_finding high hidden-code "$_f" 'codigo depois de 150+ espacos/tabs na mesma linha'
    done < "$_sc_tmp/hidden"

    if [ "$_RTS_MODE" = "scan" ]; then
      grep -E '(^|/)(conftest|setup)\.py$' "$_sc_tmp/loaders" \
        | _rts_grep_list '(^|[[:space:]])(import|from)[[:space:]]+(urllib\.request|requests|socket|http\.client)([[:space:]]|$|,)|urlopen[[:space:]]*\(' \
        > "$_sc_tmp/net"
      while IFS= read -r _f; do
        [ -n "$_f" ] || continue
        _rts_finding medium loader-network "$_f" 'arquivo carregado automaticamente importa cliente de rede'
      done < "$_sc_tmp/net"
    fi
  fi

  # install-script (so no scan: medium nunca bloqueia)
  if [ "$_RTS_MODE" = "scan" ]; then
    grep -E '(^|/)package\.json$' "$_sc_tmp/all" > "$_sc_tmp/pkg" || :
    while IFS= read -r _f; do
      [ -n "$_f" ] && [ -f "$_f" ] || continue
      if command -v jq >/dev/null 2>&1; then
        _hooks=$(jq -r '(.scripts // {}) | keys[] | select(test("^(pre|post)?install$"))' "$_f" 2>/dev/null | tr '\n' ' ') || _hooks=""
      else
        _hooks=$(grep -oE '"(pre|post)?install"[[:space:]]*:' "$_f" 2>/dev/null | tr -d '": ' | tr '\n' ' ') || _hooks=""
      fi
      [ -n "$_hooks" ] || continue
      _rts_finding medium install-script "$_f" "lifecycle script executado na instalacao: ${_hooks% }"
    done < "$_sc_tmp/pkg"
  fi
}

# ---------- Subcomandos ----------

_RTS_MODE=""
_RTS_ALLOW=""

_rts_parse_common() {
  _RTS_ROOT=""
  _RTS_CMD=""
  _RTS_ALLOW_FILE=""
  _RTS_ALLOW_FILE_SET=0
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --root)       [ "$#" -ge 2 ] || _rts_die_usage "--root exige valor"; _RTS_ROOT=$2; shift 2 ;;
      --command)    [ "$#" -ge 2 ] || _rts_die_usage "--command exige valor"; _RTS_CMD=$2; shift 2 ;;
      --allow-file) [ "$#" -ge 2 ] || _rts_die_usage "--allow-file exige valor"; _RTS_ALLOW_FILE=$2; _RTS_ALLOW_FILE_SET=1; shift 2 ;;
      *) _rts_die_usage "flag desconhecida: $1" ;;
    esac
  done
  [ -n "$_RTS_ROOT" ] || _rts_die_usage "--root obrigatorio"
  [ -d "$_RTS_ROOT" ] || _rts_die_mech "raiz inexistente: $_RTS_ROOT"
  _RTS_ROOT=$(CDPATH= cd -- "$_RTS_ROOT" 2>/dev/null && pwd) || _rts_die_mech "raiz ilegivel"
  [ "$_RTS_ALLOW_FILE_SET" = 1 ] || _RTS_ALLOW_FILE="$_RTS_ROOT/.claude/repo-trust-allow"
}

_rts_report_block() {
  _rb_sig=$(printf '%s' "$_RTS_FIRST_HIGH" | cut -f1)
  _rb_path=$(printf '%s' "$_RTS_FIRST_HIGH" | cut -f2)
  _rb_detail=$(printf '%s' "$_RTS_FIRST_HIGH" | cut -f3)
  _rb_more=""
  [ "$_RTS_HIGH" -gt 1 ] && _rb_more=" (+$((_RTS_HIGH - 1)) outro(s) achado(s); rode repo-trust-scan.sh scan --root <projeto>)"
  printf '%s: BLOQUEADO — categoria=repo-trust-%s — %s: %s%s. Revise o arquivo antes de executar codigo do projeto; se for legitimo, libere com a linha "%s %s" em .claude/repo-trust-allow (fora do git)\n' \
    "$_RTS_NAME" "$_rb_sig" "$_rb_path" "$_rb_detail" "$_rb_more" "$_rb_sig" "$_rb_path" >&2
}

_rts_cmd_scan() {
  _RTS_MODE="scan"
  _rts_parse_common "$@"
  _RTS_ALLOW=$(_rts_load_allow "$_RTS_ALLOW_FILE" "$_RTS_ROOT")
  _rts_scan "$_RTS_ROOT"
  [ "$_RTS_HIGH" -eq 0 ] || exit 1
  exit 0
}

_rts_cmd_check() {
  _RTS_MODE="check"
  _rts_parse_common "$@"
  [ -n "$_RTS_CMD" ] || _rts_die_usage "check: --command obrigatorio"
  _rts_is_trigger "$_RTS_CMD" || exit 0
  _RTS_ALLOW=$(_rts_load_allow "$_RTS_ALLOW_FILE" "$_RTS_ROOT")
  _rts_scan "$_RTS_ROOT"
  if [ "$_RTS_HIGH" -gt 0 ]; then
    _rts_report_block
    exit 1
  fi
  exit 0
}

if [ "$#" -lt 1 ]; then
  cat >&2 <<'HELP'
repo-trust-scan.sh — sinais de repositorio adulterado (issue #257).

USO:
  repo-trust-scan.sh scan  --root DIR [--allow-file FILE]
  repo-trust-scan.sh check --command CMD --root DIR [--allow-file FILE]

Sinais high (bloqueiam no check): vscode-autorun, fake-font,
obfuscated-loader, hidden-code. Sinais medium (so no scan): install-script,
loader-network.

Bypass: <root>/.claude/repo-trust-allow, linhas "<sinal|*> <glob>",
ignorado quando versionado no git.

EXIT: 0 OK | 1 achado high | 2 uso incorreto | 3 falha do mecanismo
HELP
  exit 2
fi

_RTS_SUBCMD=$1
shift

case "$_RTS_SUBCMD" in
  scan)  _rts_cmd_scan "$@" ;;
  check) _rts_cmd_check "$@" ;;
  -h|--help|help) exit 0 ;;
  *) _rts_die_usage "subcomando desconhecido: $_RTS_SUBCMD" ;;
esac
