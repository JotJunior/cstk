#!/bin/sh
# pretooluse-bash-guard.sh — hook PreToolUse/Bash: interceptacao enforced e
# fail-closed de comandos Bash durante execucoes ativas agente-00c/feature-00c
# (US1 — enforced-guards, FR-001/FR-002/FR-006/FR-007/FR-016).
#
# Ref: docs/specs/enforced-guards/{spec.md, contracts/pretooluse-hook.md,
#      contracts/enforcement-log.md, data-model.md::GuardHookRegistration
#      /EnforcementDecisionLog, research.md Decision 1/2/3/5/8/10}.
#
# Casca fina (research.md Decision 2): so faz parsing do stdin do harness e
# deteccao de execucao ativa; a DECISAO de regra e delegada 100% ao
# bash-guard.sh JA EXISTENTE e INALTERADO (nunca reimplementa blocklist nem
# whitelist aqui).
#
# jq: dependencia OPCIONAL confinada a este arquivo (Constitution 1.1.0
# Principio II carve-out — ver research.md Decision 2). Sem jq nao da pra
# parsear o stdin do harness com seguranca -> fail-closed imediato
# (MECANISMO_FALHOU), sem linha de log (nao ha como resolver `cwd` sem jq;
# limitacao documentada, nao um gap silencioso).
#
# Contrato de I/O (fonte: doc oficial do harness, https://code.claude.com/docs/en/hooks
# — ver research.md Decision 1): stdin = JSON {cwd, tool_name, tool_input.command,
# ...}. O proprio script SEMPRE sai com exit 0 — o harness so entende
# bloqueio via o JSON de hookSpecificOutput, nao via exit code != 0
# (Decision 1 escolheu esse mecanismo em vez de `exit 2`).
#
# Caso 1 (fora de escopo OU comando permitido): exit 0, stdout vazio.
# Caso 2 (bloqueado, por regra ou por falha do mecanismo): exit 0 + stdout
#   {"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"<PREFIXO>: <motivo>"}}
#
# Evento PreSkillShellCommand (issue #251, Claude Code >= 2.1.332, opt-in via
# `cstk hooks install --with-skill-shell-guard`): o MESMO script e registrado
# para o comando shell inline (`!`<cmd>``) que uma skill/command executa ao
# carregar. Contrato observado (spike com `claude -p` 2.1.332, 2026-11-28 +
# https://code.claude.com/docs/en/hooks#preskillshellcommand): stdin traz os
# mesmos `cwd`/`tool_name` (Bash|PowerShell)/`tool_input.command` do
# PreToolUse, mais `hook_event_name`="PreSkillShellCommand", `command_name`
# (skill que carrega) e `command_source`. A recusa usa o mesmo JSON
# `permissionDecision:"deny"` (o harness aceita hookEventName PreToolUse ou
# PreSkillShellCommand) e o modelo le `[not run: blocked by hook: <motivo>]`
# no lugar da saida. A unica diferenca de comportamento e a trilha: o log
# grava `source:"preskillshell-bash-guard"` + `skill_command`. Comando inline
# que pede permissao NAO roda no carregamento (vira instrucao para o modelo,
# que o executa pela tool Bash — ja coberta pelo PreToolUse).
#
# Varredura de confianca do repositorio (issue #257): comando aprovado pelo
# bash-guard.sh segue para `repo-trust-scan.sh check`, que so varre quando o
# comando executa codigo do projeto (pytest, npm test, make...) e nega com
# REGRA_VIOLADA (categoria `repo-trust-<sinal>`) diante de sinal high de
# repositorio adulterado. Gatilho e regras vivem no script, nao aqui.
#
# Segredos no commit (issue #257): passou pelo repo-trust-scan.sh, o comando
# segue para `commit-secrets-scan.sh check`, que so age diante de
# `git commit` e nega com REGRA_VIOLADA (categorias `commit-secrets`,
# `commit-secrets-policy-change`, `commit-stage-inline`) quando o gitleaks
# acusa segredo no que o commit levaria. Sem gitleaks instalado o commit
# passa, e a linha do log sai com categoria `commit-secrets-skipped`.
#
# Read/Glob/Grep (issue #287): o mesmo script e registrado para essas tools
# (matcher `Bash|PowerShell|Read|Glob|Grep`). Elas nao passam por comando
# Bash, entao so os CAMINHOS do tool_input seguem para
# `bash-guard.sh check-path`, que nega perfil de navegador (cookies, logins
# salvos) e chaveiro do sistema com REGRA_VIOLADA. Payload observado no
# Claude Code 2.1.346 (hook de dump, 2026-12-13): Read {file_path};
# Glob {pattern, path}; Grep {pattern, path, glob}. Fora de execucao ativa,
# mesma zero interferencia do Bash.
#
# Resolucao de bash-guard.sh/secrets-filter.sh (gap nao coberto pelos
# artefatos de /plan — resolvido aqui, task 2.1): o hook e provisionado
# standalone em <projeto>/.claude/hooks/ (data-model.md GuardHookRegistration),
# desacoplado de onde a skill agente-00c-runtime foi instalada (escopo
# project, plugin OU global). Candidatos tentados em ordem, primeiro
# existente+executavel vence:
#   1. sibling relativo ao proprio hook (.../hooks/../scripts/*) — cobre
#      invocacao direta a partir da arvore-fonte do repo (dev/testes: hooks/
#      e scripts/ sao irmaos ali tambem)
#   2. <cwd>/.claude/skills/agente-00c-runtime/scripts/* (escopo project)
#   3. ${CLAUDE_PLUGIN_ROOT}/skills/agente-00c-runtime/scripts/* (escopo
#      plugin — via `_resolve-root.sh` Ordem B, sibling ja tentado no
#      passo 1 acima; dec-027/F3, feature claude-plugin-packaging)
#   4. $HOME/.claude/skills/agente-00c-runtime/scripts/* (escopo global)
#
# Passos 3-4 delegados ao helper compartilhado `_resolve-root.sh`
# (`resolve_runtime_root strict`) — ver bootstrap logo abaixo de
# `_PBG_SELF_DIR`. Ordem B (sibling antes de `${CLAUDE_PLUGIN_ROOT}`) evita
# que um processo pai externo, capaz de exportar essa variavel, redirecione
# o guard fail-closed para um `bash-guard.sh` permissivo sem disparar erro
# (achado de seguranca F3, MEDIUM, dec-027 — ver
# contracts/plugin-artifacts.md Artefato 5).
#
# Deteccao de execucao ativa (feature hooks-db-parity, FASE 3): delegada ao
# helper agnostico a backend `_hook-active-exec.sh`
# (docs/specs/hooks-db-parity/contracts/hook-active-exec.md), substituindo a
# antiga leitura inline triplicada de `state.json`. Precondicionada por um
# pre-check inline com builtins puros (SEC-H1/spec.md FR-008) — se nao ha
# nenhum `state.json`/`state.db` sob `.claude/{agente-00c,feature-00c}-state`,
# o hook sai `0` sem resolver nem sourcear nada (FR-006, 100% das sessoes
# manuais). So DEPOIS do pre-check o helper e resolvido com a ORDEM
# INVERTIDA (dec-026): `$HOME` antes de `<cwd>` — sombrear conteudo
# plantado no repositorio-alvo com a instalacao global controlada pelo
# operador. A ordem original (cwd antes de HOME) permanece INALTERADA para
# `bash-guard.sh`/`secrets-filter.sh` abaixo (resolvidos so apos confirmar
# execucao ativa — nenhuma regressao de superficie).

