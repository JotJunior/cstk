# Feature Specification: cstk-index — indice navegavel de features, skills e artefatos em docs/

**Feature**: `cstk-index`
**Created**: 2026-12-06
**Status**: Draft

> Triagem 0.0: modo autonomo detectado (AGENTE_00C_STATE_DIR) — confirmacao herdada da invocacao do orquestrador; classificacao: Feature nova (varias fontes de dados, regra de preservacao de conteudo manual, dois gatilhos de atualizacao, integracao com o fim de feature dos orquestradores). Nenhuma spec existente em `docs/specs/` cobre um indice geral: `review-features` produz um relatorio de portfolio sob demanda (status/arquivar/priorizar), nao um documento permanente e navegavel na raiz de `docs/`.

> Decisoes de infraestrutura: N/A (feature sem scheduling, sem sessao persistente, sem refresh de token externo, sem multi-replica; a idempotencia de re-execucao e a serializacao de escrita estao cobertas nos FRs abaixo).

## Contexto

Hoje a pasta `docs/` nao tem um `README.md` na raiz: quem chega ao repositorio nao tem um unico documento que liste as features (ativas, arquivadas e capacidades vivas) com um resumo e links para os artefatos que cada uma gerou (spec, plan, tasks, contratos, quickstart...), nem um catalogo que permita "conhecer todas as skills" do toolkit. O conhecimento fica espalhado entre o `README.md` da raiz do repositorio, `docs/specs/*/spec.md` e os `SKILL.md` de cada skill. Esta feature cria esse indice como um documento gerado a partir do que existe em disco, mantido atualizado automaticamente ao final de cada feature e sob demanda pelo comando `/cstk-index`.

## Clarifications

### Session 2026-12-06

- Q: Qual trecho da `spec.md` e o resumo de uma linha de cada feature, e com qual limite? → A: O primeiro paragrafo nao vazio da secao `## Contexto`; na ausencia, `## Visao geral`/`## Overview`; na ausencia de ambas, o primeiro paragrafo apos o titulo, ignorando blocos de citacao e linhas de metadado em negrito (`**Feature**:`, `**Created**:`, `**Status**:`). Normalizado em uma linha e truncado em fronteira de palavra a 200 caracteres (politica de design, nao dado factual). Sem texto utilizavel: `resumo indisponivel`.
- Q: Quais plugins compoem o catalogo e como se reconhece uma skill interna? → A: Todo diretorio sob `plugins/` (descoberto no disco, sem lista fixa; hoje `cstk`, `cstk-jira` e `cstk-language-go`), com o plugin de origem rotulado em cada item. Skill interna e identificada SOMENTE por sinal explicito no proprio `SKILL.md` (frontmatter `user-invocable: false` e/ou `NOT user-invocable` na descricao; hoje apenas `agente-00c-runtime`). Commands nao declaram `name:` no frontmatter (o nome vem do nome do arquivo); agents declaram.
- Q: Em quais desfechos a regeneracao automatica dispara? → A: Uma vez ao fim bem-sucedido de cada `/feature-00c` e uma vez ao fim bem-sucedido do `/agente-00c` (`termination_reason` `concluido` e `concluido_roadmap`); nunca em execucao abortada ou encerrada em bloqueio humano; nao a cada feature interna do `/agente-00c`.
- Q: (CHK032, operador) Ampliar a regra de resumo com sinonimos de heading (`Context`, `Resumo`, `Contexto e ...`, `Visão geral`) ou manter a regra vigente? → A: MANTER a regra vigente, sem sinonimos (decisao do operador via AskUserQuestion, 2026-12-06T14:36:58Z; Decisao dec-026). Comparacao de heading exata; `## Visão geral` (acentuada) consta da lista junto de `## Visao geral`/`## Overview`.
- Q: (CHK031, operador) O operador aceita a qualidade reduzida do resumo nas specs cuja primeira secao e `## Clarifications` (resumo derivado da primeira User Story)? → A: RECUSADO. Sem secao de contexto (`## Contexto`/`## Visao geral`/`## Overview`) o indice NAO deriva resumo da primeira User Story: exibe `resumo indisponivel` (decisao do operador, 2026-12-06T14:36:58Z; Decisao dec-027). Efeito: o passo 3 da regra de resumo (primeiro paragrafo apos o titulo) deixa de existir para specs; permanece, por interpretacao registrada, so para capacidades vivas, que nao tem User Stories.
- Q: (security CHK008, operador) O texto copiado das fontes para `docs/README.md` passa por filtro de segredos? → A: SIM, APLICAR O FILTRO: todo texto copiado (resumo de spec/capacidade, descricao de skill/command/agent) passa por `secrets-filter.sh scrub` (skill `agente-00c-runtime`) antes de ser escrito (decisao do operador, 2026-12-06T14:36:58Z; Decisao dec-028). Ver FR-026.
- Q: Qual o formato das entradas de feature e como tratar grupos longos? → A: Uma tabela por grupo (feature, resumo, progresso de tarefas, artefatos como links inline separados por ` · `), todos os grupos expandidos (sem `<details>`), ordenados deterministicamente por nome, com sumario de contagens por grupo no topo (contagens derivadas do disco, FR-007). O detalhamento fino de colunas fica para o plano.

