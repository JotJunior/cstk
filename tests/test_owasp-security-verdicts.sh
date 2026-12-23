#!/bin/sh
# test_owasp-security-verdicts.sh — smoke textual das regras de relato de
# achados da skill owasp-security (veredito + severidade).
#
# Cobertura:
#   - a secao `## Reporting findings: verdict and severity` existe, com os 3
#     vereditos e a regra de que so `confirmed` recebe severidade
#   - a escala tem os 5 niveis, e os niveis que o gate dos orquestradores usa
#     para bloquear (`critical`/`high`, referencias de fase plan.md) continuam
#     nela: renomear a escala desligaria o gate em silencio
#   - a atribuicao a skill da Cloudflare (MIT) esta nos dois THIRD-PARTY-NOTICES
#   - a regra de cadeia de suprimentos: dependencia nao e achado sozinha, CI e
#     codigo de autorizacao, checksum da mesma origem nao e integridade
#     independente; a referencia CICD-SEC-3 aponta para ela
#   - conteudo remoto carregado em runtime (issue #286, caso ExtendThemes): o
#     checklist, a regra de relato, o par UNSAFE/SAFE, o "Watch for" de PHP, a
#     API10 e o item do checklist de requisitos. O caso do gate com um plan.md
#     de exemplo e eval fora do gate: tests/eval/eval_owasp-remote-content.sh
#   - publicacao por tag ou release (issue #296, caso 1Password): a regra de
#     relato com o caminho inteiro e o needs_validation de fato do host, a
#     subsecao CICD-SEC-1/5 com o par UNSAFE/SAFE, os itens dos dois
#     checklists. O caso do gate com workflow de exemplo e eval fora do gate:
#     tests/eval/eval_owasp-tag-release.sh
#   - versao do runtime como dependencia (issue #308, caso Node.js
#     CVE-2026-143945): a regra geral sem tabela de CVEs, as fontes de versao,
#     declarado x em execucao (confirmed so com a versao ligada a producao),
#     faixa so com piso / tag movel como nota de hardening, digest e imagem nao
#     oficial como needs_validation, severidade high com critical so nas tres
#     condicoes do exploit; o apontamento em CICD-SEC-3 e o item do checklist
#     de requisitos. O caso do gate com Dockerfile e package.json de exemplo e
#     eval fora do gate: tests/eval/eval_owasp-runtime-version.sh
#   - servico de terceiro implantado por imagem ou pacote como dependencia
#     (issue #322, caso LiteLLM, avisos de 18/12/2026): a regra geral sem
#     tabela de avisos, onde ler a versao (imagem por repositorio em qualquer
#     registro, pacote), o que o aviso diz alem da faixa (imagens ja
#     corrigidas, configuracao que reabre a falha), confirmed x
#     needs_validation x nota de hardening, severidade pelo ator e pelo
#     efeito; em references/llm-agentic.md, metadados de OAuth do servidor MCP
#     como entrada nao confiavel e o item do checklist de MCP. O caso do gate
#     com compose e config.yaml de exemplo e eval fora do gate:
#     tests/eval/eval_owasp-litellm-gateway.sh

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")" && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"

. "$TESTS_ROOT/lib/harness.sh"

SKILL="$REPO_ROOT/plugins/cstk/skills/owasp-security/SKILL.md"
REFS="$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/references/orchestrators"

# _section -> imprime so a secao de relato de achados da skill.
_section() {
  sed -n '/^## Reporting findings: verdict and severity$/,/^## Secure Code Patterns$/p' "$SKILL"
}

scenario_secao_tem_os_tres_vereditos_e_severidade_so_em_confirmed() {
  _s=$(_section)
  [ -n "$_s" ] || { _fail "secao ausente" "esperado '## Reporting findings: verdict and severity' antes de '## Secure Code Patterns'"; return 1; }
  for _v in confirmed needs_validation rejected; do
    printf '%s\n' "$_s" | grep -q -- "- \*\*\`$_v\`\*\*" \
      || { _fail "veredito $_v sem definicao" ""; return 1; }
  done
  printf '%s\n' "$_s" | grep -q 'Only `confirmed` findings get a severity' \
    || { _fail "regra de severidade so em confirmed ausente" ""; return 1; }
  printf '%s\n' "$_s" | grep -q 'Never give it a severity' \
    || { _fail "needs_validation sem a proibicao de severidade" ""; return 1; }
  printf '%s\n' "$_s" | grep -q 'exact missing fact' \
    || { _fail "needs_validation sem o fato exato que falta" ""; return 1; }
}