set -eu

_PBG_NAME="pretooluse-bash-guard"
_PBG_SELF_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" 2>/dev/null && pwd) || _PBG_SELF_DIR=""
# Raiz do projeto-alvo, resolvida por _pbg_precheck_active_scope a partir
# do `.cwd` do payload (que pode estar num subdiretorio). Todo consumidor
# de caminho do projeto — state-dir, whitelist, enforcement-log, catalogo
# `project` — usa ESTA variavel, nunca `_PBG_CWD` cru.
_PBG_SCOPE=""
# Evento do harness que disparou o hook (issue #251). Default PreToolUse
# (inclusive nos denies emitidos antes do parsing); so hook_event_name
# "PreSkillShellCommand" muda o rotulo do deny e do log.
_PBG_EVENT="PreToolUse"
_PBG_SKILL_CMD=""

# Bootstrap: localizar+sourcear `_resolve-root.sh` (feature
# claude-plugin-packaging, task 3.2.1). Ordem B (sibling -> plugin ->
# classico) — sibling primeiro por ser a ancora mais forte (o proprio
# arquivo foi lancado pelo harness a partir de um path ja resolvido);
# cobre tambem o hook standalone-provisionado (sem sibling scripts/) via
# os fallbacks plugin/classico. Falha de bootstrap (nenhum candidato
# legivel) deixa `resolve_runtime_root` indefinida — os chamadores abaixo
# tratam isso como falha de resolucao (fail-closed, nunca erro do proprio
# `set -eu`: a chamada ocorre sempre dentro de teste `if`).
_pbg_rr_helper=""
if [ -n "$_PBG_SELF_DIR" ] && [ -r "$_PBG_SELF_DIR/../scripts/_resolve-root.sh" ]; then
  _pbg_rr_helper="$_PBG_SELF_DIR/../scripts/_resolve-root.sh"
elif [ -n "${CLAUDE_PLUGIN_ROOT:-}" ] && [ -r "${CLAUDE_PLUGIN_ROOT}/skills/agente-00c-runtime/scripts/_resolve-root.sh" ]; then
  _pbg_rr_helper="${CLAUDE_PLUGIN_ROOT}/skills/agente-00c-runtime/scripts/_resolve-root.sh"
elif [ -n "${HOME:-}" ] && [ -r "$HOME/.claude/skills/agente-00c-runtime/scripts/_resolve-root.sh" ]; then
  _pbg_rr_helper="$HOME/.claude/skills/agente-00c-runtime/scripts/_resolve-root.sh"
fi
if [ -n "$_pbg_rr_helper" ]; then
  # shellcheck disable=SC1090 # caminho resolvido dinamicamente pela cadeia de candidatos acima
  . "$_pbg_rr_helper"
fi

_pbg_has_jq() {
  command -v jq >/dev/null 2>&1
}

# _pbg_resolve_dep REL_PATH -> imprime primeiro candidato existente+executavel
# em stdout; exit 1 se nenhum encontrado. REL_PATH ex: "scripts/bash-guard.sh".
_pbg_resolve_dep() {
  _pbg_rel=$1
  if [ -n "$_PBG_SELF_DIR" ] && [ -x "$_PBG_SELF_DIR/../$_pbg_rel" ]; then
    printf '%s' "$_PBG_SELF_DIR/../$_pbg_rel"
    return 0
  fi
  if [ -n "${_PBG_SCOPE:-}" ] && [ -x "$_PBG_SCOPE/.claude/skills/agente-00c-runtime/$_pbg_rel" ]; then
    printf '%s' "$_PBG_SCOPE/.claude/skills/agente-00c-runtime/$_pbg_rel"
    return 0
  fi
  # Plugin (${CLAUDE_PLUGIN_ROOT}) -> classico ($HOME), via helper
  # compartilhado (Ordem B; sibling ja tentado acima, dec-027).
  if _pbg_root=$(resolve_runtime_root strict 2>/dev/null) && [ -n "$_pbg_root" ] \
     && [ -x "$_pbg_root/$_pbg_rel" ]; then
    printf '%s' "$_pbg_root/$_pbg_rel"
    return 0
  fi
  return 1
}

