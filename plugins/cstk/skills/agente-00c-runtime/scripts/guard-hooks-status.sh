#!/bin/sh
# guard-hooks-status.sh — verifica se os hooks 00c estao provisionados no
# projeto-alvo (READ-ONLY, nunca escreve nada).
#
# PROBLEMA QUE ISTO RESOLVE
# -------------------------
# Os hooks do runtime 00c so chegam a um projeto-alvo via
# `apply_guard_hooks()` (cli/lib/hooks.sh), que roda EXCLUSIVAMENTE quando
# `cstk install`/`cstk update` e invocado com `--scope project` E com
# `agente-00c-runtime` na selecao. O default de ambos os comandos e
# `--scope global`, que pula o provisionamento por FR-009c.
#
# Consequencia observada em campo: projeto com 35 ondas 00c executadas e
# ZERO hooks em .claude/hooks/ —
#   - pretooluse-bash-guard.sh ausente  => a guarda fail-closed de Bash
#     (enforced-guards US1) nunca foi enforced; a execucao inteira rodou
#     sem a protecao que a doc afirma estar ativa. E o item GRAVE.
#   - posttooluse-tool-call-tick.sh ausente => tool_calls fica 0 em todas
#     as ondas (proxy de orcamento inutilizado).
#   (posttooluse-agent-usage.sh foi APOSENTADO: o PostToolUse do Agent
#   dispara no lancamento do spawn em background e nunca trazia uso; o
#   consumo por onda vem do OTel.)
#
# Como o `cstk install` roda no repo do cstk e nao no projeto-alvo, nao ha
# momento natural para avisar o operador la. O ponto de checagem correto e
# o inicio da execucao 00c, que ja esta DENTRO do projeto-alvo — dai este
# script, consumido pelos commands /agente-00c e /feature-00c.
#
# SEGUNDO MODO DE FALHA DE CAMPO: a copia STALE
# ---------------------------------------------
# `present + registered` NAO implica funcional. A copia em
# <PAP>/.claude/hooks/ e um SNAPSHOT tirado no dia do provisionamento; o
# catalogo (~/.claude/skills/agente-00c-runtime/hooks/) segue evoluindo e
# NADA reconcilia os dois — `cstk update` so reprovisiona quando invocado
# com `--scope project` E com agente-00c-runtime na selecao (default e
# global), e roda no repo do cstk, nao no projeto-alvo.
#
# Consequencia observada em campo (03/ago/2026): apos o cutover
# state.json -> state.db (features state-db-runtime-parity/hooks-db-parity),
# projetos seguiram com a copia de jul/2026 do posttooluse-tool-call-tick.sh,
# que detectava execucao ativa lendo SO `state.json`. Com backend sqlite o
# hook nao enxerga mais a execucao, sai 0 mudo, e o sidecar
# tool-call-ticks.log nunca e criado => tool_calls=0 em TODAS as ondas de
# 2 projetos. Falha dupla: `check` dizia "N/N ativos" e `tick-mode` dizia
# "hook", entao o orquestrador tambem nao tickava na mao.
#
# Dai a 3a dimensao (`current|stale|unknown`) e o rebaixamento do tick-mode
# quando a copia e cega ao backend em uso.
#
# Subcomandos:
#   guard-hooks-status.sh check --projeto-alvo-path PATH [--quiet]
#       (issue #189: alvo fora da raiz da sessao => aviso ATENCAO em stderr
#        via session-scope.sh verdict; TSV e exit inalterados)
#       [--include-loose-usage] [--verify-registration]
#       — stdout: uma linha TSV por hook (4 colunas; 5 com
#         --verify-registration):
#             <arquivo>\t<present|missing>\t<registered|unregistered>\t<current|stale|unknown>[\t<canonical|divergent|indeterminate>]
#         "registered" = o basename aparece em <PAP>/.claude/settings.json
#         OU em <PAP>/.claude/settings.local.json (`cstk hooks install
#         --local`, issue #135 — hooks SOMAM entre escopos no Claude Code,
#         entao qualquer um dos dois arquivos ativa o hook).
#         (o hook so roda de fato se estiver copiado E registrado).
#         "current"/"stale" = comparacao byte-a-byte (cmp) da copia do
#         projeto com a do catalogo; "unknown" = hook ausente ou catalogo
#         irresolvivel (nao e veredito, nao reprova).
#       — stderr: diagnostico + comando de remediacao (suprimido por --quiet).
#       — exit 0 se os 3 estao present+registered+(current|unknown), e (com
#         --verify-registration) nenhum "divergent", e disableAllHooks nao
#         desliga os hooks (issue #303); 1 caso contrario (inclui stale,
#         divergent e disabled).
#
#       --include-loose-usage (feature cstk-setup, FASE 2.1, FR-002/FR-008):
#         extensao ADITIVA — acrescenta uma 4a LINHA TSV para
#         posttooluse-loose-usage.sh, com 5 COLUNAS (issue #162):
#             <arquivo>\t<present|missing>\t<registered|unregistered>\t
#             <current|stale|unknown>\t<endpoint-set|endpoint-unset>
#         NAO altera o exit code (hook opt-in, ausencia nunca e anomalia).
#         Sem a flag, saida byte-a-byte identica a atual. Runtime instalado
#         anterior a esta extensao rejeita a flag em _gh_die_usage com
#         exit 2 — o consumidor MUST tratar como
#         loose_usage_status=indeterminate, nunca como falha da area.
#
#         5a coluna = GATE (issue #162). Semantica DIFERENTE da 5a coluna
#         de --verify-registration (que NUNCA e emitida para esta linha):
#         aqui reporta apenas se `CSTK_OTEL_ENDPOINT` esta setado e
#         nao-vazio no ambiente DESTA invocacao. Por que existe: o hook
#         gateia duro nessa variavel (posttooluse-loose-usage.sh, Passo 1)
#         e sai 0 mudo sem ela — present+registered+current descrevia um
#         hook que capturava ZERO, sem nenhuma superficie para enxergar
#         isso. Mesma classe do caso que motivou a 3a coluna (hook stale
#         reportado como "N/N ativos" com tool_calls zerado por 15 ondas).
#
#         LIMITE DA OBSERVACAO (nao e veredito, e por isso os tokens sao
#         `endpoint-set`/`endpoint-unset` e nao `armed`/`inert`): o
#         ambiente que decide o gate e o do processo `claude` que hospeda
#         o hook, NAO necessariamente o desta invocacao. Rodado de um
#         terminal comum enquanto o wrapper `claude()` exporta a variavel
#         so dentro do processo, o resultado honesto e `endpoint-unset`
#         para ESTE ambiente — e o stderr diz exatamente isso. Rodado de
#         dentro da sessao (Bash tool do orquestrador, `cstk setup` no
#         mesmo shell), o ambiente e o mesmo e a leitura e direta.
#
#       --verify-registration (feature cstk-setup, FASE 2.2, FR-016):
#         extensao ADITIVA — acrescenta uma 5a coluna TSV
#         (canonical|divergent|indeterminate) a cada hook de _GH_HOOKS,
#         verificando que o "command" registrado em settings.json e a
#         forma canonica do catalogo (fecha o caso de linha-isca
#         decorativa, achado SEC-01). "divergent" muda o exit para 1.
#         Sem a flag, saida e exit identicos aos atuais. Runtime instalado
#         anterior rejeita a flag com exit 2 — o consumidor MUST tratar
#         como indeterminate (nunca divergent, nunca configured — I5).
#         SEMPRE invocada ISOLADA da chamada baseline (achado SEC-03): nunca
#         combine as duas flags com a baseline numa unica invocacao — um
#         runtime antigo que rejeita qualquer uma delas perderia tambem o
#         veredito basico que ele SABE responder.
#
#   guard-hooks-status.sh hooks-disabled --projeto-alvo-path PATH
#       (issue #303) — a chave `disableAllHooks` desliga TODOS os hooks
#       (projeto, local e plugin)? Consulta READ-ONLY e aditiva: o TSV de
#       `check` nao muda. stdout, uma linha:
#             <disabled|enabled|indeterminate>\t<local|user|project|user,project|->
#         Regra medida (2.1.353): chave no settings.local.json vence; sem
#         ela, desligado se usuario OU projeto tiver `true` (ver o bloco
#         QUARTO MODO DE FALHA). "indeterminate" = JSON invalido ou valor
#         nao-booleano numa camada que poderia decidir.
#       — exit 0 sempre (consulta), 2 uso incorreto.
#       Consumidores: `check` (disabled => ATENCAO em stderr + exit 1; TSV
#       inalterado), `tick-mode` (disabled => "manual") e `cstk setup`.
#
#   guard-hooks-status.sh tick-mode --projeto-alvo-path PATH
#       — stdout: "hook" se posttooluse-tool-call-tick.sh esta ativo
#         (present+registered) E capaz de enxergar o backend em uso; senao
#         "manual".
#         Consumido pelo orquestrador para decidir se chama
#         `state-ondas.sh tool-call-tick` na mao. A regra "NAO tickar
#         manualmente" so vale quando o hook existe — sem esta checagem o
#         default virava "nao ticka" e a metrica zerava em silencio.
#         Rebaixa para "manual" quando a copia do projeto e CEGA A BACKEND
#         (nao referencia _hook-active-exec.sh, i.e. anterior a
#         hooks-db-parity) E ha `state.db` num state-dir do projeto: nesse
#         par exato o hook nunca ticka, entao o orquestrador precisa tickar.
#         O rebaixamento e condicionado ao par (cego + sqlite) de proposito:
#         copia cega sobre backend JSON SEGUE funcionando, e devolver
#         "manual" ali produziria contagem DUPLA (hook + tick manual).
#         Tambem "manual" quando disableAllHooks desliga os hooks (issue
#         #303), testado ANTES do ramo do plugin (a chave desliga o plugin).
#       — exit 0 sempre (0 = consulta respondida, nao veredito).
#
# Override do catalogo (so para teste/diagnostico):
#   CSTK_HOOKS_CATALOG_DIR=<dir> — diretorio com as copias de referencia.
#   Sem ele: sibling `<script_dir>/../hooks`, depois
#   `${CLAUDE_PLUGIN_ROOT}/skills/agente-00c-runtime/hooks` (via
#   `_resolve-root.sh`, Ordem A — feature claude-plugin-packaging, task
#   3.2.5), depois `$HOME/.claude/skills/agente-00c-runtime/hooks`.
#
# Exit codes:
#   0  check: tudo provisionado e atual | tick-mode: consulta respondida
#   1  check: pelo menos um hook ausente, nao-registrado ou stale, ou
#      disableAllHooks=true desliga todos os hooks
#   2  uso incorreto
#
# READ-ONLY por construcao: nao copia hook, nao edita settings.json, nao
# toca state.json. Provisionar e trabalho do `cstk install --scope project`
# (unica fonte da regra); reimplementar a copia aqui duplicaria a regra em
# dois lugares — mesmo motivo pelo qual o hook PreToolUse delega a decisao
# a bash-guard.sh em vez de reimplementa-la.
#
# POSIX sh puro. Sem jq, sem sqlite3, sem rede.

