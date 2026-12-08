/**
 * Helpers de formatacao — portados do prototipo
 * (docs/06-ui-ux-design/castk-panel/project/components.jsx).
 *
 * Funcoes puras, sem React/DOM, testaveis em node-env.
 * Locale pt-BR; duracao a partir de segundos; "ha Xm" relativo.
 */

/** Numero compacto: >=10k vira "12.3k"; senao milhar pt-BR. */
export function fmtNum(n: number | null | undefined): string {
  if (n == null) return '—';
  if (n >= 10_000) return (n / 1000).toFixed(1).replace('.0', '') + 'k';
  return new Intl.NumberFormat('pt-BR').format(n);
}

/** Duracao a partir de segundos: "45s" | "12m 30s" | "10h 39m". */
export function fmtDur(sec: number | null | undefined): string {
  if (sec == null || sec < 0) return '—';
  if (sec < 60) return `${sec}s`;
  const m = Math.floor(sec / 60);
  const s = sec % 60;
  if (m < 60) return s ? `${m}m ${String(s).padStart(2, '0')}s` : `${m}m`;
  const h = Math.floor(m / 60);
  const rm = m % 60;
  return `${h}h ${String(rm).padStart(2, '0')}m`;
}

/** Escalas de `fmtTokens`, da maior para a menor (casas decimais por unidade). */
const TOKEN_UNITS: ReadonlyArray<{ div: number; suffix: string; digits: number }> = [
  { div: 1_000_000_000, suffix: 'G', digits: 2 },
  { div: 1_000_000, suffix: 'M', digits: 2 },
  { div: 1_000, suffix: 'K', digits: 1 },
];

/**
 * Contagem de tokens compacta: "812" | "12.3K" | "4.06M" | "5.1G".
 * Zeros a direita sao removidos ("5.10G" → "5.1G"). Quando o arredondamento
 * chega a 1000 da unidade, sobe para a proxima (999_999_999 → "1G", nunca
 * "1000M"). Acima de G o valor continua em G ("5100G").
 * `null` → "—" (nunca "0": ausencia de medicao nao e consumo zero —
 * Principio III; ver AgentUsageRollup em @cstk-panel/shared-types).
 */
export function fmtTokens(n: number | null | undefined): string {
  if (n == null) return '—';
  let i = TOKEN_UNITS.findIndex((u) => Math.abs(n) >= u.div);
  if (i < 0) return new Intl.NumberFormat('pt-BR').format(n);
  let fixed = (n / TOKEN_UNITS[i]!.div).toFixed(TOKEN_UNITS[i]!.digits);
  if (i > 0 && Math.abs(Number(fixed)) >= 1000) {
    i -= 1;
    fixed = (n / TOKEN_UNITS[i]!.div).toFixed(TOKEN_UNITS[i]!.digits);
  }
  return fixed.replace(/\.0+$|(\.\d*?)0+$/, '$1') + TOKEN_UNITS[i]!.suffix;
}

/** Duracao a partir de milissegundos (agent_duration_ms do schema v10). */
export function fmtMs(ms: number | null | undefined): string {
  if (ms == null || ms < 0) return '—';
  if (ms < 1000) return `${ms}ms`;
  return fmtDur(Math.round(ms / 1000));
}

/** Fracao 0..1 → percentual. */
export function fmtPct(v: number | null | undefined, digits = 0): string {
  if (v == null) return '—';
  return `${(v * 100).toFixed(digits)}%`;
}

/** ISO → "dd/mm hh:mm" pt-BR. */
export function fmtTimestamp(iso: string | null | undefined): string {
  if (!iso) return '—';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '—';
  return d.toLocaleString('pt-BR', {
    day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit',
  });
}

/** ISO → relativo "agora" | "ha 4m" | "ha 2h" | "ha 1d". */
export function fmtRelative(iso: string | null | undefined): string {
  if (!iso) return '—';
  const t = new Date(iso).getTime();
  if (Number.isNaN(t)) return '—';
  const diff = (Date.now() - t) / 1000;
  if (diff < 60) return 'agora';
  if (diff < 3600) return `ha ${Math.floor(diff / 60)}m`;
  if (diff < 86400) return `ha ${Math.floor(diff / 3600)}h`;
  return `ha ${Math.floor(diff / 86400)}d`;
}