# _pbg_resolve_dep_hae REL_PATH -> cadeia de resolucao IDENTICA a
# _pbg_resolve_dep, exceto por duas diferencas exigidas pelo contrato
# (contracts/hook-active-exec.md §"Ordem MODIFICADA para o helper (SEC-H1)
# [APROVADA — dec-026]"), aplicadas SOMENTE ao sourcing de
# _hook-active-exec.sh:
#   1. ordem invertida: $HOME (escopo global) ANTES de <cwd> (escopo
#      project) — instalacao controlada pelo operador sombreia conteudo
#      plantado no repositorio-alvo.
#   2. teste `-r` (legivel), nao `-x` (executavel) — arquivo sourceable,
#      nao executavel (helpers `_*.sh` do runtime nao tem bit +x).
_pbg_resolve_dep_hae() {
  _pbg_rel=$1
  if [ -n "$_PBG_SELF_DIR" ] && [ -r "$_PBG_SELF_DIR/../$_pbg_rel" ]; then
    printf '%s' "$_PBG_SELF_DIR/../$_pbg_rel"
    return 0
  fi
  # Plugin (${CLAUDE_PLUGIN_ROOT}) -> classico ($HOME), via helper
  # compartilhado (Ordem B; sibling ja tentado acima, dec-027). Classico
  # continua antes de <cwd> (dec-026 — nao alterado por esta insercao).
  if _pbg_root=$(resolve_runtime_root strict 2>/dev/null) && [ -n "$_pbg_root" ] \
     && [ -r "$_pbg_root/$_pbg_rel" ]; then
    printf '%s' "$_pbg_root/$_pbg_rel"
    return 0
  fi
  if [ -n "${_PBG_SCOPE:-}" ] && [ -r "$_PBG_SCOPE/.claude/skills/agente-00c-runtime/$_pbg_rel" ]; then
    printf '%s' "$_PBG_SCOPE/.claude/skills/agente-00c-runtime/$_pbg_rel"
    return 0
  fi
  return 1
}

# _pbg_scope_has_state DIR -> 0 se DIR abriga o state de uma execucao 00c
# (`state.json` OU `state.db` sob `agente-00c-state/` ou
# `feature-00c-state/*/`). Usa EXCLUSIVAMENTE builtins do shell
# (`[ -f ]`, `[ -d ]`) — nenhuma resolucao de dependencia nem sourcing
# acontece dentro nem antes desta checagem (SEC-H1, spec.md FR-008).
_pbg_scope_has_state() {
  _pbg_sh_dir=$1
  [ -n "$_pbg_sh_dir" ] || return 1

  _pbg_sh_agente="$_pbg_sh_dir/.claude/agente-00c-state"
  if [ -f "$_pbg_sh_agente/state.json" ] || [ -f "$_pbg_sh_agente/state.db" ]; then
    return 0
  fi

  _pbg_sh_froot="$_pbg_sh_dir/.claude/feature-00c-state"
  if [ -d "$_pbg_sh_froot" ]; then
    for _pbg_sh_d in "$_pbg_sh_froot"/*/; do
      [ -d "$_pbg_sh_d" ] || continue
      if [ -f "${_pbg_sh_d}state.json" ] || [ -f "${_pbg_sh_d}state.db" ]; then
        return 0
      fi
    done
  fi
  return 1
}

# _pbg_precheck_active_scope -> 0 (existe escopo a checar) assinalando
# `_PBG_SCOPE` com a RAIZ do projeto-alvo; 1 se nenhum candidato abriga
# state (100% das sessoes manuais do operador, FR-006). Substitui o
# pre-check que testava exclusivamente `$_PBG_CWD`.
#
# MOTIVO (bug de deriva de cwd): o `.cwd` do payload NAO e a raiz do
# projeto — e o diretorio corrente do shell da sessao, que gruda em
# qualquer subdiretorio assim que o agente roda um `cd sub && ...` (o cwd
# do Bash persiste entre tool calls). Observado em campo: uma sessao ficou
# ~25h com `.cwd` num subdiretorio do projeto-alvo; o pre-check saiu 1 em
# TODAS as tool calls e a guarda fail-closed ficou inerte justamente
# enquanto o agente mexia em codigo (a metrica de tool_calls, que usa o
# mesmo pre-check, zerou junto — sintoma visivel do mesmo defeito).
#
# Cadeia de candidatos, primeiro que abrigar state vence:
#   1. `$_PBG_CWD` exato — comportamento historico, custo O(1);
#   2. ancestrais de `$_PBG_CWD`, subindo ate a primeira fronteira:
#      `$CLAUDE_PROJECT_DIR` (quando definido), diretorio com `.git`,
#      `/`, ou o teto de 16 niveis;
#   3. `$CLAUDE_PROJECT_DIR` direto — resgata o caso do cwd ter saido da
#      arvore do projeto (ex.: `cd /tmp`), onde subir nao alcanca a raiz.
#
# ORDEM DELIBERADA (seguranca): `$CLAUDE_PROJECT_DIR` e consultado por
# ULTIMO como candidato. Havendo state real alcancavel por cwd/ancestrais,
# a env var nao consegue sombreá-lo — ela so amplia o alcance, nunca
# redireciona a deteccao para outro state (o que, numa guarda fail-closed,
# seria um vetor de bypass: apontar para uma execucao de status terminal
# faria o helper responder "inativa" e a guarda sair 0). Como fronteira
# superior do passo 2, a mesma variavel so RESTRINGE o alcance.
_pbg_precheck_active_scope() {
  if _pbg_scope_has_state "$_PBG_CWD"; then
    _PBG_SCOPE="$_PBG_CWD"
    return 0
  fi

  _pbg_pa_cur="$_PBG_CWD"
  _pbg_pa_depth=0
  while [ "$_pbg_pa_depth" -lt 16 ]; do
    # Fronteira superior: nunca subir acima da raiz do projeto da sessao.
    # Comparacao por igualdade literal (nunca `case`/glob) — um
    # `CLAUDE_PROJECT_DIR` com `*`/`?`/`[` seria interpretado como padrao.
    if [ -n "${CLAUDE_PROJECT_DIR:-}" ] && [ "$_pbg_pa_cur" = "$CLAUDE_PROJECT_DIR" ]; then
      break
    fi

    _pbg_pa_parent="${_pbg_pa_cur%/*}"
    [ -n "$_pbg_pa_parent" ] || _pbg_pa_parent="/"
    [ "$_pbg_pa_parent" = "$_pbg_pa_cur" ] && break
    _pbg_pa_cur="$_pbg_pa_parent"

    if _pbg_scope_has_state "$_pbg_pa_cur"; then
      _PBG_SCOPE="$_pbg_pa_cur"
      return 0
    fi

    # Raiz de repositorio sem state: parar (nao vazar para o projeto-pai).
    [ -e "$_pbg_pa_cur/.git" ] && break
    [ "$_pbg_pa_cur" = "/" ] && break
    _pbg_pa_depth=$((_pbg_pa_depth + 1))
  done

  if [ -n "${CLAUDE_PROJECT_DIR:-}" ] && _pbg_scope_has_state "$CLAUDE_PROJECT_DIR"; then
    _PBG_SCOPE="$CLAUDE_PROJECT_DIR"
    return 0
  fi

  return 1
}

# _pbg_emit_deny PREFIXO MOTIVO -> stdout JSON de bloqueio (jq quando
# disponivel, com escaping seguro via --arg; literal fixo SO no ramo
# jq-ausente, onde o motivo e sempre um texto estatico proprio do hook,
# nunca dado interpolado). Sempre finaliza com exit 0 (Decision 1).
_pbg_emit_deny() {
  _pbg_prefix=$1
  _pbg_motivo=$2
  if _pbg_has_jq; then
    jq -n --arg reason "$_pbg_prefix: $_pbg_motivo" --arg ev "$_PBG_EVENT" \
      '{hookSpecificOutput:{hookEventName:$ev,permissionDecision:"deny",permissionDecisionReason:$reason}}' \
      2>/dev/null
  else
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s: %s"}}\n' \
      "$_pbg_prefix" "$_pbg_motivo"
  fi
  exit 0
}

# _pbg_powershell_form_ok CMD -> exit 0 se CMD e `& <exe> <args>` com <exe>
# terminando em sh/sh.exe/bash/bash.exe e sem metacaractere PowerShell fora
# de aspas (fora: ; | & > < ` ( ) { } $ e quebra de linha; dentro de aspas
# duplas: `$(` e crase). Aspas simples sao literais (`''` = aspa escapada).
_pbg_powershell_form_ok() {
  printf '%s' "$1" | awk '
    BEGIN { RS = "\001" }
    END { if (!seen) exit 1 }
    {
      seen = 1
      s = $0
      sub(/^[ \t]+/, "", s); sub(/[ \t\r\n]+$/, "", s)
      if (substr(s, 1, 1) != "&") exit 1
      s = substr(s, 2); sub(/^[ \t]+/, "", s)
      q = substr(s, 1, 1)
      if (q == "\047" || q == "\"") {
        end = index(substr(s, 2), q); if (end == 0) exit 1
        exe = substr(s, 2, end - 1); rest = substr(s, end + 2)
      } else {
        n = match(s, /[ \t]/)
        if (n == 0) { exe = s; rest = "" } else { exe = substr(s, 1, n - 1); rest = substr(s, n) }
      }
      base = tolower(exe); sub(/^.*[\\\/]/, "", base)
      if (base != "sh" && base != "sh.exe" && base != "bash" && base != "bash.exe") exit 1
      state = 0  # 0 fora, 1 aspas simples, 2 aspas duplas
      len = length(rest)
      for (i = 1; i <= len; i++) {
        c = substr(rest, i, 1); nx = substr(rest, i + 1, 1)
        if (state == 1) {
          if (c == "\047") { if (nx == "\047") i++; else state = 0 }
        } else if (state == 2) {
          if (c == "`" || (c == "$" && nx == "(")) exit 1
          if (c == "\"") state = 0
        } else {
          if (c == "\047") state = 1
          else if (c == "\"") state = 2
          else if (index(";|&><`(){}$\n\r", c) > 0) exit 1
        }
      }
      if (state != 0) exit 1
      exit 0
    }'
}

# _pbg_category_from_stderr TEXTO -> extrai a categoria emitida por
# _bg_emit_block ("categoria=<CAT> —"); fallback para casos de whitelist
# (sem tag categoria=) ou desconhecido.
_pbg_category_from_stderr() {
  _pbg_cat=$(printf '%s' "$1" | sed -n 's/.*categoria=\([^ ]*\).*/\1/p' | sed -n '1p')
  if [ -n "$_pbg_cat" ]; then
    printf '%s' "$_pbg_cat"
    return 0
  fi
  case "$1" in
    *whitelist* | *URL*) printf '%s' "network-not-whitelisted" ;;
    *) printf '%s' "unknown-rule" ;;
  esac
}

