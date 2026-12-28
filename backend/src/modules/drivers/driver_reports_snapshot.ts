import { type Model, Types } from 'mongoose';
import { type BookingRow } from '../bookings/bookings_customer.service';
import { type Trip } from '../trips/schemas/trip.schema';
import { type TripCheck } from './schemas/trip-check.schema';
import { type DriverReportSnapshot, type DriverReportTotals } from './schemas/driver-report.schema';
import { type ReportFrequency } from './schemas/rule-item.types';

export const IST_OFFSET_MS = 5.5 * 3_600_000;

/** Returns YYYY-MM-DD in India Standard Time (UTC+05:30). */
export function istDateString(date: Date): string {
  return new Date(date.getTime() + IST_OFFSET_MS).toISOString().slice(0, 10);
}

function parseYmdParts(dateStr: string): { y: number; m: number; d: number } {
  const parts = dateStr.split('-');
  return {
    y: parseInt(parts[0] ?? '0', 10),
    m: parseInt(parts[1] ?? '0', 10),
    d: parseInt(parts[2] ?? '0', 10),
  };
}

/** Validates that a string is a real YYYY-MM-DD calendar date. */
export function isValidYmd(dateStr: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(dateStr)) return false;
  const { y, m, d } = parseYmdParts(dateStr);
  const check = new Date(Date.UTC(y, m - 1, d));
  return check.getUTCFullYear() === y && check.getUTCMonth() === m - 1 && check.getUTCDate() === d;
}

/** Number of days in a calendar month (1-12). */
export function daysInMonth(year: number, month1to12: number): number {
  return new Date(Date.UTC(year, month1to12, 0)).getUTCDate();
}

/** Converts an IST date (YYYY-MM-DD) and time (HH:mm) to a UTC Date. */
export function istTimeToUtc(dateStr: string, timeStr = '22:00'): Date {
  const parts = (timeStr || '22:00').split(':');
  const hh = parseInt(parts[0] ?? '', 10);
  const mm = parseInt(parts[1] ?? '', 10);
  const safeH = Number.isFinite(hh) && hh >= 0 && hh <= 23 ? hh : 22;
  const safeM = Number.isFinite(mm) && mm >= 0 && mm <= 59 ? mm : 0;
  const utcMidnight = Date.parse(`${dateStr}T00:00:00.000Z`);
  return new Date(utcMidnight - IST_OFFSET_MS + safeH * 3_600_000 + safeM * 60_000);
}

/** Adds days to a YYYY-MM-DD string. */
export function addDaysStr(dateStr: string, days: number): string {
  const d = new Date(`${dateStr}T00:00:00.000Z`);
  d.setUTCDate(d.getUTCDate() + days);
  return d.toISOString().slice(0, 10);
}

/** Adds months to a YYYY-MM-DD string, clamping to the target month's last day. */
export function addMonthsStr(dateStr: string, months: number): string {
  const { y, m, d } = parseYmdParts(dateStr);
  const totalMonths = y * 12 + (m - 1) + months;
  const targetY = Math.floor(totalMonths / 12);
  const targetM = ((totalMonths % 12) + 12) % 12 + 1;
  const maxD = daysInMonth(targetY, targetM);
  const clampedD = Math.min(d, maxD);
  return `${targetY}-${String(targetM).padStart(2, '0')}-${String(clampedD).padStart(2, '0')}`;
}

/** Returns the Monday (YYYY-MM-DD) of the IST week containing `dateOrStr`. */
export function istWeekMonday(dateOrStr: Date | string): string {
  const ds = typeof dateOrStr === 'string' ? dateOrStr : istDateString(dateOrStr);
  const d = new Date(`${ds}T00:00:00.000Z`);
  const dow = (d.getUTCDay() + 6) % 7;
  d.setUTCDate(d.getUTCDate() - dow);
  return d.toISOString().slice(0, 10);
}

/** Returns the first day (YYYY-MM-01) of the IST month containing `dateOrStr`. */
export function istMonthStart(dateOrStr: Date | string): string {
  const ds = typeof dateOrStr === 'string' ? dateOrStr : istDateString(dateOrStr);
  return `${ds.slice(0, 7)}-01`;
}

function resolveFreq(freqOrIsWeekly: boolean | ReportFrequency): ReportFrequency {
  if (typeof freqOrIsWeekly === 'boolean') {
    return freqOrIsWeekly ? 'WEEKLY' : 'DAILY';
  }
  return freqOrIsWeekly;
}

