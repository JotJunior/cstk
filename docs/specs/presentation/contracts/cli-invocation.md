# Contract: Invocacao de `/presentation` e dos scripts

Convencao comum: dados em stdout, diagnostico em stderr. Exit `0`
sucesso, `1` violacao/erro de conteudo, `2` uso incorreto ou arquivo de
entrada inexistente.

## `/presentation`

```
/presentation [--docs <dir>] [--out <dir>] [--lang pt-BR|en] [--render-only] [--full]
```

| Flag | Default | Efeito |
|------|---------|--------|
| `--docs` | `docs` | raiz das docs a varrer |
| `--out` | `docs/presentation` | destino de `story.md`, `summary.md`, `inventory.tsv`, `index.html`, `summary.html` |
| `--lang` | idioma do briefing (pt-BR se ausente) | idioma do texto e dos rotulos |
| `--render-only` | off | so valida e renderiza as duas pecas; nao toca `story.md`, `summary.md` nem `inventory.tsv` |
| `--full` | off | ignora o diff e reescreve a story inteira e o resumo |

Toda criacao ou reescrita da versao completa gera tambem a versao resumida
(`summary.md` → `summary.html`, ate 4 slides, visao C-Level).

## `scan-project-docs.sh`

```
scan-project-docs.sh inventory [--docs DIR]
scan-project-docs.sh diff --old FILE --new FILE
scan-project-docs.sh promote --new FILE --to FILE --story FILE --summary FILE [--root DIR]
```

- `inventory`: imprime o inventario (formato em `data-model.md`). Exit 2
  se `DIR` nao existe. Diretorio sem briefing, constitution ou specs nao
  e erro: os registros correspondentes so nao aparecem (`totals` sempre
  aparece).
- `diff`: imprime `estado<TAB>tipo<TAB>chave` para `briefing`,
  `constitution` e cada `spec`, ordenado por tipo e chave. Exit 2 se um
  dos arquivos nao existe.
- `promote`: roda `validate-presentation.sh` na versao completa
  (`--story`) e na resumida (`--summary`) contra o inventario novo
  (`--new`) e, so se as duas passarem, move `--new` para `--to`. Imprime
  `PROMOTED|<to>`; o relato do validador sai em stderr. Exit 1 quando
  alguma validacao falha (nenhum arquivo e alterado); exit 2 em uso
  incorreto ou arquivo inexistente. `--root` e repassado ao validador.
  Existe para a skill nunca pedir ao Claude um `mv` direto (o modo accept
  edits do Claude Code 2.1.340+ pede confirmacao a cada `mv` e o barra em
  execucao headless sem regra `Bash(mv *)`; issue #284). Nunca usado em
  `--render-only`.

## `validate-presentation.sh`

```
validate-presentation.sh --story FILE --inventory FILE [--root DIR] [--jargon FILE] [--summary]
```

- `--root`: base para resolver `@source` (default: diretorio atual).
- `--jargon`: glossario tecnico (default: `references/jargon.txt` da skill).
- `--summary`: aplica as regras da versao resumida (G-14) no lugar da
  cobertura por spec; a ultima linha vira
  `RESULT|slides=N|variant=summary|errors=E|warnings=W`.
- Avisos (G-12) saem em stderr com prefixo `aviso:` e nao alteram o exit.
- Violacoes em stderr, uma por linha, `FILE:LINHA: mensagem`; ultima
  linha em stdout: `RESULT|slides=N|specs=C/T|errors=E|warnings=W`.
- Exit 0 sem violacao, 1 com violacao, 2 uso.

## `render-presentation.sh`

```
render-presentation.sh --story FILE --inventory FILE --out FILE [--templates DIR]
```

- `--templates`: default `<dir-do-script>/../templates`; precisa de
  `presentation.html`, `theme.css`, `deck.js`.
- Escreve em arquivo temporario e move para `--out` (nunca deixa HTML
  parcial). Imprime `RENDERED|<out>|slides=N` em stdout.
- Nao valida semantica (papel do validador); falha com exit 1 apenas se
  a story nao tem frontmatter ou nenhum slide.