# _pbg_scrub_text TEXTO -> aplica secrets-filter.sh scrub e imprime o
# resultado. Achado empirico desta onda (task 2.3, teste adversarial): a
# mensagem de erro de `bash-guard.sh check-whitelist` embute o COMANDO CRU
# ("comando: <cru>") quando a falha e de whitelist de rede — o MUST de
# scrub (Decision 10/CHK020) vale tambem para o `reason`/`permissionDecisionReason`
# exibido ao harness/LLM e gravado no log, nao so para o campo `command` do
# EnforcementDecisionLog. Fail-closed: qualquer falha (resolucao OU scrub em
# si) => placeholder seguro, NUNCA o texto cru sem filtro.
_pbg_scrub_text() {
  if _pbg_sf_bin=$(_pbg_resolve_dep "scripts/secrets-filter.sh" 2>/dev/null); then
    if _pbg_scrubbed=$(printf '%s' "$1" | "$_pbg_sf_bin" scrub 2>/dev/null); then
      printf '%s' "$_pbg_scrubbed"
      return 0
    fi
  fi
  printf '%s' "[secrets-filter indisponivel ou falhou - motivo omitido por seguranca]"
}

# _pbg_write_log OUTCOME COMMAND REASON CATEGORY -> best-effort append em
# <cwd>/.claude/enforcement-log.jsonl (contract enforcement-log.md). Falha
# de escrita NUNCA aborta o hook (efeito colateral, nao gate) — so aviso em
# stderr. So chamada quando ha execucao ativa detectada (_PBG_DETECTED_EXEC
# setado por quem chama).
#
# Ordem OBRIGATORIA scrub-antes-de-truncar (CHK020/task 1.4/Decision 10):
# secrets-filter.sh scrub | cut -c1-500 — NUNCA a ordem inversa.
_pbg_write_log() {
  _pbg_outcome=$1
  _pbg_raw_cmd=$2
  _pbg_reason=$3
  _pbg_category=$4

  _pbg_ts=$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null) || _pbg_ts=""
  _pbg_sf=$(_pbg_resolve_dep "scripts/secrets-filter.sh") || _pbg_sf=""
  if [ -n "$_pbg_sf" ]; then
    _pbg_safe_cmd=$(printf '%s' "$_pbg_raw_cmd" | "$_pbg_sf" scrub 2>/dev/null | cut -c1-500) || _pbg_safe_cmd="[secrets-filter-falhou]"
  else
    _pbg_safe_cmd="[secrets-filter indisponivel - comando omitido por seguranca]"
  fi

  _pbg_source="pretooluse-bash-guard"
  _pbg_skill=""
  if [ "$_PBG_EVENT" = "PreSkillShellCommand" ]; then
    _pbg_source="preskillshell-bash-guard"
    # Nome da skill vem do harness, mas e texto livre de terceiro: mesma
    # ordem scrub-antes-de-truncar do campo command.
    if [ -n "$_pbg_sf" ] && [ -n "$_PBG_SKILL_CMD" ]; then
      _pbg_skill=$(printf '%s' "$_PBG_SKILL_CMD" | "$_pbg_sf" scrub 2>/dev/null | cut -c1-200) || _pbg_skill=""
    fi
  fi

  _pbg_line=$(jq -nc \
    --arg source "$_pbg_source" \
    --arg skill "$_pbg_skill" \
    --arg ts "$_pbg_ts" \
    --arg outcome "$_pbg_outcome" \
    --arg command "$_pbg_safe_cmd" \
    --arg reason "$_pbg_reason" \
    --arg category "$_pbg_category" \
    --arg dexec "$_PBG_DETECTED_EXEC" \
    --arg dpath "$_PBG_DETECTED_PATH" \
    '{source: $source, timestamp: $ts, outcome: $outcome, command: $command,
      reason: (if $reason == "" then null else $reason end),
      category: (if $category == "" then null else $category end),
      detected_execution: (if $dexec == "" then null else $dexec end),
      detected_execution_path: (if $dpath == "" then null else $dpath end)}
     + (if $source == "preskillshell-bash-guard"
        then {skill_command: (if $skill == "" then null else $skill end)}
        else {} end)' \
    2>/dev/null) || return 0

  # Raiz de escopo resolvida (nunca o cwd cru): sem isso, uma tool call
  # disparada de um subdiretorio criaria um `.claude/enforcement-log.jsonl`
  # paralelo la dentro, fatiando a trilha de auditoria da execucao.
  _pbg_log_root="${_PBG_SCOPE:-$_PBG_CWD}"
  mkdir -p "$_pbg_log_root/.claude" 2>/dev/null || :
  printf '%s\n' "$_pbg_line" >>"$_pbg_log_root/.claude/enforcement-log.jsonl" 2>/dev/null \
    || printf '%s: aviso - falha ao gravar enforcement-log.jsonl\n' "$_PBG_NAME" >&2
  return 0
}