scenario_escala_cobre_os_niveis_que_o_gate_bloqueia() {
  _s=$(_section)
  for _lvl in critical high medium low informational; do
    printf '%s\n' "$_s" | grep -q "^| \`$_lvl\` |" \
      || { _fail "nivel $_lvl ausente da tabela de severidade" ""; return 1; }
  done
  for _o in root feature; do
    grep -Eq 'owasp-security.*`critical`/`high` (->|→) BloqueioHumano' "$REFS/$_o/plan.md" \
      || { _fail "$_o/plan.md: gate owasp-security nao bloqueia mais em critical/high" "atualize este teste e a escala juntos"; return 1; }
  done
}

scenario_formato_de_relato_e_atribuicao() {
  _s=$(_section)
  printf '%s\n' "$_s" | grep -q '^### F<N> — <short title>$' \
    || { _fail "formato de relato sem o cabecalho F<N>" ""; return 1; }
  printf '%s\n' "$_s" | grep -q 'THIRD-PARTY-NOTICES.md' \
    || { _fail "secao sem apontar a atribuicao" ""; return 1; }
  for _n in THIRD-PARTY-NOTICES.md THIRD-PARTY-NOTICES.pt-BR.md; do
    grep -q 'https://github.com/cloudflare/security-audit-skill' "$REPO_ROOT/$_n" \
      || { _fail "$_n sem a atribuicao a Cloudflare" ""; return 1; }
    grep -q 'Copyright (c) 2025-2026 Cloudflare, Inc.' "$REPO_ROOT/$_n" \
      || { _fail "$_n sem o aviso de copyright da licenca MIT" ""; return 1; }
  done
}

scenario_regras_de_dependencias_ci_e_release() {
  _s=$(_section)
  printf '%s\n' "$_s" | grep -q '^### Dependencies, CI and release$' \
    || { _fail "subsecao de cadeia de suprimentos ausente" ""; return 1; }
  for _r in 'A dependency is not a finding by itself' \
            'CI configuration is authorization code' \
            'Hosted facts are `needs_validation`'; do
    printf '%s\n' "$_s" | grep -q -- "$_r" \
      || { _fail "regra ausente: $_r" ""; return 1; }
  done
  _j=$(printf '%s\n' "$_s" | tr '\n' ' ')
  printf '%s\n' "$_j" | grep -q 'reports the path to the risk, not one *line per advisory' \
    || { _fail "regra de relatar o caminho, nao cada advisory, ausente" ""; return 1; }
  printf '%s\n' "$_j" | grep -q 'same location as the artifact is not *independent integrity' \
    || { _fail "regra do checksum da mesma origem ausente" ""; return 1; }
  grep -q 'Dependencies, CI and release' "$REPO_ROOT/plugins/cstk/skills/owasp-security/references/api-cicd.md" \
    || { _fail "api-cicd.md (CICD-SEC-3) sem apontar a regra" ""; return 1; }
}

scenario_conteudo_remoto_em_runtime() {
  _c=$(sed -n '/^### Remote Content at Runtime$/,/^### Authentication & Sessions$/p' "$SKILL")
  [ -n "$_c" ] || { _fail "checklist sem a subsecao Remote Content at Runtime" ""; return 1; }
  for _r in 'untrusted input' '`http://`' '`innerHTML`' '`dangerouslySetInnerHTML`' \
            '`v-html`' 'PHP `echo`/`print`' 'escapes on render'; do
    printf '%s\n' "$_c" | grep -qF -- "$_r" \
      || { _fail "checklist de conteudo remoto sem: $_r" ""; return 1; }
  done
  _j=$(_section | tr '\n' ' ')
  printf '%s\n' "$_j" | grep -q 'Content fetched at runtime opens a new boundary' \
    || { _fail "regra de relato do conteudo remoto ausente em Dependencies, CI and release" ""; return 1; }
  printf '%s\n' "$_j" | grep -q 'With HTTPS and escaping at output *there is no such path, so it is a hardening note' \
    || { _fail "regra sem o caso seguro como nota de hardening" "sem isso o gate acusa falso positivo"; return 1; }
  _p=$(sed -n '/^### Remote Content Rendering$/,/^### Fail-Closed Pattern$/p' "$SKILL")
  for _r in "fetch('http://vendor.example/notices')" 'banner.innerHTML = n.message' \
            "fetch('https://vendor.example/notices')" 'banner.textContent' \
            "echo wpautop(\$notice['message']);" "echo wp_kses_post(wpautop(\$notice['message']));"; do
    printf '%s\n' "$_p" | grep -qF -- "$_r" \
      || { _fail "par UNSAFE/SAFE sem: $_r" ""; return 1; }
  done
  sed -n '/^### PHP$/,/^### Go$/p' "$SKILL" | grep -q '^\*\*Watch for:\*\*.*`wpautop()`' \
    || { _fail "Watch for de PHP sem wpautop() de dado remoto" ""; return 1; }
  _api="$REPO_ROOT/plugins/cstk/skills/owasp-security/references/api-cicd.md"
  _a=$(sed -n '/^### API10/,/^## OWASP Top 10 CI\/CD/p' "$_api")
  for _r in 'runtime channels of your own component vendors' 'ExtendThemes' 'Dependencies, CI and release'; do
    printf '%s\n' "$_a" | grep -qF -- "$_r" \
      || { _fail "api-cicd.md API10 sem: $_r" ""; return 1; }
  done
  grep -q 'Conteudo remoto carregado em runtime .* transporte (HTTPS) e tratamento de saida' \
    "$REPO_ROOT/plugins/cstk/skills/checklist/references/security.md" \
    || { _fail "checklist/references/security.md sem o item de conteudo remoto" ""; return 1; }
}

