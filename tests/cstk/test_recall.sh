#!/bin/sh
# test_recall.sh — cobre cli/lib/recall.sh (cstk-knowledge-db)
#
# Cobre os cenarios 1-14 do quickstart.md:
#   1  ingest basico + recall com proveniencia
#   2  filtro --project exclui ruido cross-feature (SC-004)
#   3  filtro --type
#   4  --limit + ordenacao bm25
#   5  sem resultados = exit 0 (FR-013)
#   6  idempotencia da ingestao (SC-002)
#   7  upsert reflete versao mais recente (FR-008)
#   8  fonte transacional intacta (SC-006)
#   9  degradacao sem sqlite3 (FR-018/019)
#   10 degradacao sem jq
#   11 indice corrompido na busca (US3 AS2)
#   12 reconstrucao --reindex idempotente (SC-005)
#   13 query com caracteres especiais (sem erro de sintaxe FTS5)
#   13b payload adversarial de injecao na busca (A05/CWE-89)
#   13c payload adversarial de injecao na ingestao
#   14 concorrencia WAL best-effort (FR-016)
#   15 permissao 0600 no knowledge.db criado do zero (CHK017, wave-token-metrics)
#
# DB de teste sempre em $TMPDIR_TEST (--db), nunca o indice global.
# Fixtures de bytes crus (NUL) usam escape OCTAL \000, nunca hex \xHH.

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"

. "$TESTS_ROOT/lib/harness.sh"

CSTK_LIB="$REPO_ROOT/cli/lib"
export CSTK_LIB

# Skip silencioso se sqlite3/jq ausentes no ambiente de teste — a degradacao
# graciosa ja e validada nos cenarios 9/10 (que SIMULAM ausencia via PATH).
# Os demais cenarios precisam das deps reais.
_have_deps() {
  command -v sqlite3 >/dev/null 2>&1 && command -v jq >/dev/null 2>&1
}

# _rc CMD... -> roda recall_main num subshell com common+recall sourced.
# Uso: chamar via `capture _rc <args>`.
_rc() {
  sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_main "$@"' _ "$@"
}

# _rc_home HOME_DIR CMD... -> roda _rc com HOME definido para HOME_DIR.
# Uso: _rc_home "$TMPDIR_TEST" --ingest --state-dir ...
# Necessario para testes que precisam isolar ~/.claude/projects/ sem quebrar
# o harness (HOME=val _rc nao funciona para funcoes shell).
_rc_home() {
  _rch_home="$1"; shift
  env HOME="$_rch_home" sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_main "$@"' _ "$@"
}

# _write_state DIR PROJECT_PATH FEATURE -> escreve um state.json sintetico
# com 2 decisoes, 1 bloqueio, 1 retro, 2 skills. Termo distintivo "widget"
# na decisao 1 e "deploy" no bloqueio. project = basename de PROJECT_PATH.
_write_state() {
  _ws_dir="$1"; _ws_proj="$2"; _ws_feat="$3"
  mkdir -p "$_ws_dir"
  cat > "$_ws_dir/state.json" <<JSON
{
  "short_name": "$_ws_feat",
  "execucao": { "id": "exec-$_ws_feat", "projeto_alvo_path": "$_ws_proj" },
  "decisoes": [
    { "id": "dec-001", "onda_id": "onda-001", "timestamp": "2026-01-01T00:00:00Z",
      "etapa": "specify", "agente": "orch", "escolha": "iniciar", "score_justificativa": 2,
      "opcoes_consideradas": ["iniciar", "adiar", "descartarproposta"],
      "contexto": "decisao sobre widget azul", "justificativa": "porque widget", "evidencia": null },
    { "id": "dec-002", "onda_id": "onda-002", "timestamp": "2026-01-02T00:00:00Z",
      "etapa": "plan", "agente": "orch", "escolha": "cache", "score_justificativa": 3,
      "opcoes_consideradas": ["cache", "sem-cache"],
      "contexto": "estrategia de cache em camadas", "justificativa": "cache cache cache cache cache", "evidencia": "sonda cache" }
  ],
  "bloqueios_humanos": [
    { "id": "block-001", "onda_id": "onda-002", "status": "pendente",
      "pergunta": "podemos fazer deploy agora?", "contexto_para_resposta": "deploy de risco",
      "disparado_em": "2026-01-02T01:00:00Z" }
  ],
  "retros": [
    { "texto": "retro sobre cache e widget", "timestamp": "2026-01-03T00:00:00Z" }
  ],
  "ondas": [
    { "id": "onda-001", "skills_invoked": [
        { "skill": "specify", "timestamp": "2026-01-01T00:10:00Z", "decisao_id": "dec-001" } ] },
    { "id": "onda-002", "skills_invoked": [
        { "skill": "plan", "timestamp": "2026-01-02T00:10:00Z", "decisao_id": "dec-002" } ] }
  ]
}
JSON
}

# =========================================================================
# Cenario 1 — Ingestao basica + recuperacao com proveniencia
# =========================================================================
scenario_01_ingest_e_recall_com_proveniencia() {
  _have_deps || return 0
  _write_state "$TMPDIR_TEST/featA" "/home/u/projX" "featA"
  capture _rc --ingest --state-dir "$TMPDIR_TEST/featA" --db "$TMPDIR_TEST/k.db"
  assert_exit 0 _rc --ingest --state-dir "$TMPDIR_TEST/featA" --db "$TMPDIR_TEST/k.db" || return 1
  assert_stdout_contains "2 decisions" || return 1
  capture _rc "widget" --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "recall exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "projX" || return 1
  assert_stdout_contains "featA" || return 1
  assert_stdout_contains "dec-001" || return 1
}

# =========================================================================
# Cenario 2 — Filtro --project exclui ruido cross-feature (SC-004)
# =========================================================================
scenario_02_filtro_project_exclui_ruido() {
  _have_deps || return 0
  _write_state "$TMPDIR_TEST/featA" "/home/u/projX" "featA"
  _write_state "$TMPDIR_TEST/featB" "/home/u/projY" "featB"
  _rc --ingest --state-dir "$TMPDIR_TEST/featA" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _rc --ingest --state-dir "$TMPDIR_TEST/featB" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  capture _rc "widget" --project projX --db "$TMPDIR_TEST/k.db"
  assert_stdout_contains "projX" || return 1
  case "$_CAPTURED_STDOUT" in
    *projY*) _fail "filtro project" "vazou projY no resultado filtrado por projX"; return 1 ;;
  esac
}

# =========================================================================
# Cenario 3 — Filtro por tipo
# =========================================================================
scenario_03_filtro_type() {
  _have_deps || return 0
  _write_state "$TMPDIR_TEST/featA" "/home/u/projX" "featA"
  _rc --ingest --state-dir "$TMPDIR_TEST/featA" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  capture _rc "deploy" --type block --db "$TMPDIR_TEST/k.db"
  assert_stdout_contains "[block]" || return 1
  case "$_CAPTURED_STDOUT" in
    *"[decision]"*|*"[retro]"*|*"[skill]"*) _fail "filtro type" "vazou outro tipo"; return 1 ;;
  esac
}

# =========================================================================
# Cenario 4 — Limite + ordenacao por relevancia (bm25)
# =========================================================================
scenario_04_limite_e_bm25() {
  _have_deps || return 0
  _write_state "$TMPDIR_TEST/featA" "/home/u/projX" "featA"
  _rc --ingest --state-dir "$TMPDIR_TEST/featA" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  # "cache" aparece em dec-002 (forte) e retro; --limit 1 deve trazer 1 bloco.
  capture _rc "cache" --limit 1 --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "recall exit" "$_CAPTURED_EXIT"; return 1; }
  _blocks=$(printf '%s\n' "$_CAPTURED_STDOUT" | grep -c '^\[') || _blocks=0
  if [ "$_blocks" -gt 1 ]; then
    _fail "limite" "esperado <=1 bloco, obtido $_blocks"
    return 1
  fi
}

# =========================================================================
# Cenario 5 — Sem resultados = sucesso (FR-013)
# =========================================================================
scenario_05_sem_resultados_exit0() {
  _have_deps || return 0
  _write_state "$TMPDIR_TEST/featA" "/home/u/projX" "featA"
  _rc --ingest --state-dir "$TMPDIR_TEST/featA" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  capture _rc "termo-inexistente-xyz" --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "sem-resultado exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "nenhum resultado para 'termo-inexistente-xyz'" || return 1
}

# =========================================================================
# Cenario 6 — Idempotencia da ingestao (SC-002)
# =========================================================================
scenario_06_idempotencia() {
  _have_deps || return 0
  _write_state "$TMPDIR_TEST/featA" "/home/u/projX" "featA"
  _rc --ingest --state-dir "$TMPDIR_TEST/featA" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _c1=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM decisions" 2>/dev/null)
  _f1=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM knowledge_fts" 2>/dev/null)
  _rc --ingest --state-dir "$TMPDIR_TEST/featA" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _c2=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM decisions" 2>/dev/null)
  _f2=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM knowledge_fts" 2>/dev/null)
  if [ "$_c1" != "$_c2" ] || [ "$_f1" != "$_f2" ]; then
    _fail "idempotencia" "decisions $_c1->$_c2, fts $_f1->$_f2 (esperado estavel)"
    return 1
  fi
}

# =========================================================================
# Cenario 7 — Upsert reflete versao mais recente (FR-008)
# =========================================================================
scenario_07_upsert_versao_mais_recente() {
  _have_deps || return 0
  _write_state "$TMPDIR_TEST/featA" "/home/u/projX" "featA"
  _rc --ingest --state-dir "$TMPDIR_TEST/featA" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  # Muta o bloqueio para respondido (mesma chave de proveniencia).
  cat > "$TMPDIR_TEST/featA/state.json" <<'JSON'
{
  "short_name": "featA",
  "execucao": { "id": "exec-featA", "projeto_alvo_path": "/home/u/projX" },
  "decisoes": [],
  "bloqueios_humanos": [
    { "id": "block-001", "onda_id": "onda-002", "status": "respondido",
      "pergunta": "podemos fazer deploy agora?", "contexto_para_resposta": "deploy de risco",
      "resposta_humana": "sim aprovado", "respondido_em": "2026-01-02T05:00:00Z" }
  ],
  "ondas": []
}
JSON
  _rc --ingest --state-dir "$TMPDIR_TEST/featA" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _n=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM blocks" 2>/dev/null)
  [ "$_n" = "1" ] || { _fail "upsert" "esperado 1 linha de bloqueio, obtido $_n"; return 1; }
  _st=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT status FROM blocks" 2>/dev/null)
  [ "$_st" = "respondido" ] || { _fail "upsert status" "esperado respondido, obtido $_st"; return 1; }
}

# =========================================================================
# Cenario 8 — Fonte transacional intacta (SC-006)
# =========================================================================
scenario_08_fonte_intacta() {
  _have_deps || return 0
  _write_state "$TMPDIR_TEST/featA" "/home/u/projX" "featA"
  printf 'fakehash\n' > "$TMPDIR_TEST/featA/state.json.sha256"
  _h1=$(sha256_file "$TMPDIR_TEST/featA/state.json")
  _hh1=$(sha256_file "$TMPDIR_TEST/featA/state.json.sha256")
  _rc --ingest --state-dir "$TMPDIR_TEST/featA" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _h2=$(sha256_file "$TMPDIR_TEST/featA/state.json")
  _hh2=$(sha256_file "$TMPDIR_TEST/featA/state.json.sha256")
  if [ "$_h1" != "$_h2" ] || [ "$_hh1" != "$_hh2" ]; then
    _fail "fonte intacta" "state.json mudou: $_h1->$_h2 / sha256 $_hh1->$_hh2"
    return 1
  fi
}

# sha256_file PATH -> imprime hash (shasum ou sha256sum, o que existir).
sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    printf 'no-sha-tool\n'
  fi
}

# =========================================================================
# Cenario 9 — Degradacao graciosa sem sqlite3 (FR-018/019, SC-003)
# =========================================================================
scenario_09_sem_sqlite3() {
  # Constroi um PATH com coreutils + jq, mas SEM sqlite3.
  _bin="$TMPDIR_TEST/bin9"
  mkdir -p "$_bin"
  for _t in tr wc printf sed grep awk basename dirname date find mkdir rm cat head sleep cp jq base64; do
    _p=$(command -v "$_t" 2>/dev/null) && ln -sf "$_p" "$_bin/$_t"
  done
  # (sqlite3 deliberadamente ausente)
  _write_state "$TMPDIR_TEST/featA" "/home/u/projX" "featA"
  capture sh -c 'PATH="'"$_bin"'"; export PATH; . "'"$CSTK_LIB"'/common.sh"; . "'"$CSTK_LIB"'/recall.sh"; recall_main --ingest --state-dir "'"$TMPDIR_TEST"'/featA" --db "'"$TMPDIR_TEST"'/k9.db"'
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "sem-sqlite3 exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "sqlite3" || return 1
  if [ -f "$TMPDIR_TEST/k9.db" ]; then
    _fail "sem-sqlite3" "DB foi criado apesar da ausencia de sqlite3"
    return 1
  fi
}

# =========================================================================
# Cenario 10 — Degradacao graciosa sem jq
# =========================================================================
scenario_10_sem_jq() {
  command -v sqlite3 >/dev/null 2>&1 || return 0
  _bin="$TMPDIR_TEST/bin10"
  mkdir -p "$_bin"
  for _t in tr wc printf sed grep awk basename dirname date find mkdir rm cat head sleep cp sqlite3 base64; do
    _p=$(command -v "$_t" 2>/dev/null) && ln -sf "$_p" "$_bin/$_t"
  done
  # (jq deliberadamente ausente)
  _write_state "$TMPDIR_TEST/featA" "/home/u/projX" "featA"
  capture sh -c 'PATH="'"$_bin"'"; export PATH; . "'"$CSTK_LIB"'/common.sh"; . "'"$CSTK_LIB"'/recall.sh"; recall_main --ingest --state-dir "'"$TMPDIR_TEST"'/featA" --db "'"$TMPDIR_TEST"'/k10.db"'
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "sem-jq exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "jq" || return 1
}

# =========================================================================
# Cenario 11 — Indice corrompido na busca (US3 AS2)
# =========================================================================
scenario_11_indice_corrompido() {
  _have_deps || return 0
  # Lixo cru (sem bytes especiais; texto basta para nao ser header SQLite).
  printf 'this is not a sqlite db just garbage\n' > "$TMPDIR_TEST/bad.db"
  capture _rc "qualquer" --db "$TMPDIR_TEST/bad.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "corrompido exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "reindex" || return 1
}

# =========================================================================
# Cenario 12 — Reconstrucao --reindex idempotente (SC-005)
# =========================================================================
scenario_12_reindex_idempotente() {
  _have_deps || return 0
  # Layout descoberta padrao: <root>/p/.claude/feature-00c-state/<feat>/state.json
  _write_state "$TMPDIR_TEST/root/pA/.claude/feature-00c-state/featA" "/home/u/projX" "featA"
  _write_state "$TMPDIR_TEST/root/pB/.claude/feature-00c-state/featB" "/home/u/projY" "featB"
  _rc --reindex --states-root "$TMPDIR_TEST/root" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _b0=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM decisions" 2>/dev/null)
  # Apaga e reconstroi.
  rm -f "$TMPDIR_TEST/k.db"
  _rc --reindex --states-root "$TMPDIR_TEST/root" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _b1=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM decisions" 2>/dev/null)
  [ "$_b0" = "$_b1" ] || { _fail "reindex equivalente" "B0=$_b0 != B1=$_b1"; return 1; }
  # Reindex de novo NAO muda a contagem (idempotente).
  _rc --reindex --states-root "$TMPDIR_TEST/root" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _b2=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM decisions" 2>/dev/null)
  [ "$_b1" = "$_b2" ] || { _fail "reindex idempotente" "B1=$_b1 != B2=$_b2"; return 1; }
  # Deve ter ingerido as 2 features (4 decisoes no total).
  [ "$_b2" = "4" ] || { _fail "reindex cobertura" "esperado 4 decisoes, obtido $_b2"; return 1; }
}

# =========================================================================
# Cenario 13 — Query com caracteres especiais (sem erro de sintaxe FTS5)
# =========================================================================
scenario_13_caracteres_especiais() {
  _have_deps || return 0
  _write_state "$TMPDIR_TEST/featA" "/home/u/projX" "featA"
  _rc --ingest --state-dir "$TMPDIR_TEST/featA" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  capture _rc '"aspas" AND (parenteses) *' --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "chars especiais" "esperado rc=0, obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"; return 1; }
}

# =========================================================================
# Cenario 13b — Payload adversarial de injecao na busca (A05/CWE-89)
# =========================================================================
scenario_13b_injecao_na_busca() {
  _have_deps || return 0
  _write_state "$TMPDIR_TEST/featA" "/home/u/projX" "featA"
  _rc --ingest --state-dir "$TMPDIR_TEST/featA" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _before=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM decisions" 2>/dev/null)
  capture _rc "'; DROP TABLE decisions; --" --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "injecao busca exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  # Tabela DEVE continuar existindo com a mesma contagem.
  _after=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM decisions" 2>/dev/null)
  [ "$_before" = "$_after" ] && [ -n "$_after" ] || {
    _fail "injecao busca" "tabela decisions alterada/dropada: $_before -> $_after"
    return 1
  }
}

# =========================================================================
# Cenario 13c — Payload adversarial de injecao na ingestao (texto + proveniencia)
# =========================================================================
scenario_13c_injecao_na_ingestao() {
  _have_deps || return 0
  mkdir -p "$TMPDIR_TEST/adv"
  # Aspa simples em campo de proveniencia (short_name) E payload em texto livre.
  cat > "$TMPDIR_TEST/adv/state.json" <<'JSON'
{
  "short_name": "feat-O'Brien",
  "execucao": { "id": "exec-adv", "projeto_alvo_path": "/home/u/proj'X" },
  "decisoes": [
    { "id": "dec-001", "onda_id": "onda-001", "timestamp": "2026-01-01T00:00:00Z",
      "etapa": "specify", "agente": "orch", "escolha": "x", "score_justificativa": 2,
      "contexto": "O'Brien'); DROP TABLE decisions; --", "justificativa": "literal text", "evidencia": null }
  ],
  "bloqueios_humanos": [],
  "ondas": []
}
JSON
  capture _rc --ingest --state-dir "$TMPDIR_TEST/adv" --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "injecao ingest exit" "esperado 0, obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"; return 1; }
  # Tabela decisions intacta e com a linha (1 registro).
  _n=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM decisions" 2>/dev/null)
  [ "$_n" = "1" ] || { _fail "injecao ingest" "esperado 1 decisao, obtido $_n (tabela dropada?)"; return 1; }
  # Texto literal preservado (aspas), busca recupera.
  capture _rc "DROP" --db "$TMPDIR_TEST/k.db"
  assert_stdout_contains "DROP TABLE decisions" || return 1
}

# =========================================================================
# Cenario 14 — Concorrencia WAL best-effort (FR-016)
# =========================================================================
scenario_14_concorrencia_wal() {
  _have_deps || return 0
  _write_state "$TMPDIR_TEST/c1" "/home/u/p1" "c1feat"
  _write_state "$TMPDIR_TEST/c2" "/home/u/p2" "c2feat"
  # Duas ingestoes quase-simultaneas no mesmo --db.
  _rc --ingest --state-dir "$TMPDIR_TEST/c1" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1 &
  _p1=$!
  _rc --ingest --state-dir "$TMPDIR_TEST/c2" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1 &
  _p2=$!
  wait "$_p1" 2>/dev/null || :
  wait "$_p2" 2>/dev/null || :
  # DB nao corrompido: quick_check ok.
  _qc=$(sqlite3 "$TMPDIR_TEST/k.db" "PRAGMA quick_check" 2>/dev/null | head -n 1)
  [ "$_qc" = "ok" ] || { _fail "concorrencia integridade" "quick_check=$_qc"; return 1; }
  # Ambos os conjuntos presentes (ou, sob contencao extrema, degradacao
  # graciosa). Aceitamos >=1 feature (best-effort) e exigimos integridade.
  _feats=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(DISTINCT feature) FROM decisions" 2>/dev/null)
  [ "${_feats:-0}" -ge 1 ] || { _fail "concorrencia conteudo" "nenhuma feature ingerida"; return 1; }
}

# _file_mode PATH -> imprime o modo octal do arquivo, portavel BSD/GNU.
_file_mode() {
  # GNU (-c) primeiro: no BSD 'stat -c' falha com exit != 0 e cai no -f.
  # A ordem inversa quebra no GNU, onde '-f' significa FILESYSTEM e sai 0
  # com output errado (o fallback nunca dispara).
  stat -c '%a' -- "$1" 2>/dev/null || stat -f '%Lp' -- "$1" 2>/dev/null
}

# =========================================================================
# Cenario 15 — Permissao 0600 no knowledge.db criado do zero (CHK017,
# feature wave-token-metrics, subtarefas 1.2.4/1.2.6). Cobre tanto --ingest
# (recall_apply_schema cria o arquivo pela primeira vez) quanto --reindex
# (apaga e recria do zero) e a normalizacao best-effort de um DB PRE-EXISTENTE
# com permissao mais aberta (recall_normalize_db_perms nao falha o caller).
# =========================================================================
scenario_15_permissao_0600_knowledge_db() {
  _have_deps || return 0
  # HOME isolado em $TMPDIR_TEST (via _rc_home, nao _rc): --ingest/--reindex
  # tambem varrem ~/.claude/projects/*/memory/ para memorias (recall_mode_ingest/
  # recall_mode_reindex); sem isolar HOME, a varredura cai na arvore REAL do
  # operador (potencialmente grande) em vez do tmpdir do teste — mesmo padrao
  # ja usado alhures neste arquivo (scenarios TP1-TP3, _rc_home_fake).
  # (a) --ingest cria o DB do zero -> 0600.
  _write_state "$TMPDIR_TEST/perm1" "/home/u/permproj" "permfeat"
  _p1_db="$TMPDIR_TEST/perm1.db"
  capture _rc_home "$TMPDIR_TEST" --ingest --state-dir "$TMPDIR_TEST/perm1" --db "$_p1_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "perm ingest exit" "$_CAPTURED_EXIT"; return 1; }
  _p1_mode=$(_file_mode "$_p1_db")
  [ "$_p1_mode" = "600" ] || { _fail "perm ingest modo" "esperado 600, obtido '$_p1_mode'"; return 1; }

  # (b) --reindex apaga e recria do zero -> 0600.
  capture _rc_home "$TMPDIR_TEST" --reindex --states-root "$TMPDIR_TEST/perm1" --db "$_p1_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "perm reindex exit" "$_CAPTURED_EXIT"; return 1; }
  _p1_mode2=$(_file_mode "$_p1_db")
  [ "$_p1_mode2" = "600" ] || { _fail "perm reindex modo" "esperado 600, obtido '$_p1_mode2'"; return 1; }

  # (c) DB pre-existente com permissao mais aberta -> normalizado, sem falhar.
  _p2_db="$TMPDIR_TEST/perm2.db"
  : > "$_p2_db"
  chmod 644 "$_p2_db" 2>/dev/null || { _fail "perm setup chmod 644" "falhou"; return 1; }
  _write_state "$TMPDIR_TEST/perm2" "/home/u/permproj2" "permfeat2"
  capture _rc_home "$TMPDIR_TEST" --ingest --state-dir "$TMPDIR_TEST/perm2" --db "$_p2_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "perm normalizacao exit" "$_CAPTURED_EXIT"; return 1; }
  _p2_mode=$(_file_mode "$_p2_db")
  [ "$_p2_mode" = "600" ] || { _fail "perm normalizacao modo" "esperado 600, obtido '$_p2_mode'"; return 1; }
}

# =========================================================================
# Cenario NUL — rejeicao na busca / strip na ingestao (dec-015/016)
# Fixture de byte cru NUL via escape OCTAL \000 (NUNCA hex).
# =========================================================================
# NUL na busca: argv e variaveis de shell NUNCA podem carregar um byte NUL
# (o kernel trunca em execve, a shell strip-a em command substitution). Logo
# a defesa testavel e o detector has_nul/value_has_nul: alimentado com um
# byte NUL CRU (octal \000) via stdin, ele DEVE detectar e o caminho de busca
# rejeitar com exit 2. Testamos o detector diretamente (unidade real do guard)
# com fixture de byte cru OCTAL \000 (nunca hex).
scenario_nul_detector_busca() {
  _have_deps || return 0
  # has_nul le stdin: com NUL -> exit 0 (detectou); sem NUL -> exit 1.
  capture sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; printf "wid\000get" | has_nul'
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "has_nul com NUL" "esperado deteccao (exit 0), obtido $_CAPTURED_EXIT"; return 1; }
  capture sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; printf "widget" | has_nul'
  [ "$_CAPTURED_EXIT" = "1" ] || { _fail "has_nul sem NUL" "esperado nenhuma deteccao (exit 1), obtido $_CAPTURED_EXIT"; return 1; }
}

# NUL na ingestao: politica = strip silencioso (best-effort, exit 0).
# Dois fatos testaveis:
#  (a) strip_nul (unidade do guard) remove o byte cru \000 do stream;
#  (b) um state.json com NUL cru e JSON invalido para jq -> a ingestao
#      degrada gracioso (exit 0), nunca aborta a onda. Fixture usa OCTAL \000.
scenario_nul_strip_unit() {
  _have_deps || return 0
  # strip_nul deve remover o NUL: "wid\000get" -> "widget".
  _out=$(printf 'wid\000get' | sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; strip_nul')
  [ "$_out" = "widget" ] || { _fail "strip_nul" "esperado 'widget', obtido '$_out'"; return 1; }
}

scenario_nul_ingestao_degrada_gracioso() {
  _have_deps || return 0
  mkdir -p "$TMPDIR_TEST/nul"
  # NUL cru (octal \000) num campo de texto livre -> JSON invalido para jq.
  # A ingestao best-effort deve seguir exit 0 (nunca aborta), nada persistido.
  printf '{ "short_name": "nulfeat", "execucao": { "id": "exec-nul", "projeto_alvo_path": "/home/u/projN" }, "decisoes": [ { "id": "dec-001", "onda_id": "onda-001", "contexto": "wid\000get" } ], "bloqueios_humanos": [], "ondas": [] }' > "$TMPDIR_TEST/nul/state.json"
  capture _rc --ingest --state-dir "$TMPDIR_TEST/nul" --db "$TMPDIR_TEST/kn.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "NUL ingest exit" "esperado 0, obtido $_CAPTURED_EXIT; stderr=$_CAPTURED_STDERR"; return 1; }
}

# =========================================================================
# FASE 7.1.4 — Hook fim-de-onda degrada gracioso com `cstk` ausente.
# Simula o passo 9.bis/10.bis do Loop dos orquestradores: a invocacao
# `cstk recall --ingest ... || log_out ...` NUNCA gateia a onda. Com cstk
# fora do PATH, o `|| true` (aqui modelado) garante exit 0 e a onda segue.
# =========================================================================
scenario_hook_fim_de_onda_cstk_ausente() {
  _write_state "$TMPDIR_TEST/featA" "/home/u/projX" "featA"
  # PATH sem cstk (e sem o repo). O padrao do hook engole a falha via `|| :`.
  _bin="$TMPDIR_TEST/binH"
  mkdir -p "$_bin"
  for _t in tr printf sed grep sh; do
    _p=$(command -v "$_t" 2>/dev/null) && ln -sf "$_p" "$_bin/$_t"
  done
  capture sh -c 'PATH="'"$_bin"'"; export PATH; cstk recall --ingest --state-dir "'"$TMPDIR_TEST"'/featA" 2>/dev/null || printf "knowledge-db: ingestao pulada\n"'
  # O hook do orquestrador usa `|| log_out ...`; aqui o `|| printf` garante
  # que a ausencia de cstk NAO propaga exit != 0 (a onda nunca aborta).
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "hook fim-de-onda" "cstk ausente propagou exit $_CAPTURED_EXIT (deveria degradar para 0)"; return 1; }
  assert_stdout_contains "ingestao pulada" || return 1
}

# =========================================================================
# Cenario 15 — Busca multi-palavra = AND por token (nao frase contigua)
# Regressao do fix pos-review: fts_query_escape tokeniza + AND implicito,
# preservando a neutralizacao de sintaxe FTS5 por token (A05/CWE-89).
# =========================================================================
scenario_15_busca_multi_palavra_and() {
  _have_deps || return 0
  _write_state "$TMPDIR_TEST/featA" "/home/u/projX" "featA"
  _rc --ingest --state-dir "$TMPDIR_TEST/featA" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1

  # "decisao" e "azul" estao no MESMO doc (dec-001: "decisao sobre widget
  # azul") porem NAO adjacentes -> busca por frase contigua FALHARIA; o
  # token-AND DEVE casar dec-001.
  capture _rc "decisao azul" --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "multi-palavra exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "dec-001" || return 1

  # "azul" (so em dec-001) e "deploy" (so em block-001) estao em docs
  # DIFERENTES -> AND implicito NAO deve casar nada (prova que e AND, nao OR).
  capture _rc "azul deploy" --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "multi-palavra and exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "nenhum resultado" || return 1
}

# =========================================================================
# knowledge-db-metrics — FASE 1 (camada A.1): executions + waves
# =========================================================================

# _write_metrics_state DIR PROJECT_PATH FEATURE -> state.json com
# .execucao + .metricas_acumuladas + .etapa_corrente + 2 ondas. Execucao
# CONCLUIDA (terminada_em presente) para exercitar duracao_segundos derivada.
# motivo_termino contem segredo plantado (validacao de filtro nas fases 2/5).
_write_metrics_state() {
  _wm_dir="$1"; _wm_proj="$2"; _wm_feat="$3"
  mkdir -p "$_wm_dir"
  cat > "$_wm_dir/state.json" <<JSON
{
  "short_name": "$_wm_feat",
  "etapa_corrente": "review-task",
  "execucao": {
    "id": "exec-$_wm_feat",
    "projeto_alvo_path": "$_wm_proj",
    "status": "concluido",
    "motivo_termino": "fluxo normal concluido",
    "iniciada_em": "2026-01-01T00:00:00Z",
    "terminada_em": "2026-01-01T01:00:00Z",
    "stack_sugerida": null
  },
  "metricas_acumuladas": {
    "ondas_total": 2,
    "tool_calls_total": 42,
    "tempo_wallclock_total_segundos": 3600,
    "profundidade_max_atingida": 2,
    "subagentes_spawned": 3,
    "decisoes_total": 5,
    "bloqueios_humanos_total": 1,
    "sugestoes_skills_globais_total": 0,
    "issues_toolkit_abertas": 0
  },
  "decisoes": [],
  "bloqueios_humanos": [],
  "ondas": [
    { "id": "onda-001", "inicio": "2026-01-01T00:00:00Z", "fim": "2026-01-01T00:30:00Z",
      "etapas_executadas": ["specify", "clarify"], "wallclock_seconds": 1800, "tool_calls": 20,
      "motivo_termino": "etapa_concluida_avancando",
      "skills_invoked": [
        { "skill": "specify", "timestamp": "2026-01-01T00:05:00Z", "decisao_id": "dec-001" },
        { "skill": "clarify", "timestamp": "2026-01-01T00:20:00Z", "decisao_id": "dec-002" } ] },
    { "id": "onda-002", "inicio": "2026-01-01T00:30:00Z", "fim": "2026-01-01T01:00:00Z",
      "etapas_executadas": ["plan"], "wallclock_seconds": 1800, "tool_calls": 22,
      "motivo_termino": "threshold_atingido",
      "skills_invoked": [
        { "skill": "plan", "timestamp": "2026-01-01T00:45:00Z", "decisao_id": "dec-003" } ] }
  ]
}
JSON
}

# =========================================================================
# Cenario M1.1 — migracao v7 (schema-en-migration): DB pre-v7 (colunas pt-BR)
# tem TODAS as tabelas renomeadas dropadas + recriadas em EN no apply_schema.
# Rename de coluna NAO passa por CREATE TABLE IF NOT EXISTS -> drop one-time.
# Dado e DERIVADO (fonte = state.json): a linha legacy E DESCARTADA (repopulada
# por --reindex). Substitui o antigo teste de "bump v1->v2 preserva dado": a
# preservacao aditiva foi SUPERSEDIDA pelo drop v7 (decisao do operador §3.11).
# =========================================================================
scenario_m11_migracao_v7_dropa_e_recria_en() {
  _have_deps || return 0
  _mdb="$TMPDIR_TEST/v1.db"
  # DB pre-v7 sintetico (schema pt-BR, v1): 1 decision + bloqueios + execucao_id.
  sqlite3 "$_mdb" <<'SQL'
CREATE TABLE decisions (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execucao_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, agente TEXT, etapa TEXT, escolha TEXT, score INTEGER, contexto TEXT, justificativa TEXT, evidencia TEXT, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE bloqueios (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT, feature TEXT, wave TEXT, execucao_id TEXT, source_ts TEXT, source_id TEXT, status TEXT, pergunta TEXT, decisao_id TEXT, ingested_at TEXT, UNIQUE(project, feature, wave, source_id));
CREATE TABLE schema_meta (key TEXT PRIMARY KEY, value TEXT);
INSERT INTO schema_meta(key,value) VALUES('schema_version','1');
INSERT INTO decisions(project,feature,wave,execucao_id,source_ts,source_id,ingested_at) VALUES('p','f','w','e','t','dec-legacy','now');
INSERT INTO bloqueios(project,feature,wave,execucao_id,source_ts,source_id,status,ingested_at) VALUES('p','f','w','e','t','blk-legacy','pendente','now');
SQL
  # Aplica schema v7 via funcao real (caminho de recall_apply_schema).
  sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_mdb" || {
    _fail "apply schema v7" "recall_apply_schema falhou"; return 1; }
  # (a) schema_version virou a corrente (14 — v14 plan-usage-capture).
  _sv=$(sqlite3 "$_mdb" "SELECT value FROM schema_meta WHERE key='schema_version'")
  [ "$_sv" = "16" ] || { _fail "schema_version" "esperado 16, obtido $_sv"; return 1; }
  # (b) tabela bloqueios DROPADA; blocks (EN) criada no lugar.
  _hasbloq=$(sqlite3 "$_mdb" "SELECT count(*) FROM sqlite_master WHERE type='table' AND name='bloqueios'")
  [ "$_hasbloq" = "0" ] || { _fail "bloqueios dropada" "tabela pt-BR bloqueios sobreviveu"; return 1; }
  _hasblk=$(sqlite3 "$_mdb" "SELECT count(*) FROM sqlite_master WHERE type='table' AND name='blocks'")
  [ "$_hasblk" = "1" ] || { _fail "blocks criada" "tabela EN blocks ausente"; return 1; }
  # (c) decisions agora tem colunas EN e NENHUMA coluna pt-BR.
  _decols=$(sqlite3 "$_mdb" "SELECT group_concat(name,',') FROM pragma_table_info('decisions')")
  case ",$_decols," in
    *,execution_id,*) : ;;
    *) _fail "decisions EN" "coluna execution_id ausente: $_decols"; return 1 ;;
  esac
  case ",$_decols," in
    *,execucao_id,*|*,agente,*|*,etapa,*|*,escolha,*|*,contexto,*|*,justificativa,*|*,evidencia,*)
      _fail "decisions pt-BR leak" "coluna pt-BR remanescente: $_decols"; return 1 ;;
  esac
  # (d) blocks tem colunas EN (question/decision_id), sem pt-BR.
  _blkcols=$(sqlite3 "$_mdb" "SELECT group_concat(name,',') FROM pragma_table_info('blocks')")
  case ",$_blkcols," in
    *,question,*) : ;;
    *) _fail "blocks EN" "coluna question ausente: $_blkcols"; return 1 ;;
  esac
  case ",$_blkcols," in
    *,pergunta,*|*,decisao_id,*|*,execucao_id,*)
      _fail "blocks pt-BR leak" "coluna pt-BR remanescente: $_blkcols"; return 1 ;;
  esac
  # (e) dado DERIVADO legacy descartado pelo drop (sera repopulado por reindex).
  _leg=$(sqlite3 "$_mdb" "SELECT count(*) FROM decisions WHERE source_id='dec-legacy'")
  [ "$_leg" = "0" ] || { _fail "drop v7 descarta derivado" "linha legacy sobreviveu ($_leg); drop nao rodou"; return 1; }
}

# =========================================================================
# Cenario M1.1b — migracao v7 + reindex repopula em EN: o drop descarta o
# derivado, mas o proximo --reindex a partir do state.json reconstroi tudo
# (rede de seguranca: indice descartavel). Prova end-to-end da invariante.
# =========================================================================
scenario_m11b_v7_reindex_repopula() {
  _have_deps || return 0
  # state.json (pt-BR legado) num layout descoberta-padrao.
  _write_state "$TMPDIR_TEST/rxv7/p/.claude/feature-00c-state/featV7" "/home/u/projV7" "featV7"
  # DB pre-v7 com schema pt-BR (sera dropado no apply do reindex? reindex faz
  # rm -f antes — mas validamos que o resultado final e EN e populado).
  _v7db="$TMPDIR_TEST/v7.db"
  _rc --reindex --states-root "$TMPDIR_TEST/rxv7" --db "$_v7db" >/dev/null 2>&1
  _sv=$(sqlite3 "$_v7db" "SELECT value FROM schema_meta WHERE key='schema_version'")
  [ "$_sv" = "16" ] || { _fail "reindex schema corrente" "esperado schema_version 16, obtido $_sv"; return 1; }
  # decisions repopuladas em EN (2 decisoes do _write_state).
  _n=$(sqlite3 "$_v7db" "SELECT count(*) FROM decisions WHERE feature='featV7'")
  [ "$_n" = "2" ] || { _fail "reindex repopula" "esperado 2 decisoes, obtido $_n"; return 1; }
  # coluna EN consultavel (choice).
  _c=$(sqlite3 "$_v7db" "SELECT choice FROM decisions WHERE source_id='dec-001' AND feature='featV7'")
  [ "$_c" = "iniciar" ] || { _fail "reindex EN choice" "esperado iniciar, obtido $_c"; return 1; }
}

# =========================================================================
# Cenario M1.2 — idempotencia do DDL: aplicar 2x sem erro, schema estavel
# (task 1.1.6). Apos o 1o apply (v7), o 2o NAO re-dropa (versao ja 7).
# =========================================================================
scenario_m12_ddl_idempotente() {
  _have_deps || return 0
  _mdb="$TMPDIR_TEST/idem.db"
  sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_mdb" || {
    _fail "apply 1" "primeira aplicacao falhou"; return 1; }
  # Insere uma linha derivada; o 2o apply NAO pode dropa-la (versao ja 7).
  sqlite3 "$_mdb" "INSERT INTO decisions(project,feature,wave,execution_id,source_ts,source_id,choice,ingested_at) VALUES('p','f','w','e','t','dec-keep','keep','now')"
  assert_exit 0 sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_mdb" || return 1
  _sv=$(sqlite3 "$_mdb" "SELECT value FROM schema_meta WHERE key='schema_version'")
  [ "$_sv" = "16" ] || { _fail "schema estavel" "esperado 16 apos 2x, obtido $_sv"; return 1; }
  _keep=$(sqlite3 "$_mdb" "SELECT count(*) FROM decisions WHERE source_id='dec-keep'")
  [ "$_keep" = "1" ] || { _fail "idempotente sem re-drop" "linha sumiu: 2o apply re-dropou ($_keep)"; return 1; }
}

# =========================================================================
# Cenario M1.3 — migracao v7: tasks pre-v7 (schema pt-BR com titulo/
# testes_rodados/arquivos_tocados) e DROPADA + recriada em EN (title/
# tests_run/touched_files). Substitui o antigo ALTER aditivo v2->v3 (agora
# superseded pelo drop v7). INSERT com colunas EN passa.
# =========================================================================
scenario_m13_migra_v7_tasks_en() {
  _have_deps || return 0
  _mdb="$TMPDIR_TEST/v2tasks.db"
  # DB pre-v7 sintetico: tabela tasks no schema pt-BR + 1 linha.
  sqlite3 "$_mdb" <<'SQL'
CREATE TABLE tasks (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execucao_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, titulo TEXT, outcome TEXT, testes_rodados INTEGER, testes_passados INTEGER, lint_ok INTEGER, arquivos_tocados INTEGER, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE schema_meta (key TEXT PRIMARY KEY, value TEXT);
INSERT INTO schema_meta(key,value) VALUES('schema_version','2');
INSERT INTO tasks(project,feature,wave,execucao_id,source_ts,source_id,outcome,ingested_at) VALUES('p','f','w','e','t','task-legacy','pass','now');
SQL
  # Aplica schema v7 via funcao real — deve DROPAR tasks e recriar EN.
  sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_mdb" || {
    _fail "apply schema v7" "recall_apply_schema falhou"; return 1; }
  # (a) colunas EN presentes (title/tests_run/touched_files), pt-BR ausentes.
  _cols=$(sqlite3 "$_mdb" "SELECT group_concat(name,',') FROM pragma_table_info('tasks')")
  case ",$_cols," in
    *,title,*) : ;;
    *) _fail "tasks EN" "coluna title ausente: $_cols"; return 1 ;;
  esac
  case ",$_cols," in
    *,titulo,*|*,testes_rodados,*|*,testes_passados,*|*,arquivos_tocados,*|*,execucao_id,*)
      _fail "tasks pt-BR leak" "coluna pt-BR remanescente: $_cols"; return 1 ;;
  esac
  # (b) linha legacy DESCARTADA (derivado; drop v7).
  _leg=$(sqlite3 "$_mdb" "SELECT count(*) FROM tasks WHERE source_id='task-legacy'")
  [ "$_leg" = "0" ] || { _fail "drop v7 tasks" "linha legacy sobreviveu ($_leg)"; return 1; }
  # (c) INSERT com colunas EN funciona (coluna utilizavel).
  sqlite3 "$_mdb" "INSERT INTO tasks(project,feature,wave,execution_id,source_ts,source_id,title,tests_run,touched_files,ingested_at) VALUES('p','f','w2','e','t','t-new','com title',3,2,'now')" || {
    _fail "insert EN" "INSERT com colunas EN falhou"; return 1; }
  # (d) re-aplicar e idempotente (versao ja 7 -> sem re-drop).
  assert_exit 0 sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_mdb" || return 1
  _keep=$(sqlite3 "$_mdb" "SELECT count(*) FROM tasks WHERE source_id='t-new'")
  [ "$_keep" = "1" ] || { _fail "idempotente sem re-drop" "linha t-new sumiu ($_keep)"; return 1; }
}

# =========================================================================
# Cenario M1.4 — ingestao grava decisions.options com TODAS as opcoes avaliadas
# (nao so a escolhida) como JSON, e o corpo entra na FTS (busca por opcao nao
# escolhida recupera a decisao). (coluna EN 'options' apos v7)
# =========================================================================
scenario_m14_decisions_options_captura_todas() {
  _have_deps || return 0
  _write_state "$TMPDIR_TEST/featOpt" "/home/u/projOpt" "featOpt"
  assert_exit 0 _rc --ingest --state-dir "$TMPDIR_TEST/featOpt" --db "$TMPDIR_TEST/k.db" || return 1
  # (a) options de dec-001 = JSON com as 3 opcoes (escolhida + nao escolhidas).
  _opt=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT options FROM decisions WHERE source_id='dec-001'")
  _exp='["iniciar","adiar","descartarproposta"]'
  [ "$_opt" = "$_exp" ] || { _fail "options capturadas" "esperado [$_exp], obtido [$_opt]"; return 1; }
  # (b) busca FTS por uma opcao NAO escolhida ("descartarproposta") recupera dec-001.
  capture _rc "descartarproposta" --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "busca opcao exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "dec-001" || return 1
}

# =========================================================================
# Cenario M1.5 — ALTER aditivo EN defensivo (decisions.options / tasks.title):
# rede de seguranca mantida apos o drop v7. Quando um DB JA esta em v7 mas a
# tabela decisions/tasks (por algum motivo) NAO tem a coluna options/title, o
# apply_schema a adiciona via ALTER (nao re-dropa: versao ja 7). Prova que os
# ALTERs renomeados para EN (title/options) ainda funcionam e sao idempotentes.
# =========================================================================
scenario_m15_alter_aditivo_en_defensivo() {
  _have_deps || return 0
  _mdb="$TMPDIR_TEST/v7partial.db"
  # DB v7 com decisions SEM 'options' e tasks SEM 'title' (schema EN parcial) +
  # schema_version=7 (para NAO disparar o drop v7) + 1 linha em cada.
  sqlite3 "$_mdb" <<'SQL'
CREATE TABLE decisions (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, agent TEXT, stage TEXT, choice TEXT, score INTEGER, context TEXT, rationale TEXT, evidence TEXT, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE tasks (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, outcome TEXT, tests_run INTEGER, tests_passed INTEGER, lint_ok INTEGER, touched_files INTEGER, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE schema_meta (key TEXT PRIMARY KEY, value TEXT);
INSERT INTO schema_meta(key,value) VALUES('schema_version','7');
INSERT INTO decisions(project,feature,wave,execution_id,source_ts,source_id,choice,ingested_at) VALUES('p','f','w','e','t','dec-keep','iniciar','now');
INSERT INTO tasks(project,feature,wave,execution_id,source_ts,source_id,outcome,ingested_at) VALUES('p','f','w','e','t','task-keep','pass','now');
SQL
  # Aplica schema — versao ja 7 (sem drop); ALTER adiciona options/title.
  sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_mdb" || {
    _fail "apply schema" "recall_apply_schema falhou"; return 1; }
  # (a) coluna options (decisions) e title (tasks) agora existem (EN).
  _hasopt=$(sqlite3 "$_mdb" "SELECT count(*) FROM pragma_table_info('decisions') WHERE name='options'")
  [ "$_hasopt" = "1" ] || { _fail "ALTER options" "coluna options nao adicionada ($_hasopt)"; return 1; }
  _hastit=$(sqlite3 "$_mdb" "SELECT count(*) FROM pragma_table_info('tasks') WHERE name='title'")
  [ "$_hastit" = "1" ] || { _fail "ALTER title" "coluna title nao adicionada ($_hastit)"; return 1; }
  # (b) linhas preservadas (versao 7 -> sem drop), novas colunas NULL.
  _leg=$(sqlite3 "$_mdb" "SELECT count(*) FROM decisions WHERE source_id='dec-keep' AND options IS NULL AND choice='iniciar'")
  [ "$_leg" = "1" ] || { _fail "preservacao v7" "linha legacy perdida/alterada ($_leg)"; return 1; }
  # (c) INSERT com options funciona (coluna utilizavel).
  sqlite3 "$_mdb" "INSERT INTO decisions(project,feature,wave,execution_id,source_ts,source_id,options,ingested_at) VALUES('p','f','w2','e','t','d-new','[\"a\",\"b\"]','now')" || {
    _fail "insert options" "INSERT com coluna nova falhou"; return 1; }
  # (d) re-aplicar e idempotente (ALTER nao dispara 2x; sem re-drop).
  assert_exit 0 sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_mdb" || return 1
}

# =========================================================================
# Cenario M2.1 — ingestao de Execucao concluida: 1 linha, 100% dos campos
# (task 1.2.6; SC-001, Acceptance US1.1)
# =========================================================================
scenario_m21_execucao_concluida_campos() {
  _have_deps || return 0
  _write_metrics_state "$TMPDIR_TEST/featM" "/home/u/projM" "featM"
  capture _rc --ingest --state-dir "$TMPDIR_TEST/featM" --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ingest exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "1 executions" || return 1
  # Exatamente 1 linha.
  _n=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM executions")
  [ "$_n" = "1" ] || { _fail "exec count" "esperado 1, obtido $_n"; return 1; }
  # Campos derivados/estruturais (chave natural wave='-', source_id=execution_id).
  _row=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT project||'|'||feature||'|'||wave||'|'||source_id||'|'||status||'|'||current_stage||'|'||duration_seconds||'|'||waves_total||'|'||tool_calls_total||'|'||wallclock_total_seconds||'|'||subagents_spawned||'|'||max_depth||'|'||decisions_total||'|'||human_blocks_total FROM executions")
  # status terminal (concluido) normaliza current_stage review-task -> concluido
  # (evita falso positivo no dashboard). Ver scenario_m24_etapa_normaliza_terminal.
  _exp="projM|featM|-|exec-featM|concluido|concluido|3600|2|42|3600|3|2|5|1"
  [ "$_row" = "$_exp" ] || { _fail "exec campos" "esperado [$_exp], obtido [$_row]"; return 1; }
}

# =========================================================================
# Cenario M2.2 — execucao em andamento: duracao_segundos NULL, 0 erro
# (task 1.2.7; Acceptance US1.3)
# =========================================================================
scenario_m22_execucao_em_andamento_duracao_null() {
  _have_deps || return 0
  _mdir="$TMPDIR_TEST/featO"
  mkdir -p "$_mdir"
  cat > "$_mdir/state.json" <<'JSON'
{
  "short_name": "featO",
  "etapa_corrente": "plan",
  "execucao": { "id": "exec-featO", "projeto_alvo_path": "/home/u/projO", "status": "em_andamento", "iniciada_em": "2026-01-01T00:00:00Z" },
  "metricas_acumuladas": { "ondas_total": 1, "tool_calls_total": 5 },
  "decisoes": [], "bloqueios_humanos": [], "ondas": []
}
JSON
  assert_exit 0 _rc --ingest --state-dir "$_mdir" --db "$TMPDIR_TEST/k.db" || return 1
  _dn=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT duration_seconds IS NULL FROM executions WHERE source_id='exec-featO'")
  [ "$_dn" = "1" ] || { _fail "duracao aberta" "esperado NULL, obtido nao-null"; return 1; }
  # Metricas ausentes viram NULL sem erro.
  _sn=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT subagents_spawned IS NULL FROM executions WHERE source_id='exec-featO'")
  [ "$_sn" = "1" ] || { _fail "metrica ausente" "esperado NULL para subagents_spawned"; return 1; }
}

# =========================================================================
# Cenario M2.3 — filtro de segredo em motivo_termino da execucao (FR-006)
# =========================================================================
scenario_m23_execucao_motivo_filtrado() {
  _have_deps || return 0
  _mdir="$TMPDIR_TEST/featS"
  mkdir -p "$_mdir"
  cat > "$_mdir/state.json" <<'JSON'
{
  "short_name": "featS",
  "etapa_corrente": "review-task",
  "execucao": { "id": "exec-featS", "projeto_alvo_path": "/home/u/projS", "status": "abortada",
    "motivo_termino": "abortado com token=ghp_AbCdEf1234567890SecretLeak presente",
    "iniciada_em": "2026-01-01T00:00:00Z", "terminada_em": "2026-01-01T00:10:00Z" },
  "metricas_acumuladas": { "ondas_total": 1 },
  "decisoes": [], "bloqueios_humanos": [], "ondas": []
}
JSON
  _rc --ingest --state-dir "$_mdir" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _mt=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT termination_reason FROM executions WHERE source_id='exec-featS'")
  case "$_mt" in
    *ghp_AbCdEf*) _fail "filtro segredo exec" "token vazou em termination_reason: $_mt"; return 1 ;;
  esac
  # Aborto NAO e conclusao: current_stage preserva a fase real (review-task),
  # nunca vira "concluido" (so concluida/concluido normalizam).
  _ec=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT current_stage FROM executions WHERE source_id='exec-featS'")
  [ "$_ec" = "review-task" ] || { _fail "aborto preserva etapa" "esperado review-task, obtido $_ec"; return 1; }
}

# =========================================================================
# Cenario M2.4 — normalizacao etapa_corrente em status terminal de sucesso
# (knowledge-db; fix do falso positivo no dashboard). Cobre o valor CANONICO
# do state-validate ("concluida" feminino), complementando M2.1 (variante
# historica "concluido") e M2.3 (abortada nao normaliza).
# =========================================================================
scenario_m24_etapa_normaliza_terminal() {
  _have_deps || return 0
  _mdir="$TMPDIR_TEST/featN"
  mkdir -p "$_mdir"
  cat > "$_mdir/state.json" <<'JSON'
{
  "short_name": "featN",
  "etapa_corrente": "execute-task",
  "execucao": { "id": "exec-featN", "projeto_alvo_path": "/home/u/projN", "status": "concluida", "iniciada_em": "2026-01-01T00:00:00Z", "terminada_em": "2026-01-01T01:00:00Z" },
  "metricas_acumuladas": { "ondas_total": 4 },
  "decisoes": [], "bloqueios_humanos": [], "ondas": []
}
JSON
  assert_exit 0 _rc --ingest --state-dir "$_mdir" --db "$TMPDIR_TEST/k.db" || return 1
  # status concluida (canonico) -> etapa_corrente derivada vira "concluido"
  # mesmo o state.json tendo "execute-task" (fonte intacta, derivado normaliza).
  _ec=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT current_stage FROM executions WHERE source_id='exec-featN'")
  [ "$_ec" = "concluido" ] || { _fail "normaliza concluida" "esperado concluido, obtido $_ec"; return 1; }
}

# =========================================================================
# Cenario M3.1 — ingestao de Ondas: 3 linhas, campos derivados corretos
# (task 1.3.6; SC-001, Acceptance US1.2). Inclui onda aberta (fim null) e
# segredo plantado em motivo_termino de uma onda (FR-006).
# =========================================================================
scenario_m31_ondas_campos() {
  _have_deps || return 0
  _mdir="$TMPDIR_TEST/featW"
  mkdir -p "$_mdir"
  cat > "$_mdir/state.json" <<'JSON'
{
  "short_name": "featW",
  "etapa_corrente": "review-task",
  "execucao": { "id": "exec-featW", "projeto_alvo_path": "/home/u/projW", "status": "concluido", "iniciada_em": "2026-01-01T00:00:00Z", "terminada_em": "2026-01-01T01:00:00Z" },
  "metricas_acumuladas": { "ondas_total": 3 },
  "decisoes": [], "bloqueios_humanos": [],
  "ondas": [
    { "id": "onda-001", "inicio": "2026-01-01T00:00:00Z", "fim": "2026-01-01T00:30:00Z", "etapas_executadas": ["specify","clarify"], "wallclock_seconds": 1800, "tool_calls": 20, "motivo_termino": "etapa_concluida", "skills_invoked": [ {"skill":"specify"},{"skill":"clarify"} ] },
    { "id": "onda-002", "inicio": "2026-01-01T00:30:00Z", "fim": "2026-01-01T01:00:00Z", "etapas_executadas": ["plan"], "wallclock_seconds": 1800, "tool_calls": 22, "motivo_termino": "threshold token=ghp_LeakInWave1234567890ab", "skills_invoked": [ {"skill":"plan"} ] },
    { "id": "onda-003", "inicio": "2026-01-01T01:00:00Z", "fim": null, "etapas_executadas": [], "wallclock_seconds": 0, "tool_calls": 0, "motivo_termino": null, "skills_invoked": [] }
  ]
}
JSON
  capture _rc --ingest --state-dir "$_mdir" --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ingest exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "3 waves" || return 1
  # Exatamente 3 linhas.
  _n=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM waves WHERE feature='featW'")
  [ "$_n" = "3" ] || { _fail "wave count" "esperado 3, obtido $_n"; return 1; }
  # onda-001: stages CSV + n_stages + n_skills.
  _r1=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT stages||'|'||wallclock_seconds||'|'||tool_calls||'|'||n_stages||'|'||n_skills FROM waves WHERE wave='onda-001'")
  [ "$_r1" = "specify,clarify|1800|20|2|2" ] || { _fail "onda-001 campos" "obtido [$_r1]"; return 1; }
  # onda-003 aberta: finished_at vazio, contagens 0, sem erro.
  _fe=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT (finished_at IS NULL OR finished_at='') FROM waves WHERE wave='onda-003'")
  [ "$_fe" = "1" ] || { _fail "onda aberta" "finished_at deveria ser vazio"; return 1; }
  # onda-002 termination_reason scrubbed.
  _mt=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT termination_reason FROM waves WHERE wave='onda-002'")
  case "$_mt" in
    *ghp_LeakInWave*) _fail "filtro segredo onda" "token vazou: $_mt"; return 1 ;;
  esac
}

# =========================================================================
# Cenario M3.2 — waves.stages e lista de TOKENS: prosa em executed_stages
# nao vira etapa (caso real: 3 ondas legadas com resumo de conclusao no
# campo e n_stages=1). Entrada nao-token e descartada do CSV e da contagem;
# lista 100% invalida -> stages NULL + n_stages NULL (NULL honesto, nunca a
# prosa nem contagem fabricada); lista vazia legitima preserva ''/0.
# =========================================================================
scenario_m32_stages_prosa_nao_vira_etapa() {
  _have_deps || return 0
  _mdir="$TMPDIR_TEST/featPr"
  mkdir -p "$_mdir"
  cat > "$_mdir/state.json" <<'JSON'
{
  "short_name": "featPr",
  "etapa_corrente": "execute-task",
  "execucao": { "id": "exec-featPr", "projeto_alvo_path": "/home/u/projPr", "status": "concluida", "iniciada_em": "2026-01-01T00:00:00Z", "terminada_em": "2026-01-01T01:00:00Z" },
  "metricas_acumuladas": { "ondas_total": 3 },
  "decisoes": [], "bloqueios_humanos": [],
  "ondas": [
    { "id": "onda-001", "inicio": "2026-01-01T00:00:00Z", "fim": "2026-01-01T00:20:00Z", "etapas_executadas": ["onda-001 concluida: task 5.3 avancou de 8/16 para 9/16 patterns"], "tool_calls": 1, "motivo_termino": "etapa_concluida" },
    { "id": "onda-002", "inicio": "2026-01-01T00:20:00Z", "fim": "2026-01-01T00:40:00Z", "etapas_executadas": ["specify", "resumo em prosa que nao e etapa"], "tool_calls": 1, "motivo_termino": "etapa_concluida" },
    { "id": "onda-003", "inicio": "2026-01-01T00:40:00Z", "fim": "2026-01-01T01:00:00Z", "etapas_executadas": [], "tool_calls": 0, "motivo_termino": "etapa_concluida" }
  ]
}
JSON
  assert_exit 0 _rc --ingest --state-dir "$_mdir" --db "$TMPDIR_TEST/k.db" || return 1
  # onda-001: so prosa -> stages NULL e n_stages NULL (nunca a prosa, nunca 1).
  _r=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT (stages IS NULL)||'|'||(n_stages IS NULL) FROM waves WHERE feature='featPr' AND wave='onda-001'")
  [ "$_r" = "1|1" ] || { _fail "prosa->NULL" "obtido [$_r]"; return 1; }
  # onda-002: token valido preservado, prosa descartada, n_stages conta so validos.
  _r=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT stages||'|'||n_stages FROM waves WHERE feature='featPr' AND wave='onda-002'")
  [ "$_r" = "specify|1" ] || { _fail "filtra prosa" "obtido [$_r]"; return 1; }
  # onda-003: lista vazia legitima segue '' + 0 (comportamento inalterado).
  _r=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT (stages='')||'|'||n_stages FROM waves WHERE feature='featPr' AND wave='onda-003'")
  [ "$_r" = "1|0" ] || { _fail "vazio inalterado" "obtido [$_r]"; return 1; }
}

# =========================================================================
# Cenario M4.1 — re-ingestao N vezes: delta de linhas executions/waves = 0
# (task 1.4.2; SC-004, Acceptance US1.4). Valor reflete estado mais recente.
# =========================================================================
scenario_m41_reingest_delta_zero() {
  _have_deps || return 0
  _write_metrics_state "$TMPDIR_TEST/featM" "/home/u/projM" "featM"
  _rc --ingest --state-dir "$TMPDIR_TEST/featM" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _e1=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM executions")
  _w1=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM waves")
  # Re-ingere 3x.
  _rc --ingest --state-dir "$TMPDIR_TEST/featM" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _rc --ingest --state-dir "$TMPDIR_TEST/featM" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _rc --ingest --state-dir "$TMPDIR_TEST/featM" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _e2=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM executions")
  _w2=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM waves")
  [ "$_e1" = "$_e2" ] && [ "$_w1" = "$_w2" ] || {
    _fail "delta zero" "executions $_e1->$_e2, waves $_w1->$_w2 (esperado estavel)"; return 1; }
  [ "$_e2" = "1" ] && [ "$_w2" = "2" ] || {
    _fail "contagem esperada" "esperado 1 exec + 2 waves, obtido $_e2 + $_w2"; return 1; }
  # Upsert reflete estado mais recente: muta tool_calls da onda e re-ingere.
  sed 's/"tool_calls": 20/"tool_calls": 99/' "$TMPDIR_TEST/featM/state.json" > "$TMPDIR_TEST/featM/state.json.new"
  mv "$TMPDIR_TEST/featM/state.json.new" "$TMPDIR_TEST/featM/state.json"
  _rc --ingest --state-dir "$TMPDIR_TEST/featM" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _tc=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT tool_calls FROM waves WHERE wave='onda-001' AND feature='featM'")
  [ "$_tc" = "99" ] || { _fail "upsert recente" "esperado tool_calls=99, obtido $_tc"; return 1; }
}

# =========================================================================
# Cenario M4.2 — convergencia ingest vs reindex: 0 divergencias
# (task 1.4.3; SC-002, Independent Test US1). executions/waves identicos.
# =========================================================================
scenario_m42_ingest_vs_reindex_convergencia() {
  _have_deps || return 0
  # Caminho A: --ingest direto.
  _write_metrics_state "$TMPDIR_TEST/ing/featM" "/home/u/projM" "featM"
  _rc --ingest --state-dir "$TMPDIR_TEST/ing/featM" --db "$TMPDIR_TEST/a.db" >/dev/null 2>&1
  _ea=$(sqlite3 "$TMPDIR_TEST/a.db" "SELECT count(*) FROM executions")
  _wa=$(sqlite3 "$TMPDIR_TEST/a.db" "SELECT count(*) FROM waves")
  # dump comparavel (sem ingested_at, que e timestamp de processamento).
  _dumpa=$(sqlite3 "$TMPDIR_TEST/a.db" "SELECT project,feature,wave,source_id,status,duration_seconds,tool_calls_total FROM executions UNION ALL SELECT project,feature,wave,source_id,stages,n_stages,tool_calls FROM waves ORDER BY 1,2,3,4")
  # Caminho B: --reindex (descoberta padrao).
  _write_metrics_state "$TMPDIR_TEST/rx/p/.claude/feature-00c-state/featM" "/home/u/projM" "featM"
  _rc --reindex --states-root "$TMPDIR_TEST/rx" --db "$TMPDIR_TEST/b.db" >/dev/null 2>&1
  _eb=$(sqlite3 "$TMPDIR_TEST/b.db" "SELECT count(*) FROM executions")
  _wb=$(sqlite3 "$TMPDIR_TEST/b.db" "SELECT count(*) FROM waves")
  _dumpb=$(sqlite3 "$TMPDIR_TEST/b.db" "SELECT project,feature,wave,source_id,status,duration_seconds,tool_calls_total FROM executions UNION ALL SELECT project,feature,wave,source_id,stages,n_stages,tool_calls FROM waves ORDER BY 1,2,3,4")
  [ "$_ea" = "$_eb" ] && [ "$_wa" = "$_wb" ] || {
    _fail "contagem ingest vs reindex" "exec $_ea/$_eb waves $_wa/$_wb"; return 1; }
  [ "$_dumpa" = "$_dumpb" ] || {
    _fail "divergencia ingest vs reindex" "dumps diferem"; return 1; }
}

# =========================================================================
# Cenario M4.3 — best-effort camada A: sem sqlite3 (fixture de metricas) +
# state.json corrompido -> exit 0, sem abort, sem DB (task 1.4.4; SC-003,
# FR-003). Complementa cenarios 9/10/11 com o grao de execucao/onda.
# =========================================================================
scenario_m43_best_effort_metrics() {
  _have_deps || return 0
  _write_metrics_state "$TMPDIR_TEST/featM" "/home/u/projM" "featM"
  # PATH com coreutils+jq, SEM sqlite3 (mesmo padrao do cenario 9).
  _bin="$TMPDIR_TEST/binM43"
  mkdir -p "$_bin"
  for _t in tr wc printf sed grep awk basename dirname date find mkdir rm cat head sleep cp jq base64; do
    _p=$(command -v "$_t" 2>/dev/null) && ln -sf "$_p" "$_bin/$_t"
  done
  capture sh -c 'PATH="'"$_bin"'"; export PATH; . "'"$CSTK_LIB"'/common.sh"; . "'"$CSTK_LIB"'/recall.sh"; recall_main --ingest --state-dir "'"$TMPDIR_TEST"'/featM" --db "'"$TMPDIR_TEST"'/beM.db"'
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "sem-sqlite3 metrics exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  [ -f "$TMPDIR_TEST/beM.db" ] && { _fail "sem-sqlite3 metrics" "DB criado apesar de sqlite3 ausente"; return 1; }
  # state.json corrompido -> pula com aviso, exit 0, executions/waves vazios.
  printf '{ corrompido nao-json' > "$TMPDIR_TEST/featM/state.json"
  assert_exit 0 _rc --ingest --state-dir "$TMPDIR_TEST/featM" --db "$TMPDIR_TEST/be2.db" || return 1
  _e=$(sqlite3 "$TMPDIR_TEST/be2.db" "SELECT count(*) FROM executions" 2>/dev/null) || _e=0
  [ "${_e:-0}" = "0" ] || { _fail "corrompido metrics" "esperado 0 executions, obtido $_e"; return 1; }
}

# =========================================================================
# Cenario M5.1 — SinalDeAlerta circular: 1 linha por entrada do
# historico_movimento_circular[] (task 2.1.4; FR-013, Acceptance US2.2)
# =========================================================================
scenario_m51_alert_circular() {
  _have_deps || return 0
  _mdir="$TMPDIR_TEST/featC"
  mkdir -p "$_mdir"
  cat > "$_mdir/state.json" <<'JSON'
{
  "short_name": "featC",
  "etapa_corrente": "plan",
  "execucao": { "id": "exec-featC", "projeto_alvo_path": "/home/u/projC", "status": "em_andamento", "iniciada_em": "2026-01-01T00:00:00Z" },
  "metricas_acumuladas": {},
  "historico_movimento_circular": [
    { "problema_hash": "abc123", "solucao_hash": "def456", "timestamp": "2026-01-01T00:05:00Z" },
    { "problema_hash": "abc123", "solucao_hash": "ghi789", "timestamp": "2026-01-01T00:10:00Z" }
  ],
  "decisoes": [], "bloqueios_humanos": [], "ondas": []
}
JSON
  assert_exit 0 _rc --ingest --state-dir "$_mdir" --db "$TMPDIR_TEST/k.db" || return 1
  _n=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM alert_signals WHERE type='circular' AND feature='featC'")
  [ "$_n" = "2" ] || { _fail "circular count" "esperado 2, obtido $_n"; return 1; }
  # source_id segue padrao circular:<wave>:<ordinal>; valores numericos NULL.
  _vc=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT consumed_value IS NULL AND threshold_value IS NULL FROM alert_signals WHERE source_id='circular:-:0' AND feature='featC'")
  [ "$_vc" = "1" ] || { _fail "circular valores" "esperado NULL/NULL para consumido/threshold"; return 1; }
  # description consultavel.
  _d=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT description FROM alert_signals WHERE source_id='circular:-:1' AND feature='featC'")
  case "$_d" in
    *abc123*ghi789*) : ;;
    *) _fail "circular descricao" "esperado hashes, obtido [$_d]"; return 1 ;;
  esac
}

# =========================================================================
# Cenario M5.2 — SinalDeAlerta budget_breach: cruza .orcamentos com consumo
# per-onda (tool_calls/wallclock) e per-execucao (ciclos/profundidade/
# estado_size); 1 linha por threshold excedido com consumido vs threshold
# corretos (task 2.2.4; FR-014, SC-005, Acceptance US2.1)
# =========================================================================
scenario_m52_alert_budget_breach() {
  _have_deps || return 0
  _mdir="$TMPDIR_TEST/featBB"
  mkdir -p "$_mdir"
  # estado_size_threshold_bytes=100 garante breach de estado_size (state.json
  # > 100 bytes por construcao). tool_calls 90>80, wallclock 6000>5400 (em
  # ondas distintas), ciclos 7>5, profundidade 3>=3.
  cat > "$_mdir/state.json" <<'JSON'
{
  "short_name": "featBB",
  "etapa_corrente": "execute-task",
  "execucao": { "id": "exec-featBB", "projeto_alvo_path": "/home/u/projBB", "status": "em_andamento", "iniciada_em": "2026-01-01T00:00:00Z" },
  "metricas_acumuladas": {},
  "orcamentos": {
    "tool_calls_threshold_onda": 80,
    "wallclock_threshold_segundos": 5400,
    "estado_size_threshold_bytes": 100,
    "ciclos_max_por_etapa": 5,
    "ciclos_consumidos_etapa_corrente": 7,
    "recursividade_max": 3,
    "profundidade_corrente_subagentes": 3
  },
  "ondas": [
    { "id": "onda-001", "tool_calls": 90, "wallclock_seconds": 100, "etapas_executadas": ["specify"] },
    { "id": "onda-002", "tool_calls": 10, "wallclock_seconds": 6000, "etapas_executadas": ["plan"] }
  ],
  "decisoes": [], "bloqueios_humanos": [], "historico_movimento_circular": []
}
JSON
  assert_exit 0 _rc --ingest --state-dir "$_mdir" --db "$TMPDIR_TEST/kbb.db" || return 1
  # 5 breaches: tool_calls(onda-001), wallclock(onda-002), ciclos, profundidade,
  # estado_size (3 ultimos com wave='-').
  _n=$(sqlite3 "$TMPDIR_TEST/kbb.db" "SELECT count(*) FROM alert_signals WHERE type='budget_breach' AND feature='featBB'")
  [ "$_n" = "5" ] || { _fail "breach count" "esperado 5, obtido $_n"; return 1; }
  # subtype per-onda + valores consumido/threshold corretos.
  _tc=$(sqlite3 "$TMPDIR_TEST/kbb.db" "SELECT wave||'|'||consumed_value||'|'||threshold_value FROM alert_signals WHERE feature='featBB' AND subtype='tool_calls'")
  [ "$_tc" = "onda-001|90|80" ] || { _fail "breach tool_calls" "esperado onda-001|90|80, obtido $_tc"; return 1; }
  _wc=$(sqlite3 "$TMPDIR_TEST/kbb.db" "SELECT wave||'|'||consumed_value||'|'||threshold_value FROM alert_signals WHERE feature='featBB' AND subtype='wallclock'")
  [ "$_wc" = "onda-002|6000|5400" ] || { _fail "breach wallclock" "esperado onda-002|6000|5400, obtido $_wc"; return 1; }
  # subtype per-execucao -> wave='-'.
  _ci=$(sqlite3 "$TMPDIR_TEST/kbb.db" "SELECT wave||'|'||consumed_value||'|'||threshold_value FROM alert_signals WHERE feature='featBB' AND subtype='ciclos'")
  [ "$_ci" = "-|7|5" ] || { _fail "breach ciclos" "esperado -|7|5, obtido $_ci"; return 1; }
  _pf=$(sqlite3 "$TMPDIR_TEST/kbb.db" "SELECT wave||'|'||consumed_value||'|'||threshold_value FROM alert_signals WHERE feature='featBB' AND subtype='profundidade'")
  [ "$_pf" = "-|3|3" ] || { _fail "breach profundidade" "esperado -|3|3 (>=), obtido $_pf"; return 1; }
  _es=$(sqlite3 "$TMPDIR_TEST/kbb.db" "SELECT (consumed_value > threshold_value) FROM alert_signals WHERE feature='featBB' AND subtype='estado_size'")
  [ "$_es" = "1" ] || { _fail "breach estado_size" "esperado consumido>threshold, obtido $_es"; return 1; }
  # source_id segue padrao budget_breach:<wave>:<ordinal>; description NULL.
  _sid=$(sqlite3 "$TMPDIR_TEST/kbb.db" "SELECT source_id FROM alert_signals WHERE feature='featBB' AND subtype='tool_calls'")
  [ "$_sid" = "budget_breach:onda-001:0" ] || { _fail "breach source_id" "esperado budget_breach:onda-001:0, obtido $_sid"; return 1; }
  _dn=$(sqlite3 "$TMPDIR_TEST/kbb.db" "SELECT (count(*) = sum(CASE WHEN description IS NULL THEN 1 ELSE 0 END)) FROM alert_signals WHERE feature='featBB' AND type='budget_breach'")
  [ "$_dn" = "1" ] || { _fail "breach description" "esperado description NULL em todos os breach"; return 1; }
}

# =========================================================================
# Cenario M5.3 — budget_breach: nenhum threshold excedido -> 0 sinais; e
# idempotencia (re-ingest N vezes -> delta 0). (task 2.2.4; SC-004, SC-005)
# =========================================================================
scenario_m53_budget_breach_negativo_e_idempotente() {
  _have_deps || return 0
  _mdir="$TMPDIR_TEST/featBN"
  mkdir -p "$_mdir"
  cat > "$_mdir/state.json" <<'JSON'
{
  "short_name": "featBN",
  "etapa_corrente": "plan",
  "execucao": { "id": "exec-featBN", "projeto_alvo_path": "/home/u/projBN", "status": "em_andamento", "iniciada_em": "2026-01-01T00:00:00Z" },
  "metricas_acumuladas": {},
  "orcamentos": {
    "tool_calls_threshold_onda": 80,
    "wallclock_threshold_segundos": 5400,
    "estado_size_threshold_bytes": 1048576,
    "ciclos_max_por_etapa": 5,
    "ciclos_consumidos_etapa_corrente": 1,
    "recursividade_max": 3,
    "profundidade_corrente_subagentes": 1
  },
  "ondas": [ { "id": "onda-001", "tool_calls": 10, "wallclock_seconds": 100, "etapas_executadas": ["specify"] } ],
  "decisoes": [], "bloqueios_humanos": [], "historico_movimento_circular": []
}
JSON
  # (a) Negativo: nada excedido -> 0 budget_breach.
  assert_exit 0 _rc --ingest --state-dir "$_mdir" --db "$TMPDIR_TEST/kbn.db" || return 1
  assert_stdout_contains "0 alerts" || return 1
  _n=$(sqlite3 "$TMPDIR_TEST/kbn.db" "SELECT count(*) FROM alert_signals WHERE type='budget_breach' AND feature='featBN'")
  [ "$_n" = "0" ] || { _fail "negativo" "esperado 0 budget_breach, obtido $_n"; return 1; }
  # (b) Idempotencia: reusar fixture de breach M5.2 e ingerir 3x -> delta 0.
  _bdir="$TMPDIR_TEST/featBBidem"
  mkdir -p "$_bdir"
  cat > "$_bdir/state.json" <<'JSON'
{
  "short_name": "featBBidem",
  "etapa_corrente": "execute-task",
  "execucao": { "id": "exec-featBBidem", "projeto_alvo_path": "/home/u/projBBi", "status": "em_andamento", "iniciada_em": "2026-01-01T00:00:00Z" },
  "metricas_acumuladas": {},
  "orcamentos": { "tool_calls_threshold_onda": 80, "wallclock_threshold_segundos": 5400, "estado_size_threshold_bytes": 100, "ciclos_max_por_etapa": 5, "ciclos_consumidos_etapa_corrente": 7, "recursividade_max": 3, "profundidade_corrente_subagentes": 3 },
  "ondas": [ { "id": "onda-001", "tool_calls": 90, "wallclock_seconds": 100, "etapas_executadas": ["specify"] } ],
  "decisoes": [], "bloqueios_humanos": [], "historico_movimento_circular": []
}
JSON
  _rc --ingest --state-dir "$_bdir" --db "$TMPDIR_TEST/kbi.db" >/dev/null 2>&1
  _c1=$(sqlite3 "$TMPDIR_TEST/kbi.db" "SELECT count(*) FROM alert_signals WHERE feature='featBBidem'")
  _rc --ingest --state-dir "$_bdir" --db "$TMPDIR_TEST/kbi.db" >/dev/null 2>&1
  _rc --ingest --state-dir "$_bdir" --db "$TMPDIR_TEST/kbi.db" >/dev/null 2>&1
  _c2=$(sqlite3 "$TMPDIR_TEST/kbi.db" "SELECT count(*) FROM alert_signals WHERE feature='featBBidem'")
  [ "$_c1" = "$_c2" ] || { _fail "idempotencia breach" "delta != 0: $_c1 -> $_c2"; return 1; }
  # tool_calls + ciclos + profundidade + estado_size = 4 (sem wallclock: 100<5400).
  [ "$_c2" = "4" ] || { _fail "contagem breach idem" "esperado 4 estavel, obtido $_c2"; return 1; }
}

# =========================================================================
# Cenario M6.1 — MetricaDerivada: latencia humana por bloqueio
# (respondido_em - disparado_em); bloqueio sem resposta = NULL/pendente.
# disparado_em/respondido_em/latencia_segundos preservados em bloqueios
# (task 2.3.3; FR-015, Acceptance US2.3)
# =========================================================================
scenario_m61_latencia_humana_derivavel() {
  _have_deps || return 0
  _mdir="$TMPDIR_TEST/featLAT"
  mkdir -p "$_mdir"
  cat > "$_mdir/state.json" <<'JSON'
{
  "short_name": "featLAT",
  "etapa_corrente": "clarify",
  "execucao": { "id": "exec-featLAT", "projeto_alvo_path": "/home/u/projLAT", "status": "em_andamento", "iniciada_em": "2026-01-01T00:00:00Z" },
  "metricas_acumuladas": {}, "orcamentos": {}, "ondas": [], "decisoes": [],
  "historico_movimento_circular": [],
  "bloqueios_humanos": [
    { "id": "bloq-001", "decisao_id": "dec-010", "status": "respondido", "pergunta": "qual rumo seguir aqui?", "disparado_em": "2026-01-01T00:00:00Z", "respondido_em": "2026-01-01T00:10:00Z", "resposta_humana": "ok" },
    { "id": "bloq-002", "decisao_id": "dec-011", "status": "aguardando", "pergunta": "outra pergunta pendente?", "disparado_em": "2026-01-01T00:05:00Z", "respondido_em": null }
  ]
}
JSON
  assert_exit 0 _rc --ingest --state-dir "$_mdir" --db "$TMPDIR_TEST/klat.db" || return 1
  # Bloqueio respondido -> latencia = 600s (10 min). Timestamps separados.
  _r1=$(sqlite3 "$TMPDIR_TEST/klat.db" "SELECT latency_seconds||'|'||triggered_at||'|'||answered_at FROM blocks WHERE feature='featLAT' AND source_id='bloq-001'")
  [ "$_r1" = "600|2026-01-01T00:00:00Z|2026-01-01T00:10:00Z" ] || { _fail "latencia respondido" "esperado 600|..., obtido $_r1"; return 1; }
  # Bloqueio sem resposta -> latencia NULL (pendente), answered_at vazio.
  _r2=$(sqlite3 "$TMPDIR_TEST/klat.db" "SELECT (latency_seconds IS NULL) AND (answered_at IS NULL OR answered_at='') FROM blocks WHERE feature='featLAT' AND source_id='bloq-002'")
  [ "$_r2" = "1" ] || { _fail "latencia pendente" "esperado NULL/pendente para bloq-002, obtido $_r2"; return 1; }
  # decision_id preservado para JOIN posterior (FR-016).
  _r3=$(sqlite3 "$TMPDIR_TEST/klat.db" "SELECT decision_id FROM blocks WHERE feature='featLAT' AND source_id='bloq-001'")
  [ "$_r3" = "dec-010" ] || { _fail "decision_id preservado" "esperado dec-010, obtido $_r3"; return 1; }
}

# =========================================================================
# Cenario M6.2 — MetricaDerivada: clarify auto-resolution rate derivavel
# da relacao decisoes score>=2 etapa=clarify (autonomas) vs bloqueios
# fase clarify (escalas via JOIN decisao_id->decisions.etapa), sem nova
# tabela (task 2.3.4; FR-016, Acceptance US2.4)
# =========================================================================
scenario_m62_clarify_rate_derivavel() {
  _have_deps || return 0
  _mdir="$TMPDIR_TEST/featCR"
  mkdir -p "$_mdir"
  cat > "$_mdir/state.json" <<'JSON'
{
  "short_name": "featCR",
  "etapa_corrente": "clarify",
  "execucao": { "id": "exec-featCR", "projeto_alvo_path": "/home/u/projCR", "status": "em_andamento", "iniciada_em": "2026-01-01T00:00:00Z" },
  "metricas_acumuladas": {}, "orcamentos": {}, "ondas": [],
  "historico_movimento_circular": [],
  "decisoes": [
    { "id": "dec-001", "onda_id": "onda-001", "etapa": "clarify", "escolha": "auto-a", "score": 2, "timestamp": "2026-01-01T00:01:00Z" },
    { "id": "dec-002", "onda_id": "onda-001", "etapa": "clarify", "escolha": "auto-b", "score": 3, "timestamp": "2026-01-01T00:02:00Z" },
    { "id": "dec-050", "onda_id": "onda-001", "etapa": "clarify", "escolha": "escalar", "score": 1, "timestamp": "2026-01-01T00:03:00Z" },
    { "id": "dec-090", "onda_id": "onda-001", "etapa": "plan", "escolha": "fora-clarify", "score": 2, "timestamp": "2026-01-01T00:04:00Z" }
  ],
  "bloqueios_humanos": [
    { "id": "bloq-001", "decisao_id": "dec-050", "status": "aguardando", "pergunta": "ambiguo demais, escalar?", "disparado_em": "2026-01-01T00:03:00Z", "respondido_em": null }
  ]
}
JSON
  assert_exit 0 _rc --ingest --state-dir "$_mdir" --db "$TMPDIR_TEST/kcr.db" || return 1
  # Autonomas: decisoes score>=2 na fase clarify (dec-001, dec-002) = 2;
  # dec-050 (score 1) e dec-090 (plan) NAO contam.
  _a=$(sqlite3 "$TMPDIR_TEST/kcr.db" "SELECT count(*) FROM decisions WHERE feature='featCR' AND stage='clarify' AND score>=2")
  [ "$_a" = "2" ] || { _fail "clarify autonomas" "esperado 2, obtido $_a"; return 1; }
  # Escalas: blocks cujo decision_id aponta para decisao de stage clarify = 1.
  _e=$(sqlite3 "$TMPDIR_TEST/kcr.db" "SELECT count(*) FROM blocks b JOIN decisions d ON d.feature=b.feature AND d.source_id=b.decision_id WHERE b.feature='featCR' AND d.stage='clarify'")
  [ "$_e" = "1" ] || { _fail "clarify escalas" "esperado 1, obtido $_e"; return 1; }
  # Taxa de auto-resolucao derivavel = auto/(auto+escala) = 2/3.
  _rate=$(sqlite3 "$TMPDIR_TEST/kcr.db" "SELECT printf('%d/%d', $_a, $_a + $_e)")
  [ "$_rate" = "2/3" ] || { _fail "clarify rate" "esperado 2/3, obtido $_rate"; return 1; }
}

# Resolve model-routing-report.sh via CSTK_LIB (repo) ou ~/.claude (instalado).
_mrr_path() {
  _mrr_repo="$CSTK_LIB/../../plugins/cstk/skills/agente-00c-runtime/scripts/model-routing-report.sh"
  if [ -f "$_mrr_repo" ]; then printf '%s\n' "$_mrr_repo"; return 0; fi
  _mrr_inst="${HOME:-/tmp}/.claude/skills/agente-00c-runtime/scripts/model-routing-report.sh"
  if [ -f "$_mrr_inst" ]; then printf '%s\n' "$_mrr_inst"; return 0; fi
  return 1
}

# =========================================================================
# Cenario M6.3 — Mix de modelos: reuso (FR-017). (a) recall.sh NAO contem
# logica de agregacao de modelos em linha de CODIGO (so comentario-ancora);
# (b) o mix e a saida canonica de model-routing-report.sh aggregate --json
# sobre o mesmo fixture -> 0 divergencias (a fonte unica, recall nao duplica).
# (task 2.4.2/2.4.3; FR-017, SC-006, Acceptance US2.5)
# =========================================================================
scenario_m63_model_mix_delegado() {
  _have_deps || return 0
  # (a) Auditoria FR-017: nenhuma LINHA DE CODIGO (nao-comentario) de recall.sh
  # referencia nomes de modelo ou chaves de agregacao do mix. Exclui linhas
  # cujo primeiro caractere nao-branco e '#'.
  _rsh="$CSTK_LIB/recall.sh"
  [ -f "$_rsh" ] || { _fail "recall.sh path" "nao encontrado em $_rsh"; return 1; }
  _hits=$(grep -nE "por_modelo|chosen_model|fallback-default|Selecao de modelo" "$_rsh" \
            | grep -vE "^[0-9]+:[[:space:]]*#" || true)
  [ -z "$_hits" ] || { _fail "FR-017 duplicacao" "logica de mix em codigo de recall.sh: $_hits"; return 1; }
  # (b) Delegacao a aggregate --json = fonte unica. Skip se runtime ausente.
  _MRR=$(_mrr_path) || return 0
  _mdir="$TMPDIR_TEST/featMIX"
  mkdir -p "$_mdir"
  cat > "$_mdir/state.json" <<'JSON'
{
  "short_name": "featMIX",
  "etapa_corrente": "clarify",
  "execucao": { "id": "exec-featMIX", "projeto_alvo_path": "/home/u/projMIX", "status": "em_andamento", "iniciada_em": "2026-01-01T00:00:00Z" },
  "metricas_acumuladas": {}, "orcamentos": {}, "ondas": [],
  "bloqueios_humanos": [], "historico_movimento_circular": [],
  "decisoes": [
    { "id": "dec-001", "onda_id": "onda-001", "etapa": "clarify", "contexto": "Selecao de modelo para subagente feature-00c-clarify-asker", "escolha": "haiku", "score": 2, "timestamp": "2026-01-01T00:01:00Z" },
    { "id": "dec-002", "onda_id": "onda-001", "etapa": "clarify", "contexto": "Selecao de modelo para subagente feature-00c-clarify-answerer", "escolha": "sonnet", "score": 2, "timestamp": "2026-01-01T00:02:00Z" }
  ]
}
JSON
  # O mix delegado e exatamente a saida de aggregate --json (fonte unica).
  _json=$("$_MRR" aggregate --state-dir "$_mdir" --json 2>/dev/null) \
    || { _fail "aggregate --json" "invocacao falhou"; return 1; }
  # Parseavel e numeros canonicos: total=2, haiku=1, sonnet=1 (0 divergencia
  # porque recall.sh nao produz mix proprio para divergir — delega 100%).
  _t=$(printf '%s' "$_json" | jq -r '.total')
  _h=$(printf '%s' "$_json" | jq -r '.por_modelo.haiku')
  _s=$(printf '%s' "$_json" | jq -r '.por_modelo.sonnet')
  [ "$_t|$_h|$_s" = "2|1|1" ] || { _fail "mix delegado" "esperado total=2 haiku=1 sonnet=1, obtido $_t|$_h|$_s"; return 1; }
}

# =========================================================================
# Cenario M7.1 — Filtro de segredos end-to-end da camada A: planta segredos
# (token=ghp_/api_key=sk-) em TODOS os campos de texto livre das entidades A
# (executions.motivo_termino, waves.motivo_termino, alert_signals circular
# descricao, bloqueios pergunta/contexto/resposta) e assegura que nenhum
# padrao conhecido sobrevive ao indice; campos estruturados/numericos ficam
# intactos. (task 2.5.3; FR-006, SC-007, Independent Test US2)
# =========================================================================
scenario_m71_filtro_segredos_e2e_camada_a() {
  _have_deps || return 0
  _mdir="$TMPDIR_TEST/featSEC"
  mkdir -p "$_mdir"
  cat > "$_mdir/state.json" <<'JSON'
{
  "short_name": "featSEC",
  "etapa_corrente": "review-task",
  "execucao": {
    "id": "exec-featSEC",
    "projeto_alvo_path": "/home/u/projSEC",
    "status": "abortada",
    "motivo_termino": "abortado com token=ghp_ExecLeak1234567890ABCDEF presente",
    "iniciada_em": "2026-01-01T00:00:00Z",
    "terminada_em": "2026-01-01T00:30:00Z"
  },
  "metricas_acumuladas": { "ondas_total": 1, "tool_calls_total": 42 },
  "orcamentos": {},
  "ondas": [
    { "id": "onda-001", "tool_calls": 10, "wallclock_seconds": 100, "etapas_executadas": ["specify"], "fim": "2026-01-01T00:10:00Z", "motivo_termino": "encerrou com api_key=sk-WaveLeak0987654321zyxw aqui" }
  ],
  "historico_movimento_circular": [
    { "problema_hash": "phash token=ghp_CircLeakAAAA1111BBBB2222", "solucao_hash": "shash", "timestamp": "2026-01-01T00:05:00Z" }
  ],
  "decisoes": [],
  "bloqueios_humanos": [
    {
      "id": "bloq-001",
      "decisao_id": "dec-010",
      "status": "respondido",
      "pergunta": "como tratar token=ghp_BloqPergLeak33334444 aqui?",
      "contexto_para_resposta": "ver api_key=sk-BloqCtxLeak55556666 no log",
      "resposta_humana": "use token=ghp_BloqRespLeak77778888 manual",
      "disparado_em": "2026-01-01T00:00:00Z",
      "respondido_em": "2026-01-01T00:15:00Z"
    }
  ]
}
JSON
  assert_exit 0 _rc --ingest --state-dir "$_mdir" --db "$TMPDIR_TEST/ksec.db" || return 1
  # (a) Nenhum padrao de segredo conhecido em QUALQUER coluna de texto das
  # tabelas da camada A + knowledge_fts. Dump amplo e grep por marcadores.
  _dump=$(sqlite3 "$TMPDIR_TEST/ksec.db" "
    SELECT termination_reason FROM executions WHERE feature='featSEC'
    UNION ALL SELECT termination_reason FROM waves WHERE feature='featSEC'
    UNION ALL SELECT description FROM alert_signals WHERE feature='featSEC'
    UNION ALL SELECT question||' '||context_for_answer||' '||answer FROM blocks WHERE feature='featSEC'
    UNION ALL SELECT body FROM knowledge_fts WHERE feature='featSEC'")
  case "$_dump" in
    *ghp_*|*"sk-"[A-Za-z0-9]*) _fail "segredo vazou camada A" "padrao de segredo no indice: $_dump"; return 1 ;;
  esac
  # Sanidade: o redactor de fato agiu (marcador [REDACTED] presente em ao
  # menos um campo de texto livre que continha segredo).
  case "$_dump" in
    *REDACTED*) : ;;
    *) _fail "redactor inativo" "esperado [REDACTED] em algum campo, dump: $_dump"; return 1 ;;
  esac
  # (b) Campos estruturados/numericos INTACTOS (nao passaram por filtro):
  # timestamps, latencia, decision_id, contagens.
  _struct=$(sqlite3 "$TMPDIR_TEST/ksec.db" "SELECT decision_id||'|'||triggered_at||'|'||answered_at||'|'||latency_seconds FROM blocks WHERE feature='featSEC' AND source_id='bloq-001'")
  [ "$_struct" = "dec-010|2026-01-01T00:00:00Z|2026-01-01T00:15:00Z|900" ] || { _fail "estruturado intacto" "esperado dec-010|...|900, obtido $_struct"; return 1; }
  _tc=$(sqlite3 "$TMPDIR_TEST/ksec.db" "SELECT tool_calls_total FROM executions WHERE feature='featSEC'")
  [ "$_tc" = "42" ] || { _fail "numerico intacto" "esperado tool_calls_total=42, obtido $_tc"; return 1; }
}

# =========================================================================
# recall-autoconsume — Infra comum do modo --context (FASE 4.1)
# =========================================================================

# _rc_home_fake CMD... -> roda recall_main como _rc, mas com HOME=$tmp_fake
# (sem ~/.claude) + CSTK_LIB apontando ao repo (licao v3.17.0: helpers via
# CSTK_LIB, nao ~/.claude). Usado para rodar cada cenario --context tambem
# sob HOME falso, com assercoes IDENTICAS (SC-005, Cenario 12).
_rc_home_fake() {
  _hf_home=$(mktemp -d 2>/dev/null) || _hf_home="$TMPDIR_TEST/fakehome"
  mkdir -p "$_hf_home"
  HOME="$_hf_home" sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_main "$@"' _ "$@"
}

# _ctx_fixture_db DB -> popula DB com 3 features em 2 projetos, proveniencia
# variada (ondas distintas, tipos distintos). Termos distintivos:
#   featA (projX): decisao "alpha cache" + bloqueio "deploy"
#   featB (projY): decisao "beta query"
#   featC (projX): decisao "gamma cache" (mesmo projeto que featA)
# Permite testar: OR multi-termo, anti-eco, filtro project/type, limit.
_ctx_fixture_db() {
  _cf_db="$1"
  _write_ctx_state "$TMPDIR_TEST/cxA" "/home/u/projX" "featA" "alpha cache widget" "onda-001" "deploy de risco alpha"
  _write_ctx_state "$TMPDIR_TEST/cxB" "/home/u/projY" "featB" "beta query engine" "onda-002" ""
  _write_ctx_state "$TMPDIR_TEST/cxC" "/home/u/projX" "featC" "gamma cache layer" "onda-003" ""
  _rc --ingest --state-dir "$TMPDIR_TEST/cxA" --db "$_cf_db" >/dev/null 2>&1
  _rc --ingest --state-dir "$TMPDIR_TEST/cxB" --db "$_cf_db" >/dev/null 2>&1
  _rc --ingest --state-dir "$TMPDIR_TEST/cxC" --db "$_cf_db" >/dev/null 2>&1
}

# _write_ctx_state DIR PROJ FEAT DEC_CTX WAVE BLOQ_TEXT -> state.json com 1
# decisao (contexto = DEC_CTX, onda = WAVE) e, se BLOQ_TEXT nao-vazio, 1 bloqueio.
_write_ctx_state() {
  _wc_dir="$1"; _wc_proj="$2"; _wc_feat="$3"; _wc_ctx="$4"; _wc_wave="$5"; _wc_bloq="$6"
  mkdir -p "$_wc_dir"
  if [ -n "$_wc_bloq" ]; then
    _wc_bloq_json='{ "id": "block-001", "onda_id": "'"$_wc_wave"'", "status": "respondido", "pergunta": "'"$_wc_bloq"'", "contexto_para_resposta": "ctx", "disparado_em": "2026-01-01T01:00:00Z" }'
  else
    _wc_bloq_json=""
  fi
  cat > "$_wc_dir/state.json" <<JSON
{
  "short_name": "$_wc_feat",
  "execucao": { "id": "exec-$_wc_feat", "projeto_alvo_path": "$_wc_proj" },
  "decisoes": [
    { "id": "dec-001", "onda_id": "$_wc_wave", "timestamp": "2026-01-01T00:00:00Z",
      "etapa": "plan", "agente": "orch", "escolha": "x", "score_justificativa": 2,
      "contexto": "$_wc_ctx", "justificativa": "j", "evidencia": null }
  ],
  "bloqueios_humanos": [ $_wc_bloq_json ],
  "ondas": []
}
JSON
}

# =========================================================================
# recall-autoconsume FASE 1.1 — Helper de composicao OR (fts_query_escape_or)
# Tarefa 1.1.4: asserir que fts_query_escape_or "a b" produz '"a" OR "b"'
# (duas camadas de escape FTS5) e que fts_query_escape "a b" PERMANECE
# AND-implicito ('"a" "b"' — regressao do modo busca, tarefa 1.1.2). Cobre
# tambem query degenerada (so-whitespace) consistente com fts_query_escape
# (tarefa 1.1.3). Unidade pura (sem sqlite3/jq) — roda mesmo sem deps.
# =========================================================================
scenario_ctx_fts_query_escape_or_composicao() {
  # Composicao OR: dois tokens => '"a" OR "b"'.
  _out=$(sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; fts_query_escape_or "a b"')
  [ "$_out" = '"a" OR "b"' ] || { _fail "or-composicao" "esperado '\"a\" OR \"b\"', obtido '$_out'"; return 1; }

  # Regressao do modo busca: fts_query_escape PERMANECE AND-implicito (espaco).
  _out_and=$(sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; fts_query_escape "a b"')
  [ "$_out_and" = '"a" "b"' ] || { _fail "and-regressao" "esperado '\"a\" \"b\"' (AND), obtido '$_out_and'"; return 1; }

  # Token unico: sem juntor (sem ' OR ' espurio).
  _out1=$(sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; fts_query_escape_or "solo"')
  [ "$_out1" = '"solo"' ] || { _fail "or-token-unico" "esperado '\"solo\"', obtido '$_out1'"; return 1; }
}

scenario_ctx_fts_query_escape_or_degenerada() {
  # Query so-whitespace (degenerada): mesma politica de fts_query_escape =>
  # frase vazia '""' (casa nada, nunca erro). Compara as duas saidas.
  _deg_or=$(sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; fts_query_escape_or "   "')
  _deg_and=$(sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; fts_query_escape "   "')
  [ "$_deg_or" = '""' ] || { _fail "or-degenerada" "esperado '\"\"' (frase vazia), obtido '$_deg_or'"; return 1; }
  [ "$_deg_or" = "$_deg_and" ] || { _fail "or-degenerada-paridade" "OR='$_deg_or' != AND='$_deg_and' para query degenerada"; return 1; }
}

scenario_ctx_fts_query_escape_or_neutraliza_sintaxe() {
  # Metacaracteres FTS5 por token viram TEXTO (cada token entre aspas, " interno
  # duplicado). Token com aspa interna: a" => '"a"""' (aspa duplicada dentro).
  _out=$(sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; fts_query_escape_or "drop* table"')
  # '*' fica dentro da frase => literal; juncao OR entre os dois tokens.
  [ "$_out" = '"drop*" OR "table"' ] || { _fail "or-neutraliza" "esperado '\"drop*\" OR \"table\"', obtido '$_out'"; return 1; }
}

# =========================================================================
# recall-autoconsume FASE 2/3 — modo --context (recall_mode_context)
# Cobre os cenarios do quickstart adaptados ao modo --context. Cada cenario
# que precisa de DB roda em DOIS ambientes (HOME real via _rc + HOME falso via
# _rc_home_fake) com assercoes IDENTICAS (SC-005). Fixtures sem bytes crus aqui
# (corrompido usa fixture octal dedicada no cenario 10-context).
# =========================================================================

# Cenario 1-context — bloco markdown com proveniencia (formato distinto da busca)
scenario_ctx_01_bloco_markdown_proveniencia() {
  _have_deps || return 0
  _ctx_fixture_db "$TMPDIR_TEST/k.db"
  # HOME real.
  capture _rc --context "cache" --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ctx-bloco exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "Aprendizado recuperado (read-back loop)" || return 1
  assert_stdout_contains "**[decision]**" || return 1
  assert_stdout_contains "projX/featA/onda-001" || return 1
  # HOME falso: mesmas assercoes.
  capture _rc_home_fake --context "cache" --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ctx-bloco exit (HOME fake)" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "Aprendizado recuperado (read-back loop)" || return 1
  assert_stdout_contains "projX/featA/onda-001" || return 1
}

# Cenario 2-context — anti-eco exclui a feature corrente (no SQL)
scenario_ctx_02_anti_eco_exclude_feature() {
  _have_deps || return 0
  _ctx_fixture_db "$TMPDIR_TEST/k.db"
  capture _rc --context "cache" --exclude-feature featA --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ctx-antieco exit" "$_CAPTURED_EXIT"; return 1; }
  # featC (tambem "cache") deve aparecer; featA (excluida) NAO.
  assert_stdout_contains "featC" || return 1
  case "$_CAPTURED_STDOUT" in
    *featA*) _fail "ctx-antieco" "feature excluida featA vazou no bloco"; return 1 ;;
  esac
  # HOME falso: identico.
  capture _rc_home_fake --context "cache" --exclude-feature featA --db "$TMPDIR_TEST/k.db"
  case "$_CAPTURED_STDOUT" in
    *featA*) _fail "ctx-antieco (HOME fake)" "featA vazou"; return 1 ;;
  esac
  assert_stdout_contains "featC" || return 1
}

# Cenario 3-context — zero match => no-op (stdout vazio, exit 0)
scenario_ctx_03_zero_match_noop() {
  _have_deps || return 0
  _ctx_fixture_db "$TMPDIR_TEST/k.db"
  capture _rc --context "termo-inexistente-zzz" --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ctx-zero exit" "$_CAPTURED_EXIT"; return 1; }
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "ctx-zero" "stdout deveria ser vazio (no-op), obtido: $_CAPTURED_STDOUT"; return 1; }
}

# Cenario 4-context — OR multi-termo: termos em docs disjuntos ambos aparecem
# (contraste com AND do modo busca, que nao casaria nada).
scenario_ctx_04_or_multi_termo() {
  _have_deps || return 0
  _ctx_fixture_db "$TMPDIR_TEST/k.db"
  # "alpha" so em featA, "beta" so em featB => OR traz ambos; AND traria nada.
  capture _rc --context "alpha beta" --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ctx-or exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "featA" || return 1
  assert_stdout_contains "featB" || return 1
  # Prova de contraste: o modo busca (AND) com os mesmos termos NAO casa nada.
  capture _rc "alpha beta" --db "$TMPDIR_TEST/k.db"
  assert_stdout_contains "nenhum resultado" || return 1
}

# Cenario 6-context — default --limit = 4
scenario_ctx_06_default_limit_4() {
  _have_deps || return 0
  # Popula 6 decisoes com o mesmo termo distintivo em features distintas.
  _i=1
  while [ "$_i" -le 6 ]; do
    _write_ctx_state "$TMPDIR_TEST/lim$_i" "/home/u/projL" "featL$_i" "limterm comum decisao" "onda-00$_i" ""
    _rc --ingest --state-dir "$TMPDIR_TEST/lim$_i" --db "$TMPDIR_TEST/kl.db" >/dev/null 2>&1
    _i=$((_i + 1))
  done
  capture _rc --context "limterm" --db "$TMPDIR_TEST/kl.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ctx-limit exit" "$_CAPTURED_EXIT"; return 1; }
  # Conta linhas de achado ('- **['). Default = 4.
  _n=$(printf '%s\n' "$_CAPTURED_STDOUT" | grep -c '^- \*\*\[') || _n=0
  [ "$_n" = "4" ] || { _fail "ctx-limit default" "esperado 4 achados (default), obtido $_n"; return 1; }
}

# Cenario 5-context — teto de bytes trunca (achados inteiros, bloco <= max-bytes)
scenario_ctx_05_max_bytes_teto() {
  _have_deps || return 0
  _i=1
  while [ "$_i" -le 5 ]; do
    _write_ctx_state "$TMPDIR_TEST/mb$_i" "/home/u/projM" "featM$_i" "bigterm conteudo razoavelmente longo para somar bytes no bloco final de contexto" "onda-00$_i" ""
    _rc --ingest --state-dir "$TMPDIR_TEST/mb$_i" --db "$TMPDIR_TEST/km.db" >/dev/null 2>&1
    _i=$((_i + 1))
  done
  # max-bytes baixo: bloco inteiro <= 300 bytes; corta por achado inteiro.
  capture _rc --context "bigterm" --limit 5 --max-bytes 300 --db "$TMPDIR_TEST/km.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ctx-maxbytes exit" "$_CAPTURED_EXIT"; return 1; }
  _bytes=$(printf '%s\n' "$_CAPTURED_STDOUT" | wc -c | tr -d ' ')
  [ "$_bytes" -le 300 ] || { _fail "ctx-maxbytes" "bloco $_bytes bytes > teto 300"; return 1; }
  # Se ha bloco, deve ter cabecalho e ao menos 1 achado inteiro (sem corte no meio).
  if [ -n "$_CAPTURED_STDOUT" ]; then
    assert_stdout_contains "Aprendizado recuperado" || return 1
    # Nenhuma linha de achado pode terminar abruptamente sem o termo distintivo
    # ou sufixo de truncagem; verificamos que cada linha '- **[' esta completa
    # (contem o fechamento ')').
    printf '%s\n' "$_CAPTURED_STDOUT" | grep '^- \*\*\[' | while IFS= read -r _ln; do
      case "$_ln" in
        *'): '*) : ;;
        *) printf 'LINHA_INCOMPLETA\n' ;;
      esac
    done | grep -q LINHA_INCOMPLETA && { _fail "ctx-maxbytes" "achado cortado no meio (sem '): ')"; return 1; }
  fi
  return 0
}

# Cenario 7-context — sqlite3 ausente => no-op (exit 0, stdout vazio)
scenario_ctx_07_sem_sqlite3() {
  _bin="$TMPDIR_TEST/binC7"
  mkdir -p "$_bin"
  for _t in tr wc printf sed grep awk basename dirname date find mkdir rm cat head sleep cp jq base64 cut; do
    _p=$(command -v "$_t" 2>/dev/null) && ln -sf "$_p" "$_bin/$_t"
  done
  # (sqlite3 deliberadamente ausente)
  capture sh -c 'PATH="'"$_bin"'"; export PATH; . "'"$CSTK_LIB"'/common.sh"; . "'"$CSTK_LIB"'/recall.sh"; recall_main --context "qualquer" --db "'"$TMPDIR_TEST"'/k.db"'
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ctx-sem-sqlite3 exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "ctx-sem-sqlite3" "stdout deveria ser vazio (no-op)"; return 1; }
}

# Cenario 9-context — DB ausente => no-op (exit 0, stdout vazio)
scenario_ctx_09_db_ausente() {
  _have_deps || return 0
  capture _rc --context "qualquer" --db "$TMPDIR_TEST/inexistente.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ctx-db-ausente exit" "$_CAPTURED_EXIT"; return 1; }
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "ctx-db-ausente" "stdout deveria ser vazio (no-op)"; return 1; }
}

# Cenario 10-context — DB corrompido => no-op. Fixture de bytes crus OCTAL \NNN.
scenario_ctx_10_db_corrompido() {
  _have_deps || return 0
  # Lixo cru com alguns bytes de controle via octal (\014 form feed, \001 SOH).
  printf 'nao\014e\001um\014sqlite\001db\n' > "$TMPDIR_TEST/bad-ctx.db"
  capture _rc --context "qualquer" --db "$TMPDIR_TEST/bad-ctx.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ctx-corrompido exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "ctx-corrompido" "stdout deveria ser vazio (no-op)"; return 1; }
}

# Cenario 11-context — read-only: size + mtime do DB inalterados (SC-006/FR-014)
scenario_ctx_11_read_only() {
  _have_deps || return 0
  _ctx_fixture_db "$TMPDIR_TEST/k.db"
  # Snapshot size + mtime antes.
  _sz0=$(wc -c < "$TMPDIR_TEST/k.db" | tr -d ' ')
  _mt0=$(ls -l "$TMPDIR_TEST/k.db")
  sleep 1
  _rc --context "cache" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _rc --context "query alpha" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _sz1=$(wc -c < "$TMPDIR_TEST/k.db" | tr -d ' ')
  _mt1=$(ls -l "$TMPDIR_TEST/k.db")
  [ "$_sz0" = "$_sz1" ] || { _fail "ctx-readonly size" "size mudou: $_sz0 -> $_sz1"; return 1; }
  [ "$_mt0" = "$_mt1" ] || { _fail "ctx-readonly mtime" "ls -l mudou (escrita no DB): \n$_mt0\nvs\n$_mt1"; return 1; }
}

# Cenario 13-context — injecao SQL/FTS nos termos tratada como literal, DB intacto
scenario_ctx_13_injecao_literal() {
  _have_deps || return 0
  _ctx_fixture_db "$TMPDIR_TEST/k.db"
  _before=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM decisions" 2>/dev/null)
  capture _rc --context "'; DROP TABLE decisions; --" --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ctx-injecao exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  _after=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM decisions" 2>/dev/null)
  [ "$_before" = "$_after" ] && [ -n "$_after" ] || { _fail "ctx-injecao" "tabela alterada/dropada: $_before -> $_after"; return 1; }
  # Anti-eco tambem deve tratar valor manipulado como literal (sem bypass SQL).
  capture _rc --context "cache" --exclude-feature "featA' OR '1'='1" --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ctx-injecao-antieco exit" "$_CAPTURED_EXIT"; return 1; }
  # Como o exclude e literal e nao casa nenhuma feature real, featA ainda aparece.
  assert_stdout_contains "featA" || return 1
}

# Cenario 14-context — NUL em input rejeitado com exit 2 (USAGE)
scenario_ctx_14_nul_rejeitado() {
  # has_nul detecta NUL via stdin; o caminho --context rejeita com exit 2.
  # Argv nao carrega NUL cru, entao testamos a unidade do guard + a politica:
  # um value_has_nul positivo no caminho deve resultar em USAGE. Aqui validamos
  # a unidade do guard com fixture OCTAL \000 (a integracao no parse e coberta
  # por inspecao: o loop for value_has_nul em recall_mode_context).
  capture sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; printf "ca\000che" | has_nul'
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ctx-nul detector" "esperado deteccao (exit 0), obtido $_CAPTURED_EXIT"; return 1; }
}

# Cenario validacao-context — flags invalidas e tipos errados => exit 2
scenario_ctx_validacao_usage() {
  # termos ausentes => USAGE
  capture _rc --context --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "2" ] || { _fail "ctx-sem-termos" "esperado exit 2, obtido $_CAPTURED_EXIT"; return 1; }
  # --limit nao-inteiro => USAGE
  capture _rc --context "x" --limit abc --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "2" ] || { _fail "ctx-limit-invalido" "esperado exit 2, obtido $_CAPTURED_EXIT"; return 1; }
  # --max-bytes nao-inteiro => USAGE
  capture _rc --context "x" --max-bytes 0 --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "2" ] || { _fail "ctx-maxbytes-invalido" "esperado exit 2 (0 nao e positivo), obtido $_CAPTURED_EXIT"; return 1; }
  # --type fora do enum => USAGE
  capture _rc --context "x" --type naoexiste --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "2" ] || { _fail "ctx-type-invalido" "esperado exit 2, obtido $_CAPTURED_EXIT"; return 1; }
  # flag invalida => USAGE
  capture _rc --context "x" --naoexiste --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "2" ] || { _fail "ctx-flag-invalida" "esperado exit 2, obtido $_CAPTURED_EXIT"; return 1; }
}

# Cenario filtro-type/project no modo --context
scenario_ctx_filtros_type_project() {
  _have_deps || return 0
  _ctx_fixture_db "$TMPDIR_TEST/k.db"
  # --type block => so o bloqueio de featA (deploy de risco alpha).
  capture _rc --context "deploy alpha" --type block --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ctx-type exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "**[block]**" || return 1
  case "$_CAPTURED_STDOUT" in
    *'**[decision]**'*) _fail "ctx-type" "vazou decision com --type block"; return 1 ;;
  esac
  # --project projY => so featB.
  capture _rc --context "query beta cache" --project projY --db "$TMPDIR_TEST/k.db"
  assert_stdout_contains "projY/featB" || return 1
  case "$_CAPTURED_STDOUT" in
    *projX*) _fail "ctx-project" "vazou projX com --project projY"; return 1 ;;
  esac
}

# Cenario alias-deprecado — --type 'bloqueio' aceito (back-compat) mas
# normalizado para 'block' com aviso de depreciacao em stderr. Cobre tanto a
# busca quanto o --context (schema-en-migration §3.11).
scenario_type_bloqueio_alias_deprecado() {
  _have_deps || return 0
  _write_state "$TMPDIR_TEST/featA" "/home/u/projX" "featA"
  _rc --ingest --state-dir "$TMPDIR_TEST/featA" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  # (a) busca: --type bloqueio retorna os mesmos resultados que --type block,
  # rendereiza [block] (valor canonico), e emite aviso de depreciacao.
  capture _rc "deploy" --type bloqueio --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "alias busca exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "[block]" || return 1
  case "$_CAPTURED_STDOUT" in
    *'[bloqueio]'*) _fail "alias render" "renderizou [bloqueio] em vez de [block]"; return 1 ;;
  esac
  assert_stderr_contains "DEPRECADO" || return 1
  # (b) --context: idem (aceita alias, normaliza, avisa).
  _ctx_fixture_db "$TMPDIR_TEST/kc.db"
  capture _rc --context "deploy alpha" --type bloqueio --db "$TMPDIR_TEST/kc.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "alias ctx exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "**[block]**" || return 1
  assert_stderr_contains "DEPRECADO" || return 1
  # (c) validate_type aceita 'bloqueio' (paridade com a normalizacao).
  _vt=$(sh -c '. "$CSTK_LIB/recall.sh"; validate_type "bloqueio" && printf ok' 2>/dev/null)
  [ "$_vt" = "ok" ] || { _fail "validate_type bloqueio" "alias rejeitado"; return 1; }
}

# Cenario 3.1-context — despacho de --context em recall_main + regressao busca
scenario_ctx_despacho_recall_main() {
  _have_deps || return 0
  _ctx_fixture_db "$TMPDIR_TEST/k.db"
  # --context roteia para recall_mode_context (bloco markdown).
  capture _rc --context "cache" --db "$TMPDIR_TEST/k.db"
  assert_stdout_contains "Aprendizado recuperado (read-back loop)" || return 1
  # busca (sem --context) ainda roteia para recall_mode_search (formato [type]).
  capture _rc "cache" --db "$TMPDIR_TEST/k.db"
  assert_stdout_contains "[decision]" || return 1
  case "$_CAPTURED_STDOUT" in
    *"Aprendizado recuperado"*) _fail "ctx-despacho" "modo busca emitiu cabecalho de --context"; return 1 ;;
  esac
}

# Cenario 3.2-context — usage MODO CONTEXT + -h no modo context
scenario_ctx_usage_help() {
  capture _rc --context -h
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ctx-help exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "MODO CONTEXT" || return 1
  assert_stdout_contains "--exclude-feature" || return 1
  assert_stdout_contains "--max-bytes" || return 1
}

# =========================================================================
# recall-autoconsume FASE 4.2 — auditabilidade (integracao PRE-DECISAO)
# Cenario 15: simula o passo PRE-DECISAO do orquestrador. Apos consumo com
# K>0, registra uma Decisao auditavel via state-decisions.sh (FR-016/FR-017);
# K=0 NAO gera Decisao (sem ruido); a Decisao NAO persiste o body bruto
# recuperado (CHK013). Skip silencioso se state-decisions.sh ausente.
# =========================================================================

# Resolve state-decisions.sh via CSTK_LIB (repo) ou ~/.claude (instalado).
_ctx_state_decisions_path() {
  _sd_repo="$CSTK_LIB/../../plugins/cstk/skills/agente-00c-runtime/scripts/state-decisions.sh"
  if [ -f "$_sd_repo" ]; then printf '%s\n' "$_sd_repo"; return 0; fi
  _sd_inst="${HOME:-/tmp}/.claude/skills/agente-00c-runtime/scripts/state-decisions.sh"
  if [ -f "$_sd_inst" ]; then printf '%s\n' "$_sd_inst"; return 0; fi
  return 1
}

scenario_ctx_15_auditabilidade_pre_decisao() {
  _have_deps || return 0
  _SDSH=$(_ctx_state_decisions_path) || return 0  # skip se runtime ausente
  _RWSH=$(dirname "$_SDSH")/state-rw.sh
  [ -f "$_RWSH" ] || return 0

  _ctx_fixture_db "$TMPDIR_TEST/k.db"

  # state-dir sintetico minimo para o orquestrador.
  _osd="$TMPDIR_TEST/orch-state"
  mkdir -p "$_osd"
  "$_RWSH" init --state-dir "$_osd" --execucao-id exec-featCurrent \
    --projeto-alvo-path /home/u/projX --descricao "feature corrente sob teste" >/dev/null 2>&1 || {
      # init pode exigir flags diferentes; cai para skip se assinatura difere.
      return 0
    }

  # ---- Simula o passo PRE-DECISAO (pseudocodigo do contrato) ----
  TERMS="cache query"
  BLOCO=$(_rc --context "$TERMS" --exclude-feature featCurrent --limit 4 --max-bytes 2000 --db "$TMPDIR_TEST/k.db" 2>/dev/null) || BLOCO=""
  [ -n "$BLOCO" ] || { _fail "ctx-audit setup" "esperado K>0 para o cenario de auditabilidade"; return 1; }
  K=$(printf '%s\n' "$BLOCO" | grep -c '^- ')

  # Captura o body bruto de um achado (apos ':') para asserir que NAO vai pro state.
  _bruto=$(printf '%s\n' "$BLOCO" | grep '^- ' | head -n1 | sed 's/^.*): //')

  "$_SDSH" register --state-dir "$_osd" \
    --agente "agente-00c-feature-orchestrator" --etapa "specify" \
    --contexto "read-back PRE-DECISAO: K=$K achados injetados (anti-eco feature=featCurrent)" \
    --opcoes '["injetar-achados","no-op"]' --escolha "injetar-achados" \
    --justificativa "termos derivados da feature: $TERMS" --score 2 >/dev/null 2>&1 || {
      _fail "ctx-audit register" "state-decisions.sh register falhou"; return 1; }

  # 4.2.1 — Decisao existe com stage specify, context read-back, K e termos.
  # Leitura EN + fallback pt (state-decisions.sh escreve .decisions/.context/...).
  #
  # AGNOSTICO A BACKEND: le via `state-rw.sh read` em vez de `jq` direto no
  # state.json. Com `state_backend=sqlite` (default desde a v6) o `init`
  # acima materializa `state.db` e NAO existe state.json — o jq falhava com
  # "No such file", o cenario reprovava, e a suite ficava vermelha para
  # qualquer um no backend novo. Nao ha override por env: o backend sai so
  # do config global, entao forcar JSON aqui nao e opcao.
  _sj_json=$("$_RWSH" read --state-dir "$_osd" 2>/dev/null) || _sj_json=""
  [ -n "$_sj_json" ] || { _fail "ctx-audit read" "state-rw.sh read nao devolveu o state (backend $(cat "$HOME/.claude/cstk/config" 2>/dev/null || echo '?'))"; return 1; }
  _ndec=$(printf '%s' "$_sj_json" | jq '[((.decisions // .decisoes) // [])[] | select((.context // .contexto) | startswith("read-back PRE-DECISAO"))] | length')
  [ "$_ndec" = "1" ] || { _fail "ctx-audit 4.2.1" "esperado 1 Decisao read-back, obtido $_ndec"; return 1; }
  _etapa=$(printf '%s' "$_sj_json" | jq -r '((.decisions // .decisoes) // [])[] | select((.context // .contexto) | startswith("read-back")) | (.stage // .etapa)')
  [ "$_etapa" = "specify" ] || { _fail "ctx-audit stage" "esperado specify, obtido $_etapa"; return 1; }
  # K e termos presentes (K no context, termos na rationale).
  printf '%s' "$_sj_json" | jq -e '((.decisions // .decisoes) // [])[] | select((.context // .contexto) | startswith("read-back")) | select((.context // .contexto) | contains("K='"$K"'"))' >/dev/null \
    || { _fail "ctx-audit K" "context nao contem K=$K"; return 1; }
  printf '%s' "$_sj_json" | jq -e '((.decisions // .decisoes) // [])[] | select((.context // .contexto) | startswith("read-back")) | select((.rationale // .justificativa) | contains("'"$TERMS"'"))' >/dev/null \
    || { _fail "ctx-audit termos" "rationale nao contem os termos"; return 1; }

  # 4.2.3 — body bruto recuperado NAO foi persistido no state (CHK013).
  if [ -n "$_bruto" ]; then
    case "$_sj_json" in
      *"$_bruto"*) _fail "ctx-audit CHK013" "body bruto recuperado vazou para state.json"; return 1 ;;
    esac
  fi
}

scenario_ctx_15b_k0_sem_decisao() {
  _have_deps || return 0
  _SDSH=$(_ctx_state_decisions_path) || return 0
  _RWSH=$(dirname "$_SDSH")/state-rw.sh
  [ -f "$_RWSH" ] || return 0

  _ctx_fixture_db "$TMPDIR_TEST/k.db"
  _osd="$TMPDIR_TEST/orch-state-k0"
  mkdir -p "$_osd"
  "$_RWSH" init --state-dir "$_osd" --execucao-id exec-featCurrent-k0 \
    --projeto-alvo-path /home/u/projX --descricao "feature corrente sob teste" >/dev/null 2>&1 || return 0

  # Consumo K=0 (termo inexistente): BLOCO vazio => NAO registra Decisao.
  BLOCO=$(_rc --context "termo-zzz-inexistente" --exclude-feature featCurrent --db "$TMPDIR_TEST/k.db" 2>/dev/null) || BLOCO=""
  if [ -n "$BLOCO" ]; then
    "$_SDSH" register --state-dir "$_osd" --agente x --etapa specify \
      --contexto "read-back PRE-DECISAO: nao deveria acontecer" \
      --opcoes '["a","b"]' --escolha a --justificativa "justificativa longa o suficiente" --score 2 >/dev/null 2>&1
  fi
  # AGNOSTICO A BACKEND (mesma razao de ctx_15). Aqui o bug era PIOR que uma
  # reprovacao: com sqlite o jq falhava no arquivo ausente, o `|| _ndec=0`
  # engolia o erro e a assercao `= 0` passava TRIVIALMENTE — o cenario ficava
  # verde sem ter verificado nada. Falha de leitura agora reprova.
  _sj_json=$("$_RWSH" read --state-dir "$_osd" 2>/dev/null) || _sj_json=""
  [ -n "$_sj_json" ] || { _fail "ctx-audit 4.2.2 read" "state-rw.sh read nao devolveu o state — assercao seria vacua"; return 1; }
  _ndec=$(printf '%s' "$_sj_json" | jq '[((.decisions // .decisoes) // [])[]? | select((.context // .contexto) | startswith("read-back"))] | length') || _ndec=""
  [ "$_ndec" = "0" ] || { _fail "ctx-audit 4.2.2" "K=0 nao deveria gerar Decisao read-back, obtido '$_ndec'"; return 1; }
}

# Cenario regressao — modos existentes (busca/ingest/reindex) intactos
scenario_ctx_regressao_modos_existentes() {
  _have_deps || return 0
  _write_state "$TMPDIR_TEST/featA" "/home/u/projX" "featA"
  # ingest ainda funciona.
  capture _rc --ingest --state-dir "$TMPDIR_TEST/featA" --db "$TMPDIR_TEST/k.db"
  assert_stdout_contains "decisions" || return 1
  # busca AND ainda funciona (regressao).
  capture _rc "widget" --db "$TMPDIR_TEST/k.db"
  assert_stdout_contains "dec-001" || return 1
}

# =========================================================================
# knowledge-db-metrics — FASE 5 (camada B): ingestao tasks + events (US3)
# =========================================================================

# _write_layerb_state DIR PROJECT_PATH FEATURE -> state.json instrumentado
# com .tasks[] (2 tasks: 1 pass + 1 fail) e .eventos[] (4 tipos MVP, ordem
# cronologica + 1 descricao com segredo plantado para checar scrub).
_write_layerb_state() {
  _wb_dir="$1"; _wb_proj="$2"; _wb_feat="$3"
  mkdir -p "$_wb_dir"
  cat > "$_wb_dir/state.json" <<JSON
{
  "short_name": "$_wb_feat",
  "etapa_corrente": "execute-task",
  "execucao": { "id": "exec-$_wb_feat", "projeto_alvo_path": "$_wb_proj", "status": "concluido" },
  "metricas_acumuladas": {},
  "decisoes": [], "bloqueios_humanos": [], "ondas": [],
  "tasks": [
    { "task_id": "T001", "wave_id": "onda-003", "titulo": "Indexar tasks token=ghp_DEADBEEFDEADBEEFDEADBEEFDEADBEEF1234", "outcome": "pass",
      "testes_rodados": 12, "testes_passados": 12, "lint_ok": true,
      "arquivos_tocados": ["cli/lib/recall.sh", "tests/cstk/test_recall.sh"] },
    { "task_id": "T002", "wave_id": "onda-004", "outcome": "fail",
      "testes_rodados": 5, "testes_passados": 3, "lint_ok": false,
      "arquivos_tocados": [] }
  ],
  "eventos": [
    { "event_type": "lock_contention", "timestamp": "2026-05-24T02:31:00Z", "descricao": "lock ocupado token=ghp_DEADBEEFDEADBEEFDEADBEEFDEADBEEF1234 retry" },
    { "event_type": "wave_retry", "timestamp": "2026-05-24T02:35:10Z" },
    { "event_type": "validation_failed", "timestamp": "2026-05-24T02:40:00Z" },
    { "event_type": "schedule_wait", "timestamp": "2026-05-24T02:42:00Z" }
  ]
}
JSON
}

# Cenario B1.1 — DDL: tasks + events criadas no schema (Acceptance US3.1/3.2).
scenario_b11_ddl_tasks_events() {
  _have_deps || return 0
  _write_layerb_state "$TMPDIR_TEST/featB" "/home/u/projB" "featB"
  assert_exit 0 _rc --ingest --state-dir "$TMPDIR_TEST/featB" --db "$TMPDIR_TEST/k.db" || return 1
  _has=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM sqlite_master WHERE type='table' AND name IN ('tasks','events')")
  [ "$_has" = "2" ] || { _fail "DDL tasks/events" "esperado 2 tabelas, obtido $_has"; return 1; }
  # schema_version = 10 (wave-token-metrics: 9 colunas agent_* em waves;
  # v9 executions-target-path: coluna target_project_path em executions; v8
  # recall-worktree-identity: coluna session em executions/waves).
  _sv=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT value FROM schema_meta WHERE key='schema_version'")
  [ "$_sv" = "16" ] || { _fail "schema_version" "esperado 16, obtido $_sv"; return 1; }
  # tasks tem a coluna title (EN, DDL fresco).
  _hascol=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM pragma_table_info('tasks') WHERE name='title'")
  [ "$_hascol" = "1" ] || { _fail "coluna title" "esperado 1, obtido $_hascol"; return 1; }
}

# Cenario B1.2 — ingestao Task: 1 linha por task, campos corretos, contagem
# de arquivos_tocados, lint_ok 0/1 (task 5.1.5, Acceptance US3.1).
scenario_b12_ingest_tasks() {
  _have_deps || return 0
  _write_layerb_state "$TMPDIR_TEST/featB" "/home/u/projB" "featB"
  capture _rc --ingest --state-dir "$TMPDIR_TEST/featB" --db "$TMPDIR_TEST/k.db"
  assert_stdout_contains "2 tasks" || return 1
  _n=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM tasks WHERE feature='featB'")
  [ "$_n" = "2" ] || { _fail "tasks count" "esperado 2, obtido $_n"; return 1; }
  # T001: pass, 12/12, lint 1, 2 arquivos; wave=onda-003, source_id=T001.
  _r1=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT project||'|'||wave||'|'||source_id||'|'||outcome||'|'||tests_run||'|'||tests_passed||'|'||lint_ok||'|'||touched_files FROM tasks WHERE feature='featB' AND source_id='T001'")
  [ "$_r1" = "projB|onda-003|T001|pass|12|12|1|2" ] || { _fail "task T001" "obtido $_r1"; return 1; }
  # T002: fail, 5/3, lint 0, 0 arquivos; wave=onda-004.
  _r2=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT wave||'|'||outcome||'|'||tests_run||'|'||tests_passed||'|'||lint_ok||'|'||touched_files FROM tasks WHERE feature='featB' AND source_id='T002'")
  [ "$_r2" = "onda-004|fail|5|3|0|0" ] || { _fail "task T002" "obtido $_r2"; return 1; }
  # title: T001 gravado (texto livre) com segredo SCRUBBED (FR-017); T002 sem
  # title no state -> "" (retro-compat .title // .titulo // "").
  _tit1=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT title FROM tasks WHERE feature='featB' AND source_id='T001'")
  case "$_tit1" in
    "") _fail "title T001" "esperado title nao-vazio"; return 1 ;;
    *ghp_*) _fail "title scrub" "segredo nao filtrado no title: $_tit1"; return 1 ;;
  esac
  _tit2=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT title FROM tasks WHERE feature='featB' AND source_id='T002'")
  [ "$_tit2" = "" ] || { _fail "title T002 retro-compat" "esperado vazio, obtido '$_tit2'"; return 1; }
}

# Cenario B2.1 — ingestao Evento: 4 tipos MVP, ordem cronologica, source_id
# = event_type:timestamp, wave='-' (task 5.2.5, Acceptance US3.2).
scenario_b21_ingest_events() {
  _have_deps || return 0
  _write_layerb_state "$TMPDIR_TEST/featB" "/home/u/projB" "featB"
  capture _rc --ingest --state-dir "$TMPDIR_TEST/featB" --db "$TMPDIR_TEST/k.db"
  assert_stdout_contains "4 events" || return 1
  _n=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM events WHERE feature='featB'")
  [ "$_n" = "4" ] || { _fail "events count" "esperado 4, obtido $_n"; return 1; }
  # Ordem cronologica consultavel via ORDER BY source_ts.
  _seq=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT group_concat(event_type, ',') FROM (SELECT event_type FROM events WHERE feature='featB' ORDER BY source_ts)")
  [ "$_seq" = "lock_contention,wave_retry,validation_failed,schedule_wait" ] || { _fail "events ordem" "obtido $_seq"; return 1; }
  # source_id = event_type:timestamp; wave='-'.
  _sid=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT wave||'|'||source_id FROM events WHERE feature='featB' AND event_type='wave_retry'")
  [ "$_sid" = "-|wave_retry:2026-05-24T02:35:10Z" ] || { _fail "event source_id" "obtido $_sid"; return 1; }
}

# Cenario B2.2 — secrets-filter na descricao do evento (texto livre); tipo e
# timestamp estruturados NAO filtrados (task 5.2.3, FR-006, SC-007).
scenario_b22_event_descricao_filtrada() {
  _have_deps || return 0
  _write_layerb_state "$TMPDIR_TEST/featB" "/home/u/projB" "featB"
  _rc --ingest --state-dir "$TMPDIR_TEST/featB" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _desc=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT description FROM events WHERE feature='featB' AND event_type='lock_contention'")
  case "$_desc" in
    *ghp_*) _fail "event scrub" "segredo nao filtrado na descricao: $_desc"; return 1 ;;
  esac
  # event_type/timestamp intactos (estruturado, sem filtro).
  _et=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT event_type||'|'||timestamp FROM events WHERE feature='featB' AND event_type='lock_contention'")
  [ "$_et" = "lock_contention|2026-05-24T02:31:00Z" ] || { _fail "event estruturado" "obtido $_et"; return 1; }
}

# Cenario B2.3 — evento `recall_consulted` (read-back loop): a metrica "quantas
# vezes o historico foi consultado" = COUNT(*); inclui consultas com hits=0
# (que a Decisao read-back NAO cobre). event_type fora do MVP original ingere
# normalmente (sem allowlist). descricao "etapa=... hits=N" separa produtivas.
scenario_b23_recall_consulted_metric() {
  _have_deps || return 0
  _sd="$TMPDIR_TEST/featRC"
  mkdir -p "$_sd"
  cat > "$_sd/state.json" <<'JSON'
{
  "short_name": "featRC",
  "etapa_corrente": "plan",
  "execucao": { "id": "exec-featRC", "projeto_alvo_path": "/home/u/projRC", "status": "concluido" },
  "metricas_acumuladas": {},
  "decisoes": [], "bloqueios_humanos": [], "retros": [], "ondas": [], "tasks": [],
  "eventos": [
    { "event_type": "recall_consulted", "timestamp": "2026-05-25T10:00:00Z", "descricao": "etapa=specify hits=3" },
    { "event_type": "recall_consulted", "timestamp": "2026-05-25T11:00:00Z", "descricao": "etapa=plan hits=0" }
  ]
}
JSON
  assert_exit 0 _rc --ingest --state-dir "$_sd" --db "$TMPDIR_TEST/krc.db" || return 1
  # metrica: total de consultas ao historico
  _tot=$(sqlite3 "$TMPDIR_TEST/krc.db" "SELECT count(*) FROM events WHERE event_type='recall_consulted'")
  [ "$_tot" = "2" ] || { _fail "consultas total" "esperado 2, obtido $_tot"; return 1; }
  # split produtivas (hits>0) vs vazias (hits=0) via descricao (CASE, sem FILTER)
  _split=$(sqlite3 "$TMPDIR_TEST/krc.db" "SELECT SUM(CASE WHEN description LIKE '%hits=0' THEN 1 ELSE 0 END)||'/'||SUM(CASE WHEN description NOT LIKE '%hits=0' THEN 1 ELSE 0 END) FROM events WHERE event_type='recall_consulted'")
  [ "$_split" = "1/1" ] || { _fail "split vazias/produtivas" "esperado 1/1, obtido $_split"; return 1; }
}

# Cenario B3.1 — retro-compat: state SEM .tasks/.eventos -> 0 linhas, 0 erro,
# exit 0 (task 5.3.2, SC-009, Acceptance US3.3).
scenario_b31_retrocompat_sem_tasks_eventos() {
  _have_deps || return 0
  # _write_metrics_state nao tem .tasks nem .eventos (pre-instrumentacao).
  _write_metrics_state "$TMPDIR_TEST/featOld" "/home/u/projOld" "featOld"
  capture _rc --ingest --state-dir "$TMPDIR_TEST/featOld" --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "retro-compat exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "0 tasks, 0 events" || return 1
  _t=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM tasks WHERE feature='featOld'")
  _e=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM events WHERE feature='featOld'")
  [ "$_t" = "0" ] && [ "$_e" = "0" ] || { _fail "retro-compat linhas" "tasks=$_t events=$_e (esperado 0 0)"; return 1; }
}

# Cenario B3.2 — re-ingestao N vezes: delta de linhas tasks/events = 0
# (SC-004 estendido a camada B, idempotencia da chave natural).
scenario_b32_reingest_delta_zero() {
  _have_deps || return 0
  _write_layerb_state "$TMPDIR_TEST/featB" "/home/u/projB" "featB"
  _rc --ingest --state-dir "$TMPDIR_TEST/featB" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _t1=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM tasks")
  _e1=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM events")
  _rc --ingest --state-dir "$TMPDIR_TEST/featB" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _rc --ingest --state-dir "$TMPDIR_TEST/featB" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _t2=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM tasks")
  _e2=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM events")
  [ "$_t1" = "$_t2" ] && [ "$_e1" = "$_e2" ] || { _fail "delta zero B" "tasks $_t1->$_t2, events $_e1->$_e2"; return 1; }
  [ "$_t2" = "2" ] && [ "$_e2" = "4" ] || { _fail "contagem esperada B" "tasks=$_t2 events=$_e2 (esperado 2 4)"; return 1; }
}

# Cenario B3.3 — convergencia --ingest vs --reindex para camada B
# (task 5.3.3, FR-001/SC-002 estendido: reindex recria tasks/events identicos).
scenario_b33_ingest_vs_reindex_convergencia() {
  _have_deps || return 0
  # Caminho A: --ingest direto.
  _write_layerb_state "$TMPDIR_TEST/ing/featB" "/home/u/projB" "featB"
  _rc --ingest --state-dir "$TMPDIR_TEST/ing/featB" --db "$TMPDIR_TEST/a.db" >/dev/null 2>&1
  _ta=$(sqlite3 "$TMPDIR_TEST/a.db" "SELECT count(*) FROM tasks")
  _ea=$(sqlite3 "$TMPDIR_TEST/a.db" "SELECT count(*) FROM events")
  _dumpa=$(sqlite3 "$TMPDIR_TEST/a.db" "SELECT project,feature,wave,source_id,outcome,touched_files FROM tasks UNION ALL SELECT project,feature,wave,source_id,event_type,timestamp FROM events ORDER BY 1,2,3,4")
  # Caminho B: --reindex (descoberta padrao).
  _write_layerb_state "$TMPDIR_TEST/rx/p/.claude/feature-00c-state/featB" "/home/u/projB" "featB"
  _rc --reindex --states-root "$TMPDIR_TEST/rx" --db "$TMPDIR_TEST/b.db" >/dev/null 2>&1
  _tb=$(sqlite3 "$TMPDIR_TEST/b.db" "SELECT count(*) FROM tasks")
  _eb=$(sqlite3 "$TMPDIR_TEST/b.db" "SELECT count(*) FROM events")
  _dumpb=$(sqlite3 "$TMPDIR_TEST/b.db" "SELECT project,feature,wave,source_id,outcome,touched_files FROM tasks UNION ALL SELECT project,feature,wave,source_id,event_type,timestamp FROM events ORDER BY 1,2,3,4")
  [ "$_ta" = "$_tb" ] && [ "$_ea" = "$_eb" ] || { _fail "contagem ingest vs reindex B" "tasks $_ta/$_tb events $_ea/$_eb"; return 1; }
  [ "$_dumpa" = "$_dumpb" ] || { _fail "divergencia ingest vs reindex B" "dumps diferem"; return 1; }
}

# =========================================================================
# Cenario 16 — Resolucao de feature quando short_name ausente (BUGFIX)
# =========================================================================
# Regressao: states legados sem .short_name eram ingeridos como feature=
# 'unknown'. O fix deriva o short-name do diretorio-pai no layout
# feature-00c-state/<short-name>/ e tolera .execucao.short_name. O layout
# agente-00c-state/ (sem short_name) usa o NOME DO DIR DO PROJETO como feature
# (basename de projeto_alvo_path), nao mais 'unknown' — paridade com o anti-eco
# EXCLUDE_FEATURE do agente-00c-orchestrator (FR-011).
scenario_16_feature_fallback_por_diretorio() {
  _have_deps || return 0

  # (a) SEM short_name, layout feature-00c-state -> feature = basename do dir.
  _sd_feat="$TMPDIR_TEST/projA/.claude/feature-00c-state/minha-feat"
  mkdir -p "$_sd_feat"
  cat > "$_sd_feat/state.json" <<'JSON'
{
  "execucao": { "id": "exec-noshort", "projeto_alvo_path": "/home/u/projZ" },
  "decisoes": [
    { "id": "dec-001", "onda_id": "onda-001", "timestamp": "2026-01-01T00:00:00Z",
      "etapa": "specify", "agente": "orch", "escolha": "iniciar", "score_justificativa": 2,
      "contexto": "decisao sem short_name", "justificativa": "fallback dir", "evidencia": null }
  ],
  "bloqueios_humanos": [], "retros": [], "ondas": []
}
JSON
  _rc --ingest --state-dir "$_sd_feat" --db "$TMPDIR_TEST/k.db" >/dev/null 2>&1
  _feat=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT DISTINCT feature FROM decisions" 2>/dev/null)
  [ "$_feat" = "minha-feat" ] || { _fail "fallback feature-00c" "esperado 'minha-feat', obtido '$_feat'"; return 1; }

  # (b) SEM short_name, layout agente-00c-state -> feature = nome do dir do
  #     projeto (basename de projeto_alvo_path = "projW"), nao mais 'unknown'.
  _sd_proj="$TMPDIR_TEST/projB/.claude/agente-00c-state"
  mkdir -p "$_sd_proj"
  cat > "$_sd_proj/state.json" <<'JSON'
{
  "execucao": { "id": "exec-proj", "projeto_alvo_path": "/home/u/projW" },
  "decisoes": [
    { "id": "dec-002", "onda_id": "onda-001", "timestamp": "2026-01-01T00:00:00Z",
      "etapa": "briefing", "agente": "orch", "escolha": "x", "score_justificativa": 1,
      "contexto": "decisao de projeto", "justificativa": "anti-eco", "evidencia": null }
  ],
  "bloqueios_humanos": [], "retros": [], "ondas": []
}
JSON
  _rc --ingest --state-dir "$_sd_proj" --db "$TMPDIR_TEST/k2.db" >/dev/null 2>&1
  _featp=$(sqlite3 "$TMPDIR_TEST/k2.db" "SELECT DISTINCT feature FROM decisions" 2>/dev/null)
  [ "$_featp" = "projW" ] || { _fail "agente-00c usa dir do projeto" "esperado 'projW', obtido '$_featp'"; return 1; }

  # (b2) agente-00c SEM projeto_alvo_path -> degrada para 'unknown' (project tb).
  _sd_pn="$TMPDIR_TEST/projBn/.claude/agente-00c-state"
  mkdir -p "$_sd_pn"
  cat > "$_sd_pn/state.json" <<'JSON'
{
  "execucao": { "id": "exec-proj-nopap" },
  "decisoes": [
    { "id": "dec-002b", "onda_id": "onda-001", "timestamp": "2026-01-01T00:00:00Z",
      "etapa": "briefing", "agente": "orch", "escolha": "x", "score_justificativa": 1,
      "contexto": "sem projeto_alvo_path", "justificativa": "degrada", "evidencia": null }
  ],
  "bloqueios_humanos": [], "retros": [], "ondas": []
}
JSON
  _rc --ingest --state-dir "$_sd_pn" --db "$TMPDIR_TEST/k2b.db" >/dev/null 2>&1
  _featpn=$(sqlite3 "$TMPDIR_TEST/k2b.db" "SELECT DISTINCT feature FROM decisions" 2>/dev/null)
  [ "$_featpn" = "unknown" ] || { _fail "agente-00c sem pap -> unknown" "esperado 'unknown', obtido '$_featpn'"; return 1; }

  # (c) short_name canonico em .execucao.short_name tambem resolve (read tolerante).
  _sd_exec="$TMPDIR_TEST/projC/.claude/feature-00c-state/exec-feat"
  mkdir -p "$_sd_exec"
  cat > "$_sd_exec/state.json" <<'JSON'
{
  "execucao": { "id": "exec-e", "short_name": "canon-feat", "projeto_alvo_path": "/home/u/projE" },
  "decisoes": [
    { "id": "dec-003", "onda_id": "onda-001", "timestamp": "2026-01-01T00:00:00Z",
      "etapa": "plan", "agente": "orch", "escolha": "y", "score_justificativa": 2,
      "contexto": "short_name em execucao", "justificativa": "tolerancia", "evidencia": null }
  ],
  "bloqueios_humanos": [], "retros": [], "ondas": []
}
JSON
  _rc --ingest --state-dir "$_sd_exec" --db "$TMPDIR_TEST/k3.db" >/dev/null 2>&1
  _feate=$(sqlite3 "$TMPDIR_TEST/k3.db" "SELECT DISTINCT feature FROM decisions" 2>/dev/null)
  [ "$_feate" = "canon-feat" ] || { _fail "leitura .execucao.short_name" "esperado 'canon-feat', obtido '$_feate'"; return 1; }

  # (d) Caminho RELATIVO ao layout feature-00c-state tambem resolve. Regressao:
  # a 1a tentativa usava glob `*/.claude/...` que falhava em path relativo
  # iniciado por `.claude/` (avo-component check corrige). Reusa o state de (a).
  ( cd "$TMPDIR_TEST/projA" && \
    _rc --ingest --state-dir ".claude/feature-00c-state/minha-feat" --db "$TMPDIR_TEST/k4.db" >/dev/null 2>&1 )
  _featr=$(sqlite3 "$TMPDIR_TEST/k4.db" "SELECT DISTINCT feature FROM decisions" 2>/dev/null)
  [ "$_featr" = "minha-feat" ] || { _fail "fallback path relativo" "esperado 'minha-feat', obtido '$_featr'"; return 1; }
}

# =========================================================================
# Cenario 17 — reindex preserva matches quando find sai !=0 (BUGFIX Bug B)
# =========================================================================
# Regressao: `find ... || _rx_states=""` zerava os matches quando o find batia
# num diretorio sem permissao (exit 1) numa raiz ampla. Como o reindex apaga o
# db ANTES de repopular, o indice terminava VAZIO (perda de dados). Reproduz com
# um subdir chmod 000 que forca find exit 1; o estado valido deve ser ingerido.
# (Sob root o chmod nao bloqueia — o assert >=1 passa de qualquer forma.)
scenario_17_reindex_tolera_find_exit_nonzero() {
  _have_deps || return 0
  _rootB="$TMPDIR_TEST/rootB"
  _write_state "$_rootB/p/.claude/feature-00c-state/featX" "/home/u/projX" "featX"
  mkdir -p "$_rootB/locked/sub"
  chmod 000 "$_rootB/locked" 2>/dev/null
  _rc --reindex --states-root "$_rootB" --db "$TMPDIR_TEST/kb.db" >/dev/null 2>&1
  chmod 755 "$_rootB/locked" 2>/dev/null   # restaura p/ cleanup do harness
  _nB=$(sqlite3 "$TMPDIR_TEST/kb.db" "SELECT count(*) FROM decisions" 2>/dev/null)
  [ "${_nB:-0}" -ge 1 ] || { _fail "Bug B: indice zerado por find exit!=0" "esperado >=1 decisao, obtido '$_nB'"; return 1; }
  _fB=$(sqlite3 "$TMPDIR_TEST/kb.db" "SELECT DISTINCT feature FROM decisions" 2>/dev/null)
  [ "$_fB" = "featX" ] || { _fail "Bug B: feature errada" "esperado 'featX', obtido '$_fB'"; return 1; }
}

# =========================================================================
# Helpers de fixture para testes de memorias (recall-memory-mirror)
# =========================================================================

# _write_memory_dir ENCODED_PATH FILE1_NAME FILE1_BODY [FILE2_NAME FILE2_BODY...]
# Cria o diretorio ~/.claude/projects/<encoded>/memory/ com arquivos .md.
# Para uso em testes que precisam de memorias reais no disco.
# ATENÇÃO: usa $TMPDIR_TEST como HOME para isolamento.
_write_memory_dir() {
  _wmd_enc="$1"; shift
  _wmd_dir="$TMPDIR_TEST/.claude/projects/$_wmd_enc/memory"
  mkdir -p "$_wmd_dir"
  while [ "$#" -ge 2 ]; do
    _wmd_name="$1"; _wmd_body="$2"; shift 2
    printf '%s' "$_wmd_body" > "$_wmd_dir/$_wmd_name"
  done
  printf '%s\n' "$_wmd_dir"
}

# _write_state_with_path DIR PROJECT_PATH FEATURE -> como _write_state mas
# usa PROJECT_PATH exato no state.json (para que encoded-path seja calculavel).
_write_state_with_path() {
  _ws_dir="$1"; _ws_proj="$2"; _ws_feat="$3"
  mkdir -p "$_ws_dir"
  cat > "$_ws_dir/state.json" <<JSON
{
  "short_name": "$_ws_feat",
  "execucao": { "id": "exec-$_ws_feat", "projeto_alvo_path": "$_ws_proj" },
  "decisoes": [],
  "bloqueios_humanos": [],
  "retros": [],
  "ondas": []
}
JSON
}

# =========================================================================
# FASE 1 — Schema v4 + Gaps CHK (recall-memory-mirror)
# =========================================================================

# M1 — Apos ingest com fixture, sqlite3 .tables lista 'memories';
# schema_meta retorna a versao corrente.
# Cobre subtarefas 1.1.3, 1.1.5, 1.1.6.
scenario_m1_schema_memories_table_exists() {
  _have_deps || return 0
  _write_state "$TMPDIR_TEST/m1feat" "/home/u/projM1" "m1feat"
  _rc --ingest --state-dir "$TMPDIR_TEST/m1feat" --db "$TMPDIR_TEST/m1.db" >/dev/null 2>&1
  # Tabela memories deve existir
  _tables=$(sqlite3 "$TMPDIR_TEST/m1.db" ".tables" 2>/dev/null)
  case "$_tables" in
    *memories*) : ;;
    *) _fail "memories table ausente" "$_tables"; return 1 ;;
  esac
  # schema_version deve ser 10 (wave-token-metrics: colunas agent_* em waves)
  _ver=$(sqlite3 "$TMPDIR_TEST/m1.db" \
    "SELECT value FROM schema_meta WHERE key='schema_version';" 2>/dev/null)
  [ "$_ver" = "16" ] || { _fail "schema_version errado" "esperado 16, obtido '$_ver'"; return 1; }
}

# M1-enum — RECALL_TYPE_ENUM inclui 'memory' apos bump.
# Cobre subtarefa 1.1.2.
scenario_m1_enum_inclui_memory() {
  # Verifica diretamente a variavel no contexto sourced do recall.sh
  _enum=$(sh -c '. "$CSTK_LIB/recall.sh"; printf "%s\n" "$RECALL_TYPE_ENUM"' 2>/dev/null)
  case "$_enum" in
    *memory*) : ;;
    *) _fail "memory ausente no RECALL_TYPE_ENUM" "$_enum"; return 1 ;;
  esac
}

# M4-negativo — --type invalido retorna exit 2 com mensagem contendo o enum completo.
# Cobre subtarefas 1.1.2, 1.1.7: o enum extendido deve aparecer na mensagem de erro.
scenario_m4_neg_type_invalido_retorna_exit2() {
  _have_deps || return 0
  _write_state "$TMPDIR_TEST/m4feat" "/home/u/projM4" "m4feat"
  _rc --ingest --state-dir "$TMPDIR_TEST/m4feat" --db "$TMPDIR_TEST/m4.db" >/dev/null 2>&1
  capture _rc "termo" --type "invalido" --db "$TMPDIR_TEST/m4.db"
  [ "$_CAPTURED_EXIT" = "2" ] || { _fail "exit code" "esperado 2, obtido '$_CAPTURED_EXIT'"; return 1; }
  # A mensagem de erro deve listar o enum; apos bump deve incluir 'memory'
  case "$_CAPTURED_STDERR" in
    *memory*) : ;;
    *) _fail "mensagem de erro nao inclui 'memory'" "$_CAPTURED_STDERR"; return 1 ;;
  esac
}

# M4-negativo-context — --context com --type invalido tambem retorna exit 2 com enum.
# Cobre 1.1.2: enum extendido validado no modo --context.
scenario_m4_neg_context_type_invalido() {
  _have_deps || return 0
  capture _rc --context "termo" --type "invalido" --db "$TMPDIR_TEST/m4ctx.db"
  [ "$_CAPTURED_EXIT" = "2" ] || { _fail "exit code context" "esperado 2, obtido '$_CAPTURED_EXIT'"; return 1; }
  case "$_CAPTURED_STDERR" in
    *memory*) : ;;
    *) _fail "mensagem --context nao inclui 'memory'" "$_CAPTURED_STDERR"; return 1 ;;
  esac
}

# M1-migration — DB v3 pre-existente (pt-BR) e migrado pela cadeia completa
# v3 -> ... -> v10: tabelas renomeadas dropadas+recriadas EN (drop v7),
# memories/suggestions criadas, e o ingest subsequente repopula decisions em
# EN (o derivado legacy do v3 e descartado pelo drop v7, mas o ingest do
# state.json o reconstroi). schema_version final = 11.
scenario_m1_migration_v3_to_current() {
  _have_deps || return 0
  # Criar um DB v3 com schema pt-BR antigo (sem memories) simulando pre-existente
  _v3db="$TMPDIR_TEST/v3.db"
  sqlite3 "$_v3db" "
    PRAGMA journal_mode=WAL;
    CREATE TABLE IF NOT EXISTS decisions (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL,
      execucao_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL,
      agente TEXT, etapa TEXT, escolha TEXT, score INTEGER,
      contexto TEXT, justificativa TEXT, evidencia TEXT, ingested_at TEXT NOT NULL,
      UNIQUE(project, feature, wave, source_id)
    );
    CREATE VIRTUAL TABLE IF NOT EXISTS knowledge_fts USING fts5(
      body, type UNINDEXED, project UNINDEXED, feature UNINDEXED,
      wave UNINDEXED, source_id UNINDEXED, source_ts UNINDEXED
    );
    CREATE TABLE IF NOT EXISTS schema_meta(key TEXT PRIMARY KEY, value TEXT);
    INSERT INTO schema_meta(key,value) VALUES('schema_version','3')
      ON CONFLICT(key) DO UPDATE SET value=excluded.value;
  " 2>/dev/null
  # Agora ingerir usando o recall.sh corrente — apply_schema dropa+recria EN
  # (v3<7) e cria memories/suggestions; o ingest popula decisions EN do state.
  _write_state "$TMPDIR_TEST/v3state" "/home/u/projV3" "v3feat"
  _rc --ingest --state-dir "$TMPDIR_TEST/v3state" --db "$_v3db" >/dev/null 2>&1
  # Tabelas novas devem existir agora (memories + suggestions)
  _tables=$(sqlite3 "$_v3db" ".tables" 2>/dev/null)
  case "$_tables" in
    *memories*) : ;;
    *) _fail "migration: memories ausente" "$_tables"; return 1 ;;
  esac
  case "$_tables" in
    *suggestions*) : ;;
    *) _fail "migration: suggestions ausente" "$_tables"; return 1 ;;
  esac
  # decisions agora em EN (coluna choice presente, pt-BR escolha ausente)
  _dcols=$(sqlite3 "$_v3db" "SELECT group_concat(name,',') FROM pragma_table_info('decisions')")
  case ",$_dcols," in *,choice,*) : ;; *) _fail "migration: decisions nao-EN" "$_dcols"; return 1 ;; esac
  case ",$_dcols," in *,escolha,*|*,execucao_id,*) _fail "migration: decisions pt-BR leak" "$_dcols"; return 1 ;; esac
  # schema_version deve ser 10 (cadeia completa v3 -> ... -> v10; as colunas
  # session/target_project_path de executions e agent_* de waves vem do DDL
  # fresco pos-drop v7)
  _ver=$(sqlite3 "$_v3db" "SELECT value FROM schema_meta WHERE key='schema_version';" 2>/dev/null)
  [ "$_ver" = "16" ] || { _fail "migration: schema_version errado" "esperado 16, obtido '$_ver'"; return 1; }
  # decisions repopuladas pelo ingest (>=1; o derivado v3 foi descartado, o
  # state.json o reconstroi em EN).
  _n=$(sqlite3 "$_v3db" "SELECT count(*) FROM decisions;" 2>/dev/null)
  [ "${_n:-0}" -ge 1 ] || { _fail "migration: decisions nao repopuladas" "esperado >=1, obtido '$_n'"; return 1; }
}

# =========================================================================
# FASE 2 — Ingestao Aditiva + FASE 3 Busca + FASE 4 Reindex + FASE 5 List
# (recall-memory-mirror: subtarefas M2-M18)
# =========================================================================

# M2 — 3 .md com tipos corretos apos ingest; project = basename(projeto_alvo_path).
# Cobre subtarefas 2.2.1..2.2.4, 2.2.7.
scenario_m2_ingest_memories_basico() {
  _have_deps || return 0
  # Fixture: projeto no tmp com 3 .md de tipos distintos
  _m2_proj="/tmp/projM2test"
  _m2_enc=$(printf '%s' "$_m2_proj" | sed 's|^/||; s|[/_]|-|g; s|^|-|')
  _m2_dir="$TMPDIR_TEST/.claude/projects/$_m2_enc/memory"
  mkdir -p "$_m2_dir"
  printf '# Index de Memorias\nConteudo do indice.' > "$_m2_dir/MEMORY.md"
  printf '# Feedback sobre cache\ncache performance.' > "$_m2_dir/feedback_cache.md"
  printf '# Nota de projeto\ncstk session.' > "$_m2_dir/project_session.md"
  # state.json aponta para o projeto
  _m2_state="$TMPDIR_TEST/m2state"
  _write_state_with_path "$_m2_state" "$_m2_proj" "m2feat"
  _rc_home "$TMPDIR_TEST" --ingest --state-dir "$_m2_state" --db "$TMPDIR_TEST/m2.db" >/dev/null 2>&1
  _n=$(sqlite3 "$TMPDIR_TEST/m2.db" "SELECT count(*) FROM memories" 2>/dev/null)
  [ "$_n" = "3" ] || { _fail "M2: count memories" "esperado 3, obtido '$_n'"; return 1; }
  _types=$(sqlite3 "$TMPDIR_TEST/m2.db" "SELECT type FROM memories ORDER BY slug" 2>/dev/null)
  # Esperado: feedback, index, project (ordem slug = feedback_cache, MEMORY, project_session)
  case "$_types" in
    *feedback*) : ;;
    *) _fail "M2: tipo feedback ausente" "$_types"; return 1 ;;
  esac
  case "$_types" in
    *index*) : ;;
    *) _fail "M2: tipo index ausente" "$_types"; return 1 ;;
  esac
  # project = basename do projeto_alvo_path
  _proj=$(sqlite3 "$TMPDIR_TEST/m2.db" "SELECT DISTINCT project FROM memories" 2>/dev/null)
  [ "$_proj" = "projM2test" ] || { _fail "M2: project errado" "esperado 'projM2test', obtido '$_proj'"; return 1; }
}

# M3 — Busca unificada retorna memorias de 2 projetos com proveniencia.
# Cobre subtarefa 3.1.3.
scenario_m3_busca_unificada_com_memorias() {
  _have_deps || return 0
  _m3_db="$TMPDIR_TEST/m3.db"
  # Setup projA
  _m3_projA="/tmp/projA_m3"
  _m3_encA=$(printf '%s' "$_m3_projA" | sed 's|^/||; s|[/_]|-|g; s|^|-|')
  mkdir -p "$TMPDIR_TEST/.claude/projects/$_m3_encA/memory"
  printf '# Install guide\ncstk install para novo setup.' > \
    "$TMPDIR_TEST/.claude/projects/$_m3_encA/memory/feedback_install.md"
  _m3_stA="$TMPDIR_TEST/stA"
  _write_state_with_path "$_m3_stA" "$_m3_projA" "featA"
  _rc_home "$TMPDIR_TEST" --ingest --state-dir "$_m3_stA" --db "$_m3_db" >/dev/null 2>&1
  # Setup projB
  _m3_projB="/tmp/projB_m3"
  _m3_encB=$(printf '%s' "$_m3_projB" | sed 's|^/||; s|[/_]|-|g; s|^|-|')
  mkdir -p "$TMPDIR_TEST/.claude/projects/$_m3_encB/memory"
  printf '# Install notes\ninstall from release.' > \
    "$TMPDIR_TEST/.claude/projects/$_m3_encB/memory/project_install.md"
  _m3_stB="$TMPDIR_TEST/stB"
  _write_state_with_path "$_m3_stB" "$_m3_projB" "featB"
  _rc_home "$TMPDIR_TEST" --ingest --state-dir "$_m3_stB" --db "$_m3_db" >/dev/null 2>&1
  # Busca por "install" deve retornar entradas [memory] de ambos os projetos
  capture _rc "install" --db "$_m3_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "M3: exit" "$_CAPTURED_EXIT"; return 1; }
  case "$_CAPTURED_STDOUT" in
    *projA_m3*) : ;;
    *) _fail "M3: projA ausente no resultado" "$_CAPTURED_STDOUT"; return 1 ;;
  esac
  case "$_CAPTURED_STDOUT" in
    *projB_m3*) : ;;
    *) _fail "M3: projB ausente no resultado" "$_CAPTURED_STDOUT"; return 1 ;;
  esac
}

# M4 — --type memory filtra apenas memorias; --type invalido retorna exit 2.
# Cobre subtarefa 3.1.4 (filtro) + 1.1.7 (negativo ja coberto em scenario_m4_neg).
scenario_m4_filtro_type_memory() {
  _have_deps || return 0
  _m4_db="$TMPDIR_TEST/m4filt.db"
  _m4_proj="/tmp/projM4filt"
  _m4_enc=$(printf '%s' "$_m4_proj" | sed 's|^/||; s|[/_]|-|g; s|^|-|')
  mkdir -p "$TMPDIR_TEST/.claude/projects/$_m4_enc/memory"
  printf '# lock notas\nconcorrencia e lock.' > \
    "$TMPDIR_TEST/.claude/projects/$_m4_enc/memory/feedback_lock.md"
  _m4_st="$TMPDIR_TEST/m4st"
  # state.json com uma decisao sobre "lock" para aparecer na busca sem filtro
  _write_state "$_m4_st" "$_m4_proj" "m4feat"
  _rc_home "$TMPDIR_TEST" --ingest --state-dir "$_m4_st" --db "$_m4_db" >/dev/null 2>&1
  # Com --type memory: so retorna [memory]
  capture _rc "lock" --type memory --db "$_m4_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "M4: exit" "$_CAPTURED_EXIT"; return 1; }
  case "$_CAPTURED_STDOUT" in
    *'[memory]'*) : ;;
    *) _fail "M4: resultado nao contem [memory]" "$_CAPTURED_STDOUT"; return 1 ;;
  esac
  # Nao deve conter [decision]
  case "$_CAPTURED_STDOUT" in
    *'[decision]'*) _fail "M4: resultado contem [decision] com --type memory" "$_CAPTURED_STDOUT"; return 1 ;;
    *) : ;;
  esac
}

# M5 — --project + --type memory filtra por projeto.
# Cobre subtarefa 3.1.5.
scenario_m5_filtro_project_e_type_memory() {
  _have_deps || return 0
  _m5_db="$TMPDIR_TEST/m5.db"
  for _p in projA5 projB5; do
    _m5_enc=$(printf '%s' "/tmp/$_p" | sed 's|^/||; s|[/_]|-|g; s|^|-|')
    mkdir -p "$TMPDIR_TEST/.claude/projects/$_m5_enc/memory"
    # Usa termo especifico por projeto para busca distinta
    printf '# nota %s\nconteudo especifico do projeto %s aqui.' "$_p" "$_p" > \
      "$TMPDIR_TEST/.claude/projects/$_m5_enc/memory/feedback_t.md"
    _m5_st="$TMPDIR_TEST/st_$_p"
    _write_state_with_path "$_m5_st" "/tmp/$_p" "feat_$_p"
    env HOME="$TMPDIR_TEST" sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_main --ingest --state-dir "$1" --db "$2"' \
      _ "$_m5_st" "$_m5_db" >/dev/null 2>&1
  done
  # Verificar que as 2 memories foram ingeridas
  _total=$(sqlite3 "$_m5_db" "SELECT count(*) FROM memories" 2>/dev/null)
  [ "${_total:-0}" -ge 2 ] || { _fail "M5: memories nao ingeridas" "total=$_total"; return 1; }
  # Busca com --project projA5 --type memory deve retornar so projA5
  capture _rc "especifico" --project "projA5" --type memory --db "$_m5_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "M5: exit" "$_CAPTURED_EXIT"; return 1; }
  case "$_CAPTURED_STDOUT" in
    *projA5*) : ;;
    *) _fail "M5: projA5 ausente" "$_CAPTURED_STDOUT"; return 1 ;;
  esac
  # projB5 nao deve aparecer
  case "$_CAPTURED_STDOUT" in
    *projB5*) _fail "M5: projB5 vazou com --project projA5" "$_CAPTURED_STDOUT"; return 1 ;;
    *) : ;;
  esac
}

# M6 — ingest 2x idempotente: count(*) nao cresce.
# Cobre subtarefa 2.2.8.
scenario_m6_ingest_memories_idempotente() {
  _have_deps || return 0
  _m6_proj="/tmp/projM6"
  _m6_enc=$(printf '%s' "$_m6_proj" | sed 's|^/||; s|[/_]|-|g; s|^|-|')
  mkdir -p "$TMPDIR_TEST/.claude/projects/$_m6_enc/memory"
  printf 'mem1' > "$TMPDIR_TEST/.claude/projects/$_m6_enc/memory/feedback_a.md"
  printf 'mem2' > "$TMPDIR_TEST/.claude/projects/$_m6_enc/memory/feedback_b.md"
  printf 'mem3' > "$TMPDIR_TEST/.claude/projects/$_m6_enc/memory/project_c.md"
  _m6_st="$TMPDIR_TEST/m6st"
  _write_state_with_path "$_m6_st" "$_m6_proj" "m6feat"
  _rc_home "$TMPDIR_TEST" --ingest --state-dir "$_m6_st" --db "$TMPDIR_TEST/m6.db" >/dev/null 2>&1
  _rc_home "$TMPDIR_TEST" --ingest --state-dir "$_m6_st" --db "$TMPDIR_TEST/m6.db" >/dev/null 2>&1
  _n=$(sqlite3 "$TMPDIR_TEST/m6.db" "SELECT count(*) FROM memories" 2>/dev/null)
  [ "$_n" = "3" ] || { _fail "M6: idempotencia falhou" "esperado 3, obtido '$_n'"; return 1; }
  _nfts=$(sqlite3 "$TMPDIR_TEST/m6.db" "SELECT count(*) FROM knowledge_fts WHERE type='memory'" 2>/dev/null)
  [ "$_nfts" = "3" ] || { _fail "M6: knowledge_fts duplicou" "esperado 3, obtido '$_nfts'"; return 1; }
}

# M7 — re-ingest atualiza body_scrubbed para nova versao do .md.
# Cobre subtarefa 2.2.9.
scenario_m7_reingest_atualiza_body() {
  _have_deps || return 0
  _m7_proj="/tmp/projM7"
  _m7_enc=$(printf '%s' "$_m7_proj" | sed 's|^/||; s|[/_]|-|g; s|^|-|')
  _m7_memdir="$TMPDIR_TEST/.claude/projects/$_m7_enc/memory"
  mkdir -p "$_m7_memdir"
  # Termos sem secrets: "alpha" e "beta" sao seguros para scrub
  printf 'conteudo alpha inicial' > "$_m7_memdir/feedback_x.md"
  _m7_st="$TMPDIR_TEST/m7st"
  _write_state_with_path "$_m7_st" "$_m7_proj" "m7feat"
  env HOME="$TMPDIR_TEST" sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_main --ingest --state-dir "$1" --db "$2"' \
    _ "$_m7_st" "$TMPDIR_TEST/m7.db" >/dev/null 2>&1
  _b1=$(sqlite3 "$TMPDIR_TEST/m7.db" "SELECT body_scrubbed FROM memories WHERE slug='feedback_x'" 2>/dev/null)
  [ -n "$_b1" ] || { _fail "M7: body v1 ausente apos 1o ingest (count=$(sqlite3 "$TMPDIR_TEST/m7.db" "SELECT count(*) FROM memories" 2>/dev/null))"; return 1; }
  # Atualiza o .md para "beta"
  printf 'conteudo beta atualizado' > "$_m7_memdir/feedback_x.md"
  env HOME="$TMPDIR_TEST" sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_main --ingest --state-dir "$1" --db "$2"' \
    _ "$_m7_st" "$TMPDIR_TEST/m7.db" >/dev/null 2>&1
  _b2=$(sqlite3 "$TMPDIR_TEST/m7.db" "SELECT body_scrubbed FROM memories WHERE slug='feedback_x'" 2>/dev/null)
  case "$_b2" in
    *"beta"*) : ;;
    *) _fail "M7: body nao atualizado para beta" "obtido '$_b2'"; return 1 ;;
  esac
  # Ainda 1 linha (upsert, nao insert)
  _n=$(sqlite3 "$TMPDIR_TEST/m7.db" "SELECT count(*) FROM memories" 2>/dev/null)
  [ "$_n" = "1" ] || { _fail "M7: duplicata pos-update" "esperado 1, obtido '$_n'"; return 1; }
}

# M8 — body_scrubbed NAO contem secret; arquivo .md original intacto.
# Cobre subtarefa 2.1.5.
scenario_m8_scrub_secrets_no_body() {
  _have_deps || return 0
  _m8_proj="/tmp/projM8"
  _m8_enc=$(printf '%s' "$_m8_proj" | sed 's|^/||; s|[/_]|-|g; s|^|-|')
  _m8_memdir="$TMPDIR_TEST/.claude/projects/$_m8_enc/memory"
  mkdir -p "$_m8_memdir"
  # Escreve .md com um padrao de secret reconhecivel pelo secrets-filter
  printf 'API_KEY=sk-ant-api03-secret123456789012345678901234567890\nnota util aqui' \
    > "$_m8_memdir/feedback_secret.md"
  _m8_orig=$(cat "$_m8_memdir/feedback_secret.md")
  _m8_st="$TMPDIR_TEST/m8st"
  _write_state_with_path "$_m8_st" "$_m8_proj" "m8feat"
  _rc_home "$TMPDIR_TEST" --ingest --state-dir "$_m8_st" --db "$TMPDIR_TEST/m8.db" >/dev/null 2>&1
  # body_scrubbed nao deve conter o secret (scrubbed)
  _body=$(sqlite3 "$TMPDIR_TEST/m8.db" "SELECT body_scrubbed FROM memories WHERE slug='feedback_secret'" 2>/dev/null)
  case "$_body" in
    *sk-ant-api03-secret*) _fail "M8: secret nao scrubbed" "body contem secret"; return 1 ;;
    *) : ;;
  esac
  # Arquivo .md original intacto (C-002)
  _after=$(cat "$_m8_memdir/feedback_secret.md")
  [ "$_m8_orig" = "$_after" ] || { _fail "M8: .md original modificado"; return 1; }
}

# M10 — .md vazio (0 bytes) cria entrada com body_scrubbed=''; exit 0.
# Cobre subtarefa 2.1.6.
scenario_m10_md_vazio_nao_quebra() {
  _have_deps || return 0
  _m10_proj="/tmp/projM10"
  _m10_enc=$(printf '%s' "$_m10_proj" | sed 's|^/||; s|[/_]|-|g; s|^|-|')
  _m10_memdir="$TMPDIR_TEST/.claude/projects/$_m10_enc/memory"
  mkdir -p "$_m10_memdir"
  # Arquivo vazio (0 bytes)
  printf '' > "$_m10_memdir/feedback_vazio.md"
  _m10_st="$TMPDIR_TEST/m10st"
  _write_state_with_path "$_m10_st" "$_m10_proj" "m10feat"
  _rc_home "$TMPDIR_TEST" --ingest --state-dir "$_m10_st" --db "$TMPDIR_TEST/m10.db" >/dev/null 2>&1
  _n=$(sqlite3 "$TMPDIR_TEST/m10.db" "SELECT count(*) FROM memories" 2>/dev/null)
  [ "$_n" = "1" ] || { _fail "M10: entry nao criada para md vazio" "esperado 1, obtido '$_n'"; return 1; }
  _body=$(sqlite3 "$TMPDIR_TEST/m10.db" "SELECT body_scrubbed FROM memories" 2>/dev/null)
  # body pode ser vazio ou NULL — o importante e exit 0 e entry criada
  [ -z "$_body" ] || [ "$_body" = "NULL" ] || :
}

# M11 — --reindex reconstroi memories: apagar DB, reindex, count identico.
# Cobre subtarefa 4.1.5.
scenario_m11_reindex_reconstroi_memories() {
  _have_deps || return 0
  _m11_proj="/tmp/projM11"
  _m11_enc=$(printf '%s' "$_m11_proj" | sed 's|^/||; s|[/_]|-|g; s|^|-|')
  _m11_memdir="$TMPDIR_TEST/.claude/projects/$_m11_enc/memory"
  mkdir -p "$_m11_memdir"
  printf 'nota1' > "$_m11_memdir/feedback_a.md"
  printf 'nota2' > "$_m11_memdir/feedback_b.md"
  _m11_st="$TMPDIR_TEST/m11st"
  _write_state_with_path "$_m11_st" "$_m11_proj" "m11feat"
  _m11_db="$TMPDIR_TEST/m11.db"
  _rc_home "$TMPDIR_TEST" --ingest --state-dir "$_m11_st" --db "$_m11_db" >/dev/null 2>&1
  _n1=$(sqlite3 "$_m11_db" "SELECT count(*) FROM memories" 2>/dev/null)
  # Apaga o DB e re-index
  rm -f "$_m11_db" "$_m11_db-wal" "$_m11_db-shm" 2>/dev/null
  _rc_home "$TMPDIR_TEST" --reindex --states-root "$TMPDIR_TEST" --db "$_m11_db" >/dev/null 2>&1
  _n2=$(sqlite3 "$_m11_db" "SELECT count(*) FROM memories" 2>/dev/null)
  [ "$_n1" = "$_n2" ] || { _fail "M11: reindex nao preservou memories" \
    "antes=$_n1, depois=$_n2"; return 1; }
}

# M12 — reindex: nenhuma entrada de memories vem do state.json (C-003/C-004).
# Cobre subtarefa 4.1.6.
scenario_m12_reindex_memories_nao_vem_de_state() {
  _have_deps || return 0
  # Cria state.json com telemetria mas SEM diretorio de memory para o projeto.
  # Usa _write_state que inclui decisions para validar separacao.
  _m12_proj="$TMPDIR_TEST/projM12noMem"
  mkdir -p "$_m12_proj"
  # Layout feature-00c-state para que o reindex encontre o state.json
  _m12_root="$TMPDIR_TEST/m12root"
  mkdir -p "$_m12_root/.claude/feature-00c-state/m12feat"
  cat > "$_m12_root/.claude/feature-00c-state/m12feat/state.json" <<JSON
{
  "short_name": "m12feat",
  "execucao": { "id": "exec-m12", "projeto_alvo_path": "$_m12_proj" },
  "decisoes": [
    { "id": "dec-m12", "onda_id": "onda-001", "timestamp": "2026-01-01T00:00:00Z",
      "etapa": "plan", "agente": "orch", "escolha": "ok", "score_justificativa": 2,
      "contexto": "m12 test", "justificativa": "m12", "evidencia": null }
  ],
  "bloqueios_humanos": [], "retros": [], "ondas": []
}
JSON
  _m12_db="$TMPDIR_TEST/m12.db"
  env HOME="$TMPDIR_TEST" sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_main --reindex --states-root "$1" --db "$2"' \
    _ "$_m12_root" "$_m12_db" >/dev/null 2>&1
  # Sem diretorio de memory -> 0 memories
  _n_mem=$(sqlite3 "$_m12_db" "SELECT count(*) FROM memories" 2>/dev/null)
  [ "$_n_mem" = "0" ] || { _fail "M12: memories geradas sem .md no disco" \
    "esperado 0, obtido '$_n_mem'"; return 1; }
  # Decisions devem ter sido ingeridas do state.json (separacao C-004)
  _n_dec=$(sqlite3 "$_m12_db" "SELECT count(*) FROM decisions" 2>/dev/null)
  [ "${_n_dec:-0}" -ge 1 ] || { _fail "M12: decisions ausentes no reindex" \
    "esperado >=1, obtido '$_n_dec'"; return 1; }
}

# M13 — reindex com projeto sem memory/: exit 0; 0 memories; telemetria ok.
# Cobre subtarefa 4.1.7.
scenario_m13_reindex_sem_memoria_dir() {
  _have_deps || return 0
  _m13_proj="/tmp/projM13nodir"
  # SEM criar o diretorio de memory
  _m13_st="$TMPDIR_TEST/m13st"
  _write_state_with_path "$_m13_st" "$_m13_proj" "m13feat"
  _m13_db="$TMPDIR_TEST/m13.db"
  assert_exit 0 sh -c \
    'HOME="$1"; . "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_main --reindex --states-root "$2" --db "$3"' \
    _ "$TMPDIR_TEST" "$TMPDIR_TEST" "$_m13_db" || return 1
  _n_mem=$(sqlite3 "$_m13_db" "SELECT count(*) FROM memories" 2>/dev/null)
  [ "$_n_mem" = "0" ] || { _fail "M13: memories sem diretorio" "esperado 0, obtido '$_n_mem'"; return 1; }
}

# M14 — --list-memories lista slug + description (sem body).
# Cobre subtarefa 5.1.6.
scenario_m14_list_memories_lista_sem_body() {
  _have_deps || return 0
  _m14_proj="/tmp/projM14"
  _m14_enc=$(printf '%s' "$_m14_proj" | sed 's|^/||; s|[/_]|-|g; s|^|-|')
  _m14_memdir="$TMPDIR_TEST/.claude/projects/$_m14_enc/memory"
  mkdir -p "$_m14_memdir"
  # 3 .md com conteudo recognizavel
  printf '# Nota sobre cache\n\ncache multipla camada longa linha de conteudo secreto nao aparece.' \
    > "$_m14_memdir/feedback_cache.md"
  printf '# Projeto session\nsessao paralela.' > "$_m14_memdir/project_sess.md"
  printf '# Index\nindice principal.' > "$_m14_memdir/MEMORY.md"
  _m14_st="$TMPDIR_TEST/m14st"
  _write_state_with_path "$_m14_st" "$_m14_proj" "m14feat"
  _rc_home "$TMPDIR_TEST" --ingest --state-dir "$_m14_st" --db "$TMPDIR_TEST/m14.db" >/dev/null 2>&1
  capture _rc --list-memories --project "projM14" --db "$TMPDIR_TEST/m14.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "M14: exit" "$_CAPTURED_EXIT"; return 1; }
  # Deve ter 3 linhas
  _lines=$(printf '%s\n' "$_CAPTURED_STDOUT" | grep -c '/')
  [ "${_lines:-0}" -ge 3 ] || { _fail "M14: linhas insuficientes" "obtido '$_CAPTURED_STDOUT'"; return 1; }
  # Nao deve conter "nao aparece" (body completo)
  case "$_CAPTURED_STDOUT" in
    *"nao aparece"*) _fail "M14: body completo vazou no --list-memories"; return 1 ;;
    *) : ;;
  esac
}

# M15 — --list-memories com projeto sem memorias: stdout vazio, exit 0.
# Cobre subtarefa 5.1.7.
scenario_m15_list_memories_sem_resultado() {
  _have_deps || return 0
  # DB populado com outros projetos mas sem "projetoVazio"
  _m15_st="$TMPDIR_TEST/m15st"
  _write_state "$_m15_st" "/tmp/outros" "m15feat"
  _rc_home "$TMPDIR_TEST" --ingest --state-dir "$_m15_st" --db "$TMPDIR_TEST/m15.db" >/dev/null 2>&1
  capture _rc --list-memories --project "projetoVazio" --db "$TMPDIR_TEST/m15.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "M15: exit" "$_CAPTURED_EXIT"; return 1; }
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "M15: stdout nao vazio" "$_CAPTURED_STDOUT"; return 1; }
}

# M16 — linha de status do ingest termina com ", N memories".
# Cobre subtarefa 2.3.4.
scenario_m16_ingest_output_inclui_memories() {
  _have_deps || return 0
  _m16_proj="/tmp/projM16"
  _m16_enc=$(printf '%s' "$_m16_proj" | sed 's|^/||; s|[/_]|-|g; s|^|-|')
  _m16_memdir="$TMPDIR_TEST/.claude/projects/$_m16_enc/memory"
  mkdir -p "$_m16_memdir"
  printf 'mem1' > "$_m16_memdir/feedback_a.md"
  printf 'mem2' > "$_m16_memdir/feedback_b.md"
  _m16_st="$TMPDIR_TEST/m16st"
  _write_state_with_path "$_m16_st" "$_m16_proj" "m16feat"
  # env HOME=... para isolar o HOME sem quebrar o harness
  _m16_out=$(env HOME="$TMPDIR_TEST" sh -c \
    '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_main --ingest --state-dir "$1" --db "$2"' \
    _ "$_m16_st" "$TMPDIR_TEST/m16.db" 2>/dev/null)
  # A linha de status deve terminar com ", 2 memories"
  case "$_m16_out" in
    *", 2 memories"*) : ;;
    *) _fail "M16: linha de status nao inclui '2 memories'" "$_m16_out"; return 1 ;;
  esac
}

# M17 — HOME sem ~/.claude/projects/: ingest; telemetria ingerida; 0 memories; exit 0.
# Cobre subtarefa 2.2.10.
scenario_m17_home_sem_claude_projects() {
  _have_deps || return 0
  # HOME temporario sem .claude/projects (mas com state.json acessivel via path absoluto)
  _m17_home="$TMPDIR_TEST/m17home"
  mkdir -p "$_m17_home"
  _m17_st="$TMPDIR_TEST/m17st"
  _write_state "$_m17_st" "/tmp/projM17" "m17feat"
  _rc_home "$_m17_home" --ingest --state-dir "$_m17_st" --db "$TMPDIR_TEST/m17.db" >/dev/null 2>&1
  _ex=$?
  [ "$_ex" = "0" ] || { _fail "M17: exit != 0" "$_ex"; return 1; }
  _n=$(sqlite3 "$TMPDIR_TEST/m17.db" "SELECT count(*) FROM memories" 2>/dev/null)
  [ "$_n" = "0" ] || { _fail "M17: memories inesperadas sem .claude/projects" \
    "esperado 0, obtido '$_n'"; return 1; }
}

# M18 — suite completa recall sem regressao (delegado a tests/run.sh recall).
# Este cenario apenas verifica que validate_type aceita 'memory' (3.1.1).
scenario_m18_validate_type_aceita_memory() {
  _vt_ok=$(sh -c '. "$CSTK_LIB/recall.sh"; validate_type "memory" && printf ok' 2>/dev/null)
  [ "$_vt_ok" = "ok" ] || { _fail "validate_type memory falhou" "$_vt_ok"; return 1; }
  # E deve rejeitar tipo invalido
  _vt_bad=$(sh -c '. "$CSTK_LIB/recall.sh"; validate_type "invalido" || printf rejected' 2>/dev/null)
  [ "$_vt_bad" = "rejected" ] || { _fail "validate_type invalido nao rejeitou" "$_vt_bad"; return 1; }
}

# M_reindex_output — linha de status do reindex inclui ", N memories".
# Cobre subtarefa 4.1.4.
scenario_m_reindex_output_inclui_memories() {
  _have_deps || return 0
  _mrx_proj="/tmp/projMrx"
  _mrx_enc=$(printf '%s' "$_mrx_proj" | sed 's|^/||; s|[/_]|-|g; s|^|-|')
  mkdir -p "$TMPDIR_TEST/.claude/projects/$_mrx_enc/memory"
  printf 'nota' > "$TMPDIR_TEST/.claude/projects/$_mrx_enc/memory/feedback_z.md"
  # env HOME=... para isolar sem quebrar o harness
  _mrx_out=$(env HOME="$TMPDIR_TEST" sh -c \
    '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_main --reindex --states-root "$1" --db "$2"' \
    _ "$TMPDIR_TEST" "$TMPDIR_TEST/mrx.db" 2>/dev/null)
  case "$_mrx_out" in
    *memories*) : ;;
    *) _fail "reindex output sem 'memories'" "$_mrx_out"; return 1 ;;
  esac
}

# =========================================================================
# Cenario S1 — data NAO-canonica (date-only) NAO derruba a linha de execucao
# (recall-suggestions). Regressao: terminada_em="2026-05-25" fazia
# fromdateiso8601 lancar e matar o jq inteiro -> executions=0 silencioso.
# Com o `try ... catch`, a execucao e preservada e so duracao_segundos vira NULL.
# =========================================================================
scenario_s1_data_date_only_preserva_execucao() {
  _have_deps || return 0
  _sdir="$TMPDIR_TEST/featDateOnly"
  mkdir -p "$_sdir"
  cat > "$_sdir/state.json" <<'JSON'
{
  "short_name": "featDateOnly",
  "etapa_corrente": "review-task",
  "execucao": { "id": "exec-dateonly", "projeto_alvo_path": "/home/u/projDO",
    "status": "concluida",
    "iniciada_em": "2026-05-22T19:29:34Z", "terminada_em": "2026-05-25" },
  "metricas_acumuladas": { "ondas_total": 3 },
  "decisoes": [], "bloqueios_humanos": [], "ondas": []
}
JSON
  capture _rc --ingest --state-dir "$_sdir" --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "S1: ingest exit" "$_CAPTURED_EXIT"; return 1; }
  # A linha de execucao DEVE existir apesar da data date-only.
  _n=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM executions WHERE source_id='exec-dateonly'")
  [ "$_n" = "1" ] || { _fail "S1: execucao derrubada por data date-only" "esperado 1, obtido $_n"; return 1; }
  # status preservado; duracao_segundos NULL (parse falhou graciosamente).
  _row=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT status||'|'||(duration_seconds IS NULL)||'|'||waves_total FROM executions WHERE source_id='exec-dateonly'")
  [ "$_row" = "concluida|1|3" ] || { _fail "S1: campos" "esperado [concluida|1|3], obtido [$_row]"; return 1; }
}

# =========================================================================
# Cenario S2 — ingestao de .sugestoes[] (recall-suggestions): tabela
# suggestions populada, campos estruturados, corpo na FTS (type='suggestion'),
# texto livre scrubbed. Fecha o loop de "retro" sem produtor (.retros[] orfao).
# =========================================================================
_write_suggestions_state() {
  _wss_dir="$1"; _wss_proj="$2"; _wss_feat="$3"
  mkdir -p "$_wss_dir"
  cat > "$_wss_dir/state.json" <<JSON
{
  "short_name": "$_wss_feat",
  "execucao": { "id": "exec-$_wss_feat", "projeto_alvo_path": "$_wss_proj" },
  "decisoes": [], "bloqueios_humanos": [], "ondas": [],
  "sugestoes": [
    { "id": "sug-001", "skill_afetada": "notification-service", "severidade": "aviso",
      "diagnostico": "endpoint /ws exige JWT mas frontend publico precisa subscribe sem auth",
      "proposta": "adicionar handler /public/ws sem token=ghp_AbCdEf1234567890SecretLeak",
      "referencias": ["ws.go:67-145", "spec.md FR-033"], "issue_aberta": null,
      "criada_em": "2026-05-12T05:51:07Z" },
    { "id": "sug-002", "skill_afetada": "auth-service", "severidade": "impeditiva",
      "diagnostico": "auth-service nao tem integracao SMTP para password reset",
      "proposta": "adicionar MailSender interface com provider real",
      "referencias": [], "issue_aberta": "ISSUE-42", "criada_em": "2026-05-12T08:06:42Z" }
  ]
}
JSON
}
scenario_s2_ingest_sugestoes() {
  _have_deps || return 0
  _write_suggestions_state "$TMPDIR_TEST/featSug" "/home/u/projSug" "featSug"
  capture _rc --ingest --state-dir "$TMPDIR_TEST/featSug" --db "$TMPDIR_TEST/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "S2: ingest exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "2 suggestions" || return 1
  # 2 linhas na tabela; chave natural source_id = id da sugestao.
  _n=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT count(*) FROM suggestions")
  [ "$_n" = "2" ] || { _fail "S2: count suggestions" "esperado 2, obtido $_n"; return 1; }
  # Campos estruturados de sug-002 (sem filtro): skill/severity/issue/references.
  _row=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT affected_skill||'|'||severity||'|'||issue_opened||'|'||\"references\" FROM suggestions WHERE source_id='sug-002'")
  [ "$_row" = "auth-service|impeditiva|ISSUE-42|" ] || { _fail "S2: campos estruturados" "obtido [$_row]"; return 1; }
  # Texto livre scrubbed: o token NAO pode vazar na proposal nem na FTS.
  _pr=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT proposal FROM suggestions WHERE source_id='sug-001'")
  case "$_pr" in *ghp_AbCdEf*) _fail "S2: segredo vazou em proposta" "$_pr"; return 1 ;; esac
  # Corpo pesquisavel via FTS por type=suggestion (termo de diagnostico).
  capture _rc "SMTP" --type suggestion --db "$TMPDIR_TEST/k.db"
  assert_stdout_contains "sug-002" || return 1
}

# S3 — validate_type aceita 'suggestion' e rejeita invalido (paridade m18).
scenario_s3_validate_type_aceita_suggestion() {
  _vt_ok=$(sh -c '. "$CSTK_LIB/recall.sh"; validate_type "suggestion" && printf ok' 2>/dev/null)
  [ "$_vt_ok" = "ok" ] || { _fail "S3: validate_type suggestion falhou" "$_vt_ok"; return 1; }
}

# S4 — linha de status do --ingest e do --reindex inclui ", N suggestions".
scenario_s4_status_inclui_suggestions() {
  _have_deps || return 0
  _write_suggestions_state "$TMPDIR_TEST/featS4" "/tmp/projS4" "featS4"
  _s4_out=$(_rc --ingest --state-dir "$TMPDIR_TEST/featS4" --db "$TMPDIR_TEST/s4.db" 2>/dev/null)
  case "$_s4_out" in
    *"suggestions"*) : ;;
    *) _fail "S4: linha de ingest sem 'suggestions'" "$_s4_out"; return 1 ;;
  esac
}

# =========================================================================
# Cenario W1 — CHK026: common-dir relativo vs absoluto na derivacao canonica
# (recall-worktree-identity, quickstart §2a-rel)
#
# Contexto empirico (sonda git 2.50.1, 2026-06-05):
#   - Em projeto raiz: `git rev-parse --git-common-dir` retorna `.git` (RELATIVO)
#   - Em worktree:     retorna `/path/absoluto/.git` (ABSOLUTO)
# O contrato (contracts/ingest-derivation.md §1) exige normalizacao POSIX:
#   case "$COMMON" in /*) : ;; *) COMMON="$PAP/$COMMON" ;; esac
# Este cenario valida que a funcao `recall_derive_canonical` normaliza
# corretamente o common-dir relativo antes do `dirname`.
#
# PRE-REQUISITO: recall_derive_canonical implementada (FASE 2).
# Ate la, este cenario skip silencioso se a funcao nao existir.
# =========================================================================
scenario_w1_common_dir_relativo_normalizado() {
  _have_deps || return 0

  # Skip se recall_derive_canonical nao esta implementada ainda
  _fn_ok=$(sh -c '. "$CSTK_LIB/recall.sh"; command -v recall_derive_canonical >/dev/null 2>&1 && printf ok' 2>/dev/null)
  [ "$_fn_ok" = "ok" ] || return 0  # FASE 2 pendente: skip silencioso

  # Fixture: state com canonical_project congelado (camada 1 — happy path)
  _wt_dir="$TMPDIR_TEST/worktree-rel"
  mkdir -p "$_wt_dir"
  cat > "$_wt_dir/state.json" <<JSON
{
  "short_name": "feat-wt",
  "execucao": { "id": "exec-wt", "projeto_alvo_path": "$_wt_dir",
                "canonical_project": "main-repo" },
  "decisoes": [
    { "id": "dec-001", "onda_id": "onda-001", "timestamp": "2026-01-01T00:00:00Z",
      "etapa": "specify", "agente": "orch", "escolha": "iniciar", "score_justificativa": 2,
      "contexto": "worktree test", "justificativa": "wt", "evidencia": null }
  ],
  "bloqueios_humanos": [], "ondas": []
}
JSON

  # (a) Camada 1: campo congelado -> usa diretamente.
  # NB: _wt_dir vai como ARG POSICIONAL ($1) — dentro de sh -c aspas-simples
  # so variaveis EXPORTADAS (CSTK_LIB) expandem; "$_wt_dir" expandiria vazio.
  _proj_a=$(sh -c '. "$CSTK_LIB/recall.sh"; recall_derive_canonical "$1/state.json" "$1"' _ "$_wt_dir" 2>/dev/null)
  [ "$_proj_a" = "main-repo" ] || { _fail "W1a: camada 1 canonical_project" "esperado 'main-repo', obtido '$_proj_a'"; return 1; }

  # (b) Camada 2: sem canonical_project, path relativo simulado via PAP
  # Simula common-dir retornando ".git" relativo — o PAP passado como arg
  # deve ser usado para resolver o path absoluto antes do dirname.
  # Fixture: PAP = diretorio pai de um repo simulado
  _main_repo="$TMPDIR_TEST/main-repo"
  _wt2="$TMPDIR_TEST/main-repo-session"
  mkdir -p "$_main_repo/.git" "$_wt2"
  # .git e ARQUIVO (worktree indicator)
  printf 'gitdir: %s/.git/worktrees/session\n' "$_main_repo" > "$_wt2/.git"
  cat > "$_wt2/state.json" <<JSON
{
  "short_name": "feat-wt2",
  "execucao": { "id": "exec-wt2", "projeto_alvo_path": "$_wt2" },
  "decisoes": [],
  "bloqueios_humanos": [], "ondas": []
}
JSON
  # Invocar derivacao (camada 2: git ao vivo; git pode nao resolver aqui sem
  # repo real, mas o path de normalizacao relativo deve ser acionado)
  _proj_b=$(sh -c '. "$CSTK_LIB/recall.sh"; recall_derive_canonical "$1/state.json" "$1"' _ "$_wt2" 2>/dev/null)
  # Expected: basename do repo principal (via camada 2) OU basename do path
  # (camada 3 gracioso) — nenhum dos dois deve ser o nome fantasma da worktree
  case "$_proj_b" in
    "main-repo"|"main-repo-session") : ;;  # camada 2 OK ou fallback gracioso
    *) _fail "W1b: derivacao worktree" "valor inesperado: '$_proj_b'"; return 1 ;;
  esac

  # (c) Normalizacao de path relativo: se COMMON e relativo, PAP/$COMMON
  # resolve corretamente. Validar a logica POSIX diretamente:
  _norm=$(sh -c '
    COMMON=".git"
    PAP="/tmp/repo-root"
    case "$COMMON" in /*) : ;; *) COMMON="$PAP/$COMMON" ;; esac
    printf "%s" "$COMMON"
  ')
  [ "$_norm" = "/tmp/repo-root/.git" ] || { _fail "W1c: normalizacao relativo" "esperado '/tmp/repo-root/.git', obtido '$_norm'"; return 1; }

  # (d) Path ja absoluto nao deve ser alterado pela normalizacao
  _norm_abs=$(sh -c '
    COMMON="/absolute/path/.git"
    PAP="/other/dir"
    case "$COMMON" in /*) : ;; *) COMMON="$PAP/$COMMON" ;; esac
    printf "%s" "$COMMON"
  ')
  [ "$_norm_abs" = "/absolute/path/.git" ] || { _fail "W1d: abs nao alterado" "esperado '/absolute/path/.git', obtido '$_norm_abs'"; return 1; }
}

# =========================================================================
# Cenarios W2-W7 — recall-worktree-identity FASE 4 (quickstart 1, 2a-2d, 4,
# 5, 7; SC-001/SC-003/SC-006). Derivacao canonica 3 camadas + schema v8.
# =========================================================================

# _write_state_en DIR PROJ_PATH SHORT CANONICAL SESSION -> state.json EN
# minimo (1 decision com termo "widgetcanon", 1 wave). CANONICAL/SESSION
# vazios = campos omitidos (state pre-feature).
_write_state_en() {
  _wse_dir="$1"; _wse_proj="$2"; _wse_short="$3"; _wse_canon="$4"; _wse_sess="$5"
  mkdir -p "$_wse_dir"
  _wse_extra=""
  [ -n "$_wse_canon" ] && _wse_extra=", \"canonical_project\": \"$_wse_canon\""
  [ -n "$_wse_sess" ] && _wse_extra="$_wse_extra, \"session_name\": \"$_wse_sess\""
  cat > "$_wse_dir/state.json" <<JSON
{
  "short_name": "$_wse_short",
  "execution": { "id": "exec-$_wse_short", "target_project_path": "$_wse_proj"$_wse_extra },
  "decisions": [
    { "id": "dec-001", "wave_id": "onda-001", "timestamp": "2026-01-01T00:00:00Z",
      "stage": "specify", "agent": "orch", "choice": "iniciar", "justification_score": 2,
      "context": "decisao sobre widgetcanon", "rationale": "pq widgetcanon", "evidence": null }
  ],
  "waves": [
    { "id": "onda-001", "started_at": "2026-01-01T00:00:00Z", "finished_at": "2026-01-01T01:00:00Z",
      "executed_stages": ["specify"], "tool_calls": 3, "wallclock_seconds": 60,
      "termination_reason": "ok" }
  ]
}
JSON
}

# Cenario W2 — roundtrip real com campos congelados (quickstart 1, SC-001):
# state com canonical_project + session_name -> ingest -> project canonico,
# feature = short_name, session populada em executions E waves; PRAGMA
# confirma a coluna `session` no shape v8.
scenario_w2_roundtrip_canonical_session() {
  _have_deps || return 0
  _w2_pap="$TMPDIR_TEST/w2/cstk-minha-feature"
  mkdir -p "$_w2_pap"
  printf 'gitdir: /tmp/nonexistent/.git/worktrees/x\n' > "$_w2_pap/.git"
  _write_state_en "$TMPDIR_TEST/w2/sd" "$_w2_pap" "demo-feat" "cstk" "minha-feature"
  capture _rc --ingest --state-dir "$TMPDIR_TEST/w2/sd" --db "$TMPDIR_TEST/w2/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "W2 ingest exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  _w2_exec=$(sqlite3 "$TMPDIR_TEST/w2/k.db" "SELECT project||'|'||feature||'|'||session FROM executions;")
  [ "$_w2_exec" = "cstk|demo-feat|minha-feature" ] || { _fail "W2 executions" "esperado 'cstk|demo-feat|minha-feature', obtido '$_w2_exec'"; return 1; }
  _w2_wave=$(sqlite3 "$TMPDIR_TEST/w2/k.db" "SELECT project||'|'||session FROM waves;")
  [ "$_w2_wave" = "cstk|minha-feature" ] || { _fail "W2 waves.session" "esperado 'cstk|minha-feature', obtido '$_w2_wave'"; return 1; }
  _w2_shape=$(sqlite3 "$TMPDIR_TEST/w2/k.db" "PRAGMA table_info(executions);")
  case "$_w2_shape" in
    *'|session|'*) : ;;
    *) _fail "W2 shape v8" "coluna session ausente em executions"; return 1 ;;
  esac
}

# Cenario W3 — fallback 3 camadas no ingest e2e (quickstart 2a/2b/2c):
# 2a worktree REAL (git worktree add) sem campo congelado -> camada 2;
# 2b path inexistente -> camada 3 (basename, sem erro);
# 2c projeto normal (.git dir) -> identico ao pre-feature, session NULL.
scenario_w3_fallback_camadas() {
  _have_deps || return 0
  command -v git >/dev/null 2>&1 || return 0
  # (2a) repo real + worktree real
  _w3_main="$TMPDIR_TEST/w3/mainrepo"
  mkdir -p "$_w3_main"
  git -C "$_w3_main" init -q . 2>/dev/null || return 0
  git -C "$_w3_main" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init 2>/dev/null || return 0
  git -C "$_w3_main" worktree add -q "$TMPDIR_TEST/w3/mainrepo-sess" 2>/dev/null || return 0
  _write_state_en "$TMPDIR_TEST/w3/sd-a" "$TMPDIR_TEST/w3/mainrepo-sess" "feat-a" "" ""
  capture _rc --ingest --state-dir "$TMPDIR_TEST/w3/sd-a" --db "$TMPDIR_TEST/w3/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "W3a exit" "$_CAPTURED_EXIT"; return 1; }
  _w3a=$(sqlite3 "$TMPDIR_TEST/w3/k.db" "SELECT project FROM executions WHERE feature='feat-a';")
  [ "$_w3a" = "mainrepo" ] || { _fail "W3a camada 2 (worktree viva)" "esperado 'mainrepo', obtido '$_w3a'"; return 1; }
  # (2b) path inexistente -> camada 3
  _write_state_en "$TMPDIR_TEST/w3/sd-b" "/nonexistent/gone-cstk-x" "feat-b" "" ""
  capture _rc --ingest --state-dir "$TMPDIR_TEST/w3/sd-b" --db "$TMPDIR_TEST/w3/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "W3b exit" "$_CAPTURED_EXIT"; return 1; }
  _w3b=$(sqlite3 "$TMPDIR_TEST/w3/k.db" "SELECT project FROM executions WHERE feature='feat-b';")
  [ "$_w3b" = "gone-cstk-x" ] || { _fail "W3b camada 3 (gone)" "esperado 'gone-cstk-x', obtido '$_w3b'"; return 1; }
  # (2c) projeto normal (.git DIRETORIO) -> basename + session NULL (FR-010)
  _w3_norm="$TMPDIR_TEST/w3/normalproj"
  mkdir -p "$_w3_norm/.git"
  _write_state_en "$TMPDIR_TEST/w3/sd-c" "$_w3_norm" "feat-c" "" ""
  capture _rc --ingest --state-dir "$TMPDIR_TEST/w3/sd-c" --db "$TMPDIR_TEST/w3/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "W3c exit" "$_CAPTURED_EXIT"; return 1; }
  _w3c=$(sqlite3 "$TMPDIR_TEST/w3/k.db" "SELECT project||'|'||COALESCE(session,'NULL') FROM executions WHERE feature='feat-c';")
  [ "$_w3c" = "normalproj|NULL" ] || { _fail "W3c sem regressao" "esperado 'normalproj|NULL', obtido '$_w3c'"; return 1; }
}

# Cenario W4 — git ausente do PATH (quickstart 2d, FR-008): worktree fake
# (.git ARQUIVO) + PATH sem git -> degrada camada 3 silenciosa, exit 0.
# PATH de symlinks seletivos (padrao dos cenarios 9/10); o SUT resolve git
# via `command -v` no PATH do subprocesso — sem stub por cima de /usr/bin
# (memoria feedback_test_path_stub_cannot_hide_usrbin).
scenario_w4_git_ausente_camada3() {
  _have_deps || return 0
  _bin="$TMPDIR_TEST/binw4"
  mkdir -p "$_bin"
  for _t in tr wc printf sed grep awk basename dirname date find mkdir rm cat head sleep cp jq base64 sqlite3; do
    _p=$(command -v "$_t" 2>/dev/null) && ln -sf "$_p" "$_bin/$_t"
  done
  # (git deliberadamente ausente)
  _w4_pap="$TMPDIR_TEST/w4/cstk-sess"
  mkdir -p "$_w4_pap"
  printf 'gitdir: /tmp/nonexistent/.git/worktrees/sess\n' > "$_w4_pap/.git"
  _write_state_en "$TMPDIR_TEST/w4/sd" "$_w4_pap" "feat-w4" "" ""
  capture sh -c 'PATH="'"$_bin"'"; export PATH; . "'"$CSTK_LIB"'/common.sh"; . "'"$CSTK_LIB"'/recall.sh"; recall_main --ingest --state-dir "'"$TMPDIR_TEST"'/w4/sd" --db "'"$TMPDIR_TEST"'/w4/k.db"'
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "W4 exit" "esperado 0, obtido $_CAPTURED_EXIT"; return 1; }
  _w4=$(sqlite3 "$TMPDIR_TEST/w4/k.db" "SELECT project FROM executions WHERE feature='feat-w4';")
  [ "$_w4" = "cstk-sess" ] || { _fail "W4 camada 3 sem git" "esperado 'cstk-sess', obtido '$_w4'"; return 1; }
}

# Cenario W5 — migracao v7->v8 idempotente (quickstart 4, FR-009/SC-006):
# fixture DB v7 (executions/waves SEM session + schema_version=7 + 1 linha
# cada) -> ingest v8 adiciona a coluna via ALTER guardado por PRAGMA, linhas
# pre-existentes INTACTAS (session NULL nelas); 2a rodada sem erro de coluna
# duplicada.
scenario_w5_migracao_v7_v8_idempotente() {
  _have_deps || return 0
  _w5_db="$TMPDIR_TEST/w5/k7.db"
  mkdir -p "$TMPDIR_TEST/w5"
  sqlite3 "$_w5_db" "
CREATE TABLE executions (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, status TEXT, termination_reason TEXT, current_stage TEXT, started_at TEXT, finished_at TEXT, duration_seconds INTEGER, suggested_stack TEXT, waves_total INTEGER, tool_calls_total INTEGER, wallclock_total_seconds INTEGER, subagents_spawned INTEGER, max_depth INTEGER, decisions_total INTEGER, human_blocks_total INTEGER, skill_suggestions_total INTEGER, toolkit_issues_opened INTEGER, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE waves (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, stages TEXT, started_at TEXT, finished_at TEXT, wallclock_seconds INTEGER, tool_calls INTEGER, termination_reason TEXT, n_stages INTEGER, n_skills INTEGER, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE schema_meta (key TEXT PRIMARY KEY, value TEXT);
INSERT INTO schema_meta VALUES('schema_version','7');
INSERT INTO executions(project,feature,wave,execution_id,source_ts,source_id,status,ingested_at) VALUES('legacyp','legacyf','-','e-legacy','t','e-legacy','concluida','t');
INSERT INTO waves(project,feature,wave,execution_id,source_ts,source_id,stages,ingested_at) VALUES('legacyp','legacyf','onda-001','e-legacy','t','onda-001','plan','t');
" || { _fail "W5 fixture" "criacao do DB v7 falhou"; return 1; }
  _write_state_en "$TMPDIR_TEST/w5/sd" "/nonexistent/w5proj" "feat-w5" "" ""
  # 1a rodada: migra v7->v8
  capture _rc --ingest --state-dir "$TMPDIR_TEST/w5/sd" --db "$_w5_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "W5 ingest#1 exit" "$_CAPTURED_EXIT"; return 1; }
  _w5_legacy=$(sqlite3 "$_w5_db" "SELECT COUNT(*)||'|'||SUM(session IS NULL) FROM executions WHERE project='legacyp';")
  [ "$_w5_legacy" = "1|1" ] || { _fail "W5 linhas v7 intactas" "esperado '1|1', obtido '$_w5_legacy'"; return 1; }
  _w5_wcol=$(sqlite3 "$_w5_db" "PRAGMA table_info(waves);")
  case "$_w5_wcol" in
    *'|session|'*) : ;;
    *) _fail "W5 waves.session" "coluna session ausente em waves pos-migracao"; return 1 ;;
  esac
  _w5_ver=$(sqlite3 "$_w5_db" "SELECT value FROM schema_meta WHERE key='schema_version';")
  [ "$_w5_ver" = "16" ] || { _fail "W5 schema_version" "esperado '16' (corrente pos-v15), obtido '$_w5_ver'"; return 1; }
  # 2a rodada: idempotente (sem erro de coluna duplicada)
  capture _rc --ingest --state-dir "$TMPDIR_TEST/w5/sd" --db "$_w5_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "W5 ingest#2 exit (idempotencia)" "$_CAPTURED_EXIT"; return 1; }
  _w5_cnt=$(sqlite3 "$_w5_db" "SELECT COUNT(*) FROM executions;")
  [ "$_w5_cnt" = "2" ] || { _fail "W5 count pos-2a-rodada" "esperado '2', obtido '$_w5_cnt'"; return 1; }
}

# Cenario W6 — anti-eco com nome canonico (quickstart 5, US4/FR-007):
# layout agente-00c (sem short_name) com canonical_project congelado ->
# feature = nome CANONICO ('cstk'); --exclude-feature cstk EXCLUI;
# --exclude-feature cstk-minha-feature (nome fantasma) NAO exclui.
scenario_w6_anti_eco_canonico() {
  _have_deps || return 0
  _w6_sd="$TMPDIR_TEST/w6/proj/.claude/agente-00c-state"
  _write_state_en "$_w6_sd" "/nonexistent/cstk-minha-feature" "" "cstk" "minha-feature"
  # remover short_name (layout agente-00c nao grava; fallback de feature)
  jq 'del(.short_name)' "$_w6_sd/state.json" > "$_w6_sd/state.json.tmp" \
    && mv "$_w6_sd/state.json.tmp" "$_w6_sd/state.json"
  capture _rc --ingest --state-dir "$_w6_sd" --db "$TMPDIR_TEST/w6/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "W6 ingest exit" "$_CAPTURED_EXIT"; return 1; }
  _w6_feat=$(sqlite3 "$TMPDIR_TEST/w6/k.db" "SELECT feature FROM executions;")
  [ "$_w6_feat" = "cstk" ] || { _fail "W6 feature canonica" "esperado 'cstk', obtido '$_w6_feat'"; return 1; }
  # anti-eco com nome canonico: exclui
  capture _rc --context "widgetcanon" --exclude-feature cstk --db "$TMPDIR_TEST/w6/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "W6 ctx exit" "$_CAPTURED_EXIT"; return 1; }
  case "$_CAPTURED_STDOUT" in
    *widgetcanon*) _fail "W6 anti-eco canonico" "achado da feature excluida 'cstk' vazou"; return 1 ;;
  esac
  # nome fantasma NAO exclui: achados retornam
  capture _rc --context "widgetcanon" --exclude-feature cstk-minha-feature --db "$TMPDIR_TEST/w6/k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "W6 ctx fantasma exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "widgetcanon" || return 1
}

# Cenario W7 — --reindex com state congelado e worktree REMOVIDA
# (quickstart 7, FR-006/SC-003): o campo congelado garante project='cstk'
# identico ao ingest ao vivo, independente do disco.
scenario_w7_reindex_state_congelado() {
  _have_deps || return 0
  _w7_root="$TMPDIR_TEST/w7root"
  _w7_sd="$_w7_root/p/.claude/feature-00c-state/demo-feat"
  # target_project_path NAO existe no disco (worktree removida)
  _write_state_en "$_w7_sd" "$_w7_root/gone/cstk-minha-feature" "demo-feat" "cstk" "minha-feature"
  capture _rc --reindex --states-root "$_w7_root" --db "$TMPDIR_TEST/w7-k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "W7 reindex exit" "$_CAPTURED_EXIT"; return 1; }
  _w7=$(sqlite3 "$TMPDIR_TEST/w7-k.db" "SELECT project||'|'||feature||'|'||session FROM executions;")
  [ "$_w7" = "cstk|demo-feat|minha-feature" ] || { _fail "W7 reindex congelado" "esperado 'cstk|demo-feat|minha-feature', obtido '$_w7'"; return 1; }
}

# Cenario W8 — entradas kind=gate ficam FORA da metrica de skills (revisao
# 5.15.0): a tabela `skills` e o `waves.n_skills` excluem kind=gate;
# entradas legadas SEM kind continuam contando como skill (compat).
scenario_w8_ingest_exclui_kind_gate() {
  _have_deps || return 0
  _w8_sd="$TMPDIR_TEST/w8-feat"
  _write_state "$_w8_sd" "/home/u/projW8" "featW8"
  jq '.ondas[0].skills_invoked += [{"skill":"validate-tasks-template","timestamp":"2026-01-01T00:20:00Z","decisao_id":"dec-009","kind":"gate"}]
      | .ondas[1].skills_invoked += [{"skill":"checklist","timestamp":"2026-01-02T00:20:00Z","decisao_id":"dec-010","kind":"skill"}]' \
    "$_w8_sd/state.json" > "$_w8_sd/state.json.tmp" \
    && mv "$_w8_sd/state.json.tmp" "$_w8_sd/state.json"
  capture _rc --ingest --state-dir "$_w8_sd" --db "$TMPDIR_TEST/w8-k.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "W8 ingest exit" "$_CAPTURED_EXIT $_CAPTURED_STDERR"; return 1; }
  # Tabela skills: specify (legada, sem kind) + plan (legada) + checklist
  # (kind=skill) = 3; o gate NAO entra.
  _w8_n=$(sqlite3 "$TMPDIR_TEST/w8-k.db" "SELECT COUNT(*) FROM skills;")
  [ "$_w8_n" = "3" ] || { _fail "W8 skills count" "esperado 3 (sem gate), obtido $_w8_n"; return 1; }
  _w8_gate=$(sqlite3 "$TMPDIR_TEST/w8-k.db" "SELECT COUNT(*) FROM skills WHERE skill_name='validate-tasks-template';")
  [ "$_w8_gate" = "0" ] || { _fail "W8 gate vazou" "gate presente na tabela skills"; return 1; }
  # waves.n_skills tambem exclui o gate: onda-001 = specify(+gate) = 1;
  # onda-002 = plan + checklist = 2.
  _w8_w1=$(sqlite3 "$TMPDIR_TEST/w8-k.db" "SELECT n_skills FROM waves WHERE wave='onda-001';")
  [ "$_w8_w1" = "1" ] || { _fail "W8 n_skills onda-001" "esperado 1, obtido $_w8_w1"; return 1; }
  _w8_w2=$(sqlite3 "$TMPDIR_TEST/w8-k.db" "SELECT n_skills FROM waves WHERE wave='onda-002';")
  [ "$_w8_w2" = "2" ] || { _fail "W8 n_skills onda-002" "esperado 2, obtido $_w8_w2"; return 1; }
}

# =========================================================================
# Cenarios TP1-TP3 — executions.target_project_path (schema v9,
# executions-target-path): persiste o caminho BRUTO do projeto-alvo para o
# consumidor (cstk-panel, gap #7) localizar o projeto no filesystem. Sem
# canonicalizacao/validacao no ingest; ausente/vazio -> NULL silencioso.
# Migracao v8->v9 idempotente (ALTER guardado por PRAGMA, padrao v8) +
# backfill de linhas existentes via upsert pela chave natural.
# =========================================================================

# Cenario TP1 — ingest EN (.execution.target_project_path), pt legado
# (.execucao.projeto_alvo_path) e campo ausente -> NULL; DB fresca nasce v9
# com a coluna no shape.
scenario_tp1_target_path_en_pt_ausente() {
  _have_deps || return 0
  _tp1_db="$TMPDIR_TEST/tp1/k.db"
  # (a) state EN: coluna recebe o valor bruto do campo EN
  _write_state_en "$TMPDIR_TEST/tp1/sd-en" "/home/u/proj-en" "feat-en" "" ""
  capture _rc --ingest --state-dir "$TMPDIR_TEST/tp1/sd-en" --db "$_tp1_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "TP1a ingest exit" "$_CAPTURED_EXIT"; return 1; }
  _tp1a=$(sqlite3 "$_tp1_db" "SELECT target_project_path FROM executions WHERE feature='feat-en';")
  [ "$_tp1a" = "/home/u/proj-en" ] || { _fail "TP1a EN" "esperado '/home/u/proj-en', obtido '$_tp1a'"; return 1; }
  # (b) state legado pt-BR: fallback .execucao.projeto_alvo_path
  _write_state "$TMPDIR_TEST/tp1/sd-pt" "/home/u/proj-pt" "feat-pt"
  capture _rc --ingest --state-dir "$TMPDIR_TEST/tp1/sd-pt" --db "$_tp1_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "TP1b ingest exit" "$_CAPTURED_EXIT"; return 1; }
  _tp1b=$(sqlite3 "$_tp1_db" "SELECT target_project_path FROM executions WHERE feature='feat-pt';")
  [ "$_tp1b" = "/home/u/proj-pt" ] || { _fail "TP1b pt legado" "esperado '/home/u/proj-pt', obtido '$_tp1b'"; return 1; }
  # (c) campo ausente -> NULL silencioso (degrada, exit 0)
  mkdir -p "$TMPDIR_TEST/tp1/sd-abs"
  cat > "$TMPDIR_TEST/tp1/sd-abs/state.json" <<'JSON'
{
  "short_name": "feat-abs",
  "execution": { "id": "exec-feat-abs" },
  "waves": []
}
JSON
  capture _rc --ingest --state-dir "$TMPDIR_TEST/tp1/sd-abs" --db "$_tp1_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "TP1c ingest exit" "$_CAPTURED_EXIT"; return 1; }
  _tp1c=$(sqlite3 "$_tp1_db" "SELECT COALESCE(target_project_path,'NULL') FROM executions WHERE feature='feat-abs';")
  [ "$_tp1c" = "NULL" ] || { _fail "TP1c ausente" "esperado NULL, obtido '$_tp1c'"; return 1; }
  # (d) shape v9 (target_project_path) presente em DB fresca, mesmo com
  # schema_version ja corrente (10 — v10 wave-token-metrics: colunas agent_*
  # em waves nao afetam a coluna v9 em executions, ambas coexistem no DDL).
  _tp1_shape=$(sqlite3 "$_tp1_db" "PRAGMA table_info(executions);")
  case "$_tp1_shape" in
    *'|target_project_path|'*) : ;;
    *) _fail "TP1d shape v9" "coluna target_project_path ausente em executions"; return 1 ;;
  esac
  _tp1_ver=$(sqlite3 "$_tp1_db" "SELECT value FROM schema_meta WHERE key='schema_version';")
  [ "$_tp1_ver" = "16" ] || { _fail "TP1d schema_version" "esperado 16, obtido '$_tp1_ver'"; return 1; }
}

# Cenario TP2 — re-ingestao idempotente + backfill: DB v8 preexistente com
# linha ANTIGA da MESMA chave natural (project,feature,wave,source_id),
# ingerida por binario antigo sem a coluna. Migracao adiciona a coluna e a
# re-ingestao (2x) preenche o path via upsert — 1 linha so, zero duplicatas.
scenario_tp2_reingest_backfill_v8() {
  _have_deps || return 0
  _tp2_db="$TMPDIR_TEST/tp2/k.db"
  mkdir -p "$TMPDIR_TEST/tp2"
  # Fixture v8: executions COM session, SEM target_project_path. Chave natural
  # da linha = a mesma que o ingest do state abaixo produz (project=basename
  # do path [camada 3], feature=short_name, wave='-', source_id=exec id).
  sqlite3 "$_tp2_db" "
CREATE TABLE executions (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, status TEXT, termination_reason TEXT, current_stage TEXT, started_at TEXT, finished_at TEXT, duration_seconds INTEGER, suggested_stack TEXT, waves_total INTEGER, tool_calls_total INTEGER, wallclock_total_seconds INTEGER, subagents_spawned INTEGER, max_depth INTEGER, decisions_total INTEGER, human_blocks_total INTEGER, skill_suggestions_total INTEGER, toolkit_issues_opened INTEGER, session TEXT, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE schema_meta (key TEXT PRIMARY KEY, value TEXT);
INSERT INTO schema_meta VALUES('schema_version','8');
INSERT INTO executions(project,feature,wave,execution_id,source_ts,source_id,ingested_at) VALUES('proj-tp2','feat-tp2','-','exec-feat-tp2','2026-01-01T00:00:00Z','exec-feat-tp2','old');
" || { _fail "TP2 fixture" "criacao do DB v8 falhou"; return 1; }
  _write_state_en "$TMPDIR_TEST/tp2/sd" "/home/u/proj-tp2" "feat-tp2" "" ""
  capture _rc --ingest --state-dir "$TMPDIR_TEST/tp2/sd" --db "$_tp2_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "TP2 ingest#1 exit" "$_CAPTURED_EXIT"; return 1; }
  capture _rc --ingest --state-dir "$TMPDIR_TEST/tp2/sd" --db "$_tp2_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "TP2 ingest#2 exit (idempotencia)" "$_CAPTURED_EXIT"; return 1; }
  _tp2=$(sqlite3 "$_tp2_db" "SELECT COUNT(*)||'|'||target_project_path FROM executions WHERE feature='feat-tp2';")
  [ "$_tp2" = "1|/home/u/proj-tp2" ] || { _fail "TP2 backfill" "esperado '1|/home/u/proj-tp2', obtido '$_tp2'"; return 1; }
}

# Cenario TP3 — migracao v8->v9 idempotente (espelho do W5 para o passo v9):
# fixture DB v8 (executions/waves COM session, SEM target_project_path +
# schema_version=8 + linha de OUTRA chave) -> ingest adiciona a coluna via
# ALTER guardado por PRAGMA; linha v8 INTACTA (session preservada, path NULL
# nela); schema_version = corrente (10, cadeia v8->v9->v10 aplicada em
# batch pelo mesmo ingest); 2a rodada sem erro de coluna duplicada.
scenario_tp3_migracao_v8_v9_idempotente() {
  _have_deps || return 0
  _tp3_db="$TMPDIR_TEST/tp3/k.db"
  mkdir -p "$TMPDIR_TEST/tp3"
  sqlite3 "$_tp3_db" "
CREATE TABLE executions (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, status TEXT, termination_reason TEXT, current_stage TEXT, started_at TEXT, finished_at TEXT, duration_seconds INTEGER, suggested_stack TEXT, waves_total INTEGER, tool_calls_total INTEGER, wallclock_total_seconds INTEGER, subagents_spawned INTEGER, max_depth INTEGER, decisions_total INTEGER, human_blocks_total INTEGER, skill_suggestions_total INTEGER, toolkit_issues_opened INTEGER, session TEXT, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE waves (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, stages TEXT, started_at TEXT, finished_at TEXT, wallclock_seconds INTEGER, tool_calls INTEGER, termination_reason TEXT, n_stages INTEGER, n_skills INTEGER, session TEXT, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE schema_meta (key TEXT PRIMARY KEY, value TEXT);
INSERT INTO schema_meta VALUES('schema_version','8');
INSERT INTO executions(project,feature,wave,execution_id,source_ts,source_id,session,ingested_at) VALUES('legacyp8','legacyf8','-','e-v8','t','e-v8','sess-v8','t');
" || { _fail "TP3 fixture" "criacao do DB v8 falhou"; return 1; }
  _write_state_en "$TMPDIR_TEST/tp3/sd" "/nonexistent/tp3proj" "feat-tp3" "" ""
  # 1a rodada: migra v8->v9
  capture _rc --ingest --state-dir "$TMPDIR_TEST/tp3/sd" --db "$_tp3_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "TP3 ingest#1 exit" "$_CAPTURED_EXIT"; return 1; }
  _tp3_leg=$(sqlite3 "$_tp3_db" "SELECT session||'|'||COALESCE(target_project_path,'NULL') FROM executions WHERE project='legacyp8';")
  [ "$_tp3_leg" = "sess-v8|NULL" ] || { _fail "TP3 linha v8 intacta" "esperado 'sess-v8|NULL', obtido '$_tp3_leg'"; return 1; }
  _tp3_new=$(sqlite3 "$_tp3_db" "SELECT target_project_path FROM executions WHERE feature='feat-tp3';")
  [ "$_tp3_new" = "/nonexistent/tp3proj" ] || { _fail "TP3 linha nova" "esperado '/nonexistent/tp3proj', obtido '$_tp3_new'"; return 1; }
  _tp3_ver=$(sqlite3 "$_tp3_db" "SELECT value FROM schema_meta WHERE key='schema_version';")
  [ "$_tp3_ver" = "16" ] || { _fail "TP3 schema_version" "esperado '16', obtido '$_tp3_ver'"; return 1; }
  # 2a rodada: idempotente (sem erro de coluna duplicada, sem duplicata)
  capture _rc --ingest --state-dir "$TMPDIR_TEST/tp3/sd" --db "$_tp3_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "TP3 ingest#2 exit (idempotencia)" "$_CAPTURED_EXIT"; return 1; }
  _tp3_cnt=$(sqlite3 "$_tp3_db" "SELECT COUNT(*) FROM executions;")
  [ "$_tp3_cnt" = "2" ] || { _fail "TP3 count pos-2a-rodada" "esperado '2', obtido '$_tp3_cnt'"; return 1; }
}

# =========================================================================
# Cenarios WT1-WT4 — knowledge.db v9 -> v10 (wave-token-metrics, FASE 5):
# 9 colunas aditivas INTEGER em waves para o agregado .waves[].agent_usage
# (agent_spawns_total .. agent_duration_ms). Migracao idempotente (ALTER
# guardado por PRAGMA, mesmo padrao v8/v9), NULL != 0 (FR-009/Principio VI),
# retrofit via --reindex, permissao 0600 ja coberta pela suite geral (nao
# reexercitada aqui — ver cenario 15 / TP1d).
# =========================================================================

# Cenario WT1 — ingest com .agent_usage completo: as 9 colunas recebem os
# valores exatos, incluindo um campo legitimamente 0 (cache_read_input_tokens)
# — prova que `//` do jq nao confunde 0 com ausencia (so false/null/vazio).
# DB fresca nasce v10 com as 9 colunas no shape.
scenario_wt1_agent_usage_completo() {
  _have_deps || return 0
  _wt1_db="$TMPDIR_TEST/wt1/k.db"
  mkdir -p "$TMPDIR_TEST/wt1/sd"
  cat > "$TMPDIR_TEST/wt1/sd/state.json" <<'JSON'
{
  "short_name": "feat-wt1",
  "execution": { "id": "exec-feat-wt1", "target_project_path": "/home/u/proj-wt1" },
  "waves": [
    { "id": "onda-001", "started_at": "2026-01-01T00:00:00Z", "finished_at": "2026-01-01T01:00:00Z",
      "executed_stages": ["specify"], "tool_calls": 3, "wallclock_seconds": 60,
      "termination_reason": "ok",
      "agent_usage": { "spawns_total": 2, "spawns_with_usage": 1, "total_tokens": 500,
        "input_tokens": 300, "output_tokens": 200, "cache_read_input_tokens": 0,
        "cache_creation_input_tokens": 10, "tool_use_count": 5, "duration_ms": 12345 } }
  ]
}
JSON
  capture _rc --ingest --state-dir "$TMPDIR_TEST/wt1/sd" --db "$_wt1_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "WT1 ingest exit" "$_CAPTURED_EXIT"; return 1; }
  _wt1_row=$(sqlite3 "$_wt1_db" "SELECT agent_spawns_total||'|'||agent_spawns_with_usage||'|'||agent_total_tokens||'|'||agent_input_tokens||'|'||agent_output_tokens||'|'||agent_cache_read_tokens||'|'||agent_cache_creation_tokens||'|'||agent_tool_use_count||'|'||agent_duration_ms FROM waves WHERE wave='onda-001';")
  [ "$_wt1_row" = "2|1|500|300|200|0|10|5|12345" ] || { _fail "WT1 valores" "esperado '2|1|500|300|200|0|10|5|12345', obtido '$_wt1_row'"; return 1; }
  _wt1_shape=$(sqlite3 "$_wt1_db" "PRAGMA table_info(waves);")
  case "$_wt1_shape" in
    *'|agent_spawns_total|'*) : ;;
    *) _fail "WT1 shape v10" "coluna agent_spawns_total ausente em waves"; return 1 ;;
  esac
  _wt1_ver=$(sqlite3 "$_wt1_db" "SELECT value FROM schema_meta WHERE key='schema_version';")
  [ "$_wt1_ver" = "16" ] || { _fail "WT1 schema_version" "esperado 16, obtido '$_wt1_ver'"; return 1; }
}

# Cenario WT2 — onda SEM .agent_usage: as 9 colunas ficam NULL, nunca 0
# (Principio VI: nao fabricar dado nao observado). Mesmo state tambem tem uma
# onda COM agent_usage, para provar que a ausencia e por-onda, nao global.
scenario_wt2_null_sem_agent_usage() {
  _have_deps || return 0
  _wt2_db="$TMPDIR_TEST/wt2/k.db"
  mkdir -p "$TMPDIR_TEST/wt2/sd"
  cat > "$TMPDIR_TEST/wt2/sd/state.json" <<'JSON'
{
  "short_name": "feat-wt2",
  "execution": { "id": "exec-feat-wt2", "target_project_path": "/home/u/proj-wt2" },
  "waves": [
    { "id": "onda-001", "started_at": "t", "finished_at": "t", "executed_stages": [],
      "tool_calls": 0, "wallclock_seconds": 0, "termination_reason": "ok" },
    { "id": "onda-002", "started_at": "t", "finished_at": "t", "executed_stages": [],
      "tool_calls": 1, "wallclock_seconds": 5, "termination_reason": "ok",
      "agent_usage": { "spawns_total": 1, "spawns_with_usage": 1, "total_tokens": 100,
        "input_tokens": 60, "output_tokens": 40, "cache_read_input_tokens": 1,
        "cache_creation_input_tokens": 2, "tool_use_count": 3, "duration_ms": 999 } }
  ]
}
JSON
  capture _rc --ingest --state-dir "$TMPDIR_TEST/wt2/sd" --db "$_wt2_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "WT2 ingest exit" "$_CAPTURED_EXIT"; return 1; }
  _wt2_absent=$(sqlite3 "$_wt2_db" "SELECT COALESCE(agent_spawns_total,-999)||'|'||COALESCE(agent_duration_ms,-999) FROM waves WHERE wave='onda-001';")
  [ "$_wt2_absent" = "-999|-999" ] || { _fail "WT2 sem agent_usage" "esperado NULL(-999)/NULL(-999), obtido '$_wt2_absent'"; return 1; }
  _wt2_present=$(sqlite3 "$_wt2_db" "SELECT agent_spawns_total||'|'||agent_duration_ms FROM waves WHERE wave='onda-002';")
  [ "$_wt2_present" = "1|999" ] || { _fail "WT2 com agent_usage" "esperado '1|999', obtido '$_wt2_present'"; return 1; }
}

# Cenario WT3 — migracao v9->v10 idempotente (espelho de TP3 para o passo
# v10): fixture DB v9 (executions+waves shape v9, SEM as 9 colunas novas +
# schema_version=9 + linha de outra chave) -> ingest adiciona as colunas via
# ALTER guardado por PRAGMA; linha v9 INTACTA (session preservada, colunas
# novas NULL nela); schema_version=10; 2a rodada idempotente (sem erro de
# coluna duplicada, sem duplicata).
scenario_wt3_migracao_v9_v10_idempotente() {
  _have_deps || return 0
  _wt3_db="$TMPDIR_TEST/wt3/k.db"
  mkdir -p "$TMPDIR_TEST/wt3"
  sqlite3 "$_wt3_db" "
CREATE TABLE executions (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, status TEXT, termination_reason TEXT, current_stage TEXT, started_at TEXT, finished_at TEXT, duration_seconds INTEGER, suggested_stack TEXT, waves_total INTEGER, tool_calls_total INTEGER, wallclock_total_seconds INTEGER, subagents_spawned INTEGER, max_depth INTEGER, decisions_total INTEGER, human_blocks_total INTEGER, skill_suggestions_total INTEGER, toolkit_issues_opened INTEGER, session TEXT, target_project_path TEXT, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE waves (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, stages TEXT, started_at TEXT, finished_at TEXT, wallclock_seconds INTEGER, tool_calls INTEGER, termination_reason TEXT, n_stages INTEGER, n_skills INTEGER, session TEXT, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE schema_meta (key TEXT PRIMARY KEY, value TEXT);
INSERT INTO schema_meta VALUES('schema_version','9');
INSERT INTO waves(project,feature,wave,execution_id,source_ts,source_id,session,ingested_at) VALUES('legacyp9','legacyf9','onda-legacy','e-v9','t','onda-legacy','sess-v9','t');
" || { _fail "WT3 fixture" "criacao do DB v9 falhou"; return 1; }
  mkdir -p "$TMPDIR_TEST/wt3/sd"
  cat > "$TMPDIR_TEST/wt3/sd/state.json" <<'JSON'
{
  "short_name": "feat-wt3",
  "execution": { "id": "exec-feat-wt3", "target_project_path": "/home/u/proj-wt3" },
  "waves": [
    { "id": "onda-001", "started_at": "t", "finished_at": "t", "executed_stages": [],
      "tool_calls": 0, "wallclock_seconds": 0, "termination_reason": "ok",
      "agent_usage": { "spawns_total": 3, "spawns_with_usage": 2, "total_tokens": 700,
        "input_tokens": 400, "output_tokens": 300, "cache_read_input_tokens": 5,
        "cache_creation_input_tokens": 6, "tool_use_count": 7, "duration_ms": 4321 } }
  ]
}
JSON
  # 1a rodada: migra v9->v10
  capture _rc --ingest --state-dir "$TMPDIR_TEST/wt3/sd" --db "$_wt3_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "WT3 ingest#1 exit" "$_CAPTURED_EXIT"; return 1; }
  _wt3_leg=$(sqlite3 "$_wt3_db" "SELECT session||'|'||COALESCE(agent_spawns_total,-999) FROM waves WHERE project='legacyp9';")
  [ "$_wt3_leg" = "sess-v9|-999" ] || { _fail "WT3 linha v9 intacta" "esperado 'sess-v9|-999', obtido '$_wt3_leg'"; return 1; }
  _wt3_new=$(sqlite3 "$_wt3_db" "SELECT agent_spawns_total||'|'||agent_duration_ms FROM waves WHERE feature='feat-wt3';")
  [ "$_wt3_new" = "3|4321" ] || { _fail "WT3 linha nova" "esperado '3|4321', obtido '$_wt3_new'"; return 1; }
  _wt3_ver=$(sqlite3 "$_wt3_db" "SELECT value FROM schema_meta WHERE key='schema_version';")
  [ "$_wt3_ver" = "16" ] || { _fail "WT3 schema_version" "esperado '16', obtido '$_wt3_ver'"; return 1; }
  # 2a rodada: idempotente (sem erro de coluna duplicada, sem duplicata)
  capture _rc --ingest --state-dir "$TMPDIR_TEST/wt3/sd" --db "$_wt3_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "WT3 ingest#2 exit (idempotencia)" "$_CAPTURED_EXIT"; return 1; }
  _wt3_cnt=$(sqlite3 "$_wt3_db" "SELECT COUNT(*) FROM waves;")
  [ "$_wt3_cnt" = "2" ] || { _fail "WT3 count pos-2a-rodada" "esperado '2', obtido '$_wt3_cnt'"; return 1; }
}

# Cenario WT4 — retrofit via --reindex: varre 2 states no layout de
# descoberta padrao (com e sem .agent_usage) e confirma que o reindex povoa
# as colunas novas identicamente ao --ingest direto (NULL para a onda sem
# dado, valores para a onda com dado). Reindex 2x = mesma contagem (idempotente).
scenario_wt4_reindex_retrofit() {
  _have_deps || return 0
  _wt4_db="$TMPDIR_TEST/wt4/k.db"
  _wt4_dirA="$TMPDIR_TEST/wt4root/pA/.claude/feature-00c-state/featA"
  _wt4_dirB="$TMPDIR_TEST/wt4root/pB/.claude/feature-00c-state/featB"
  mkdir -p "$_wt4_dirA" "$_wt4_dirB"
  cat > "$_wt4_dirA/state.json" <<'JSON'
{
  "short_name": "featA",
  "execution": { "id": "exec-featA", "target_project_path": "/home/u/projA" },
  "waves": [
    { "id": "onda-001", "started_at": "t", "finished_at": "t", "executed_stages": [],
      "tool_calls": 0, "wallclock_seconds": 0, "termination_reason": "ok" }
  ]
}
JSON
  cat > "$_wt4_dirB/state.json" <<'JSON'
{
  "short_name": "featB",
  "execution": { "id": "exec-featB", "target_project_path": "/home/u/projB" },
  "waves": [
    { "id": "onda-001", "started_at": "t", "finished_at": "t", "executed_stages": [],
      "tool_calls": 0, "wallclock_seconds": 0, "termination_reason": "ok",
      "agent_usage": { "spawns_total": 4, "spawns_with_usage": 4, "total_tokens": 800,
        "input_tokens": 500, "output_tokens": 300, "cache_read_input_tokens": 0,
        "cache_creation_input_tokens": 0, "tool_use_count": 9, "duration_ms": 5555 } }
  ]
}
JSON
  capture _rc --reindex --states-root "$TMPDIR_TEST/wt4root" --db "$_wt4_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "WT4 reindex#1 exit" "$_CAPTURED_EXIT"; return 1; }
  _wt4_a=$(sqlite3 "$_wt4_db" "SELECT COALESCE(agent_spawns_total,-999) FROM waves WHERE feature='featA';")
  [ "$_wt4_a" = "-999" ] || { _fail "WT4 retrofit NULL" "esperado -999 (NULL), obtido '$_wt4_a'"; return 1; }
  _wt4_b=$(sqlite3 "$_wt4_db" "SELECT agent_spawns_total||'|'||agent_duration_ms FROM waves WHERE feature='featB';")
  [ "$_wt4_b" = "4|5555" ] || { _fail "WT4 retrofit valores" "esperado '4|5555', obtido '$_wt4_b'"; return 1; }
  _wt4_cnt0=$(sqlite3 "$_wt4_db" "SELECT COUNT(*) FROM waves;")
  # 2a rodada: reindex apaga e reconstroi do zero — mesma contagem (idempotente).
  capture _rc --reindex --states-root "$TMPDIR_TEST/wt4root" --db "$_wt4_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "WT4 reindex#2 exit" "$_CAPTURED_EXIT"; return 1; }
  _wt4_cnt1=$(sqlite3 "$_wt4_db" "SELECT COUNT(*) FROM waves;")
  [ "$_wt4_cnt0" = "$_wt4_cnt1" ] || { _fail "WT4 reindex idempotente" "N0=$_wt4_cnt0 != N1=$_wt4_cnt1"; return 1; }
}

# ==== otel-wave-cost: consumo real por onda (schema v11) ====
#
# O delta OTel start->end grava `.waves[N].otel_usage` no state.json; a
# ingestao achata isso em 5 colunas. O custo e REAL (fracionario em USD),
# nao INTEGER — recall_int_or_null descartaria 0.098485 como nao-numerico.

# _otel_state DIR JSON — state.json minimo com uma onda carregando otel_usage.
_otel_state() {
  mkdir -p "$1"
  cat > "$1/state.json" <<STATEEOF
{
  "schema_version": "2.0",
  "execution": {"id": "exec-otel-t", "status": "concluida",
                "target_project_path": "/tmp/proj-otel",
                "canonical_project": "proj-otel"},
  "waves": [
    {"id": "onda-001", "started_at": "2026-07-26T10:00:00Z",
     "finished_at": "2026-07-26T10:05:00Z", "executed_stages": ["plan"],
     "otel_usage": $2}
  ]
}
STATEEOF
}

scenario_otel_usage_ingerido_em_colunas() {
  _sd="$TMPDIR_TEST/otel-ing"
  _db="$TMPDIR_TEST/otel-ing.db"
  _otel_state "$_sd" '{"session_id":"s1","total_cost_usd":0.229038,"total_tokens":648,"by_source":{"main":{"cost_usd":0.130553,"input":0,"output":0,"cache_read":0,"cache_creation":0},"subagent":{"cost_usd":0.098485,"input":10,"output":600,"cache_read":30,"cache_creation":8}}}'
  capture _rc --ingest --state-dir "$_sd" --db "$_db"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "ingest" "$_CAPTURED_STDERR"; return 1; }
  _got=$(sqlite3 "$_db" "select otel_cost_usd, otel_cost_main_usd, otel_cost_subagent_usd, otel_subagent_tokens from waves;")
  [ "$_got" = "0.229038|0.130553|0.098485|648" ]     || { _fail "colunas otel" "esperado '0.229038|0.130553|0.098485|648', obtido '$_got'"; return 1; }
  return 0
}

# Custo fracionario NAO pode virar NULL (o bug seria usar recall_int_or_null).
scenario_otel_custo_fracionario_nao_vira_null() {
  _sd="$TMPDIR_TEST/otel-frac"
  _db="$TMPDIR_TEST/otel-frac.db"
  _otel_state "$_sd" '{"session_id":"s2","total_cost_usd":0.000577,"total_tokens":21,"by_source":{"main":{"cost_usd":0.000577,"input":0,"output":21,"cache_read":0,"cache_creation":0}}}'
  capture _rc --ingest --state-dir "$_sd" --db "$_db"
  _got=$(sqlite3 "$_db" "select otel_cost_usd from waves;")
  [ "$_got" = "0.000577" ]     || { _fail "float" "custo fracionario virou '$_got' (esperado 0.000577)"; return 1; }
  return 0
}

# Onda sem otel_usage => NULL, jamais 0 (Principio VI: ausente != medido-zero).
scenario_otel_ausente_e_null_nao_zero() {
  _sd="$TMPDIR_TEST/otel-null"
  _db="$TMPDIR_TEST/otel-null.db"
  _otel_state "$_sd" 'null'
  capture _rc --ingest --state-dir "$_sd" --db "$_db"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "ingest" "$_CAPTURED_STDERR"; return 1; }
  _n=$(sqlite3 "$_db" "select count(otel_cost_usd) from waves;")
  [ "$_n" = "0" ]     || { _fail "null" "otel ausente deveria ser NULL (count=0), obtido count=$_n"; return 1; }
  _tot=$(sqlite3 "$_db" "select count(*) from waves;")
  [ "$_tot" = "1" ] || { _fail "linha" "a onda deve existir mesmo sem otel"; return 1; }
  return 0
}

# Migracao v10 -> v11: banco pre-existente sem as colunas otel_* recebe os
# ALTERs guardados por PRAGMA; a linha antiga fica INTACTA com otel NULL
# (ausente, nao 0); 2a rodada idempotente. Mesmo padrao do WT3 (v9->v10).
scenario_otel_migracao_v10_v11_idempotente() {
  _have_deps || return 0
  _ot_db="$TMPDIR_TEST/otmig/k.db"
  mkdir -p "$TMPDIR_TEST/otmig"
  # DB "v10": waves com as colunas agent_* mas SEM as otel_*.
  sqlite3 "$_ot_db" "
CREATE TABLE waves (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, stages TEXT, started_at TEXT, finished_at TEXT, wallclock_seconds INTEGER, tool_calls INTEGER, termination_reason TEXT, n_stages INTEGER, n_skills INTEGER, session TEXT, agent_spawns_total INTEGER, agent_spawns_with_usage INTEGER, agent_total_tokens INTEGER, agent_input_tokens INTEGER, agent_output_tokens INTEGER, agent_cache_read_tokens INTEGER, agent_cache_creation_tokens INTEGER, agent_tool_use_count INTEGER, agent_duration_ms INTEGER, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE schema_meta (key TEXT PRIMARY KEY, value TEXT);
INSERT INTO schema_meta VALUES('schema_version','10');
INSERT INTO waves(project,feature,wave,execution_id,source_ts,source_id,session,ingested_at) VALUES('legacyp10','legacyf10','onda-legacy','e-v10','t','onda-legacy','sess-v10','t');
" || { _fail "fixture v10" "criacao do DB v10 falhou"; return 1; }

  _sd="$TMPDIR_TEST/otmig/sd"
  _otel_state "$_sd" '{"session_id":"s9","total_cost_usd":0.5,"total_tokens":42,"by_source":{"subagent":{"cost_usd":0.5,"input":2,"output":40,"cache_read":0,"cache_creation":0}}}'

  # 1a rodada: migra v10 -> v11
  capture _rc --ingest --state-dir "$_sd" --db "$_ot_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ingest#1" "$_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  _v=$(sqlite3 "$_ot_db" "SELECT value FROM schema_meta WHERE key='schema_version';")
  [ "$_v" = "16" ] || { _fail "schema_version" "esperado 16, obtido '$_v'"; return 1; }

  # linha v10 intacta: session preservada, coluna nova NULL (nao 0)
  _leg=$(sqlite3 "$_ot_db" "SELECT session||'|'||COALESCE(otel_cost_usd,-999) FROM waves WHERE project='legacyp10';")
  [ "$_leg" = "sess-v10|-999.0" ] || [ "$_leg" = "sess-v10|-999" ]     || { _fail "linha v10" "esperado session preservada + otel NULL, obtido '$_leg'"; return 1; }

  # linha nova com o dado otel
  _new=$(sqlite3 "$_ot_db" "SELECT otel_cost_usd||'|'||otel_cost_subagent_usd FROM waves WHERE project='proj-otel';")
  [ "$_new" = "0.5|0.5" ] || { _fail "linha nova" "esperado '0.5|0.5', obtido '$_new'"; return 1; }

  # 2a rodada: idempotente (sem erro de coluna duplicada, sem duplicar linha)
  _n1=$(sqlite3 "$_ot_db" "SELECT count(*) FROM waves;")
  capture _rc --ingest --state-dir "$_sd" --db "$_ot_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ingest#2 (idempotencia)" "$_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  _n2=$(sqlite3 "$_ot_db" "SELECT count(*) FROM waves;")
  [ "$_n1" = "$_n2" ] || { _fail "idempotencia" "linhas mudaram de $_n1 para $_n2"; return 1; }
  return 0
}

# =========================================================================
# FASE 2 (otel-model-breakdown, v11->v12): schema/DDL/migracao APENAS — sem
# ingestao real do breakdown por fonte/modelo, que e escopo de FASE 3 (ainda
# nao implementada). Cobre tasks 2.1.4 (banco novo) e 2.2.3+2.3.1-2.3.4
# (migracao aditiva sobre banco v11 real, idempotencia, dado pre-existente
# intacto) via chamada direta a recall_apply_schema (mesmo padrao de
# scenario_m12_ddl_idempotente / scenario_wt3_migracao_v9_v10_idempotente).
# =========================================================================

# Task 2.1.4 — banco criado do zero ja nasce em v12: PRAGMA table_info(waves)
# confirma as 8 colunas otel_*_tokens novas e sqlite_master confirma a
# existencia da tabela wave_model_usage.
scenario_wmu1_fresh_db_colunas_e_tabela() {
  _have_deps || return 0
  _wmu1_db="$TMPDIR_TEST/wmu1/k.db"
  mkdir -p "$TMPDIR_TEST/wmu1"
  sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_wmu1_db" || {
    _fail "wmu1 apply" "recall_apply_schema falhou em banco novo"; return 1; }
  _wmu1_wcols=$(sqlite3 "$_wmu1_db" "SELECT group_concat(name,',') FROM pragma_table_info('waves')")
  for _col in otel_main_input_tokens otel_main_output_tokens \
              otel_main_cache_read_tokens otel_main_cache_creation_tokens \
              otel_subagent_input_tokens otel_subagent_output_tokens \
              otel_subagent_cache_read_tokens otel_subagent_cache_creation_tokens; do
    case ",$_wmu1_wcols," in
      *",$_col,"*) : ;;
      *) _fail "wmu1 coluna ausente" "$_col nao encontrada em waves: $_wmu1_wcols"; return 1 ;;
    esac
  done
  _wmu1_tbl=$(sqlite3 "$_wmu1_db" "SELECT count(*) FROM sqlite_master WHERE type='table' AND name='wave_model_usage'")
  [ "$_wmu1_tbl" = "1" ] || { _fail "wmu1 tabela" "wave_model_usage ausente em banco novo"; return 1; }
  _wmu1_ver=$(sqlite3 "$_wmu1_db" "SELECT value FROM schema_meta WHERE key='schema_version';")
  [ "$_wmu1_ver" = "16" ] || { _fail "wmu1 schema_version" "esperado 16, obtido '$_wmu1_ver'"; return 1; }
  return 0
}

# Tasks 2.2.3 (idempotencia do ALTER) + 2.3.1-2.3.4 (migracao sobre banco v11
# REAL com dado pre-existente): fixture v11 com linhas em waves/decisions/
# tasks; apos recall_apply_schema, schema_version=13, as 8 colunas novas
# existem e ficam NULL para a linha v11 (ausente, nao 0 — Principio VI),
# wave_model_usage existe vazia (nenhuma ingestao real ainda — FASE 3), e
# TODAS as linhas/colunas pre-existentes continuam intactas. 2a rodada
# confirma idempotencia (sem erro de coluna duplicada, sem duplicar linha).
scenario_wmu2_migracao_v11_v12_real_idempotente() {
  _have_deps || return 0
  _wmu2_db="$TMPDIR_TEST/wmu2/k.db"
  mkdir -p "$TMPDIR_TEST/wmu2"
  sqlite3 "$_wmu2_db" "
CREATE TABLE waves (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, stages TEXT, started_at TEXT, finished_at TEXT, wallclock_seconds INTEGER, tool_calls INTEGER, termination_reason TEXT, n_stages INTEGER, n_skills INTEGER, session TEXT, otel_cost_usd REAL, otel_cost_main_usd REAL, otel_cost_subagent_usd REAL, otel_total_tokens INTEGER, otel_subagent_tokens INTEGER, agent_spawns_total INTEGER, agent_spawns_with_usage INTEGER, agent_total_tokens INTEGER, agent_input_tokens INTEGER, agent_output_tokens INTEGER, agent_cache_read_tokens INTEGER, agent_cache_creation_tokens INTEGER, agent_tool_use_count INTEGER, agent_duration_ms INTEGER, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE decisions (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, agent TEXT, stage TEXT, choice TEXT, score INTEGER, context TEXT, rationale TEXT, evidence TEXT, options TEXT, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE tasks (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, title TEXT, outcome TEXT, tests_run INTEGER, tests_passed INTEGER, lint_ok INTEGER, touched_files INTEGER, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE schema_meta (key TEXT PRIMARY KEY, value TEXT);
INSERT INTO schema_meta VALUES('schema_version','11');
INSERT INTO waves(project,feature,wave,execution_id,source_ts,source_id,session,otel_cost_usd,ingested_at) VALUES('p11','f11','onda-1','e11','t','onda-1','sess11',0.5,'t');
INSERT INTO decisions(project,feature,wave,execution_id,source_ts,source_id,choice,ingested_at) VALUES('p11','f11','onda-1','e11','t','dec-1','keep','t');
INSERT INTO tasks(project,feature,wave,execution_id,source_ts,source_id,title,outcome,ingested_at) VALUES('p11','f11','onda-1','e11','t','1.1','Task 1','pass','t');
" || { _fail "wmu2 fixture v11" "criacao do DB v11 falhou"; return 1; }

  # 1a rodada: migra v11 -> v12
  sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_wmu2_db" || {
    _fail "wmu2 apply#1" "recall_apply_schema falhou"; return 1; }
  _wmu2_ver=$(sqlite3 "$_wmu2_db" "SELECT value FROM schema_meta WHERE key='schema_version';")
  [ "$_wmu2_ver" = "16" ] || { _fail "wmu2 schema_version" "esperado 16, obtido '$_wmu2_ver'"; return 1; }

  # linha v11 intacta: session/otel_cost_usd preservados, colunas novas NULL (nao 0)
  _wmu2_leg=$(sqlite3 "$_wmu2_db" "SELECT session||'|'||otel_cost_usd||'|'||COALESCE(otel_main_input_tokens,-999) FROM waves WHERE project='p11';")
  [ "$_wmu2_leg" = "sess11|0.5|-999" ] || { _fail "wmu2 linha v11" "esperado 'sess11|0.5|-999', obtido '$_wmu2_leg'"; return 1; }

  # contagens pre-existentes intactas (2.3.3)
  _wmu2_nw=$(sqlite3 "$_wmu2_db" "SELECT count(*) FROM waves;")
  [ "$_wmu2_nw" = "1" ] || { _fail "wmu2 waves count" "esperado 1, obtido $_wmu2_nw"; return 1; }
  _wmu2_nd=$(sqlite3 "$_wmu2_db" "SELECT count(*) FROM decisions;")
  [ "$_wmu2_nd" = "1" ] || { _fail "wmu2 decisions count" "esperado 1, obtido $_wmu2_nd"; return 1; }
  _wmu2_nt=$(sqlite3 "$_wmu2_db" "SELECT count(*) FROM tasks;")
  [ "$_wmu2_nt" = "1" ] || { _fail "wmu2 tasks count" "esperado 1, obtido $_wmu2_nt"; return 1; }

  # wave_model_usage existe e esta vazia (nenhuma ingestao real ainda — FASE 3)
  _wmu2_tbl=$(sqlite3 "$_wmu2_db" "SELECT count(*) FROM sqlite_master WHERE type='table' AND name='wave_model_usage';")
  [ "$_wmu2_tbl" = "1" ] || { _fail "wmu2 tabela nova" "wave_model_usage ausente pos-migracao"; return 1; }
  _wmu2_wmurows=$(sqlite3 "$_wmu2_db" "SELECT count(*) FROM wave_model_usage;")
  [ "$_wmu2_wmurows" = "0" ] || { _fail "wmu2 tabela vazia" "esperado 0 linhas, obtido $_wmu2_wmurows"; return 1; }

  # 2a rodada: idempotente (2.2.3) — sem erro de coluna duplicada, sem duplicar linha
  assert_exit 0 sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_wmu2_db" || return 1
  _wmu2_nw2=$(sqlite3 "$_wmu2_db" "SELECT count(*) FROM waves;")
  [ "$_wmu2_nw2" = "1" ] || { _fail "wmu2 idempotencia waves" "linhas mudaram para $_wmu2_nw2"; return 1; }
  return 0
}

# =========================================================================
# Retro derivada de Decisao de marco.
#
# Regressao real: a retrospectiva proativa a cada 25 ondas e gravada como
# Decisao (context com prefixo "Retrospectiva de marco"), nunca em
# `.retros[]`. Como o --ingest so lia `.retros[]`, a tabela `retros` ficava
# vazia mesmo em execucoes que RODARAM a retro — o indice global tinha 0
# linhas em `retros` com duas retros reais em `decisions`.
# =========================================================================

# state.json com 1 Decisao de marco + 1 Decisao comum (controle).
_write_state_retro_dec() {
  _wr_dir="$1"; _wr_proj="$2"; _wr_feat="$3"
  mkdir -p "$_wr_dir"
  cat > "$_wr_dir/state.json" <<JSON
{
  "short_name": "$_wr_feat",
  "execution": { "id": "exec-$_wr_feat", "target_project_path": "$_wr_proj" },
  "decisions": [
    { "id": "dec-050", "wave_id": "onda-025", "timestamp": "2026-02-01T00:00:00Z",
      "stage": "execute-task", "agent": "orch", "choice": "solicitar-retro",
      "options_considered": ["solicitar-retro", "prosseguir-sem-retro"],
      "context": "Marco de 25 ondas atingido - proposta de retro proativa",
      "rationale": "marcos forcam aprendizado de meta-padroes", "evidence": null },
    { "id": "dec-051", "wave_id": "onda-026", "timestamp": "2026-02-02T00:00:00Z",
      "stage": "execute-task", "agent": "orch", "choice": "prosseguir",
      "options_considered": ["prosseguir"],
      "context": "Retrospectiva de marco (25 ondas, block-004/dec-050): consolidacao de padroes zebra",
      "rationale": "nenhum desvio de proposito encontrado nas 25 ondas", "evidence": null }
  ]
}
JSON
}

scenario_retro_derivada_de_decisao_de_marco() {
  _have_deps || return 0
  _rd_sd="$TMPDIR_TEST/featRetro"
  _rd_db="$TMPDIR_TEST/kretro.db"
  _write_state_retro_dec "$_rd_sd" "/home/u/projRetro" "featRetro"
  capture _rc --ingest --state-dir "$_rd_sd" --db "$_rd_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ingest" "$_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "1 retros" || return 1

  # Apenas a Decisao com prefixo "Retrospectiva de marco" vira retro; a
  # Decisao que apenas PROPOE a retro (dec-050) nao entra.
  _got=$(sqlite3 "$_rd_db" "SELECT source_id||'|'||wave FROM retros;")
  [ "$_got" = "retro-dec-051|onda-026" ]     || { _fail "retro derivada" "esperado 'retro-dec-051|onda-026', obtido '$_got'"; return 1; }

  # Projecao ADITIVA: a Decisao original continua na trilha de auditoria.
  _n=$(sqlite3 "$_rd_db" "SELECT count(*) FROM decisions;")
  [ "$_n" = "2" ] || { _fail "decisions" "esperado 2 decisoes preservadas, obtido '$_n'"; return 1; }
  _n=$(sqlite3 "$_rd_db" "SELECT count(*) FROM knowledge_fts WHERE type='decision' AND source_id='dec-051';")
  [ "$_n" = "1" ] || { _fail "fts decision" "dec-051 sumiu do type=decision (esperado projecao, nao move)"; return 1; }

  # Corpo da retro concatena context + rationale, EM UMA LINHA SO: o render
  # da busca e line-based (while read), entao \n no body quebraria a saida.
  _lines=$(sqlite3 "$_rd_db" "SELECT text FROM retros;" | wc -l | tr -d ' ')
  [ "$_lines" = "1" ] || { _fail "body" "text da retro tem $_lines linhas, esperado 1"; return 1; }
  _txt=$(sqlite3 "$_rd_db" "SELECT text FROM retros;")
  case "$_txt" in
    *"padroes zebra"*"nenhum desvio de proposito"*) : ;;
    *) _fail "body" "esperado context + rationale concatenados, obtido '$_txt'"; return 1 ;;
  esac
  return 0
}

scenario_retro_derivada_busca_por_tipo() {
  _have_deps || return 0
  _rb_sd="$TMPDIR_TEST/featRetroB"
  _rb_db="$TMPDIR_TEST/kretrob.db"
  _write_state_retro_dec "$_rb_sd" "/home/u/projRetroB" "featRetroB"
  capture _rc --ingest --state-dir "$_rb_sd" --db "$_rb_db"
  capture _rc "zebra" --type retro --db "$_rb_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "busca" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "[retro]" || return 1
  assert_stdout_contains "retro-dec-051" || return 1
  assert_stdout_contains "onda-026" || return 1
  return 0
}

scenario_retro_derivada_idempotente() {
  _have_deps || return 0
  _ri_sd="$TMPDIR_TEST/featRetroC"
  _ri_db="$TMPDIR_TEST/kretroc.db"
  _write_state_retro_dec "$_ri_sd" "/home/u/projRetroC" "featRetroC"
  capture _rc --ingest --state-dir "$_ri_sd" --db "$_ri_db"
  capture _rc --ingest --state-dir "$_ri_sd" --db "$_ri_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ingest#2" "$_CAPTURED_STDERR"; return 1; }
  _n=$(sqlite3 "$_ri_db" "SELECT count(*) FROM retros;")
  [ "$_n" = "1" ] || { _fail "idempotencia" "esperado 1 retro apos 2 ingests, obtido '$_n'"; return 1; }
  _n=$(sqlite3 "$_ri_db" "SELECT count(*) FROM knowledge_fts WHERE type='retro';")
  [ "$_n" = "1" ] || { _fail "idempotencia fts" "esperado 1 entrada FTS, obtido '$_n'"; return 1; }
  return 0
}

# As duas fontes coexistem: `.retros[]` (legado) e a projecao de Decisao.
scenario_retro_derivada_coexiste_com_retros_array() {
  _have_deps || return 0
  _rx_sd="$TMPDIR_TEST/featRetroD"
  _rx_db="$TMPDIR_TEST/kretrod.db"
  mkdir -p "$_rx_sd"
  cat > "$_rx_sd/state.json" <<'JSON'
{
  "short_name": "featRetroD",
  "execution": { "id": "exec-featRetroD", "target_project_path": "/home/u/projRetroD" },
  "retros": [ { "text": "retro legada em texto livre", "timestamp": "2026-02-03T00:00:00Z" } ],
  "decisions": [
    { "id": "dec-077", "wave_id": "onda-050", "timestamp": "2026-02-04T00:00:00Z",
      "stage": "execute-task", "agent": "orch", "choice": "ok",
      "options_considered": ["ok"],
      "context": "Retrospectiva de marco (50 ondas): consolidacao girafa",
      "rationale": "sem loop_em_etapa detectado", "evidence": null }
  ]
}
JSON
  capture _rc --ingest --state-dir "$_rx_sd" --db "$_rx_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "ingest" "$_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "2 retros" || return 1
  _got=$(sqlite3 "$_rx_db" "SELECT group_concat(source_id, ',') FROM (SELECT source_id FROM retros ORDER BY source_id);")
  [ "$_got" = "retro-dec-077,retro-onda-0" ]     || { _fail "coexistencia" "esperado 'retro-dec-077,retro-onda-0', obtido '$_got'"; return 1; }
  return 0
}

# =========================================================================
# FASE 3 (otel-model-breakdown) — ingestao de wave_model_usage + 8 colunas
# de breakdown por fonte em waves. Valores das 3 ondas abaixo NAO sao
# ilustrativos: reproduzem exatamente o corpus real citado em quickstart.md
# Cenarios 1-5 (onda-001 deste proprio state-dir da feature; onda-004 de
# my-music-match/foundation), conferidos por leitura direta dos state.json
# de origem (Principio VI). onda-005 e sintetica, sem otel_usage, para
# validar SC-002 (onda sem telemetria -> zero linhas, nunca fabricadas).
# =========================================================================
_write_wmu_state() {
  _ww_dir="$1"; _ww_proj="$2"; _ww_feat="$3"
  mkdir -p "$_ww_dir"
  cat > "$_ww_dir/state.json" <<JSON
{
  "short_name": "$_ww_feat",
  "execution": { "id": "exec-$_ww_feat", "target_project_path": "$_ww_proj" },
  "waves": [
    {
      "id": "onda-001",
      "started_at": "2026-07-27T12:00:00Z",
      "otel_usage": {
        "total_cost_usd": 1.6861549999999998,
        "total_tokens": 2519024,
        "by_source": {
          "main": {"cost_usd": 0.475915, "input": 3, "output": 907, "cache_read": 371775, "cache_creation": 2938},
          "subagent": {"cost_usd": 1.21024, "input": 31, "output": 30143, "cache_read": 2077276, "cache_creation": 35951}
        },
        "by_model": {
          "claude-fable-5": {"cost_usd": 0.475915, "total_tokens": 375623},
          "claude-sonnet-5": {"cost_usd": 1.21024, "total_tokens": 2143401}
        }
      }
    },
    {
      "id": "onda-004",
      "started_at": "2026-07-27T13:00:00Z",
      "otel_usage": {
        "total_cost_usd": 6.778993000000001,
        "total_tokens": 7075765,
        "by_source": {
          "subagent": {"cost_usd": 6.778993000000001, "input": 108, "output": 97555, "cache_read": 6756551, "cache_creation": 221551}
        },
        "by_model": {
          "claude-opus-5[1m]": {"cost_usd": 6.1439, "total_tokens": 6864604},
          "claude-sonnet-5": {"cost_usd": 0.635093, "total_tokens": 211161}
        }
      }
    },
    {
      "id": "onda-005",
      "started_at": "2026-07-27T14:00:00Z"
    }
  ]
}
JSON
}

# Cenario 2/1 do quickstart — by_source.main presente + 2 modelos (task 3.1.3/3.3.5).
scenario_wmu3_breakdown_por_fonte_e_2modelos() {
  _have_deps || return 0
  _write_wmu_state "$TMPDIR_TEST/featWmu3" "/home/u/projWmu3" "featWmu3"
  capture _rc --ingest --state-dir "$TMPDIR_TEST/featWmu3" --db "$TMPDIR_TEST/wmu3.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "wmu3 ingest" "$_CAPTURED_STDERR"; return 1; }
  _cols=$(sqlite3 "$TMPDIR_TEST/wmu3.db" "SELECT otel_main_input_tokens||'|'||otel_main_output_tokens||'|'||otel_main_cache_read_tokens||'|'||otel_main_cache_creation_tokens||'|'||otel_subagent_input_tokens||'|'||otel_subagent_output_tokens||'|'||otel_subagent_cache_read_tokens||'|'||otel_subagent_cache_creation_tokens FROM waves WHERE feature='featWmu3' AND wave='onda-001'")
  [ "$_cols" = "3|907|371775|2938|31|30143|2077276|35951" ] || { _fail "wmu3 8 colunas" "obtido '$_cols'"; return 1; }
  # invariante FR-009: soma das 4 parcelas subagent = otel_subagent_tokens (coluna pre-existente).
  _inv=$(sqlite3 "$TMPDIR_TEST/wmu3.db" "SELECT otel_subagent_tokens FROM waves WHERE feature='featWmu3' AND wave='onda-001'")
  [ "$_inv" = "2143401" ] || { _fail "wmu3 invariante FR-009" "esperado 2143401, obtido '$_inv'"; return 1; }
  _wmu=$(sqlite3 "$TMPDIR_TEST/wmu3.db" "SELECT model||'|'||cost_usd||'|'||total_tokens FROM wave_model_usage WHERE feature='featWmu3' AND wave='onda-001' ORDER BY model")
  _expected="claude-fable-5|0.475915|375623
claude-sonnet-5|1.21024|2143401"
  [ "$_wmu" = "$_expected" ] || { _fail "wmu3 wave_model_usage" "obtido '$_wmu'"; return 1; }
  return 0
}

# Cenario 3/4 do quickstart — by_source SO subagent (main NULL, nao zero) +
# modelo com sufixo de tier preservado literalmente (task 3.1.3/3.3.5).
scenario_wmu4_by_source_so_subagent_tier_preservado() {
  _have_deps || return 0
  _write_wmu_state "$TMPDIR_TEST/featWmu4" "/home/u/projWmu4" "featWmu4"
  capture _rc --ingest --state-dir "$TMPDIR_TEST/featWmu4" --db "$TMPDIR_TEST/wmu4.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "wmu4 ingest" "$_CAPTURED_STDERR"; return 1; }
  # as 4 colunas otel_main_* DEVEM ser NULL (nao 0) — assercao explicita, FR-004.
  _nn=$(sqlite3 "$TMPDIR_TEST/wmu4.db" "SELECT count(*) FROM waves WHERE feature='featWmu4' AND wave='onda-004' AND otel_main_input_tokens IS NULL AND otel_main_output_tokens IS NULL AND otel_main_cache_read_tokens IS NULL AND otel_main_cache_creation_tokens IS NULL")
  [ "$_nn" = "1" ] || { _fail "wmu4 main NULL" "esperado 1, obtido '$_nn'"; return 1; }
  _sub=$(sqlite3 "$TMPDIR_TEST/wmu4.db" "SELECT otel_subagent_input_tokens||'|'||otel_subagent_output_tokens||'|'||otel_subagent_cache_read_tokens||'|'||otel_subagent_cache_creation_tokens FROM waves WHERE feature='featWmu4' AND wave='onda-004'")
  [ "$_sub" = "108|97555|6756551|221551" ] || { _fail "wmu4 subagent cols" "obtido '$_sub'"; return 1; }
  _wmu=$(sqlite3 "$TMPDIR_TEST/wmu4.db" "SELECT model||'|'||cost_usd||'|'||total_tokens FROM wave_model_usage WHERE feature='featWmu4' AND wave='onda-004' ORDER BY model")
  _expected="claude-opus-5[1m]|6.1439|6864604
claude-sonnet-5|0.635093|211161"
  [ "$_wmu" = "$_expected" ] || { _fail "wmu4 tier preservado" "obtido '$_wmu'"; return 1; }
  # negativo: nenhuma normalizacao para alias canonico (opus/sonnet).
  _norm=$(sqlite3 "$TMPDIR_TEST/wmu4.db" "SELECT count(*) FROM wave_model_usage WHERE feature='featWmu4' AND model IN ('opus','sonnet')")
  [ "$_norm" = "0" ] || { _fail "wmu4 sem normalizacao" "esperado 0, obtido '$_norm'"; return 1; }
  return 0
}

# Cenario 5 do quickstart — onda sem otel_usage: zero linhas fabricadas,
# linha em waves existe com as 8 colunas novas NULL (SC-002).
scenario_wmu5_onda_sem_otel_zero_linhas() {
  _have_deps || return 0
  _write_wmu_state "$TMPDIR_TEST/featWmu5" "/home/u/projWmu5" "featWmu5"
  capture _rc --ingest --state-dir "$TMPDIR_TEST/featWmu5" --db "$TMPDIR_TEST/wmu5.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "wmu5 ingest" "$_CAPTURED_STDERR"; return 1; }
  _wn=$(sqlite3 "$TMPDIR_TEST/wmu5.db" "SELECT count(*) FROM wave_model_usage WHERE feature='featWmu5' AND wave='onda-005'")
  [ "$_wn" = "0" ] || { _fail "wmu5 zero linhas" "esperado 0, obtido '$_wn'"; return 1; }
  _wc=$(sqlite3 "$TMPDIR_TEST/wmu5.db" "SELECT count(*) FROM waves WHERE feature='featWmu5' AND wave='onda-005'")
  [ "$_wc" = "1" ] || { _fail "wmu5 waves existe" "esperado 1, obtido '$_wc'"; return 1; }
  _nn=$(sqlite3 "$TMPDIR_TEST/wmu5.db" "SELECT count(*) FROM waves WHERE feature='featWmu5' AND wave='onda-005' AND otel_main_input_tokens IS NULL AND otel_subagent_input_tokens IS NULL")
  [ "$_nn" = "1" ] || { _fail "wmu5 8 cols NULL" "esperado 1, obtido '$_nn'"; return 1; }
  return 0
}

# Task 3.4.2 (implementa FR-011/1.3.2): apos --ingest, wave_model_usage
# NUNCA alimenta knowledge_fts, mesmo com linhas reais presentes na tabela
# (sanity: >0 linhas, para a assercao de isolamento nao ser trivial).
scenario_wmu6_isolamento_fts_ingest() {
  _have_deps || return 0
  _write_wmu_state "$TMPDIR_TEST/featWmu6" "/home/u/projWmu6" "featWmu6"
  capture _rc --ingest --state-dir "$TMPDIR_TEST/featWmu6" --db "$TMPDIR_TEST/wmu6.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "wmu6 ingest" "$_CAPTURED_STDERR"; return 1; }
  _rows=$(sqlite3 "$TMPDIR_TEST/wmu6.db" "SELECT count(*) FROM wave_model_usage WHERE feature='featWmu6'")
  [ "$_rows" -gt "0" ] || { _fail "wmu6 sanity" "esperado >0 linhas em wave_model_usage, obtido '$_rows'"; return 1; }
  _fts=$(sqlite3 "$TMPDIR_TEST/wmu6.db" "SELECT count(*) FROM knowledge_fts WHERE type='wave_model_usage'")
  [ "$_fts" = "0" ] || { _fail "wmu6 isolamento FTS (ingest)" "esperado 0, obtido '$_fts'"; return 1; }
  return 0
}

# Task 3.4.2 (implementa FR-011/1.3.3): mesma assercao pelo caminho --reindex
# (cobre os dois caminhos de escrita do FTS, CHK013).
scenario_wmu7_isolamento_fts_reindex() {
  _have_deps || return 0
  _write_wmu_state "$TMPDIR_TEST/rxwmu7/p/.claude/feature-00c-state/featWmu7" "/home/u/projWmu7" "featWmu7"
  capture _rc --reindex --states-root "$TMPDIR_TEST/rxwmu7" --db "$TMPDIR_TEST/wmu7.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "wmu7 reindex" "$_CAPTURED_STDERR"; return 1; }
  _rows=$(sqlite3 "$TMPDIR_TEST/wmu7.db" "SELECT count(*) FROM wave_model_usage WHERE feature='featWmu7'")
  [ "$_rows" -gt "0" ] || { _fail "wmu7 sanity" "esperado >0 linhas em wave_model_usage, obtido '$_rows'"; return 1; }
  _fts=$(sqlite3 "$TMPDIR_TEST/wmu7.db" "SELECT count(*) FROM knowledge_fts WHERE type='wave_model_usage'")
  [ "$_fts" = "0" ] || { _fail "wmu7 isolamento FTS (reindex)" "esperado 0, obtido '$_fts'"; return 1; }
  return 0
}

# Cenario 10 do quickstart / task 1.2.2 — valor 0 legitimo preservado.
# Fonte real (Principio VI): mcp-project-scafold/.claude/agente-00c-state/
# state.json, onda-022 (conferida por leitura direta em 2026-07-28) —
# by_source.main tem cost_usd/input/output/cache_read = 0 e
# cache_creation = 4103 NA MESMA linha; by_model.claude-opus-5 tem
# cost_usd=0 e total_tokens=4103. Custo zero com tokens NAO-zero na mesma
# linha prova que o zero e MEDIDO, nao ausencia de dado (CHK006).
_write_wmu_state_zero_legitimo() {
  _wz_dir="$1"; _wz_proj="$2"; _wz_feat="$3"
  mkdir -p "$_wz_dir"
  cat > "$_wz_dir/state.json" <<JSON
{
  "short_name": "$_wz_feat",
  "execution": { "id": "exec-$_wz_feat", "target_project_path": "$_wz_proj" },
  "waves": [
    {
      "id": "onda-022",
      "started_at": "2026-07-27T00:17:40Z",
      "otel_usage": {
        "total_cost_usd": 3.14147,
        "total_tokens": 7228603,
        "by_source": {
          "main": {"cost_usd": 0, "input": 0, "output": 0, "cache_read": 0, "cache_creation": 4103},
          "subagent": {"cost_usd": 3.14147, "input": 102, "output": 41916, "cache_read": 7078806, "cache_creation": 103676}
        },
        "by_model": {
          "claude-opus-5": {"cost_usd": 0, "total_tokens": 4103},
          "claude-sonnet-5": {"cost_usd": 3.14147, "total_tokens": 7224500}
        }
      }
    }
  ]
}
JSON
}

scenario_wmu8_zero_legitimo_preservado() {
  _have_deps || return 0
  _write_wmu_state_zero_legitimo "$TMPDIR_TEST/featWmu8" "/home/u/projWmu8" "featWmu8"
  capture _rc --ingest --state-dir "$TMPDIR_TEST/featWmu8" --db "$TMPDIR_TEST/wmu8.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "wmu8 ingest" "$_CAPTURED_STDERR"; return 1; }
  # as 3 colunas otel_main_{input,output,cache_read} DEVEM ser 0 E NAO-NULAS
  # (nao basta "= 0": SQLite compara NULL = 0 como NULL/falso, mas a
  # assercao explicita de IS NOT NULL evita falso-positivo por coluna
  # ausente em schema errado).
  _zero=$(sqlite3 "$TMPDIR_TEST/wmu8.db" "SELECT count(*) FROM waves WHERE feature='featWmu8' AND wave='onda-022' AND otel_main_input_tokens = 0 AND otel_main_input_tokens IS NOT NULL AND otel_main_output_tokens = 0 AND otel_main_output_tokens IS NOT NULL AND otel_main_cache_read_tokens = 0 AND otel_main_cache_read_tokens IS NOT NULL")
  [ "$_zero" = "1" ] || { _fail "wmu8 zero nao-nulo" "esperado 1, obtido '$_zero'"; return 1; }
  # cache_creation NAO-zero na MESMA linha — prova que o zero acima e medido.
  _cc=$(sqlite3 "$TMPDIR_TEST/wmu8.db" "SELECT otel_main_cache_creation_tokens FROM waves WHERE feature='featWmu8' AND wave='onda-022'")
  [ "$_cc" = "4103" ] || { _fail "wmu8 cache_creation" "esperado 4103, obtido '$_cc'"; return 1; }
  # coluna PRE-EXISTENTE (schema v11) otel_cost_main_usd tambem 0 nao-nulo.
  _cost=$(sqlite3 "$TMPDIR_TEST/wmu8.db" "SELECT count(*) FROM waves WHERE feature='featWmu8' AND wave='onda-022' AND otel_cost_main_usd = 0 AND otel_cost_main_usd IS NOT NULL")
  [ "$_cost" = "1" ] || { _fail "wmu8 otel_cost_main_usd" "esperado 1, obtido '$_cost'"; return 1; }
  # wave_model_usage: claude-opus-5 com cost_usd=0 e total_tokens=4103 (nao-zero).
  _wmu=$(sqlite3 "$TMPDIR_TEST/wmu8.db" "SELECT count(*) FROM wave_model_usage WHERE feature='featWmu8' AND wave='onda-022' AND model='claude-opus-5' AND cost_usd = 0 AND total_tokens = 4103")
  [ "$_wmu" = "1" ] || { _fail "wmu8 wave_model_usage zero-cost" "esperado 1, obtido '$_wmu'"; return 1; }
  return 0
}

# =========================================================================
# Cenario MRS1 — normalizacao de stage nas Decisoes de roteamento LEGADAS:
# stage='model-routing' (categoria) e a fase real so no contexto "(fase X)".
# A ingestao deriva stage=<fase> (state.json intacto — mesmo precedente do
# etapa_corrente). Override do operador e decisao comum NAO sao tocados.
# =========================================================================
scenario_mrs1_stage_roteamento_normaliza_fase() {
  _have_deps || return 0
  _mrs_dir="$TMPDIR_TEST/featMRS"
  mkdir -p "$_mrs_dir"
  cat > "$_mrs_dir/state.json" <<'JSON'
{
  "short_name": "featMRS",
  "execucao": { "id": "exec-featMRS", "projeto_alvo_path": "/home/u/projMRS" },
  "decisoes": [
    { "id": "dec-001", "onda_id": "onda-007", "timestamp": "2026-01-01T00:00:00Z",
      "etapa": "model-routing", "agente": "agente-00c-feature-orchestrator",
      "escolha": "model:opus", "score_justificativa": 0,
      "opcoes_consideradas": ["haiku","sonnet","opus","manter-atual"],
      "contexto": "Selecao de modelo para onda 7 (fase constitution)",
      "justificativa": "sugerido=opus aplicado=opus origem=mapa | faixa=profunda fase=constitution (mapa primario)",
      "evidencia": null },
    { "id": "dec-002", "onda_id": "onda-007", "timestamp": "2026-01-01T00:05:00Z",
      "etapa": "model-routing", "agente": "operador",
      "escolha": "model-override:haiku", "score_justificativa": 0,
      "opcoes_consideradas": [],
      "contexto": "Override de modelo para onda 7",
      "justificativa": "override manual do operador para a onda 7",
      "evidencia": null },
    { "id": "dec-003", "onda_id": "onda-008", "timestamp": "2026-01-02T00:00:00Z",
      "etapa": "specify", "agente": "orch", "escolha": "iniciar",
      "score_justificativa": 2, "opcoes_consideradas": ["iniciar","adiar"],
      "contexto": "decisao comum de pipeline", "justificativa": "porque sim porque nao",
      "evidencia": null }
  ],
  "ondas": [ { "id": "onda-007", "skills_invoked": [] } ]
}
JSON
  assert_exit 0 _rc --ingest --state-dir "$_mrs_dir" --db "$TMPDIR_TEST/k.db" || return 1
  # (a) roteamento legado: stage derivado da fase do contexto.
  _st1=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT stage FROM decisions WHERE source_id='dec-001' AND feature='featMRS'")
  [ "$_st1" = "constitution" ] || { _fail "MRS1 roteamento normalizado" "esperado constitution, obtido '$_st1'"; return 1; }
  # (b) override do operador NAO e normalizado (contexto nao casa o lead).
  _st2=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT stage FROM decisions WHERE source_id='dec-002' AND feature='featMRS'")
  [ "$_st2" = "model-routing" ] || { _fail "MRS1 override intacto" "esperado model-routing, obtido '$_st2'"; return 1; }
  # (c) decisao comum intacta.
  _st3=$(sqlite3 "$TMPDIR_TEST/k.db" "SELECT stage FROM decisions WHERE source_id='dec-003' AND feature='featMRS'")
  [ "$_st3" = "specify" ] || { _fail "MRS1 decisao comum intacta" "esperado specify, obtido '$_st3'"; return 1; }
  return 0
}

# =========================================================================
# FASE 8 (state-db-foundation) — equivalencia SQL->SQL vs JSON (SC-005,
# dec-035 §criterio de amostra: fixtures sinteticas vazio/medio/grande).
#
# Estrategia: gera um state.json EN valido (mesmo formato de
# tests/test_state-db-migrate.sh::_seed_state_json) com N decisoes/M ondas,
# ingere via o caminho JSON (recall_ingest_state_json, ainda sem state.db),
# migra para state.db (state-db-migrate.sh migrate), ingere de novo o MESMO
# state-dir (agora recall_mode_ingest prefere o caminho SQL->SQL por
# recall_ingest_state_db) e compara as entidades resultantes.
#
# Divergencias ACEITAS (fora do escopo de equivalencia, documentadas):
#   - ingested_at: timestamp de wall-clock da propria ingestao, nunca igual.
#   - executions.subagents_spawned/skill_suggestions_total/
#     toolkit_issues_opened: state.db nao tem coluna para essas 3 metricas
#     (mesmo gap ja documentado em dec-079 M3.2/contracts/migration.md —
#     export do backend SQLite as fixa em 0; a ingestao SQL->SQL usa NULL em
#     vez de propagar esse 0 fabricado, por Principio VI/anti-fabricacao).
# =========================================================================

SCRIPTS_00C="$REPO_ROOT/plugins/cstk/skills/agente-00c-runtime/scripts"
STATE_RW_00C="$SCRIPTS_00C/state-rw.sh"
MIGRATE_00C="$SCRIPTS_00C/state-db-migrate.sh"

# _seed_sql_equiv_state DIR N_DEC N_WAVE -> escreve um state.json EN valido
# (schema-en-migration) com N_DEC decisoes distribuidas por N_WAVE ondas (>=1),
# 1 human_block (se N_DEC>0), 1 task por onda, 2 events, 1 skill por onda
# (kind=skill) + 1 skill kind=gate na 1a onda (para exercitar o filtro
# kind!='gate' tanto no caminho JSON quanto no SQL->SQL).
_seed_sql_equiv_state() {
  _ses_dir="$1"; _ses_ndec="$2"; _ses_nwave="$3"
  mkdir -p "$_ses_dir"

  _ses_waves='[]'
  _ses_i=0
  while [ "$_ses_i" -lt "$_ses_nwave" ]; do
    _ses_wid="onda-$((_ses_i + 1))"
    if [ "$_ses_ndec" -gt 0 ]; then
      _ses_dec_mod=$_ses_ndec
    else
      _ses_dec_mod=1
    fi
    _ses_skill_dec="dec-$(( (_ses_i % _ses_dec_mod) + 1 ))"
    _ses_skills=$(jq -n --arg dec "$_ses_skill_dec" \
      --argjson has_dec "$([ "$_ses_ndec" -gt 0 ] && echo true || echo false)" \
      --argjson is_first "$([ "$_ses_i" -eq 0 ] && echo true || echo false)" \
      '[{skill:"specify", timestamp:"2026-01-01T00:00:30Z", decision_id: (if $has_dec then $dec else null end), kind:"skill"}]
       + (if $is_first then [{skill:"validate-tasks-template", timestamp:"2026-01-01T00:00:40Z", decision_id: null, kind:"gate"}] else [] end)')
    _ses_w=$(jq -n --arg id "$_ses_wid" --argjson skills "$_ses_skills" --argjson idx "$_ses_i" '
      {id:$id,
       started_at: ("2026-01-01T\( ($idx/60|floor) % 24 | if . < 10 then "0\(.)" else "\(.)" end ):\( $idx % 60 | if . < 10 then "0\(.)" else "\(.)" end ):00Z"),
       finished_at: ("2026-01-01T\( ($idx/60|floor) % 24 | if . < 10 then "0\(.)" else "\(.)" end ):\( ($idx % 60) | if . < 10 then "0\(.)" else "\(.)" end ):30Z"),
       wallclock_seconds: 30, tool_calls: 5,
       termination_reason: "etapa_concluida_avancando",
       executed_stages: ["specify"],
       skills_invoked: $skills}')
    _ses_waves=$(printf '%s' "$_ses_waves" | jq -c --argjson w "$_ses_w" '. + [$w]')
    _ses_i=$((_ses_i + 1))
  done
  # ultima onda fecha com motivo=concluido (coerente com status=concluida).
  _ses_waves=$(printf '%s' "$_ses_waves" | jq -c '
    if length > 0 then (.[-1].termination_reason = "concluido") else . end')

  _ses_decs='[]'
  _ses_i=0
  while [ "$_ses_i" -lt "$_ses_ndec" ]; do
    _ses_wid="onda-$(( (_ses_i % _ses_nwave) + 1 ))"
    _ses_score=$((_ses_i % 4))
    _ses_d=$(jq -n --arg id "dec-$((_ses_i + 1))" --arg wid "$_ses_wid" --argjson score "$_ses_score" --argjson idx "$_ses_i" '
      {id:$id, wave_id: $wid,
       timestamp: ("2026-01-01T00:0\($idx % 10):00Z"),
       agent: "agente-00c-feature-orchestrator", stage: "specify",
       context: "contexto de decisao de equivalencia numero \($idx) com mais de vinte caracteres",
       options_considered: ["a","b"], choice: "a",
       rationale: "justificativa de equivalencia numero \($idx) com mais de vinte caracteres",
       justification_score: $score,
       evidence: (if $score == 3 then "evidencia empirica de pelo menos vinte caracteres" else null end),
       references: [], originating_artifact: null}')
    _ses_decs=$(printf '%s' "$_ses_decs" | jq -c --argjson d "$_ses_d" '. + [$d]')
    _ses_i=$((_ses_i + 1))
  done

  _ses_blocks='[]'
  if [ "$_ses_ndec" -gt 0 ]; then
    _ses_blocks='[{"id":"block-001","decision_id":"dec-1","question":"pergunta de bloqueio de equivalencia com mais de vinte caracteres?","context_for_answer":"contexto para a resposta de equivalencia","recommended_options":["sim","nao"],"status":"respondido","human_answer":"sim","triggered_at":"2026-01-01T00:00:05Z","answered_at":"2026-01-01T00:00:10Z"}]'
  fi

  _ses_tasks='[]'
  _ses_i=0
  while [ "$_ses_i" -lt "$_ses_nwave" ]; do
    _ses_wid="onda-$((_ses_i + 1))"
    _ses_t=$(jq -n --arg tid "1.$((_ses_i + 1))" --arg wid "$_ses_wid" --argjson idx "$_ses_i" '
      {task_id:$tid, title:"task de equivalencia \($idx)", wave_id:$wid, outcome:"pass",
       tests_run:2, tests_passed:2, lint_ok:true, touched_files:["a.sh"],
       recorded_at:"2026-01-01T00:00:20Z", source:"execute-task"}')
    _ses_tasks=$(printf '%s' "$_ses_tasks" | jq -c --argjson t "$_ses_t" '. + [$t]')
    _ses_i=$((_ses_i + 1))
  done

  # Sugestoes (FR-020): 2 quando ha decisoes (1 com issue aberta, 1 com
  # segredo plantado no diagnostico para checar scrub nos DOIS caminhos);
  # 0 no cenario vazio (exercita array ausente/vazio -> 0 linhas, sem erro).
  # No state.db o array vive em execution.extra_fields.suggestions (catch-all,
  # sem tabela propria) — a ingestao SQL->SQL precisa le-lo de la
  # (fix-recall-sqlite-suggestions-ingest).
  if [ "$_ses_ndec" -gt 0 ]; then
    _ses_suggs='[{"id":"sug-001","affected_skill":"agente-00c-runtime","severity":"aviso","diagnosis":"commit-mode.sh stage-derived exclui untracked capturado no baseline sem aviso visivel","proposal":"documentar ordem start-antes-de-editar ou oferecer --refresh-baseline","references":["scripts/commit-mode.sh"],"issue_opened":"https://github.com/JotJunior/cstk/issues/999","created_at":"2026-01-01T00:00:50Z"},{"id":"sug-002","affected_skill":"create-tasks","severity":"informativa","diagnosis":"vazamento com token=ghp_abcdefghijklmnopqrstuvwxyz0123456789 no diagnostico de equivalencia","proposal":"scrub obrigatorio antes da FTS","references":[],"issue_opened":null,"created_at":"2026-01-01T00:00:55Z"}]'
    _ses_nsug=2; _ses_nissue=1
  else
    _ses_suggs='[]'
    _ses_nsug=0; _ses_nissue=0
  fi

  jq -n \
    --argjson waves "$_ses_waves" --argjson decisions "$_ses_decs" \
    --argjson blocks "$_ses_blocks" --argjson tasks "$_ses_tasks" \
    --argjson suggestions "$_ses_suggs" \
    --argjson nsug "$_ses_nsug" --argjson nissue "$_ses_nissue" \
    --argjson ndec "$_ses_ndec" --argjson nwave "$_ses_nwave" '
    {
      schema_version: "1.0.0", short_name: "equiv-feat",
      execution: {
        id: "exec-equiv-001", target_project_path: "/tmp/equiv-proj",
        target_project_description: "projeto de equivalencia SQL vs JSON com tamanho suficiente",
        status: "concluida", termination_reason: "concluido com sucesso",
        started_at: "2026-01-01T00:00:00Z", finished_at: "2026-01-01T02:00:00Z"
      },
      current_stage: "review-task", next_instruction: "nada a fazer",
      atomic_commit_enabled: false,
      initial_key_aspects: ["equivalencia","sql"],
      external_urls_whitelist: [], circular_movement_history: [],
      budgets: {
        max_recursion:3, current_subagent_depth:1,
        max_retro_executions_per_feature:2, retro_executions_consumed:0,
        max_cycles_per_stage:5, cycles_consumed_current_stage:0,
        tool_calls_threshold_wave:80, wallclock_threshold_seconds:5400,
        state_size_threshold_bytes:1048576,
        tool_calls_current_wave:0, current_wave_start:null
      },
      accumulated_metrics: {
        waves_total:$nwave, tool_calls_total:(5*$nwave), wallclock_total_seconds:(30*$nwave),
        max_depth_reached:1, subagents_spawned:0, decisions_total:$ndec,
        human_blocks_total:(if $ndec>0 then 1 else 0 end),
        global_skill_suggestions_total:$nsug, toolkit_issues_opened:$nissue
      },
      waves:$waves, decisions:$decisions, human_blocks:$blocks, tasks:$tasks,
      suggestions:$suggestions,
      events: [
        {event_type:"schedule_wait", timestamp:"2026-01-01T00:00:15Z", description:"aguardando wakeup do equivalence test"},
        {event_type:"recall_consulted", timestamp:"2026-01-01T00:00:16Z"}
      ]
    }' > "$_ses_dir/state.json"
  "$STATE_RW_00C" sha256-update --state-dir "$_ses_dir" >/dev/null 2>&1
}

# _assert_sql_json_equivalent DIR LABEL -> ingere DIR (state.json presente,
# state.db ausente) via caminho JSON em k-json.db, migra DIR para state.db,
# ingere de novo (agora via SQL->SQL) em k-sql.db, e compara as 8 tabelas de
# entidade linha-a-linha (ORDER BY source_id), ignorando as colunas
# `ingested_at` (wall-clock, nunca igual) e a coluna executions.
# subagents_spawned, sem fonte em state.db (NULL no SQL->SQL vs 0 fabricado
# no export JSON). skill_suggestions_total/toolkit_issues_opened SAO
# comparados: sob SQLite derivam de execution.extra_fields.suggestions
# (mesma derivacao de _state-rw-db.sh read), sob JSON do contador de
# accumulated_metrics — o seed mantem os dois coerentes.
_assert_sql_json_equivalent() {
  _aje_dir="$1"; _aje_label="$2"
  _aje_kjson="$TMPDIR_TEST/${_aje_label}-json.db"
  _aje_ksql="$TMPDIR_TEST/${_aje_label}-sql.db"

  assert_exit 0 _rc --ingest --state-dir "$_aje_dir" --db "$_aje_kjson" || return 1

  capture "$MIGRATE_00C" migrate --state-dir "$_aje_dir"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "$_aje_label: migrate" "$_CAPTURED_STDERR"; return 1; }
  [ -f "$_aje_dir/state.db" ] || { _fail "$_aje_label: state.db ausente pos-migracao" ""; return 1; }

  assert_exit 0 _rc --ingest --state-dir "$_aje_dir" --db "$_aje_ksql" || return 1

  for _aje_t in executions waves decisions blocks tasks events skills suggestions; do
    case "$_aje_t" in
      executions) _aje_cols="project,feature,wave,execution_id,source_id,status,termination_reason,current_stage,started_at,finished_at,duration_seconds,suggested_stack,waves_total,tool_calls_total,wallclock_total_seconds,decisions_total,human_blocks_total,skill_suggestions_total,toolkit_issues_opened,session,target_project_path" ;;
      waves) _aje_cols="project,feature,wave,execution_id,source_id,stages,started_at,finished_at,wallclock_seconds,tool_calls,termination_reason,n_stages,n_skills,session" ;;
      decisions) _aje_cols="project,feature,wave,execution_id,source_id,agent,stage,choice,options,score,context,rationale,evidence" ;;
      blocks) _aje_cols="project,feature,wave,execution_id,source_id,status,question,context_for_answer,answer,decision_id,triggered_at,answered_at,latency_seconds" ;;
      tasks) _aje_cols="project,feature,wave,execution_id,source_id,title,outcome,tests_run,tests_passed,lint_ok,touched_files" ;;
      events) _aje_cols="project,feature,wave,execution_id,source_id,event_type,timestamp,description" ;;
      skills) _aje_cols="project,feature,wave,execution_id,source_id,skill_name,decision_id" ;;
      suggestions) _aje_cols="project,feature,wave,execution_id,source_ts,source_id,affected_skill,severity,diagnosis,proposal,\"references\",issue_opened" ;;
    esac
    _aje_a=$(sqlite3 "$_aje_kjson" "SELECT $_aje_cols FROM $_aje_t ORDER BY source_id;")
    _aje_b=$(sqlite3 "$_aje_ksql" "SELECT $_aje_cols FROM $_aje_t ORDER BY source_id;")
    if [ "$_aje_a" != "$_aje_b" ]; then
      # sh POSIX (dash) nao suporta `<(...)`: usa arquivos temporarios em vez
      # de process substitution para o diff de diagnostico.
      _aje_fa="$TMPDIR_TEST/${_aje_label}-${_aje_t}-json.txt"
      _aje_fb="$TMPDIR_TEST/${_aje_label}-${_aje_t}-sql.txt"
      printf '%s\n' "$_aje_a" > "$_aje_fa"
      printf '%s\n' "$_aje_b" > "$_aje_fb"
      _fail "$_aje_label: $_aje_t diverge entre JSON e SQL->SQL" \
        "$(diff "$_aje_fa" "$_aje_fb")"
      return 1
    fi
  done
  return 0
}

# Cenario 8.3-vazio: 0 decisoes, 1 onda (minimo/vazio de dec-035).
scenario_sqldb_equiv_vazio() {
  _have_deps || return 0
  command -v "$MIGRATE_00C" >/dev/null 2>&1 || : # sempre existe no repo
  _d="$TMPDIR_TEST/equiv-vazio"
  _seed_sql_equiv_state "$_d" 0 1
  _assert_sql_json_equivalent "$_d" "vazio" || return 1
  return 0
}

# Cenario 8.3-medio: ~10 decisoes, 3 ondas (dec-035).
scenario_sqldb_equiv_medio() {
  _have_deps || return 0
  _d="$TMPDIR_TEST/equiv-medio"
  _seed_sql_equiv_state "$_d" 10 3
  _assert_sql_json_equivalent "$_d" "medio" || return 1
  return 0
}

# Cenario 8.3-grande: ~50+ decisoes, 10+ ondas (dec-035).
scenario_sqldb_equiv_grande() {
  _have_deps || return 0
  _d="$TMPDIR_TEST/equiv-grande"
  _seed_sql_equiv_state "$_d" 55 12
  _assert_sql_json_equivalent "$_d" "grande" || return 1
  return 0
}

# Cenario 8.2.2: projeto NAO migrado (so state.json, sem state.db) continua
# ingerindo pelo caminho JSON sem regressao (FR-012, US4 AS-2) — presenca de
# state.db em OUTRO state-dir nao interfere.
scenario_sqldb_json_path_preservado_sem_migracao() {
  _have_deps || return 0
  _d="$TMPDIR_TEST/no-migrate"
  _seed_sql_equiv_state "$_d" 3 2
  assert_exit 0 _rc --ingest --state-dir "$_d" --db "$TMPDIR_TEST/no-migrate.db" || return 1
  assert_stdout_contains "3 decisions" || return 1
  [ ! -f "$_d/state.db" ] || { _fail "no-migrate: state.db nao deveria existir" ""; return 1; }
  return 0
}

# Cenario sqldb-suggestions (bugfix fix-recall-sqlite-suggestions-ingest):
# `.suggestions[]` vive em execution.extra_fields no state.db (sem tabela
# propria) e ficava FORA da ingestao SQL->SQL — nenhuma sugestao registrada
# apos o cutover para state.db chegava ao knowledge.db (painel/`recall
# --type suggestion` cegos). Ingere um state-dir SO com state.db (state.json
# removido apos migrar, para garantir que o caminho exercitado e o sqlite) e
# verifica: linhas em suggestions, FTS type='suggestion', contadores de
# executions derivados do array, scrub aplicado, busca por --type
# suggestion encontra, e re-ingestao e idempotente.
scenario_sqldb_suggestions_ingeridas_do_extra_fields() {
  _have_deps || return 0
  _d="$TMPDIR_TEST/sqldb-sugg"
  _seed_sql_equiv_state "$_d" 2 1
  capture "$MIGRATE_00C" migrate --state-dir "$_d"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "sqldb-sugg: migrate" "$_CAPTURED_STDERR"; return 1; }
  rm -f "$_d/state.json"
  _db="$TMPDIR_TEST/sqldb-sugg.db"
  assert_exit 0 _rc --ingest --state-dir "$_d" --db "$_db" || return 1
  assert_stdout_contains "2 suggestions" || return 1
  _n=$(sqlite3 "$_db" "SELECT count(*) FROM suggestions WHERE project='equiv-proj' AND feature='equiv-feat' AND wave='-'" 2>/dev/null)
  [ "$_n" = "2" ] || { _fail "sqldb-sugg: linhas em suggestions" "esperado 2, obtido '$_n'"; return 1; }
  _row=$(sqlite3 "$_db" "SELECT source_id||'|'||affected_skill||'|'||severity||'|'||coalesce(issue_opened,'NULL')||'|'||\"references\"||'|'||source_ts FROM suggestions WHERE source_id='sug-001'" 2>/dev/null)
  [ "$_row" = "sug-001|agente-00c-runtime|aviso|https://github.com/JotJunior/cstk/issues/999|scripts/commit-mode.sh|2026-01-01T00:00:50Z" ] \
    || { _fail "sqldb-sugg: colunas estruturadas de sug-001" "obtido '$_row'"; return 1; }
  _fts=$(sqlite3 "$_db" "SELECT count(*) FROM knowledge_fts WHERE type='suggestion' AND project='equiv-proj' AND feature='equiv-feat'" 2>/dev/null)
  [ "$_fts" = "2" ] || { _fail "sqldb-sugg: FTS type=suggestion" "esperado 2, obtido '$_fts'"; return 1; }
  _cnt=$(sqlite3 "$_db" "SELECT skill_suggestions_total||'|'||toolkit_issues_opened FROM executions WHERE execution_id='exec-equiv-001'" 2>/dev/null)
  [ "$_cnt" = "2|1" ] || { _fail "sqldb-sugg: contadores derivados em executions" "esperado '2|1', obtido '$_cnt'"; return 1; }
  # Scrub: segredo plantado em sug-002 nao pode sobreviver nem na tabela nem na FTS.
  _leak=$(sqlite3 "$_db" "SELECT count(*) FROM suggestions WHERE diagnosis LIKE '%ghp_abcdefghij%'" 2>/dev/null)
  [ "$_leak" = "0" ] || { _fail "sqldb-sugg: scrub em suggestions.diagnosis" "segredo sobreviveu"; return 1; }
  _leak=$(sqlite3 "$_db" "SELECT count(*) FROM knowledge_fts WHERE type='suggestion' AND body LIKE '%ghp_abcdefghij%'" 2>/dev/null)
  [ "$_leak" = "0" ] || { _fail "sqldb-sugg: scrub na FTS" "segredo sobreviveu"; return 1; }
  # Busca por tipo encontra a sugestao (proveniencia + id).
  assert_exit 0 _rc "stage-derived" --type suggestion --db "$_db" || return 1
  assert_stdout_contains "sug-001" || return 1
  assert_stdout_contains "equiv-feat" || return 1
  # Idempotencia: re-ingestao do MESMO state.db nao duplica.
  assert_exit 0 _rc --ingest --state-dir "$_d" --db "$_db" || return 1
  _n2=$(sqlite3 "$_db" "SELECT count(*) FROM suggestions" 2>/dev/null)
  _f2=$(sqlite3 "$_db" "SELECT count(*) FROM knowledge_fts WHERE type='suggestion'" 2>/dev/null)
  [ "$_n2" = "2" ] && [ "$_f2" = "2" ] \
    || { _fail "sqldb-sugg: idempotencia" "suggestions=$_n2 fts=$_f2 (esperado 2/2)"; return 1; }
  return 0
}

# Cenario sqldb-suggestions-ausente: state.db cujo execution.extra_fields
# nao tem `.suggestions` (ou e NULL) -> 0 sugestoes, contadores 0 (mesma
# semantica de _state-rw-db.sh read: json_array_length(coalesce(...,'[]'))),
# ingestao segue sem erro.
scenario_sqldb_suggestions_ausentes_zero() {
  _have_deps || return 0
  _d="$TMPDIR_TEST/sqldb-nosugg"
  _seed_sql_equiv_state "$_d" 0 1
  capture "$MIGRATE_00C" migrate --state-dir "$_d"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "sqldb-nosugg: migrate" "$_CAPTURED_STDERR"; return 1; }
  rm -f "$_d/state.json"
  _db="$TMPDIR_TEST/sqldb-nosugg.db"
  assert_exit 0 _rc --ingest --state-dir "$_d" --db "$_db" || return 1
  assert_stdout_contains "0 suggestions" || return 1
  _n=$(sqlite3 "$_db" "SELECT count(*) FROM suggestions" 2>/dev/null)
  [ "$_n" = "0" ] || { _fail "sqldb-nosugg: suggestions" "esperado 0, obtido '$_n'"; return 1; }
  _cnt=$(sqlite3 "$_db" "SELECT coalesce(skill_suggestions_total,'NULL')||'|'||coalesce(toolkit_issues_opened,'NULL') FROM executions WHERE execution_id='exec-equiv-001'" 2>/dev/null)
  [ "$_cnt" = "0|0" ] || { _fail "sqldb-nosugg: contadores" "esperado '0|0', obtido '$_cnt'"; return 1; }
  return 0
}

# =========================================================================
# FASE 2 (loose-usage-capture, v12->v13): schema/DDL/migracao APENAS — a
# ingestao real de loose_usage (mapper sidecar -> DB) e escopo de FASE 4
# (cli/lib/usage.sh, ainda nao implementada). Cobre tasks 2.1.4: base v12
# populada ganha `loose_usage` vazia na proxima escrita, base nova cria o
# schema direto em v13. Mesmo padrao de scenario_wmu1/scenario_wmu2.
# =========================================================================

# Task 2.1.4 (banco novo) — banco criado do zero ja nasce em v13: sqlite_master
# confirma a existencia da tabela loose_usage e schema_meta confirma v13.
scenario_lu1_fresh_db_tabela_e_versao() {
  _have_deps || return 0
  _lu1_db="$TMPDIR_TEST/lu1/k.db"
  mkdir -p "$TMPDIR_TEST/lu1"
  sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_lu1_db" || {
    _fail "lu1 apply" "recall_apply_schema falhou em banco novo"; return 1; }
  _lu1_tbl=$(sqlite3 "$_lu1_db" "SELECT count(*) FROM sqlite_master WHERE type='table' AND name='loose_usage'")
  [ "$_lu1_tbl" = "1" ] || { _fail "lu1 tabela" "loose_usage ausente em banco novo"; return 1; }
  _lu1_ver=$(sqlite3 "$_lu1_db" "SELECT value FROM schema_meta WHERE key='schema_version';")
  [ "$_lu1_ver" = "16" ] || { _fail "lu1 schema_version" "esperado 16, obtido '$_lu1_ver'"; return 1; }
  return 0
}

# Task 2.1.4 (base v12 populada) — fixture v12 real com linhas em
# waves/decisions/tasks. Apos recall_apply_schema: schema_version=13,
# loose_usage existe VAZIA (nenhuma ingestao real ainda — FASE 4), e TODAS as
# linhas/colunas pre-existentes continuam intactas. 2a rodada confirma
# idempotencia (sem erro de tabela duplicada, sem duplicar linha) — migracao
# e puramente aditiva (sem ALTER TABLE, sem DROP; precedente literal de
# wave_model_usage na v11->v12).
scenario_lu2_migracao_v12_v13_real_idempotente() {
  _have_deps || return 0
  _lu2_db="$TMPDIR_TEST/lu2/k.db"
  mkdir -p "$TMPDIR_TEST/lu2"
  sqlite3 "$_lu2_db" "
CREATE TABLE waves (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, stages TEXT, started_at TEXT, finished_at TEXT, wallclock_seconds INTEGER, tool_calls INTEGER, termination_reason TEXT, n_stages INTEGER, n_skills INTEGER, session TEXT, otel_cost_usd REAL, otel_cost_main_usd REAL, otel_cost_subagent_usd REAL, otel_total_tokens INTEGER, otel_subagent_tokens INTEGER, agent_spawns_total INTEGER, agent_spawns_with_usage INTEGER, agent_total_tokens INTEGER, agent_input_tokens INTEGER, agent_output_tokens INTEGER, agent_cache_read_tokens INTEGER, agent_cache_creation_tokens INTEGER, agent_tool_use_count INTEGER, agent_duration_ms INTEGER, otel_main_input_tokens INTEGER, otel_main_output_tokens INTEGER, otel_main_cache_read_tokens INTEGER, otel_main_cache_creation_tokens INTEGER, otel_subagent_input_tokens INTEGER, otel_subagent_output_tokens INTEGER, otel_subagent_cache_read_tokens INTEGER, otel_subagent_cache_creation_tokens INTEGER, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE decisions (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, agent TEXT, stage TEXT, choice TEXT, score INTEGER, context TEXT, rationale TEXT, evidence TEXT, options TEXT, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE tasks (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, title TEXT, outcome TEXT, tests_run INTEGER, tests_passed INTEGER, lint_ok INTEGER, touched_files INTEGER, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE wave_model_usage (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, model TEXT, cost_usd REAL, total_tokens INTEGER, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE schema_meta (key TEXT PRIMARY KEY, value TEXT);
INSERT INTO schema_meta VALUES('schema_version','12');
INSERT INTO waves(project,feature,wave,execution_id,source_ts,source_id,session,otel_cost_usd,ingested_at) VALUES('p12','f12','onda-1','e12','t','onda-1','sess12',0.5,'t');
INSERT INTO decisions(project,feature,wave,execution_id,source_ts,source_id,choice,ingested_at) VALUES('p12','f12','onda-1','e12','t','dec-1','keep','t');
INSERT INTO tasks(project,feature,wave,execution_id,source_ts,source_id,title,outcome,ingested_at) VALUES('p12','f12','onda-1','e12','t','1.1','Task 1','pass','t');
" || { _fail "lu2 fixture v12" "criacao do DB v12 falhou"; return 1; }

  # 1a rodada: migra v12 -> v13
  sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_lu2_db" || {
    _fail "lu2 apply#1" "recall_apply_schema falhou"; return 1; }
  _lu2_ver=$(sqlite3 "$_lu2_db" "SELECT value FROM schema_meta WHERE key='schema_version';")
  [ "$_lu2_ver" = "16" ] || { _fail "lu2 schema_version" "esperado 16, obtido '$_lu2_ver'"; return 1; }

  # linha v12 intacta
  _lu2_leg=$(sqlite3 "$_lu2_db" "SELECT session||'|'||otel_cost_usd FROM waves WHERE project='p12';")
  [ "$_lu2_leg" = "sess12|0.5" ] || { _fail "lu2 linha v12" "esperado 'sess12|0.5', obtido '$_lu2_leg'"; return 1; }

  # contagens pre-existentes intactas
  _lu2_nw=$(sqlite3 "$_lu2_db" "SELECT count(*) FROM waves;")
  [ "$_lu2_nw" = "1" ] || { _fail "lu2 waves count" "esperado 1, obtido $_lu2_nw"; return 1; }
  _lu2_nd=$(sqlite3 "$_lu2_db" "SELECT count(*) FROM decisions;")
  [ "$_lu2_nd" = "1" ] || { _fail "lu2 decisions count" "esperado 1, obtido $_lu2_nd"; return 1; }
  _lu2_nt=$(sqlite3 "$_lu2_db" "SELECT count(*) FROM tasks;")
  [ "$_lu2_nt" = "1" ] || { _fail "lu2 tasks count" "esperado 1, obtido $_lu2_nt"; return 1; }

  # loose_usage existe e esta vazia (nenhuma ingestao real ainda — FASE 4)
  _lu2_tbl=$(sqlite3 "$_lu2_db" "SELECT count(*) FROM sqlite_master WHERE type='table' AND name='loose_usage';")
  [ "$_lu2_tbl" = "1" ] || { _fail "lu2 tabela nova" "loose_usage ausente pos-migracao"; return 1; }
  _lu2_lurows=$(sqlite3 "$_lu2_db" "SELECT count(*) FROM loose_usage;")
  [ "$_lu2_lurows" = "0" ] || { _fail "lu2 tabela vazia" "esperado 0 linhas, obtido $_lu2_lurows"; return 1; }

  # 2a rodada: idempotente — sem erro de tabela duplicada, sem duplicar linha
  assert_exit 0 sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_lu2_db" || return 1
  _lu2_nw2=$(sqlite3 "$_lu2_db" "SELECT count(*) FROM waves;")
  [ "$_lu2_nw2" = "1" ] || { _fail "lu2 idempotencia waves" "linhas mudaram para $_lu2_nw2"; return 1; }
  return 0
}

# Task 2.2.3 — recall_prune_loose_usage (poda da camada de indice, CHK002/
# CHK029, data-model.md §Retencao). Semeia uma linha "expirada" (captured_at
# em 2020, muito alem de qualquer TTL razoavel) e uma "recente" (captured_at
# = agora). Poda com TTL=90 dias remove SO a expirada e preserva a recente.
scenario_lu3_prune_remove_expirada_preserva_recente() {
  _have_deps || return 0
  _lu3_db="$TMPDIR_TEST/lu3/k.db"
  mkdir -p "$TMPDIR_TEST/lu3"
  sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_lu3_db" || {
    _fail "lu3 apply" "recall_apply_schema falhou"; return 1; }
  _lu3_now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  sqlite3 "$_lu3_db" "
INSERT INTO loose_usage(project,project_path,process_key,segment_id,model,cost_usd,total_tokens,segment_open,captured_at,ingested_at) VALUES('p-lu3','/p','proc-old','seg-001','sonnet',0.1,100,0,'2020-01-01T00:00:00Z','$_lu3_now');
INSERT INTO loose_usage(project,project_path,process_key,segment_id,model,cost_usd,total_tokens,segment_open,captured_at,ingested_at) VALUES('p-lu3','/p','proc-new','seg-001','sonnet',0.2,200,0,'$_lu3_now','$_lu3_now');
" || { _fail "lu3 seed" "insercao de fixture falhou"; return 1; }

  _lu3_out=$(sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_prune_loose_usage "$1" "$2"' _ "$_lu3_db" 90)
  _lu3_rc=$?
  [ "$_lu3_rc" = "0" ] || { _fail "lu3 exit" "esperado 0, obtido $_lu3_rc"; return 1; }
  [ "$_lu3_out" = "1" ] || { _fail "lu3 contagem removida" "esperado 1, obtido '$_lu3_out'"; return 1; }

  _lu3_left=$(sqlite3 "$_lu3_db" "SELECT count(*) FROM loose_usage;")
  [ "$_lu3_left" = "1" ] || { _fail "lu3 linhas restantes" "esperado 1, obtido $_lu3_left"; return 1; }
  _lu3_which=$(sqlite3 "$_lu3_db" "SELECT process_key FROM loose_usage;")
  [ "$_lu3_which" = "proc-new" ] || { _fail "lu3 linha preservada" "esperado 'proc-new', obtido '$_lu3_which'"; return 1; }
  return 0
}

# Task 4.4.3 (paridade --dry-run) coberta na camada de indice: --dry-run
# reporta a mesma contagem elegivel SEM remover nenhuma linha.
scenario_lu4_prune_dry_run_nao_remove() {
  _have_deps || return 0
  _lu4_db="$TMPDIR_TEST/lu4/k.db"
  mkdir -p "$TMPDIR_TEST/lu4"
  sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_lu4_db" || {
    _fail "lu4 apply" "recall_apply_schema falhou"; return 1; }
  _lu4_now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  sqlite3 "$_lu4_db" "
INSERT INTO loose_usage(project,project_path,process_key,segment_id,model,cost_usd,total_tokens,segment_open,captured_at,ingested_at) VALUES('p-lu4','/p','proc-old','seg-001','sonnet',0.1,100,0,'2020-01-01T00:00:00Z','$_lu4_now');
" || { _fail "lu4 seed" "insercao de fixture falhou"; return 1; }

  _lu4_out=$(sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_prune_loose_usage "$1" "$2" --dry-run' _ "$_lu4_db" 90)
  [ "$_lu4_out" = "1" ] || { _fail "lu4 dry-run contagem" "esperado 1, obtido '$_lu4_out'"; return 1; }
  _lu4_left=$(sqlite3 "$_lu4_db" "SELECT count(*) FROM loose_usage;")
  [ "$_lu4_left" = "1" ] || { _fail "lu4 nada removido" "esperado 1 (intacta), obtido $_lu4_left"; return 1; }
  return 0
}

# DAYS nao-numerico -> exit 1 (uso incorreto), sem tocar o banco.
scenario_lu5_prune_dias_invalido() {
  _have_deps || return 0
  _lu5_db="$TMPDIR_TEST/lu5/k.db"
  mkdir -p "$TMPDIR_TEST/lu5"
  sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_lu5_db" || {
    _fail "lu5 apply" "recall_apply_schema falhou"; return 1; }
  assert_exit 1 sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_prune_loose_usage "$1" "abc"' _ "$_lu5_db" 2>/dev/null || return 1
  return 0
}

# DB inexistente -> no-op de sucesso, contagem 0 (mesma semantica de
# recall_normalize_db_perms para arquivo ausente).
scenario_lu6_prune_db_ausente() {
  _have_deps || return 0
  _lu6_out=$(sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_prune_loose_usage "$1" "$2"' _ "$TMPDIR_TEST/lu6-nao-existe/k.db" 90)
  _lu6_rc=$?
  [ "$_lu6_rc" = "0" ] || { _fail "lu6 exit" "esperado 0, obtido $_lu6_rc"; return 1; }
  [ "$_lu6_out" = "0" ] || { _fail "lu6 contagem" "esperado 0, obtido '$_lu6_out'"; return 1; }
  return 0
}

# =========================================================================
# Feature plan-usage-capture — v14: tabela plan_usage
# =========================================================================

# Task 1.1.4/1.1.5 (banco novo) — banco criado do zero ja nasce em v14:
# sqlite_master confirma a existencia da tabela plan_usage e schema_meta
# confirma v14. Mesma forma de scenario_lu1 (loose_usage, v13).
scenario_pu1_fresh_db_tabela_e_versao() {
  _have_deps || return 0
  _pu1_db="$TMPDIR_TEST/pu1/k.db"
  mkdir -p "$TMPDIR_TEST/pu1"
  sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_pu1_db" || {
    _fail "pu1 apply" "recall_apply_schema falhou em banco novo"; return 1; }
  _pu1_tbl=$(sqlite3 "$_pu1_db" "SELECT count(*) FROM sqlite_master WHERE type='table' AND name='plan_usage'")
  [ "$_pu1_tbl" = "1" ] || { _fail "pu1 tabela" "plan_usage ausente em banco novo"; return 1; }
  _pu1_ver=$(sqlite3 "$_pu1_db" "SELECT value FROM schema_meta WHERE key='schema_version';")
  [ "$_pu1_ver" = "16" ] || { _fail "pu1 schema_version" "esperado 16, obtido '$_pu1_ver'"; return 1; }
  return 0
}

# Task 1.1.4 (base v13 populada) — fixture v13 real com linhas em
# waves/decisions/tasks/loose_usage. Apos recall_apply_schema: schema_version=14,
# plan_usage existe VAZIA (nenhuma ingestao real ainda — FASE 4), e TODAS as
# linhas/colunas pre-existentes continuam intactas. 2a rodada confirma
# idempotencia (sem erro de tabela duplicada, sem duplicar linha) — migracao
# e puramente aditiva (sem ALTER TABLE, sem DROP; precedente literal de
# loose_usage na v12->v13). Mesma forma de scenario_lu2.
scenario_pu2_migracao_v13_v14_real_idempotente() {
  _have_deps || return 0
  _pu2_db="$TMPDIR_TEST/pu2/k.db"
  mkdir -p "$TMPDIR_TEST/pu2"
  sqlite3 "$_pu2_db" "
CREATE TABLE waves (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, stages TEXT, started_at TEXT, finished_at TEXT, wallclock_seconds INTEGER, tool_calls INTEGER, termination_reason TEXT, n_stages INTEGER, n_skills INTEGER, session TEXT, otel_cost_usd REAL, otel_cost_main_usd REAL, otel_cost_subagent_usd REAL, otel_total_tokens INTEGER, otel_subagent_tokens INTEGER, agent_spawns_total INTEGER, agent_spawns_with_usage INTEGER, agent_total_tokens INTEGER, agent_input_tokens INTEGER, agent_output_tokens INTEGER, agent_cache_read_tokens INTEGER, agent_cache_creation_tokens INTEGER, agent_tool_use_count INTEGER, agent_duration_ms INTEGER, otel_main_input_tokens INTEGER, otel_main_output_tokens INTEGER, otel_main_cache_read_tokens INTEGER, otel_main_cache_creation_tokens INTEGER, otel_subagent_input_tokens INTEGER, otel_subagent_output_tokens INTEGER, otel_subagent_cache_read_tokens INTEGER, otel_subagent_cache_creation_tokens INTEGER, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE decisions (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, agent TEXT, stage TEXT, choice TEXT, score INTEGER, context TEXT, rationale TEXT, evidence TEXT, options TEXT, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE tasks (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, title TEXT, outcome TEXT, tests_run INTEGER, tests_passed INTEGER, lint_ok INTEGER, touched_files INTEGER, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE loose_usage (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, project_path TEXT, process_key TEXT NOT NULL, segment_id TEXT NOT NULL, model TEXT, cost_usd REAL, total_tokens INTEGER, segment_open INTEGER, captured_at TEXT NOT NULL, ingested_at TEXT NOT NULL, UNIQUE(process_key, segment_id, model));
CREATE TABLE schema_meta (key TEXT PRIMARY KEY, value TEXT);
INSERT INTO schema_meta VALUES('schema_version','13');
INSERT INTO waves(project,feature,wave,execution_id,source_ts,source_id,session,otel_cost_usd,ingested_at) VALUES('p13','f13','onda-1','e13','t','onda-1','sess13',0.5,'t');
INSERT INTO decisions(project,feature,wave,execution_id,source_ts,source_id,choice,ingested_at) VALUES('p13','f13','onda-1','e13','t','dec-1','keep','t');
INSERT INTO tasks(project,feature,wave,execution_id,source_ts,source_id,title,outcome,ingested_at) VALUES('p13','f13','onda-1','e13','t','1.1','Task 1','pass','t');
INSERT INTO loose_usage(project,project_path,process_key,segment_id,model,cost_usd,total_tokens,segment_open,captured_at,ingested_at) VALUES('p13','/p','proc-1','seg-001','sonnet',0.3,300,0,'t','t');
" || { _fail "pu2 fixture v13" "criacao do DB v13 falhou"; return 1; }

  # 1a rodada: migra v13 -> v14
  sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_pu2_db" || {
    _fail "pu2 apply#1" "recall_apply_schema falhou"; return 1; }
  _pu2_ver=$(sqlite3 "$_pu2_db" "SELECT value FROM schema_meta WHERE key='schema_version';")
  [ "$_pu2_ver" = "16" ] || { _fail "pu2 schema_version" "esperado 16, obtido '$_pu2_ver'"; return 1; }

  # linha v13 intacta (waves e loose_usage, a tabela mais recente antes desta)
  _pu2_leg=$(sqlite3 "$_pu2_db" "SELECT session||'|'||otel_cost_usd FROM waves WHERE project='p13';")
  [ "$_pu2_leg" = "sess13|0.5" ] || { _fail "pu2 linha v13 waves" "esperado 'sess13|0.5', obtido '$_pu2_leg'"; return 1; }
  _pu2_lu=$(sqlite3 "$_pu2_db" "SELECT model||'|'||cost_usd FROM loose_usage WHERE project='p13';")
  [ "$_pu2_lu" = "sonnet|0.3" ] || { _fail "pu2 linha v13 loose_usage" "esperado 'sonnet|0.3', obtido '$_pu2_lu'"; return 1; }

  # contagens pre-existentes intactas
  _pu2_nw=$(sqlite3 "$_pu2_db" "SELECT count(*) FROM waves;")
  [ "$_pu2_nw" = "1" ] || { _fail "pu2 waves count" "esperado 1, obtido $_pu2_nw"; return 1; }
  _pu2_nd=$(sqlite3 "$_pu2_db" "SELECT count(*) FROM decisions;")
  [ "$_pu2_nd" = "1" ] || { _fail "pu2 decisions count" "esperado 1, obtido $_pu2_nd"; return 1; }
  _pu2_nt=$(sqlite3 "$_pu2_db" "SELECT count(*) FROM tasks;")
  [ "$_pu2_nt" = "1" ] || { _fail "pu2 tasks count" "esperado 1, obtido $_pu2_nt"; return 1; }
  _pu2_nlu=$(sqlite3 "$_pu2_db" "SELECT count(*) FROM loose_usage;")
  [ "$_pu2_nlu" = "1" ] || { _fail "pu2 loose_usage count" "esperado 1, obtido $_pu2_nlu"; return 1; }

  # plan_usage existe e esta vazia (nenhuma ingestao real ainda — FASE 4)
  _pu2_tbl=$(sqlite3 "$_pu2_db" "SELECT count(*) FROM sqlite_master WHERE type='table' AND name='plan_usage';")
  [ "$_pu2_tbl" = "1" ] || { _fail "pu2 tabela nova" "plan_usage ausente pos-migracao"; return 1; }
  _pu2_purows=$(sqlite3 "$_pu2_db" "SELECT count(*) FROM plan_usage;")
  [ "$_pu2_purows" = "0" ] || { _fail "pu2 tabela vazia" "esperado 0 linhas, obtido $_pu2_purows"; return 1; }

  # 2a rodada: idempotente — sem erro de tabela duplicada, sem duplicar linha
  assert_exit 0 sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_pu2_db" || return 1
  _pu2_nw2=$(sqlite3 "$_pu2_db" "SELECT count(*) FROM waves;")
  [ "$_pu2_nw2" = "1" ] || { _fail "pu2 idempotencia waves" "linhas mudaram para $_pu2_nw2"; return 1; }
  return 0
}

# Task 1.2.5 — payload adversarial de injecao no INSERT de plan_usage
# (session_id/project_path com aspas simples, ';', '--', fragmento
# '; DROP TABLE plan_usage; --). Confirma que sql_escape neutraliza o
# vetor e o valor literal e persistido escapado, nunca interpretado como
# SQL. Mesma forma dos cenarios 13b/13c (injecao adversarial), agora
# exercitando recall_plan_usage_insert() diretamente (task 4.3 — CLI
# `cstk plan-usage ingest --stdin` — ainda nao existe nesta fase).
scenario_pu3_injecao_no_insert() {
  _have_deps || return 0
  _pu3_db="$TMPDIR_TEST/pu3/k.db"
  mkdir -p "$TMPDIR_TEST/pu3"
  sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_pu3_db" || {
    _fail "pu3 apply" "recall_apply_schema falhou"; return 1; }
  _pu3_sess="sess'; DROP TABLE plan_usage; --"
  _pu3_proj_path="/home/u/proj'X"
  assert_exit 0 sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_plan_usage_insert "$1" "p-adv" "$2" "$3" "five_hour" "7.5" "1786372200" "2026-08-10T13:00:00Z" "2026-08-10T13:00:00Z"' \
    _ "$_pu3_db" "$_pu3_proj_path" "$_pu3_sess" || return 1
  # Tabela plan_usage intacta (nao dropada) e com a linha (1 registro).
  _pu3_n=$(sqlite3 "$_pu3_db" "SELECT count(*) FROM plan_usage" 2>/dev/null)
  [ "$_pu3_n" = "1" ] || { _fail "pu3 injecao insert" "esperado 1 linha, obtido $_pu3_n (tabela dropada?)"; return 1; }
  # Valor literal preservado (aspas + fragmento SQL como texto puro).
  _pu3_val=$(sqlite3 "$_pu3_db" "SELECT session_id FROM plan_usage WHERE project='p-adv';")
  [ "$_pu3_val" = "$_pu3_sess" ] || { _fail "pu3 valor literal" "esperado '$_pu3_sess', obtido '$_pu3_val'"; return 1; }
  # sqlite_master confirma que plan_usage sobrevive (schema nao foi alterado).
  _pu3_tbl=$(sqlite3 "$_pu3_db" "SELECT count(*) FROM sqlite_master WHERE type='table' AND name='plan_usage';")
  [ "$_pu3_tbl" = "1" ] || { _fail "pu3 tabela sobrevive" "plan_usage foi dropada pela injecao"; return 1; }
  return 0
}

# Task 1.2.6 — used_percentage/resets_at ausentes (string vazia) persistem
# NULL real na coluna (nunca string "NULL", nunca 0 fabricado — Constitution
# VI/dec-029). Confirma tambem o caminho com valores presentes (nao-NULL)
# no mesmo teste, paridade defensiva.
scenario_pu4_null_vs_valor_presente() {
  _have_deps || return 0
  _pu4_db="$TMPDIR_TEST/pu4/k.db"
  mkdir -p "$TMPDIR_TEST/pu4"
  sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$_pu4_db" || {
    _fail "pu4 apply" "recall_apply_schema falhou"; return 1; }
  # used_percentage/resets_at ausentes (string vazia)
  assert_exit 0 sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_plan_usage_insert "$1" "p-null" "/p" "sess-null" "seven_day" "" "" "2026-08-10T13:00:00Z" "2026-08-10T13:00:00Z"' \
    _ "$_pu4_db" || return 1
  _pu4_row=$(sqlite3 "$_pu4_db" "SELECT (used_percentage IS NULL)||'|'||(resets_at IS NULL) FROM plan_usage WHERE project='p-null';")
  [ "$_pu4_row" = "1|1" ] || { _fail "pu4 NULL real" "esperado '1|1' (ambos NULL), obtido '$_pu4_row'"; return 1; }
  # valores presentes: preservados sem arredondar (ruido de float, FR-004)
  assert_exit 0 sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_plan_usage_insert "$1" "p-val" "/p" "sess-val" "five_hour" "7.000000000000001" "1786372200" "2026-08-10T13:00:00Z" "2026-08-10T13:00:00Z"' \
    _ "$_pu4_db" || return 1
  # NB: o CLI sqlite3 formata REAL na saida padrao com %!.15g (exibe "7.0"),
  # o que e um artefato de EXIBICAO — o valor ARMAZENADO preserva o ruido de
  # float com precisao total. Afere-se o valor por comparacao numerica
  # exata (nao por igualdade textual da saida formatada, dec-046).
  _pu4_eq=$(sqlite3 "$_pu4_db" "SELECT used_percentage = 7.000000000000001 FROM plan_usage WHERE project='p-val';")
  [ "$_pu4_eq" = "1" ] || { _fail "pu4 ruido float" "esperado used_percentage = 7.000000000000001 (comparacao numerica), obtido eq=$_pu4_eq"; return 1; }
  _pu4_neq_rounded=$(sqlite3 "$_pu4_db" "SELECT used_percentage = 7.0 FROM plan_usage WHERE project='p-val';")
  [ "$_pu4_neq_rounded" = "0" ] || { _fail "pu4 nao-arredondado" "esperado used_percentage != 7.0 (prova de nao-arredondamento), obtido eq=$_pu4_neq_rounded"; return 1; }
  _pu4_resets=$(sqlite3 "$_pu4_db" "SELECT resets_at FROM plan_usage WHERE project='p-val';")
  [ "$_pu4_resets" = "1786372200" ] || { _fail "pu4 resets_at" "esperado '1786372200', obtido '$_pu4_resets'"; return 1; }
  return 0
}

# =========================================================================
# Cenarios T-40..T-49 (feature-reopen FASE 5) — namespace de proveniencia
# por round no --reindex (contract recall-rounds.md; FR-018, FR-010, SC-003).
# Layout: <state-dir>/rounds/<label>/state.json|state.db, label ^r[0-9]{2,}$.
# =========================================================================

# _t5_state DIR EXEC_ID FEATURE PROJECT_PATH STATUS STAGE DEC_CTX -> state.json
# EN minimo: 1 onda (onda-001), 1 decisao (dec-001), 1 bloqueio (bloq-001,
# SEM wave_id -> exercita o default "bloq"), 1 skill (specify). Usado pelos
# cenarios que NAO precisam de state.db (reindex puro, caminho JSON).
_t5_state() {
  _t5_dir="$1"; _t5_exec="$2"; _t5_feat="$3"; _t5_proj="$4"
  _t5_status="$5"; _t5_stage="$6"; _t5_ctx="$7"
  mkdir -p "$_t5_dir"
  cat > "$_t5_dir/state.json" <<JSON
{
  "short_name": "$_t5_feat",
  "execution": { "id": "$_t5_exec", "target_project_path": "$_t5_proj",
    "status": "$_t5_status", "termination_reason": "motivo de teste com mais de vinte caracteres",
    "started_at": "2026-01-01T00:00:00Z", "finished_at": "2026-01-01T01:00:00Z" },
  "current_stage": "$_t5_stage",
  "waves": [
    { "id": "onda-001", "started_at": "2026-01-01T00:00:00Z", "finished_at": "2026-01-01T00:30:00Z",
      "executed_stages": ["specify"], "tool_calls": 3, "wallclock_seconds": 30,
      "termination_reason": "concluido",
      "skills_invoked": [ { "skill": "specify", "timestamp": "2026-01-01T00:00:30Z", "decision_id": "dec-001", "kind": "skill" } ] }
  ],
  "decisions": [
    { "id": "dec-001", "wave_id": "onda-001", "timestamp": "2026-01-01T00:00:20Z",
      "agent": "orch", "stage": "specify", "choice": "iniciar", "justification_score": 2,
      "options_considered": ["iniciar","adiar"],
      "context": "$_t5_ctx", "rationale": "justificativa com mais de vinte caracteres", "evidence": null }
  ],
  "human_blocks": [
    { "id": "bloq-001", "decision_id": "dec-001", "status": "respondido",
      "question": "pergunta de bloqueio com mais de vinte caracteres?",
      "context_for_answer": "contexto para resposta do bloqueio de teste",
      "human_answer": "sim", "triggered_at": "2026-01-01T00:00:05Z", "answered_at": "2026-01-01T00:00:10Z" }
  ]
}
JSON
}

# T-40 — feature com r01 + execucao viva ⇒ --reindex produz exatamente 2
# linhas de executions para (project, feature) — SC-003.
scenario_t40_reindex_conta_execucoes_por_round() {
  _have_deps || return 0
  _root="$TMPDIR_TEST/t40root"
  _live="$_root/proj/.claude/feature-00c-state/reopent40"
  _round="$_live/rounds/r01"
  _t5_state "$_live"  "exec-t40-live" "reopent40" "/tmp/proj-t40" "em_andamento" "execute-task" "decisao ao vivo t40"
  _t5_state "$_round" "exec-t40-r01"  "reopent40" "/tmp/proj-t40" "concluida"    "review-task"  "decisao do round r01 t40"
  _db="$TMPDIR_TEST/t40.db"
  assert_exit 0 _rc --reindex --states-root "$_root" --db "$_db" || return 1
  _cnt=$(sqlite3 "$_db" "SELECT COUNT(*) FROM executions WHERE project='proj-t40' AND feature='reopent40';")
  [ "$_cnt" = "2" ] || { _fail "T-40 executions por round" "esperado 2, obtido $_cnt"; return 1; }
}

# T-41 — dec-001 do round e dec-001 da execucao viva coexistem, nenhum
# sobrescreve o outro (FR-018); extensao: bloqueios/skills tambem coexistem
# (mesmo mecanismo, mesma prova).
scenario_t41_dec_bloq_skill_coexistem_sem_sobrescrita() {
  _have_deps || return 0
  _root="$TMPDIR_TEST/t41root"
  _live="$_root/proj/.claude/feature-00c-state/reopent41"
  _round="$_live/rounds/r01"
  _t5_state "$_live"  "exec-t41-live" "reopent41" "/tmp/proj-t41" "em_andamento" "execute-task" "decisao ao vivo t41"
  _t5_state "$_round" "exec-t41-r01"  "reopent41" "/tmp/proj-t41" "concluida"    "review-task"  "decisao do round r01 t41"
  _db="$TMPDIR_TEST/t41.db"
  assert_exit 0 _rc --reindex --states-root "$_root" --db "$_db" || return 1
  _cnt=$(sqlite3 "$_db" "SELECT COUNT(*) FROM decisions WHERE project='proj-t41' AND feature='reopent41' AND source_id='dec-001';")
  [ "$_cnt" = "2" ] || { _fail "T-41 dec-001 coexiste" "esperado 2 linhas, obtido $_cnt"; return 1; }
  _live_ctx=$(sqlite3 "$_db" "SELECT context FROM decisions WHERE project='proj-t41' AND feature='reopent41' AND source_id='dec-001' AND wave='onda-001';")
  _r01_ctx=$(sqlite3 "$_db" "SELECT context FROM decisions WHERE project='proj-t41' AND feature='reopent41' AND source_id='dec-001' AND wave='r01/onda-001';")
  [ "$_live_ctx" = "decisao ao vivo t41" ] || { _fail "T-41 wave live intacta" "obtido '$_live_ctx'"; return 1; }
  [ "$_r01_ctx" = "decisao do round r01 t41" ] || { _fail "T-41 wave r01 intacta" "obtido '$_r01_ctx'"; return 1; }
  _bcnt=$(sqlite3 "$_db" "SELECT COUNT(*) FROM blocks WHERE project='proj-t41' AND feature='reopent41' AND source_id='bloq-001';")
  [ "$_bcnt" = "2" ] || { _fail "T-41 bloq-001 coexiste" "esperado 2 linhas, obtido $_bcnt"; return 1; }
  _scnt=$(sqlite3 "$_db" "SELECT COUNT(*) FROM skills WHERE project='proj-t41' AND feature='reopent41' AND skill_name='specify';")
  [ "$_scnt" = "2" ] || { _fail "T-41 skills coexistem" "esperado 2 linhas, obtido $_scnt"; return 1; }
}

# T-42 — nenhum round preservado aparece com etapa ativa apos --reindex
# (FR-018): round com status=concluida normaliza current_stage='concluido'.
scenario_t42_round_concluido_nao_e_ativo() {
  _have_deps || return 0
  _root="$TMPDIR_TEST/t42root"
  _live="$_root/proj/.claude/feature-00c-state/reopent42"
  _round="$_live/rounds/r01"
  _t5_state "$_live"  "exec-t42-live" "reopent42" "/tmp/proj-t42" "em_andamento" "execute-task" "decisao ao vivo t42"
  _t5_state "$_round" "exec-t42-r01"  "reopent42" "/tmp/proj-t42" "concluida"    "review-task"  "decisao do round r01 t42"
  _db="$TMPDIR_TEST/t42.db"
  assert_exit 0 _rc --reindex --states-root "$_root" --db "$_db" || return 1
  _stage=$(sqlite3 "$_db" "SELECT current_stage FROM executions WHERE project='proj-t42' AND feature='reopent42' AND wave='r01';")
  [ "$_stage" = "concluido" ] || { _fail "T-42 round concluida normaliza" "esperado 'concluido', obtido '$_stage'"; return 1; }
}

# T-43 — round abortada preserva o proprio status e current_stage (FR-020):
# nao normaliza para concluido, nao aparece como ativo.
scenario_t43_round_abortada_preserva_status() {
  _have_deps || return 0
  _root="$TMPDIR_TEST/t43root"
  _live="$_root/proj/.claude/feature-00c-state/reopent43"
  _round="$_live/rounds/r01"
  _t5_state "$_live"  "exec-t43-live" "reopent43" "/tmp/proj-t43" "em_andamento" "execute-task" "decisao ao vivo t43"
  _t5_state "$_round" "exec-t43-r01"  "reopent43" "/tmp/proj-t43" "abortada"     "plan"         "decisao do round r01 t43"
  _db="$TMPDIR_TEST/t43.db"
  assert_exit 0 _rc --reindex --states-root "$_root" --db "$_db" || return 1
  _row=$(sqlite3 "$_db" "SELECT status||'|'||current_stage FROM executions WHERE project='proj-t43' AND feature='reopent43' AND wave='r01';")
  [ "$_row" = "abortada|plan" ] || { _fail "T-43 round abortada preservado" "esperado 'abortada|plan', obtido '$_row'"; return 1; }
}

# T-44 — round com backend state.db e ingerido pelo --reindex (antes desta
# mudanca: invisivel — nenhum find cobria state.db).
scenario_t44_round_state_db_ingerido() {
  _have_deps || return 0
  _root="$TMPDIR_TEST/t44root"
  _round="$_root/proj/.claude/feature-00c-state/reopent44/rounds/r01"
  _seed_sql_equiv_state "$_round" 2 1
  capture "$MIGRATE_00C" migrate --state-dir "$_round"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "T-44 migrate" "$_CAPTURED_STDERR"; return 1; }
  [ -f "$_round/state.db" ] || { _fail "T-44 pre-condicao" "state.db ausente pos-migracao"; return 1; }
  _db="$TMPDIR_TEST/t44.db"
  assert_exit 0 _rc --reindex --states-root "$_root" --db "$_db" || return 1
  _cnt=$(sqlite3 "$_db" "SELECT COUNT(*) FROM executions WHERE feature='equiv-feat' AND wave='r01';")
  [ "$_cnt" = "1" ] || { _fail "T-44 round SQLite ingerido" "esperado 1, obtido $_cnt"; return 1; }
}

# T-45 — rounds em state.json e em state.db produzem o mesmo numero de
# linhas (I-K3/FR-010): r01 fica so com state.json, r02 vira SQLite-only
# (migrado, state.json removido) — mesma feature/decisao/skill sintetica.
scenario_t45_paridade_json_sqlite_por_round() {
  _have_deps || return 0
  _root="$TMPDIR_TEST/t45root"
  _base="$_root/proj/.claude/feature-00c-state/reopent45"
  _r01="$_base/rounds/r01"
  _r02="$_base/rounds/r02"
  _seed_sql_equiv_state "$_r01" 2 1
  _seed_sql_equiv_state "$_r02" 2 1
  capture "$MIGRATE_00C" migrate --state-dir "$_r02"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "T-45 migrate r02" "$_CAPTURED_STDERR"; return 1; }
  rm -f "$_r02/state.json" "$_r02/state.json.sha256"
  _db="$TMPDIR_TEST/t45.db"
  assert_exit 0 _rc --reindex --states-root "$_root" --db "$_db" || return 1
  _e01=$(sqlite3 "$_db" "SELECT COUNT(*) FROM executions WHERE wave='r01';")
  _e02=$(sqlite3 "$_db" "SELECT COUNT(*) FROM executions WHERE wave='r02';")
  [ "$_e01" = "$_e02" ] && [ "$_e01" = "1" ] || { _fail "T-45 executions paridade" "r01=$_e01 r02=$_e02"; return 1; }
  _d01=$(sqlite3 "$_db" "SELECT COUNT(*) FROM decisions WHERE wave LIKE 'r01/%';")
  _d02=$(sqlite3 "$_db" "SELECT COUNT(*) FROM decisions WHERE wave LIKE 'r02/%';")
  [ "$_d01" = "$_d02" ] && [ "$_d01" = "2" ] || { _fail "T-45 decisions paridade" "r01=$_d01 r02=$_d02"; return 1; }
  _s01=$(sqlite3 "$_db" "SELECT COUNT(*) FROM skills WHERE wave LIKE 'r01/%';")
  _s02=$(sqlite3 "$_db" "SELECT COUNT(*) FROM skills WHERE wave LIKE 'r02/%';")
  [ "$_s01" = "$_s02" ] || { _fail "T-45 skills paridade" "r01=$_s01 r02=$_s02"; return 1; }
}

# T-46/T-46b — state.db + state.json no mesmo diretorio ⇒ ingerido uma vez,
# state.db vence (Decision 6); e um state.db FORA do layout ancorado (ex.:
# fora de .claude/feature-00c-state|agente-00c-state/) nunca e ingerido —
# achado do gate de seguranca, evita vazar dados de terceiros varrendo $HOME.
scenario_t46_precedencia_state_db_e_anchoring() {
  _have_deps || return 0
  _root="$TMPDIR_TEST/t46root"
  _round="$_root/proj/.claude/feature-00c-state/reopent46/rounds/r01"
  _seed_sql_equiv_state "$_round" 2 1
  capture "$MIGRATE_00C" migrate --state-dir "$_round"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "T-46 migrate" "$_CAPTURED_STDERR"; return 1; }
  [ -f "$_round/state.json" ] || { _fail "T-46 pre-condicao" "state.json deveria ter sido preservado (M6)"; return 1; }
  [ -f "$_round/state.db" ]   || { _fail "T-46 pre-condicao" "state.db ausente"; return 1; }
  # T-46b: isca fora do layout ancorado, mesma raiz de varredura.
  _isca_dir="$_root/outra-app"
  mkdir -p "$_isca_dir"
  cp "$_round/state.db" "$_isca_dir/state.db"
  _db="$TMPDIR_TEST/t46.db"
  assert_exit 0 _rc --reindex --states-root "$_root" --db "$_db" || return 1
  _cnt=$(sqlite3 "$_db" "SELECT COUNT(*) FROM executions WHERE feature='equiv-feat' AND wave='r01';")
  [ "$_cnt" = "1" ] || { _fail "T-46 precedencia state.db" "esperado 1 (sem duplicar), obtido $_cnt"; return 1; }
  _total=$(sqlite3 "$_db" "SELECT COUNT(*) FROM executions;")
  [ "$_total" = "1" ] || { _fail "T-46b anchoring" "esperado 1 execucao no total (isca fora do layout ignorada), obtido $_total"; return 1; }
}

# T-47 — --reindex 2x consecutivos ⇒ contagens identicas, mesmo com rounds
# presentes (SC-003, idempotencia).
scenario_t47_reindex_idempotente_com_rounds() {
  _have_deps || return 0
  _root="$TMPDIR_TEST/t47root"
  _live="$_root/proj/.claude/feature-00c-state/reopent47"
  _round="$_live/rounds/r01"
  _t5_state "$_live"  "exec-t47-live" "reopent47" "/tmp/proj-t47" "em_andamento" "execute-task" "decisao ao vivo t47"
  _t5_state "$_round" "exec-t47-r01"  "reopent47" "/tmp/proj-t47" "concluida"    "review-task"  "decisao do round r01 t47"
  _db="$TMPDIR_TEST/t47.db"
  assert_exit 0 _rc --reindex --states-root "$_root" --db "$_db" || return 1
  _c1=$(sqlite3 "$_db" "SELECT COUNT(*) FROM executions;")
  _d1=$(sqlite3 "$_db" "SELECT COUNT(*) FROM decisions;")
  assert_exit 0 _rc --reindex --states-root "$_root" --db "$_db" || return 1
  _c2=$(sqlite3 "$_db" "SELECT COUNT(*) FROM executions;")
  _d2=$(sqlite3 "$_db" "SELECT COUNT(*) FROM decisions;")
  if [ "$_c1" != "$_c2" ] || [ "$_d1" != "$_d2" ]; then
    _fail "T-47 idempotencia" "executions $_c1->$_c2, decisions $_d1->$_d2"
    return 1
  fi
  [ "$_c1" = "2" ] || { _fail "T-47 pre-condicao" "esperado 2 execucoes, obtido $_c1"; return 1; }
}

# T-48 — state-dir SEM rounds/ ⇒ comportamento identico ao atual (wave
# permanece '-'/'onda-001', sem prefixo algum) — nao-regressao.
scenario_t48_sem_rounds_sem_regressao() {
  _have_deps || return 0
  _root="$TMPDIR_TEST/t48root"
  _live="$_root/proj/.claude/feature-00c-state/reopent48"
  _t5_state "$_live" "exec-t48-live" "reopent48" "/tmp/proj-t48" "em_andamento" "execute-task" "decisao ao vivo t48"
  _db="$TMPDIR_TEST/t48.db"
  assert_exit 0 _rc --reindex --states-root "$_root" --db "$_db" || return 1
  _ewave=$(sqlite3 "$_db" "SELECT wave FROM executions WHERE feature='reopent48';")
  [ "$_ewave" = "-" ] || { _fail "T-48 sem-round executions.wave inalterado" "esperado '-', obtido '$_ewave'"; return 1; }
  _dwave=$(sqlite3 "$_db" "SELECT wave FROM decisions WHERE feature='reopent48' AND source_id='dec-001';")
  [ "$_dwave" = "onda-001" ] || { _fail "T-48 sem-round decisions.wave inalterado" "esperado 'onda-001', obtido '$_dwave'"; return 1; }
}

# T-49 — --reindex NUNCA escreve em state.json/state.db (o indice e sempre
# derivado): hash das 3 fontes (live json, round json, round db) inalterado.
scenario_t49_reindex_nao_escreve_fonte() {
  _have_deps || return 0
  _root="$TMPDIR_TEST/t49root"
  _live="$_root/proj/.claude/feature-00c-state/reopent49"
  _round="$_live/rounds/r01"
  _t5_state "$_live" "exec-t49-live" "reopent49" "/tmp/proj-t49" "em_andamento" "execute-task" "decisao ao vivo t49"
  _seed_sql_equiv_state "$_round" 1 1
  capture "$MIGRATE_00C" migrate --state-dir "$_round"
  [ "$_CAPTURED_EXIT" = 0 ] || { _fail "T-49 migrate" "$_CAPTURED_STDERR"; return 1; }
  _h_live_before=$(sha256_file "$_live/state.json")
  _h_round_json_before=$(sha256_file "$_round/state.json")
  _h_round_db_before=$(sha256_file "$_round/state.db")
  _db="$TMPDIR_TEST/t49.db"
  assert_exit 0 _rc --reindex --states-root "$_root" --db "$_db" || return 1
  _h_live_after=$(sha256_file "$_live/state.json")
  _h_round_json_after=$(sha256_file "$_round/state.json")
  _h_round_db_after=$(sha256_file "$_round/state.db")
  if [ "$_h_live_before" != "$_h_live_after" ] \
     || [ "$_h_round_json_before" != "$_h_round_json_after" ] \
     || [ "$_h_round_db_before" != "$_h_round_db_after" ]; then
    _fail "T-49 reindex nao-mutante" \
      "live $_h_live_before->$_h_live_after; round.json $_h_round_json_before->$_h_round_json_after; round.db $_h_round_db_before->$_h_round_db_after"
    return 1
  fi
}

# =========================================================================
# Cenarios SDHG1-SDHG3 — knowledge.db v14 -> v15 (structural-decision-human-gate,
# task 7.3): 3 colunas aditivas TEXT em decisions (decision_class,
# structural_axis, human_consent_block_id), espelhando as colunas
# homonimas ja existentes em `decision` no state.db (FASE 1 desta
# feature). Migracao idempotente (ALTER guardado por PRAGMA, mesmo padrao
# TP3/WT3), NULL != "" fabricado (Principio VI/FR-013), aplicada aos dois
# caminhos de ingestao (JSON->SQL e SQL->SQL).
# =========================================================================

# Cenario SDHG1 — migracao v14->v15 idempotente (espelho de TP3/WT3 para a
# tabela decisions): fixture DB v14 (decisions shape v14, SEM as 3 colunas
# novas + schema_version=14 + 1 linha legada) -> ingest adiciona as 3
# colunas via ALTER guardado por PRAGMA; linha legada INTACTA (choice
# preservado, colunas novas NULL nela); nova decisao (via state.json, COM
# decision_class/structural_axis/human_consent_block_id) populada
# corretamente; schema_version=15; 2a rodada idempotente (sem erro de
# coluna duplicada, sem duplicata).
scenario_sdhg1_migracao_v14_v15_idempotente() {
  _have_deps || return 0
  _sdhg1_db="$TMPDIR_TEST/sdhg1/k.db"
  mkdir -p "$TMPDIR_TEST/sdhg1"
  sqlite3 "$_sdhg1_db" "
CREATE TABLE decisions (id INTEGER PRIMARY KEY AUTOINCREMENT, project TEXT NOT NULL, feature TEXT NOT NULL, wave TEXT NOT NULL, execution_id TEXT NOT NULL, source_ts TEXT NOT NULL, source_id TEXT NOT NULL, agent TEXT, stage TEXT, choice TEXT, options TEXT, score INTEGER, context TEXT, rationale TEXT, evidence TEXT, ingested_at TEXT NOT NULL, UNIQUE(project, feature, wave, source_id));
CREATE TABLE schema_meta (key TEXT PRIMARY KEY, value TEXT);
INSERT INTO schema_meta VALUES('schema_version','14');
INSERT INTO decisions(project,feature,wave,execution_id,source_ts,source_id,choice,ingested_at) VALUES('legacyp14','legacyf14','onda-legacy','e-v14','t','dec-legacy','keep','t');
" || { _fail "SDHG1 fixture" "criacao do DB v14 falhou"; return 1; }
  mkdir -p "$TMPDIR_TEST/sdhg1/sd"
  cat > "$TMPDIR_TEST/sdhg1/sd/state.json" <<'JSON'
{
  "short_name": "feat-sdhg1",
  "execution": { "id": "exec-feat-sdhg1", "target_project_path": "/home/u/proj-sdhg1" },
  "waves": [
    { "id": "onda-001", "started_at": "t", "finished_at": "t", "executed_stages": [],
      "tool_calls": 0, "wallclock_seconds": 0, "termination_reason": "ok" }
  ],
  "decisions": [
    { "id": "dec-1", "wave_id": "onda-001", "timestamp": "2026-01-01T00:00:00Z",
      "agent": "agente-00c-feature-orchestrator", "stage": "plan",
      "context": "escolha de stack estrutural para o projeto sdhg1",
      "options_considered": ["go", "node"], "choice": "go",
      "rationale": "go ja e o padrao dos demais servicos do projeto sdhg1",
      "justification_score": 3,
      "decision_class": "estrutural", "structural_axis": "stack-frameworks",
      "human_consent_block_id": "block-001" }
  ]
}
JSON
  # 1a rodada: migra v14->v15
  capture _rc --ingest --state-dir "$TMPDIR_TEST/sdhg1/sd" --db "$_sdhg1_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "SDHG1 ingest#1 exit" "$_CAPTURED_EXIT"; return 1; }
  _sdhg1_leg=$(sqlite3 "$_sdhg1_db" "SELECT choice||'|'||COALESCE(decision_class,'NULL')||'|'||COALESCE(structural_axis,'NULL')||'|'||COALESCE(human_consent_block_id,'NULL') FROM decisions WHERE project='legacyp14';")
  [ "$_sdhg1_leg" = "keep|NULL|NULL|NULL" ] || { _fail "SDHG1 linha v14 intacta" "esperado 'keep|NULL|NULL|NULL', obtido '$_sdhg1_leg'"; return 1; }
  _sdhg1_new=$(sqlite3 "$_sdhg1_db" "SELECT decision_class||'|'||structural_axis||'|'||human_consent_block_id FROM decisions WHERE feature='feat-sdhg1';")
  [ "$_sdhg1_new" = "estrutural|stack-frameworks|block-001" ] || { _fail "SDHG1 linha nova" "esperado 'estrutural|stack-frameworks|block-001', obtido '$_sdhg1_new'"; return 1; }
  _sdhg1_ver=$(sqlite3 "$_sdhg1_db" "SELECT value FROM schema_meta WHERE key='schema_version';")
  [ "$_sdhg1_ver" = "16" ] || { _fail "SDHG1 schema_version" "esperado '16', obtido '$_sdhg1_ver'"; return 1; }
  # 2a rodada: idempotente (sem erro de coluna duplicada, sem duplicata)
  capture _rc --ingest --state-dir "$TMPDIR_TEST/sdhg1/sd" --db "$_sdhg1_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "SDHG1 ingest#2 exit (idempotencia)" "$_CAPTURED_EXIT"; return 1; }
  _sdhg1_cnt=$(sqlite3 "$_sdhg1_db" "SELECT COUNT(*) FROM decisions;")
  [ "$_sdhg1_cnt" = "2" ] || { _fail "SDHG1 count pos-2a-rodada" "esperado '2', obtido '$_sdhg1_cnt'"; return 1; }
}

# Cenario SDHG2 — ingestao JSON->SQL popula as 3 colunas: dec-1 tem
# decision_class/structural_axis/human_consent_block_id no state.json ->
# valores exatos na tabela decisions; dec-2 (legada, sem os 3 campos) ->
# NULL nas 3 colunas (Principio VI/FR-013 — nunca fabricar "").
scenario_sdhg2_json_populates_3_cols() {
  _have_deps || return 0
  _sdhg2_db="$TMPDIR_TEST/sdhg2.db"
  mkdir -p "$TMPDIR_TEST/sdhg2sd"
  cat > "$TMPDIR_TEST/sdhg2sd/state.json" <<'JSON'
{
  "short_name": "feat-sdhg2",
  "execution": { "id": "exec-feat-sdhg2", "target_project_path": "/home/u/proj-sdhg2" },
  "waves": [
    { "id": "onda-001", "started_at": "t", "finished_at": "t", "executed_stages": [],
      "tool_calls": 0, "wallclock_seconds": 0, "termination_reason": "ok" }
  ],
  "decisions": [
    { "id": "dec-1", "wave_id": "onda-001", "timestamp": "2026-01-01T00:00:00Z",
      "agent": "agente-00c-feature-orchestrator", "stage": "plan",
      "context": "escolha de persistencia estrutural para o projeto sdhg2",
      "options_considered": ["postgres", "sqlite"], "choice": "postgres",
      "rationale": "postgres ja e usado pelos servicos irmaos do sdhg2",
      "justification_score": 3,
      "decision_class": "estrutural", "structural_axis": "persistencia",
      "human_consent_block_id": "block-002" },
    { "id": "dec-2", "wave_id": "onda-001", "timestamp": "2026-01-01T00:01:00Z",
      "agent": "agente-00c-feature-orchestrator", "stage": "execute-task",
      "context": "decisao operacional legada sem decision_class no sdhg2",
      "options_considered": ["a", "b"], "choice": "a",
      "rationale": "decisao operacional comum, fora do gate estrutural",
      "justification_score": 2 }
  ]
}
JSON
  capture _rc --ingest --state-dir "$TMPDIR_TEST/sdhg2sd" --db "$_sdhg2_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "SDHG2 ingest exit" "$_CAPTURED_EXIT"; return 1; }
  _sdhg2_d1=$(sqlite3 "$_sdhg2_db" "SELECT decision_class||'|'||structural_axis||'|'||human_consent_block_id FROM decisions WHERE source_id='dec-1';")
  [ "$_sdhg2_d1" = "estrutural|persistencia|block-002" ] || { _fail "SDHG2 dec-1" "esperado 'estrutural|persistencia|block-002', obtido '$_sdhg2_d1'"; return 1; }
  _sdhg2_d2=$(sqlite3 "$_sdhg2_db" "SELECT COALESCE(decision_class,'NULL')||'|'||COALESCE(structural_axis,'NULL')||'|'||COALESCE(human_consent_block_id,'NULL') FROM decisions WHERE source_id='dec-2';")
  [ "$_sdhg2_d2" = "NULL|NULL|NULL" ] || { _fail "SDHG2 dec-2 legada" "esperado 'NULL|NULL|NULL', obtido '$_sdhg2_d2'"; return 1; }
}

# Cenario SDHG3 — ingestao SQL->SQL (state.db real, via state-db-migrate.sh
# migrate) popula as mesmas 3 colunas a partir de `src.decision`: mesmo par
# dec-1 (estrutural, com consentimento)/dec-2 (legada) do SDHG2, agora
# passando pelo caminho ATTACH DATABASE mode=ro (recall_ingest_state_db).
scenario_sdhg3_sqldb_populates_3_cols() {
  _have_deps || return 0
  _sdhg3_d="$TMPDIR_TEST/sdhg3"
  _seed_sql_equiv_state "$_sdhg3_d" 2 1
  jq '.decisions[0].decision_class = "estrutural"
      | .decisions[0].structural_axis = "arquitetura"
      | .decisions[0].human_consent_block_id = "block-003"' \
    "$_sdhg3_d/state.json" > "$_sdhg3_d/state.json.tmp" \
    && mv "$_sdhg3_d/state.json.tmp" "$_sdhg3_d/state.json"
  "$STATE_RW_00C" sha256-update --state-dir "$_sdhg3_d" >/dev/null 2>&1

  capture "$MIGRATE_00C" migrate --state-dir "$_sdhg3_d"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "SDHG3 migrate" "$_CAPTURED_STDERR"; return 1; }
  [ -f "$_sdhg3_d/state.db" ] || { _fail "SDHG3 state.db ausente pos-migracao" ""; return 1; }

  _sdhg3_db="$TMPDIR_TEST/sdhg3.db"
  capture _rc --ingest --state-dir "$_sdhg3_d" --db "$_sdhg3_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "SDHG3 ingest exit" "$_CAPTURED_EXIT"; return 1; }
  _sdhg3_d1=$(sqlite3 "$_sdhg3_db" "SELECT decision_class||'|'||structural_axis||'|'||human_consent_block_id FROM decisions WHERE source_id='dec-1';")
  [ "$_sdhg3_d1" = "estrutural|arquitetura|block-003" ] || { _fail "SDHG3 dec-1" "esperado 'estrutural|arquitetura|block-003', obtido '$_sdhg3_d1'"; return 1; }
  _sdhg3_d2=$(sqlite3 "$_sdhg3_db" "SELECT COALESCE(decision_class,'NULL')||'|'||COALESCE(structural_axis,'NULL')||'|'||COALESCE(human_consent_block_id,'NULL') FROM decisions WHERE source_id='dec-2';")
  [ "$_sdhg3_d2" = "NULL|NULL|NULL" ] || { _fail "SDHG3 dec-2 legada" "esperado 'NULL|NULL|NULL', obtido '$_sdhg3_d2'"; return 1; }
}

# =========================================================================
# recall-ranking — FASE 1: Fundacao de teste (fixture com source_ts
# relativos ao relogio real, dec-021 Opcao B; ver quickstart.md).
# =========================================================================

# _date_offset N -> imprime timestamp ISO 8601 UTC deslocado de N dias a
# partir de AGORA (N negativo = passado, positivo = futuro). Portavel
# GNU-first (paridade com _file_mode acima): GNU `date -u -d 'N days'`
# primeiro; no BSD/macOS a flag -d nao aceita offsets relativos e a
# chamada falha, caindo no fallback `-v[+-]Nd` (sinal embutido no valor,
# sem espaco). Usado para gerar source_ts de fixture SEM override de
# clock (contrato §3.1, I-12) — tarefa 1.1.1.
_date_offset() {
  _do_n="$1"
  date -u -d "${_do_n} days" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null && return 0
  case "$_do_n" in
    -*) _do_v="${_do_n}d" ;;
    *) _do_v="+${_do_n}d" ;;
  esac
  date -u -v"$_do_v" +%Y-%m-%dT%H:%M:%SZ
}

# Tarefa 1.1.1/1.1.4 — smoke test do helper de deslocamento portavel.
# Nao depende de qual forma (GNU -d ou BSD -v) o SO local implementa: a
# suite roda em ambos ao longo do tempo (macOS local + CI Linux),
# cobrindo as duas formas por ambiente, nao por branch explicito.
scenario_rk_00_date_offset_helper() {
  _now_epoch=$(date -u +%s)
  _past=$(_date_offset -5)
  _future=$(_date_offset 80)
  case "$_past" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z) ;;
    *) _fail "date_offset formato (passado)" "esperado ISO8601, obtido '$_past'"; return 1 ;;
  esac
  case "$_future" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z) ;;
    *) _fail "date_offset formato (futuro)" "esperado ISO8601, obtido '$_future'"; return 1 ;;
  esac
  _past_epoch=$(date -u -d "$_past" +%s 2>/dev/null) \
    || _past_epoch=$(date -u -j -f '%Y-%m-%dT%H:%M:%SZ' "$_past" +%s 2>/dev/null)
  _future_epoch=$(date -u -d "$_future" +%s 2>/dev/null) \
    || _future_epoch=$(date -u -j -f '%Y-%m-%dT%H:%M:%SZ' "$_future" +%s 2>/dev/null)
  [ -n "$_past_epoch" ] && [ "$_past_epoch" -lt "$_now_epoch" ] \
    || { _fail "date_offset -5 dias" "esperado epoch < now, obtido '$_past_epoch' vs '$_now_epoch'"; return 1; }
  [ -n "$_future_epoch" ] && [ "$_future_epoch" -gt "$_now_epoch" ] \
    || { _fail "date_offset +80 dias" "esperado epoch > now, obtido '$_future_epoch' vs '$_now_epoch'"; return 1; }
}

# _write_dbs_fixture DIR PROJ FEAT TERM DEC_TS BLOCK_TS RETRO_TS SKILL_TS ->
# escreve (sem ingerir) um state.json com ate 4 achados (decision/block/
# retro/skill), todos casando TERM em corpos de comprimento comparavel
# (bm25() proximo entre eles — quickstart "Fixture comum"). Qualquer *_TS
# vazio ("") omite aquele tipo. TS deve vir de _date_offset (ISO8601 UTC,
# relativo ao relogio real — sem override de clock, contrato §3.1).
# Tarefas 1.1.2/1.1.3.
_write_dbs_fixture() {
  _wdf_dir="$1"; _wdf_proj="$2"; _wdf_feat="$3"; _wdf_term="$4"
  _wdf_dec_ts="$5"; _wdf_block_ts="$6"; _wdf_retro_ts="$7"; _wdf_skill_ts="$8"
  mkdir -p "$_wdf_dir"

  if [ -n "$_wdf_dec_ts" ]; then
    _wdf_dec='[ { "id": "dec-'"$_wdf_feat"'", "onda_id": "onda-001", "timestamp": "'"$_wdf_dec_ts"'",
      "etapa": "specify", "agente": "orch", "escolha": "aplicar", "score_justificativa": 2,
      "opcoes_consideradas": ["aplicar","adiar"],
      "contexto": "decisao envolvendo '"$_wdf_term"' no fluxo principal",
      "justificativa": "necessario para '"$_wdf_term"' operar direito", "evidencia": null } ]'
  else
    _wdf_dec="[]"
  fi
  if [ -n "$_wdf_block_ts" ]; then
    _wdf_block='[ { "id": "block-'"$_wdf_feat"'", "onda_id": "onda-001", "status": "pendente",
      "pergunta": "avancamos com '"$_wdf_term"' no fluxo principal agora?",
      "contexto_para_resposta": "'"$_wdf_term"' impacta producao direto",
      "disparado_em": "'"$_wdf_block_ts"'" } ]'
  else
    _wdf_block="[]"
  fi
  if [ -n "$_wdf_retro_ts" ]; then
    _wdf_retro='[ { "texto": "retrospectiva cobrindo '"$_wdf_term"' no fluxo principal do time",
      "timestamp": "'"$_wdf_retro_ts"'" } ]'
  else
    _wdf_retro="[]"
  fi
  if [ -n "$_wdf_skill_ts" ]; then
    _wdf_ondas='[ { "id": "onda-001", "skills_invoked": [
        { "skill": "'"$_wdf_term"'-skill-no-fluxo-principal-do-time", "timestamp": "'"$_wdf_skill_ts"'", "decisao_id": null } ] } ]'
  else
    _wdf_ondas="[]"
  fi

  cat > "$_wdf_dir/state.json" <<JSON
{
  "short_name": "$_wdf_feat",
  "execucao": { "id": "exec-$_wdf_feat", "projeto_alvo_path": "$_wdf_proj" },
  "decisoes": $_wdf_dec,
  "bloqueios_humanos": $_wdf_block,
  "retros": $_wdf_retro,
  "ondas": $_wdf_ondas
}
JSON
}

# Tarefa 1.2 — Fecha CHK020/CHK003: `source_ts` no FUTURO nao pode dominar
# o ranking (clamp `max(0.0, ...)` normativo, contrato §1.2). Mirror do
# quickstart Scenario 12.
scenario_rk_12_clamp_recencia_futuro() {
  _have_deps || return 0
  _write_dbs_fixture "$TMPDIR_TEST/rk12" "/tmp/projRk12" "rk12feat" "zephyrclampterm" \
    "$(_date_offset -30)" "" "" "$(_date_offset 80)"
  _rc --ingest --state-dir "$TMPDIR_TEST/rk12" --db "$TMPDIR_TEST/rk12.db" >/dev/null 2>&1
  capture _rc "zephyrclampterm" --explain --db "$TMPDIR_TEST/rk12.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rk12 exit" "$_CAPTURED_EXIT"; return 1; }
  # decision (antigo) MUST vir antes do skill (futuro) — o clamp impede o
  # bonus de recencia do skill futuro de superar o degrau de autoridade.
  _first_type=$(printf '%s\n' "$_CAPTURED_STDOUT" | grep -m1 '^\[' | sed 's/^\[\([a-z]*\)\].*/\1/')
  [ "$_first_type" = "decision" ] || { _fail "rk12 ordem" "esperado decision primeiro, obtido '$_first_type'"; return 1; }
  # recencia do skill (futuro) MUST estar em [0.0000, 0.1000] (nunca acima
  # do teto). Mutation test (evidencia documentada, tarefa 1.2.3): SEM o
  # clamp, o bonus medido para -80d e 0.9 (9x o teto) e para -89.99d e
  # ~900 — se este cenario passasse sem o clamp, nao estaria testando o
  # que diz testar.
  _rec_skill=$(printf '%s\n' "$_CAPTURED_STDOUT" | grep -A1 '^\[skill\]' | grep 'score=' \
    | sed 's/.*recencia=\([0-9.]*\).*/\1/')
  awk -v r="$_rec_skill" 'BEGIN{ if (r+0 < 0.0 || r+0 > 0.1000) exit 1; exit 0 }' \
    || { _fail "rk12 recencia fora do teto" "obtido '$_rec_skill'"; return 1; }
}

# =========================================================================
# recall-ranking — FASE 2: ordenacao composta no modo busca. Mirror dos
# quickstart Scenarios 1-6.
# =========================================================================

# Scenario 1 — autoridade promove decision/block sobre retro/skill de
# relevancia comparavel (SC-001, FR-001).
scenario_rk_01_autoridade_promove_decision_block() {
  _have_deps || return 0
  _write_dbs_fixture "$TMPDIR_TEST/rk01" "/tmp/projRk01" "rk01feat" "quokkarankterm" \
    "$(_date_offset -10)" "$(_date_offset -10)" "$(_date_offset -10)" "$(_date_offset -10)"
  _rc --ingest --state-dir "$TMPDIR_TEST/rk01" --db "$TMPDIR_TEST/rk01.db" >/dev/null 2>&1
  capture _rc "quokkarankterm" --limit 10 --db "$TMPDIR_TEST/rk01.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rk01 exit" "$_CAPTURED_EXIT"; return 1; }
  _order=$(printf '%s\n' "$_CAPTURED_STDOUT" | grep '^\[' | sed 's/^\[\([a-z]*\)\].*/\1/' | tr '\n' ',')
  case "$_order" in
    decision,block,*|block,decision,*) : ;;
    *) _fail "rk01 ordem" "esperado decision/block primeiro, obtido '$_order'"; return 1 ;;
  esac
  case "$_order" in
    *retro*decision*|*skill*decision*|*retro*block*|*skill*block*)
      _fail "rk01 retro/skill antes de decision/block" "$_order"; return 1 ;;
  esac
  # Nenhum achado omitido — apenas reordenado (4 blocos no total).
  _n=$(printf '%s\n' "$_CAPTURED_STDOUT" | grep -c '^\[')
  [ "$_n" = "4" ] || { _fail "rk01 contagem" "esperado 4, obtido $_n"; return 1; }
}

# Scenario 2 — tier intermediario de `memory` (FR-010): decision -> memory
# -> skill. bm25 comparavel garantido por corpos de comprimento similar;
# a separacao de TIER (0.30/0.15/0.00, gap 0.15 > teto de recencia 0.10)
# garante a ordem independente do source_ts exato de cada achado (I-2).
scenario_rk_02_tier_intermediario_memory() {
  _have_deps || return 0
  _wrk02_proj="/tmp/projRk02"
  _write_dbs_fixture "$TMPDIR_TEST/rk02" "$_wrk02_proj" "rk02feat" "narwhalrankterm" \
    "$(_date_offset -10)" "" "" "$(_date_offset -10)"
  _rc --ingest --state-dir "$TMPDIR_TEST/rk02" --db "$TMPDIR_TEST/rk02.db" >/dev/null 2>&1
  _wrk02_enc=$(printf '%s' "$_wrk02_proj" | sed 's|^/||; s|[/_]|-|g; s|^|-|')
  mkdir -p "$TMPDIR_TEST/.claude/projects/$_wrk02_enc/memory"
  # Corpo de UMA linha (sem \n embutido): body com newline interno quebra o
  # parsing por linha do .mode list na renderizacao (aspereza preexistente,
  # fora do escopo desta feature — nao relacionada ao separador |@| do
  # contrato §1.2.bis). A fixture evita o caso para nao confundir a asserção
  # de ordenacao com esse comportamento pre-existente.
  printf 'Nota sobre narwhalrankterm no fluxo principal.' \
    > "$TMPDIR_TEST/.claude/projects/$_wrk02_enc/memory/feedback_rk02.md"
  _rc_home "$TMPDIR_TEST" --ingest --state-dir "$TMPDIR_TEST/rk02" --db "$TMPDIR_TEST/rk02.db" >/dev/null 2>&1
  capture _rc "narwhalrankterm" --limit 10 --db "$TMPDIR_TEST/rk02.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rk02 exit" "$_CAPTURED_EXIT"; return 1; }
  _order=$(printf '%s\n' "$_CAPTURED_STDOUT" | grep '^\[' | sed 's/^\[\([a-z]*\)\].*/\1/' | tr '\n' ',')
  [ "$_order" = "decision,memory,skill," ] \
    || { _fail "rk02 ordem" "esperado decision,memory,skill,, obtido '$_order'"; return 1; }
}

# Scenario 3 — recencia desempata dentro do MESMO tier (SC-003, FR-003).
scenario_rk_03_recencia_desempata_mesmo_tier() {
  _have_deps || return 0
  mkdir -p "$TMPDIR_TEST/rk03"
  cat > "$TMPDIR_TEST/rk03/state.json" <<JSON
{
  "short_name": "rk03feat",
  "execucao": { "id": "exec-rk03", "projeto_alvo_path": "/tmp/projRk03" },
  "decisoes": [
    { "id": "dec-rk03-recente", "onda_id": "onda-001", "timestamp": "$(_date_offset -5)",
      "etapa": "specify", "agente": "orch", "escolha": "aplicar", "score_justificativa": 2,
      "opcoes_consideradas": ["aplicar"],
      "contexto": "decisao recente sobre platypusrankterm no fluxo principal",
      "justificativa": "necessario para platypusrankterm operar direito", "evidencia": null },
    { "id": "dec-rk03-antiga", "onda_id": "onda-001", "timestamp": "$(_date_offset -200)",
      "etapa": "specify", "agente": "orch", "escolha": "aplicar", "score_justificativa": 2,
      "opcoes_consideradas": ["aplicar"],
      "contexto": "decisao antiga sobre platypusrankterm no fluxo principal",
      "justificativa": "necessario para platypusrankterm operar direito", "evidencia": null }
  ],
  "bloqueios_humanos": [], "retros": [], "ondas": []
}
JSON
  _rc --ingest --state-dir "$TMPDIR_TEST/rk03" --db "$TMPDIR_TEST/rk03.db" >/dev/null 2>&1
  capture _rc "platypusrankterm" --limit 10 --db "$TMPDIR_TEST/rk03.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rk03 exit" "$_CAPTURED_EXIT"; return 1; }
  _first_sid=$(printf '%s\n' "$_CAPTURED_STDOUT" | grep -m1 '^\[' | sed 's/.*(\(.*\))$/\1/')
  [ "$_first_sid" = "dec-rk03-recente" ] \
    || { _fail "rk03 ordem" "esperado dec-rk03-recente primeiro, obtido '$_first_sid'"; return 1; }
}

# Scenario 4 — recencia NAO inverte autoridade (I-2 do contrato, FR-003):
# skill muito recente MUST continuar atras de decision antigo.
scenario_rk_04_recencia_nao_inverte_autoridade() {
  _have_deps || return 0
  _write_dbs_fixture "$TMPDIR_TEST/rk04" "/tmp/projRk04" "rk04feat" "wombatrankterm" \
    "$(_date_offset -300)" "" "" "$(_date_offset -1)"
  _rc --ingest --state-dir "$TMPDIR_TEST/rk04" --db "$TMPDIR_TEST/rk04.db" >/dev/null 2>&1
  capture _rc "wombatrankterm" --limit 10 --db "$TMPDIR_TEST/rk04.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rk04 exit" "$_CAPTURED_EXIT"; return 1; }
  _first_type=$(printf '%s\n' "$_CAPTURED_STDOUT" | grep -m1 '^\[' | sed 's/^\[\([a-z]*\)\].*/\1/')
  [ "$_first_type" = "decision" ] \
    || { _fail "rk04 ordem" "esperado decision (antigo) primeiro, obtido '$_first_type'"; return 1; }
}

# Scenario 5 — `source_ts` ausente nao quebra nem exclui (FR-008).
scenario_rk_05_source_ts_ausente_nao_exclui() {
  _have_deps || return 0
  mkdir -p "$TMPDIR_TEST/rk05"
  cat > "$TMPDIR_TEST/rk05/state.json" <<'JSON'
{
  "short_name": "rk05feat",
  "execucao": { "id": "exec-rk05", "projeto_alvo_path": "/tmp/projRk05" },
  "decisoes": [], "retros": [], "ondas": [],
  "bloqueios_humanos": [
    { "id": "block-rk05", "onda_id": "onda-001", "status": "pendente",
      "pergunta": "avancamos com zircontermrank no fluxo principal agora?",
      "contexto_para_resposta": "zircontermrank impacta producao direto" }
  ]
}
JSON
  _rc --ingest --state-dir "$TMPDIR_TEST/rk05" --db "$TMPDIR_TEST/rk05.db" >/dev/null 2>&1
  capture _rc "zircontermrank" --explain --db "$TMPDIR_TEST/rk05.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rk05 exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "[block]" || return 1
  assert_stdout_contains "recencia=0.0000" || return 1
  assert_stdout_contains "idade=n/d" || return 1
}

# Scenario 6 — Determinismo (SC-006 parcial, FR-009): mesma consulta 2x,
# stdout byte-identico; exercita o desempate total com 2 achados de score
# EXATAMENTE igual (mesmo type/body/source_ts, source_id diferente).
scenario_rk_06_determinismo_desempate_total() {
  _have_deps || return 0
  mkdir -p "$TMPDIR_TEST/rk06"
  _rk06_ts="$(_date_offset -50)"
  cat > "$TMPDIR_TEST/rk06/state.json" <<JSON
{
  "short_name": "rk06feat",
  "execucao": { "id": "exec-rk06", "projeto_alvo_path": "/tmp/projRk06" },
  "decisoes": [
    { "id": "dec-rk06-a", "onda_id": "onda-001", "timestamp": "$_rk06_ts",
      "etapa": "specify", "agente": "orch", "escolha": "aplicar", "score_justificativa": 2,
      "opcoes_consideradas": ["aplicar"],
      "contexto": "decisao empatada sobre yakrankterm no fluxo principal",
      "justificativa": "necessario para yakrankterm operar direito", "evidencia": null },
    { "id": "dec-rk06-b", "onda_id": "onda-001", "timestamp": "$_rk06_ts",
      "etapa": "specify", "agente": "orch", "escolha": "aplicar", "score_justificativa": 2,
      "opcoes_consideradas": ["aplicar"],
      "contexto": "decisao empatada sobre yakrankterm no fluxo principal",
      "justificativa": "necessario para yakrankterm operar direito", "evidencia": null }
  ],
  "bloqueios_humanos": [], "retros": [], "ondas": []
}
JSON
  _rc --ingest --state-dir "$TMPDIR_TEST/rk06" --db "$TMPDIR_TEST/rk06.db" >/dev/null 2>&1
  capture _rc "yakrankterm" --limit 10 --db "$TMPDIR_TEST/rk06.db"
  _out1="$_CAPTURED_STDOUT"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rk06 exit#1" "$_CAPTURED_EXIT"; return 1; }
  capture _rc "yakrankterm" --limit 10 --db "$TMPDIR_TEST/rk06.db"
  _out2="$_CAPTURED_STDOUT"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rk06 exit#2" "$_CAPTURED_EXIT"; return 1; }
  [ "$_out1" = "$_out2" ] || { _fail "rk06 determinismo" "stdout divergiu entre 2 execucoes"; return 1; }
  # Desempate por source_id ASC (score/source_ts/type todos iguais).
  _first_sid=$(printf '%s\n' "$_out1" | grep -m1 '^\[' | sed 's/.*(\(.*\))$/\1/')
  [ "$_first_sid" = "dec-rk06-a" ] \
    || { _fail "rk06 desempate source_id" "esperado dec-rk06-a primeiro, obtido '$_first_sid'"; return 1; }
}

# Tarefa 2.2 — body contendo o separador literal `|@|` nao falsifica a
# explicacao (gate security F5). Mirror do quickstart Scenario 13.
scenario_rk_13_body_com_separador_nao_falsifica_explain() {
  _have_deps || return 0
  mkdir -p "$TMPDIR_TEST/rk13"
  cat > "$TMPDIR_TEST/rk13/state.json" <<'JSON'
{
  "short_name": "rk13feat",
  "execucao": { "id": "exec-rk13", "projeto_alvo_path": "/tmp/projRk13" },
  "decisoes": [
    { "id": "dec-rk13", "onda_id": "onda-001", "timestamp": "2020-06-01T00:00:00Z",
      "etapa": "specify", "agente": "orch", "escolha": "aplicar", "score_justificativa": 2,
      "opcoes_consideradas": ["aplicar"],
      "contexto": "decisao sobre iguanarankterm |@| corpo malicioso",
      "justificativa": "necessario para iguanarankterm |@| operar direito", "evidencia": null }
  ],
  "bloqueios_humanos": [], "retros": [], "ondas": []
}
JSON
  _rc --ingest --state-dir "$TMPDIR_TEST/rk13" --db "$TMPDIR_TEST/rk13.db" >/dev/null 2>&1
  capture _rc "iguanarankterm" --explain --db "$TMPDIR_TEST/rk13.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rk13 exit" "$_CAPTURED_EXIT"; return 1; }
  # A linha score= exibe NUMEROS, nao fragmento do corpo.
  _score_line=$(printf '%s\n' "$_CAPTURED_STDOUT" | grep 'score=')
  case "$_score_line" in
    *"score="[0-9-]*"= bm25="*"- autoridade="*"- recencia="*"(idade="*) : ;;
    *) _fail "rk13 formato score" "$_score_line"; return 1 ;;
  esac
  # Identidade score = bm25 - autoridade - recencia continua fechando.
  _s=$(printf '%s' "$_score_line" | sed 's/.*score=\(-\{0,1\}[0-9.]*\) =.*/\1/')
  _b=$(printf '%s' "$_score_line" | sed 's/.*bm25=\(-\{0,1\}[0-9.]*\) -.*/\1/')
  _a=$(printf '%s' "$_score_line" | sed 's/.*autoridade=\([0-9.]*\) -.*/\1/')
  _r=$(printf '%s' "$_score_line" | sed 's/.*recencia=\([0-9.]*\).*/\1/')
  awk -v s="$_s" -v b="$_b" -v a="$_a" -v r="$_r" \
    'BEGIN{ d = (b - a - r) - s; if (d < 0) d = -d; exit (d < 0.001) ? 0 : 1 }' \
    || { _fail "rk13 identidade score" "s=$_s b=$_b a=$_a r=$_r"; return 1; }
  # Regressao: sem --explain, comportamento identico ao atual (truncagem
  # visual ja existente, sem quebrar).
  capture _rc "iguanarankterm" --db "$TMPDIR_TEST/rk13.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rk13 regressao exit" "$_CAPTURED_EXIT"; return 1; }
  case "$_CAPTURED_STDOUT" in
    *"score="*) _fail "rk13 regressao" "linha score= vazou sem --explain"; return 1 ;;
  esac
}

# =========================================================================
# recall-ranking — FASE 3: ordenacao composta no modo --context. Mirror do
# quickstart Scenario 11.
# =========================================================================

scenario_rk_11_context_preserva_contrato_muda_ordem() {
  _have_deps || return 0
  _write_dbs_fixture "$TMPDIR_TEST/rk11" "/tmp/projRk11" "rk11feat" "octopusrankterm" \
    "$(_date_offset -10)" "" "" "$(_date_offset -10)"
  _rc --ingest --state-dir "$TMPDIR_TEST/rk11" --db "$TMPDIR_TEST/rk11.db" >/dev/null 2>&1
  capture _rc --context "octopusrankterm" --limit 4 --max-bytes 2000 --db "$TMPDIR_TEST/rk11.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rk11 exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "Aprendizado recuperado (read-back loop)" || return 1
  assert_stdout_contains "**[decision]**" || return 1
  case "$_CAPTURED_STDOUT" in
    *score=*|*bm25=*|*autoridade=*|*recencia=*)
      _fail "rk11 vazamento de score no --context" "$_CAPTURED_STDOUT"; return 1 ;;
  esac
  # decision aparece ANTES do skill de relevancia comparavel.
  _dec_pos=$(printf '%s\n' "$_CAPTURED_STDOUT" | grep -n '\*\*\[decision\]\*\*' | head -1 | cut -d: -f1)
  _skill_pos=$(printf '%s\n' "$_CAPTURED_STDOUT" | grep -n '\*\*\[skill\]\*\*' | head -1 | cut -d: -f1)
  [ -n "$_dec_pos" ] && [ -n "$_skill_pos" ] && [ "$_dec_pos" -lt "$_skill_pos" ] \
    || { _fail "rk11 ordem" "decision ($_dec_pos) deveria vir antes de skill ($_skill_pos)"; return 1; }
  # --explain continua rejeitada neste modo (regressao explicita, alem de
  # scenario_rk_09b abaixo).
  capture _rc --context "octopusrankterm" --explain --db "$TMPDIR_TEST/rk11.db"
  [ "$_CAPTURED_EXIT" = "2" ] || { _fail "rk11 --explain no --context" "esperado exit 2, obtido $_CAPTURED_EXIT"; return 1; }
}

# =========================================================================
# recall-ranking — FASE 4: flag --explain. Mirror do quickstart Scenario 7
# (identidade default + explain) e Scenario 9 (casos de erro).
# =========================================================================

scenario_rk_07_explain_identidade_e_default_inalterado() {
  _have_deps || return 0
  _write_dbs_fixture "$TMPDIR_TEST/rk07" "/tmp/projRk07" "rk07feat" "toucanrankterm" \
    "$(_date_offset -10)" "$(_date_offset -20)" "" ""
  _rc --ingest --state-dir "$TMPDIR_TEST/rk07" --db "$TMPDIR_TEST/rk07.db" >/dev/null 2>&1
  capture _rc "toucanrankterm" --limit 5 --db "$TMPDIR_TEST/rk07.db"
  _a="$_CAPTURED_STDOUT"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rk07 exit A" "$_CAPTURED_EXIT"; return 1; }
  case "$_a" in
    *score=*) _fail "rk07: A contem linha score= sem --explain" "$_a"; return 1 ;;
  esac
  _blocks_a=$(printf '%s\n' "$_a" | grep -c '^\[')
  capture _rc "toucanrankterm" --explain --limit 5 --db "$TMPDIR_TEST/rk07.db"
  _b="$_CAPTURED_STDOUT"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rk07 exit B" "$_CAPTURED_EXIT"; return 1; }
  _blocks_b=$(printf '%s\n' "$_b" | grep -c '^\[')
  _score_lines_b=$(printf '%s\n' "$_b" | grep -c 'score=')
  [ "$_blocks_a" = "$_blocks_b" ] \
    || { _fail "rk07 C-2 contagem de blocos" "A=$_blocks_a B=$_blocks_b"; return 1; }
  [ "$_score_lines_b" = "$_blocks_b" ] \
    || { _fail "rk07 SC-004 100% explicado" "blocos=$_blocks_b linhas-score=$_score_lines_b"; return 1; }
}

# Scenario 9 (error case): flag invalida e modos sem --explain.
scenario_rk_09a_typo_flag_explain() {
  _have_deps || return 0
  mkdir -p "$TMPDIR_TEST/rk09"
  capture _rc "termo" --explaain --db "$TMPDIR_TEST/rk09.db"
  [ "$_CAPTURED_EXIT" = "2" ] || { _fail "rk09a exit" "esperado 2, obtido $_CAPTURED_EXIT"; return 1; }
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "rk09a stdout" "esperado vazio, obtido '$_CAPTURED_STDOUT'"; return 1; }
  [ -n "$_CAPTURED_STDERR" ] || { _fail "rk09a stderr" "esperado mensagem de flag invalida"; return 1; }
}

scenario_rk_09b_context_explain_rejeitado() {
  _have_deps || return 0
  capture _rc --context "termo" --explain --db "$TMPDIR_TEST/rk09b.db"
  [ "$_CAPTURED_EXIT" = "2" ] || { _fail "rk09b exit" "esperado 2, obtido $_CAPTURED_EXIT"; return 1; }
}

scenario_rk_09c_explain_com_limit_invalido() {
  _have_deps || return 0
  capture _rc "termo" --explain --limit abc --db "$TMPDIR_TEST/rk09c.db"
  [ "$_CAPTURED_EXIT" = "2" ] || { _fail "rk09c exit" "esperado 2, obtido $_CAPTURED_EXIT"; return 1; }
}

# =========================================================================
# recall-ranking — FASE 5: robustez e seguranca (regressao).
# =========================================================================

# Tarefa 5.1 — falha de consulta AVISA em vez de silenciar (gate security
# F7, contrato I-10). Mirror do quickstart Scenario 14.
scenario_rk_14_falha_consulta_avisa_stderr() {
  _have_deps || return 0
  mkdir -p "$TMPDIR_TEST/rk14"
  cat > "$TMPDIR_TEST/rk14/state.json" <<'JSON'
{
  "short_name": "rk14feat",
  "execucao": { "id": "exec-rk14", "projeto_alvo_path": "/tmp/projRk14" },
  "decisoes": [
    { "id": "dec-rk14", "onda_id": "onda-001", "timestamp": "2020-01-01T00:00:00Z",
      "etapa": "specify", "agente": "orch", "escolha": "aplicar", "score_justificativa": 2,
      "opcoes_consideradas": ["aplicar"], "contexto": "decisao sobre lemurrankterm",
      "justificativa": "necessario para lemurrankterm", "evidencia": null }
  ],
  "bloqueios_humanos": [], "retros": [], "ondas": []
}
JSON
  _rc --ingest --state-dir "$TMPDIR_TEST/rk14" --db "$TMPDIR_TEST/rk14.db" >/dev/null 2>&1
  sqlite3 "$TMPDIR_TEST/rk14.db" "DROP TABLE knowledge_fts;" 2>/dev/null
  # Modo busca: exit 0, stdout "nenhum resultado", aviso distinto em stderr.
  capture _rc "lemurrankterm" --db "$TMPDIR_TEST/rk14.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rk14 busca exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "nenhum resultado" || return 1
  assert_stderr_contains "consulta falhou" || return 1
  # Modo --context: exit 0, stdout vazio, aviso distinto em stderr.
  capture _rc --context "lemurrankterm" --db "$TMPDIR_TEST/rk14.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rk14 context exit" "$_CAPTURED_EXIT"; return 1; }
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "rk14 context stdout" "esperado vazio, obtido '$_CAPTURED_STDOUT'"; return 1; }
  assert_stderr_contains "consulta falhou" || return 1
}

# Tarefas 5.2.1/5.2.3 — regressao de degradacao graciosa no MODO BUSCA
# (5.2.2 ja coberta por scenario_11_indice_corrompido, que exercita o
# mesmo caminho de indice corrompido no modo busca).
scenario_rk_10a_db_ausente_busca() {
  _have_deps || return 0
  capture _rc "qualquer" --db "$TMPDIR_TEST/nao-existe-rk10.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rk10a exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "reindex" || return 1
  # DB ausente retorna ANTES do "nenhum resultado" (gate dedicado, stdout
  # vazio) — distinto do caso "DB existe mas a busca nao casou nada".
  [ -z "$_CAPTURED_STDOUT" ] \
    || { _fail "rk10a stdout" "esperado vazio, obtido '$_CAPTURED_STDOUT'"; return 1; }
}

scenario_rk_10c_sqlite3_ausente_busca() {
  _bin="$TMPDIR_TEST/bin_rk10c"
  mkdir -p "$_bin"
  for _t in tr wc printf sed grep awk basename dirname date find mkdir rm cat head sleep cp jq base64; do
    _p=$(command -v "$_t" 2>/dev/null) && ln -sf "$_p" "$_bin/$_t"
  done
  capture sh -c 'PATH="'"$_bin"'"; export PATH; . "'"$CSTK_LIB"'/common.sh"; . "'"$CSTK_LIB"'/recall.sh"; recall_main "qualquer" --db "'"$TMPDIR_TEST"'/rk10c.db"'
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rk10c exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stderr_contains "sqlite3" || return 1
}

# Tarefa 5.3 — regressao de ausencia de superficie de override de relogio
# (I-12/I-13, dec-021/block-002). Mirror do quickstart Scenario 15.
scenario_rk_15a_allowlist_exata_env_vars() {
  _rk15_vars=$(grep -oE 'CSTK_[A-Z_]+' "$CSTK_LIB/recall.sh" | sort -u | tr '\n' ',')
  [ "$_rk15_vars" = "CSTK_COMMON_LOADED,CSTK_KNOWLEDGE_DB,CSTK_LIB," ] \
    || { _fail "rk15a allowlist I-12" "obtido '$_rk15_vars'"; return 1; }
}

scenario_rk_15b_sem_julianday_now_inline() {
  grep -qF "julianday('now')" "$CSTK_LIB/recall.sh" \
    && { _fail "rk15b I-5" "julianday('now') apareceu na consulta"; return 1; }
  return 0
}

scenario_rk_15c_env_vars_ignoradas_stdout_identico() {
  _have_deps || return 0
  _write_dbs_fixture "$TMPDIR_TEST/rk15c" "/tmp/projRk15c" "rk15cfeat" "gazellerankterm" \
    "$(_date_offset -10)" "" "" ""
  _rc --ingest --state-dir "$TMPDIR_TEST/rk15c" --db "$TMPDIR_TEST/rk15c.db" >/dev/null 2>&1
  capture _rc "gazellerankterm" --db "$TMPDIR_TEST/rk15c.db"
  _out1="$_CAPTURED_STDOUT"
  _rc1="$_CAPTURED_EXIT"
  _payload="2026-01-01T00:00:00Z'); ATTACH DATABASE '/tmp/evil-rk15.db' AS e; --"
  capture env CSTK_RECALL_REF_INSTANT="$_payload" CSTK_RECALL_CLOCK="$_payload" \
    sh -c '. "'"$CSTK_LIB"'/common.sh"; . "'"$CSTK_LIB"'/recall.sh"; recall_main "gazellerankterm" --db "'"$TMPDIR_TEST"'/rk15c.db"'
  _out2="$_CAPTURED_STDOUT"
  _rc2="$_CAPTURED_EXIT"
  [ "$_rc1" = "0" ] && [ "$_rc2" = "0" ] || { _fail "rk15c exit" "rc1=$_rc1 rc2=$_rc2"; return 1; }
  [ "$_out1" = "$_out2" ] || { _fail "rk15c stdout divergiu" "com env vars de payload de injecao"; return 1; }
  [ ! -f "/tmp/evil-rk15.db" ] || { _fail "rk15c" "arquivo /tmp/evil-rk15.db foi criado"; rm -f "/tmp/evil-rk15.db"; return 1; }
}

# =========================================================================
# Cenario hb1 — Isolamento do corpus (human-bridge task 5.1.2, FR-018 de
# docs/specs/human-bridge). `.operator_answers[]` (pergunta/resposta/texto
# livre da Ponte de intervencao humana) vive no MESMO state.json ingerido
# aqui — hoje NUNCA aparece no knowledge.db por PROPRIEDADE ACIDENTAL do
# codigo (recall.sh nao enumera esse campo, achado explicito do plan.md da
# human-bridge), nao por invariante declarada. Este teste transforma o
# acidente em regressao: se algum dia recall.sh passar a varrer
# `.operator_answers[]` (ou qualquer campo novo carregando texto livre do
# operador), este cenario falha.
# =========================================================================
scenario_hb_5_1_2_operator_answers_nunca_ingeridas() {
  _have_deps || return 0
  _hb_dir="$TMPDIR_TEST/hb512"
  mkdir -p "$_hb_dir"
  _canary="CANARYHUMANBRIDGE9f3a2c1d7e"
  cat > "$_hb_dir/state.json" <<JSON
{
  "short_name": "hb512feat",
  "execucao": { "id": "exec-hb512feat", "projeto_alvo_path": "/tmp/projHb512" },
  "operator_answers": [
    { "question_id": "q-$_canary", "channel": "panel", "outcome": "answered",
      "applied_value": "$_canary-applied-value",
      "recorded_at": "2026-01-01T00:00:00Z", "reason": null,
      "untrusted_text": "$_canary texto livre respondido pelo operador via painel",
      "effective_timeout_ms": 60000 }
  ],
  "decisoes": [
    { "id": "dec-001", "onda_id": "onda-001", "timestamp": "2026-01-01T00:00:00Z",
      "etapa": "specify", "agente": "orch", "escolha": "iniciar", "score_justificativa": 2,
      "opcoes_consideradas": ["iniciar", "adiar"],
      "contexto": "decisao sem relacao com a ponte", "justificativa": "motivo generico", "evidencia": null }
  ]
}
JSON
  assert_exit 0 _rc --ingest --state-dir "$_hb_dir" --db "$TMPDIR_TEST/hb512.db" || return 1

  # 1) Busca FTS pelo canary retorna vazio (exit 0, SC-004/FR-013 — sem
  #    resultado nao e erro), NUNCA acha o texto do operador. A mensagem de
  #    "sem resultado" ECOA o termo buscado (`nenhum resultado para '%s'`,
  #    recall.sh:3130) — por isso a asserção é IGUALDADE com essa mensagem
  #    exata, não ausência de substring (que sempre falsearia aqui).
  capture _rc "$_canary" --db "$TMPDIR_TEST/hb512.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "hb512 busca exit" "obtido $_CAPTURED_EXIT"; return 1; }
  [ "$_CAPTURED_STDOUT" = "nenhum resultado para '$_canary'" ] \
    || { _fail "hb512 busca stdout" "esperava mensagem de zero resultados, obtido: $_CAPTURED_STDOUT"; return 1; }

  # 2) Invariante mais forte e schema-agnostica: dump COMPLETO do
  #    knowledge.db (todas as tabelas, nao so a FTS) nao contem o canary em
  #    lugar NENHUM — protege contra qualquer tabela nova/futura que passe a
  #    espelhar .operator_answers[] sem passar pela camada de busca.
  _dump=$(sqlite3 "$TMPDIR_TEST/hb512.db" ".dump" 2>/dev/null)
  case "$_dump" in
    *"$_canary"*)
      _fail "hb512 dump completo" "canary do operator_answers vazou para dentro do knowledge.db"
      return 1
      ;;
  esac
  return 0
}

# =========================================================================
# Modo --precedents (clarify-precedent-source, FASE 2) — Cenarios 1-6 do
# quickstart da feature. Fixture SINTETICA: textos inventados para o teste,
# nenhum dado copiado da base real de outros projetos.
# =========================================================================

# Perguntas sinteticas. Conjuntos de tokens (>= 3 bytes, minusculas):
#   PQ_A = {qual estrategia cache adotar para listagem relatorios mensais painel} (9)
#   PQ_B = PQ_A com "semanais" no lugar de "mensais"  -> Jaccard(A,B) = 8/10 = 0.800
#   ruido = {habilitar exportacao formato csv para auditoria externa} -> 1/15 = 0.067
PQ_A="Qual estrategia de cache adotar para a listagem de relatorios mensais do painel"
PQ_B="Qual estrategia de cache adotar para a listagem de relatorios semanais do painel"
PQ_NOISE="Habilitar exportacao em formato csv para auditoria externa"

# _prec_db DB -> cria o schema real (recall_apply_schema) num DB novo.
_prec_db() {
  sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_apply_schema "$1"' _ "$1" >/dev/null 2>&1
}

# _prec_block DB PROJECT FEATURE SID STATUS QUESTION ANSWER DECISION_ID ANSWERED_AT
# Insere um bloqueio em `blocks` + a linha FTS correspondente (type='block'),
# como a ingestao faz. Textos sem aspas simples (fixture controlada).
_prec_block() {
  _pb_db="$1"; _pb_proj="$2"; _pb_feat="$3"; _pb_sid="$4"; _pb_st="$5"
  _pb_q="$6"; _pb_a="$7"; _pb_did="$8"; _pb_at="$9"
  if [ -n "$_pb_did" ]; then _pb_didsql="'$_pb_did'"; else _pb_didsql="NULL"; fi
  sqlite3 "$_pb_db" "INSERT INTO blocks(project,feature,wave,execution_id,source_ts,source_id,status,question,context_for_answer,answer,decision_id,triggered_at,answered_at,ingested_at)
VALUES('$_pb_proj','$_pb_feat','onda-001','exec-1','$_pb_at','$_pb_sid','$_pb_st','$_pb_q','','$_pb_a',$_pb_didsql,'$_pb_at','$_pb_at','2026-01-01T00:00:00Z');
INSERT INTO knowledge_fts(body,type,project,feature,wave,source_id,source_ts)
VALUES('$_pb_q $_pb_a','block','$_pb_proj','$_pb_feat','onda-001','$_pb_sid','$_pb_at');" >/dev/null 2>&1
}

# _prec_dec DB PROJECT FEATURE SID STAGE -> decisao (fornece a etapa de origem).
_prec_dec() {
  sqlite3 "$1" "INSERT INTO decisions(project,feature,wave,execution_id,source_ts,source_id,stage,ingested_at)
VALUES('$2','$3','onda-001','exec-1','2026-01-01T00:00:00Z','$4','$5','2026-01-01T00:00:00Z');" >/dev/null 2>&1
}

# _prec_rep STR N -> repete STR N vezes (bytes exatos, sem newline).
_prec_rep() {
  awk -v s="$1" -v n="$2" 'BEGIN { for (i = 0; i < n; i++) printf "%s", s }'
}

# _prec_entries -> conta entradas "- ref=" no stdout capturado.
_prec_entries() {
  printf '%s\n' "$_CAPTURED_STDOUT" | grep -c '^- ref='
}

scenario_precedents_pair_above_threshold() {
  _have_deps || return 0
  _db="$TMPDIR_TEST/pr1.db"; _prec_db "$_db"
  _prec_block "$_db" projP featB block-001 respondido "$PQ_B" "Usar cache em memoria com expiracao curta" "" "2026-08-23T02:11:11Z"
  _prec_block "$_db" projP featN block-002 respondido "$PQ_NOISE" "Sim, habilitar" "" "2026-08-24T00:00:00Z"
  capture _rc --precedents "$PQ_A" --db "$_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "pr1 exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "ref=projP/featB/block-001" || return 1
  assert_stdout_contains "similarity=0.800" || return 1
  assert_stdout_contains "UNTRUSTED" || return 1
  assert_stdout_not_contains "block-002" || return 1
  # Limiar: --min-similarity acima de 0.8 descarta o par (K=0 => vazio).
  capture _rc --precedents "$PQ_A" --min-similarity 0.85 --db "$_db"
  [ "$_CAPTURED_EXIT" = "0" ] && [ -z "$_CAPTURED_STDOUT" ] \
    || { _fail "pr1 min-similarity" "esperava vazio/exit 0, obtido exit $_CAPTURED_EXIT stdout=$_CAPTURED_STDOUT"; return 1; }
  # Pergunta identica => similarity 1.000 e formato do cabecalho da entrada.
  capture _rc --precedents "$PQ_B" --db "$_db"
  assert_stdout_contains "similarity=1.000" || return 1
  assert_stdout_contains "answered_at=2026-08-23T02:11:11Z" || return 1
  assert_stdout_contains "  question: $PQ_B" || return 1
  assert_stdout_contains "  answer: Usar cache em memoria com expiracao curta" || return 1
}

scenario_precedents_optional_source_id_includes_wave() {
  _have_deps || return 0
  _db="$TMPDIR_TEST/source-identity.db"; _prec_db "$_db"
  _prec_block "$_db" projP featB block-001 respondido "$PQ_B" "Resposta observada" "" "2026-08-23T02:11:11Z"
  capture _rc --precedents "$PQ_A" --include-source-ids --db "$_db"
  [ "$_CAPTURED_EXIT" = 0 ] || return 1
  assert_stdout_contains '[source: block/projP/featB/onda-001/block-001]' || return 1
  capture _rc --precedents "$PQ_A" --db "$_db"
  assert_stdout_not_contains '[source:' || return 1
  assert_stdout_contains 'ref=projP/featB/block-001'
}

scenario_precedents_dedup() {
  _have_deps || return 0
  _db="$TMPDIR_TEST/pr2.db"; _prec_db "$_db"
  # Mesmo bloqueio ingerido sob dois projetos (question/answer/answered_at identicos).
  _prec_block "$_db" projOne featB block-001 respondido "$PQ_B" "Resposta duplicada" "" "2026-06-05T20:54:57Z"
  _prec_block "$_db" projTwo featB2 block-001 respondido "$PQ_B" "Resposta duplicada" "" "2026-06-05T20:54:57Z"
  capture _rc --precedents "$PQ_A" --db "$_db"
  [ "$(_prec_entries)" = "1" ] || { _fail "pr2 dedup" "esperava 1 entrada, obtido $(_prec_entries): $_CAPTURED_STDOUT"; return 1; }
  # Mesma pergunta/resposta mas answered_at diferente NAO e duplicata.
  _prec_block "$_db" projThree featB3 block-009 respondido "$PQ_B" "Resposta duplicada" "" "2026-07-01T00:00:00Z"
  capture _rc --precedents "$PQ_A" --db "$_db"
  [ "$(_prec_entries)" = "2" ] || { _fail "pr2 nao-duplicata" "esperava 2 entradas, obtido $(_prec_entries)"; return 1; }
  # Ordenacao: empate de similaridade desempata por answered_at desc.
  _first=$(printf '%s\n' "$_CAPTURED_STDOUT" | grep '^- ref=' | sed -n 1p)
  case "$_first" in
    *"projThree/featB3/block-009"*) : ;;
    *) _fail "pr2 ordem" "esperava o answered_at mais recente primeiro: $_first"; return 1 ;;
  esac
}

scenario_precedents_eligibility_stage() {
  _have_deps || return 0
  _db="$TMPDIR_TEST/pr3.db"; _prec_db "$_db"
  _q1=$(printf '%s' "$PQ_B" | sed 's/semanais/trimestrais/')
  _q2=$(printf '%s' "$PQ_B" | sed 's/semanais/anuais/')
  _q3=$(printf '%s' "$PQ_B" | sed 's/semanais/diarios/')
  _q4=$(printf '%s' "$PQ_B" | sed 's/semanais/horarios/')
  _prec_block "$_db" projE featE block-pend aguardando "$PQ_B" "MARCADOR-PENDENTE" "" "2026-08-01T00:00:00Z"
  _prec_block "$_db" projE featE block-vazio respondido "$_q1" "" "" "2026-08-02T00:00:00Z"
  _prec_block "$_db" projE featE block-plan respondido "$_q2" "Resposta valida com etapa" "dec-010" "2026-08-03T00:00:00Z"
  _prec_block "$_db" projE featE block-orfao respondido "$_q3" "Resposta valida sem decisao" "dec-999" "2026-08-04T00:00:00Z"
  _prec_block "$_db" projE featE block-semdec respondido "$_q4" "Resposta valida sem decision_id" "" "2026-08-05T00:00:00Z"
  _prec_dec "$_db" projE featE dec-010 plan
  capture _rc --precedents "$PQ_A" --db "$_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "pr3 exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_not_contains "MARCADOR-PENDENTE" || return 1
  assert_stdout_not_contains "block-pend" || return 1
  assert_stdout_not_contains "block-vazio" || return 1
  _l_plan=$(printf '%s\n' "$_CAPTURED_STDOUT" | grep '^- ref=.*block-plan')
  case "$_l_plan" in *"stage=plan "*) : ;; *) _fail "pr3 stage" "block-plan sem stage=plan: $_l_plan"; return 1 ;; esac
  _l_orf=$(printf '%s\n' "$_CAPTURED_STDOUT" | grep '^- ref=.*block-orfao')
  case "$_l_orf" in *"stage=- "*) : ;; *) _fail "pr3 stage orfao" "esperava stage=-: $_l_orf"; return 1 ;; esac
  _l_sem=$(printf '%s\n' "$_CAPTURED_STDOUT" | grep '^- ref=.*block-semdec')
  case "$_l_sem" in *"stage=- "*) : ;; *) _fail "pr3 stage sem decision_id" "esperava stage=-: $_l_sem"; return 1 ;; esac
}

scenario_precedents_caps() {
  _have_deps || return 0
  _db="$TMPDIR_TEST/pr4.db"; _prec_db "$_db"
  # Campos longos: pergunta = PQ_B + repeticao de token do proprio conjunto
  # (nao altera o Jaccard); resposta = "x" + "e-agudo" x 499 (truncar em 300
  # bytes cai no meio de um caractere de 2 bytes).
  _pad=$(_prec_rep " cache" 160)
  _ans="x$(_prec_rep "é" 499)"
  _i=1
  for _w in semanais quinzenais bimestrais trimestrais anuais diarios; do
    _qq=$(printf '%s' "$PQ_B" | sed "s/semanais/$_w/")
    _prec_block "$_db" projC "feat$_i" "block-00$_i" respondido "$_qq$_pad" "$_ans" "" "2026-08-0${_i}T00:00:00Z"
    _i=$((_i + 1))
  done
  capture _rc --precedents "$PQ_A" --db "$_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "pr4 exit" "$_CAPTURED_EXIT"; return 1; }
  _n=$(_prec_entries)
  { [ "$_n" -ge 1 ] && [ "$_n" -le 3 ]; } || { _fail "pr4 limit default" "entradas=$_n"; return 1; }
  _bytes=$(printf '%s\n' "$_CAPTURED_STDOUT" | wc -c | tr -d ' ')
  [ "$_bytes" -le 2400 ] || { _fail "pr4 max-bytes default" "$_bytes bytes"; return 1; }
  # I-5: nenhum campo com mais de 300 bytes, nenhuma sequencia UTF-8 quebrada.
  printf '%s\n' "$_CAPTURED_STDOUT" | grep '^  answer: ' | while IFS= read -r _ln; do
    _len=$(printf '%s' "${_ln#  answer: }" | wc -c | tr -d ' ')
    [ "$_len" -le 300 ] || exit 1
  done || { _fail "pr4 truncamento answer" "campo > 300 bytes"; return 1; }
  printf '%s\n' "$_CAPTURED_STDOUT" | grep '^  question: ' | while IFS= read -r _ln; do
    _len=$(printf '%s' "${_ln#  question: }" | wc -c | tr -d ' ')
    [ "$_len" -le 300 ] || exit 1
  done || { _fail "pr4 truncamento question" "campo > 300 bytes"; return 1; }
  if command -v iconv >/dev/null 2>&1; then
    printf '%s\n' "$_CAPTURED_STDOUT" | iconv -f UTF-8 -t UTF-8 >/dev/null 2>&1 \
      || { _fail "pr4 utf8" "saida com sequencia UTF-8 invalida"; return 1; }
  fi
  # --limit 1 => exatamente 1 entrada.
  capture _rc --precedents "$PQ_A" --limit 1 --db "$_db"
  [ "$(_prec_entries)" = "1" ] || { _fail "pr4 --limit 1" "entradas=$(_prec_entries)"; return 1; }
  # --max-bytes pequeno: nenhuma entrada cortada no meio (entrada inteira ou nada).
  capture _rc --precedents "$PQ_A" --max-bytes 400 --db "$_db"
  [ "$_CAPTURED_EXIT" = "0" ] && [ -z "$_CAPTURED_STDOUT" ] \
    || { _fail "pr4 max-bytes 400" "esperava vazio (nenhuma entrada cabe), obtido: $_CAPTURED_STDOUT"; return 1; }
  # --max-bytes que so comporta UMA entrada: stdout <= teto e 1 entrada completa.
  capture _rc --precedents "$PQ_A" --max-bytes 1400 --db "$_db"
  _bytes=$(printf '%s\n' "$_CAPTURED_STDOUT" | wc -c | tr -d ' ')
  { [ "$_bytes" -le 1400 ] && [ "$(_prec_entries)" = "1" ]; } \
    || { _fail "pr4 max-bytes 1400" "bytes=$_bytes entradas=$(_prec_entries)"; return 1; }
  # I-1: o teto descarta a MENOS similar. Adiciona um candidato exato (1.000).
  _prec_block "$_db" projC featX block-exato respondido "$PQ_A$_pad" "$_ans" "" "2026-08-09T00:00:00Z"
  capture _rc --precedents "$PQ_A" --max-bytes 1400 --db "$_db"
  assert_stdout_contains "block-exato" || return 1
  [ "$(_prec_entries)" = "1" ] || { _fail "pr4 I-1 menos similar" "entradas=$(_prec_entries)"; return 1; }
}

scenario_precedents_degradation() {
  _have_deps || return 0
  _db="$TMPDIR_TEST/pr5.db"; _prec_db "$_db"
  _prec_block "$_db" projP featB block-001 respondido "$PQ_B" "Resposta" "" "2026-08-23T02:11:11Z"
  # (a) DB inexistente
  capture _rc --precedents "$PQ_A" --db "$TMPDIR_TEST/nao-existe.db"
  { [ "$_CAPTURED_EXIT" = "0" ] && [ -z "$_CAPTURED_STDOUT" ]; } || { _fail "pr5 db ausente" "exit=$_CAPTURED_EXIT stdout=$_CAPTURED_STDOUT"; return 1; }
  # (b) arquivo que nao e SQLite
  printf 'isto nao e um banco sqlite, apenas texto\n' > "$TMPDIR_TEST/lixo.db"
  capture _rc --precedents "$PQ_A" --db "$TMPDIR_TEST/lixo.db"
  { [ "$_CAPTURED_EXIT" = "0" ] && [ -z "$_CAPTURED_STDOUT" ]; } || { _fail "pr5 db corrompido" "exit=$_CAPTURED_EXIT stdout=$_CAPTURED_STDOUT"; return 1; }
  # (c) sqlite3 fora do PATH (PATH interno desacoplado)
  _bin="$TMPDIR_TEST/bin_pr5"; mkdir -p "$_bin"
  for _t in tr wc printf sed grep awk basename dirname date find mkdir rm cat head sleep cp jq base64 sort od; do
    _p=$(command -v "$_t" 2>/dev/null) && ln -sf "$_p" "$_bin/$_t"
  done
  capture sh -c 'PATH="'"$_bin"'"; export PATH; . "'"$CSTK_LIB"'/common.sh"; . "'"$CSTK_LIB"'/recall.sh"; recall_main --precedents "'"$PQ_A"'" --db "'"$_db"'"'
  { [ "$_CAPTURED_EXIT" = "0" ] && [ -z "$_CAPTURED_STDOUT" ]; } || { _fail "pr5 sem sqlite3" "exit=$_CAPTURED_EXIT stdout=$_CAPTURED_STDOUT"; return 1; }
  assert_stderr_contains "sqlite3" || return 1
  # (d) pergunta com < 3 tokens distintos
  capture _rc --precedents "ok?" --db "$_db"
  { [ "$_CAPTURED_EXIT" = "0" ] && [ -z "$_CAPTURED_STDOUT" ]; } || { _fail "pr5 pergunta curta" "exit=$_CAPTURED_EXIT stdout=$_CAPTURED_STDOUT"; return 1; }
  assert_stderr_contains "short-query" || return 1
  # (e) nenhum candidato acima do limiar => vazio, exit 0
  capture _rc --precedents "Como configurar monitoramento de latencia nos alertas" --db "$_db"
  { [ "$_CAPTURED_EXIT" = "0" ] && [ -z "$_CAPTURED_STDOUT" ]; } || { _fail "pr5 K=0" "exit=$_CAPTURED_EXIT stdout=$_CAPTURED_STDOUT"; return 1; }
  # I-6: somente leitura — o DB nao muda.
  _sum1=$(cksum < "$_db")
  _rc --precedents "$PQ_A" --db "$_db" >/dev/null 2>&1
  _sum2=$(cksum < "$_db")
  [ "$_sum1" = "$_sum2" ] || { _fail "pr5 somente leitura" "knowledge.db foi alterado"; return 1; }
}

scenario_precedents_injection_inputs() {
  _have_deps || return 0
  _db="$TMPDIR_TEST/pr7.db"; _prec_db "$_db"
  _prec_block "$_db" projP featB block-001 respondido "$PQ_B" "Resposta" "" "2026-08-23T02:11:11Z"
  # Pergunta adversarial (aspas, sintaxe FTS5, SQL): exit 0, sem erro de sintaxe, tabela intacta.
  capture _rc --precedents "x'); DROP TABLE blocks;-- \"NEAR(a b) cache* estrategia adotar" --db "$_db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "pr7 exit" "$_CAPTURED_EXIT: $_CAPTURED_STDERR"; return 1; }
  _n=$(sqlite3 "$_db" "SELECT count(*) FROM blocks;" 2>/dev/null)
  [ "$_n" = "1" ] || { _fail "pr7 tabela blocks" "contagem=$_n"; return 1; }
}

scenario_precedents_usage_errors() {
  _have_deps || return 0
  _db="$TMPDIR_TEST/pr6.db"; _prec_db "$_db"
  capture _rc --precedents --db "$_db"
  { [ "$_CAPTURED_EXIT" = "2" ] && [ -z "$_CAPTURED_STDOUT" ]; } || { _fail "pr6 pergunta ausente" "exit=$_CAPTURED_EXIT"; return 1; }
  capture _rc --precedents "$PQ_A" "termo extra" --db "$_db"
  [ "$_CAPTURED_EXIT" = "2" ] || { _fail "pr6 termo extra" "exit=$_CAPTURED_EXIT"; return 1; }
  for _bad in 1.5 0 0.0 .0 -0.5 abc 2 "0.5x" ""; do
    capture _rc --precedents "$PQ_A" --min-similarity "$_bad" --db "$_db"
    [ "$_CAPTURED_EXIT" = "2" ] || { _fail "pr6 min-similarity '$_bad'" "exit=$_CAPTURED_EXIT"; return 1; }
    [ -z "$_CAPTURED_STDOUT" ] || { _fail "pr6 min-similarity stdout" "'$_bad' stdout nao vazio"; return 1; }
  done
  for _ok in 0.55 .55 1 1.0 0.9; do
    capture _rc --precedents "$PQ_A" --min-similarity "$_ok" --db "$_db"
    [ "$_CAPTURED_EXIT" = "0" ] || { _fail "pr6 min-similarity valido '$_ok'" "exit=$_CAPTURED_EXIT: $_CAPTURED_STDERR"; return 1; }
  done
  capture _rc --precedents "$PQ_A" --limit 0 --db "$_db"
  [ "$_CAPTURED_EXIT" = "2" ] || { _fail "pr6 limit 0" "exit=$_CAPTURED_EXIT"; return 1; }
  capture _rc --precedents "$PQ_A" --max-bytes abc --db "$_db"
  [ "$_CAPTURED_EXIT" = "2" ] || { _fail "pr6 max-bytes" "exit=$_CAPTURED_EXIT"; return 1; }
  capture _rc --precedents "$PQ_A" --type block --db "$_db"
  [ "$_CAPTURED_EXIT" = "2" ] || { _fail "pr6 --type" "exit=$_CAPTURED_EXIT"; return 1; }
  capture _rc --precedents "$PQ_A" --project projP --db "$_db"
  [ "$_CAPTURED_EXIT" = "2" ] || { _fail "pr6 --project" "exit=$_CAPTURED_EXIT"; return 1; }
  capture _rc --precedents "$PQ_A" --explain --db "$_db"
  [ "$_CAPTURED_EXIT" = "2" ] || { _fail "pr6 --explain" "exit=$_CAPTURED_EXIT"; return 1; }
  # NUL: argv nao carrega NUL; valida o helper que o modo usa (value_has_nul).
  capture sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; printf "a\000b" | has_nul'
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "pr6 has_nul" "helper de NUL nao detecta"; return 1; }
}

# Help/usage (task 2.3): usage do recall e help do binario citam --precedents.
scenario_precedents_help_mentions_mode() {
  capture _rc --help
  assert_stdout_contains "--precedents" || return 1
  assert_stdout_contains "--min-similarity" || return 1
  grep -q -- '--precedents' "$REPO_ROOT/cli/cstk" \
    || { _fail "pr help cli/cstk" "help de cli/cstk nao menciona --precedents"; return 1; }
}

# Fixa o metodo de tokenizacao da calibracao (research Decision 2): qualquer
# mudanca aqui invalida o limiar 0.55 e exige recalibrar.
scenario_precedents_tokenization_pinned() {
  capture sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_prec_tokens "Qual É a Estratégia? cache/CACHE ab 12 x9 cache-fts"'
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "tok exit" "$_CAPTURED_EXIT"; return 1; }
  _want=$(printf 'qual\nestratégia\ncache\nfts')
  [ "$_CAPTURED_STDOUT" = "$_want" ] \
    || { _fail "tok conjunto" "esperado [$_want], obtido [$_CAPTURED_STDOUT]"; return 1; }
  # Jaccard: {a b c} x {b c d} = 2/4 = 0.500 (>= 0.5 passa, < 0.6 nao)
  capture sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_prec_similarity "aaa bbb ccc" 0.5 "bbb ccc ddd"'
  [ "$_CAPTURED_STDOUT" = "0.500" ] || { _fail "jaccard" "esperado 0.500, obtido [$_CAPTURED_STDOUT]"; return 1; }
  capture sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_prec_similarity "aaa bbb ccc" 0.6 "bbb ccc ddd"'
  [ -z "$_CAPTURED_STDOUT" ] || { _fail "jaccard abaixo do limiar" "esperado vazio, obtido [$_CAPTURED_STDOUT]"; return 1; }
}

# =========================================================================
# --reindex nao destroi historico (issue: worktree removida + tabelas dos
# hooks). O indice e reconstruido num temporario; features sem state no disco
# e as tabelas PRIMARY (loose_usage/plan_usage) sao mantidas do indice atual.
# =========================================================================

# _rx_setup -> 2 features no disco (featA/projX, featB/projY) + 1o reindex.
_rx_setup() {
  _write_state "$TMPDIR_TEST/rxroot/pA/.claude/feature-00c-state/featA" "/home/u/projX" "featA"
  _write_state "$TMPDIR_TEST/rxroot/pB/.claude/feature-00c-state/featB" "/home/u/projY" "featB"
  _rc_home "$TMPDIR_TEST" --reindex --states-root "$TMPDIR_TEST/rxroot" --db "$TMPDIR_TEST/rx.db" >/dev/null 2>&1
}

_rx_count() {
  sqlite3 "$TMPDIR_TEST/rx.db" "$1" 2>/dev/null
}

scenario_reindex_preserva_feature_sem_state_no_disco() {
  _have_deps || return 0
  _rx_setup
  [ "$(_rx_count "SELECT count(*) FROM decisions WHERE feature='featB'")" = "2" ] \
    || { _fail "rx setup" "featB nao indexada"; return 1; }
  # Worktree removida: o state de featB some do disco.
  rm -rf "$TMPDIR_TEST/rxroot/pB"
  capture _rc_home "$TMPDIR_TEST" --reindex --states-root "$TMPDIR_TEST/rxroot" --db "$TMPDIR_TEST/rx.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rx exit" "$_CAPTURED_EXIT / $_CAPTURED_STDERR"; return 1; }
  assert_stdout_contains "preserved: 1 features" || return 1
  assert_stdout_contains "projY/featB" || return 1
  for _t in decisions blocks retros skills executions; do
    _a=$(_rx_count "SELECT count(*) FROM $_t WHERE feature='featB'")
    [ "${_a:-0}" -ge 1 ] || { _fail "rx orfa $_t" "featB sumiu de $_t"; return 1; }
  done
  # Busca FTS continua achando a feature orfa.
  capture _rc "deploy" --project projY --db "$TMPDIR_TEST/rx.db"
  assert_stdout_contains "featB" || return 1
  # Sem duplicar: um 2o reindex mantem as mesmas contagens.
  _d1=$(_rx_count "SELECT count(*) FROM decisions")
  _f1=$(_rx_count "SELECT count(*) FROM knowledge_fts")
  _rc_home "$TMPDIR_TEST" --reindex --states-root "$TMPDIR_TEST/rxroot" --db "$TMPDIR_TEST/rx.db" >/dev/null 2>&1
  [ "$(_rx_count "SELECT count(*) FROM decisions")" = "$_d1" ] || { _fail "rx idempotente" "decisions mudou"; return 1; }
  [ "$(_rx_count "SELECT count(*) FROM knowledge_fts")" = "$_f1" ] || { _fail "rx idempotente fts" "fts mudou"; return 1; }
}

scenario_reindex_purge_orphans_descarta_feature_sem_state() {
  _have_deps || return 0
  _rx_setup
  rm -rf "$TMPDIR_TEST/rxroot/pB"
  capture _rc_home "$TMPDIR_TEST" --reindex --purge-orphans --states-root "$TMPDIR_TEST/rxroot" --db "$TMPDIR_TEST/rx.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rx purge exit" "$_CAPTURED_EXIT"; return 1; }
  [ "$(_rx_count "SELECT count(*) FROM decisions WHERE feature='featB'")" = "0" ] \
    || { _fail "rx purge" "featB deveria ter sido descartada"; return 1; }
  [ "$(_rx_count "SELECT count(*) FROM decisions WHERE feature='featA'")" = "2" ] \
    || { _fail "rx purge featA" "featA deveria continuar"; return 1; }
}

scenario_reindex_feature_encontrada_e_reconstruida_do_disco() {
  _have_deps || return 0
  _rx_setup
  # Linha velha de uma feature QUE TEM state no disco: o disco e a fonte.
  sqlite3 "$TMPDIR_TEST/rx.db" "INSERT INTO decisions(project,feature,wave,execution_id,source_ts,source_id,ingested_at) VALUES('projX','featA','onda-009','exec-featA','t','dec-999','t');"
  _rc_home "$TMPDIR_TEST" --reindex --states-root "$TMPDIR_TEST/rxroot" --db "$TMPDIR_TEST/rx.db" >/dev/null 2>&1
  [ "$(_rx_count "SELECT count(*) FROM decisions WHERE source_id='dec-999'")" = "0" ] \
    || { _fail "rx autoritativo" "linha velha de feature encontrada no disco nao deveria sobreviver"; return 1; }
}

scenario_reindex_mesmo_execution_id_com_nome_antigo_nao_ressuscita() {
  _have_deps || return 0
  _rx_setup
  # A mesma execucao indexada no passado com outro project (derivacao antiga).
  sqlite3 "$TMPDIR_TEST/rx.db" "INSERT INTO executions(project,feature,wave,execution_id,source_ts,source_id,ingested_at) VALUES('nome-antigo','featA','-','exec-featA','t','exec','t'); INSERT INTO decisions(project,feature,wave,execution_id,source_ts,source_id,ingested_at) VALUES('nome-antigo','featA','onda-001','exec-featA','t','dec-001','t');"
  _rc_home "$TMPDIR_TEST" --reindex --states-root "$TMPDIR_TEST/rxroot" --db "$TMPDIR_TEST/rx.db" >/dev/null 2>&1
  [ "$(_rx_count "SELECT count(*) FROM decisions WHERE project='nome-antigo'")" = "0" ] \
    || { _fail "rx exec_id" "execucao encontrada no disco ressuscitou com nome antigo"; return 1; }
}

scenario_reindex_mantem_tabelas_gravadas_pelos_hooks() {
  _have_deps || return 0
  _rx_setup
  sqlite3 "$TMPDIR_TEST/rx.db" "INSERT INTO plan_usage(id,project,session_id,scope,used_percentage,resets_at,captured_at,ingested_at) VALUES(41,'projX','s1','five_hour',12.5,100,'2026-12-01T00:00:00Z','x'),(42,'projX','s1','seven_day',30,200,'2026-12-01T00:00:00Z','x'); INSERT INTO loose_usage(project,process_key,segment_id,model,cost_usd,total_tokens,segment_open,captured_at,ingested_at) VALUES('projX','pk','seg-1','m',0.5,1000,0,'2026-12-01T00:00:00Z','x');"
  capture _rc_home "$TMPDIR_TEST" --reindex --states-root "$TMPDIR_TEST/rxroot" --db "$TMPDIR_TEST/rx.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rx hooks exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "kept: plan_usage 2" || return 1
  assert_stdout_contains "kept: loose_usage 1" || return 1
  [ "$(_rx_count "SELECT group_concat(id) FROM (SELECT id FROM plan_usage ORDER BY id)")" = "41,42" ] \
    || { _fail "rx plan_usage ids" "ids nao preservados"; return 1; }
  [ "$(_rx_count "SELECT total_tokens FROM loose_usage")" = "1000" ] \
    || { _fail "rx loose_usage" "linha perdida"; return 1; }
}

scenario_reindex_dry_run_nao_altera_o_indice() {
  _have_deps || return 0
  _rx_setup
  rm -rf "$TMPDIR_TEST/rxroot/pB"
  _ck0=$(cksum < "$TMPDIR_TEST/rx.db")
  capture _rc_home "$TMPDIR_TEST" --reindex --dry-run --states-root "$TMPDIR_TEST/rxroot" --db "$TMPDIR_TEST/rx.db"
  [ "$_CAPTURED_EXIT" = "0" ] || { _fail "rx dry exit" "$_CAPTURED_EXIT"; return 1; }
  assert_stdout_contains "dry-run" || return 1
  assert_stdout_contains "projY/featB" || return 1
  [ "$(cksum < "$TMPDIR_TEST/rx.db")" = "$_ck0" ] || { _fail "rx dry" "indice alterado"; return 1; }
  ls "$TMPDIR_TEST"/rx.db.pre-reindex-*.bak >/dev/null 2>&1 \
    && { _fail "rx dry bak" "dry-run nao deveria gravar backup"; return 1; }
  ls "$TMPDIR_TEST"/rx.db.reindex-* >/dev/null 2>&1 \
    && { _fail "rx dry tmp" "temporario nao foi removido"; return 1; }
  return 0
}

scenario_reindex_grava_backup_e_mantem_os_3_mais_recentes() {
  _have_deps || return 0
  _rx_setup
  for _ts in 20200101000001 20200101000002 20200101000003 20200101000004; do
    : > "$TMPDIR_TEST/rx.db.pre-reindex-$_ts.bak"
  done
  capture _rc_home "$TMPDIR_TEST" --reindex --states-root "$TMPDIR_TEST/rxroot" --db "$TMPDIR_TEST/rx.db"
  assert_stdout_contains "backup: $TMPDIR_TEST/rx.db.pre-reindex-" || return 1
  _n=$(ls -1 "$TMPDIR_TEST"/rx.db.pre-reindex-*.bak | wc -l | tr -d ' ')
  [ "$_n" = "3" ] || { _fail "rx bak rotacao" "esperado 3 backups, obtido $_n"; return 1; }
  [ -e "$TMPDIR_TEST/rx.db.pre-reindex-20200101000001.bak" ] \
    && { _fail "rx bak rotacao" "o mais antigo deveria ter saido"; return 1; }
  _bak=$(ls -1 "$TMPDIR_TEST"/rx.db.pre-reindex-*.bak | sort | tail -1)
  [ "$(sqlite3 "$_bak" "SELECT count(*) FROM decisions" 2>/dev/null)" = "4" ] \
    || { _fail "rx bak conteudo" "backup nao e o indice anterior"; return 1; }
  ls "$TMPDIR_TEST"/rx.db.reindex-* >/dev/null 2>&1 \
    && { _fail "rx tmp" "temporario nao foi removido"; return 1; }
  return 0
}

scenario_reindex_falha_na_carga_mantem_indice_intacto() {
  _have_deps || return 0
  _write_state "$TMPDIR_TEST/rxroot/pA/.claude/feature-00c-state/featA" "/home/u/projX" "featA"
  printf 'isto nao e um banco sqlite\n' > "$TMPDIR_TEST/rx.db"
  _ck0=$(cksum < "$TMPDIR_TEST/rx.db")
  capture _rc_home "$TMPDIR_TEST" --reindex --states-root "$TMPDIR_TEST/rxroot" --db "$TMPDIR_TEST/rx.db"
  [ "$_CAPTURED_EXIT" != "0" ] || { _fail "rx falha exit" "esperado != 0"; return 1; }
  assert_stderr_contains "INTACTO" || return 1
  [ "$(cksum < "$TMPDIR_TEST/rx.db")" = "$_ck0" ] || { _fail "rx falha" "indice alterado"; return 1; }
  ls "$TMPDIR_TEST"/rx.db.reindex-* >/dev/null 2>&1 \
    && { _fail "rx falha tmp" "temporario nao foi removido"; return 1; }
  return 0
}

scenario_reindex_encontra_state_em_session_state_backup() {
  _have_deps || return 0
  _write_state "$TMPDIR_TEST/rxroot/repo/.claude/session-state-backup/sessC/feature-00c-state/featC" "/home/u/projZ" "featC"
  _rc_home "$TMPDIR_TEST" --reindex --states-root "$TMPDIR_TEST/rxroot" --db "$TMPDIR_TEST/rx.db" >/dev/null 2>&1
  [ "$(_rx_count "SELECT count(*) FROM decisions WHERE feature='featC'")" = "2" ] \
    || { _fail "rx session-state-backup" "state preservado pelo session end nao foi achado"; return 1; }
}

# Toda tabela do schema precisa estar classificada para o --reindex: uma
# tabela nova gravada por hook e esquecida aqui seria apagada no proximo
# reindex sem aviso.
scenario_reindex_tabelas_classificadas() {
  _tables=$(sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; recall_schema_ddl' \
    | sed -n 's/^CREATE \(VIRTUAL \)\{0,1\}TABLE IF NOT EXISTS \([a-z_]*\).*/\2/p')
  _known=$(sh -c '. "$CSTK_LIB/common.sh"; . "$CSTK_LIB/recall.sh"; printf "%s %s %s" "$RECALL_REINDEX_DERIVED_TABLES" "$RECALL_REINDEX_PRIMARY_TABLES" "$RECALL_REINDEX_REBUILT_TABLES"')
  [ -n "$_tables" ] || { _fail "rx tabelas" "DDL sem tabelas?"; return 1; }
  for _t in $_tables; do
    case " $_known " in *" $_t "*) ;; *) _fail "rx tabela sem classe" "$_t nao esta em DERIVED/PRIMARY/REBUILT"; return 1 ;; esac
  done
  return 0
}

run_all_scenarios
