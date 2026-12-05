#!/bin/sh
# sessionstart-wakeup-check.sh — hook SessionStart: avisa, ao abrir uma
# sessao NOVA, que a proxima onda de uma execucao agente-00c/feature-00c
# estava agendada e nao disparou (issue #253, complemento da #248).
#
# Por que existe: desde o Claude Code 2.1.329 o ScheduleWakeup vive na
# sessao que o criou. Quem fecha o terminal e abre um `claude` novo perde o
# agendamento, e a execucao fica `em_andamento` parada sem aviso. A #248
# criou o diagnostico `state-ondas.sh wakeup-check`, mas ele so roda quando
# alguem chama o resume. Este hook o roda sozinho no inicio da sessao.
#
# Tambem avisa da onda ABERTA sem tool call recente (`stalled`, issue #258):
# fechar o terminal no meio de uma onda mata o subagente orquestrador e
# deixa a onda aberta, sem agendamento a vencer. O sinal e indicio (um
# comando longo em background produz o mesmo), e o aviso diz isso.
#
# Contrato do harness (spike `claude -p` 2.1.332 em 2026-11-28 +
# https://code.claude.com/docs/en/hooks#sessionstart):
#   stdin  = JSON com `cwd`, `hook_event_name`="SessionStart" e `source`
#            (startup | resume | clear | compact | fork).
#   stdout = JSON {systemMessage, hookSpecificOutput.additionalContext}:
#            systemMessage aparece ao operador, additionalContext entra no
#            contexto do modelo antes do primeiro prompt (teto de 10.000
#            caracteres do harness).
#   exit   = nao bloqueia nada em SessionStart.
#
# Regras (issue #253):
#   - So `source=startup`. Em `resume` o agendamento da sessao original
#     ainda dispara (aviso seria falso); clear/compact/fork ficam de fora
#     por nao serem sessao nova com agendamento perdido comprovado.
#   - So avisa, nunca retoma nem escreve no state (wakeup-check e
#     read-only; nenhum lock).
#   - Best-effort: jq ausente, runtime irresolvivel, state ilegivel ou
#     qualquer falha => exit 0 sem saida. stderr sempre vazio.
#   - Barato: sem state 00c no projeto, sai antes de resolver qualquer
#     helper (so builtins `[ -f ]`/`[ -d ]`).
#   - O aviso usa so campos estruturados (tipo, short-name validado,
#     horario ISO, atraso inteiro) — nunca texto livre do state.
#   - state-ondas.sh e resolvido pelo sibling (arvore-fonte), pelo plugin
#     ou pela instalacao classica em $HOME — nunca a partir do repositorio
#     aberto (codigo plantado no projeto nao roda no startup da sessao).

_SWC_SELF_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" 2>/dev/null && pwd) || _SWC_SELF_DIR=""
# Teto de state-dirs de feature sondados (cada wakeup-check custa algumas
# leituras de state; o startup da sessao espera o hook terminar).
_SWC_MAX_FEATURES=20

command -v jq >/dev/null 2>&1 || exit 0
_SWC_INPUT=$(cat 2>/dev/null) || exit 0
[ -n "$_SWC_INPUT" ] || exit 0

_SWC_SOURCE=$(printf '%s' "$_SWC_INPUT" | jq -r '.source // ""' 2>/dev/null) || exit 0
[ "$_SWC_SOURCE" = "startup" ] || exit 0
_SWC_CWD=$(printf '%s' "$_SWC_INPUT" | jq -r '.cwd // ""' 2>/dev/null) || exit 0

