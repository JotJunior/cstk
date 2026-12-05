#!/bin/sh
# commit-secrets-scan.sh — varredura de segredos no que vai entrar num commit
# do projeto-alvo, via gitleaks (issue #257, item 3).
#
# Cobre os dois caminhos por onde uma execucao 00c commita:
#   - `check`, chamado pelo pretooluse-bash-guard.sh antes de um `git commit`
#     digitado direto no Bash;
#   - `scan`, chamado pelo commit-mode.sh stage-derived logo depois do stage
#     do modo atomic-commit (o hook roda ANTES do comando, entao nao enxerga
#     o que o proprio comando ainda vai colocar no stage).
#
# O que e varrido:
#   scan   o stage (`git diff --staged`), exatamente o que o commit leva.
#   check  o stage MAIS as mudancas nao staged de arquivos rastreados. E um
#          superconjunto de proposito: cobre `git commit -a` e
#          `git commit <caminho>` sem interpretar as flags do commit.
#          Arquivo novo (nao rastreado) so entra no commit por `git add`;
#          por isso `git add`/`git stage` na MESMA chamada do `git commit`
#          e negado com instrucao de separar as duas chamadas.
#
# gitleaks ausente: nada e varrido e isso fica explicito — linha `skipped`
# no stdout (o hook grava no enforcement-log), exit 0. Nunca sucesso mudo.
#
# Politica do proprio projeto: `.gitleaks.toml` e `.gitleaksignore` da raiz
# valem como estao no HEAD. Se um dos dois estiver modificado, novo ou
# removido no working tree, a varredura nega com a regra `policy-change`
# (o gitleaks le os dois do disco; o commit que vaza nao pode trazer a
# propria liberacao). Comentario `gitleaks:allow` na linha e ignorado
# (--ignore-gitleaks-allow) pelo mesmo motivo.
#
# Bypass auditado (por regra e caminho): <root>/.claude/commit-secrets-allow,
# uma entrada por linha no formato `<regra|*> <glob-de-caminho>` (regra = id
# da regra do gitleaks, ou `policy-change`; caminho relativo a raiz; `#`
# inicia comentario). O arquivo e IGNORADO quando esta versionado no git.
# Achado liberado sai como linha `allowed` (auditavel).
#
# Fora do alcance: commit criado por `git merge`, `git cherry-pick`,
# `git revert` e `git rebase` (conteudo que ja esta em outro commit); commit
# em repositorio diferente da raiz informada (`git -C <outro>`, `cd <outro>`);
# stage feito por script na mesma chamada do commit, fora do
# `commit-mode.sh stage-derived`.
#
# Subcomandos:
#   commit-secrets-scan.sh scan --root DIR [--include-unstaged]
#                               [--allow-file FILE] [--timeout-seconds N]
#       Stdout em TSV: <blocked|allowed|skipped>\t<regra>\t<caminho>\t<detalhe>
#       (na linha `skipped`, <regra> e o motivo e <caminho> e `-`: nenhuma
#       coluna fica vazia, para quem le com `IFS=<tab> read`).
#       Exit 0 sem achado nao liberado; 1 com achado. --timeout-seconds
#       default 30 (por execucao do gitleaks).
#
#   commit-secrets-scan.sh check --command CMD --root DIR
#                                [--allow-file FILE] [--timeout-seconds N]
#       So age quando CMD invoca `git commit`; demais comandos saem 0 sem
#       ler disco. Achado nao liberado => exit 1 + motivo em stderr no
#       formato do bash-guard (`categoria=commit-secrets`,
#       `categoria=commit-secrets-policy-change` ou
#       `categoria=commit-stage-inline`). Linhas `allowed` e `skipped` saem
#       no stdout para o hook registrar. --timeout-seconds default 2: o hook
#       inteiro tem 5s do harness, e hook que estoura esse prazo NAO bloqueia.
#
# Exit codes:
#   0 OK (sem achado, comando que nao commita, ou gitleaks ausente)
#   1 achado nao liberado
#   2 uso incorreto
#   3 falha do mecanismo (raiz inexistente, jq ausente, gitleaks com erro
#     ou acima do tempo, relatorio ilegivel)
#
# Dependencias: POSIX sh + git + awk + sed; gitleaks (opcional) e jq (so
# quando o gitleaks acusa achado). $CSTK_GITLEAKS_BIN aponta para outro
# binario (testes).

