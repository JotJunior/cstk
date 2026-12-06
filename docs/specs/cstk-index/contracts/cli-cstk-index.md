# Contract: `cstk-index.sh` (CLI) — [PROPOSTA — a validar na implementacao]

**Feature**: `cstk-index` | **Path**: `plugins/cstk/skills/cstk-index/scripts/cstk-index.sh`

Interface nova (nao existe hoje); este contrato e uma proposta de design, nao a descricao de algo
ja implementado.

## Synopsis

```text
cstk-index.sh generate [--root DIR] [--quiet]
cstk-index.sh check    [--root DIR]
cstk-index.sh --help
```

- `--root DIR`: raiz do projeto (default: diretorio corrente); canonicalizada (diretorio fisico, `cd -P`) antes do uso (FR-025). O alvo e sempre `DIR/docs/README.md`;
  as fontes sao `DIR/docs/specs/` e `DIR/plugins/`. Nenhum outro caminho e escrito.
- `--quiet`: suprime o relatorio humano; mantem a linha de relatorio de maquina.

## Output (stdout)

Ultima linha, sempre, em formato `chave=valor` separado por espaco:

```text
cstk-index: status=<status> added=<n> removed=<n> changed=<n> active=<n> archived=<n> living=<n> skills=<n> commands=<n> agents=<n>
```

Sem `--quiet`, linhas humanas antes dela listam as chaves adicionadas/removidas/alteradas (uma por
linha, prefixo `+`, `-`, `~`). Erros vao para stderr com prefixo `cstk-index: erro:`.

## Exit codes

| Exit | `generate` | `check` |
|------|-----------|---------|
| 0 | `created`, `updated`, `unchanged` ou `nothing-to-index` | `up-to-date` (ou `nothing-to-index` sem arquivo) |
| 1 | erro de E/S (sem permissao, `mv` falhou), `docs`/`docs/README.md` symlink (FR-025) ou filtro de segredos ausente/falho (FR-026); arquivo original intacto | erro de leitura |
| 2 | uso incorreto (subcomando/flag desconhecida, `--root` inexistente ou nao diretorio) | idem |
| 3 | — | `outdated` (gerar mudaria o arquivo) |
| 4 | `refused`: marcadores inconsistentes; nenhuma escrita | idem |

## Invariantes

- I1: `generate` duas vezes sem mudanca no disco -> segunda sai `status=unchanged` e o mtime de
  `docs/README.md` nao muda.
- I2: `check` nunca cria, altera nem remove arquivo (nem temporario fora de `$TMPDIR`).
- I3: conteudo fora das regioes geradas e byte-a-byte preservado.
- I4: saida independente de locale (`LC_ALL=C` interno) e da ordem do `find`.
- I5: conteudo de arquivos lidos e tratado como dado: nenhum e executado, `source`-ado ou avaliado.
- I6: todo texto copiado das fontes passa por `secrets-filter.sh scrub` antes de ser escrito (FR-026); `CSTK_INDEX_SECRETS_FILTER` (so teste/dev) sobrescreve o caminho do filtro.