scenario_publicacao_por_tag_e_segredos() {
  _j=$(_section | tr '\n' ' ')
  for _r in 'A tag or release is not proof of review' \
            'no tag ruleset *limiting release tags to the release automation' \
            'write secrets stored at repository *level' \
            'the finding is `needs_validation` with the missing fact written *down' \
            'CICD-SEC-1 / CICD-SEC-5'; do
    printf '%s\n' "$_j" | grep -q -- "$_r" \
      || { _fail "regra de publicacao por tag sem: $_r" ""; return 1; }
  done
  _api="$REPO_ROOT/plugins/cstk/skills/owasp-security/references/api-cicd.md"
  _a=$(sed -n '/^### CICD-SEC-1 \/ CICD-SEC-5/,/^### CICD-SEC-6/p' "$_api")
  [ -n "$_a" ] || { _fail "api-cicd.md sem a subsecao CICD-SEC-1 / CICD-SEC-5" ""; return 1; }
  for _r in '# UNSAFE — any tag deploys, with a repository-level write secret' \
            '# SAFE — the job waits for a protected environment; the secret lives there' \
            'environment: production' 'tag ruleset' 'organization level' \
            'release/2026.11.19.dump-git' 'security-incident-technical-analysis-nov-2026' \
            '`needs_validation`'; do
    printf '%s\n' "$_a" | grep -qF -- "$_r" \
      || { _fail "api-cicd.md CICD-SEC-1/5 sem: $_r" ""; return 1; }
  done
  _c=$(sed -n '/^### CI\/CD pipelines$/,/^## Sources$/p' "$_api")
  for _r in 'triggered by a tag or release run in a protected environment with required reviewers' \
            'Release tags protected by a ruleset' \
            'scoped to an environment, not to the repository'; do
    printf '%s\n' "$_c" | grep -qF -- "$_r" \
      || { _fail "checklist CI/CD sem: $_r" ""; return 1; }
  done
  grep -q 'Publicacao e deploy por tag ou release tem aprovacao .* escopo dos segredos de escrita' \
    "$REPO_ROOT/plugins/cstk/skills/checklist/references/security.md" \
    || { _fail "checklist/references/security.md sem o item de publicacao por tag" ""; return 1; }
}

scenario_runtime_como_dependencia() {
  _j=$(_section | tr '\n' ' ' | tr -s ' ')
  for _r in 'The runtime is a dependency too' \
            'advisories **at review time**' \
            'never write "no known vulnerability"' \
            '`v26.15.1`, the fix for CVE-2026-143945, has `"security": false`' \
            '`.nvmrc`, `.node-version`, `.tool-versions`, `mise.toml` / `.mise.toml`' \
            '`engines.node`, `volta.node` and `devEngines.runtime`' \
            'resolving `FROM node:${VAR}` through its `ARG` and the `ARG` default' \
            '`image: node:<tag>` in `docker-compose.yml` / `compose.yaml`' \
            'Declared is not running' \
            'without `engine-strict`' \
            'with `node --version` on the production host or image as the missing fact' \
            'floor-only range (`>=22`) or a moving tag (`node:26`, `node:lts`, `node:current`, `node:latest`)' \
            'is a hardening note naming the minimum safe version' \
            'pinned only by digest (`node@sha256:…`)' \
            'restart every process' \
            'Real case: Node.js, December 2026, CVE-2026-143945' \
            'fixed in 26.15.1 and 27.0.0-alpha.0.4.0' \
            'is `confirmed` `high`' \
            'Only evidence of all three makes it `critical`'; do
    printf '%s\n' "$_j" | grep -qF -- "$_r" \
      || { _fail "regra do runtime sem: $_r" ""; return 1; }
  done
  # Sem tabela de CVEs: o caso real e prosa; uma lista envelhece e faz versao
  # fora dela parecer segura (Principio VI).
  if _section | grep -qE '^\|.*CVE-[0-9]'; then
    _fail "secao de relato com tabela de CVEs" "use a regra geral + caso real"; return 1
  fi
  grep -q 'The runtime is a dependency too' "$REPO_ROOT/plugins/cstk/skills/owasp-security/references/api-cicd.md" \
    || { _fail "api-cicd.md (CICD-SEC-3) sem apontar a regra do runtime" ""; return 1; }
  grep -q 'Versao do runtime .* de producao fixada, com processo de atualizacao e reinicio' \
    "$REPO_ROOT/plugins/cstk/skills/checklist/references/security.md" \
    || { _fail "checklist/references/security.md sem o item da versao do runtime" ""; return 1; }
}


