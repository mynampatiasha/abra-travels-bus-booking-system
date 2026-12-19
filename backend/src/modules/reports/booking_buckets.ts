import { type Connection, type Types } from 'mongoose';
import { type EndingTrip, isTripOver } from '../trips/trip_over';
import {
  type BookingFareInput,
  bookingGross,
  commissionReversalTotal,
  type CouponFunding,
  couponFundingOf,
  refundChargeTotal,
  refundFarePart,
} from '../settlements/settlement_maths';

/*
 * One way to say what state a paid booking is in, for every list, card and chart (operator
 * Bookings, operator dashboard, admin dashboard, admin Reports). Read-only: nothing is written.
 *
 * Why it is needed: the stored booking status does not tell the whole story.
 *  - A booking stays CONFIRMED in the database until the captain presses "End trip". When nobody
 *    ends the trip (test trips of 4 Dec), the customer app already shows it as Completed (it looks
 *    at the trip), while counts made from the stored status said "Confirmed".
 *  - "End trip" turns PARTIALLY_CANCELLED into COMPLETED, so a booking with a cancelled seat looked
 *    fully active ("0 cancelled").
 *
 * The buckets (each paid booking is in exactly one, so the counts add up to the total):
 *  CONFIRMED            no seat cancelled, journey not over yet (upcoming)
 *  COMPLETED            no seat cancelled, journey over (stored COMPLETED, or the trip is over)
 *  PARTIALLY_CANCELLED  some seats cancelled, the others stand (upcoming or completed)
 *  CANCELLED / REFUND_PENDING / REFUNDED   the whole booking was cancelled
 *
 * Money: "refunded" is every refund of the booking that was not rejected by an admin (paid, or
 * on its way to the customer). "Net paid" = what the customer paid less that refund money.
 */

export const LIVE_STATUSES = ['CONFIRMED', 'PARTIALLY_CANCELLED', 'COMPLETED'] as const;
export const FULLY_CANCELLED_STATUSES = ['CANCELLED', 'REFUND_PENDING', 'REFUNDED'] as const;
export const PAID_STATUSES = [...LIVE_STATUSES, ...FULLY_CANCELLED_STATUSES] as const;

export type BookingBucket =
  | 'CONFIRMED'
  | 'COMPLETED'
  | 'PARTIALLY_CANCELLED'
  | 'CANCELLED'
  | 'REFUND_PENDING'
  | 'REFUNDED';

/** The words a person reads for each bucket (also for the stored statuses of unpaid bookings). */
export const BUCKET_LABELS: Record<string, string> = {
  CONFIRMED: 'Upcoming',
  COMPLETED: 'Completed',
  PARTIALLY_CANCELLED: 'Part cancelled',
  CANCELLED: 'Cancelled',
  REFUND_PENDING: 'Cancelled, refund pending',
  REFUNDED: 'Cancelled, refunded',
  PAYMENT_PENDING: 'Waiting for payment',
  INITIATED: 'Started',
  SEAT_LOCKED: 'Seats held',
  FAILED: 'Payment failed',
  EXPIRED: 'Expired',
};

export function bucketLabel(bucket: string): string {
  if (BUCKET_LABELS[bucket]) return BUCKET_LABELS[bucket];
  const text = bucket.replace(/[_-]+/g, ' ').toLowerCase();
  return text ? text.charAt(0).toUpperCase() + text.slice(1) : '';
}

/**
 * The bucket of one booking. `tripOver` is whether its journey has ended (trips/trip_over.ts, the
 * same rule the customer app uses). Unpaid statuses come back unchanged.
 */
export function bucketOf(
  status: string,
  passengerStatuses: ReadonlyArray<string | undefined>,
  tripOver: boolean,
): string {
  if ((FULLY_CANCELLED_STATUSES as readonly string[]).includes(status)) return status;
  if (!(LIVE_STATUSES as readonly string[]).includes(status)) return status;
  const someCancelled = passengerStatuses.some((s) => s === 'CANCELLED');
  const allCancelled = passengerStatuses.length > 0 && passengerStatuses.every((s) => s === 'CANCELLED');
  if (allCancelled) return 'CANCELLED';
  if (someCancelled || status === 'PARTIALLY_CANCELLED') return 'PARTIALLY_CANCELLED';
  if (status === 'COMPLETED' || tripOver) return 'COMPLETED';
  return 'CONFIRMED';
}

