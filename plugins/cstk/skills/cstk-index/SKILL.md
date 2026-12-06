---
name: cstk-index
description: 'Generate or verify docs/README.md, the navigable index of the project: every feature (active, archived, living capability) with a one-line summary, task progress and links to its artifacts (spec, plan, tasks, research, data model, quickstart, contracts), plus a catalog of all skills, commands and agents of the toolkit. Triggers: "cstk-index", "/cstk-index", "indice da documentacao", "atualizar o indice de docs", "listar todas as skills e features", "docs/README.md", "documentation index". Skip for the status or recommendations of the feature portfolio (use review-features), for a project story deck (use presentation) or for stale feature docs (use reconcile-docs).'
argument-hint: "[check] [--root <dir>]"
allowed-tools:
  - Read
  - Bash
---

# Skill: cstk-index — indice navegavel de docs/

Gera (ou verifica) `docs/README.md`: um mapa do portfolio e do toolkit derivado SO do disco —
nenhum nome, contagem, resumo ou caminho e digitado a mao (Constitution VI). Toda a logica
vive no script POSIX `scripts/cstk-index.sh`; esta skill apenas o executa e relata o resultado.

## Invocacao

```text
/cstk-index              # gera/atualiza docs/README.md no projeto corrente
/cstk-index check        # so verifica, sem escrever (consumivel por script)
```

Execute o script (resolva o diretorio da skill: projeto `.claude/skills/cstk-index/`, plugin,
global `~/.claude/skills/cstk-index/`) e mostre ao operador as linhas `+`/`-`/`~` e a linha final:

```bash
sh <skill-dir>/scripts/cstk-index.sh generate --root .      # gera
sh <skill-dir>/scripts/cstk-index.sh check --root .         # verifica
```

A ultima linha do stdout e sempre
`cstk-index: status=<s> added=<n> removed=<n> changed=<n> active=<n> archived=<n> living=<n> skills=<n> commands=<n> agents=<n>`.

| Exit | Significado |
|------|-------------|
| 0 | `created`/`updated`/`unchanged`/`nothing-to-index` (generate); `up-to-date` (check) |
| 1 | erro de E/S, `docs/` ou `docs/README.md` symlink, ou filtro de segredos ausente/falho |
| 2 | uso incorreto (`--root` inexistente, flag desconhecida) |
| 3 | `check`: `outdated` — gerar mudaria o arquivo |
| 4 | marcadores `cstk-index:` inconsistentes — nenhuma escrita; o erro cita o marcador e a linha |

## Regras

- **Regioes geradas** ficam entre `<!-- cstk-index:begin|end summary|guide|features|catalog -->`: sao
  reescritas a cada geracao. Todo o resto de `docs/README.md` e do humano e e preservado
  byte-a-byte. NUNCA edite a mao o corpo de uma regiao gerada — corrija a fonte ou o gerador.
- Idempotente: duas geracoes sem mudanca no disco deixam o arquivo (e o mtime) intactos.
- Escrita atomica (temporario no mesmo diretorio + `mv`); so escreve `<root>/docs/README.md`.
- Nenhum commit automatico: a alteracao fica no working tree para revisao do operador.
- Resumo de feature: titulo H1 da spec (sem o prefixo `Feature Specification:`) + o titulo da
  primeira User Story, sem numero nem `(Priority: ...)`. Os dois descrevem o que a feature
  entrega; a secao de contexto descreve o estado anterior a implementacao e nao entra. Titulo
  igual ao nome da pasta e descartado; sem titulo nem User Story, `resumo indisponivel`.
- **Project documents** (regiao `guide`): `README.md`/`CONTRIBUTING.md` da raiz do repositorio,
  os `.md` da raiz de `docs/` (briefing, constitution e roadmap primeiro) e os `.md` de um nivel
  nas subpastas de `docs/` (runbooks, contratos, politicas), menos `docs/specs/` e pastas que
  comecam com `_` ou `.`. A coluna Title e o primeiro H1 do arquivo.
- Os orquestradores (`/feature-00c`, `/agente-00c` e os resumes) regeneram o indice ao fim bem
  sucedido da execucao (best-effort, nunca altera o desfecho).

## Dependencia

Todo texto copiado das fontes passa por `secrets-filter.sh scrub` da skill `agente-00c-runtime`
(mesmo perfil `sdd`) antes de ser escrito. Sem o filtro, a geracao e recusada (exit 1,
fail-closed) em vez de gravar texto nao filtrado.

## Gotchas

- **Autolink de URL nua**: `[`, `]`, `<` e `>` do texto de origem sao escapados (nao ha link
  injetado), mas o GitHub ainda transforma `http://...` literal de uma descricao em link
  clicavel. E texto da propria fonte versionada; comportamento aceito.
- **Conteudo nao versionado entra no README**: o gerador le o disco, inclusive specs ainda nao
  commitadas. Revise o diff de `docs/README.md` antes de commitar.
- **Regioes entre marcadores sao reescritas**: edicoes manuais dentro delas se perdem. Texto
  manual vai antes, entre ou depois das regioes.
- **Symlinks sao ignorados**: arquivo ou pasta symlink de fonte nunca e lido (`sem spec`/
  `nao documentado`); `docs/` ou `docs/README.md` symlink recusa a escrita (exit 1).
- **`--root`**: canonicalizado; inexistente ou nao diretorio e exit 2. O hook dos orquestradores
  passa `.execution.target_project_path`.
- **Marcadores quebrados** (begin sem end, duplicados, nome desconhecido): exit 4 sem escrita;
  conserte o marcador citado no erro.
- **Limite de 200 caracteres** de resumo/descricao e medido em bytes (`LC_ALL=C`): texto com
  muitos acentos e cortado um pouco antes, sempre em fronteira de palavra.
