# plugin-detect.sh — deteccao read-only de plugins do Claude Code
# instalados/habilitados (feature claude-plugin-packaging, FASE 6).
#
# Ref: docs/specs/claude-plugin-packaging/contracts/cli-plugin-awareness.md
#      §Helper compartilhado
#      docs/specs/claude-plugin-packaging/research.md Decision 4
#      docs/specs/claude-plugin-packaging/data-model.md Entity Distribution Path
#
# Funcoes exportadas:
#   plugin_enabled <nome>        — exit 0 instalado E habilitado;
#                                   1 nao (de forma definitiva);
#                                   2 indeterminado (jq ausente/JSON invalido)
#   plugin_install_path <nome>   — stdout=path absoluto do install mais
#                                   recente para "<nome>@*"; exit 0 ok, 1 nao
#                                   encontrado (inclusive jq ausente/JSON invalido)
#   plugin_hooks_present <nome>  — exit 0 se <installPath>/hooks/hooks.json
#                                   existe e e legivel; 1 caso contrario
#   plugin_settings_enabled <nome> — exit 0 se settings.json (SO esse
#                                   arquivo, NAO installed_plugins.json)
#                                   diz habilitado; 1 caso contrario
#                                   (arquivo ausente, JSON invalido, jq
#                                   ausente, ou nao habilitado). Sinal MAIS
#                                   FRACO que plugin_enabled — usado por
#                                   `cstk doctor` como GATE de exibicao da
#                                   secao Distribution Paths (contrato
#                                   Scenario 7: installed_plugins.json
#                                   corrompido, mas settings.json ainda diz
#                                   habilitado, MUST mostrar a secao com
#                                   status=undetermined, nao omiti-la).
#
# **jq sob amendment 1.1.0 (Optional dependencies with graceful fallback,
# docs/constitution.md)**: uso confinado a este arquivo (condicao b — grep
# por "jq" neste arquivo localiza toda mencao introduzida por esta feature).
# Ausencia de jq ou JSON malformado SEMPRE degrada — NUNCA falso-positivo:
#   - plugin_enabled: exit 2 (indeterminado)
#   - plugin_install_path / plugin_hooks_present: exit 1 (nao encontrado)
# Consumidores (hooks.sh, setup.sh, doctor.sh) tratam qualquer exit != 0
# de plugin_enabled como "nao habilitado" e seguem o caminho classico —
# falha de deteccao NUNCA pode suprimir a camada classica de guardas
# (contrato §Degradacao — assimetria deliberada).
#
# Fontes lidas (read-only — este arquivo NUNCA escreve nelas):
#   ~/.claude/plugins/installed_plugins.json  .plugins["<nome>@<mkt>"][].installPath
#   ~/.claude/settings.json                    .enabledPlugins["<nome>@<mkt>"] == true
#
# "<nome>" e o nome do plugin SEM marketplace (ex.: "cstk"); a chave real
# no registro nativo e "<nome>@<marketplace>" — casamos por PREFIXO
# "<nome>@" (com o "@" incluso, para "cstk@" nao casar "cstk-language-go@").
#
# Plugin SINCRONIZADO pela conta claude.ai (issue #255): marketplace de
# conta nao aparece em installed_plugins.json nem em .enabledPlugins — o
# Claude Code o materializa em ~/.claude/plugins/synced/<conta>/<nome>[~gN]/
# e o lista como "<nome>@synced" (scope "synced"). O layout dessa pasta e
# interno (o mesmo plugin pode ter uma pasta antiga em `staleDirs`), entao a
# fonte de verdade e a CLI oficial: `claude plugin list --json`, campo
# `enabled` + `installPath`. Consultada SO como fallback e SO quando
# ~/.claude/plugins/synced/ existe (sem a pasta, nenhum processo extra).
# Mesma assimetria: CLI ausente/falhando/JSON invalido => "nao encontrado".
# Binario: $CSTK_CLAUDE_BIN (testes injetam stub) ou `claude` do PATH.
#
# Funcoes adicionais:
#   plugin_synced_install_path <nome>  — stdout=installPath de "<nome>@synced"
#                                   habilitado; exit 0 ok, 1 nao encontrado
#   plugin_synced_stale_dirs <nome>    — stdout=1 linha "<dir>\t<versao>" por
#                                   pasta sincronizada com o MESMO nome de
#                                   plugin que NAO e a ativa; sempre exit 0
#
# POSIX sh puro, exceto pelo uso confinado de jq documentado acima.