# ================= corpo principal =================

# ---------- 1. jq disponivel? (Decision 2 — sem jq, sem parsing seguro) ----------

if ! _pbg_has_jq; then
  _pbg_emit_deny "MECANISMO_FALHOU" "jq ausente, comando nao pode ser validado com seguranca"
fi

# ---------- 2. Ler + parsear stdin (contrato do harness, Decision 1) ----------

_PBG_INPUT=$(cat) || _PBG_INPUT=""

if [ -z "$_PBG_INPUT" ]; then
  _pbg_emit_deny "MECANISMO_FALHOU" "stdin vazio, comando nao pode ser validado com seguranca"
fi

if ! _PBG_CWD=$(printf '%s' "$_PBG_INPUT" | jq -r '.cwd // ""' 2>/dev/null); then
  _pbg_emit_deny "MECANISMO_FALHOU" "stdin invalido (JSON malformado), comando nao pode ser validado com seguranca"
fi
_PBG_TOOL_NAME=$(printf '%s' "$_PBG_INPUT" | jq -r '.tool_name // ""' 2>/dev/null) || _PBG_TOOL_NAME=""
_PBG_CMD=$(printf '%s' "$_PBG_INPUT" | jq -r '.tool_input.command // ""' 2>/dev/null) || _PBG_CMD=""
if [ "$(printf '%s' "$_PBG_INPUT" | jq -r '.hook_event_name // ""' 2>/dev/null)" = "PreSkillShellCommand" ]; then
  _PBG_EVENT="PreSkillShellCommand"
  _PBG_SKILL_CMD=$(printf '%s' "$_PBG_INPUT" | jq -r '.command_name // ""' 2>/dev/null) || _PBG_SKILL_CMD=""
fi

if [ -z "$_PBG_CWD" ]; then
  _pbg_emit_deny "MECANISMO_FALHOU" "campo cwd ausente no payload do harness"
fi

# ---------- 3. Defesa redundante do matcher ("erros do proprio contrato") ----------

case "$_PBG_TOOL_NAME" in
  Bash | PowerShell) ;;
  Read | Glob | Grep)
    # Sem comando Bash: o campo `command` do log leva o tool_input (passa
    # pelo mesmo scrub-antes-de-truncar de _pbg_write_log).
    _PBG_CMD="$_PBG_TOOL_NAME $(printf '%s' "$_PBG_INPUT" | jq -c '.tool_input // {}' 2>/dev/null)"
    ;;
  *) exit 0 ;;
esac

# ---------- 4. Pre-check inline (SEC-H1) + deteccao tri-estado via helper ----------

# Pre-check inline: sem NENHUM state.json/state.db sob agente-00c-state/ ou
# feature-00c-state/*/, o hook sai 0 sem resolver nem sourcear coisa
# alguma — 100% das sessoes manuais do operador (FR-006).
if ! _pbg_precheck_active_scope; then
  exit 0
fi

_PBG_DETECTED_EXEC=""
_PBG_DETECTED_PATH=""

if ! _PBG_HAE_HELPER=$(_pbg_resolve_dep_hae "scripts/_hook-active-exec.sh"); then
  _pbg_write_log "blocked-mechanism-failure" "$_PBG_CMD" "_hook-active-exec.sh ausente ou ilegivel" "mechanism-error"
  _pbg_emit_deny "MECANISMO_FALHOU" "_hook-active-exec.sh ausente ou ilegivel"