# _swc_has_state DIR -> 0 se DIR abriga state 00c (so builtins).
_swc_has_state() {
  [ -n "$1" ] || return 1
  if [ -f "$1/.claude/agente-00c-state/state.json" ] || [ -f "$1/.claude/agente-00c-state/state.db" ]; then
    return 0
  fi
  [ -d "$1/.claude/feature-00c-state" ] || return 1
  for _swc_hd in "$1/.claude/feature-00c-state"/*/; do
    if [ -f "${_swc_hd}state.json" ] || [ -f "${_swc_hd}state.db" ]; then
      return 0
    fi
  done
  return 1
}

# _swc_find_scope -> imprime a raiz do projeto: o proprio cwd, um ancestral
# ate a primeira raiz git (teto 16 niveis) ou $CLAUDE_PROJECT_DIR.
_swc_find_scope() {
  _swc_cur=$_SWC_CWD
  _swc_depth=0
  while [ -n "$_swc_cur" ] && [ "$_swc_depth" -le 16 ]; do
    if _swc_has_state "$_swc_cur"; then
      printf '%s' "$_swc_cur"
      return 0
    fi
    [ -e "$_swc_cur/.git" ] && break
    [ "$_swc_cur" = "/" ] && break
    _swc_next=${_swc_cur%/*}
    [ -n "$_swc_next" ] || _swc_next="/"
    _swc_cur=$_swc_next
    _swc_depth=$((_swc_depth + 1))
  done
  if [ -n "${CLAUDE_PROJECT_DIR:-}" ] && _swc_has_state "$CLAUDE_PROJECT_DIR"; then
    printf '%s' "$CLAUDE_PROJECT_DIR"
    return 0
  fi
  return 1
}

_SWC_SCOPE=$(_swc_find_scope) || exit 0

# Resolucao do state-ondas.sh: sibling -> plugin -> classico ($HOME). O
# sibling so vale na arvore do runtime (fonte/plugin/classico); a copia
# provisionada em <projeto>/.claude/hooks/ teria como "sibling" o
# <projeto>/.claude/scripts/ — conteudo do repositorio, nunca executado aqui.
_swc_sib=""
case "$_SWC_SELF_DIR" in
  */.claude/hooks) ;;
  ?*) _swc_sib="$_SWC_SELF_DIR/.." ;;
esac
_SWC_ONDAS=""
for _swc_root in \
  "$_swc_sib" \
  "${CLAUDE_PLUGIN_ROOT:+$CLAUDE_PLUGIN_ROOT/skills/agente-00c-runtime}" \
  "${HOME:+$HOME/.claude/skills/agente-00c-runtime}"; do
  [ -n "$_swc_root" ] || continue
  if [ -r "$_swc_root/scripts/state-ondas.sh" ]; then
    _SWC_ONDAS="$_swc_root/scripts/state-ondas.sh"
    break
  fi
done
[ -n "$_SWC_ONDAS" ] || exit 0

_SWC_LINES=""
_SWC_STALLED=""

# _swc_check KIND SHORT DIR -> acrescenta uma linha a _SWC_LINES quando o
# wakeup-check responde `missed (scheduled-for=<ISO> overdue-seconds=<N>)`,
# ou a _SWC_STALLED quando responde
# `stalled (wave-open last-activity=<ISO> idle-seconds=<N>)`.
_swc_check() {
  _swc_out=$(sh "$_SWC_ONDAS" wakeup-check --state-dir "$3" 2>/dev/null) || return 0
  case "$_swc_out" in
    'missed ('*) ;;
    'stalled ('*)
      _swc_at=$(printf '%s' "$_swc_out" | sed -n 's/.*last-activity=\([0-9T:Z-]*\) .*/\1/p')
      _swc_idle=$(printf '%s' "$_swc_out" | sed -n 's/.*idle-seconds=\([0-9]*\)).*/\1/p')
      case "$_swc_at" in ''|*[!0-9T:Z-]*) return 0 ;; esac
      case "$_swc_idle" in ''|*[!0-9]*) return 0 ;; esac
      _swc_min=$((_swc_idle / 60))
      if [ "$1" = "agente-00c" ]; then
        _swc_line="- agente-00c: onda aberta, ultima tool call em $_swc_at (ha ${_swc_min} min). Se nenhuma outra sessao estiver executando, retome com /agente-00c-resume"
      else
        _swc_line="- feature-00c $2: onda aberta, ultima tool call em $_swc_at (ha ${_swc_min} min). Se nenhuma outra sessao estiver executando, retome com /feature-00c-resume $2"
      fi
      _SWC_STALLED="${_SWC_STALLED}${_swc_line}
