/**
 * Resolucao do caminho raiz de um projeto observavel (FR-008 + follow-up
 * zero-config via knowledge.db v9).
 *
 * Cadeia de precedencia:
 *   1. CSTK_PROJECT_PATHS (config explicita do operador — SEMPRE vence)
 *   2. executions.target_project_path da knowledge.db (coluna aditiva do
 *      schema v9, cstk >= 5.19: o ingest persiste o
 *      `.execution.target_project_path` do state.json). Primeiro a execucao
 *      da propria feature, depois as demais do projeto, da mais recente para
 *      a mais antiga — a primeira que resolver vence.
 *   2b. Execucao rodada numa worktree de `cstk session` ja removida pelo
 *      `cstk session end`: o caminho gravado nao existe mais, mas o checkout
 *      principal sim. `cli/lib/session.sh` (`_session_session_path`) monta a
 *      worktree como `<pai-do-repo>/<nome-do-repo>-<sessao>`, e a sessao fica
 *      em executions.session (`.execution.session_name`, schema v8); com os
 *      dois, o checkout e `<pai>/<nome-do-repo>`. Sem isso, toda feature
 *      entregue por worktree perdia os docs no painel ao fechar a sessao.
 *   3. null → consumidores degradam graciosamente (FR-012), identico ao
 *      comportamento pre-v9.
 *
 * O valor vindo da db e conteudo UNTRUSTED (Principio V — foi gravado a
 * partir de state.json escrito por execucoes de agentes). Antes de usar:
 * canonicaliza via realpath (resolve symlinks), exige diretorio existente
 * e rejeita zonas sensiveis do sistema (mesma lista do path-guard do
 * toolkit). NUNCA lanca (Principio II); qualquer falha vira null.
 */
import { realpathSync, statSync } from 'node:fs';
import { homedir, tmpdir } from 'node:os';
import { basename, dirname, join, sep } from 'node:path';
import type Database from 'better-sqlite3';
import { resolveProjectPath } from '../config.js';
import { hasColumn } from '../db/columns.js';

const HOME = homedir();

/** Zonas proibidas para raiz de projeto — espelha o validate-target do
 *  path-guard do toolkit (agente-00c-runtime): `/`, /etc, /usr, /var,
 *  ~/.claude, ~/.ssh, ~/.config, ~/.aws, ~/.docker, ~/Library, ~/.gnupg. */
const FORBIDDEN_ZONES: readonly string[] = [
  '/etc',
  '/usr',
  '/var',
  `${HOME}${sep}.claude`,
  `${HOME}${sep}.ssh`,
  `${HOME}${sep}.config`,
  `${HOME}${sep}.aws`,
  `${HOME}${sep}.docker`,
  `${HOME}${sep}Library`,
  `${HOME}${sep}.gnupg`,
];

/** Cada zona + sua forma canonicalizada (no macOS, /etc e /var sao symlinks
 *  para /private/etc e /private/var — sem isso, um valor malicioso escaparia
 *  da denylist apos o realpath do candidato). Computado uma vez na carga. */
function zoneVariants(zone: string): string[] {
  try {
    const real = realpathSync(zone);
    return real === zone ? [zone] : [zone, real];
  } catch {
    return [zone]; // zona inexistente nesta maquina — mantem a forma literal
  }
}
const FORBIDDEN_ZONES_RESOLVED: readonly string[] = FORBIDDEN_ZONES.flatMap(zoneVariants);

/** Excecao: o tempdir do SO nao e zona sensivel, mas no macOS vive DENTRO de
 *  uma (/var/folders → /private/var/folders). Sem a excecao, qualquer projeto
 *  em diretorio temporario (fixtures de teste, smoke local) seria rejeitado. */
const TMP_ROOT: string | null = (() => {
  try {
    return realpathSync(tmpdir());
  } catch {
    return null;
  }
})();

function isForbiddenZone(resolved: string): boolean {
  if (resolved === '/') return true;
  if (
    TMP_ROOT !== null &&
    (resolved === TMP_ROOT || resolved.startsWith(TMP_ROOT + sep))
  ) {
    return false;
  }
  return FORBIDDEN_ZONES_RESOLVED.some(
    zone => resolved === zone || resolved.startsWith(zone + sep)
  );
}

/**
 * Valida um caminho de raiz de projeto vindo de fonte UNTRUSTED (a
 * knowledge.db). Retorna o caminho canonicalizado (realpath) quando e um
 * diretorio existente fora das zonas proibidas; null caso contrario.
 * Exportada isoladamente para o watcher, que carrega o valor bruto na
 * propria linha de `listExecutionsForWatcher` (a conexao com a db ja foi
 * fechada quando a validacao acontece).
 */
export function validateProjectRootPath(raw: unknown): string | null {
  if (typeof raw !== 'string' || raw.trim() === '') return null;
  try {
    const resolved = realpathSync(raw.trim());
    if (!statSync(resolved).isDirectory()) return null;
    if (isForbiddenZone(resolved)) return null;
    return resolved;
  } catch {
    return null;
  }
}