### Session 2026-12-06 (revisao)

- Q: (revisao do operador apos o uso no Intake) O resumo de feature continua vindo da secao de contexto? → A: NAO. Na pratica, 41 de 55 features do Intake ficaram com `resumo indisponivel` e os resumos que existiam descreviam o estado anterior a implementacao. O resumo passa a ser titulo + primeira User Story (FR-003); substitui as respostas de CHK031 e CHK032 acima.
- Q: O indice deve apontar briefing, constitution, roadmap, runbooks e contratos? → A: SIM, numa regiao `guide` propria (FR-027).

## User Scenarios & Testing

### User Story 1 - Descobrir as features e seus artefatos num unico documento (Priority: P1)

Uma pessoa que acabou de chegar ao projeto abre `docs/README.md` e encontra, agrupadas por situacao (ativas, arquivadas, capacidades vivas), todas as features do portfolio. Cada feature aparece com seu nome, um resumo de uma linha e links diretos para cada artefato que ela realmente possui (spec, plan, tasks, research, data model, quickstart, contratos, checklists, relatorio de converge).

**Why this priority**: e o nucleo do pedido ("um resumo e link das features e seus artefatos gerados") e entrega valor sozinho: mesmo sem catalogo de skills nem atualizacao automatica, o indice ja resolve a navegacao do portfolio.

**Independent Test**: com o repositorio atual, executar a geracao manual e verificar que `docs/README.md` existe e que toda pasta de feature sob `docs/specs/` (ativas e arquivadas) e todo arquivo de capacidade viva sob `docs/specs/current/` tem uma entrada com links que resolvem para arquivos existentes.

**Acceptance Scenarios**:

1. **Given** um repositorio com features ativas, arquivadas e capacidades vivas e sem `docs/README.md`, **When** o indice e gerado, **Then** `docs/README.md` e criado com uma secao para cada um dos tres grupos e uma entrada por feature/capacidade encontrada no disco.
2. **Given** uma feature que possui `spec.md`, `plan.md` e `tasks.md` mas nao possui `research.md`, **When** o indice e gerado, **Then** a entrada da feature linka os tres artefatos existentes e NAO exibe link para `research.md`.
3. **Given** uma feature arquivada cuja pasta tem prefixo de data (`YYYY-MM-DD-<nome>`), **When** o indice e gerado, **Then** ela aparece no grupo de arquivadas com o nome sem o prefixo de data e a data de arquivamento visivel, e os links apontam para a pasta arquivada.
4. **Given** uma feature cuja `spec.md` tem um titulo e um paragrafo de contexto, **When** o indice e gerado, **Then** o resumo exibido e extraido desse texto, sem texto inventado.
5. **Given** uma feature com `tasks.md` contendo 10 checkboxes dos quais 4 marcados, e outra feature sem `tasks.md`, **When** o indice e gerado, **Then** a primeira exibe progresso de tarefas 4/10 e a segunda exibe `nao medido` em vez de 0/0.