"
      return 0
      ;;
    *) return 0 ;;
  esac
  _swc_at=$(printf '%s' "$_swc_out" | sed -n 's/.*scheduled-for=\([0-9T:Z-]*\) .*/\1/p')
  _swc_over=$(printf '%s' "$_swc_out" | sed -n 's/.*overdue-seconds=\([0-9]*\)).*/\1/p')
  case "$_swc_at" in ''|*[!0-9T:Z-]*) return 0 ;; esac
  case "$_swc_over" in ''|*[!0-9]*) return 0 ;; esac
  _swc_min=$((_swc_over / 60))
  if [ "$1" = "agente-00c" ]; then
    _swc_line="- agente-00c: onda prevista para $_swc_at nao disparou (atraso de ${_swc_min} min). Retome com /agente-00c-resume"
  else
    _swc_line="- feature-00c $2: onda prevista para $_swc_at nao disparou (atraso de ${_swc_min} min). Retome com /feature-00c-resume $2"
  fi
  _SWC_LINES="${_SWC_LINES}${_swc_line}
"
}

_swc_adir="$_SWC_SCOPE/.claude/agente-00c-state"
if [ -f "$_swc_adir/state.json" ] || [ -f "$_swc_adir/state.db" ]; then
  _swc_check agente-00c "" "$_swc_adir"
fi

_swc_n=0
if [ -d "$_SWC_SCOPE/.claude/feature-00c-state" ]; then
  for _swc_fd in "$_SWC_SCOPE/.claude/feature-00c-state"/*/; do
    [ -d "$_swc_fd" ] || continue
    _swc_short=$(basename "$_swc_fd")
    # short-name entra na mensagem e no comando sugerido: so o formato
    # canonico (minusculas, digitos, hifen) e aceito.
    case "$_swc_short" in ''|*[!a-z0-9-]*) continue ;; esac
    if [ ! -f "${_swc_fd}state.json" ] && [ ! -f "${_swc_fd}state.db" ]; then
      continue
    fi
    _swc_n=$((_swc_n + 1))
    [ "$_swc_n" -le "$_SWC_MAX_FEATURES" ] || break
    _swc_check feature-00c "$_swc_short" "${_swc_fd%/}"
  done
fi

[ -n "$_SWC_LINES$_SWC_STALLED" ] || exit 0

_swc_msg=""
if [ -n "$_SWC_LINES" ]; then
  _swc_msg="cstk: onda agendada que nao disparou (o agendamento vive na sessao que o criou; esta sessao e nova):
${_SWC_LINES}Para reaproveitar o agendamento original, reabra a sessao que o criou com claude --resume."
fi
if [ -n "$_SWC_STALLED" ]; then
  _swc_stalled_msg="cstk: onda aberta sem tool call recente (a sessao que a executava pode ter sido encerrada; um comando longo em background produz o mesmo sinal):
${_SWC_STALLED}O resume pede confirmacao antes de fechar a onda interrompida."
  if [ -n "$_swc_msg" ]; then
    _swc_msg="${_swc_msg}
${_swc_stalled_msg}"
  else
    _swc_msg=$_swc_stalled_msg
  fi
fi
_swc_ctx="${_swc_msg}
Instrucao para o assistente: informe o operador sobre isto no inicio da conversa e NAO retome nenhuma execucao por conta propria."

jq -nc --arg sys "$_swc_msg" --arg ctx "$_swc_ctx" \
  '{systemMessage: $sys, hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $ctx}}' 2>/dev/null || :
exit 0