export function parsePeriodDates(
  period: string,
  freqOrIsWeekly: boolean | ReportFrequency,
): { start: Date; end: Date } {
  const freq = resolveFreq(freqOrIsWeekly);
  if (freq === 'WEEKLY') {
    let mondayStr = period;
    if (period.includes('-W')) {
      const [yearStr, weekStr] = period.split('-W');
      const year = parseInt(yearStr || '2026', 10);
      const week = parseInt(weekStr || '1', 10);
      const simple = new Date(Date.UTC(year, 0, 1 + (week - 1) * 7));
      const dayOfWeek = simple.getUTCDay();
      const isoWeekStart = new Date(simple);
      isoWeekStart.setUTCDate(simple.getUTCDate() - ((dayOfWeek + 6) % 7));
      mondayStr = isoWeekStart.toISOString().slice(0, 10);
    }
    const start = istTimeToUtc(mondayStr, '00:00');
    const end = new Date(start.getTime() + 7 * 86_400_000);
    return { start, end };
  }
  if (freq === 'MONTHLY') {
    const { y, m } = parseYmdParts(period);
    const startStr = `${y}-${String(m).padStart(2, '0')}-01`;
    const nextY = m === 12 ? y + 1 : y;
    const nextM = m === 12 ? 1 : m + 1;
    const endStr = `${nextY}-${String(nextM).padStart(2, '0')}-01`;
    return {
      start: istTimeToUtc(startStr, '00:00'),
      end: istTimeToUtc(endStr, '00:00'),
    };
  }
  const start = istTimeToUtc(period, '00:00');
  const end = new Date(start.getTime() + 86_400_000);
  return { start, end };
}

const WEEKDAY_OFFSETS: Record<string, number> = {
  mon: 0,
  tue: 1,
  wed: 2,
  thu: 3,
  fri: 4,
  sat: 5,
  sun: 6,
};

/**
 * Shared IST due-time calculation used by "To send", "Missing", and saved "Late" checks.
 */
export function computeReportDueAt(
  period: string,
  rt: { freq: ReportFrequency; dueTime?: string; dueDay?: string },
): Date {
  if (rt.freq === 'WEEKLY') {
    const mondayStr = period.includes('-W')
      ? istDateString(parsePeriodDates(period, 'WEEKLY').start)
      : istWeekMonday(period);
    const key = (rt.dueDay || 'Sun').trim().slice(0, 3).toLowerCase();
    const offset = WEEKDAY_OFFSETS[key] ?? 6;
    const dueDateStr = addDaysStr(mondayStr, offset);
    return istTimeToUtc(dueDateStr, rt.dueTime || '20:00');
  }
  if (rt.freq === 'MONTHLY') {
    const { y, m } = parseYmdParts(period);
    const lastDay = daysInMonth(y, m);
    const endDateStr = `${y}-${String(m).padStart(2, '0')}-${String(lastDay).padStart(2, '0')}`;
    return istTimeToUtc(endDateStr, rt.dueTime || '22:00');
  }
  if (rt.freq === 'EVENT') {
    return istTimeToUtc(period, rt.dueTime || '23:59');
  }
  return istTimeToUtc(period, rt.dueTime || '22:00');
}