/** Nome de sessao aceito na derivacao — o mesmo alfabeto que o
 *  `cstk session start` aceita para `<name>` (sem `/`, sem `..`). */
const SESSION_NAME_RE = /^[A-Za-z0-9][A-Za-z0-9._-]*$/;

/**
 * Checkout principal de uma worktree de `cstk session` que ja foi removida.
 * `raw` e o caminho gravado da worktree (`<pai>/<repo>-<sessao>`) e `session`
 * o nome da sessao; ambos UNTRUSTED. Retorna `<pai>/<repo>` canonicalizado
 * quando: a worktree nao existe mais (existindo, ela mesma e a raiz certa),
 * o nome termina em `-<sessao>`, e o candidato passa por
 * validateProjectRootPath e tem `.git` DIRETORIO (checkout principal; numa
 * worktree `.git` e arquivo). Qualquer outra coisa ⇒ null. NUNCA lanca.
 */
export function mainCheckoutForRemovedWorktree(raw: unknown, session: unknown): string | null {
  if (typeof raw !== 'string' || typeof session !== 'string') return null;
  const path = raw.trim();
  const name = session.trim();
  if (path === '' || !SESSION_NAME_RE.test(name) || name.includes('..')) return null;
  try {
    statSync(path);
    return null; // worktree ainda existe: nao e o caso desta funcao
  } catch {
    // ausente — segue para a derivacao
  }
  const leaf = basename(path);
  const suffix = `-${name}`;
  if (!leaf.endsWith(suffix) || leaf.length === suffix.length) return null;
  const candidate = validateProjectRootPath(join(dirname(path), leaf.slice(0, -suffix.length)));
  if (candidate === null) return null;
  try {
    return statSync(join(candidate, '.git')).isDirectory() ? candidate : null;
  } catch {
    return null;
  }
}

/**
 * Resolve UMA linha da db: o caminho gravado, se ainda valido; senao o
 * checkout principal da worktree removida. Usada pelo watcher, que ja tem a
 * linha em maos (a conexao com a db fechou antes da validacao).
 */
export function resolveRecordedProjectPath(raw: unknown, session: unknown): string | null {
  return validateProjectRootPath(raw) ?? mainCheckoutForRemovedWorktree(raw, session);
}

/** Teto de pares (caminho, sessao) distintos sondados por resolucao — cada
 *  um custa alguns stat/realpath; projetos com centenas de execucoes nao
 *  devem transformar uma requisicao em varredura longa. */
const MAX_PATH_CANDIDATES = 50;

/**
 * Le o caminho do projeto na knowledge.db. Considera os pares distintos
 * (target_project_path, session) do projeto, com os da `feature` pedida
 * primeiro e depois por recencia, e devolve o primeiro que
 * resolveRecordedProjectPath aceitar. Tolerante a colunas ausentes: db v8
 * (sem target_project_path) ⇒ null; sem `session`/`feature` a derivacao ou a
 * preferencia por feature apenas nao se aplicam (mesmo contrato aditivo de
 * db/columns.ts).
 */
export function dbTargetProjectPath(
  db: Database.Database,
  project: string,
  feature?: string | null
): string | null {
  try {
    if (!hasColumn(db, 'executions', 'target_project_path')) return null;
    const hasSession = hasColumn(db, 'executions', 'session');
    const sessionCol = hasSession ? 'session' : 'NULL';
    const groupBy = hasSession ? 'target_project_path, session' : 'target_project_path';
    const hasFeature = hasColumn(db, 'executions', 'feature');
    const wantFeature = hasFeature && typeof feature === 'string' && feature !== '';
    const featureRank = wantFeature ? 'MAX(CASE WHEN feature = @feature THEN 1 ELSE 0 END)' : '0';
    const rows = db
      .prepare(
        `SELECT target_project_path AS p, ${sessionCol} AS s,
                ${featureRank} AS own, MAX(started_at) AS last, MAX(id) AS lastId
         FROM executions
         WHERE project = @project
           AND target_project_path IS NOT NULL
           AND TRIM(target_project_path) != ''
         GROUP BY ${groupBy}
         ORDER BY own DESC, last DESC, lastId DESC
         LIMIT ${MAX_PATH_CANDIDATES}`
      )
      .all(wantFeature ? { project, feature } : { project }) as Array<{ p: string; s: string | null }>;
    for (const row of rows) {
      const resolved = resolveRecordedProjectPath(row.p, row.s);
      if (resolved !== null) return resolved;
    }
    return null;
  } catch {
    return null;
  }
}

/**
 * Cadeia completa: config do operador (CSTK_PROJECT_PATHS) > knowledge.db
 * (validada, preferindo a `feature` quando informada) > null. `db` null
 * (falha de abertura/schema-mismatch) degrada para o comportamento pre-v9
 * (so env).
 */
export function resolveProjectRoot(
  db: Database.Database | null,
  project: string,
  feature?: string | null
): string | null {
  const fromEnv = resolveProjectPath(project);
  if (fromEnv !== null) return fromEnv;
  if (db === null) return null;
  return dbTargetProjectPath(db, project, feature);
}