fi

# shellcheck disable=SC1090 # caminho resolvido dinamicamente pela cadeia de candidatos acima
. "$_PBG_HAE_HELPER"

# SEC-M2: guarda tolera a espera plena do busy_timeout (200ms), ainda
# folgado dentro do teto de gate de 400ms (FR-005/task 1.6/contracts
# §SEC-M2) — diferente dos hooks de metrica (50ms).
HAE_BUSY_TIMEOUT_MS=200
export HAE_BUSY_TIMEOUT_MS

# Idioma if/else em vez de atribuicao direta de `$(...)` (paridade com o
# padrao ja usado neste arquivo em L189/L269): sob `set -e`, uma atribuicao
# simples cujo command substitution falha aborta o script inteiro — aqui
# exit 1/2 do helper sao caminhos de controle legitimos, nao erros.
if _PBG_HAE_OUT=$(hook_active_exec "$_PBG_SCOPE"); then
  _PBG_HAE_RC=0
else
  _PBG_HAE_RC=$?
fi

case "$_PBG_HAE_RC" in
  0)
    # ativa: <execution_kind>\t<state_dir>\t<backend> — prossegue ao fluxo
    # existente de delegacao ao bash-guard.sh, inalterado (task 3.1.2/3.1.5).
    _PBG_DETECTED_EXEC=$(printf '%s' "$_PBG_HAE_OUT" | cut -f1)
    _pbg_hae_dir=$(printf '%s' "$_PBG_HAE_OUT" | cut -f2)
    _pbg_hae_backend=$(printf '%s' "$_PBG_HAE_OUT" | cut -f3)
    # backend do helper e "sqlite"|"json" (nao a extensao do arquivo) —
    # mapear para o nome de arquivo real lido (state.db / state.json).
    case "$_pbg_hae_backend" in
      sqlite) _pbg_hae_file="state.db" ;;
      *) _pbg_hae_file="state.json" ;;
    esac
    _PBG_DETECTED_PATH="$_pbg_hae_dir/$_pbg_hae_file"
    ;;
  1)
    # inativa (inclui "nenhum state presente" e status terminal, FR-007):
    # sai 0 imediatamente, sem tocar em nenhum arquivo (paridade FR-006).
    exit 0
    ;;
  *)
    # indeterminada (exit 2) ou helper irresolvivel/uso incorreto (demais
    # exits, convencao 127) — MECANISMO_FALHOU, nunca stdout vazio
    # (task 3.1.4; SEC-H2 auto-teto interno do helper, SEC-M3, ja aplicado
    # dentro de hook_active_exec, reclassificado a defesa em profundidade
    # apos dec-039 confirmar com fonte que timeout de PreToolUse = deny).
    _pbg_write_log "blocked-mechanism-failure" "$_PBG_CMD" "hook_active_exec indeterminada (exit $_PBG_HAE_RC)" "mechanism-error"
    _pbg_emit_deny "MECANISMO_FALHOU" "deteccao de execucao ativa indeterminada"
    ;;
esac