set -eu

_CSS_NAME="commit-secrets-scan"
# Exit code pedido ao gitleaks para "achado": distingue de erro (exit 1).
_CSS_LEAK_EXIT=101

_css_die_usage() { printf '%s: %s\n' "$_CSS_NAME" "$1" >&2; exit 2; }
_css_die_mech() { printf '%s: falha do mecanismo: %s\n' "$_CSS_NAME" "$1" >&2; exit 3; }

# ---------- Gatilho ----------

# _css_classify CMD -> imprime `commit` quando algum segmento do comando
# invoca `git commit`, `commit-after-add` quando um segmento ANTERIOR ao
# commit invoca `git add`/`git stage`, ou nada. So olha o que vem antes do
# primeiro commit: o texto da mensagem (`-m "... git add ..."`, corpo de
# heredoc) fica depois dele e nao conta.
# Aspas e `sh -c`/`$(`/`(` sao desmontados antes do split, como no
# repo-trust-scan.sh. Entre `git` e o subcomando so passam opcoes globais e
# seus valores (`-C <dir>`, `-c k=v`, `--no-pager`).
_css_classify() {
  printf '%s\n' "$1" \
    | sed -E \
        -e 's#[$<>]\(# ; #g' \
        -e 's#(^|[[:space:];|&(])(sh|bash|zsh|dash|ksh)([[:space:]]+-[A-Za-z]+)*[[:space:]]+-[A-Za-z]*c[A-Za-z]*([[:space:]]|$)#\1 ; #g' \
    | tr "'\"()" '    ' \
    | tr ';|&' '\n\n\n' \
    | awk '
        BEGIN {
          pre = "^[ \t]*([A-Za-z_][A-Za-z0-9_]*=[^ \t]*[ \t]+)*([^ \t]*/)?git"
          opt = "([ \t]+-[^ \t]*([ \t]+[^- \t][^ \t]*)*)*[ \t]+"
        }
        $0 ~ (pre opt "commit([ \t]|$)") {
          if (add) print "commit-after-add"; else print "commit"
          exit
        }
        $0 ~ (pre opt "(add|stage)([ \t]|$)") { add = 1 }
      '
}

# ---------- gitleaks ----------

# _css_gitleaks_bin -> imprime o caminho do gitleaks; exit 1 se ausente.
_css_gitleaks_bin() {
  if [ -n "${CSTK_GITLEAKS_BIN:-}" ]; then
    [ -f "$CSTK_GITLEAKS_BIN" ] && [ -x "$CSTK_GITLEAKS_BIN" ] || return 1
    printf '%s' "$CSTK_GITLEAKS_BIN"
    return 0
  fi
  command -v gitleaks 2>/dev/null || return 1
}

# ---------- Allowlist ----------

# _css_load_allow FILE ROOT -> imprime entradas validas "<regra> <glob>".
# Arquivo versionado no git e ignorado (aviso em stderr).
_css_load_allow() {
  _la_file=$1
  _la_root=$2
  [ -n "$_la_file" ] && [ -f "$_la_file" ] || return 0
  if git -C "$_la_root" ls-files --error-unmatch -- "$_la_file" >/dev/null 2>&1; then
    printf '%s: aviso - %s esta versionado no git e foi IGNORADO (o bypass precisa ficar fora do repositorio; adicione-o ao .gitignore)\n' \
      "$_CSS_NAME" "$_la_file" >&2
    return 0
  fi
  sed -e 's/#.*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "$_la_file" 2>/dev/null \
    | awk 'NF == 2 { print $1 " " $2 }'
}