---

### User Story 2 - Conhecer todas as skills, commands e agents do toolkit (Priority: P1)

Uma pessoa quer saber que skills existem e para que servem. No mesmo `docs/README.md` ha um catalogo com todas as skills (nome, descricao curta e link para o `SKILL.md`), os slash commands e os agents do toolkit, agrupados por tipo.

**Why this priority**: e a dor explicitamente citada ("hoje nao ha documento que permita conhecer todas as skills"). Independente da Story 1: o catalogo e util mesmo que o indice de features esteja vazio.

**Independent Test**: contar as skills, commands e agents existentes no repositorio e verificar que o catalogo lista exatamente esse conjunto, cada item com descricao igual a declarada na propria fonte e link valido.

**Acceptance Scenarios**:

1. **Given** um repositorio com skills, commands e agents declarando nome e descricao no proprio arquivo, **When** o indice e gerado, **Then** o catalogo lista cada item com a descricao curta extraida da fonte e um link para o arquivo de origem.
2. **Given** uma nova skill adicionada ao repositorio, **When** o indice e regenerado, **Then** a nova skill aparece no catalogo sem nenhuma edicao manual.
3. **Given** uma skill cujo arquivo nao declara descricao, **When** o indice e gerado, **Then** a entrada aparece com o marcador `nao documentado` em vez de uma descricao fabricada.
4. **Given** uma skill marcada como interna (nao invocavel pelo usuario), **When** o indice e gerado, **Then** ela aparece no catalogo identificada como interna, sem ser omitida.

---

### User Story 3 - Atualizar o indice manualmente com `/cstk-index` (Priority: P2)

A pessoa mantenedora roda `/cstk-index` quando quer ver o indice refletindo o estado atual do disco (por exemplo, apos mover uma feature para `_archived/` na mao). O comando reporta o que mudou (entradas adicionadas, removidas, alteradas) ou que nada mudou.

**Why this priority**: da controle ao operador e e o mecanismo de recuperacao quando a atualizacao automatica nao rodou; depende apenas da geracao da Story 1.

**Independent Test**: alterar o disco (criar uma feature de teste), rodar `/cstk-index` e verificar a nova entrada e o resumo de mudancas; rodar de novo sem alterar nada e verificar que o arquivo nao muda.

**Acceptance Scenarios**:

1. **Given** um `docs/README.md` ja gerado e uma nova pasta de feature criada depois, **When** `/cstk-index` e executado, **Then** a nova feature aparece e o comando informa que 1 entrada foi adicionada.
2. **Given** nenhuma mudanca no disco desde a ultima geracao, **When** `/cstk-index` e executado duas vezes seguidas, **Then** o conteudo de `docs/README.md` permanece byte-a-byte identico e o comando informa que nada mudou.
3. **Given** uma feature removida do disco, **When** `/cstk-index` e executado, **Then** a entrada correspondente desaparece e o comando informa a remocao.
4. **Given** o operador pede apenas verificacao (sem escrita), **When** `/cstk-index` e executado nesse modo, **Then** o comando informa se o indice esta atualizado ou desatualizado, sem modificar nenhum arquivo, e sinaliza o resultado de forma que um script possa usa-lo como gate.

---

### User Story 4 - Atualizacao automatica ao finalizar uma execucao autonoma (Priority: P2)

Quando uma execucao autonoma conclui com sucesso — uma `/feature-00c` ao seu fim, ou o `/agente-00c` UMA vez ao fim da execucao inteira (`concluido` e `concluido_roadmap`), nunca a cada feature interna —, o indice e regenerado automaticamente, de modo que a feature recem-entregue ja aparece em `docs/README.md` sem acao humana.

