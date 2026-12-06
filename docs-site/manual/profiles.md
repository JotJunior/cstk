---
title: Perfis de instalacao
---

# Perfis de instalacao

O `cstk install` agrupa skills em **perfis** — colecoes nomeadas que voce
instala juntas. O perfil default (sem argumento) e `sdd`, focado no pipeline
Spec-Driven Development.

--8<-- "README.md:profiles-section"

## Quando usar cada perfil

- **`sdd`** — voce esta comecando uma feature do zero e quer o pipeline
  completo (`briefing` -> `constitution` -> `specify` -> `clarify` -> `plan`
  -> `checklist` -> `create-tasks` -> `execute-task` -> `converge` ->
  `review-task`). `analyze` tambem faz parte do perfil, mas como cross-check
  read-only lateral (nao etapa sequencial). Tambem traz `cstk-init`, a porta
  de entrada para adotar o cstk num projeto que JA existe (inventaria o
  projeto e cria ou revisa `docs/briefing.md` e `docs/constitution.md`) e
  `cstk-index`, que gera o indice navegavel `docs/README.md` (os
  orquestradores o regeneram ao fim de cada execucao bem-sucedida).
  Default global, suficiente para 80% dos casos.
- **`complementary`** — voce ja tem o `sdd` instalado e quer skills
  ortogonais (`advisor`, `bugfix`, `owasp-security`, `apply-insights`,
  `validate-docs-rendered`, `presentation`, `reconcile-docs`, etc).
- **`all`** — instala tudo, inclusive `language-go`.
  Util em maquinas de trabalho multi-stack.
- **`language-go`** — sempre em `--scope project`,
  porque hooks de linguagem so fazem sentido dentro do repo-alvo.

## Cherry-pick

Voce nao precisa instalar um perfil inteiro. Liste skills por nome:

```bash
cstk install advisor bugfix owasp-security
cstk install --scope project advisor go-add-entity
```

Cherry-pick respeita as mesmas regras do perfil: hashes verificados,
manifest atualizado, drift detectavel via `cstk doctor`.

## Modo interativo

```bash
cstk install --interactive
```

Lista perfis e skills numeradas; voce alterna selecao por numero. Util em
sessoes onde voce ainda esta decidindo o que quer.