set -eu

_GH_NAME="guard-hooks-status"

# Bootstrap: localizar+sourcear `_resolve-root.sh` (feature
# claude-plugin-packaging, task 3.2.5). Este script ja vive em
# `scripts/agente-00c-runtime` — sibling de `_resolve-root.sh` e o proprio
# diretorio (sem `../scripts`). Ordem A (CLI comum) — plugin/classico
# resolvidos por `resolve_runtime_root` (default, sem `strict`) dentro de
# `_gh_catalog_hook`; este bootstrap so localiza o ARQUIVO do helper.
_GH_RR_SELF_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" 2>/dev/null && pwd) || _GH_RR_SELF_DIR=""
_gh_rr_helper=""
if [ -n "$_GH_RR_SELF_DIR" ] && [ -r "$_GH_RR_SELF_DIR/_resolve-root.sh" ]; then
  _gh_rr_helper="$_GH_RR_SELF_DIR/_resolve-root.sh"
elif [ -n "${CLAUDE_PLUGIN_ROOT:-}" ] && [ -r "${CLAUDE_PLUGIN_ROOT}/skills/agente-00c-runtime/scripts/_resolve-root.sh" ]; then
  _gh_rr_helper="${CLAUDE_PLUGIN_ROOT}/skills/agente-00c-runtime/scripts/_resolve-root.sh"
elif [ -n "${HOME:-}" ] && [ -r "$HOME/.claude/skills/agente-00c-runtime/scripts/_resolve-root.sh" ]; then
  _gh_rr_helper="$HOME/.claude/skills/agente-00c-runtime/scripts/_resolve-root.sh"
fi
if [ -n "$_gh_rr_helper" ]; then
  # shellcheck disable=SC1090 # caminho resolvido dinamicamente pela cadeia de candidatos acima
  . "$_gh_rr_helper"
fi

_gh_die_usage() { printf '%s: %s\n' "$_GH_NAME" "$1" >&2; exit 2; }
_gh_err()       { printf '%s: %s\n' "$_GH_NAME" "$1" >&2; }

# Os hooks obrigatorios provisionados por apply_guard_hooks(). Ordem = a do
# settings.snippet.json (guard primeiro, metrica depois).
_GH_HOOKS='pretooluse-bash-guard.sh
posttooluse-tool-call-tick.sh'
_GH_HOOKS_TOTAL=$(printf '%s\n' "$_GH_HOOKS" | grep -c .)

