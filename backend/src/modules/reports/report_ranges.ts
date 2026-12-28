/**
 * Date ranges for the dashboard and reports, in India days (Asia/Kolkata, UTC+05:30, no daylight
 * saving). Pure functions, unit tested.
 */
export const DASHBOARD_RANGES = ['today', '7d', '30d'] as const;
export const REPORT_RANGES = ['7d', '30d', '90d'] as const;
export type RangeKey = (typeof DASHBOARD_RANGES)[number] | (typeof REPORT_RANGES)[number];

export const DATE_PRESETS = [
  'today',
  'week',
  'month',
  'lastmonth',
  'quarter',
  'lastquarter',
  'fy',
  'lastfy',
  'custom',
] as const;
export type PresetKey = (typeof DATE_PRESETS)[number];

const IST_OFFSET_MS = 330 * 60_000;
const DAY_MS = 86_400_000;
export const MAX_DASHBOARD_DAYS = 731;
export const MONTHLY_CHART_THRESHOLD_DAYS = 62;

export interface DateRange {
  key: RangeKey;
  /** First instant of the first India day of the range (inclusive). */
  from: Date;
  /** `now` (exclusive end). */
  to: Date;
  /** The same length just before `from`, for the "vs previous" figures. */
  previousFrom: Date;
  /** India days of the range, oldest first, as YYYY-MM-DD. */
  days: string[];
}

export interface DashboardDateRange {
  key: string;
  fromDay: string;
  toDay: string;
  /** First instant of `fromDay` in India time (inclusive). */
  from: Date;
  /** Exclusive upper bound: `now` if `toDay` is today, otherwise midnight after `toDay` IST. */
  to: Date;
  /** Inclusive start of the previous same-length period. */
  previousFrom: Date;
  /** Exclusive end of the previous same-length period (= `from`). */
  previousTo: Date;
  dayCount: number;
  granularity: 'day' | 'month';
  /** India days YYYY-MM-DD (populated when granularity === 'day', or for reference). */
  days: string[];
  /** India months YYYY-MM (populated when granularity === 'month'). */
  months: string[];
}

export function daysOf(key: RangeKey): number {
  return key === 'today' ? 1 : Number(key.replace('d', ''));
}

/** The India calendar day of an instant, YYYY-MM-DD. */
export function indiaDay(at: Date): string {
  return new Date(at.getTime() + IST_OFFSET_MS).toISOString().slice(0, 10);
}

/** Midnight India time at the start of the India day of `at`. */
export function startOfIndiaDay(at: Date): Date {
  return new Date(Date.parse(`${indiaDay(at)}T00:00:00.000Z`) - IST_OFFSET_MS);
}

/** Midnight India time for a YYYY-MM-DD string. */
export function parseIndiaDay(ymd: string): Date {
  return new Date(Date.parse(`${ymd}T00:00:00.000Z`) - IST_OFFSET_MS);
}

/** Validate that a string is a real YYYY-MM-DD calendar date. */
export function isValidYmd(ymd: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(ymd)) return false;
  const [y = 0, m = 0, d = 0] = ymd.split('-').map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d));
  return dt.getUTCFullYear() === y && dt.getUTCMonth() === m - 1 && dt.getUTCDate() === d;
}

/** Add `delta` calendar days to a YYYY-MM-DD string. */
export function addIndiaDays(ymd: string, delta: number): string {
  const [y = 0, m = 1, d = 1] = ymd.split('-').map(Number);
  return new Date(Date.UTC(y, m - 1, d + delta)).toISOString().slice(0, 10);
}

function makeYmd(year: number, month1to12: number, day: number): string {
  return new Date(Date.UTC(year, month1to12 - 1, day)).toISOString().slice(0, 10);
}

/** Compute inclusive [fromDay, toDay] in India time for a named preset. */
export function presetDates(
  preset: Exclude<PresetKey, 'custom'>,
  now: Date = new Date(),
): { fromDay: string; toDay: string } {
  const todayYmd = indiaDay(now);
  const [y = 2026, m = 1, d = 1] = todayYmd.split('-').map(Number);
  const dow = new Date(Date.UTC(y, m - 1, d)).getUTCDay(); // 0=Sun..6=Sat
  const sinceMonday = (dow + 6) % 7;
  const qStartMonth = Math.floor((m - 1) / 3) * 3 + 1;
  const fyStartYear = m >= 4 ? y : y - 1;

  switch (preset) {
    case 'today':
      return { fromDay: todayYmd, toDay: todayYmd };
    case 'week':
      return { fromDay: addIndiaDays(todayYmd, -sinceMonday), toDay: todayYmd };
    case 'month':
      return { fromDay: makeYmd(y, m, 1), toDay: todayYmd };
    case 'lastmonth':
      return { fromDay: makeYmd(y, m - 1, 1), toDay: makeYmd(y, m, 0) };
    case 'quarter':
      return { fromDay: makeYmd(y, qStartMonth, 1), toDay: todayYmd };
    case 'lastquarter':
      return { fromDay: makeYmd(y, qStartMonth - 3, 1), toDay: makeYmd(y, qStartMonth, 0) };
    case 'fy':
      return { fromDay: makeYmd(fyStartYear, 4, 1), toDay: todayYmd };
    case 'lastfy':
      return { fromDay: makeYmd(fyStartYear - 1, 4, 1), toDay: makeYmd(fyStartYear, 3, 31) };
  }
}