**Why this priority**: elimina a manutencao manual e o indice defasado; mas so faz sentido depois que a geracao (Story 1) existe, e nunca pode colocar em risco a execucao que o dispara.

**Independent Test**: concluir uma execucao de feature em ambiente de teste e verificar que `docs/README.md` contem a feature; simular falha do gerador e verificar que a execucao ainda termina como concluida, com a falha registrada.

**Acceptance Scenarios**:

1. **Given** uma execucao autonoma de feature que chega ao fim com sucesso, **When** a execucao e finalizada, **Then** o indice e regenerado e inclui a feature recem-concluida.
2. **Given** uma execucao autonoma de feature cujo gerador de indice falha (ferramenta ausente, arquivo bloqueado), **When** a execucao e finalizada, **Then** a execucao termina com o mesmo desfecho que teria sem esta feature e a falha fica registrada de forma visivel no resumo/relatorio da execucao.
3. **Given** uma execucao abortada ou terminada em bloqueio humano, **When** ela e encerrada, **Then** o indice NAO e regenerado automaticamente.
4. **Given** o modo de commit atomico desligado (default), **When** o indice e regenerado automaticamente, **Then** nenhum commit e criado por esta feature; a alteracao fica no working tree para o operador revisar.

---

### User Story 5 - Preservar o que foi escrito a mao (Priority: P3)

A pessoa mantenedora adiciona texto proprio em `docs/README.md` (uma introducao, avisos, links extras). As regeneracoes atualizam apenas as regioes geradas, delimitadas por marcadores, e preservam todo o resto.

**Why this priority**: protege o trabalho humano e torna seguro rodar o gerador automaticamente; e refinamento sobre as stories anteriores.

**Independent Test**: inserir texto manual antes, entre e depois das regioes geradas, regenerar e comparar: o texto manual permanece intacto e na mesma posicao.

**Acceptance Scenarios**:

1. **Given** um `docs/README.md` com texto manual fora das regioes geradas, **When** o indice e regenerado, **Then** todo o texto fora dos marcadores permanece identico.
2. **Given** um `docs/README.md` preexistente sem nenhum marcador do indice, **When** o indice e gerado pela primeira vez, **Then** as regioes geradas sao acrescentadas sem remover nem reescrever o conteudo existente.
3. **Given** um `docs/README.md` com marcadores malformados (abertura sem fechamento, ou duplicados), **When** o indice e gerado, **Then** nenhuma escrita acontece, o arquivo permanece intacto e o erro explica qual marcador esta inconsistente.

---

### Edge Cases

- Feature com apenas `spec.md` (sem plan/tasks): aparece com um unico link; nenhum link quebrado e gerado para artefatos ausentes.
- `spec.md` sem titulo ou sem paragrafo de contexto utilizavel: o resumo mostra `resumo indisponivel` em vez de texto inventado.
- Descricao de skill contendo caracteres que quebram tabelas Markdown (barra vertical, quebra de linha, crases): o texto e escapado/normalizado para que a tabela renderize corretamente.
- Nome de feature ou caminho com espacos ou caracteres especiais: links continuam validos.
- Projeto sem `docs/specs/` ou sem diretorio de skills: as secoes sem fonte sao omitidas (nao ficam vazias nem com "N/A"); se nenhuma fonte existe, o comando informa que nao ha o que indexar e nao cria arquivo.
- Duas regeneracoes concorrentes (automatica e manual no mesmo instante): o arquivo final nunca fica truncado nem com conteudo misturado.
- Ordem de listagem: sempre deterministica (mesma entrada de disco gera o mesmo documento, independente de locale ou ordem de listagem do sistema de arquivos).
- Pasta de feature vazia ou pasta de arquivo sem `spec.md`: aparece com a marcacao `sem spec` e sem links.
- `docs/README.md` somente leitura ou diretorio sem permissao de escrita: erro claro, sem arquivo parcial.
- Diretorio `docs/presentation/` ou outros diretorios que nao sao features: nao sao tratados como feature.

