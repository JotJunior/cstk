# hooks.sh — deteccao de jq + merge de settings.json + fallback de paste manual.
#
# Ref: docs/specs/cstk-cli/spec.md §FR-009d
#      docs/constitution.md §Principio II (carve-out 1.1.0)
#      docs/specs/cstk-cli/quickstart.md Scenarios 4, 5
#      docs/specs/enforced-guards/{research.md Decision 9, data-model.md
#      GuardHookRegistration} — apply_guard_hooks (US1)
#
# **CONFINAMENTO DE jq (Constitution 1.1.0 §Optional dependencies)**:
# A condicao (b) do carve-out exige que cada introducao de `jq` fique
# confinada a UM arquivo fonte identificavel (nao que exista um unico
# arquivo autorizado em todo o toolkit — varios ja usam jq sob a mesma
# regra, ex. doctor.sh, recall.sh, plugin-detect.sh). Este arquivo e o
# confinamento original da feature `cstk-cli` (merge de settings.json).
# Adicionar jq num arquivo NOVO exige apenas declarar a dependencia no
# spec/plan da feature que a introduz (condicao c) — nao uma amendment.
#
# Funcoes exportadas:
#   detect_jq                          — exit 0 se jq disponivel, 1 se nao
#   merge_settings <target> <source>   — merge JSON via jq (jq obrigatorio).
#                                         Source novas chaves entram, target
#                                         vence em conflitos. NUNCA executa
#                                         sem jq; NUNCA sobrescreve com `>`.
#   print_paste_block <target> <source>
#                                       — fallback sem jq: imprime bloco
#                                         JSON em stderr com instrucoes
#                                         para o usuario mesclar manualmente.
#   merge_settings_loose_usage <target> <source>
#                                       — append idempotente (NAO jq '*')
#                                         do hook opt-in de consumo avulso
#                                         no array .hooks.PostToolUse[]
#                                         ja populado pelo merge_settings
#                                         base (loose-usage-capture task 3.3).
#   merge_settings_ensure_hooks <target> <source> [no_backup]
#                                       — append idempotente (NAO jq '*')
#                                         de todo hook do source que falta
#                                         em evento ja existente no target
#                                         (issues #253/#272).
#   apply_guard_hooks <src_dir> <dest_claude_root> <dry_run> [with_loose_usage] [settings_basename] [with_skill_shell]
#                                       — provisiona o hook PreToolUse/Bash
#                                         de enforced-guards (US1): copia
#                                         pretooluse-bash-guard.sh para
#                                         <dest_claude_root>/hooks/ e mescla
#                                         settings.snippet.json. Reusa
#                                         merge_settings/print_paste_block
#                                         (Decision 9 — nenhum mecanismo novo).
#                                         with_loose_usage=1 (opt-in, default
#                                         0) tambem provisiona
#                                         posttooluse-loose-usage.sh.
#                                         Imprime em stdout uma palavra de
#                                         estado: merged | paste-instructed |
#                                         hooks-only | not-applicable | error.
#
# Garantias defensivas:
#   - merge_settings aborta com exit 1 se jq nao detectado
#   - merge_settings preserva a copia original em <target>.bak antes de mv
#   - Escrita atomica via mktemp + mv
#   - test -f guards antes de qualquer leitura
#
# Deps: jq (opcional via carve-out), mktemp, mv, cp, cat, command, printf.

if [ -n "${_CSTK_HOOKS_LOADED:-}" ]; then
  return 0 2>/dev/null
fi
_CSTK_HOOKS_LOADED=1

# shellcheck source=/dev/null
. "${CSTK_LIB:?CSTK_LIB must be set}/common.sh"
# shellcheck source=./plugin-detect.sh
# Dedup plugin-vence (FR-005, feature claude-plugin-packaging FASE 6):
# hooks_main() consulta plugin_enabled/plugin_hooks_present antes de
# provisionar o snippet classico. Ver contracts/cli-plugin-awareness.md.
. "${CSTK_LIB}/plugin-detect.sh"

# detect_jq: imprime nada; retorna 0 se jq esta no PATH, 1 se nao.
detect_jq() {
  command -v jq >/dev/null 2>&1
}

# merge_settings: faz merge recursivo de <source> dentro de <target>.
# Politica: target vence em conflitos (preserva chaves pre-existentes
# nao-conflitantes do usuario). Source contribui chaves novas.
#
# Comportamento:
#   - jq ausente: aborta com exit 1 (use print_paste_block como alternativa)
#   - target nao existe: copia source -> target (sem merge necessario)
#   - target existe: jq -s '.[0] * .[1]' <source> <target> > tmp; mv tmp target
#     (atomic; cria backup .bak antes de sobrescrever)
#   - Validacao JSON: jq aborta com erro nao-zero se source ou target invalido
merge_settings() {
  if [ "$#" -ne 2 ]; then
    log_error "hooks: merge_settings espera 2 argumentos (target, source)"
    return 2
  fi
  _hooks_target=$1
  _hooks_source=$2

  if ! detect_jq; then
    log_error "hooks: merge_settings exige jq (carve-out 1.1.0); use print_paste_block como fallback"
    return 1
  fi
  if [ ! -f "$_hooks_source" ]; then
    log_error "hooks: source JSON nao encontrado: $_hooks_source"
    return 1
  fi

  _hooks_target_dir=$(dirname -- "$_hooks_target")
  if [ ! -d "$_hooks_target_dir" ]; then
    if ! mkdir -p -- "$_hooks_target_dir"; then
      log_error "hooks: nao consegui criar dir pai de $_hooks_target"
      return 1
    fi
  fi

  # Caso 1: target nao existe -> apenas copia source
  if [ ! -f "$_hooks_target" ]; then
    if ! cp -- "$_hooks_source" "$_hooks_target"; then
      log_error "hooks: cp inicial falhou para $_hooks_target"
      return 1
    fi
    log_info "hooks: $_hooks_target criado a partir de $_hooks_source"
    return 0
  fi

  # Caso 2: target existe -> jq merge (target vence)
  # Backup defensivo. test -f guard ja garantiu existencia.
  if ! cp -- "$_hooks_target" "${_hooks_target}.bak"; then
    log_error "hooks: backup de $_hooks_target falhou — abortando sem merge"
    return 1
  fi

  _hooks_tmp=$(mktemp -- "${_hooks_target_dir}/.cstk-merge.XXXXXX") || {
    log_error "hooks: mktemp em $_hooks_target_dir falhou"
    return 1
  }

  # jq -s slurp: le ambos como array; .[0] * .[1] = merge recursivo, segundo vence.
  # Source primeiro, target segundo => target vence em conflitos.
  if ! jq -s '.[0] * .[1]' -- "$_hooks_source" "$_hooks_target" > "$_hooks_tmp" 2>/dev/null; then
    log_error "hooks: jq merge falhou (JSON invalido em source ou target?)"
    rm -f -- "$_hooks_tmp"
    return 1
  fi

  if ! mv -f -- "$_hooks_tmp" "$_hooks_target"; then
    log_error "hooks: mv atomico falhou para $_hooks_target"
    rm -f -- "$_hooks_tmp"
    return 1
  fi

  log_info "hooks: $_hooks_target mesclado (backup em ${_hooks_target}.bak)"
  return 0
}

