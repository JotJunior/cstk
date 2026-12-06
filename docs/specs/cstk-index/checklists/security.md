# Security Checklist: cstk-index

**Purpose**: Validar a qualidade dos requisitos de seguranca (confinamento de escrita, conteudo nao confiavel, vazamento de dados, hook automatico) de `cstk-index`. Nao valida implementacao.
**Created**: 2026-12-06
**Feature**: [spec.md](../spec.md)

## Confinamento e entrada nao confiavel

- [x] CHK001 - O alvo de escrita esta confinado e a unica excecao (temporario de atomicidade) esta reconhecida? [Seguranca, Spec §FR-017; plan.md §Storage/escrita fora de `docs/README.md` so o temporario transitorio] {auto}
- [x] CHK002 - Conteudo lido de specs/SKILL.md e tratado como dado e normalizado contra injecao de estrutura/links/marcadores? [Seguranca, Spec §FR-017, Spec §FR-018; research.md §Decision 6, plan.md §Riscos (marcador `end` em texto de origem)] {auto}
- [x] CHK003 - Symlink como fonte (leitura de arquivo fora do repo) tem requisito? [Seguranca, Spec §FR-017 e silente; research.md §Decision 11 S1: so arquivo regular nao-symlink, `find` sem `-L`; cenario de teste dedicado] {auto}
- [x] CHK004 - O risco residual de autolink de URL nua esta registrado e aceito com criterio de teste? [Seguranca, research.md §Decision 11 S2; quickstart.md Cenario 8] {auto}
- [x] CHK005 - O requisito de falha do hook impede que o gerador altere desfecho/estado da execucao e exige registro visivel? [Seguranca/Robustez, Spec §FR-021, Spec §SC-006, contracts/orchestrator-hook.md] {auto}
- [x] CHK006 - [Gap] `--root DIR` e valor controlado pelo chamador: ha requisito de canonicalizacao/confinamento do alvo (alem de "inexistente = exit 2")? A spec diz apenas "projeto em que roda". [Gap, Spec §FR-017, contracts/cli-cstk-index.md `--root`] {auto}
- [x] CHK007 - [Gap] Texto copiado das fontes para um documento que sera commitado passa por algum filtro de segredos? Nenhum requisito/decisao cita `secrets-filter`; o risco mitigado so para conteudo nao versionado e o Gotcha S3 (revisar o diff). [Gap, Spec §FR-003/FR-005, research.md §Decision 11 S3] {auto}
- [x] CHK008 - O dono do produto aceita que o resumo copiado nao passe por filtro de segredos (o texto ja esta em arquivos versionados do mesmo repo; exposicao nova so para specs nao commitadas, mitigada por Gotcha + hook que nunca commita)? [Risco, research.md §Decision 11 S3, Spec §FR-022] {humano}

## Notes

- CHK006 resolvido por FR-025 (`spec.md`) e `contracts/cli-cstk-index.md`.
- CHK008 `{humano}` RESPONDIDO pelo operador em 2026-12-06T14:36:58Z (dec-028): APLICAR O FILTRO. FR-026 em `spec.md`; CHK007 fechado pela implementacao do filtro (tarefa 5.5; `cstk-index.sh`, fail-closed, cenarios 16 de `tests/test_cstk-index.sh`).
- Resolucao atual: 8 `[x]`, 0 abertos, 0 `{humano}` aguardando.