/** What the customer paid less the refund money, never below 0. */
export function netPaid(amountPaise: number, refundedPaise: number): number {
  return Math.max(0, (amountPaise || 0) - Math.max(0, refundedPaise || 0));
}

/** Seats split into the ones that stand and the ones cancelled, as "1, 2" texts. */
export function seatSplit(passengers: ReadonlyArray<{ seatId: string; status?: string | undefined }>): {
  activeSeats: string;
  cancelledSeats: string;
} {
  return {
    activeSeats: passengers.filter((p) => p.status !== 'CANCELLED').map((p) => p.seatId).join(', '),
    cancelledSeats: passengers.filter((p) => p.status === 'CANCELLED').map((p) => p.seatId).join(', '),
  };
}

/** Refunds that count as money going back: every refund not rejected by an admin. */
export const REFUND_NOT_REJECTED = {
  $or: [{ rejected: null }, { rejected: { $exists: false } }],
} as const;

/** Aggregation stages adding `refundedPaise` (refund money of the booking, not rejected). */
export const refundedStages = (): Array<Record<string, unknown>> => [
  {
    $lookup: {
      from: 'refunds',
      localField: '_id',
      foreignField: 'bookingId',
      pipeline: [{ $match: REFUND_NOT_REJECTED }, { $project: { _id: 0, amountPaise: 1 } }],
      as: '_refundsBack',
    },
  },
  { $addFields: { refundedPaise: { $ifNull: [{ $sum: '$_refundsBack.amountPaise' }, 0] } } },
  { $project: { _refundsBack: 0 } },
];

/** Refund money (not rejected) per booking id, for a set of bookings. */
export async function refundedByBooking(
  connection: Connection,
  bookingIds: Types.ObjectId[],
): Promise<Map<string, number>> {
  if (bookingIds.length === 0) return new Map();
  const rows = await connection
    .collection('refunds')
    .aggregate<{ _id: Types.ObjectId; paise: number }>([
      { $match: { bookingId: { $in: bookingIds }, ...REFUND_NOT_REJECTED } },
      { $group: { _id: '$bookingId', paise: { $sum: '$amountPaise' } } },
    ])
    .toArray();
  return new Map(rows.map((r) => [r._id.toHexString(), r.paise ?? 0]));
}

/** Which of these trips are over (journey ended), by trip id text. A trip not stored counts as over. */
export async function overTrips(
  connection: Connection,
  tripIds: Types.ObjectId[],
  now: Date,
): Promise<Set<string>> {
  if (tripIds.length === 0) return new Set();
  const trips = await connection
    .collection<EndingTrip & { _id: Types.ObjectId }>('trips')
    .find(
      { _id: { $in: tripIds } },
      { projection: { status: 1, departureAt: 1, arrivalAt: 1, delayMinutes: 1 } },
    )
    .toArray();
  const over = new Set<string>();
  for (const id of tripIds) {
    const trip = trips.find((t) => t._id.equals(id));
    if (!trip || isTripOver(trip, now)) over.add(id.toHexString());
  }
  return over;
}

export interface BucketTotals {
  /** Paid bookings (every bucket). */
  total: number;
  counts: Record<BookingBucket, number>;
  /** What customers paid for these bookings. */
  paidPaise: number;
  /** Refund money of these bookings (not rejected). */
  refundedPaise: number;
  /** paidPaise less refundedPaise. */
  netPaidPaise: number;
}

export function emptyCounts(): Record<BookingBucket, number> {
  return {
    CONFIRMED: 0,
    COMPLETED: 0,
    PARTIALLY_CANCELLED: 0,
    CANCELLED: 0,
    REFUND_PENDING: 0,
    REFUNDED: 0,
  };
}

/**
 * Counts and money of the paid bookings matching `match` (the status condition is added here).
 * Grouped in the database by trip, stored status and "has a cancelled seat", so it stays small.
 */
