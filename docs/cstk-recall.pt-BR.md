[English](./cstk-recall.md) · **Português (pt-BR)**

# Memória de conhecimento (`cstk recall`)

> **Trilha avançada** — subsistema do [orquestrador autônomo](./agente-00c.pt-BR.md).

Camada **aditiva** de memória cross-feature: um índice SQLite global
(`~/.claude/cstk/knowledge.db`, full-text via FTS5) alimentado automaticamente
no fim de cada onda dos orquestradores `agente-00c`/`feature-00c`. Permite
buscar decisões, bloqueios, retro-execuções, skills invocadas e **memorias**
(arquivos `.md` do Claude Code) de **qualquer projeto ou feature já executados**,
com proveniência (projeto / feature / onda / data).

Desde o **schema v2** (índice retro-compatível, migração aditiva e silenciosa),
a ingestão também deriva **métricas de dashboard** do `state.json` em tabelas
dedicadas: `executions` (status / motivo / duração por execução), `waves`
(ciclo de vida, `tool_calls`, `wallclock` por onda), `alert_signals` (sinais de
circular / budget breach), `tasks` (outcome pass|fail, testes, lint,
arquivos tocados) e `events`. Métricas como latência humana, clarify-rate e mix
de modelos são **deriváveis** dessas tabelas — consumidas pelo
[`cstk serve`](./cstk-serve.pt-BR.md) (dashboard read-only). As 4 tabelas textuais
originais (`decisions`/`bloqueios`/`retros`/`skills`) seguem inalteradas.

O `state.json`/`state.db` transacional permanece a fonte de verdade, intacto
e fora do caminho crítico (a ingestão o lê em modo **somente leitura**, nunca
escreve). Mas o índice **não** é descartável:

- `loose_usage` e `plan_usage` são gravadas direto pelos hooks e não têm
  outra cópia;
- uma feature cujo estado sumiu do disco (worktree removida sem
  `cstk session end`) só sobrevive no índice.

Por isso o `--reindex` nunca apaga o índice antes. Ele reconstrói num arquivo
temporário ao lado, mantém do índice atual as features sem estado no disco e
as duas tabelas dos hooks, grava um backup do índice anterior
(`<db>.pre-reindex-<timestamp>.bak`, os 3 mais recentes) e só então troca os
arquivos. Qualquer falha ao carregar esses dados aborta com o índice atual
intacto. `--dry-run` mostra o que seria reconstruído e mantido sem alterar
nada; `--purge-orphans` descarta as features sem estado no disco.

```bash
# Buscar (full-text, ordenado por relevância bm25)
cstk recall "lock contention"

# Filtrar por projeto, tipo de registro e limitar resultados
cstk recall "secrets-filter" --project cstk --type decision --limit 5

# Filtrar só memorias (.md do Claude Code)
cstk recall "setup" --type memory

# Filtrar só sugestões (aprendizado de meta-padrão: diagnóstico + proposta)
cstk recall "websocket auth" --type suggestion

# Reconstruir o índice a partir dos states existentes (inclui memórias); mantém
# as features sem estado no disco e as tabelas dos hooks, com backup do anterior
cstk recall --reindex
cstk recall --reindex --dry-run   # só relata, não altera nada

# Ingestão manual de uma feature específica (normalmente o hook faz isto)
cstk recall --ingest --state-dir .claude/feature-00c-state/<short-name>

# Leitura-para-contexto (read-back loop): bloco markdown pronto para injeção
cstk recall --context "cache fts query" --limit 4 \
  --exclude-feature minha-feature-corrente --max-bytes 2000

# Listar memorias indexadas (slug + description, sem body)
cstk recall --list-memories [--project P]
```

## Flags do modo busca

- `--project P` — filtra pelo projeto de origem
- `--type T` — `decision` | `bloqueio` | `retro` | `skill` | `memory` | `suggestion`
- `--limit N` — máximo de resultados (inteiro positivo; default 20)
- `--db PATH` — índice alternativo (default `$CSTK_KNOWLEDGE_DB` ou
  `~/.claude/cstk/knowledge.db`)

## Modo `--context` (read-back loop)