# _css_is_allowed RULE PATH -> 0 se alguma entrada do allowlist cobre.
_css_is_allowed() {
  [ -n "$_CSS_ALLOW" ] || return 1
  _ia_rule=$1
  _ia_path=$2
  _ia_old_ifs=$IFS
  IFS='
'
  for _ia_line in $_CSS_ALLOW; do
    _ia_erule=${_ia_line%% *}
    _ia_glob=${_ia_line#* }
    if [ "$_ia_erule" = "*" ] || [ "$_ia_erule" = "$_ia_rule" ]; then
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

_CSS_MODE=""
_CSS_ALLOW=""
_CSS_BLOCKED=0
_CSS_FIRST=""

# _css_finding RULE PATH DETAIL
_css_finding() {
  if _css_is_allowed "$1" "$2"; then
    printf 'allowed\t%s\t%s\t%s\n' "$1" "$2" "$3"
    return 0
  fi
  _CSS_BLOCKED=$((_CSS_BLOCKED + 1))
  [ -n "$_CSS_FIRST" ] || _CSS_FIRST="$1	$2	$3"
  # check: so o resumo do bloqueio (stderr) e as linhas allowed/skipped saem.
  [ "$_CSS_MODE" = "check" ] && return 0
  printf 'blocked\t%s\t%s\t%s\n' "$1" "$2" "$3"
}

# ---------- Varredura ----------

# _css_run_gitleaks KIND(staged|unstaged) -> roda o gitleaks sobre o diff e
# registra um achado por linha do relatorio. Roda com cwd na raiz: o
# `.gitleaksignore` e o `.gitleaks.toml` lidos sao os da raiz do projeto.
_css_run_gitleaks() {
  _rg_kind=$1
  _rg_rep="$_CSS_TMP/$_rg_kind.json"
  _rg_err="$_CSS_TMP/$_rg_kind.err"
  _rg_tsv="$_CSS_TMP/$_rg_kind.tsv"
  _rg_staged=""
  [ "$_rg_kind" = "staged" ] && _rg_staged="--staged"
  _rg_rc=0
  # shellcheck disable=SC2086 # _rg_staged vazio ou uma flag unica
  (cd "$_CSS_ROOT" && "$_CSS_BIN" git --pre-commit $_rg_staged \
      --no-banner --no-color --redact --ignore-gitleaks-allow \
      --exit-code "$_CSS_LEAK_EXIT" --log-level error \
      --timeout "$_CSS_TIMEOUT" \
      --report-format json --report-path "$_rg_rep" \
      "$_CSS_ROOT") >/dev/null 2>"$_rg_err" || _rg_rc=$?
  case "$_rg_rc" in
    0) return 0 ;;
    "$_CSS_LEAK_EXIT") : ;;
    *)
      if grep -q 'deadline exceeded' "$_rg_err" 2>/dev/null; then
        _css_die_mech "o gitleaks passou de ${_CSS_TIMEOUT}s varrendo o diff $_rg_kind; commite em partes menores"
      fi
      _css_die_mech "gitleaks retornou exit $_rg_rc varrendo o diff $_rg_kind"
      ;;
  esac
  command -v jq >/dev/null 2>&1 || _css_die_mech "jq ausente; nao da para ler o relatorio do gitleaks"
  jq -r '.[] | [(.RuleID // "regra-desconhecida"), (.File // "arquivo-desconhecido"), ((.StartLine // 0) | tostring)] | @tsv' \
    "$_rg_rep" > "$_rg_tsv" 2>/dev/null \
    || _css_die_mech "relatorio do gitleaks ilegivel (diff $_rg_kind)"
  [ -s "$_rg_tsv" ] || _css_die_mech "o gitleaks acusou achado no diff $_rg_kind, mas o relatorio veio vazio"
  _rg_tab=$(printf '\t')
  while IFS="$_rg_tab" read -r _rg_rule _rg_file _rg_line; do
    [ -n "$_rg_rule" ] || continue
    if [ "$_rg_kind" = "staged" ]; then
      _css_finding "$_rg_rule" "$_rg_file" "linha $_rg_line, no stage"
    else
      _css_finding "$_rg_rule" "$_rg_file" "linha $_rg_line, mudanca nao staged de arquivo rastreado"
    fi
  done < "$_rg_tsv"
}

# _css_has_diff KIND -> 0 se ha diff do tipo, 1 se nao ha; erro do git e
# falha do mecanismo (o gitleaks engole erro de git e reporta "sem achado").
_css_has_diff() {
  _hd_rc=0
  if [ "$1" = "staged" ]; then
    git -C "$_CSS_ROOT" diff --staged --quiet --no-ext-diff >/dev/null 2>&1 || _hd_rc=$?
  else
    git -C "$_CSS_ROOT" diff --quiet --no-ext-diff >/dev/null 2>&1 || _hd_rc=$?
  fi
  case "$_hd_rc" in
    0) return 1 ;;
    1) return 0 ;;
    *) _css_die_mech "git diff ($1) falhou com exit $_hd_rc em $_CSS_ROOT" ;;
  esac
}