export async function bucketTotals(
  connection: Connection,
  match: Record<string, unknown>,
  now = new Date(),
): Promise<BucketTotals> {
  const groups = await connection
    .collection('bookings')
    .aggregate<{
      _id: { tripId: Types.ObjectId; status: string; partial: boolean; all: boolean };
      count: number;
      paid: number;
      refunded: number;
    }>([
      { $match: { ...match, status: { $in: [...PAID_STATUSES] } } },
      ...refundedStages(),
      {
        $group: {
          _id: {
            tripId: '$tripId',
            status: '$status',
            partial: { $in: ['CANCELLED', { $ifNull: ['$passengers.status', []] }] },
            all: {
              $and: [
                { $gt: [{ $size: { $ifNull: ['$passengers', []] } }, 0] },
                {
                  $allElementsTrue: [
                    {
                      $map: {
                        input: { $ifNull: ['$passengers', []] },
                        as: 'p',
                        in: { $eq: ['$$p.status', 'CANCELLED'] },
                      },
                    },
                  ],
                },
              ],
            },
          },
          count: { $sum: 1 },
          paid: { $sum: { $ifNull: ['$amountPaise', 0] } },
          refunded: { $sum: '$refundedPaise' },
        },
      },
    ])
    .toArray();
  const needTrip = groups
    .filter((g) => g._id.status === 'CONFIRMED' && !g._id.partial && g._id.tripId)
    .map((g) => g._id.tripId);
  const over = await overTrips(connection, needTrip, now);
  const counts = emptyCounts();
  let total = 0;
  let paidPaise = 0;
  let refundedPaise = 0;
  for (const g of groups) {
    const fakePassengers = g._id.all ? ['CANCELLED'] : g._id.partial ? ['CANCELLED', 'ACTIVE'] : ['ACTIVE'];
    const bucket = bucketOf(
      g._id.status,
      fakePassengers,
      g._id.tripId ? over.has(g._id.tripId.toHexString()) : true,
    ) as BookingBucket;
    if (bucket in counts) counts[bucket] += g.count;
    total += g.count;
    paidPaise += g.paid;
    refundedPaise += g.refunded;
  }
  return { total, counts, paidPaise, refundedPaise, netPaidPaise: Math.max(0, paidPaise - refundedPaise) };
}

/** The chart rows (status, count), biggest first, without empty buckets. */
export function statusRows(counts: Record<BookingBucket, number>): Array<{ status: string; label: string; count: number }> {
  return (Object.keys(counts) as BookingBucket[])
    .filter((k) => counts[k] > 0)
    .map((k) => ({ status: k, label: bucketLabel(k), count: counts[k] }))
    .sort((a, b) => b.count - a.count);
}

/**
 * The database condition for a bucket picked in a status filter (the operator and admin lists).
 * `overTripIds` are the trips whose journey is over among the CONFIRMED bookings in question.
 */
export function bucketFilter(bucket: string, overTripIds: Types.ObjectId[]): Record<string, unknown> {
  const noSeatCancelled = { 'passengers.status': { $ne: 'CANCELLED' } };
  switch (bucket) {
    case 'CONFIRMED':
      return { status: 'CONFIRMED', ...noSeatCancelled, tripId: { $nin: overTripIds } };
    case 'COMPLETED':
      return {
        ...noSeatCancelled,
        $or: [{ status: 'COMPLETED' }, { status: 'CONFIRMED', tripId: { $in: overTripIds } }],
      };
    case 'PARTIALLY_CANCELLED':
      return {
        status: { $in: [...LIVE_STATUSES] },
        $and: [
          { $or: [{ status: 'PARTIALLY_CANCELLED' }, { 'passengers.status': 'CANCELLED' }] },
          // a "live" booking whose every seat is cancelled shows as Cancelled, not here
          { passengers: { $elemMatch: { status: { $ne: 'CANCELLED' } } } },
        ],
      };
    case 'CANCELLED':
      return {
        $or: [
          { status: 'CANCELLED' },
          {
            status: { $in: [...LIVE_STATUSES] },
            'passengers.status': 'CANCELLED',
            passengers: { $not: { $elemMatch: { status: { $ne: 'CANCELLED' } } } },
          },
        ],
      };
    default:
      return { status: bucket };
  }
}

/* ---------- the operator's fare of a booking (same rule as the settlements) ---------- */