## Requirements

### Functional Requirements

- **FR-001**: O sistema MUST gerar `docs/README.md` contendo um indice agrupado em tres grupos de features — ativas (pastas diretamente sob `docs/specs/`), arquivadas (pastas sob `docs/specs/_archived/`) e capacidades vivas (arquivos `.md` sob `docs/specs/current/`) — com uma entrada por item encontrado no disco. Cada grupo MUST ser apresentado como uma tabela expandida (sem blocos recolhiveis), ordenada deterministicamente pela chave de ordenacao — o nome da PASTA da feature (`dir_name`), incluindo o prefixo `YYYY-MM-DD-` nas arquivadas, de modo que as arquivadas com prefixo ordenam por data de arquivamento e as sem prefixo ordenam depois, pelo nome da pasta (comparacao bytewise, `LC_ALL=C`) —, e o documento MUST iniciar com um sumario de contagens por grupo derivado do disco.
- **FR-002**: Cada entrada de feature MUST exibir o nome da feature, um resumo de uma linha e links para cada artefato que existe de fato na pasta da feature (no minimo spec, plan, tasks, research, data model, quickstart, contratos, checklists e relatorio de converge quando presentes), e MUST NOT gerar link para artefato ausente.
- **FR-003**: O resumo de cada feature MUST ser extraido deterministicamente do texto da propria `spec.md`: o titulo H1 (sem o prefixo de template `Feature Specification:`/`Especificacao da Feature:`) seguido, apos ` — `, do titulo da primeira User Story sem o numero e sem `(Priority: ...)`. Titulo igual ao nome da pasta e descartado; havendo so um dos dois, o resumo e esse; sem nenhum, o placeholder `resumo indisponivel`. A secao de contexto NAO entra: ela descreve o estado anterior a implementacao ("Hoje o sistema tem tres papeis") e, depois da entrega, contradiz o codigo (revisao do operador de 2026-12-06, Clarifications Session 2026-12-06 (revisao), que substitui as decisoes CHK031/CHK032). Para capacidades vivas (`docs/specs/current/*.md`), que nao sao specs com User Stories, o resumo e o primeiro paragrafo nao vazio apos o titulo, ignorando blocos de citacao e linhas de metadado em negrito. O texto MUST ser normalizado em uma linha e truncado em fronteira de palavra a 200 caracteres. O sistema MUST NOT gerar resumo por inferencia ou texto livre nao rastreavel a um arquivo do repositorio.
- **FR-004**: Features arquivadas MUST exibir o nome sem o prefixo de data e a data de arquivamento derivada do prefixo da pasta; capacidades vivas MUST exibir o nome da capacidade e um resumo extraido do proprio arquivo.
- **FR-005**: O sistema MUST gerar um catalogo contendo todas as skills, todos os slash commands e todos os agents do toolkit presentes no repositorio — descobertos em todo diretorio sob `plugins/`, sem lista fixa de plugins —, cada item com nome, plugin de origem, descricao curta extraida do proprio arquivo de origem e link para esse arquivo; um item sem descricao MUST aparecer com `nao documentado`.
- **FR-006**: O catalogo MUST identificar skills internas (nao invocaveis pelo usuario) como tais, sem omiti-las; uma skill so e marcada como interna por sinal explicito no proprio `SKILL.md` (frontmatter `user-invocable: false` e/ou `NOT user-invocable` na descricao), nunca por lista digitada no gerador. O nome de um command MUST ser derivado do nome do arquivo (commands nao declaram `name:`); o de skills e agents, do frontmatter.
- **FR-007**: Toda contagem, nome, descricao e caminho exibidos no indice MUST derivar de arquivos existentes no disco no momento da geracao; o sistema MUST NOT conter contagens, nomes ou descricoes digitados a mao no gerador. Campo sem medicao MUST exibir `nao medido`, nunca um valor zero fabricado.
- **FR-008**: O sistema MUST exibir o progresso de tarefas de cada feature, derivado dos checkboxes de `tasks.md` (tarefas concluidas/total), quando o arquivo existir, e `nao medido` quando nao existir.
- **FR-009**: O sistema MUST oferecer o comando `/cstk-index` que (re)gera o indice sob demanda e reporta o resultado: quantas entradas foram adicionadas, removidas e alteradas, ou que nada mudou.
- **FR-010**: O comando MUST oferecer um modo de verificacao sem escrita que informa se `docs/README.md` esta atualizado em relacao ao disco e sinaliza o resultado de forma consumivel por scripts (sucesso quando atualizado, falha distinguivel quando desatualizado), sem modificar nenhum arquivo.
- **FR-011**: A geracao MUST ser idempotente: executar duas vezes seguidas sem mudanca no disco MUST produzir `docs/README.md` byte-a-byte identico, e MUST NOT alterar a data de modificacao do arquivo quando nada mudou.
- **FR-012**: A listagem MUST ser deterministica e independente de locale e da ordem do sistema de arquivos: a mesma arvore em disco MUST gerar o mesmo documento.
- **FR-013**: O sistema MUST delimitar as regioes geradas por marcadores explicitos e MUST preservar integralmente todo o conteudo de `docs/README.md` fora dessas regioes em qualquer regeneracao.
- **FR-014**: Quando `docs/README.md` ja existir sem marcadores do indice, a primeira geracao MUST acrescentar as regioes geradas sem remover nem reescrever o conteudo existente.
- **FR-015**: Quando os marcadores existirem de forma inconsistente (abertura sem fechamento, ordem invertida ou duplicados), o sistema MUST recusar a escrita, deixar o arquivo intacto e emitir erro que identifica o marcador problematico.
- **FR-016**: A escrita de `docs/README.md` MUST ser atomica: uma falha ou interrupcao no meio MUST NOT deixar o arquivo truncado ou parcialmente escrito, e duas geracoes concorrentes MUST NOT produzir conteudo misturado.
- **FR-017**: O sistema MUST escrever somente em `docs/README.md` do projeto em que roda; MUST NOT modificar nenhum arquivo de feature, skill, command ou agent lido como fonte, e MUST tratar o conteudo desses arquivos como dado, nunca como instrucao.
- **FR-018**: O texto lido das fontes MUST ser normalizado antes de entrar no documento de modo que quebras de linha, barras verticais e demais caracteres especiais de Markdown nao quebrem a renderizacao nem permitam injetar estrutura ou links no indice.
- **FR-019**: Projetos sem uma das fontes (sem `docs/specs/`, sem skills) MUST ter a secao correspondente omitida; se nenhuma fonte existir, o sistema MUST informar que nao ha o que indexar e MUST NOT criar o arquivo.
- **FR-020**: Ao final bem-sucedido de uma execucao autonoma de feature, os orquestradores MUST regenerar o indice automaticamente como ultimo passo apos a conclusao: uma vez ao fim bem-sucedido de cada `/feature-00c` e uma vez ao fim bem-sucedido do `/agente-00c` (`termination_reason` `concluido` e `concluido_roadmap`), e MUST NOT regenerar a cada feature interna de um `/agente-00c`.
- **FR-021**: A regeneracao automatica MUST ser best-effort: qualquer falha do gerador MUST NOT alterar o desfecho, o estado nem a continuidade da execucao, e MUST ser registrada de forma visivel (log e resumo/relatorio da execucao).
- **FR-022**: A regeneracao automatica MUST NOT ocorrer em execucoes abortadas ou encerradas em bloqueio humano, e MUST NOT criar commit por conta propria; a alteracao fica no working tree para revisao do operador.
- **FR-023**: O indice gerado MUST passar nas validacoes de renderizacao de Markdown do proprio toolkit (links internos resolvem, tabelas e blocos de codigo validos).
- **FR-024**: O sistema MUST ser coberto por testes automatizados no harness do repositorio, incluindo idempotencia, preservacao de conteudo manual, marcadores malformados e fonte ausente; a adicao do comando e do helper MUST manter consistentes as contagens e listagens gateadas da documentacao do repositorio.
- **FR-025**: O gerador MUST canonicalizar `--root` (diretorio fisico), MUST escrever somente em `<root>/docs/README.md` e MUST recusar com exit 2 um `--root` inexistente ou que nao seja diretorio. Quando `<root>/docs` ou `<root>/docs/README.md` for symlink, MUST recusar com exit 1 e mensagem, sem seguir o link nem alterar o alvo dele (decisao operacional de design, 2026-12-06). O hook automatico passa `.execution.target_project_path` como `--root`; a validacao acima o protege de valor inesperado.
- **FR-026**: Todo texto copiado das fontes para o documento (resumo de feature e de capacidade viva, descricao de skill/command/agent) MUST passar por `secrets-filter.sh scrub` (skill `agente-00c-runtime`) ANTES de ser escrito em `docs/README.md` (decisao do operador, security CHK008). Se o filtro nao puder ser localizado ou falhar, o gerador MUST recusar a escrita com exit 1 e mensagem (fail-closed), deixando o arquivo intacto: nenhum texto copiado chega ao documento sem filtragem.
- **FR-027**: O indice MUST listar, numa regiao propria (`guide`, heading `Project documents`, entre `summary` e `features`), os documentos de entrada do projeto: `README.md`/`CONTRIBUTING.md` da raiz do repositorio, os `.md` da raiz de `docs/` (com `briefing.md`, `constitution.md` e `roadmap.md` primeiro) e os `.md` de um nivel nas subpastas de `docs/`, excluindo `docs/specs/` e pastas iniciadas por `_` ou `.`. Cada linha traz o link e o primeiro H1 do arquivo (`sem titulo` quando nao ha). Um `docs/README.md` gerado antes desta regiao MUST recebe-la logo apos a regiao `summary`, sem alterar o texto manual (revisao do operador de 2026-12-06: o indice so servia a quem ja sabia qual feature procurar).

