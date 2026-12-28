import { DEFAULT_REPORTS, type ReportType, type RuleItem } from './schemas/rule-item.types';

/** The part of a trip that decides which checklist items apply to it. */
export interface TripScopeInfo {
  durationMinutes?: number;
  bus?: { busTypeName?: string; busTypeKey?: string } | null;
}

/** Active items that apply to this trip (all trips, long trips, sleeper or seater buses). */
export function applicableItems(items: RuleItem[], trip: TripScopeInfo): RuleItem[] {
  const isLong = (trip.durationMinutes ?? 0) >= 480;
  const busTypeStr = `${trip.bus?.busTypeName ?? ''} ${trip.bus?.busTypeKey ?? ''}`.toLowerCase();
  const isSleeper = busTypeStr.includes('sleeper');
  return items.filter((i) => {
    if (!i.active) return false;
    if (i.scope === 'LONG') return isLong;
    if (i.scope === 'SLEEPER') return isSleeper;
    if (i.scope === 'SEATER') return !isSleeper;
    return true;
  });
}

/**
 * Merges code-defined default report types (currently Monthly) into a saved list
 * without writing to existing database records. Respects deletedReportIds and
 * matches by both id and frequency so companies with their own monthly report do not get two.
 */
export function mergeDefaultReportTypes(
  reports: ReportType[] | undefined,
  deletedReportIds?: string[],
): ReportType[] {
  const list = Array.isArray(reports) ? [...reports] : [...DEFAULT_REPORTS];
  const deleted = new Set(deletedReportIds ?? []);
  const defaultMonthly = DEFAULT_REPORTS.find((r) => r.id === 'monthly');
  if (
    defaultMonthly &&
    !deleted.has(defaultMonthly.id) &&
    !list.some((r) => r.id === defaultMonthly.id || r.freq === 'MONTHLY')
  ) {
    list.push({
      ...defaultMonthly,
      fields: defaultMonthly.fields.map((f) => ({ ...f })),
    });
  }
  return list;
}

/**
 * Ensures a merged default report type (like `monthly`) is present in `doc.reports`
 * before an admin or operator edits, toggles, or adds/removes questions on it.
 */
export function ensureReportTypeInDoc(
  doc: { reports: ReportType[]; deletedReportIds?: string[] },
  id: string,
): ReportType | undefined {
  let rt = doc.reports.find((r) => r.id === id);
  if (rt) return rt;
  const deleted = new Set(doc.deletedReportIds ?? []);
  if (id === 'monthly' && !deleted.has('monthly') && !doc.reports.some((r) => r.freq === 'MONTHLY')) {
    const def = DEFAULT_REPORTS.find((r) => r.id === 'monthly');
    if (def) {
      rt = { ...def, fields: def.fields.map((f) => ({ ...f })) };
      doc.reports.push(rt);
      return rt;
    }
  }
  return undefined;
}