/** Inclusive day count between two YYYY-MM-DD strings. */
export function inclusiveDaysBetween(fromDay: string, toDay: string): number {
  return Math.round((parseIndiaDay(toDay).getTime() - parseIndiaDay(fromDay).getTime()) / DAY_MS) + 1;
}

/** Resolve dashboard date range from `from`/`to` (preferred), legacy `range`, or default `month`. */
export function resolveDashboardRange(
  params: { from?: string; to?: string; range?: RangeKey },
  now: Date = new Date(),
): DashboardDateRange {
  const todayYmd = indiaDay(now);
  let key = 'month';
  let fromDay: string;
  let toDay: string;

  if (params.from && params.to) {
    fromDay = params.from;
    toDay = params.to;
    key = params.range ?? 'custom';
  } else if (params.range) {
    const legacy = rangeOf(params.range, now);
    fromDay = legacy.days[0] ?? todayYmd;
    toDay = legacy.days[legacy.days.length - 1] ?? todayYmd;
    key = params.range;
  } else {
    const def = presetDates('month', now);
    fromDay = def.fromDay;
    toDay = def.toDay;
    key = 'month';
  }

  const from = parseIndiaDay(fromDay);
  const to = toDay >= todayYmd ? now : parseIndiaDay(addIndiaDays(toDay, 1));
  const dayCount = inclusiveDaysBetween(fromDay, toDay);
  const previousFrom = new Date(from.getTime() - dayCount * DAY_MS);
  const previousTo = from;
  const granularity = dayCount > MONTHLY_CHART_THRESHOLD_DAYS ? 'month' : 'day';

  const days: string[] = [];
  if (granularity === 'day') {
    for (let i = 0; i < dayCount; i += 1) {
      days.push(addIndiaDays(fromDay, i));
    }
  }

  const months: string[] = [];
  if (granularity === 'month') {
    let [my = 2026, mm = 1] = fromDay.slice(0, 7).split('-').map(Number);
    const [endY = 2026, endM = 1] = toDay.slice(0, 7).split('-').map(Number);
    while (my < endY || (my === endY && mm <= endM)) {
      months.push(`${my}-${String(mm).padStart(2, '0')}`);
      mm += 1;
      if (mm > 12) {
        mm = 1;
        my += 1;
      }
    }
  }

  return {
    key,
    fromDay,
    toDay,
    from,
    to,
    previousFrom,
    previousTo,
    dayCount,
    granularity,
    days,
    months,
  };
}

/** "today" is today so far; "7d" is today and the 6 India days before it; and so on. */
export function rangeOf(key: RangeKey, now: Date = new Date()): DateRange {
  const count = daysOf(key);
  const from = new Date(startOfIndiaDay(now).getTime() - (count - 1) * DAY_MS);
  const days: string[] = [];
  for (let i = 0; i < count; i += 1) days.push(indiaDay(new Date(from.getTime() + i * DAY_MS + 1)));
  return { key, from, to: now, previousFrom: new Date(from.getTime() - count * DAY_MS), days };
}

/** Change against the previous period in percent with one decimal; null when there was nothing before. */
export function changePercent(current: number, previous: number): number | null {
  if (previous === 0) return null;
  return Math.round(((current - previous) / previous) * 1000) / 10;
}

/** A spreadsheet-safe CSV cell: quoted, inner quotes doubled, formula starts neutralised. */
export function csvCell(value: unknown): string {
  let text =
    typeof value === 'string'
      ? value
      : typeof value === 'number' || typeof value === 'boolean'
        ? String(value)
        : '';
  if (/^[=+\-@\t\r]/.test(text)) text = `'${text}`;
  return `"${text.replace(/"/g, '""')}"`;
}

export function csvOf(header: readonly string[], rows: ReadonlyArray<readonly unknown[]>): string {
  return [header, ...rows].map((row) => row.map(csvCell).join(',')).join('\r\n') + '\r\n';
}

/** Rupees with two decimals from integer paise, for CSV files. */
export function rupees(paise: number): string {
  return (paise / 100).toFixed(2);
}

/** Indian-grouped rupee string with ₹ symbol (e.g. ₹3,73,828 or ₹1.50). */
export function inrText(paise: number): string {
  const neg = paise < 0;
  const abs = Math.abs(Math.round(paise));
  const whole = Math.floor(abs / 100);
  const cents = abs % 100;
  const digits = String(whole);
  let grouped: string;
  if (digits.length <= 3) {
    grouped = digits;
  } else {
    const last3 = digits.slice(-3);
    let rest = digits.slice(0, -3);
    const parts: string[] = [];
    while (rest.length > 2) {
      parts.unshift(rest.slice(-2));
      rest = rest.slice(0, -2);
    }
    if (rest) parts.unshift(rest);
    grouped = `${parts.join(',')},${last3}`;
  }
  const suffix = cents === 0 ? '' : `.${String(cents).padStart(2, '0')}`;
  return `${neg ? '-' : ''}₹${grouped}${suffix}`;
}