# _css_scan -> varre a politica e os diffs; usa _CSS_ROOT/_CSS_BIN.
_css_scan() {
  _CSS_TMP=$(mktemp -d 2>/dev/null) || _css_die_mech "mktemp indisponivel"
  # shellcheck disable=SC2064 # expande o caminho agora, de proposito
  trap "rm -rf '$_CSS_TMP'" EXIT INT TERM

  # Politica do gitleaks alterada em relacao ao HEAD (ou nova, sem HEAD).
  git -C "$_CSS_ROOT" status --porcelain -- .gitleaks.toml .gitleaksignore \
    > "$_CSS_TMP/policy" 2>/dev/null \
    || _css_die_mech "git status falhou em $_CSS_ROOT"
  while IFS= read -r _sc_line; do
    [ -n "$_sc_line" ] || continue
    _sc_path=${_sc_line#???}
    _css_finding policy-change "$_sc_path" 'politica do gitleaks alterada em relacao ao HEAD'
  done < "$_CSS_TMP/policy"

  if _css_has_diff staged; then
    _css_run_gitleaks staged
  fi
  if [ "$_CSS_UNSTAGED" = 1 ] && _css_has_diff unstaged; then
    _css_run_gitleaks unstaged
  fi
}

# ---------- Subcomandos ----------

_css_parse_common() {
  _CSS_ROOT=""
  _CSS_CMD=""
  _CSS_ALLOW_FILE=""
  _CSS_ALLOW_FILE_SET=0
  _CSS_UNSTAGED=0
  _CSS_TIMEOUT=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --root)       [ "$#" -ge 2 ] || _css_die_usage "--root exige valor"; _CSS_ROOT=$2; shift 2 ;;
      --command)    [ "$#" -ge 2 ] || _css_die_usage "--command exige valor"; _CSS_CMD=$2; shift 2 ;;
      --allow-file) [ "$#" -ge 2 ] || _css_die_usage "--allow-file exige valor"; _CSS_ALLOW_FILE=$2; _CSS_ALLOW_FILE_SET=1; shift 2 ;;
      --include-unstaged) _CSS_UNSTAGED=1; shift ;;
      --timeout-seconds)
        [ "$#" -ge 2 ] || _css_die_usage "--timeout-seconds exige valor"
        case "$2" in
          ''|*[!0-9]*|0) _css_die_usage "--timeout-seconds exige inteiro >= 1 (obtido: $2)" ;;
        esac
        _CSS_TIMEOUT=$2; shift 2 ;;
      *) _css_die_usage "flag desconhecida: $1" ;;
    esac
  done
  [ -n "$_CSS_ROOT" ] || _css_die_usage "--root obrigatorio"
  [ -d "$_CSS_ROOT" ] || _css_die_mech "raiz inexistente: $_CSS_ROOT"
  _CSS_ROOT=$(CDPATH= cd -- "$_CSS_ROOT" 2>/dev/null && pwd) || _css_die_mech "raiz ilegivel"
  [ "$_CSS_ALLOW_FILE_SET" = 1 ] || _CSS_ALLOW_FILE="$_CSS_ROOT/.claude/commit-secrets-allow"
}

# _css_preflight -> 0 se ha o que varrer; imprime `skipped` e devolve 1
# quando o gitleaks esta ausente ou a raiz nao e um work tree git.
_css_preflight() {
  if ! _CSS_BIN=$(_css_gitleaks_bin); then
    printf 'skipped\tgitleaks-absent\t-\tgitleaks ausente; o commit nao foi varrido atras de segredos\n'
    return 1
  fi
  if ! git -C "$_CSS_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    printf 'skipped\tnot-a-git-repo\t-\t%s nao e um work tree git\n' "$_CSS_ROOT"
    return 1
  fi
  return 0
}