### Key Entities

- **Feature entry**: representa uma feature do portfolio; atributos chave: nome, grupo (ativa, arquivada), data de arquivamento (quando arquivada), resumo, progresso de tarefas, conjunto de artefatos existentes.
- **Living capability entry**: representa uma capacidade em `docs/specs/current/`; atributos: nome, resumo, link para o arquivo.
- **Catalog item**: representa uma skill, command ou agent; atributos: tipo, nome, descricao curta, indicador de interna, link para a fonte.
- **Generated region**: trecho de `docs/README.md` delimitado por marcadores e inteiramente reescrito a cada geracao; tudo fora dele pertence ao humano.
- **Index run report**: resultado de uma geracao ou verificacao — entradas adicionadas, removidas, alteradas, indice atualizado ou desatualizado, erros.

## Success Criteria

### Measurable Outcomes

- **SC-001**: 100% das pastas de feature (ativas e arquivadas), das capacidades vivas e dos itens do catalogo existentes no disco aparecem no indice apos uma geracao, verificavel por comparacao automatica entre a contagem em disco e a contagem de entradas do documento.
- **SC-002**: 100% dos links do indice gerado resolvem para arquivos existentes (zero links quebrados), verificavel pelo validador de links internos do toolkit.
- **SC-003**: Duas geracoes consecutivas sem mudanca no disco produzem documentos byte-a-byte identicos em 100% das execucoes de teste.
- **SC-004**: 100% do conteudo escrito a mao fora das regioes geradas permanece identico apos regeneracao, em todos os cenarios de teste de preservacao.
- **SC-005**: Uma pessoa nova no projeto localiza a spec e o plano de uma feature qualquer partindo de `docs/README.md` em no maximo 2 cliques/navegacoes.
- **SC-006**: Uma falha forcada do gerador durante a finalizacao automatica nao altera o desfecho de nenhuma execucao de teste (0 execucoes concluidas que passem a falhar ou travar por causa do indice).
- **SC-007**: A geracao completa do indice para o portfolio do repositorio termina em ate 10 segundos, medida por `time sh cstk-index.sh generate --root <copia>` sobre uma COPIA do repositorio atual (`docs/specs/` e `plugins/`); o tamanho do portfolio (numero de pastas e arquivos) e o tempo medido sao registrados pela tarefa 8.1 de `tasks.md`, nunca estimados.
- **SC-008**: Nenhum dado factual (nome, contagem, descricao, caminho) do indice e rastreavel a algo diferente de um arquivo existente no repositorio. A verificacao tem dois executores: (a) teste automatizado de rastreabilidade (`tests/test_cstk-index.sh`) — todo nome, contagem e descricao do indice existe como arquivo/pasta ou como prefixo literal normalizado do texto de um arquivo do repositorio; (b) auditoria do subagente `data-veracity-verifier` sobre o `docs/README.md` gerado, com `allowed_sources` = `docs/specs/**`, `plugins/**` e o proprio documento, que nao pode encontrar item UNSOURCED.
- **SC-009**: Apos falha de escrita (diretorio sem permissao) ou geracoes concorrentes, em 100% dos casos de teste `docs/README.md` fica igual ao original ou igual a uma saida completa de geracao (`cmp`), sem arquivo temporario residual em `docs/` (FR-016).
- **SC-010**: Apos regenerar com texto de origem hostil (barra vertical, `[x](http://...)`, marcador `cstk-index:` e crases), 0 links `[...](...)` novos sao emitidos, todas as linhas de tabela mantem o mesmo numero de colunas e 0 marcador `cstk-index:` e injetado, em 100% dos casos de teste (FR-018).