# merge_settings_append_hook TARGET SOURCE EVENT [NO_BACKUP]
#
# Merge ADITIVO de UM hook do SOURCE dentro de TARGET.hooks[EVENT]. NAO
# reusa merge_settings (jq '*' generico): jq's `*` NAO faz merge recursivo
# de ARRAYS — quando os dois lados tem `.hooks.<EVENT>` como array, o
# SEGUNDO operando (target) vence POR INTEIRO, descartando o hook do cstk
# (verificado empiricamente: `jq -s '.[0]*.[1]'` com dois arrays sempre
# devolve o array do segundo operando, nunca uma uniao). Acontece em dois
# casos: hook opt-in mesclado depois do snippet base (mesmo EVENT ja
# populado pelos obrigatorios) e evento que o operador ja usa com hooks
# proprios (ex.: um SessionStart do time).
#
# Estrategia: le de SOURCE o primeiro grupo de `.hooks[EVENT]` (matcher
# opcional + primeiro hook). Acha (ou cria) o grupo de MESMO matcher em
# TARGET (grupo sem matcher casa grupo sem matcher) e APPENDA o objeto de
# hook inteiro (preserva timeout/onFailure), dedup por `.command`
# (idempotente — reinstalar nao duplica). jq obrigatorio (mesmo carve-out
# de merge_settings); target inexistente apenas copia o source.
#
# NO_BACKUP=1: nao regrava <target>.bak. Usado por apply_guard_hooks quando
# o merge base da MESMA execucao ja salvou o original do operador em .bak —
# um segundo backup aqui guardaria o estado intermediario e perderia o
# original.
merge_settings_append_hook() {
  if [ "$#" -lt 3 ] || [ "$#" -gt 4 ]; then
    log_error "hooks: merge_settings_append_hook espera 3 ou 4 argumentos (target, source, event, [no_backup])"
    return 2
  fi
  _hooks_target=$1
  _hooks_source=$2
  _hooks_event=$3
  _hooks_nobak=${4:-0}

  if ! detect_jq; then
    log_error "hooks: merge_settings_append_hook exige jq (carve-out 1.1.0); use print_paste_block como fallback"
    return 1
  fi
  if [ ! -f "$_hooks_source" ]; then
    log_error "hooks: source JSON nao encontrado: $_hooks_source"
    return 1
  fi

  _hooks_target_dir=$(dirname -- "$_hooks_target")
  if [ ! -d "$_hooks_target_dir" ]; then
    if ! mkdir -p -- "$_hooks_target_dir"; then
      log_error "hooks: nao consegui criar dir pai de $_hooks_target"
      return 1
    fi
  fi

  # Caso 1: target nao existe -> apenas copia source (ja e um settings.json
  # minimo valido, mesmo caso 1 de merge_settings).
  if [ ! -f "$_hooks_target" ]; then
    if ! cp -- "$_hooks_source" "$_hooks_target"; then
      log_error "hooks: cp inicial falhou para $_hooks_target"
      return 1
    fi
    log_info "hooks: $_hooks_target criado a partir de $_hooks_source"
    return 0
  fi

  if ! _hooks_group=$(jq -ce --arg ev "$_hooks_event" \
        '.hooks[$ev][0] | select(.hooks[0].command | type == "string")
         | {matcher: (.matcher // null), hook: .hooks[0]}' -- "$_hooks_source" 2>/dev/null); then
    log_error "hooks: source $_hooks_source nao tem o formato esperado (hooks.$_hooks_event[0].hooks[0].command)"
    return 1
  fi

  # Caso 2: target existe -> backup defensivo + append idempotente.
  if [ "$_hooks_nobak" != 1 ] && ! cp -- "$_hooks_target" "${_hooks_target}.bak"; then
    log_error "hooks: backup de $_hooks_target falhou — abortando sem merge"
    return 1
  fi

  _hooks_tmp=$(mktemp -- "${_hooks_target_dir}/.cstk-merge.XXXXXX") || {
    log_error "hooks: mktemp em $_hooks_target_dir falhou"
    return 1
  }

  if ! jq --arg ev "$_hooks_event" --argjson g "$_hooks_group" '
    ($g.hook.command) as $cmd
    | def newgroup: (if $g.matcher == null then {} else {matcher: $g.matcher} end) + {hooks: [$g.hook]};
    .hooks[$ev] = ((.hooks[$ev] // [])
      | if any(.[]; (.matcher // null) == $g.matcher) then
          map(
            if (.matcher // null) == $g.matcher then
              .hooks = (
                (.hooks // []) as $eh
                | if ($eh | map(.command) | index($cmd)) then $eh
                  else $eh + [$g.hook]
                  end
              )
            else . end
          )
        else
          . + [newgroup]
        end)
  ' -- "$_hooks_target" > "$_hooks_tmp" 2>/dev/null; then
    log_error "hooks: jq append falhou (JSON invalido em target?)"
    rm -f -- "$_hooks_tmp"
    return 1
  fi

  if ! mv -f -- "$_hooks_tmp" "$_hooks_target"; then
    log_error "hooks: mv atomico falhou para $_hooks_target"
    rm -f -- "$_hooks_tmp"
    return 1
  fi
  return 0
}

# merge_settings_ensure_hooks TARGET SOURCE [NO_BACKUP]
#
# Garante que TODO hook de TODO evento de SOURCE.hooks esteja registrado em
# TARGET (issue #272). Roda depois do merge_settings base: o `*` do jq faz o
# array de um evento que o operador ja usa vencer POR INTEIRO, e os hooks do
# cstk daquele evento sumiam calados (caso real: PostToolUse/"*" so com o
# loose-usage descartava o posttooluse-tool-call-tick.sh). Para cada hook do
# SOURCE: se o `.command` ja aparece em QUALQUER grupo do evento, nada muda
# (idempotente; nao duplica um registro com matcher antigo, que
# _widen_guard_matcher_in migra depois); senao appenda o objeto inteiro no
# grupo de mesmo matcher, ou cria o grupo. Target inexistente: no-op (o
# merge base ja o criou a partir do source). NO_BACKUP=1: nao regrava .bak
# (mesma regra de merge_settings_append_hook).
merge_settings_ensure_hooks() {
  if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
    log_error "hooks: merge_settings_ensure_hooks espera 2 ou 3 argumentos (target, source, [no_backup])"
    return 2
  fi
  _hooks_target=$1
  _hooks_source=$2
  _hooks_nobak=${3:-0}

  if ! detect_jq; then
    log_error "hooks: merge_settings_ensure_hooks exige jq (carve-out 1.1.0); use print_paste_block como fallback"
    return 1
  fi
  if [ ! -f "$_hooks_source" ]; then
    log_error "hooks: source JSON nao encontrado: $_hooks_source"
    return 1
  fi
  [ -f "$_hooks_target" ] || return 0

  _hooks_filter='
    def addhook($ev; $m; $h):
      (.hooks[$ev] // []) as $groups
      | if any($groups[]?; any(.hooks[]?; .command == $h.command)) then .
        elif any($groups[]?; (.matcher // null) == $m) then
          .hooks[$ev] = ($groups | map(
            if (.matcher // null) == $m then .hooks = ((.hooks // []) + [$h]) else . end))
        else
          .hooks[$ev] = ($groups + [(if $m == null then {} else {matcher: $m} end) + {hooks: [$h]}])
        end;
    reduce ($src[0].hooks // {} | to_entries[]
            | .key as $ev | .value[]? | (.matcher // null) as $m
            | .hooks[]? | select((.command | type) == "string")
            | {ev: $ev, m: $m, h: .}) as $x
      (.; addhook($x.ev; $x.m; $x.h))'

  # Nada a acrescentar: nao reescreve o arquivo (nem o .bak).
  if jq -e --slurpfile src "$_hooks_source" "($_hooks_filter) == ." -- "$_hooks_target" >/dev/null 2>&1; then
    return 0
  fi

  _hooks_target_dir=$(dirname -- "$_hooks_target")
  if [ "$_hooks_nobak" != 1 ] && ! cp -- "$_hooks_target" "${_hooks_target}.bak"; then
    log_error "hooks: backup de $_hooks_target falhou — abortando sem merge"
    return 1
  fi
  _hooks_tmp=$(mktemp -- "${_hooks_target_dir}/.cstk-merge.XXXXXX") || {
    log_error "hooks: mktemp em $_hooks_target_dir falhou"
    return 1
  }
  if ! jq --slurpfile src "$_hooks_source" "$_hooks_filter" -- "$_hooks_target" > "$_hooks_tmp" 2>/dev/null; then
    log_error "hooks: jq ensure falhou (JSON invalido em source ou target?)"
    rm -f -- "$_hooks_tmp"
    return 1
  fi
  if ! mv -f -- "$_hooks_tmp" "$_hooks_target"; then
    log_error "hooks: mv atomico falhou para $_hooks_target"
    rm -f -- "$_hooks_tmp"
    return 1
  fi
  log_info "hooks: hooks obrigatorios ausentes acrescentados em $_hooks_target"
  return 0
}

# merge_settings_loose_usage TARGET SOURCE — append do hook OPT-IN de
# consumo avulso (posttooluse-loose-usage.sh, feature loose-usage-capture
# task 3.3) no grupo PostToolUse de matcher "*", depois do snippet base.
merge_settings_loose_usage() {
  if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
    log_error "hooks: merge_settings_loose_usage espera 2 ou 3 argumentos (target, source, [no_backup])"
    return 2
  fi
  merge_settings_append_hook "$1" "$2" PostToolUse "${3:-0}" || return $?
  log_info "hooks: $1 mesclado com hook opt-in de consumo avulso (backup em ${1}.bak)"
  return 0
}

# print_paste_block: fallback quando jq ausente. Imprime em stderr o JSON
# do source com instrucao clara de onde colar. NUNCA modifica o filesystem.
print_paste_block() {
  if [ "$#" -ne 2 ]; then
    log_error "hooks: print_paste_block espera 2 argumentos (target, source)"
    return 2
  fi
  _pb_target=$1
  _pb_source=$2
  if [ ! -f "$_pb_source" ]; then
    log_error "hooks: source JSON nao encontrado: $_pb_source"
    return 1
  fi
  {
    printf '\n'
    printf '# Hooks to merge manually into %s:\n' "$_pb_target"
    printf '#   1. Abra (ou crie) %s\n' "$_pb_target"
    printf '#   2. Cole o bloco abaixo dentro do objeto raiz, mesclando\n'
    printf '#      chaves existentes manualmente em caso de conflito.\n'
    printf '#   3. Instale jq para automatizar este passo no proximo install.\n'
    printf '# ----- BEGIN PAYLOAD -----\n'
    cat -- "$_pb_source"
    printf '\n# ----- END PAYLOAD -----\n'
  } >&2
  return 0
}

# _retire_agent_usage_hook <dest_claude_root>
#
# Aposenta o hook legado posttooluse-agent-usage.sh (PostToolUse/Agent). Com
# subagentes rodando em background por default, o PostToolUse do Agent
# dispara no LANCAMENTO do spawn — o tool_response nao traz uso, e toda linha
# do sidecar saia `indisponivel` (observado em todas as execucoes desde
# 2026-07-28). O consumo por onda ja vem do OTel (otel-usage.sh).
#
# O merge_settings e "target vence": sem esta limpeza, projetos provisionados
# antes continuariam com o registro antigo apontando para a copia antiga do
# script. Remove, SO no arquivo de registro alvo (<settings_basename>: o
# mesmo que apply_guard_hooks esta escrevendo — com --local, o settings.json
# versionado do time NUNCA e tocado), as entradas cujo command termina em
# /.claude/hooks/posttooluse-agent-usage.sh (grupos que ficam vazios saem
# junto; hooks de terceiros intactos). A copia do script so e apagada quando
# NENHUM dos dois arquivos de registro a referencia mais — senao o registro
# restante apontaria para um script inexistente. Best-effort: nunca muda a
# palavra de estado de apply_guard_hooks.
_retire_agent_usage_in() {
  _raui_settings=$1
  [ -f "$_raui_settings" ] || return 0
  grep -Fq -- 'posttooluse-agent-usage.sh' "$_raui_settings" 2>/dev/null || return 0
  if ! detect_jq; then
    log_warn "hooks: $_raui_settings ainda registra o hook aposentado posttooluse-agent-usage.sh — remova a entrada manualmente (jq ausente)"
    return 0
  fi
  _raui_tmp=$(mktemp -- "$(dirname -- "$_raui_settings")/.cstk-retire.XXXXXX") || return 0
  if jq --arg re '/\.claude/hooks/posttooluse-agent-usage\.sh"?$' '
    if (.hooks.PostToolUse | type) == "array" then
      .hooks.PostToolUse |= (map(
          .hooks |= map(select(((.command // "") | test($re)) | not))
        ) | map(select((.hooks | length) > 0)))
    else . end
  ' -- "$_raui_settings" > "$_raui_tmp" 2>/dev/null \
     && cp -- "$_raui_settings" "${_raui_settings}.bak" \
     && mv -f -- "$_raui_tmp" "$_raui_settings"; then
    log_info "hooks: registro do hook aposentado posttooluse-agent-usage.sh removido de $_raui_settings (backup em ${_raui_settings}.bak)"
  else
    rm -f -- "$_raui_tmp"
    log_warn "hooks: nao consegui remover o registro do hook aposentado de $_raui_settings (demais hooks intactos)"
  fi
  return 0
}

_retire_agent_usage_hook() {
  _rau_root=$1
  _retire_agent_usage_in "$_rau_root/${2:-settings.json}"
  _rau_still=""
  for _rau_settings in "$_rau_root/settings.json" "$_rau_root/settings.local.json"; do
    [ -f "$_rau_settings" ] && grep -Fq -- 'posttooluse-agent-usage.sh' "$_rau_settings" 2>/dev/null \
      && _rau_still="$_rau_settings"
  done
  if [ -n "$_rau_still" ]; then
    log_warn "hooks: $_rau_still ainda registra o hook aposentado posttooluse-agent-usage.sh — copia do script mantida; remova a entrada (ou rode 'cstk hooks install' sem --local) para aposenta-lo"
  elif [ -f "$_rau_root/hooks/posttooluse-agent-usage.sh" ]; then
    rm -f -- "$_rau_root/hooks/posttooluse-agent-usage.sh" 2>/dev/null \
      && log_info "hooks: copia do hook aposentado posttooluse-agent-usage.sh removida de $_rau_root/hooks"
  fi
  return 0
}

# _widen_guard_matcher_in <settings_file>
#
# Migra o registro do pretooluse-bash-guard.sh dos matchers antigos ("Bash",
# depois "Bash|PowerShell") para o atual, _HOOKS_GUARD_MATCHER. Historico:
# issue #228 (os orquestradores ganharam a tool PowerShell) e issue #287 (o
# guard passou a checar os caminhos de Read/Glob/Grep contra perfis de
# navegador e chaveiro). O merge_settings e "target vence" e mantem o array
# PreToolUse antigo inteiro — sem esta migracao, projetos provisionados antes
# seguiriam com o matcher velho e essas tools nao passariam pela guarda. Tira
# o guard dos grupos de matcher antigo (grupos que ficam vazios saem; hooks
# de terceiros no mesmo grupo ficam com o matcher deles) e o registra num
# grupo de matcher atual, preservando timeout. So no arquivo de registro
# alvo (mesma regra de _retire_agent_usage_in). Best-effort: nunca muda a
# palavra de estado.
_HOOKS_GUARD_MATCHER='Bash|PowerShell|Read|Glob|Grep'
_widen_guard_matcher_in() {
  _wgm_settings=$1
  [ -f "$_wgm_settings" ] || return 0
  grep -Fq -- 'pretooluse-bash-guard.sh' "$_wgm_settings" 2>/dev/null || return 0
  if ! detect_jq; then
    log_warn "hooks: confira em $_wgm_settings se o matcher do pretooluse-bash-guard.sh e \"$_HOOKS_GUARD_MATCHER\" (jq ausente)"
    return 0
  fi
  _wgm_filter='
    def isguard: ((.command // "") | test($re));
    def isold: ((.matcher // "") as $m | ["Bash", "Bash|PowerShell"] | index($m) != null);
    if (.hooks.PreToolUse | type) == "array"
       and any(.hooks.PreToolUse[]; isold and any(.hooks[]?; isguard)) then
      first(.hooks.PreToolUse[] | select(isold) | .hooks[] | select(isguard)) as $g
      | .hooks.PreToolUse |= (map(
            if isold then .hooks |= map(select(isguard | not)) else . end
          ) | map(select((.hooks | length) > 0)))
      | if any(.hooks.PreToolUse[]; .matcher == $new and any(.hooks[]?; isguard)) then .
        else .hooks.PreToolUse += [{"matcher": $new, "hooks": [$g]}] end
    else . end'
  _wgm_re='/\.claude/hooks/pretooluse-bash-guard\.sh"?$'
  jq -e --arg re "$_wgm_re" 'any(.hooks.PreToolUse[]?; ((.matcher // "") as $m | ["Bash", "Bash|PowerShell"] | index($m) != null) and any(.hooks[]?; (.command // "") | test($re)))' \
    -- "$_wgm_settings" >/dev/null 2>&1 || return 0
  _wgm_tmp=$(mktemp -- "$(dirname -- "$_wgm_settings")/.cstk-matcher.XXXXXX") || return 0
  if jq --arg re "$_wgm_re" --arg new "$_HOOKS_GUARD_MATCHER" "$_wgm_filter" -- "$_wgm_settings" > "$_wgm_tmp" 2>/dev/null \
     && cp -- "$_wgm_settings" "${_wgm_settings}.bak" \
     && mv -f -- "$_wgm_tmp" "$_wgm_settings"; then
    log_info "hooks: matcher do pretooluse-bash-guard.sh migrado para \"$_HOOKS_GUARD_MATCHER\" em $_wgm_settings (backup em ${_wgm_settings}.bak)"
  else
    rm -f -- "$_wgm_tmp"
    log_warn "hooks: nao consegui migrar o matcher do pretooluse-bash-guard.sh em $_wgm_settings (demais hooks intactos)"
  fi
  return 0
}

# _hooks_claude_version_gate -> 0 se o `claude` no PATH e >= 2.1.332
# (piso do evento PreSkillShellCommand); 1 se detectado e abaixo do piso;
# 2 se indetectavel. Assinala _HOOKS_CLAUDE_VERSION ("" se indetectavel).
# Formato observado de `claude --version`: "2.1.332 (Claude Code)".
_hooks_claude_version_gate() {
  _HOOKS_CLAUDE_VERSION=""
  command -v claude >/dev/null 2>&1 || return 2
  _hcv_raw=$(claude --version 2>/dev/null | sed -n '1s/^\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\).*/\1/p')
  [ -n "$_hcv_raw" ] || return 2
  _HOOKS_CLAUDE_VERSION=$_hcv_raw
  _hcv_ma=${_hcv_raw%%.*}
  _hcv_rest=${_hcv_raw#*.}
  _hcv_mi=${_hcv_rest%%.*}
  _hcv_pa=${_hcv_rest#*.}
  if [ "$_hcv_ma" -ne 2 ]; then
    [ "$_hcv_ma" -gt 2 ] && return 0
    return 1
  fi
  if [ "$_hcv_mi" -ne 1 ]; then
    [ "$_hcv_mi" -gt 1 ] && return 0
    return 1
  fi
  [ "$_hcv_pa" -ge 332 ] && return 0
  return 1
}

# apply_guard_hooks <src_dir> <dest_claude_root> <dry_run>
#
# Provisiona os hooks de execucao 00c num projeto-alvo:
#   1. Copia <src_dir>/pretooluse-bash-guard.sh para
#      <dest_claude_root>/hooks/pretooluse-bash-guard.sh (chmod +x) —
#      enforced-guards US1, FR-004, research.md Decision 9.
#   1b. Copia <src_dir>/posttooluse-tool-call-tick.sh (metrica de tool
#      calls por onda, sidecar tool-call-ticks.log) quando presente no
#      catalogo. BEST-EFFORT: ausencia (catalogo antigo) ou falha de cp
#      NAO muda a palavra de estado nem aborta — e metrica, nao guarda.
#   1c. APOSENTA o hook legado posttooluse-agent-usage.sh (ver
#      _retire_agent_usage_hook): remove o registro e a copia deixados por
#      provisionamentos anteriores. BEST-EFFORT.
#   1d. Migra o matcher do guard de "Bash" ou "Bash|PowerShell" para
#      _HOOKS_GUARD_MATCHER em registros anteriores
#      (_widen_guard_matcher_in). BEST-EFFORT.
#   2. Mescla <src_dir>/settings.snippet.json em
#      <dest_claude_root>/settings.json via merge_settings (jq) ou
#      print_paste_block (fallback sem jq) — mesma mecanica ja testada dos
#      hooks language-*, nenhum mecanismo de distribuicao novo (FR-017).
#   3. SOMENTE quando <with_loose_usage>=1 (opt-in, default 0 — feature
#      loose-usage-capture task 3.3): copia
#      <src_dir>/posttooluse-loose-usage.sh e mescla (append idempotente,
#      via merge_settings_loose_usage) <src_dir>/settings.loose-usage.snippet.json.
#      Best-effort — falha aqui NUNCA muda a palavra de estado nem os
#      hooks obrigatorios (dec-008/FR-006).
#
# <src_dir> = diretorio contendo pretooluse-bash-guard.sh +
# settings.snippet.json (tipicamente <catalog>/skills/agente-00c-runtime/hooks,
# tanto no install quanto no update — cada caller resolve o catalog dir
# apropriado e passa aqui; esta funcao e agnostica a install vs update).
#
# dry_run=1: so reporta via log_info, nao escreve nada no disco.
#
# Chamador e responsavel por decidir SE deve chamar (skill agente-00c-runtime
# resolvida para instalacao/atualizacao E escopo=project — Decision 9 diz
# que --scope global sempre pula, mesma regra ja aplicada a language-*).
#
# Retorno: imprime em stdout UMA palavra de estado (sem newline extra),
# SEMPRE derivada dos hooks OBRIGATORIOS (o opt-in de item 3 nunca altera
# esta palavra — best-effort separado):
#   merged           — settings.json mesclado via jq
#   paste-instructed — jq ausente, bloco impresso em stderr p/ colar manual
#   hooks-only       — script copiado mas settings.snippet.json ausente
#   not-applicable   — <src_dir> ou o proprio script ausente (skill nao
#                      trouxe hooks/ nesta instalacao — nao e erro)
#   error            — falha de I/O (mkdir/cp/merge)
apply_guard_hooks() {
  if [ "$#" -lt 3 ] || [ "$#" -gt 6 ]; then
    log_error "hooks: apply_guard_hooks espera 3 a 6 argumentos (src_dir, dest_claude_root, dry_run, [with_loose_usage], [settings_basename], [with_skill_shell])"
    printf '%s' "error"
    return 2
  fi
  _agh_src=$1
  _agh_dest_root=$2
  _agh_dry_run=$3
  _agh_with_loose=${4:-0}
  # 5o arg (issue #135): basename do arquivo de REGISTRO dentro de
  # <dest_claude_root>. Default `settings.json` (comportamento historico);
  # `settings.local.json` via `cstk hooks install --local` — o Claude Code
  # SOMA hooks entre escopos e o arquivo local costuma estar gitignored,
  # entao o registro liga os hooks so para o operador sem tocar o
  # settings.json versionado do time. Os SCRIPTS continuam em
  # <dest_claude_root>/hooks/ nos dois casos.
  _agh_settings_name=${5:-settings.json}
  # 6o arg (issue #251): opt-in do registro PreSkillShellCommand -> o mesmo
  # pretooluse-bash-guard.sh. Default 0. Nunca muda a palavra de estado.
  _agh_with_skill_shell=${6:-0}
  case "$_agh_settings_name" in
    settings.json|settings.local.json) ;;
    *)
      log_error "hooks: settings_basename invalido: $_agh_settings_name (use settings.json ou settings.local.json)"
      printf '%s' "error"
      return 2
      ;;
  esac

  if [ ! -d "$_agh_src" ]; then
    log_warn "hooks: guard-hooks source ausente: $_agh_src"
    printf '%s' "not-applicable"
    return 0
  fi

  _agh_hook_script="$_agh_src/pretooluse-bash-guard.sh"
  _agh_snippet="$_agh_src/settings.snippet.json"
  _agh_hooks_dst="$_agh_dest_root/hooks"
  _agh_settings_dst="$_agh_dest_root/$_agh_settings_name"

  if [ ! -f "$_agh_hook_script" ]; then
    log_warn "hooks: pretooluse-bash-guard.sh ausente em $_agh_src"
    printf '%s' "not-applicable"
    return 0
  fi

  _agh_tick_script="$_agh_src/posttooluse-tool-call-tick.sh"
  _agh_wakeup_script="$_agh_src/sessionstart-wakeup-check.sh"
  _agh_skill_snippet="$_agh_src/settings.skill-shell-guard.snippet.json"
  _agh_loose_script="$_agh_src/posttooluse-loose-usage.sh"
  _agh_loose_snippet="$_agh_src/settings.loose-usage.snippet.json"

  if [ "$_agh_dry_run" = 1 ]; then
    log_info "[dry-run] guard-hooks: copiaria $_agh_hook_script -> $_agh_hooks_dst/pretooluse-bash-guard.sh"
    if [ -f "$_agh_tick_script" ]; then
      log_info "[dry-run] guard-hooks: copiaria $_agh_tick_script -> $_agh_hooks_dst/posttooluse-tool-call-tick.sh"
    fi
    if [ -f "$_agh_wakeup_script" ]; then
      log_info "[dry-run] guard-hooks: copiaria $_agh_wakeup_script -> $_agh_hooks_dst/sessionstart-wakeup-check.sh"
    fi
    if [ "$_agh_with_skill_shell" = 1 ] && [ -f "$_agh_skill_snippet" ]; then
      log_info "[dry-run] guard-hooks: registraria (append) PreSkillShellCommand -> pretooluse-bash-guard.sh em $_agh_settings_dst (opt-in --with-skill-shell-guard; exige Claude Code >= 2.1.332)"
    fi
    if [ -f "$_agh_hooks_dst/posttooluse-agent-usage.sh" ]; then
      log_info "[dry-run] guard-hooks: removeria o hook aposentado posttooluse-agent-usage.sh (script + registro)"
    fi
    if [ -f "$_agh_settings_dst" ] && grep -Fq -- 'pretooluse-bash-guard.sh' "$_agh_settings_dst" 2>/dev/null; then
      log_info "[dry-run] guard-hooks: migraria o matcher do pretooluse-bash-guard.sh para \"$_HOOKS_GUARD_MATCHER\" se ainda for antigo"
    fi
    if [ "$_agh_with_loose" = 1 ]; then
      if [ -f "$_agh_loose_script" ]; then
        log_info "[dry-run] guard-hooks: copiaria $_agh_loose_script -> $_agh_hooks_dst/posttooluse-loose-usage.sh (opt-in --with-loose-usage)"
      fi
      if [ -f "$_agh_loose_snippet" ]; then
        if detect_jq; then
          log_info "[dry-run] guard-hooks: mesclaria (append) $_agh_loose_snippet -> $_agh_settings_dst"
        else
          log_info "[dry-run] guard-hooks: imprimiria paste-block do hook opt-in (jq ausente)"
        fi
      fi
    fi
    if [ -f "$_agh_snippet" ]; then
      if detect_jq; then
        log_info "[dry-run] guard-hooks: mesclaria $_agh_snippet -> $_agh_settings_dst (jq)"
        printf '%s' "merged"
      else
        log_info "[dry-run] guard-hooks: imprimiria paste-block (jq ausente)"
        printf '%s' "paste-instructed"
      fi
    else
      printf '%s' "hooks-only"
    fi
    return 0
  fi

  if ! mkdir -p -- "$_agh_hooks_dst" 2>/dev/null; then
    log_error "hooks: nao consegui criar $_agh_hooks_dst"
    printf '%s' "error"
    return 0
  fi
  if ! cp -- "$_agh_hook_script" "$_agh_hooks_dst/pretooluse-bash-guard.sh"; then
    log_error "hooks: cp de pretooluse-bash-guard.sh falhou"
    printf '%s' "error"
    return 0
  fi
  chmod +x -- "$_agh_hooks_dst/pretooluse-bash-guard.sh" 2>/dev/null || :
  log_info "hooks: pretooluse-bash-guard.sh provisionado em $_agh_hooks_dst"

  # Hook de metrica (best-effort): falha aqui nunca degrada o provisionamento
  # do guard — subcontagem de tool_calls e aceitavel, guard ausente nao.
  if [ -f "$_agh_tick_script" ]; then
    if cp -- "$_agh_tick_script" "$_agh_hooks_dst/posttooluse-tool-call-tick.sh" 2>/dev/null; then
      chmod +x -- "$_agh_hooks_dst/posttooluse-tool-call-tick.sh" 2>/dev/null || :
      log_info "hooks: posttooluse-tool-call-tick.sh provisionado em $_agh_hooks_dst"
    else
      log_warn "hooks: cp de posttooluse-tool-call-tick.sh falhou — metrica de tool calls indisponivel (guard intacto)"
    fi
  fi

  # Aviso de onda agendada que nao disparou (issue #253): best-effort como a
  # metrica — so avisa, nunca e guarda.
  if [ -f "$_agh_wakeup_script" ]; then
    if cp -- "$_agh_wakeup_script" "$_agh_hooks_dst/sessionstart-wakeup-check.sh" 2>/dev/null; then
      chmod +x -- "$_agh_hooks_dst/sessionstart-wakeup-check.sh" 2>/dev/null || :
      log_info "hooks: sessionstart-wakeup-check.sh provisionado em $_agh_hooks_dst"
    else
      log_warn "hooks: cp de sessionstart-wakeup-check.sh falhou — aviso de onda perdida indisponivel (guard intacto)"
    fi
  fi

  # Hook OPT-IN de consumo avulso: copia do script e best-effort, independe
  # do settings.json e por isso pode rodar aqui. So o MERGE do snippet
  # precisa acontecer DEPOIS do merge base (bloco abaixo) — ver nota la.
  if [ "$_agh_with_loose" = 1 ]; then
    if [ -f "$_agh_loose_script" ]; then
      if cp -- "$_agh_loose_script" "$_agh_hooks_dst/posttooluse-loose-usage.sh" 2>/dev/null; then
        chmod +x -- "$_agh_hooks_dst/posttooluse-loose-usage.sh" 2>/dev/null || :
        log_info "hooks: posttooluse-loose-usage.sh provisionado em $_agh_hooks_dst (opt-in --with-loose-usage)"
      else
        log_warn "hooks: cp de posttooluse-loose-usage.sh falhou — captura de consumo avulso indisponivel (demais hooks intactos)"
      fi
    else
      log_warn "hooks: posttooluse-loose-usage.sh ausente no catalogo — --with-loose-usage sem efeito"
    fi
  fi

  _agh_state="hooks-only"
  # 1 quando o merge base desta execucao ja gravou o .bak do original do
  # operador: os appends seguintes nao o sobrescrevem com estado
  # intermediario (merge_settings_append_hook NO_BACKUP).
  _agh_nobak=0
  if [ -f "$_agh_snippet" ]; then
    if detect_jq; then
      if merge_settings "$_agh_settings_dst" "$_agh_snippet"; then
        _agh_state="merged"
        _agh_nobak=1
      else
        _agh_state="error"
      fi
    else
      print_paste_block "$_agh_settings_dst" "$_agh_snippet"
      _agh_state="paste-instructed"
    fi
  else
    log_info "hooks: settings.snippet.json ausente em $_agh_src — so hook copiado"
  fi

  # Eventos que o operador ja usa (issues #253 e #272): o merge base acima so
  # ADICIONA a chave do evento quando o projeto ainda nao a tem; se ela ja
  # existe, o `*` do jq faz o array dele vencer e os hooks do cstk daquele
  # evento somem calados (SessionStart de um time; PostToolUse/"*" so com o
  # loose-usage, que descartava o tick). O ensure acrescenta cada hook do
  # snippet que falta, idempotente por comando (no-op quando ja registrado).
  if [ "$_agh_state" = "merged" ]; then
    merge_settings_ensure_hooks "$_agh_settings_dst" "$_agh_snippet" "$_agh_nobak" \
      || log_warn "hooks: registro de hooks obrigatorios em evento ja existente falhou (merge base intacto)"
  fi

  # Merge do snippet OPT-IN: OBRIGATORIAMENTE depois do merge base acima.
  # jq's `*` NAO faz merge recursivo de arrays — se este bloco rodasse
  # ANTES do merge base (ordem tentada originalmente), com settings.json
  # ainda inexistente, `merge_settings_loose_usage` criaria settings.json
  # SO com o snippet opt-in; o merge base seguinte entao veria
  # target.hooks.PostToolUse ja populado (so com o comando opt-in) e o
  # `jq -s '.[0]*.[1]'` do merge_settings faria TARGET vencer o array
  # inteiro — descartando o comando do tick. Rodar o append
  # DEPOIS garante que o array PostToolUse ja tem as entradas obrigatorias
  # quando o append (idempotente, por comando) acontece.
  if [ "$_agh_with_loose" = 1 ] && [ -f "$_agh_loose_snippet" ]; then
    if detect_jq; then
      if merge_settings_loose_usage "$_agh_settings_dst" "$_agh_loose_snippet" "$_agh_nobak"; then
        log_info "hooks: hook opt-in de consumo avulso registrado em $_agh_settings_dst"
      else
        log_warn "hooks: merge do hook opt-in de consumo avulso falhou (demais hooks intactos)"
      fi
    else
      print_paste_block "$_agh_settings_dst" "$_agh_loose_snippet"
    fi
  elif [ "$_agh_with_loose" = 1 ]; then
    log_warn "hooks: settings.loose-usage.snippet.json ausente no catalogo — --with-loose-usage sem registro automatico"
  fi

  # OPT-IN PreSkillShellCommand (issue #251). Fica fora do default e do
  # hooks.json do plugin porque, no Claude Code <= 2.1.331, um settings que
  # nomeia o evento abre um dialogo na inicializacao. Versao detectada abaixo
  # do piso => nao registra; versao indetectavel (claude fora do PATH, CI)
  # => registra com aviso (o pior caso e o dialogo, nunca perda de guarda).
  if [ "$_agh_with_skill_shell" = 1 ]; then
    if [ ! -f "$_agh_skill_snippet" ]; then
      log_warn "hooks: settings.skill-shell-guard.snippet.json ausente no catalogo — --with-skill-shell-guard sem efeito"
    elif ! detect_jq; then
      print_paste_block "$_agh_settings_dst" "$_agh_skill_snippet"
    else
      # if/else: sob `set -e` (cli/cstk) um retorno 1/2 como comando simples
      # abortaria o install inteiro.
      if _hooks_claude_version_gate; then _agh_gate=0; else _agh_gate=$?; fi
      case "$_agh_gate" in
        1)
          log_warn "hooks: Claude Code $_HOOKS_CLAUDE_VERSION < 2.1.332 — PreSkillShellCommand NAO registrado (o evento abriria um dialogo na inicializacao). Atualize o Claude Code e rode de novo."
          ;;
        *)
          [ -n "$_HOOKS_CLAUDE_VERSION" ] \
            || log_warn "hooks: versao do Claude Code indetectavel (claude fora do PATH?) — registrando PreSkillShellCommand; em versao <= 2.1.331 isso abre um dialogo na inicializacao"
          if merge_settings_append_hook "$_agh_settings_dst" "$_agh_skill_snippet" PreSkillShellCommand "$_agh_nobak"; then
            log_info "hooks: PreSkillShellCommand registrado em $_agh_settings_dst (shell inline de skills passa pelo bash-guard durante execucao 00c)"
          else
            log_warn "hooks: registro do PreSkillShellCommand falhou (demais hooks intactos)"
          fi
          ;;
      esac
    fi
  fi

  _retire_agent_usage_hook "$_agh_dest_root" "$_agh_settings_name"
  _widen_guard_matcher_in "$_agh_dest_root/$_agh_settings_name"

  printf '%s' "$_agh_state"
  return 0
}

# ============================================================================
# hooks_main — comando `cstk hooks install`
# ============================================================================
#
# Ref: README.md §"Hooks do runtime 00c" (o contrato do CLI foi arquivado em
#      docs/specs/_archived/cstk-cli/ e nao cobre este subcomando)
#
# PROBLEMA QUE ISTO RESOLVE
# -------------------------
# Ate 5.26.0 o UNICO caminho para provisionar os hooks 00c num projeto-alvo
# era `cstk install --scope project agente-00c-runtime`, que — alem dos 3
# hooks — copia 1 skill + 6 commands + 7 agents para dentro do repo. Ou
# seja: para ativar a guarda fail-closed de Bash o operador precisava
# duplicar 14 artefatos do catalogo global dentro de cada projeto, com o
# custo de ruido no repo (arquivos que acabam versionados) e de drift (duas
# copias do mesmo artefato para manter em sincronia).
#
# `cstk hooks install` faz SO a parte dos hooks. Nao ha regra nova aqui:
# delega integralmente a apply_guard_hooks() (mesma funcao usada por
# install.sh e update.sh), que segue sendo a fonte unica da regra de
# provisionamento.
#
# Sintaxe:
#   cstk hooks install [--project-path PATH] [--catalog DIR] [--dry-run]
#                       [--with-loose-usage]
#
#   --project-path PATH  Raiz do projeto-alvo (default: diretorio corrente).
#                        Os hooks vao para <PATH>/.claude/hooks/ e o merge
#                        acontece em <PATH>/.claude/settings.json.
#   --catalog DIR        Catalogo de origem (default: $HOME/.claude). Os
#                        hooks sao lidos de
#                        <DIR>/skills/agente-00c-runtime/hooks/.
#   --dry-run            Reporta o plano sem escrever.
#   --with-loose-usage   OPT-IN (default DESLIGADA — feature
#                        loose-usage-capture task 3.3.2): tambem provisiona
#                        posttooluse-loose-usage.sh (captura de consumo
#                        avulso fora de execucoes 00c). Sem esta flag,
#                        apply_guard_hooks() se comporta EXATAMENTE como
#                        antes (hooks obrigatorios, zero regressao).
#
# Escopo de PROJETO apenas, por construcao: os hooks so fazem sentido
# registrados no settings.json de um projeto (FR-009c — `--scope global`
# sempre pulou o provisionamento). Apontar --project-path para $HOME e
# recusado explicitamente.
#
# Exit codes:
#   0  hooks provisionados (merged) ou plano exibido em --dry-run
#   1  falha de I/O, catalogo sem hooks, ou --project-path invalido
#   2  uso incorreto

# ---------------------------------------------------------------------------
# Dedup ATIVO do registro classico quando o plugin ja proveu os hooks.
#
# Ate aqui o dedup era so PASSIVO: `hooks install` pulava o provisionamento
# ("plugin vence") e mandava o operador remover o bloco classico na mao. Um
# projeto que ja tinha o registro classico continuava com AS DUAS camadas
# ativas — o `cstk doctor` reportava `duplicated-hooks` e a remocao ficava
# como licao de casa manual, propensa a erro (editar settings.json a mao
# arrisca levar junto hook de terceiro).
#
# REGRA DURA — remover APENAS o que e do cstk: `settings.json` e do
# operador, nao do toolkit. O filtro casa exclusivamente os 4 hooks do
# runtime 00c pelo caminho do comando; qualquer outra entrada (hook proprio
# do time, telemetria da empresa, lint) e preservada, assim como todas as
# demais chaves do arquivo (permissions, env, ...). Grupos que ficarem sem
# nenhum hook sao podados, e `.hooks` inteiro so some se ficar vazio.
_HOOKS_CLASSIC_RE='/\.claude/hooks/(pretooluse-bash-guard|posttooluse-tool-call-tick|posttooluse-agent-usage|posttooluse-loose-usage|sessionstart-wakeup-check)\.sh$'

# O que sai do arquivo e SO o que o vencedor de fato registra: remover um
# hook que o vencedor nao tem desliga o hook em vez de deduplicar. Caso
# real: o `posttooluse-loose-usage.sh` (opt-in de captura de consumo avulso)
# nao esta no hooks.json do plugin por desenho; o dedup "plugin vence" o
# removia junto e a captura parava sem aviso.
#
# Hooks que o plugin registra — espelho de plugins/cstk/hooks/hooks.json
# (paridade conferida por tests/cstk/test_hooks.sh).
_HOOKS_PLUGIN_PROVIDED='pretooluse-bash-guard posttooluse-tool-call-tick sessionstart-wakeup-check'
# Hook aposentado: sai sempre, nenhum vencedor o registra e o registro
# apontaria para um script que o provisionamento ja apaga.
_HOOKS_RETIRED='posttooluse-agent-usage'

# _hooks_re_for NOMES -> regex que casa so os hooks listados (separados por
# espaco) mais os aposentados.
_hooks_re_for() {
  _hrf_alt=$(printf '%s %s' "$1" "$_HOOKS_RETIRED" | tr -s ' ' '\n' | sed '/^$/d' | sort -u | paste -sd '|' -)
  printf '/\\.claude/hooks/(%s)\\.sh$' "$_hrf_alt"
}

# _hooks_registered_in FILE -> nomes dos hooks 00c registrados em FILE
# (separados por espaco; vazio se ausente/ilegivel).
_hooks_registered_in() {
  [ -f "$1" ] || return 0
  jq --arg re "$_HOOKS_CLASSIC_RE" -r '
    [ (.hooks // {}) | to_entries[] | .value[]? | .hooks[]?
      | (.command // "") | select(test($re))
      | capture("/\\.claude/hooks/(?<n>[a-z-]+)\\.sh$").n ] | unique | join(" ")
  ' "$1" 2>/dev/null || :
}

# _hooks_classic_count SETTINGS [RE] -> imprime quantas entradas de hook do
# runtime 00c (ou as que casam RE) existem no arquivo (0 se ausente/
# ilegivel/JSON invalido).
_hooks_classic_count() {
  [ -f "$1" ] || { printf '0'; return 0; }
  jq --arg re "${2:-$_HOOKS_CLASSIC_RE}" -r '
    [ (.hooks // {}) | to_entries[] | .value[]? | .hooks[]?
      | select((.command // "") | test($re)) ] | length
  ' "$1" 2>/dev/null || printf '0'
}

# _hooks_strip_classic SETTINGS [RE] -> stdout: JSON sem as entradas do
# cstk (ou so sem as que casam RE).
_hooks_strip_classic() {
  jq --arg re "${2:-$_HOOKS_CLASSIC_RE}" '
    def is_cstk: (.command // "") | test($re);
    if has("hooks") then
      .hooks |= ( with_entries(
                    .value |= ( map(.hooks |= map(select(is_cstk | not)))
                              | map(select((.hooks | length) > 0)) ) )
                | with_entries(select((.value | length) > 0)) )
      | if (.hooks | length) == 0 then del(.hooks) else . end
    else . end
  ' "$1" 2>/dev/null
}

# _hooks_prompt_yn PERGUNTA -> 0 se y/Y/yes/sim; 1 caso contrario (inclusive
# vazio/EOF). Mesmo padrao de _setup_prompt_yn / _session_prompt_yn — vazio
# NAO remove: a acao destrutiva nunca e o default de um Enter distraido.
_hooks_prompt_yn() {
  printf '%s ' "$1" >&2
  read -r _hpy_ans 2>/dev/null || _hpy_ans=""
  case "$_hpy_ans" in
    y | Y | yes | YES | sim | SIM) return 0 ;;
    *) return 1 ;;
  esac
}

# _hooks_dedup_classic DEST DRY_RUN AUTO_REMOVE -> best-effort; SEMPRE
# retorna 0. Nenhuma falha desta rotina pode alterar o exit de
# `hooks install`: o provisionamento (ou o skip dele) ja aconteceu, e o
# dedup e higiene, nao pre-requisito.
#
# AUTO_REMOVE=1 (`--remove-classic`) remove sem perguntar — caminho para
# script/CI. Sem ele: pergunta SE houver TTY; sem TTY, mantem e avisa
# (jamais mutar settings.json de alguem sem confirmacao explicita).
#
# 4o arg (opcional, issue #135): basename do arquivo a limpar (default
# `settings.json`). 5o arg (opcional): quem "vence" na mensagem — default
# "o plugin"; `hooks install --local` passa "o registro em
# settings.local.json" (e vice-versa) para o dedup entre os DOIS arquivos
# de registro do projeto, que tambem somam e contariam cada tool call em
# dobro. 6o arg (opcional): nomes dos hooks que o vencedor registra
# (separados por espaco; default = os do plugin, _HOOKS_PLUGIN_PROVIDED).
# So esses (mais os aposentados) saem do arquivo; hook 00c que o vencedor
# nao tem fica, com aviso informativo.
_hooks_dedup_classic() {
  _hdc_dest=$1
  _hdc_dry=$2
  _hdc_auto=$3
  _hdc_settings="$_hdc_dest/${4:-settings.json}"
  _hdc_winner=${5:-o plugin}
  _hdc_names=${6-$_HOOKS_PLUGIN_PROVIDED}

  [ -f "$_hdc_settings" ] || return 0

  if ! detect_jq; then
    log_warn "hooks install: jq ausente — nao da para editar settings.json com seguranca."
    log_warn "hooks install: se houver registro classico em $_hdc_settings, remova-o a mao (duplicidade com $_hdc_winner)."
    return 0
  fi

  _hdc_re=$(_hooks_re_for "$_hdc_names")

  # Hooks 00c que ficam (o vencedor nao os registra): so informa.
  for _hdc_k in $(_hooks_registered_in "$_hdc_settings"); do
    case " $_hdc_names $_HOOKS_RETIRED " in
      *" $_hdc_k "*) ;;
      *) log_info "hooks install: $_hdc_k.sh mantido em $_hdc_settings ($_hdc_winner nao o registra; removê-lo desligaria o hook)" ;;
    esac
  done

  _hdc_n=$(_hooks_classic_count "$_hdc_settings" "$_hdc_re")
  case "$_hdc_n" in ''|0|*[!0-9]*) return 0 ;; esac

  log_warn "hooks install: $_hdc_settings ainda registra $_hdc_n hook(s) 00c pelo caminho classico — duplicidade com $_hdc_winner."

  if [ "$_hdc_dry" = 1 ]; then
    log_info "hooks install: [dry-run] removeria $_hdc_n entrada(s) do bloco classico (hooks de terceiros e demais chaves preservados)"
    return 0
  fi

  if [ "$_hdc_auto" != 1 ]; then
    if [ ! -t 0 ] && [ "${CSTK_FORCE_INTERACTIVE:-0}" != 1 ]; then
      log_warn "hooks install: sem TTY para confirmar — bloco classico MANTIDO."
      log_warn "hooks install: rode 'cstk hooks install --remove-classic' para remove-lo sem prompt."
      return 0
    fi
    if ! _hooks_prompt_yn "hooks install: remover o registro classico de $_hdc_settings? (y/N)"; then
      log_info "hooks install: bloco classico mantido a pedido — 'cstk doctor'/'cstk hooks status' seguirao reportando duplicidade"
      return 0
    fi
  fi

  _hdc_new=$(_hooks_strip_classic "$_hdc_settings" "$_hdc_re")
  if [ -z "$_hdc_new" ]; then
    log_warn "hooks install: falha ao reescrever $_hdc_settings — bloco classico MANTIDO (arquivo intacto)"
    return 0
  fi

  # Backup antes de escrever, com o mesmo nome que o dedup manual ja usava.
  if ! cp -- "$_hdc_settings" "$_hdc_settings.bak-pre-dedup" 2>/dev/null; then
    log_warn "hooks install: nao consegui gravar backup — bloco classico MANTIDO (nada e removido sem backup)"
    return 0
  fi

  _hdc_tmp=$(mktemp 2>/dev/null) || {
    log_warn "hooks install: mktemp indisponivel — bloco classico MANTIDO"
    return 0
  }
  printf '%s\n' "$_hdc_new" > "$_hdc_tmp" 2>/dev/null \
    && mv -- "$_hdc_tmp" "$_hdc_settings" 2>/dev/null || {
      rm -f -- "$_hdc_tmp" 2>/dev/null || :
      log_warn "hooks install: escrita atomica falhou — bloco classico MANTIDO"
      return 0
    }

  log_info "hooks install: registro classico removido de $_hdc_settings ($_hdc_n entrada(s)); backup em $_hdc_settings.bak-pre-dedup"
  return 0
}

_hooks_print_help() {
  cat >&2 <<'HELP'
cstk hooks — provisiona (install) e diagnostica (status) os hooks do runtime 00c.

USO:
  cstk hooks install [--project-path PATH] [--catalog DIR] [--dry-run]
                      [--with-loose-usage] [--with-skill-shell-guard]
                      [--remove-classic] [--local]
  cstk hooks status  [--project-path PATH]

Copia pretooluse-bash-guard.sh + posttooluse-tool-call-tick.sh +
sessionstart-wakeup-check.sh para <PATH>/.claude/hooks/ e mescla o bloco de
registro em
<PATH>/.claude/settings.json (via jq; sem jq, imprime o bloco para colagem
manual). Remove o hook aposentado posttooluse-agent-usage.sh (script +
registro) se um provisionamento antigo o deixou no projeto.

--local: grava o REGISTRO em <PATH>/.claude/settings.local.json em vez de
settings.json (os scripts continuam em .claude/hooks/). Para repos de
terceiros em que settings.json e versionado pelo time: o Claude Code SOMA
hooks entre escopos, entao o arquivo local (normalmente gitignored) liga
os hooks so para o operador sem tocar o arquivo compartilhado. Idempotente
como o fluxo padrao. Se o OUTRO arquivo (settings.json sem --local;
settings.local.json com --local) ja registrar os hooks 00c, os dois ficam
ativos e cada tool call e contada em dobro — o comando avisa e oferece a
remocao (mesmo dedup do plugin; --remove-classic remove sem perguntar).
Dica para nao sujar o git status do cliente com os scripts:
  printf '.claude/hooks/\n.claude/settings.local.json\n.claude/*.bak\n.claude/*.bak-pre-dedup\n' >> .git/info/exclude
Os dois padroes .bak cobrem os backups que o PROPRIO comando gera: ao
mesclar o registro (settings.json.bak / settings.local.json.bak) e ao
deduplicar (settings.json.bak-pre-dedup). Sem eles o backup fica visivel no
git status do cliente e entra num `git add -A` distraido — exatamente o que
a dica existe para evitar (issue #163).

status: diagnostico READ-ONLY (exit 0 sempre) — para cada hook 00c,
script presente em .claude/hooks/ e em QUAL arquivo esta o registro
(settings.json | settings.local.json | both | plugin | none).

--with-loose-usage (opt-in, default DESLIGADA): tambem provisiona
posttooluse-loose-usage.sh, hook que captura consumo avulso (fora de
execucoes agente-00c/feature-00c) num sidecar local. Sem a flag,
comportamento identico a antes desta opcao existir.
ATENCAO (issue #162): provisionar o hook NAO basta — ele gateia em
CSTK_OTEL_ENDPOINT (Passo 1) e sai 0 mudo sem ela, entao a captura fica
INERTE e `cstk usage` responde "nao medido". A variavel precisa existir no
ambiente do processo `claude` (wrapper de `cstk help telemetry`, ou export
manual). Diferente do custo por onda, aqui NAO ha porta default de
fallback. Para conferir:
  guard-hooks-status.sh check --projeto-alvo-path PATH --include-loose-usage
  -> 5a coluna endpoint-set (armado) | endpoint-unset (inerte)

Quando o plugin 'cstk' ja prove os hooks, o provisionamento classico e
pulado (dedup, plugin vence). Se AINDA houver registro classico no
settings.json do projeto, os dois caminhos ficam ativos ao mesmo tempo;
o comando entao PERGUNTA se pode remover o registro classico. Remove
apenas as entradas dos hooks 00c — hooks de terceiros e demais chaves do
arquivo sao preservados — e grava backup em settings.json.bak-pre-dedup.

--with-skill-shell-guard (opt-in, default DESLIGADA; Claude Code >= 2.1.332):
registra tambem o evento PreSkillShellCommand apontando para o mesmo
pretooluse-bash-guard.sh. Durante execucao 00c ativa, o comando shell
inline de uma skill/command (!`<cmd>`) passa pelas mesmas regras do
bash-guard antes de rodar; recusado, a skill carrega sem a saida dele. Fora
de execucao ativa, nada muda. Nao entra no default porque o Claude Code
<= 2.1.331 abre um dialogo na inicializacao quando um settings nomeia o
evento: versao detectada abaixo do piso = nao registra.

sessionstart-wakeup-check.sh (sempre provisionado): ao abrir uma sessao
NOVA no projeto, avisa se uma onda agendada de agente-00c/feature-00c nao
disparou (o agendamento vive na sessao que o criou) e indica o resume. So
avisa; nunca retoma nem escreve no state.

--remove-classic: remove sem perguntar (script/CI). Sem TTY e sem essa
flag, o bloco e MANTIDO com aviso: settings.json e do operador e nao e
alterado sem confirmacao explicita. Sai so o que o vencedor (plugin ou o
outro arquivo de registro) tambem registra: o opt-in
posttooluse-loose-usage.sh, que o plugin nao traz, fica.

Diferenca para `cstk install --scope project agente-00c-runtime`: aquele
comando tambem duplica skill+commands+agents dentro do repo; este toca
APENAS os hooks e o settings.json.

Para conferir o estado atual sem escrever nada:
  guard-hooks-status.sh check --projeto-alvo-path PATH
HELP
}

# ============================================================================
# _hooks_status_main — comando `cstk hooks status` (issue #135)
# ============================================================================
# Diagnostico READ-ONLY do provisionamento classico + registro num projeto:
# para cada hook 00c (3 obrigatorios + loose-usage opt-in), se o script
# esta em <PATH>/.claude/hooks/ e em QUAL arquivo esta o registro —
# settings.json, settings.local.json, both (duplicado: cada tool call
# contada em dobro), plugin (hooks.json do plugin cstk habilitado) ou
# none. Existe porque `--local` cria um segundo lugar possivel para o
# registro e o operador precisa enxergar onde ele esta sem abrir JSON na
# mao. Nunca escreve nada; exit 0 sempre (consulta respondida, nao
# veredito) — exit 2 so em uso incorreto.
_hooks_status_main() {
  _hs_project_path="."
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --project-path)
        [ "$#" -ge 2 ] || { log_error "hooks status: --project-path exige valor"; return 2; }
        _hs_project_path=$2; shift 2 ;;
      --project-path=*) _hs_project_path=${1#--project-path=}; shift ;;
      -h|--help) _hooks_print_help; return 0 ;;
      *) log_error "hooks status: flag desconhecida: $1"; return 2 ;;
    esac
  done
  if [ ! -d "$_hs_project_path" ]; then
    log_error "hooks status: --project-path nao e diretorio: $_hs_project_path"
    return 1
  fi
  _hs_abs=$(CDPATH= cd -- "$_hs_project_path" 2>/dev/null && pwd -P) \
    || { log_error "hooks status: nao consegui resolver $_hs_project_path"; return 1; }
  _hs_dest="$_hs_abs/.claude"
  _hs_settings="$_hs_dest/settings.json"
  _hs_local="$_hs_dest/settings.local.json"

  _hs_plugin=0
  if plugin_enabled cstk && plugin_hooks_present cstk; then
    _hs_plugin=1
  fi

  printf 'hooks status: %s\n' "$_hs_dest"
  printf '  plugin cstk (hooks.json): %s\n' "$([ "$_hs_plugin" = 1 ] && printf 'habilitado' || printf 'nao')"
  printf '  arquivo settings.json:        %s\n' "$([ -f "$_hs_settings" ] && printf 'presente' || printf 'ausente')"
  printf '  arquivo settings.local.json:  %s\n' "$([ -f "$_hs_local" ] && printf 'presente' || printf 'ausente')"

  _hs_dup=0
  _hs_none=0
  # Por hook: veio no hooks.json do plugin? e obrigatorio (guarda/metrica)?
  # loose-usage e opt-in e nunca vem no plugin; o aviso de SessionStart
  # (issue #253) vem no plugin mas nao e guarda — projeto provisionado antes
  # dele nao conta como "sem guarda".
  for _hs_hook in pretooluse-bash-guard.sh posttooluse-tool-call-tick.sh sessionstart-wakeup-check.sh posttooluse-loose-usage.sh; do
    case "$_hs_hook" in
      posttooluse-loose-usage.sh) _hs_in_plugin=0; _hs_required=0; _hs_tag=" (opt-in)" ;;
      sessionstart-wakeup-check.sh) _hs_in_plugin=1; _hs_required=0; _hs_tag=" (aviso)" ;;
      *) _hs_in_plugin=1; _hs_required=1; _hs_tag="" ;;
    esac
    if [ -f "$_hs_dest/hooks/$_hs_hook" ]; then _hs_script="present"; else _hs_script="missing"; fi
    _hs_in_p=0; _hs_in_l=0
    [ -f "$_hs_settings" ] && grep -Fq -- "$_hs_hook" "$_hs_settings" 2>/dev/null && _hs_in_p=1
    [ -f "$_hs_local" ] && grep -Fq -- "$_hs_hook" "$_hs_local" 2>/dev/null && _hs_in_l=1
    if [ "$_hs_in_p" = 1 ] && [ "$_hs_in_l" = 1 ]; then
      _hs_reg="both"; _hs_dup=$((_hs_dup + 1))
    elif [ "$_hs_in_p" = 1 ]; then _hs_reg="settings.json"
    elif [ "$_hs_in_l" = 1 ]; then _hs_reg="settings.local.json"
    elif [ "$_hs_plugin" = 1 ] && [ "$_hs_in_plugin" = 1 ]; then _hs_reg="plugin"
    else
      _hs_reg="none"
      [ "$_hs_required" = 1 ] && _hs_none=$((_hs_none + 1))
    fi
    if [ "$_hs_plugin" = 1 ] && [ "$_hs_in_plugin" = 1 ] \
       && { [ "$_hs_in_p" = 1 ] || [ "$_hs_in_l" = 1 ]; }; then
      _hs_reg="$_hs_reg+plugin"; _hs_dup=$((_hs_dup + 1))
    fi
    printf '  %-32s script=%-7s registro=%s%s\n' "$_hs_hook" "$_hs_script" "$_hs_reg" "$_hs_tag"
  done

  # PreSkillShellCommand (issue #251, opt-in): mesmo script do guard, entao o
  # grep por nome acima nao distingue — olha a chave do evento.
  _hs_ssg_p=0; _hs_ssg_l=0
  [ -f "$_hs_settings" ] && jq -e '.hooks.PreSkillShellCommand | length > 0' "$_hs_settings" >/dev/null 2>&1 && _hs_ssg_p=1
  [ -f "$_hs_local" ] && jq -e '.hooks.PreSkillShellCommand | length > 0' "$_hs_local" >/dev/null 2>&1 && _hs_ssg_l=1
  if [ "$_hs_ssg_p" = 1 ] && [ "$_hs_ssg_l" = 1 ]; then _hs_ssg="both"
  elif [ "$_hs_ssg_p" = 1 ]; then _hs_ssg="settings.json"
  elif [ "$_hs_ssg_l" = 1 ]; then _hs_ssg="settings.local.json"
  else _hs_ssg="none"
  fi
  printf '  %-32s registro=%s (opt-in --with-skill-shell-guard)\n' "PreSkillShellCommand" "$_hs_ssg"

  if [ "$_hs_dup" -gt 0 ]; then
    log_warn "hooks status: $_hs_dup hook(s) registrados em MAIS de um lugar — cada tool call e contada em dobro. Rode 'cstk hooks install' (ou --local) no projeto: ele oferece remover o registro redundante."
  fi
  if [ "$_hs_none" -gt 0 ]; then
    log_warn "hooks status: $_hs_none hook(s) obrigatorio(s) sem registro algum — a guarda NAO esta enforced. Rode 'cstk hooks install --project-path $_hs_abs' (ou --local)."
  fi
  return 0
}

hooks_main() {
  _hooks_sub="${1:-}"
  [ "$#" -ge 1 ] && shift || :

  case "$_hooks_sub" in
    ''|-h|--help|help)
      _hooks_print_help
      [ -z "$_hooks_sub" ] && return 2
      return 0
      ;;
    install) ;;
    status) _hooks_status_main "$@"; return $? ;;
    *)
      log_error "hooks: subcomando desconhecido: $_hooks_sub (use: install, status)"
      return 2
      ;;
  esac

  _hooks_project_path="."
  _hooks_catalog="${HOME:?HOME nao setado}/.claude"
  _hooks_dry_run=0
  _hooks_with_loose=0
  _hooks_with_skill_shell=0
  _hooks_remove_classic=0
  _hooks_settings_name="settings.json"

  while [ "$#" -gt 0 ]; do
    case "$1" in
      --project-path)
        [ "$#" -ge 2 ] || { log_error "hooks install: --project-path exige valor"; return 2; }
        _hooks_project_path=$2; shift 2 ;;
      --project-path=*) _hooks_project_path=${1#--project-path=}; shift ;;
      --catalog)
        [ "$#" -ge 2 ] || { log_error "hooks install: --catalog exige valor"; return 2; }
        _hooks_catalog=$2; shift 2 ;;
      --catalog=*) _hooks_catalog=${1#--catalog=}; shift ;;
      --dry-run) _hooks_dry_run=1; shift ;;
      --with-loose-usage) _hooks_with_loose=1; shift ;;
      --with-skill-shell-guard) _hooks_with_skill_shell=1; shift ;;
      --remove-classic) _hooks_remove_classic=1; shift ;;
      --local) _hooks_settings_name="settings.local.json"; shift ;;
      -h|--help) _hooks_print_help; return 0 ;;
      *) log_error "hooks install: flag desconhecida: $1"; return 2 ;;
    esac
  done

  if [ ! -d "$_hooks_project_path" ]; then
    log_error "hooks install: --project-path nao e diretorio: $_hooks_project_path"
    return 1
  fi

  # Normaliza para comparar com $HOME sem depender de realpath (nem todo
  # ambiente POSIX tem). `cd` + `pwd -P` resolve symlinks e relativos.
  _hooks_abs=$(CDPATH= cd -- "$_hooks_project_path" 2>/dev/null && pwd -P) \
    || { log_error "hooks install: nao consegui resolver $_hooks_project_path"; return 1; }

  if [ "$_hooks_abs" = "${HOME%/}" ]; then
    log_error "hooks install: --project-path aponta para \$HOME — hooks 00c sao de escopo PROJETO (FR-009c)."
    log_error "hooks install: aponte para a raiz de um projeto-alvo, nao para o diretorio home."
    return 1
  fi

  _hooks_src="$_hooks_catalog/skills/agente-00c-runtime/hooks"
  if [ ! -d "$_hooks_src" ]; then
    log_error "hooks install: catalogo sem hooks 00c: $_hooks_src"
    log_error "hooks install: rode 'cstk install' (ou 'cstk update') antes, ou passe --catalog DIR."
    return 1
  fi

  _hooks_dest="$_hooks_abs/.claude"

  # Dedup plugin-vence (FR-005, contracts/cli-plugin-awareness.md
  # §cstk hooks install): as TRES condicoes exigidas por F4 (dec-027) sao
  # instalado + habilitado + hooks.json MATERIALIZADO. Faltando a terceira
  # (plugin habilitado mas hooks.json ausente/instalacao parcial), o
  # provisionamento classico segue normalmente com aviso de inconsistencia
  # — nunca deixar o projeto sem NENHUMA guarda (o pior resultado possivel
  # do dedup, e vem justamente do caminho feliz aparente).
  if plugin_enabled cstk; then
    if plugin_hooks_present cstk; then
      log_warn "hooks install: plugin 'cstk' habilitado e ja provê hooks/hooks.json — pulando provisionamento classico (dedup, plugin vence)"
      if [ "$_hooks_with_skill_shell" = 1 ]; then
        log_warn "hooks install: --with-skill-shell-guard nao se aplica com o plugin: o hooks.json do plugin nao registra PreSkillShellCommand (abriria um dialogo no Claude Code <= 2.1.331) e o registro classico duplicaria a guarda do plugin."
      fi
      # Dedup ATIVO: havendo registro classico pre-existente, oferece a
      # remocao em vez de so mandar o operador editar settings.json a mao.
      _hooks_dedup_classic "$_hooks_dest" "$_hooks_dry_run" "$_hooks_remove_classic"
      _hooks_dedup_classic "$_hooks_dest" "$_hooks_dry_run" "$_hooks_remove_classic" "settings.local.json"
      return 0
    else
      log_warn "hooks install: plugin 'cstk' habilitado mas hooks/hooks.json NAO encontrado no install path — instalacao do plugin parece incompleta"
      log_warn "hooks install: provisionando o caminho classico por seguranca (achado F4 — habilitado nao implica funcional)"
    fi
  fi

  _hooks_state=$(apply_guard_hooks "$_hooks_src" "$_hooks_dest" "$_hooks_dry_run" "$_hooks_with_loose" "$_hooks_settings_name" "$_hooks_with_skill_shell")

  case "$_hooks_state" in
    merged)
      if [ "$_hooks_dry_run" = 1 ]; then
        log_info "hooks install: [dry-run] provisionaria os hooks 00c em $_hooks_dest (registro em $_hooks_settings_name)"
      else
        log_info "hooks install: hooks 00c provisionados e registrados em $_hooks_dest/$_hooks_settings_name"
      fi
      # Dedup entre os DOIS arquivos de registro do projeto (issue #135):
      # settings.json e settings.local.json SOMAM no Claude Code — registro
      # nos dois = cada tool call contada em dobro. O arquivo recem-escrito
      # vence; o outro e oferecido para remocao (mesma rotina, mesmas
      # guardas: so entradas do cstk, backup, prompt/--remove-classic).
      # Sai do outro arquivo so o que o arquivo recem-escrito registra (o
      # opt-in de consumo avulso, sem --with-loose-usage nesta chamada,
      # existe so no outro arquivo e tem de ficar).
      if [ "$_hooks_settings_name" = "settings.local.json" ]; then
        _hooks_dedup_classic "$_hooks_dest" "$_hooks_dry_run" "$_hooks_remove_classic" \
          "settings.json" "o registro em settings.local.json (--local)" \
          "$(_hooks_registered_in "$_hooks_dest/settings.local.json")"
      else
        _hooks_dedup_classic "$_hooks_dest" "$_hooks_dry_run" "$_hooks_remove_classic" \
          "settings.local.json" "o registro em settings.json" \
          "$(_hooks_registered_in "$_hooks_dest/settings.json")"
      fi
      return 0
      ;;
    paste-instructed)
      log_warn "hooks install: jq ausente — hooks copiados, mas o REGISTRO em $_hooks_settings_name"
      log_warn "hooks install: precisa ser colado manualmente (bloco impresso acima)."
      log_warn "hooks install: sem o registro os hooks NAO rodam."
      return 0
      ;;
    hooks-only)
      log_warn "hooks install: settings.snippet.json ausente no catalogo — hooks copiados"
      log_warn "hooks install: mas NAO registrados; eles nao vao rodar. Atualize o catalogo."
      return 0
      ;;
    not-applicable)
      log_error "hooks install: catalogo nao trouxe os hooks 00c (nada a provisionar)"
      return 1
      ;;
    *)
      log_error "hooks install: falha ao provisionar (estado=$_hooks_state)"
      return 1
      ;;
  esac
}
