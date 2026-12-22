[English](./cstk-session.md) · **Português (pt-BR)**

# Sessões paralelas (`cstk session`)

> **Trilha avançada** — suporte ao [orquestrador autônomo](./agente-00c.pt-BR.md).

Permite trabalhar em múltiplas features simultaneamente no mesmo repositório sem
colisão de working tree, branch HEAD ou `.claude/agente-00c-state/`. Isola cada
sessão em uma worktree git irmã do repo principal.

```bash
# Iniciar nova sessão (cria worktree + branch + .claude/ filtrado)
cstk session start iniciacao-membro
# → cria <parent>/<repo>-iniciacao-membro/ com branch iniciacao-membro

# Listar sessões ativas
cstk session list
# NAME              BRANCH              IDLE  STATUS   PATH
# iniciacao-membro  iniciacao-membro    0d    CURRENT  /home/jot/Projects/meta-gob-ms-iniciacao-membro
# oauth2-refresh    feat/oauth2         2d    *        /home/jot/Projects/meta-gob-ms-oauth2-refresh

# Abrir PR via gh (idempotente)
cstk session pr iniciacao-membro

# Encerrar sessão (com guards para dirty/unpushed/PR aberto/execução 00c não concluída)
cstk session end iniciacao-membro
# Ou forçar sem prompts:
cstk session end iniciacao-membro --force
```

## Subcomandos

- `start <name> [--reset|--reuse] [--force]` — cria worktree + branch + `.claude/`
  filtrado (exclui `agente-00c-state/`, `agente-00c-archive/`, `insights/`,
  `settings.local.json`, `agente-00c-whitelist`, `agente-00c-report.md`,
  `agente-00c-suggestions.md`, `.agente-00c-state.lock`). Se o checkout
  principal tem `.claude/feature-00c-state/<name>/` preservado por um `end`
  anterior, restaura uma cópia na worktree (`state:  restaurado de ...`) para
  o `/feature-00c --reopen <name>` achar a execução anterior; só a feature
  homônima, nunca outras. `--no-restore-state` pula a restauração.
- `list [--json]` — tabela com `NAME BRANCH IDLE STATUS PATH`; marcadores
  combináveis `CURRENT,*,STALE`
- `end <name> [--force] [--discard-state]` — remove worktree + branch local;
  prompt se há mudanças não commitadas, commits não pushados, PR aberto ou
  execução 00c não concluída na worktree (`em_andamento` ou
  `aguardando_humano`; o aviso cita a execução, o status e a etapa
  corrente). `--force` pula o prompt, mas o aviso de execução não concluída
  continua saindo. O `end` nunca escreve no state: se a execução não vai
  continuar, aborte-a antes (`/feature-00c-abort`, `/agente-00c-abort`).
  Status que não pode ser lido gera só um aviso.
  Antes, copia o state 00c da worktree para o checkout principal (colisão vai
  para `.claude/session-state-backup/<name>/`, exceto o state restaurado pelo
  `start` cujo original não mudou no checkout principal: esse é substituído,
  para o próximo `start` restaurar o state mais novo)
- `checkpoint [--state-dir DIR]` — rodado DENTRO da worktree: copia o state
  00c dela (`.claude/feature-00c-state/<short>/`, `agente-00c-state/`) para o
  `.claude/` do checkout principal na hora, sem remover nada. Os comandos
  `/agente-00c` e `/feature-00c` (e seus resumes) chamam ao fim de cada onda;
  assim, uma worktree removida por fora do `end` (`git worktree remove` cru,
  `rm -rf` + `git worktree prune`) perde no máximo a onda em andamento. Cópia
  gravada pela sessão e inalterada desde então é substituída; state de outra
  origem nunca é tocado (a cópia vai para
  `.claude/session-state-backup/<name>/`), e o `end` reconhece as duas como
  suas. No checkout principal é no-op. `--state-dir` limita a um state.
- `pr <name> [--draft] [--title T] [--body B] [--reviewer USER]` — push + abre
  PR via `gh pr create`; idempotente (retorna URL existente se PR já criado)

**Requisitos**: `git >= 2.36`, `gh` (obrigatório só para `pr`; opcional em `end`).

> **Consumidor programático (desde 8.2.0)**: a leva paralela oferecida pelo
> `/agente-00c` após o modo roadmap compõe `cstk session start <short>` via
> `plugins/cstk/skills/agente-00c-runtime/scripts/parallel-launch.sh emit`
> (ele imprime os comandos; quem executa é o command pai). O script espelha a
> derivação de worktree de `cli/lib/session.sh` (`<pai-do-repo>/<repo>-<short>`)
> mas nunca o carrega nem edita — se mudar a assinatura de `start` ou o nome
> da worktree, atualize também o compositor e `tests/test_parallel-launch.sh`.
> Ver [docs/agente-00c.md](./agente-00c.pt-BR.md#modo-roadmap-e-levas-paralelas-de-features).

## Documentação completa

- [`specs/_archived/cstk-session/spec.md`](./specs/_archived/cstk-session/spec.md) — user stories, FRs, success criteria
- [`specs/_archived/cstk-session/contracts/cli-session.md`](./specs/_archived/cstk-session/contracts/cli-session.md) — exit codes (5-15), flags, output formats
