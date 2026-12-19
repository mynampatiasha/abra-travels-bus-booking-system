import { type CouponFunding } from '../settlements/settlement_maths';
import {
  bookingGross,
  type BookingFareInput,
  commissionReversalTotal,
  refundChargeTotal,
} from '../settlements/settlement_maths';
import { indiaDay, rangeOf } from './report_ranges';

/*
 * The rows behind the operator dashboard (GET /client/dashboard/rows). Pure helpers, unit tested.
 *
 * Every card, chart and pop-up of the portal dashboard is added up on the device from these rows,
 * so they always agree with each other. The money of each booking uses the settlement rule (the
 * Earnings page): gross = your fare + Abra commission + refunds you bore, where
 *   gross            = the operator side gross (seat fare less a coupon the operator funds)
 *   Abra commission  = commission less the commission given back on refunded fare
 *   refunds you bore = the share of the gross the operator gave back in completed refunds it bore
 *   your fare        = gross - Abra commission - refunds you bore  (= operatorFareOf)
 */

export const DASHBOARD_PERIODS = ['today', '7d', '30d', 'all', 'custom'] as const;
export type DashboardPeriodKey = (typeof DASHBOARD_PERIODS)[number];

/** Safety limit: more bookings than this in one period is refused rather than added up in part. */
export const DASHBOARD_MAX_BOOKINGS = 20_000;

const IST_OFFSET_MS = 330 * 60_000;
const DAY_MS = 86_400_000;

export interface ResolvedPeriod {
  key: DashboardPeriodKey;
  /** First instant (inclusive); null for all time. */
  from: Date | null;
  /** End (exclusive), never after now. */
  to: Date;
  /** First India day, YYYY-MM-DD; null for all time. */
  fromDay: string | null;
  /** Last India day, YYYY-MM-DD. */
  toDay: string;
}

/** Midnight India time at the start of an India day given as YYYY-MM-DD. */
export function startOfDay(day: string): Date {
  return new Date(Date.parse(`${day}T00:00:00.000Z`) - IST_OFFSET_MS);
}

/**
 * The period of the dashboard filters, in India days like the rest of the app (report_ranges.ts):
 * today, the last 7 or 30 days (today included), all time, or a custom range of whole India days.
 * The end is never after `now`.
 */
export function resolvePeriod(
  key: DashboardPeriodKey,
  now: Date,
  custom?: { from?: string; to?: string },
): ResolvedPeriod {
  if (key === 'today' || key === '7d' || key === '30d') {
    const range = rangeOf(key, now);
    return { key, from: range.from, to: now, fromDay: range.days[0]!, toDay: indiaDay(now) };
  }
  if (key === 'custom' && custom?.from && custom?.to) {
    const [a, b] = custom.from <= custom.to ? [custom.from, custom.to] : [custom.to, custom.from];
    const today = indiaDay(now);
    const lastDay = b > today ? today : b;
    const firstDay = a > lastDay ? lastDay : a;
    const end = new Date(Math.min(now.getTime(), startOfDay(lastDay).getTime() + DAY_MS));
    return { key, from: startOfDay(firstDay), to: end, fromDay: firstDay, toDay: lastDay };
  }
  return { key: 'all', from: null, to: now, fromDay: null, toDay: indiaDay(now) };
}

export interface BookingMoney {
  grossPaise: number;
  commissionPaise: number;
  refundBorePaise: number;
  yourFarePaise: number;
}

/**
 * The money of one booking, split the way the Earnings page splits it. The parts always add up:
 * yourFare + commission + refundBore = gross. `operatorRefundFarePaise` is the fare part of the
 * completed refunds the operator bore (booking_buckets.ts operatorRefundFareByBooking).
 */
export function bookingMoneyOf(
  fare: BookingFareInput,
  funding: CouponFunding,
  operatorRefundFarePaise: number,
): BookingMoney {
  const gross = bookingGross(fare, funding);
  const commission = fare.commissionPaise - commissionReversalTotal(fare, operatorRefundFarePaise);
  const refundBore = refundChargeTotal(fare, funding, operatorRefundFarePaise);
  return {
    grossPaise: gross,
    commissionPaise: commission,
    refundBorePaise: refundBore,
    yourFarePaise: gross - commission - refundBore,
  };
}

/** "AC Seater", "Non-AC Sleeper"...: the bus type of the trip, as the Fares page names seat types. */
export function seatTypeOf(bus: { busTypeName?: string; isAc?: boolean; berthType?: string } | undefined): string {
  const name = bus?.busTypeName?.trim();
  if (name) return name;
  if (!bus?.berthType) return 'Unknown';
  const berth = bus.berthType.replace(/_/g, '-').toLowerCase();
  return `${bus.isAc ? 'AC' : 'Non-AC'} ${berth.charAt(0).toUpperCase()}${berth.slice(1)}`;
}