_css_report_block() {
  _rb_rule=$(printf '%s' "$_CSS_FIRST" | cut -f1)
  _rb_path=$(printf '%s' "$_CSS_FIRST" | cut -f2)
  _rb_detail=$(printf '%s' "$_CSS_FIRST" | cut -f3)
  _rb_more=""
  [ "$_CSS_BLOCKED" -gt 1 ] && _rb_more=" (+$((_CSS_BLOCKED - 1)) outro(s) achado(s); rode commit-secrets-scan.sh scan --root <projeto> --include-unstaged)"
  if [ "$_rb_rule" = "policy-change" ]; then
    printf '%s: BLOQUEADO — categoria=commit-secrets-policy-change — %s: %s%s. O gitleaks le esse arquivo do disco, entao o commit nao pode trazer a propria liberacao. Restaure o arquivo; se a mudanca for do operador, libere com a linha "policy-change %s" em .claude/commit-secrets-allow (fora do git)\n' \
      "$_CSS_NAME" "$_rb_path" "$_rb_detail" "$_rb_more" "$_rb_path" >&2
  else
    printf '%s: BLOQUEADO — categoria=commit-secrets — %s: regra %s do gitleaks (%s)%s. Tire o segredo do arquivo antes de commitar; se for falso positivo, libere com a linha "%s %s" em .claude/commit-secrets-allow (fora do git)\n' \
      "$_CSS_NAME" "$_rb_path" "$_rb_rule" "$_rb_detail" "$_rb_more" "$_rb_rule" "$_rb_path" >&2
  fi
}

_css_cmd_scan() {
  _CSS_MODE="scan"
  _css_parse_common "$@"
  [ -n "$_CSS_TIMEOUT" ] || _CSS_TIMEOUT=30
  _css_preflight || exit 0
  _CSS_ALLOW=$(_css_load_allow "$_CSS_ALLOW_FILE" "$_CSS_ROOT")
  _css_scan
  [ "$_CSS_BLOCKED" -eq 0 ] || exit 1
  exit 0
}

_css_cmd_check() {
  _CSS_MODE="check"
  _css_parse_common "$@"
  [ -n "$_CSS_CMD" ] || _css_die_usage "check: --command obrigatorio"
  [ -n "$_CSS_TIMEOUT" ] || _CSS_TIMEOUT=2
  _CSS_UNSTAGED=1
  _css_kind=$(_css_classify "$_CSS_CMD")
  [ -n "$_css_kind" ] || exit 0
  _css_preflight || exit 0
  if [ "$_css_kind" = "commit-after-add" ]; then
    printf '%s: BLOQUEADO — categoria=commit-stage-inline — o comando faz git add e git commit na mesma chamada, e a varredura de segredos roda antes do comando: so enxerga o que ja esta no stage. Rode o git add em uma chamada e o git commit em outra\n' \
      "$_CSS_NAME" >&2
    exit 1
  fi
  _CSS_ALLOW=$(_css_load_allow "$_CSS_ALLOW_FILE" "$_CSS_ROOT")
  _css_scan
  if [ "$_CSS_BLOCKED" -gt 0 ]; then
    _css_report_block
    exit 1
  fi
  exit 0
}

if [ "$#" -lt 1 ]; then
  cat >&2 <<'HELP'
commit-secrets-scan.sh — segredos no que vai entrar num commit (issue #257).

USO:
  commit-secrets-scan.sh scan  --root DIR [--include-unstaged]
                               [--allow-file FILE] [--timeout-seconds N]
  commit-secrets-scan.sh check --command CMD --root DIR
                               [--allow-file FILE] [--timeout-seconds N]

Usa o gitleaks; sem ele, nada e varrido e sai a linha `skipped`.
`.gitleaks.toml`/`.gitleaksignore` valem como estao no HEAD (alterados =
regra policy-change). `git add` na mesma chamada do commit e negado no check.

Bypass: <root>/.claude/commit-secrets-allow, linhas "<regra|*> <glob>",
ignorado quando versionado no git.

EXIT: 0 OK | 1 achado | 2 uso incorreto | 3 falha do mecanismo
HELP
  exit 2
fi

_CSS_SUBCMD=$1
shift

case "$_CSS_SUBCMD" in
  scan)  _css_cmd_scan "$@" ;;
  check) _css_cmd_check "$@" ;;
  -h|--help|help) exit 0 ;;
  *) _css_die_usage "subcomando desconhecido: $_CSS_SUBCMD" ;;
esac