# _gh_present PAP HOOK -> 0 se o arquivo existe e e executavel
_gh_present() {
  [ -f "$1/.claude/hooks/$2" ] && [ -x "$1/.claude/hooks/$2" ]
}

# _gh_registered PAP HOOK -> 0 se o basename aparece em settings.json OU em
# settings.local.json. Busca textual (grep -F) em vez de parse: o hook e
# registrado como fragmento de linha de comando
# ("$CLAUDE_PROJECT_DIR"/.claude/hooks/X.sh), entao a presenca do basename
# e condicao necessaria e suficiente na pratica — e mantem o script sem
# dependencia de jq (que pode faltar justamente no projeto-alvo mal
# provisionado que estamos diagnosticando).
_gh_registered() {
  for _gh_settings in "$1/.claude/settings.json" "$1/.claude/settings.local.json"; do
    [ -f "$_gh_settings" ] || continue
    grep -Fq -- "$2" "$_gh_settings" 2>/dev/null && return 0
  done
  return 1
}

# _gh_registered_in PAP HOOK -> stdout: "settings.json", "settings.local.json",
# "both" ou "" (nao registrado). Diagnostico legivel para o operador saber
# QUAL arquivo carrega o registro (issue #135).
_gh_registered_in() {
  _gh_ri_p=0
  _gh_ri_l=0
  [ -f "$1/.claude/settings.json" ] && grep -Fq -- "$2" "$1/.claude/settings.json" 2>/dev/null && _gh_ri_p=1
  [ -f "$1/.claude/settings.local.json" ] && grep -Fq -- "$2" "$1/.claude/settings.local.json" 2>/dev/null && _gh_ri_l=1
  if [ "$_gh_ri_p" = 1 ] && [ "$_gh_ri_l" = 1 ]; then printf 'both'
  elif [ "$_gh_ri_p" = 1 ]; then printf 'settings.json'
  elif [ "$_gh_ri_l" = 1 ]; then printf 'settings.local.json'
  fi
  return 0
}

# ---------------------------------------------------------------------------
# TERCEIRO MODO DE FALHA DE CAMPO: o hook vem do PLUGIN, nao do projeto
# ---------------------------------------------------------------------------
# Desde a v7 (feature claude-plugin-packaging) o cstk pode ser instalado como
# plugin nativo do Claude Code. Nesse modo os hooks obrigatorios sao registrados pelo
# `hooks/hooks.json` do plugin, via ${CLAUDE_PLUGIN_ROOT} — e NAO existe
# copia em <PAP>/.claude/hooks/ nem registro em <PAP>/.claude/settings.json.
# `cstk hooks install` inclusive PULA o provisionamento classico nesse caso
# (dedup "plugin vence", cli/lib/hooks.sh).
#
# Sem as duas funcoes abaixo, `_gh_present`/`_gh_registered` respondem
# missing/unregistered para hooks que estao PERFEITAMENTE ATIVOS. Duas
# consequencias, uma cosmetica e uma FUNCIONAL:
#   - `check` acusa "3 de 3 hooks NAO estao ativos" e manda rodar
#     `cstk hooks install`, que responde "plugin ja prove — pulando". O
#     operador fica num loop de remediacao que nao remedia nada.
#   - `tick-mode` devolve "manual", o orquestrador ticka na mao, o hook do
#     plugin ticka tambem, e `state-ondas.sh end` SOMA as duas fontes
#     (ticks manuais + linhas do sidecar) => `tool_calls` contado em DOBRO
#     em toda onda. O budget de onda dispara com metade do trabalho real.
#     Este e exatamente o cenario que o comentario de `tick-mode` ja
#     antecipava ("devolver manual ali produziria contagem DUPLA"), so que
#     pelo caminho do plugin, que nao existia quando aquilo foi escrito.
#
# Degradacao (mesma assimetria de cli/lib/plugin-detect.sh): na duvida o
# resultado e "plugin nao prove", que preserva byte-a-byte o comportamento
# anterior. Nunca se afirma cobertura de plugin sem ter lido o hooks.json.