scenario_servico_implantado_como_dependencia() {
  _j=$(_section | tr '\n' ' ' | tr -s ' ')
  for _r in "A service deployed from someone else's image or package is a dependency too" \
            'never as an image tag in a Dockerfile or compose file' \
            'when you could not consult them, say so in the coverage' \
            'Match the image by its repository under any registry, not by one exact name' \
            '`ghcr.io/berriai/litellm`, `ghcr.io/berriai/litellm-<component>` and `docker.litellm.ai/berriai/litellm`' \
            'A tag may carry a leading `v` and a suffix' \
            '`litellm[proxy]` in `requirements*.txt`, `pyproject.toml` and lockfiles' \
            'The range is not the whole advisory' \
            'An affected version in a manifest with no link to the deploy' \
            'image pinned only by digest, or a condition the evidence does not show is `needs_validation`' \
            'A moving tag (`latest`, `main-stable`) or a floor-only range is a hardening note' \
            'the project only imports the library, there is no demonstrated path' \
            'A 9.9 that needs a valid credential is `high`' \
            'Real case: LiteLLM proxy, five advisories published on 2026-12-18' \
            'the fixes are 1.108.33, 1.112.9, 1.113.7 and 1.114.1' \
            'is `confirmed` `high`, never `critical` by the score alone' \
            '`v1.108.23-lts-enterprise.1`, `v1.112.1-enterprise.1` and later already have the fix' \
            '`general_settings.parse_request_body_like_route: false` reintroduces the issue on a fixed version' \
            'a `custom_code` guardrail in the configuration is neither a finding nor evidence' \
            'reachable by someone with no credential, is `critical`'; do
    printf '%s\n' "$_j" | grep -qF -- "$_r" \
      || { _fail "regra do servico implantado sem: $_r" ""; return 1; }
  done
  # Sem tabela de avisos: uma lista envelhece (27 avisos do LiteLLM em dois
  # dias) e faz versao fora dela parecer segura (Principio VI).
  if _section | grep -qE '^\|.*GHSA-'; then
    _fail "secao de relato com tabela de avisos GHSA" "use a regra geral + caso real"; return 1
  fi
  _refs="$REPO_ROOT/plugins/cstk/skills/owasp-security/references"
  _m=$(tr '\n' ' ' < "$_refs/llm-agentic.md" | tr -s ' ')
  for _r in 'OAuth metadata published by the MCP server is untrusted input' \
            'refuse private, loopback and metadata addresses, do not follow redirects' \
            'Real case: LiteLLM proxy, December 2026, GHSA-p8hg-wgxh-3m7x' \
            'the evidence shows a third party operates it: `confirmed`' \
            'does not show who operates it: `needs_validation`' \
            '`authorization_url`, `token_url` and `registration_url` are all set' \
            "OAuth endpoints read from the server's discovery document checked before every request"; do
    printf '%s\n' "$_m" | grep -qF -- "$_r" \
      || { _fail "llm-agentic.md (MCP) sem: $_r" ""; return 1; }
  done
  if grep -qE '^\|.*GHSA-' "$_refs/llm-agentic.md"; then
    _fail "llm-agentic.md com tabela de avisos GHSA" "use a regra geral + caso real"; return 1
  fi
  grep -q "A service deployed from someone else's image or package is a dependency too" "$_refs/api-cicd.md" \
    || { _fail "api-cicd.md (CICD-SEC-3) sem apontar a regra do servico implantado" ""; return 1; }
}

run_all_scenarios
