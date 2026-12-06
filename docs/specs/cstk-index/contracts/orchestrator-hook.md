# Contract: regeneracao automatica nos commands pai — [PROPOSTA — a validar na implementacao]

**Feature**: `cstk-index` | FR-020, FR-021, FR-022

## Onde

Secao nova, com o mesmo texto normativo, em cada um dos 4 commands pai:

| Arquivo | Posicao |
|---------|---------|
| `plugins/cstk/commands/feature-00c.md` | apos `### 6. Cleanup` |
| `plugins/cstk/commands/feature-00c-resume.md` | apos `### 5. Cleanup` |
| `plugins/cstk/commands/agente-00c.md` | apos `### 5.ter Liberacao do lock`, antes de `### 6. Apresentacao do resultado` |
| `plugins/cstk/commands/agente-00c-resume.md` | apos `### 8.ter Encerramento do servidor MCP em estado terminal`, antes de `### 9. Apresentar resultado ao operador` |

Os prompts-base dos orquestradores (`plugins/cstk/agents/agente-00c-*.md`) NAO mudam.

## Condicao de disparo

```text
status  = state-rw.sh get --field '.execution.status'
reason  = state-rw.sh get --field '.execution.termination_reason'
dispara SSE status = concluida E reason em {concluido, concluido_roadmap}
```

Qualquer outro valor (incluindo `abortada`, `aguardando_humano`, `em_andamento`, leitura falha) ->
nao dispara, sem mensagem.

## Invocacao

- Script resolvido pela mesma ordem de catalogo do runtime: `<projeto>/.claude/skills/cstk-index/`,
  `${CLAUDE_PLUGIN_ROOT}/skills/cstk-index/`, `~/.claude/skills/cstk-index/`.
- `cstk-index.sh generate --root "<.execution.target_project_path>" --quiet`, stdout+stderr
  capturados, exit code capturado. A validacao de `--root` do gerador (FR-025: canonicalizacao,
  existe e e diretorio, escreve so em `<root>/docs/README.md`) protege de valor inesperado em
  `target_project_path`.

## Resultado visivel (FR-021)

| Situacao | Linha no resumo final ao operador |
|----------|-----------------------------------|
| exit 0 | a linha `cstk-index: status=...` do proprio script |
| script ausente | `cstk-index: indice nao regenerado (skill cstk-index nao instalada)` |
| `target_project_path` vazio/ilegivel | `cstk-index: indice nao regenerado (target_project_path indisponivel)` |
| exit != 0 | `cstk-index: indice nao regenerado (exit <n>): <primeira linha do stderr>` |

## Invariantes

- H1: nenhum `git add`/`git commit` de `docs/README.md` por este passo (FR-022); como roda apos o
  Cleanup, o commit local do Cleanup tambem nao o inclui.
- H2: nenhuma falha deste passo altera `.execution.*`, o exit code do command ou o agendamento.
- H3: uma execucao `/agente-00c` dispara no maximo uma vez (o command pai so observa o terminal da
  execucao inteira).