export async function computeDriverSnapshot(params: {
  operatorId: Types.ObjectId;
  driverId: Types.ObjectId;
  driverName: string;
  isWeekly?: boolean;
  freq?: ReportFrequency;
  period: string;
  tripsModel: Model<Trip>;
  bookingsModel: Model<BookingRow>;
  tripChecksModel: Model<TripCheck>;
}): Promise<DriverReportSnapshot> {
  const freq: ReportFrequency = params.freq ?? (params.isWeekly ? 'WEEKLY' : 'DAILY');
  const { start, end } = parsePeriodDates(params.period, freq);

  const trips = await params.tripsModel
    .find({
      $or: [{ driverId: params.driverId }, { driver: params.driverName }],
      status: { $nin: ['CANCELLED', 'DRAFT'] },
      departureAt: { $gte: start, $lt: end },
    })
    .sort({ departureAt: 1 })
    .lean<(Trip & { _id: Types.ObjectId })[]>()
    .exec();

  const tripIds = trips.map((t) => t._id);

  const bookings = tripIds.length
    ? await params.bookingsModel
        .find({
          tripId: { $in: tripIds },
          status: { $in: ['CONFIRMED', 'PARTIALLY_CANCELLED', 'COMPLETED'] },
        })
        .lean<BookingRow[]>()
        .exec()
    : [];

  const checks = tripIds.length
    ? await params.tripChecksModel
        .find({
          tripId: { $in: tripIds },
        })
        .lean<TripCheck[]>()
        .exec()
    : [];

  // Real results recorded by Phase 5: no-shows per passenger (C13) and SOS alerts on these trips
  const db = params.tripsModel.db;
  const noShowByTrip = new Map<string, number>();
  let sosTotal = 0;
  if (db && tripIds.length) {
    const noShows = await db
      .collection('check_in_records')
      .aggregate<{ _id: Types.ObjectId; n: number }>([
        { $match: { tripId: { $in: tripIds }, status: 'NO_SHOW' } },
        { $group: { _id: '$tripId', n: { $sum: 1 } } },
      ])
      .toArray();
    for (const row of noShows) noShowByTrip.set(row._id.toString(), row.n);
    sosTotal = await db.collection('sos_alerts').countDocuments({ tripId: { $in: tripIds } });
  }

  const tripsDetail = trips.map((t) => {
    const tripBk = bookings.filter((b) => b.tripId && b.tripId.toString() === t._id.toString());
    const pre = checks.find((c) => c.tripId && c.tripId.toString() === t._id.toString() && c.kind === 'PRE');
    const endChk = checks.find((c) => c.tripId && c.tripId.toString() === t._id.toString() && c.kind === 'END');

    const o1 = pre?.odometer;
    const o2 = endChk?.odometer;
    const byOdo = o1 !== undefined && o2 !== undefined && o2 >= o1;
    // Only what the odometer says; no guessed distance
    const km = byOdo ? o2 - o1 : 0;

    const noshow = noShowByTrip.get(t._id.toString()) ?? 0;
    const hasWarnings = [pre, endChk].some(
      (c) => c && (c.result === 'WARNINGS' || c.result === 'OVERRIDDEN'),
    );

    return {
      id: t._id.toHexString(),
      tripCode: t.tripCode ?? '',
      route: t.route ?? '',
      depart: t.departureAt ? new Date(t.departureAt).toISOString() : '',
      status: t.status,
      done: t.status === 'ARRIVED',
      running: t.status === 'IN_TRANSIT' || t.status === 'BOARDING',
      pax: tripBk.reduce(
        (acc, b) => acc + ((b.passengers ?? []).filter((p) => (p as { status?: string }).status !== 'CANCELLED').length || 0),
        0,
      ),
      bookings: tripBk.length,
      noshow,
      delay: t.delayMinutes ?? 0,
      reason: t.delayReason ?? '',
      km,
      hours: (t.durationMinutes ?? 0) / 60,
      hasWarnings,
    };
  });

  const doneTrips = tripsDetail.filter((x) => x.done);
  const ranTrips = tripsDetail.filter((x) => x.done || x.running);
  const lateTrips = ranTrips.filter((x) => x.delay > 15);
  const onTime = ranTrips.length
    ? Math.round((100 * (ranTrips.length - lateTrips.length)) / ranTrips.length)
    : null;

  const totals: DriverReportTotals = {
    trips: tripsDetail.length,
    done: doneTrips.length,
    km: tripsDetail.reduce((acc, x) => acc + x.km, 0),
    hours: Math.round(doneTrips.reduce((acc, x) => acc + x.hours, 0)),
    pax: tripsDetail.reduce((acc, x) => acc + x.pax, 0),
    bookings: tripsDetail.reduce((acc, x) => acc + x.bookings, 0),
    noshow: tripsDetail.reduce((acc, x) => acc + x.noshow, 0),
    delays: tripsDetail.filter((x) => x.delay > 0).length,
    delayMin: tripsDetail.reduce((acc, x) => acc + x.delay, 0),
    onTime,
    sos: sosTotal,
    warn: tripsDetail.filter((x) => x.hasWarnings).length,
  };

  let days: any[] | null = null;
  if (freq === 'WEEKLY' || freq === 'MONTHLY') {
    days = [];
    const totalDays = Math.round((end.getTime() - start.getTime()) / 86_400_000);
    const startIst = istDateString(start);
    for (let i = 0; i < totalDays; i++) {
      const ds = addDaysStr(startIst, i);
      const dayTrips = tripsDetail.filter((t) => t.depart && istDateString(new Date(t.depart)) === ds);
      days.push({
        date: ds,
        trips: dayTrips.length,
        km: dayTrips.reduce((acc, t) => acc + t.km, 0),
        pax: dayTrips.reduce((acc, t) => acc + t.pax, 0),
        delays: dayTrips.filter((t) => t.delay > 0).length,
      });
    }
  }

  const kind = (freq === 'MONTHLY' ? 'MONTHLY' : freq === 'WEEKLY' ? 'WEEKLY' : 'DAILY') as DriverReportSnapshot['kind'];
  return {
    kind,
    period: params.period,
    driver: params.driverName,
    at: new Date().toISOString(),
    trips: tripsDetail,
    totals,
    days,
  };
}