export interface FareBooking {
  _id: Types.ObjectId;
  baseFarePaise?: number;
  discountPaise?: number;
  commissionPaise?: number;
  couponCode?: string;
}

/**
 * Who paid each booking's coupon, the way the settlements read it: the redemption saved with the
 * booking, else the coupon as it is now, else the Payout and fees setting (default Abra).
 */
export async function couponFundingFor(
  connection: Connection,
  bookings: ReadonlyArray<FareBooking>,
): Promise<{ fallback: CouponFunding; byBooking: Map<string, CouponFunding> }> {
  const saved = await connection
    .collection<{ key: string; couponFunding?: string }>('payout_settings')
    .findOne({ key: 'platform' }, { projection: { couponFunding: 1 } });
  const fallback = (saved?.couponFunding as CouponFunding | undefined) ?? 'PLATFORM';
  const byBooking = new Map<string, CouponFunding>();
  const withCoupon = bookings.filter((b) => (b.discountPaise ?? 0) > 0 && b.couponCode);
  if (withCoupon.length === 0) return { fallback, byBooking };
  const redemptions = await connection
    .collection<{ bookingId: Types.ObjectId; fundedBy?: string }>('coupon_redemptions')
    .find({ bookingId: { $in: withCoupon.map((b) => b._id) }, fundedBy: { $exists: true } }, { projection: { bookingId: 1, fundedBy: 1 } })
    .toArray();
  const savedBy = new Map(redemptions.map((r) => [r.bookingId.toHexString(), r.fundedBy]));
  const codes = [...new Set(withCoupon.map((b) => String(b.couponCode).trim().toUpperCase()))];
  const coupons = await connection
    .collection<{ code: string; fundedBy?: string }>('coupons')
    .find({ code: { $in: codes } }, { projection: { code: 1, fundedBy: 1 } })
    .toArray();
  const couponBy = new Map(coupons.map((c) => [c.code, c.fundedBy]));
  for (const b of withCoupon) {
    const key = b._id.toHexString();
    const fundedBy = savedBy.get(key) ?? couponBy.get(String(b.couponCode).trim().toUpperCase());
    byBooking.set(key, couponFundingOf(fundedBy, fallback));
  }
  return { fallback, byBooking };
}

/**
 * The operator's fare of one booking: what the settlements pay for it. The seat fare the operator
 * gets (less a coupon the operator funds), less Abra's commission, less the fare the operator
 * refunded (completed refunds borne by the operator), plus the commission given back on that fare.
 * `operatorRefundFarePaise` is the fare part (amount less GST and fee) of those refunds.
 */
export function operatorFareOf(
  booking: FareBooking,
  funding: CouponFunding,
  operatorRefundFarePaise: number,
): number {
  const fare: BookingFareInput = {
    baseFarePaise: booking.baseFarePaise ?? 0,
    discountPaise: booking.discountPaise ?? 0,
    commissionPaise: booking.commissionPaise ?? 0,
  };
  const gross = bookingGross(fare, funding);
  return (
    gross -
    fare.commissionPaise -
    refundChargeTotal(fare, funding, operatorRefundFarePaise) +
    commissionReversalTotal(fare, operatorRefundFarePaise)
  );
}

/** Fare part of the completed refunds borne by the operator, per booking id. */
export async function operatorRefundFareByBooking(
  connection: Connection,
  bookingIds: Types.ObjectId[],
): Promise<Map<string, number>> {
  if (bookingIds.length === 0) return new Map();
  const rows = await connection
    .collection<{ bookingId: Types.ObjectId; amountPaise?: number; taxAndFeePaise?: number }>('refunds')
    .find({ bookingId: { $in: bookingIds }, bearer: 'OPERATOR', status: 'COMPLETED' }, { projection: { bookingId: 1, amountPaise: 1, taxAndFeePaise: 1 } })
    .toArray();
  const out = new Map<string, number>();
  for (const r of rows) {
    const key = r.bookingId.toHexString();
    out.set(key, (out.get(key) ?? 0) + refundFarePart({ amountPaise: r.amountPaise ?? 0, taxAndFeePaise: r.taxAndFeePaise ?? 0 }));
  }
  return out;
}