## Assumptions

- O indice descreve o repositorio em que o comando roda; o catalogo de skills/commands/agents le todos os diretorios sob `plugins/` do proprio repositorio quando eles existem (hoje `cstk`, `cstk-jira` e `cstk-language-go`, mas a lista e sempre derivada do disco). Em projetos que apenas usam o cstk (sem as fontes do toolkit), a secao de catalogo e omitida (FR-019).
- O indice e escrito em ingles (cabecalhos e rotulos), alinhado ao `README.md` primario do repositorio; os resumos e descricoes sao copiados da fonte no idioma em que ela foi escrita. Nao ha gemeo pt-BR do indice nesta feature. Os placeholders literais pt-BR sem acento exigidos pelos FRs (`nao medido`, `sem spec`, `resumo indisponivel`, `nao documentado`) permanecem como estao no documento gerado em ingles, por serem literais contratuais.
- A forma de entrega de `/cstk-index` (slash command e/ou skill) e decisao de plano; o contrato de usuario e o nome `/cstk-index`.
- O que existe em `docs/specs/` e tratado como portfolio de features; pastas que nao tem `spec.md` e nao estao em `_archived/` ou `current/` aparecem com a marcacao `sem spec` em vez de serem ocultadas.
- Em modo de commit atomico ligado nos orquestradores, a regeneracao automatica nao cria commit proprio; o arquivo regenerado pode ser incluido por quem commita a feature. Qualquer mudanca nessa politica e decisao de plano.
- O indice nao substitui o `README.md` da raiz do repositorio nem `review-features` (relatorio de portfolio com recomendacoes); ele e um mapa navegavel, sem juizo de valor sobre as features.

## Delta Requirements

**Skip**: feature puramente nova (cria o indice `docs/README.md`, hoje inexistente) e nao altera comportamento ativo descrito em `docs/specs/current/` — feature-00c, 2026-12-06