# _gh_plugin_hooks_json -> stdout: path do hooks.json do plugin cstk ATIVO,
# ou vazio. SEMPRE exit 0 (consumido em $(...) sob `set -e`). Memoizado: a
# resolucao envolve jq e e chamada uma vez por hook.
_GH_PLUGIN_HJ_MEMO=''
_gh_plugin_hooks_json() {
  if [ -n "$_GH_PLUGIN_HJ_MEMO" ]; then
    [ "$_GH_PLUGIN_HJ_MEMO" = '-' ] || printf '%s' "$_GH_PLUGIN_HJ_MEMO"
    return 0
  fi
  _GH_PLUGIN_HJ_MEMO='-'

  # (a) Override de teste — mesma disciplina de CSTK_HOOKS_CATALOG_DIR.
  if [ -n "${CSTK_PLUGIN_HOOKS_JSON:-}" ]; then
    if [ -r "$CSTK_PLUGIN_HOOKS_JSON" ]; then
      _GH_PLUGIN_HJ_MEMO="$CSTK_PLUGIN_HOOKS_JSON"
      printf '%s' "$_GH_PLUGIN_HJ_MEMO"
    fi
    return 0
  fi

  # (b) Sinal mais forte: estamos rodando DENTRO do plugin. Nao exige jq.
  if [ -n "${CLAUDE_PLUGIN_ROOT:-}" ] && [ -r "${CLAUDE_PLUGIN_ROOT}/hooks/hooks.json" ]; then
    _GH_PLUGIN_HJ_MEMO="${CLAUDE_PLUGIN_ROOT}/hooks/hooks.json"
    printf '%s' "$_GH_PLUGIN_HJ_MEMO"
    return 0
  fi

  # (c) Registro nativo do Claude Code. Espelha plugin_enabled +
  # plugin_install_path de cli/lib/plugin-detect.sh (instalado E habilitado),
  # sem sourcear aquele arquivo: ele exige CSTK_LIB + common.sh, que podem
  # nao existir no projeto-alvo que estamos diagnosticando. jq ausente =>
  # indeterminado => "nao prove" (degradacao, nunca falso-positivo).
  command -v jq >/dev/null 2>&1 || return 0
  [ -n "${HOME:-}" ] || return 0

  # (d) Plugin sincronizado pela conta claude.ai (issue #255): nao aparece
  # em installed_plugins.json nem em .enabledPlugins. Fonte = CLI oficial
  # (`claude plugin list --json`, id "cstk@synced", enabled == true), so
  # consultada quando ~/.claude/plugins/synced/ existe. Espelha
  # plugin_synced_install_path de cli/lib/plugin-detect.sh. Avaliado ANTES
  # de (c) porque (c) retorna cedo quando installed_plugins.json falta.
  if [ -d "$HOME/.claude/plugins/synced" ]; then
    _gh_sy_bin=${CSTK_CLAUDE_BIN:-claude}
    if command -v "$_gh_sy_bin" >/dev/null 2>&1; then
      _gh_sy_path=$("$_gh_sy_bin" plugin list --json 2>/dev/null </dev/null | jq -r '
        [ (if type == "array" then .[] else empty end)
          | select(.id == "cstk@synced" and .enabled == true) ]
        | last | .installPath // empty
      ' 2>/dev/null) || _gh_sy_path=''
      if [ -n "$_gh_sy_path" ] && [ -r "$_gh_sy_path/hooks/hooks.json" ]; then
        _GH_PLUGIN_HJ_MEMO="$_gh_sy_path/hooks/hooks.json"
        printf '%s' "$_GH_PLUGIN_HJ_MEMO"
        return 0
      fi
    fi
  fi

  _gh_pj_inst="$HOME/.claude/plugins/installed_plugins.json"
  _gh_pj_set="$HOME/.claude/settings.json"
  [ -f "$_gh_pj_inst" ] || return 0
  [ -f "$_gh_pj_set" ] || return 0

  _gh_pj_on=$(jq -r '
    (.enabledPlugins // {}) | to_entries
    | map(select((.key | startswith("cstk@")) and .value == true)) | length
  ' -- "$_gh_pj_set" 2>/dev/null) || return 0
  case "$_gh_pj_on" in ''|*[!0-9]*) return 0 ;; esac
  [ "$_gh_pj_on" -gt 0 ] || return 0

  _gh_pj_path=$(jq -r '
    (.plugins // {}) | to_entries
    | map(select(.key | startswith("cstk@"))) | map(.value) | flatten(1)
    | sort_by(.lastUpdated // .installedAt // "") | last
    | .installPath // empty
  ' -- "$_gh_pj_inst" 2>/dev/null) || return 0
  [ -n "$_gh_pj_path" ] || return 0
  [ -r "$_gh_pj_path/hooks/hooks.json" ] || return 0

  _GH_PLUGIN_HJ_MEMO="$_gh_pj_path/hooks/hooks.json"
  printf '%s' "$_GH_PLUGIN_HJ_MEMO"
  return 0
}

# _gh_plugin_provides HOOK -> 0 se o plugin ATIVO registra esse hook.
# Busca textual pelo basename, mesma justificativa de `_gh_registered`: o
# hooks.json referencia o hook como fragmento de linha de comando
# (${CLAUDE_PLUGIN_ROOT}/skills/agente-00c-runtime/hooks/X.sh).
_gh_plugin_provides() {
  _gh_pp_json=$(_gh_plugin_hooks_json)
  [ -n "$_gh_pp_json" ] || return 1
  grep -Fq -- "$1" "$_gh_pp_json" 2>/dev/null
}

# _gh_self_dir -> diretorio do proprio script (vazio se irresolvivel).
_gh_self_dir() {
  (CDPATH='' cd -- "$(dirname -- "$0")" 2>/dev/null && pwd) || printf ''
}

# _gh_catalog_hook HOOK -> ecoa o path da copia de referencia do catalogo,
# ou nada (exit 1) se irresolvivel. Ordem: override de teste, sibling do
# proprio script (<catalog>/skills/agente-00c-runtime/scripts/..), $HOME.
_gh_catalog_hook() {
  _gh_ch_h=$1
  if [ -n "${CSTK_HOOKS_CATALOG_DIR:-}" ] && [ -r "$CSTK_HOOKS_CATALOG_DIR/$_gh_ch_h" ]; then
    printf '%s' "$CSTK_HOOKS_CATALOG_DIR/$_gh_ch_h"
    return 0
  fi
  _gh_ch_self=$(_gh_self_dir)
  if [ -n "$_gh_ch_self" ] && [ -r "$_gh_ch_self/../hooks/$_gh_ch_h" ]; then
    printf '%s' "$_gh_ch_self/../hooks/$_gh_ch_h"
    return 0
  fi
  # Plugin/classico (Ordem A, CLI comum) via helper compartilhado (feature
  # claude-plugin-packaging, task 3.2.5).
  if _gh_ch_root=$(resolve_runtime_root 2>/dev/null) && [ -n "$_gh_ch_root" ] \
     && [ -r "$_gh_ch_root/hooks/$_gh_ch_h" ]; then
    printf '%s' "$_gh_ch_root/hooks/$_gh_ch_h"
    return 0
  fi
  return 1
}

# _gh_freshness PAP HOOK -> "current" | "stale" | "unknown".
# "unknown" (nao reprova) quando o hook nao esta no projeto ou quando nao
# ha copia de catalogo com que comparar — na duvida NAO se acusa drift.
_gh_freshness() {
  _gh_fr_proj="$1/.claude/hooks/$2"
  [ -f "$_gh_fr_proj" ] || { printf 'unknown'; return 0; }
  # Sem `cmp` no PATH nao ha como comparar — "unknown", nunca "stale"
  # (acusar drift sem ter comparado seria inventar veredito).
  command -v cmp >/dev/null 2>&1 || { printf 'unknown'; return 0; }
  if _gh_fr_cat=$(_gh_catalog_hook "$2"); then
    if cmp -s -- "$_gh_fr_proj" "$_gh_fr_cat"; then
      printf 'current'
    else
      printf 'stale'
    fi
  else
    printf 'unknown'
  fi
  return 0
}

# _gh_has_state_db PAP -> 0 se existe `state.db` em algum state-dir 00c do
# projeto (agente-00c-state/ ou feature-00c-state/*/). Builtins puros.
_gh_has_state_db() {
  [ -f "$1/.claude/agente-00c-state/state.db" ] && return 0
  _gh_sd_root="$1/.claude/feature-00c-state"
  if [ -d "$_gh_sd_root" ]; then
    for _gh_sd_d in "$_gh_sd_root"/*/; do
      [ -d "$_gh_sd_d" ] || continue
      [ -f "${_gh_sd_d}state.db" ] && return 0
    done
  fi
  return 1
}

# _gh_backend_blind PAP HOOK -> 0 se a copia do projeto NAO referencia
# _hook-active-exec.sh, i.e. e anterior a hooks-db-parity e so sabe ler
# `state.json` (cega ao backend sqlite).
_gh_backend_blind() {
  _gh_bb_f="$1/.claude/hooks/$2"
  [ -f "$_gh_bb_f" ] || return 1
  grep -Fq -- "_hook-active-exec.sh" "$_gh_bb_f" 2>/dev/null && return 1
  return 0
}

# _gh_verify_registration PAP HOOK -> "canonical" | "divergent" | "indeterminate"
# (feature cstk-setup, FASE 2.2, FR-016). Extensao aditiva consumida via
# `check --verify-registration`. Regra textual (achado SEC-01): toda linha
# do settings.json que contenha o basename do hook MUST tambem conter o
# fragmento canonico (a forma literal do snippet do catalogo,
# "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/<basename>") E o token literal
# "command" NA MESMA LINHA — senao "divergent". Isso fecha o caso de uma
# linha-isca decorativa (ex.: "description") que cite basename+fragmento
# canonico sem ser a atribuicao "command" de fato.
# "indeterminate" (nunca reprova, nunca vira "canonical" por omissao):
#   - settings.json ausente;
#   - hook nao mencionado em nenhuma linha (nao registrado);
#   - layout minificado numa unica linha fisica (impede atribuicao por
#     linha; ver "Limite textual declarado" em contracts/cli-setup.md §2.3).
# Read-only, POSIX puro (sem jq — mesma restricao de _gh_registered).
_gh_verify_registration() {
  _gh_vr_pap="$1"
  _gh_vr_hook="$2"

  # Percorre settings.json E settings.local.json (issue #135): o veredito e
  # "divergent" se QUALQUER linha de QUALQUER arquivo que cite o basename
  # falhar a regra; "indeterminate" se nenhum arquivo existe, nenhum cita o
  # hook, ou o unico que cita esta minificado numa linha.
  _gh_vr_canonical="\\\"\$CLAUDE_PROJECT_DIR\\\"/.claude/hooks/$_gh_vr_hook"
  _gh_vr_matched=0
  _gh_vr_all_ok=1
  _gh_vr_any_file=0
  for _gh_vr_settings in "$_gh_vr_pap/.claude/settings.json" "$_gh_vr_pap/.claude/settings.local.json"; do
    [ -f "$_gh_vr_settings" ] || continue
    _gh_vr_any_file=1
    grep -Fq -- "$_gh_vr_hook" "$_gh_vr_settings" 2>/dev/null || continue
    # Layout minificado (uma unica linha fisica) impede atribuicao por linha.
    _gh_vr_nr=$(awk 'END{print NR}' "$_gh_vr_settings" 2>/dev/null || printf '0')
    case "$_gh_vr_nr" in '' | 0 | 1) continue ;; esac
    while IFS= read -r _gh_vr_line; do
      [ -n "$_gh_vr_line" ] || continue
      _gh_vr_matched=1
      _gh_vr_has_cmd=0
      _gh_vr_has_canon=0
      case "$_gh_vr_line" in *'"command"'*) _gh_vr_has_cmd=1 ;; esac
      case "$_gh_vr_line" in *"$_gh_vr_canonical"*) _gh_vr_has_canon=1 ;; esac
      if [ "$_gh_vr_has_cmd" = 0 ] || [ "$_gh_vr_has_canon" = 0 ]; then
        _gh_vr_all_ok=0
      fi
    done <<GHVR
$(grep -F -- "$_gh_vr_hook" "$_gh_vr_settings" 2>/dev/null)
GHVR
  done

  [ "$_gh_vr_any_file" -eq 1 ] || { printf 'indeterminate'; return 0; }
  if [ "$_gh_vr_matched" -eq 0 ]; then
    printf 'indeterminate'
    return 0
  fi
  if [ "$_gh_vr_all_ok" -eq 1 ]; then
    printf 'canonical'
  else
    printf 'divergent'
  fi
  return 0
}

# ---------------------------------------------------------------------------
# QUARTO MODO DE FALHA: hooks provisionados, mas DESLIGADOS (issue #303)
# ---------------------------------------------------------------------------
# A chave `disableAllHooks: true` faz o Claude Code nao executar NENHUM hook
# — os do projeto, os do settings.local.json E os do plugin (so hooks de
# settings gerenciado escapam). Sem ler a chave, `check` dizia "2/2 ativos"
# e `tick-mode` dizia "hook" com a guarda de Bash inerte e tool_calls=0.
#
# Precedencia MEDIDA no Claude Code 2.1.353 (claude -p real, hook PreToolUse
# gravando marcador; a doc de hooks diz o contrario e nao bate):
#   - <PAP>/.claude/settings.local.json com a chave => vale o valor dele
#     (`false` ali religa mesmo com `true` no usuario ou no projeto);
#   - sem a chave no local => desligado se o usuario ($HOME/.claude/
#     settings.json) OU o projeto (<PAP>/.claude/settings.json) tiver `true`.
#     Usuario `false` NAO religa um `true` do projeto, e projeto `false` NAO
#     religa um `true` do usuario.
#   - vale onde esta a CHAVE, nao onde o hook esta registrado (hook so no
#     local + `true` no projeto = desligado).
# Fora do escopo: settings gerenciado (managed) e CLAUDE_CONFIG_DIR — o
# script inteiro (inclusive a deteccao de plugin) le $HOME/.claude, e
# respeitar a variavel so aqui o deixaria inconsistente.

# _gh_disable_value FILE -> "true" | "false" | "unset" | "invalid".
# Com jq: leitura exata da chave de topo. Sem jq (o script nao exige jq):
# leitura textual; chave citada sem par `: true`/`: false` inequivoco =>
# "invalid" (na duvida, indeterminado — nunca "unset" por omissao).
_gh_disable_value() {
  [ -f "$1" ] || { printf 'unset'; return 0; }
  if command -v jq >/dev/null 2>&1; then
    _gh_dv=$(jq -r '
      if type != "object" then "invalid"
      elif (has("disableAllHooks") | not) then "unset"
      elif .disableAllHooks == true then "true"
      elif .disableAllHooks == false then "false"
      else "invalid" end
    ' -- "$1" 2>/dev/null) || _gh_dv="invalid"
    case "$_gh_dv" in
      true|false|unset|invalid) ;;
      '') _gh_dv="unset" ;;  # arquivo vazio: nenhuma chave
      *) _gh_dv="invalid" ;;
    esac
    printf '%s' "$_gh_dv"
    return 0
  fi
  grep -Fq -- '"disableAllHooks"' "$1" 2>/dev/null || { printf 'unset'; return 0; }
  _gh_dv_t=0
  _gh_dv_f=0
  grep -Eq -- '"disableAllHooks"[[:space:]]*:[[:space:]]*true' "$1" 2>/dev/null && _gh_dv_t=1
  grep -Eq -- '"disableAllHooks"[[:space:]]*:[[:space:]]*false' "$1" 2>/dev/null && _gh_dv_f=1
  if [ "$_gh_dv_t" = 1 ] && [ "$_gh_dv_f" = 0 ]; then
    printf 'true'
  elif [ "$_gh_dv_f" = 1 ] && [ "$_gh_dv_t" = 0 ]; then
    printf 'false'
  else
    printf 'invalid'
  fi
  return 0
}

# _gh_disabled_state PAP -> stdout "<disabled|enabled|indeterminate>\t<fonte>"
# fonte: "local", "user", "project", "user,project" (as camadas que decidem)
# ou "-" (nenhuma chave). SEMPRE exit 0 (consumido em $(...) sob set -e).
_gh_disabled_state() {
  _gh_ds_local=$(_gh_disable_value "$1/.claude/settings.local.json")
  case "$_gh_ds_local" in
    true)    printf 'disabled\tlocal\n'; return 0 ;;
    false)   printf 'enabled\tlocal\n'; return 0 ;;
    invalid) printf 'indeterminate\tlocal\n'; return 0 ;;
  esac
  _gh_ds_user="unset"
  if [ -n "${HOME:-}" ]; then
    _gh_ds_user=$(_gh_disable_value "$HOME/.claude/settings.json")
  fi
  _gh_ds_proj=$(_gh_disable_value "$1/.claude/settings.json")
  _gh_ds_src=""
  [ "$_gh_ds_user" = true ] && _gh_ds_src="user"
  [ "$_gh_ds_proj" = true ] && _gh_ds_src="${_gh_ds_src:+$_gh_ds_src,}project"
  if [ -n "$_gh_ds_src" ]; then
    printf 'disabled\t%s\n' "$_gh_ds_src"
    return 0
  fi
  [ "$_gh_ds_user" = invalid ] && _gh_ds_src="user"
  [ "$_gh_ds_proj" = invalid ] && _gh_ds_src="${_gh_ds_src:+$_gh_ds_src,}project"
  if [ -n "$_gh_ds_src" ]; then
    printf 'indeterminate\t%s\n' "$_gh_ds_src"
    return 0
  fi
  printf 'enabled\t-\n'
  return 0
}

# _gh_disabled_files PAP FONTE -> caminhos (separados por ", ") das camadas.
_gh_disabled_files() {
  _gh_df_out=""
  case ",$2," in *,local,*) _gh_df_out="$1/.claude/settings.local.json" ;; esac
  case ",$2," in *,user,*) _gh_df_out="${_gh_df_out:+$_gh_df_out, }$HOME/.claude/settings.json" ;; esac
  case ",$2," in *,project,*) _gh_df_out="${_gh_df_out:+$_gh_df_out, }$1/.claude/settings.json" ;; esac
  printf '%s' "$_gh_df_out"
}

_gh_cmd_hooks_disabled() {
  _pap=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --projeto-alvo-path) _pap=$2; shift 2 ;;
      *) _gh_die_usage "hooks-disabled: flag desconhecida: $1" ;;
    esac
  done
  [ -n "$_pap" ] || _gh_die_usage "hooks-disabled: --projeto-alvo-path obrigatorio"
  [ -d "$_pap" ] || _gh_die_usage "hooks-disabled: --projeto-alvo-path nao e diretorio: $_pap"
  _gh_disabled_state "$_pap"
  return 0
}

_gh_cmd_check() {
  _pap=""
  _quiet=0
  _include_loose=0
  _verify_reg=0
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --projeto-alvo-path)     _pap=$2; shift 2 ;;
      --quiet)                 _quiet=1; shift ;;
      --include-loose-usage)   _include_loose=1; shift ;;
      --verify-registration)   _verify_reg=1; shift ;;
      *) _gh_die_usage "check: flag desconhecida: $1" ;;
    esac
  done
  [ -n "$_pap" ] || _gh_die_usage "check: --projeto-alvo-path obrigatorio"
  [ -d "$_pap" ] || _gh_die_usage "check: --projeto-alvo-path nao e diretorio: $_pap"

  # issue #303: nao muda o TSV (consumidores parseiam as colunas); muda o
  # exit (disabled => 1) e o stderr. Chave ausente => saida identica.
  _dis_line=$(_gh_disabled_state "$_pap")
  _dis_state=${_dis_line%%	*}
  _dis_src=${_dis_line#*	}

  _missing=0
  _stale=0
  _divergent=0
  _guard_missing=0
  _guard_stale=0
  _guard_divergent=0
  _plugin_hooks=0
  _dup_hooks=0
  for _h in $_GH_HOOKS; do
    if _gh_present "$_pap" "$_h"; then
      _st_file="present"
    else
      _st_file="missing"
    fi
    if _gh_registered "$_pap" "$_h"; then
      _st_reg="registered"
    else
      _st_reg="unregistered"
    fi
    _st_fresh=$(_gh_freshness "$_pap" "$_h")
    if [ "$_verify_reg" = 1 ]; then
      _st_verify=$(_gh_verify_registration "$_pap" "$_h")
    fi

    # Hook provido pelo PLUGIN: roda de fato, independentemente de existir
    # copia classica no projeto. As 3 dimensoes passam a descrever o que
    # VAI EXECUTAR, que e o que o consumidor pergunta:
    #   present   — o arquivo existe (no plugin)
    #   registered— o hooks.json do plugin o registra
    #   current   — e a propria copia do plugin; nao ha snapshot a envelhecer
    #               (o plugin e versionado e atualizado como unidade)
    # Os tokens NAO mudam: introduzir um valor novo quebraria consumidores
    # que casam exatamente estes literais.
    if _gh_plugin_provides "$_h"; then
      _plugin_hooks=$((_plugin_hooks + 1))
      # Copia classica registrada TAMBEM => o hook roda DUAS vezes (o mesmo
      # caso que `cstk hooks install` ja alerta ao pular o provisionamento).
      # Para metricas isso e contagem dupla; para a guarda de Bash, so custo.
      if [ "$_st_file" = "present" ] && [ "$_st_reg" = "registered" ]; then
        _dup_hooks=$((_dup_hooks + 1))
      fi
      _st_file="present"
      _st_reg="registered"
      _st_fresh="current"
      if [ "$_verify_reg" = 1 ]; then
        _st_verify="canonical"
      fi
    fi

    if [ "$_verify_reg" = 1 ]; then
      printf '%s\t%s\t%s\t%s\t%s\n' "$_h" "$_st_file" "$_st_reg" "$_st_fresh" "$_st_verify"
    else
      printf '%s\t%s\t%s\t%s\n' "$_h" "$_st_file" "$_st_reg" "$_st_fresh"
    fi
    if [ "$_st_file" != "present" ] || [ "$_st_reg" != "registered" ]; then
      _missing=$((_missing + 1))
      [ "$_h" = "pretooluse-bash-guard.sh" ] && _guard_missing=1
    elif [ "$_st_fresh" = stale ]; then
      # So conta como stale o hook que de fato rodaria (present+registered);
      # hook ausente ja esta contabilizado em _missing.
      _stale=$((_stale + 1))
      [ "$_h" = "pretooluse-bash-guard.sh" ] && _guard_stale=1
    fi
    if [ "$_verify_reg" = 1 ] && [ "$_st_verify" = divergent ]; then
      _divergent=$((_divergent + 1))
      [ "$_h" = "pretooluse-bash-guard.sh" ] && _guard_divergent=1
    fi
  done

  # --include-loose-usage: 4a linha aditiva para o hook opt-in. NUNCA soma
  # a _missing/_stale/_divergent — o hook e opt-in, sua ausencia jamais e
  # anomalia; o exit continua derivado apenas dos hooks de _GH_HOOKS.
  if [ "$_include_loose" = 1 ]; then
    _lh="posttooluse-loose-usage.sh"
    if _gh_present "$_pap" "$_lh"; then
      _lst_file="present"
    else
      _lst_file="missing"
    fi
    if _gh_registered "$_pap" "$_lh"; then
      _lst_reg="registered"
    else
      _lst_reg="unregistered"
    fi
    _lst_fresh=$(_gh_freshness "$_pap" "$_lh")
    # 5a coluna: GATE de ambiente (issue #162). Observacao pura sobre o
    # ambiente DESTA invocacao — nunca o veredito "o hook captura/nao
    # captura", que depende do ambiente do processo `claude`. Ver o bloco
    # LIMITE DA OBSERVACAO no cabecalho.
    if [ -n "${CSTK_OTEL_ENDPOINT:-}" ]; then
      _lst_gate="endpoint-set"
    else
      _lst_gate="endpoint-unset"
    fi
    # --verify-registration NUNCA emite a coluna canonical/divergent para
    # esta linha (contrato original preservado): a 5a posicao aqui e, e
    # continua sendo, a dimensao de gate.
    printf '%s\t%s\t%s\t%s\t%s\n' "$_lh" "$_lst_file" "$_lst_reg" "$_lst_fresh" "$_lst_gate"

    # Diagnostico: so quando o hook de fato RODARIA (present+registered) e
    # ainda assim capturaria zero. Hook ausente/nao registrado ja e opt-in
    # nao exercido — nada a dizer.
    if [ "$_quiet" = 0 ] && [ "$_lst_file" = "present" ] && [ "$_lst_reg" = "registered" ] \
       && [ "$_lst_gate" = "endpoint-unset" ]; then
      _gh_err "posttooluse-loose-usage.sh esta present+registered, mas CSTK_OTEL_ENDPOINT esta AUSENTE no ambiente desta invocacao — o hook gateia nessa variavel (Passo 1) e sai 0 mudo, entao a captura de consumo avulso fica INERTE e 'cstk usage' responde 'nao medido'."
      _gh_err "  Remediacao: exportar CSTK_OTEL_ENDPOINT no ambiente do processo 'claude' — o wrapper 'claude()' de 'cstk help telemetry' (README.md, secao de telemetria) faz isso a cada lancamento."
      _gh_err "  Se o wrapper JA estiver instalado, esta leitura pode ser um falso alarme: o ambiente que conta e o do processo 'claude', nao o deste terminal."
    fi
  fi

  # Efetividade (issue #189): `present registered current` responde sobre o
  # PROJETO-ALVO; nenhuma das tres colunas responde "esses hooks vao disparar
  # na sessao que conduz esta execucao?". O harness carrega hooks da RAIZ DA
  # SESSAO e a guarda ancora "ha execucao ativa?" no cwd/ancestrais — com o
  # alvo fora da raiz, 3/3 verde e guarda inerte (tool_calls=0 medido em 3
  # ondas). Aviso em stderr (nao muda o TSV nem o exit: consumidores parseiam
  # as 4 colunas; o gate real e session-scope.sh check no pre-flight dos
  # commands). Forma PURA `verdict`: nunca grava enforcement-log daqui.
  if [ "$_quiet" = 0 ] && [ -n "$_GH_RR_SELF_DIR" ] && [ -f "$_GH_RR_SELF_DIR/session-scope.sh" ]; then
    if _ss_out=$(sh "$_GH_RR_SELF_DIR/session-scope.sh" verdict --projeto-alvo-path "$_pap" 2>/dev/null); then
      :
    elif [ "$?" -eq 4 ]; then
      _ss_root=$(printf '%s\n' "$_ss_out" | sed -n 's/^session_root=//p')
      _gh_err "ATENCAO: hooks registrados em $_pap NAO sao efetivos nesta sessao — raiz da sessao e ${_ss_root:-?}, e o harness so carrega hooks (e ancora a guarda) na raiz. Estado real: guarda de Bash INERTE, tool_calls=0 (issue #189)."
      _gh_err "  Remediacao: abra a sessao no projeto-alvo (cd $_pap && claude). O pre-flight dos commands 00c recusa esta combinacao por default (session-scope.sh check)."
    fi
  fi

  if [ "$_quiet" = 0 ]; then
    case "$_dis_state" in
      disabled)
        _gh_err "ATENCAO: disableAllHooks=true em $(_gh_disabled_files "$_pap" "$_dis_src") — o Claude Code NAO executa nenhum hook (nem os do plugin). Estado real: guarda de Bash INERTE, tool_calls=0, mesmo com os hooks provisionados (issue #303)."
        if [ "$_dis_src" = local ]; then
          _gh_err "  Remediacao: remova a chave (ou troque por false) em $_pap/.claude/settings.local.json. Reinstalar os hooks NAO resolve."
        else
          _gh_err "  Remediacao: remova a chave (ou troque por false) nos arquivos acima, ou ponha \"disableAllHooks\": false em $_pap/.claude/settings.local.json (a camada local vence as demais). Reinstalar os hooks NAO resolve."
        fi
        ;;
      indeterminate)
        _gh_err "AVISO: nao foi possivel ler disableAllHooks em $(_gh_disabled_files "$_pap" "$_dis_src") (JSON invalido ou valor nao-booleano) — se a chave estiver ligada, nenhum hook roda nesta sessao."
        ;;
    esac
  fi

  # Origem plugin: informativo, nunca anomalia. Sem esta linha o operador ve
  # "N/N ativos" sem saber de onde vem, e nao entende por que nao ha nada em
  # <PAP>/.claude/hooks/. Omitida com disableAllHooks=true: "ativos" seria falso.
  if [ "$_quiet" = 0 ] && [ "$_plugin_hooks" -gt 0 ] && [ "$_dis_state" != disabled ]; then
    _gh_err "$_plugin_hooks de $_GH_HOOKS_TOTAL hooks 00c sao providos pelo PLUGIN cstk (hooks.json), nao pela copia classica em $_pap/.claude/hooks/ — ativos, nada a provisionar."
  fi
  if [ "$_quiet" = 0 ] && [ "$_dup_hooks" -gt 0 ]; then
    _gh_err "ATENCAO: $_dup_hooks hook(s) registrados DUAS vezes (plugin + copia classica em $_pap/.claude/settings.json ou settings.local.json) — cada tool call e contado em dobro."
    _gh_err "  Remediacao: remova o bloco classico (o plugin vence) — 'cstk hooks install --project-path $_pap' oferece a remocao."
  fi

  if [ "$_missing" -eq 0 ] && [ "$_stale" -eq 0 ] && [ "$_divergent" -eq 0 ]; then
    [ "$_dis_state" = disabled ] && return 1
    return 0
  fi

  if [ "$_quiet" = 0 ]; then
    if [ "$_missing" -gt 0 ]; then
      _gh_err "$_missing de $_GH_HOOKS_TOTAL hooks 00c NAO estao ativos em $_pap/.claude/"
    fi
    if [ "$_stale" -gt 0 ]; then
      _gh_err "$_stale de $_GH_HOOKS_TOTAL hooks 00c estao STALE em $_pap/.claude/hooks/ (copia diverge do catalogo)"
    fi
    if [ "$_divergent" -gt 0 ]; then
      _gh_err "$_divergent de $_GH_HOOKS_TOTAL hooks 00c estao com registro DIVERGENTE (settings.json/settings.local.json aponta para outro comando)"
    fi
    if [ "$_guard_missing" = 1 ]; then
      _gh_err "ATENCAO: pretooluse-bash-guard.sh inativo — a guarda fail-closed de Bash NAO esta enforced nesta execucao."
    fi
    if [ "$_guard_stale" = 1 ]; then
      _gh_err "ATENCAO: pretooluse-bash-guard.sh STALE — a guarda roda com regras de uma versao anterior do catalogo."
    fi
    if [ "$_guard_divergent" = 1 ]; then
      _gh_err "ATENCAO: pretooluse-bash-guard.sh com registro DIVERGENTE — o \"command\" registrado nao aponta para a copia canonica."
    fi
    _gh_err "Remediacao (so os hooks; rode uma vez):"
    _gh_err "  cstk hooks install --project-path $_pap"
    _gh_err "Alternativa (tambem duplica skill+commands+agents no repo):"
    _gh_err "  cd $_pap && cstk install --scope project agente-00c-runtime"
    _gh_err "Sem isso: a guarda de Bash nao e enforced e tool_calls fica 0 em todas as ondas."
  fi
  return 1
}

_gh_cmd_tick_mode() {
  _pap=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --projeto-alvo-path) _pap=$2; shift 2 ;;
      *) _gh_die_usage "tick-mode: flag desconhecida: $1" ;;
    esac
  done
  [ -n "$_pap" ] || _gh_die_usage "tick-mode: --projeto-alvo-path obrigatorio"

  # disableAllHooks=true (issue #303): nenhum hook roda, nem o do plugin —
  # por isso este teste vem ANTES do ramo do plugin. Sem ele o orquestrador
  # nao tickaria e tool_calls zeraria em silencio. "indeterminate" nao
  # rebaixa: errar para "manual" com o hook ativo conta em DOBRO.
  _tm_dis=$(_gh_disabled_state "$_pap")
  if [ "${_tm_dis%%	*}" = disabled ]; then
    printf 'manual\n'
    return 0
  fi

  # Provido pelo PLUGIN: o hook JA ticka. Devolver "manual" aqui faria o
  # orquestrador tickar tambem, e `state-ondas.sh end` soma as duas fontes
  # (ticks manuais + linhas do sidecar) => tool_calls em DOBRO. Este ramo vem
  # ANTES do teste de copia classica porque no modo plugin ela nao existe —
  # e a ausencia dela nao significa metrica ausente.
  if _gh_plugin_provides "posttooluse-tool-call-tick.sh"; then
    printf 'hook\n'
    return 0
  fi

  if ! _gh_present "$_pap" "posttooluse-tool-call-tick.sh" \
     || ! _gh_registered "$_pap" "posttooluse-tool-call-tick.sh"; then
    printf 'manual\n'
    return 0
  fi

  # Ativo mas CEGO ao backend em uso: copia anterior a hooks-db-parity (so
  # le state.json) num projeto que ja tem state.db. Nesse par o hook nunca
  # ticka — rebaixa para manual em vez de zerar a metrica em silencio.
  # Fora desse par (copia cega + backend JSON) o hook funciona: devolver
  # "manual" ali produziria contagem DUPLA.
  if _gh_backend_blind "$_pap" "posttooluse-tool-call-tick.sh" \
     && _gh_has_state_db "$_pap"; then
    printf 'manual\n'
    return 0
  fi

  printf 'hook\n'
  return 0
}

# ---------- dispatch ----------

[ "$#" -gt 0 ] || _gh_die_usage "subcomando obrigatorio: check|tick-mode|hooks-disabled"

_gh_sub=$1
shift
case "$_gh_sub" in
  check)          _gh_cmd_check "$@" ;;
  tick-mode)      _gh_cmd_tick_mode "$@" ;;
  hooks-disabled) _gh_cmd_hooks_disabled "$@" ;;
  -h|--help)
    cat >&2 <<'HELP'
guard-hooks-status.sh — hooks 00c provisionados no projeto-alvo? (READ-ONLY)

USO:
  guard-hooks-status.sh check     --projeto-alvo-path PATH [--quiet]
                                   [--include-loose-usage] [--verify-registration]
  guard-hooks-status.sh tick-mode --projeto-alvo-path PATH
  guard-hooks-status.sh hooks-disabled --projeto-alvo-path PATH

check     TSV <hook>\t<present|missing>\t<registered|unregistered>\t<current|stale|unknown>;
          exit 0 se os 3 ativos E atuais, 1 caso contrario.
          --include-loose-usage acrescenta 4a linha (posttooluse-loose-usage.sh)
          com 5a coluna de GATE (endpoint-set|endpoint-unset: CSTK_OTEL_ENDPOINT
          setado no ambiente DESTA invocacao? sem ele o hook sai 0 mudo e a
          captura fica inerte — issue #162); nao afeta o exit.
          --verify-registration acrescenta 5a coluna
          (canonical|divergent|indeterminate) aos 3 hooks obrigatorios — nunca
          a linha de loose-usage; "divergent" muda exit p/ 1.
          Invoque cada flag SEPARADA da chamada baseline (nunca combinadas).
tick-mode "hook" ou "manual" — o orquestrador so ticka na mao em "manual".
          "manual" tambem quando a copia do hook e cega a backend (pre
          hooks-db-parity) e o projeto ja usa state.db, e quando
          disableAllHooks=true desliga todos os hooks.
hooks-disabled
          "<disabled|enabled|indeterminate>\t<fonte>" — disableAllHooks
          desliga os hooks? fonte: local|user|project|user,project|-.
          check sai 1 (ATENCAO em stderr) quando disabled (issue #303).

Remediacao quando faltam ou estao stale:
  cstk hooks install --project-path PATH
HELP
    exit 2
    ;;
  *) _gh_die_usage "subcomando desconhecido: $_gh_sub" ;;
esac