# ---------- 4.ter Read/Glob/Grep: repositorios de credenciais (issue #287) ----------
#
# Caminhos checados: file_path, path, glob, o pattern do Glob (que e caminho)
# e path + "/" + pattern|glob (o sufixo pode estar partido entre os dois). O
# pattern do Grep e regex de CONTEUDO e nao e checado. Leitura permitida NAO
# vira linha de log (Read e a tool mais frequente da execucao); so a negacao
# e auditada. Limitacao: Glob/Grep com `path` amplo (o home inteiro, por
# exemplo) que CONTEM um perfil sem cita-lo nao e negado; o Read do arquivo
# em si segue negado.
case "$_PBG_TOOL_NAME" in
  Read | Glob | Grep)
    if ! _PBG_BASH_GUARD=$(_pbg_resolve_dep "scripts/bash-guard.sh"); then
      _pbg_write_log "blocked-mechanism-failure" "$_PBG_CMD" "bash-guard.sh ausente ou nao executavel" "mechanism-error"
      _pbg_emit_deny "MECANISMO_FALHOU" "bash-guard.sh ausente ou nao executavel"
    fi
    if ! _pbg_paths=$(printf '%s' "$_PBG_INPUT" | jq -r '
        .tool_name as $t | (.tool_input // {}) as $i
        | (if $t == "Glob" then $i.pattern elif $t == "Grep" then $i.glob else null end) as $sub
        | [ $i.file_path, $i.path, $i.glob,
            (if $t == "Glob" then $i.pattern else null end),
            (if (($i.path // "") | type) == "string" and ($i.path // "") != ""
                and ($sub | type) == "string" and $sub != ""
             then $i.path + "/" + $sub else null end) ]
        | .[] | select(type == "string" and . != "")' 2>/dev/null); then
      _pbg_write_log "blocked-mechanism-failure" "$_PBG_CMD" "tool_input ilegivel" "mechanism-error"
      _pbg_emit_deny "MECANISMO_FALHOU" "tool_input ilegivel, caminho nao pode ser validado com seguranca"
    fi
    # while + heredoc (nao for): o pattern do Glob traz `*`, que o for
    # expandiria; o loop roda no shell corrente, entao _pbg_emit_deny encerra.
    while IFS= read -r _pbg_p; do
      [ -n "$_pbg_p" ] || continue
      if _pbg_cp_msg=$("$_PBG_BASH_GUARD" check-path --path "$_pbg_p" 2>&1 >/dev/null); then
        continue
      else
        _pbg_cp_rc=$?
      fi
      if [ "$_pbg_cp_rc" = 1 ]; then
        _pbg_category=$(_pbg_category_from_stderr "$_pbg_cp_msg")
        _pbg_cp_msg=$(_pbg_scrub_text "$_pbg_cp_msg")
        _pbg_write_log "blocked-by-rule" "$_PBG_CMD" "$_pbg_cp_msg" "$_pbg_category"
        _pbg_emit_deny "REGRA_VIOLADA" "$_pbg_cp_msg"
      fi
      _pbg_write_log "blocked-mechanism-failure" "$_PBG_CMD" "bash-guard.sh check-path retornou exit $_pbg_cp_rc" "mechanism-error"
      _pbg_emit_deny "MECANISMO_FALHOU" "bash-guard.sh check-path retornou exit $_pbg_cp_rc"
    done <<EOF
$_pbg_paths
EOF
    exit 0
    ;;
esac

# ---------- 4.bis PowerShell: so a forma `& <sh> ...` (issue #228) ----------
#
# As regras do bash-guard.sh sao POSIX: cmdlets nativos (Remove-Item,
# Invoke-WebRequest...) passariam sem categoria. Durante execucao ativa o
# PowerShell so pode CHAMAR o sh (ex.: `& 'C:\Git\bin\sh.exe' -c '<cmd>'`),
# sem encadeamento/subexpressao fora de aspas — o conteudo segue para o
# bash-guard.sh abaixo como qualquer comando Bash.
if [ "$_PBG_TOOL_NAME" = "PowerShell" ] && ! _pbg_powershell_form_ok "$_PBG_CMD"; then
  _pbg_write_log "blocked-by-rule" "$_PBG_CMD" "PowerShell fora da forma & <sh> ..." "powershell-form"
  _pbg_emit_deny "REGRA_VIOLADA" "durante execucao 00c ativa o PowerShell so pode invocar o sh do Git (& <sh.exe> <script>.sh <args> ou & <sh.exe> -c '<comando>'), sem ; | & > < \` ( ) { } \$ fora de aspas"
fi

# ---------- 5. Delegar a bash-guard.sh (task 2.1.2 — nunca reimplementar) ----------

if ! _PBG_BASH_GUARD=$(_pbg_resolve_dep "scripts/bash-guard.sh"); then
  _pbg_write_log "blocked-mechanism-failure" "$_PBG_CMD" "bash-guard.sh ausente ou nao executavel" "mechanism-error"
  _pbg_emit_deny "MECANISMO_FALHOU" "bash-guard.sh ausente ou nao executavel"
fi

# Whitelist file (Decision 8 — dois nomes legados coexistem no codebase;
# tenta ambos, primeiro que existir vence; nenhum -> bash-guard.sh trata
# como whitelist vazia, comportamento ja existente).
_pbg_wl="$_PBG_SCOPE/.claude/agente-00c-whitelist"
if [ ! -f "$_pbg_wl" ]; then
  _pbg_wl_alt="$_PBG_SCOPE/.agente-00c-whitelist.txt"
  [ -f "$_pbg_wl_alt" ] && _pbg_wl="$_pbg_wl_alt"
fi

if ! _pbg_bg_stderr=$(mktemp 2>/dev/null); then
  _pbg_write_log "blocked-mechanism-failure" "$_PBG_CMD" "mktemp indisponivel para capturar diagnostico" "mechanism-error"
  _pbg_emit_deny "MECANISMO_FALHOU" "mktemp indisponivel para capturar diagnostico do bash-guard.sh"
fi

# PowerShell: a forma exigida (4.bis) poe o comando real entre aspas
# (`& sh.exe -c 'git push ...'`), e as regras do bash-guard.sh ancoram em
# inicio/espaco/;|& — aspas viram espaco para o conteudo ser avaliado.
_pbg_guard_cmd=$_PBG_CMD
if [ "$_PBG_TOOL_NAME" = "PowerShell" ]; then
  _pbg_guard_cmd=$(printf '%s' "$_PBG_CMD" | tr "'\"" '  ')
fi

if "$_PBG_BASH_GUARD" check --command "$_pbg_guard_cmd" --whitelist-file "$_pbg_wl" 2>"$_pbg_bg_stderr"; then
  _pbg_bg_exit=0
else
  _pbg_bg_exit=$?
fi
_pbg_bg_msg=$(cat "$_pbg_bg_stderr" 2>/dev/null) || _pbg_bg_msg=""
rm -f "$_pbg_bg_stderr" 2>/dev/null || :

case "$_pbg_bg_exit" in
  0)
    # 5.bis repo-trust-scan.sh (issue #257): comando aprovado pelo bash-guard
    # que executa codigo do projeto (pytest, npm test, make...) so roda se o
    # repositorio nao tiver sinal high de adulteracao. O gatilho e as regras
    # vivem no proprio script (o hook segue casca fina).
    if ! _pbg_rts=$(_pbg_resolve_dep "scripts/repo-trust-scan.sh"); then
      _pbg_write_log "blocked-mechanism-failure" "$_PBG_CMD" "repo-trust-scan.sh ausente ou nao executavel" "mechanism-error"
      _pbg_emit_deny "MECANISMO_FALHOU" "repo-trust-scan.sh ausente ou nao executavel"
    fi
    if ! _pbg_rts_err=$(mktemp 2>/dev/null); then
      _pbg_write_log "blocked-mechanism-failure" "$_PBG_CMD" "mktemp indisponivel para capturar diagnostico" "mechanism-error"
      _pbg_emit_deny "MECANISMO_FALHOU" "mktemp indisponivel para capturar diagnostico do repo-trust-scan.sh"
    fi
    if _pbg_rts_out=$("$_pbg_rts" check --command "$_pbg_guard_cmd" --root "$_PBG_SCOPE" 2>"$_pbg_rts_err"); then
      _pbg_rts_exit=0
    else
      _pbg_rts_exit=$?
    fi
    _pbg_rts_msg=$(cat "$_pbg_rts_err" 2>/dev/null) || _pbg_rts_msg=""
    rm -f "$_pbg_rts_err" 2>/dev/null || :
    case "$_pbg_rts_exit" in
      0)
        # Achado liberado pelo allowlist do operador: allowed, mas auditavel.
        _pbg_ok_reason=""
        _pbg_ok_category=""
        _pbg_rts_allowed=$(printf '%s\n' "$_pbg_rts_out" | awk -F '\t' '$1 == "allowed" { printf "%s%s %s", sep, $2, $3; sep = "; " }')
        if [ -n "$_pbg_rts_allowed" ]; then
          _pbg_ok_reason="repo-trust allowlist: $_pbg_rts_allowed"
          _pbg_ok_category="repo-trust-allowlisted"
        fi

        # 5.ter commit-secrets-scan.sh (issue #257): `git commit` so roda se
        # o gitleaks nao acusar segredo no que o commit levaria. Gatilho e
        # regras vivem no proprio script.
        if ! _pbg_css=$(_pbg_resolve_dep "scripts/commit-secrets-scan.sh"); then
          _pbg_write_log "blocked-mechanism-failure" "$_PBG_CMD" "commit-secrets-scan.sh ausente ou nao executavel" "mechanism-error"
          _pbg_emit_deny "MECANISMO_FALHOU" "commit-secrets-scan.sh ausente ou nao executavel"
        fi
        if ! _pbg_css_err=$(mktemp 2>/dev/null); then
          _pbg_write_log "blocked-mechanism-failure" "$_PBG_CMD" "mktemp indisponivel para capturar diagnostico" "mechanism-error"
          _pbg_emit_deny "MECANISMO_FALHOU" "mktemp indisponivel para capturar diagnostico do commit-secrets-scan.sh"
        fi
        if _pbg_css_out=$("$_pbg_css" check --command "$_pbg_guard_cmd" --root "$_PBG_SCOPE" 2>"$_pbg_css_err"); then
          _pbg_css_exit=0
        else
          _pbg_css_exit=$?
        fi
        _pbg_css_msg=$(cat "$_pbg_css_err" 2>/dev/null) || _pbg_css_msg=""
        rm -f "$_pbg_css_err" 2>/dev/null || :
        case "$_pbg_css_exit" in
          0)
            _pbg_css_allowed=$(printf '%s\n' "$_pbg_css_out" | awk -F '\t' '$1 == "allowed" { printf "%s%s %s", sep, $2, $3; sep = "; " }')
            _pbg_css_skipped=$(printf '%s\n' "$_pbg_css_out" | awk -F '\t' '$1 == "skipped" { printf "%s%s", sep, $4; sep = "; " }')
            if [ -n "$_pbg_css_allowed" ]; then
              _pbg_ok_reason="${_pbg_ok_reason:+$_pbg_ok_reason; }commit-secrets allowlist: $_pbg_css_allowed"
              _pbg_ok_category="commit-secrets-allowlisted"
            elif [ -n "$_pbg_css_skipped" ]; then
              _pbg_ok_reason="${_pbg_ok_reason:+$_pbg_ok_reason; }commit-secrets: $_pbg_css_skipped"
              _pbg_ok_category="commit-secrets-skipped"
            fi
            if [ -n "$_pbg_ok_reason" ]; then
              _pbg_write_log "allowed" "$_PBG_CMD" "$(_pbg_scrub_text "$_pbg_ok_reason")" "$_pbg_ok_category"
            else
              _pbg_write_log "allowed" "$_PBG_CMD" "" ""
            fi
            exit 0
            ;;
          1)
            _pbg_category=$(_pbg_category_from_stderr "$_pbg_css_msg")
            _pbg_css_msg=$(_pbg_scrub_text "$_pbg_css_msg")
            _pbg_write_log "blocked-by-rule" "$_PBG_CMD" "$_pbg_css_msg" "$_pbg_category"
            _pbg_emit_deny "REGRA_VIOLADA" "$_pbg_css_msg"
            ;;
          *)
            # A linha "falha do mecanismo" do stderr diz o que falhou
            # (gitleaks acima do tempo, jq ausente...): sem ela o
            # orquestrador nao tem como agir. Sem essa linha, vale a 1a.
            _pbg_css_line=$(printf '%s\n' "$_pbg_css_msg" | sed -n '/falha do mecanismo/{p;q;}')
            [ -n "$_pbg_css_line" ] || _pbg_css_line=$(printf '%s\n' "$_pbg_css_msg" | sed -n '1p')
            _pbg_css_msg=$(_pbg_scrub_text "$(printf '%s' "$_pbg_css_line" | cut -c1-300)")
            _pbg_write_log "blocked-mechanism-failure" "$_PBG_CMD" "commit-secrets-scan.sh retornou exit $_pbg_css_exit: $_pbg_css_msg" "mechanism-error"
            _pbg_emit_deny "MECANISMO_FALHOU" "commit-secrets-scan.sh retornou exit $_pbg_css_exit: $_pbg_css_msg"
            ;;
        esac
        ;;
      1)
        _pbg_category=$(_pbg_category_from_stderr "$_pbg_rts_msg")
        _pbg_rts_msg=$(_pbg_scrub_text "$_pbg_rts_msg")
        _pbg_write_log "blocked-by-rule" "$_PBG_CMD" "$_pbg_rts_msg" "$_pbg_category"
        _pbg_emit_deny "REGRA_VIOLADA" "$_pbg_rts_msg"
        ;;
      *)
        _pbg_write_log "blocked-mechanism-failure" "$_PBG_CMD" "repo-trust-scan.sh retornou exit $_pbg_rts_exit" "mechanism-error"
        _pbg_emit_deny "MECANISMO_FALHOU" "repo-trust-scan.sh retornou exit $_pbg_rts_exit"
        ;;
    esac
    ;;
  1)
    # Categoria extraida do texto CRU (o marcador "categoria=xxx" e sempre um
    # slug fixo sem secrets, ver bash-guard.sh::_bg_emit_block) — so DEPOIS
    # o texto e escrubado para uso em reason/motivo (nunca o cru daqui pra frente).
    _pbg_category=$(_pbg_category_from_stderr "$_pbg_bg_msg")
    _pbg_bg_msg=$(_pbg_scrub_text "$_pbg_bg_msg")
    _pbg_write_log "blocked-by-rule" "$_PBG_CMD" "$_pbg_bg_msg" "$_pbg_category"
    _pbg_emit_deny "REGRA_VIOLADA" "$_pbg_bg_msg"
    ;;
  *)
    _pbg_write_log "blocked-mechanism-failure" "$_PBG_CMD" "bash-guard.sh retornou exit $_pbg_bg_exit (uso incorreto)" "mechanism-error"
    _pbg_emit_deny "MECANISMO_FALHOU" "bash-guard.sh retornou exit $_pbg_bg_exit (uso incorreto)"
    ;;
esac