if [ -n "${_CSTK_PLUGIN_DETECT_LOADED:-}" ]; then
  return 0 2>/dev/null
fi
_CSTK_PLUGIN_DETECT_LOADED=1

# shellcheck source=/dev/null
. "${CSTK_LIB:?CSTK_LIB must be set}/common.sh"

_plugin_detect_installed_json() {
  printf '%s' "${HOME:?HOME nao setado}/.claude/plugins/installed_plugins.json"
}

_plugin_detect_settings_json() {
  printf '%s' "${HOME:?HOME nao setado}/.claude/settings.json"
}

_plugin_detect_synced_root() {
  printf '%s' "${HOME:?HOME nao setado}/.claude/plugins/synced"
}

# plugin_synced_install_path <nome>
#
# stdout = installPath de "<nome>@synced" quando `claude plugin list --json`
# o lista com enabled == true E o diretorio existe. Exit 0 se encontrado; 1
# em qualquer outro caso (pasta synced ausente, jq/CLI ausente, CLI falhou,
# JSON invalido, plugin ausente/desabilitado, installPath inexistente).
plugin_synced_install_path() {
  if [ "$#" -ne 1 ] || [ -z "$1" ]; then
    log_error "plugin-detect: plugin_synced_install_path espera 1 argumento (nome)"
    return 1
  fi
  _psip_name=$1

  [ -d "$(_plugin_detect_synced_root)" ] || return 1
  command -v jq >/dev/null 2>&1 || return 1
  _psip_bin=${CSTK_CLAUDE_BIN:-claude}
  command -v "$_psip_bin" >/dev/null 2>&1 || return 1

  _psip_json=$("$_psip_bin" plugin list --json 2>/dev/null </dev/null) || return 1
  _psip_path=$(printf '%s\n' "$_psip_json" | jq -r --arg id "${_psip_name}@synced" '
    [ (if type == "array" then .[] else empty end)
      | select(.id == $id and .enabled == true) ]
    | last | .installPath // empty
  ' 2>/dev/null) || return 1

  [ -n "$_psip_path" ] && [ -d "$_psip_path" ] || return 1
  printf '%s\n' "$_psip_path"
  return 0
}

# plugin_synced_stale_dirs <nome>
#
# Pastas sincronizadas cujo .claude-plugin/plugin.json declara name == <nome>
# mas que NAO sao o installPath ativo (ex.: geracao antiga listada em
# `staleDirs` que o Claude Code ainda nao apagou). Antes da 2.1.333 duas
# pastas com o mesmo nome podiam fazer a sessao carregar a errada. Saida:
# "<dir>\t<versao|?>" por linha. Sempre exit 0 (diagnostico, nunca gate).
plugin_synced_stale_dirs() {
  [ "$#" -eq 1 ] && [ -n "$1" ] || return 0
  _pssd_name=$1
  _pssd_root=$(_plugin_detect_synced_root)
  [ -d "$_pssd_root" ] || return 0
  command -v jq >/dev/null 2>&1 || return 0
  _pssd_active=$(plugin_synced_install_path "$_pssd_name") || return 0

  for _pssd_pj in "$_pssd_root"/*/*/.claude-plugin/plugin.json; do
    [ -f "$_pssd_pj" ] || continue
    _pssd_dir=${_pssd_pj%/.claude-plugin/plugin.json}
    [ "$_pssd_dir" = "$_pssd_active" ] && continue
    _pssd_line=$(jq -r --arg n "$_pssd_name" '
      select(.name == $n) | (.version // "?")
    ' -- "$_pssd_pj" 2>/dev/null) || continue
    [ -n "$_pssd_line" ] || continue
    printf '%s\t%s\n' "$_pssd_dir" "$_pssd_line"
  done
  return 0
}

# plugin_install_path <nome>
#
# stdout = installPath absoluto do registro mais recente (maior
# lastUpdated, com installedAt como desempate/fallback) dentre as chaves
# "<nome>@*" de installed_plugins.json. Exit 0 se encontrado; 1 se o
# arquivo esta ausente, jq esta ausente, o JSON e invalido, ou nenhuma
# chave casa o prefixo — nenhum desses casos e distinguido no exit code
# (a funcao so tem 2 estados: ok/nao encontrado, por contrato).
_plugin_install_path_marketplace() {
  if [ "$#" -ne 1 ] || [ -z "$1" ]; then
    log_error "plugin-detect: plugin_install_path espera 1 argumento (nome)"
    return 1
  fi
  _pip_name=$1
  _pip_file=$(_plugin_detect_installed_json)

  [ -f "$_pip_file" ] || return 1
  command -v jq >/dev/null 2>&1 || return 1

  _pip_path=$(jq -r --arg prefix "${_pip_name}@" '
    (.plugins // {})
    | to_entries
    | map(select(.key | startswith($prefix)))
    | map(.value)
    | flatten(1)
    | sort_by(.lastUpdated // .installedAt // "")
    | last
    | .installPath // empty
  ' -- "$_pip_file" 2>/dev/null) || return 1

  [ -n "$_pip_path" ] || return 1
  printf '%s\n' "$_pip_path"
  return 0
}

# plugin_hooks_present <nome>
#
# Exit 0 se <installPath>/hooks/hooks.json existe e e legivel; 1 caso
# contrario (inclusive quando plugin_install_path falha em resolver o
# path — plugin nao instalado conta como "hooks ausentes").
plugin_hooks_present() {
  if [ "$#" -ne 1 ] || [ -z "$1" ]; then
    log_error "plugin-detect: plugin_hooks_present espera 1 argumento (nome)"
    return 1
  fi
  _php_path=$(plugin_install_path "$1") || return 1
  [ -r "$_php_path/hooks/hooks.json" ]
}

# plugin_enabled <nome>
#
# Exit 0: instalado E habilitado (ambos os sinais — research.md Decision 4).
# Exit 1: nao habilitado de forma DEFINITIVA — arquivo ausente em qualquer
#         dos dois sinais, ou presente mas sem entrada casando/true.
# Exit 2: indeterminado — jq ausente, ou JSON invalido em qualquer um dos
#         dois arquivos. Consumidores MUST tratar exit 2 como "nao
#         habilitado" (fail-closed do lado da guarda classica).
_plugin_enabled_marketplace() {
  if [ "$#" -ne 1 ] || [ -z "$1" ]; then
    log_error "plugin-detect: plugin_enabled espera 1 argumento (nome)"
    return 2
  fi
  _pe_name=$1

  if ! command -v jq >/dev/null 2>&1; then
    return 2
  fi

  _pe_installed_file=$(_plugin_detect_installed_json)
  _pe_settings_file=$(_plugin_detect_settings_json)

  # Sinal 1: instalado.
  if [ ! -f "$_pe_installed_file" ]; then
    return 1
  fi
  if ! jq -e . -- "$_pe_installed_file" >/dev/null 2>&1; then
    return 2
  fi
  _pe_installed_count=$(jq -r --arg prefix "${_pe_name}@" '
    (.plugins // {}) | to_entries | map(select(.key | startswith($prefix))) | length
  ' -- "$_pe_installed_file" 2>/dev/null) || return 2
  case "$_pe_installed_count" in
    ''|*[!0-9]*) return 2 ;;
  esac
  [ "$_pe_installed_count" -gt 0 ] || return 1

  # Sinal 2: habilitado.
  if [ ! -f "$_pe_settings_file" ]; then
    return 1
  fi
  if ! jq -e . -- "$_pe_settings_file" >/dev/null 2>&1; then
    return 2
  fi
  _pe_enabled_count=$(jq -r --arg prefix "${_pe_name}@" '
    (.enabledPlugins // {}) | to_entries
    | map(select((.key | startswith($prefix)) and .value == true)) | length
  ' -- "$_pe_settings_file" 2>/dev/null) || return 2
  case "$_pe_enabled_count" in
    ''|*[!0-9]*) return 2 ;;
  esac
  [ "$_pe_enabled_count" -gt 0 ] || return 1

  return 0
}

# plugin_settings_enabled <nome>
#
# Verifica SOMENTE settings.json (ignora installed_plugins.json por
# completo). Exit 0 se habilitado; 1 em qualquer outro caso (arquivo
# ausente, JSON invalido, jq ausente, ou nao habilitado) — sinal binario,
# sem estado "indeterminado" (ao contrario de plugin_enabled), porque este
# helper existe apenas como GATE mais tolerante para `cstk doctor`: se nem
# o sinal fraco (so settings.json) confirma habilitacao, a secao
# Distribution Paths e omitida por completo (contrato §cstk doctor,
# status classic-only).
_plugin_settings_enabled_marketplace() {
  if [ "$#" -ne 1 ] || [ -z "$1" ]; then
    log_error "plugin-detect: plugin_settings_enabled espera 1 argumento (nome)"
    return 1
  fi
  _pse_name=$1

  command -v jq >/dev/null 2>&1 || return 1

  _pse_settings_file=$(_plugin_detect_settings_json)
  [ -f "$_pse_settings_file" ] || return 1
  jq -e . -- "$_pse_settings_file" >/dev/null 2>&1 || return 1

  _pse_count=$(jq -r --arg prefix "${_pse_name}@" '
    (.enabledPlugins // {}) | to_entries
    | map(select((.key | startswith($prefix)) and .value == true)) | length
  ' -- "$_pse_settings_file" 2>/dev/null) || return 1
  case "$_pse_count" in
    ''|*[!0-9]*) return 1 ;;
  esac
  [ "$_pse_count" -gt 0 ]
}

# ---------------------------------------------------------------------------
# API publica: registro nativo do marketplace PRIMEIRO; plugin sincronizado
# pela conta claude.ai como fallback (issue #255). O fallback so responde
# "sim" com a CLI oficial afirmando enabled == true e o installPath
# existindo — falha de deteccao continua caindo no caminho classico.
# ---------------------------------------------------------------------------

plugin_install_path() {
  if [ "$#" -ne 1 ] || [ -z "$1" ]; then
    log_error "plugin-detect: plugin_install_path espera 1 argumento (nome)"
    return 1
  fi
  _plugin_install_path_marketplace "$1" && return 0
  plugin_synced_install_path "$1"
}

plugin_enabled() {
  if [ "$#" -ne 1 ] || [ -z "$1" ]; then
    log_error "plugin-detect: plugin_enabled espera 1 argumento (nome)"
    return 2
  fi
  _plugin_enabled_marketplace "$1"
  _pe_rc=$?
  [ "$_pe_rc" -eq 0 ] && return 0
  plugin_synced_install_path "$1" >/dev/null && return 0
  return "$_pe_rc"
}

plugin_settings_enabled() {
  if [ "$#" -ne 1 ] || [ -z "$1" ]; then
    log_error "plugin-detect: plugin_settings_enabled espera 1 argumento (nome)"
    return 1
  fi
  _plugin_settings_enabled_marketplace "$1" && return 0
  plugin_synced_install_path "$1" >/dev/null
}

# plugin_is_synced_path <path> — exit 0 se o path fica sob a pasta de
# plugins sincronizados (usado pelo doctor para rotular a origem).
plugin_is_synced_path() {
  case "$1" in
    "$(_plugin_detect_synced_root)"/*) return 0 ;;
  esac
  return 1
}