Fecha o ciclo da memória — em vez de exibir resultados para leitura humana,
retorna um **bloco markdown enxuto** pronto para injeção no contexto de um
prompt. Os orquestradores `agente-00c`/`feature-00c` o invocam automaticamente
no início das fases `specify` e `plan` (passo PRE-DECISAO), injetando
aprendizado de execuções passadas **antes** de decidir. Diferenças face ao modo
busca: composição **OR** entre termos (maior recall sobre keywords kebab da
feature), anti-eco `--exclude-feature` (omite a feature corrente para não ecoar
suas próprias escritas), e teto duro de bytes.

- `--exclude-feature NAME` — anti-eco: omite achados da feature `NAME` (no SQL)
- `--limit N` — máximo de achados (default **4**; faixa recomendada 3-5)
- `--max-bytes N` — teto de bytes do bloco (default **2000**; corta por achado
  inteiro, nunca no meio)
- `--type T` / `--project P` / `--db PATH` — iguais ao modo busca

É **read-only** e **best-effort**: toda degradação (sem `sqlite3`, índice
ausente/corrompido, zero achados) resulta em **no-op silencioso** (stdout vazio,
exit 0) — nunca gateia uma onda. Contra prompt-injection via memória recuperada
há **duas camadas** (ASI09/LLM01): (1) *scrubbing* de segredos na **ingestão**
(controle técnico real) e (2) injeção com rótulo **UNTRUSTED / não-autoritativo**
— uma **mitigação** defense-in-depth, **não uma garantia**. O risco residual de
um registro antigo *instruir* o modelo permanece; por isso o conteúdo nunca é
tratado como instrução.

**Degradação graciosa**: a ausência de `sqlite3` ou `jq` **nunca** aborta uma
onda — o hook de ingestão e o `recall` saem com status 0 emitindo apenas um
aviso. O índice fica isolado em `~/.claude/cstk/`, separado do estado
transacional por projeto.

## Modo `--precedents` (precedente do operador para o clarify)

Devolve os **bloqueios humanos respondidos** mais semelhantes a uma pergunta de
clarify, rotulados com projeto/feature/etapa/data e prontos para injecao no
prompt do `clarify-answerer` como 4a fonte de evidencia, opcional (ver
[`agente-00c.pt-BR.md`](./agente-00c.pt-BR.md) §"Precedente do operador no
clarify"). Prefiltro de candidatos: FTS5 com composicao OR (pool de 20)
restrito a bloqueios; depois similaridade = Jaccard dos tokens da pergunta, com
piso default de **0.55** calibrado no indice real (ver
`specs/clarify-precedent-source/research.md` Decision 2). Duplicatas do mesmo
bloqueio ingerido colapsam numa entrada.

```sh
cstk recall --precedents "Qual estrategia de cache adotar?" --limit 3
```

- `--limit N` — maximo de precedentes (default **3**)
- `--max-bytes N` — teto de bytes (default **2400**; descarta entradas inteiras,
  das menos similares)
- `--min-similarity F` — piso de Jaccard, `0 < F <= 1` (default **0.55**)
- `--db PATH` — indice alternativo
- **Nao** aceita `--type`, `--project`, `--exclude-feature` nem `--explain`
  (escopo fixo: bloqueios respondidos de todos os projetos).

Somente leitura e best-effort como o `--context`: sem `sqlite3`, indice
ausente/corrompido, pergunta com menos de 3 tokens distintos ou nenhum
candidato acima do piso resultam em no-op silencioso (stdout vazio, exit 0).
Erro de uso sai com exit 2. A saida leva o mesmo rotulo **UNTRUSTED** do
`--context`.

## Documentação completa

- [`specs/_archived/cstk-knowledge-db/spec.md`](./specs/_archived/cstk-knowledge-db/spec.md) — user stories, FRs, success criteria
- [`specs/_archived/cstk-knowledge-db/contracts/cstk-recall.md`](./specs/_archived/cstk-knowledge-db/contracts/cstk-recall.md) — modos, flags, exit codes, esquema FTS5
- [`specs/_archived/knowledge-db-metrics/spec.md`](./specs/_archived/knowledge-db-metrics/spec.md) — ingestão de métricas (schema v2)
- [`specs/_archived/knowledge-db-metrics/data-model.md`](./specs/_archived/knowledge-db-metrics/data-model.md) — DDL das tabelas e chaves naturais
