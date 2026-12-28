import { type Connection, Types } from 'mongoose';
import { z } from 'zod';
import { objectIdString } from '../../common/pipes/list-query';
import { FULLY_CANCELLED_STATUSES, LIVE_STATUSES, PAID_STATUSES } from './booking_buckets';
import { FORGOTTEN_TRIP_AFTER_MS, RUNNING_TRIPS } from '../trips/trip_over';
import { seatTypeOf } from './dashboard_rows';
import { addIndiaDays, indiaDay, parseIndiaDay } from './report_ranges';

/*
 * What a dashboard number was counted from, as database conditions. The dashboards and the pages
 * their cards open use the same functions here, so the number on a card and the total of the page
 * behind it cannot differ for the same filters.
 *
 * A list endpoint counts "like the card" only when `dashboardCard` is in its query. Without it the
 * list works exactly as it always did. Days are India days (midnight to midnight, Asia/Kolkata).
 */

type Filter = Record<string, unknown>;

/** The card a list was opened from. */
export const DASHBOARD_CARDS = [
  'bookings',
  'operators',
  'trips',
  'occupancy',
  'upcoming',
  'forgotten',
  'refunds',
  'rating',
  'payments',
  'live',
] as const;
export type DashboardCard = (typeof DASHBOARD_CARDS)[number];

/** Query fields a list endpoint adds to its own to be opened from a dashboard card. */
export const dashboardCardShape = {
  dashboardCard: z.enum(DASHBOARD_CARDS).optional(),
  routeId: objectIdString.optional(),
  busId: objectIdString.optional(),
  /** Admin dashboard: bus type key (or name) of the trip. */
  busType: z.string().trim().min(1).max(60).optional(),
  /** Operator dashboard: seat type as its filter names it ("AC Seater"). */
  seatType: z.string().trim().min(1).max(80).optional(),
};

/** The filters of a dashboard. */
export interface DashboardScope {
  dashboardCard?: DashboardCard | undefined;
  from?: string | undefined;
  to?: string | undefined;
  operatorId?: string | undefined;
  routeId?: string | undefined;
  busId?: string | undefined;
  busType?: string | undefined;
  seatType?: string | undefined;
}

const oid = (value?: string): Types.ObjectId | undefined =>
  value && Types.ObjectId.isValid(value) ? new Types.ObjectId(value) : undefined;

/** India days `from` to `to` (both included), never after now. No `from`: everything until `to`. */
export function indiaDayRange(
  range: { from?: string | undefined; to?: string | undefined },
  now = new Date(),
): { $gte?: Date; $lt: Date } {
  const end = range.to && range.to < indiaDay(now) ? parseIndiaDay(addIndiaDays(range.to, 1)) : now;
  return { ...(range.from ? { $gte: parseIndiaDay(range.from) } : {}), $lt: end };
}

/** Trips of these filters (no dates, no status). Undefined values are left out. */
export function tripScope(scope: DashboardScope, onlyOperator?: Types.ObjectId): Filter {
  const operatorId = onlyOperator ?? oid(scope.operatorId);
  const routeId = oid(scope.routeId);
  const busId = oid(scope.busId);
  return {
    ...(operatorId ? { operatorId } : {}),
    ...(routeId ? { routeId } : {}),
    ...(busId ? { busId } : {}),
    ...(scope.busType
      ? { $or: [{ 'bus.busTypeKey': scope.busType }, { 'bus.busTypeName': scope.busType }] }
      : {}),
  };
}

/** The condition on `tripId` for records that point at a trip; undefined when no filter needs it. */
async function tripIdCondition(
  connection: Connection,
  scope: DashboardScope,
  onlyOperator?: Types.ObjectId,
): Promise<Filter | undefined> {
  if (!scope.routeId && !scope.busId && !scope.busType && !scope.seatType) return undefined;
  const trips = await connection
    .collection<{ _id: Types.ObjectId; bus?: { busTypeName?: string; isAc?: boolean; berthType?: string } }>('trips')
    .find(tripScope(scope, onlyOperator), {
      projection: { _id: 1, 'bus.busTypeName': 1, 'bus.isAc': 1, 'bus.berthType': 1 },
    })
    .toArray();
  const wanted = scope.seatType ? trips.filter((t) => seatTypeOf(t.bus) === scope.seatType) : trips;
  return { $in: wanted.map((t) => t._id) };
}

/** Records of these filters that carry `operatorId` and `tripId` (bookings, live positions). */
export async function bookingScope(
  connection: Connection,
  scope: DashboardScope,
  onlyOperator?: Types.ObjectId,
): Promise<Filter> {
  const operatorId = onlyOperator ?? oid(scope.operatorId);
  const tripId = await tripIdCondition(connection, scope, onlyOperator);
  return { ...(operatorId ? { operatorId } : {}), ...(tripId ? { tripId } : {}) };
}

/** Ratings of these filters. They keep their own trip, so seat type is not a rating filter. */
export async function ratingScope(
  connection: Connection,
  scope: DashboardScope,
  onlyOperator?: Types.ObjectId,
): Promise<Filter> {
  return bookingScope(connection, { ...scope, seatType: undefined }, onlyOperator);
}

/** Refunds of these filters, found through their booking's trip. */
export async function refundScope(connection: Connection, scope: DashboardScope): Promise<Filter> {
  const operatorId = oid(scope.operatorId);
  const tripId = await tripIdCondition(connection, scope);
  if (!tripId) return operatorId ? { operatorId } : {};
  const bookings = await connection
    .collection('bookings')
    .find({ tripId }, { projection: { _id: 1 } })
    .toArray();
  return {
    ...(operatorId ? { operatorId } : {}),
    bookingId: { $in: bookings.map((b) => b._id) },
  };
}

/** Payments of these filters. A payment has no operator of its own: its booking has. */
export async function paymentScope(connection: Connection, scope: DashboardScope): Promise<Filter> {
  const match = await bookingScope(connection, scope);
  if (Object.keys(match).length === 0) return {};
  const bookings = await connection
    .collection('bookings')
    .find(match, { projection: { _id: 1 } })
    .toArray();
  return { bookingId: { $in: bookings.map((b) => b._id) } };
}

/** Refunds the "Refunds pending" card counts: waiting for approval or on the way. */
export const PENDING_REFUND_STATUSES = ['INITIATED', 'PROCESSING'] as const;

/** Paid bookings, every one (what the operator dashboard counts). */
export const paidBookings = (): Filter => ({ status: { $in: [...PAID_STATUSES] } });

/** Paid bookings not cancelled in full (what the admin Bookings card counts). */
export const standingBookings = (): Filter => ({
  status: { $in: [...LIVE_STATUSES] },
  $or: [
    { passengers: { $exists: false } },
    { passengers: { $size: 0 } },
    { passengers: { $elemMatch: { status: { $ne: 'CANCELLED' } } } },
  ],
});

/** A booking cancelled in full, in an aggregation: the opposite of {@link standingBookings}. */
export const fullyCancelledExpr = {
  $or: [
    { $in: ['$status', [...FULLY_CANCELLED_STATUSES]] },
    {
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
  ],
};

/** The bookings a dashboard card (admin, or operator with `onlyOperator`) counted. */
export async function dashboardBookings(
  connection: Connection,
  scope: DashboardScope,
  onlyOperator?: Types.ObjectId,
  now = new Date(),
): Promise<Filter> {
  return {
    ...(onlyOperator ? paidBookings() : standingBookings()),
    createdAt: indiaDayRange(scope, now),
    ...(await bookingScope(connection, scope, onlyOperator)),
  };
}

/**
 * Trips whose time is over but that no captain started, or started and never ended. They stay out
 * of settlements, so the operator is not paid for them until somebody deals with them. A running
 * trip gets two days, as everywhere else (trip_over.ts).
 */
export function forgottenTrips(now = new Date()): Filter {
  return {
    status: { $in: ['SCHEDULED', ...RUNNING_TRIPS] },
    $and: [
      {
        $or: [
          { status: 'SCHEDULED', arrivalAt: { $lt: now } },
          {
            status: { $in: [...RUNNING_TRIPS] },
            arrivalAt: { $lt: new Date(now.getTime() - FORGOTTEN_TRIP_AFTER_MS) },
          },
        ],
      },
    ],
  };
}

/**
 * The trips a dashboard card counted:
 *  trips      left in the period, not cancelled
 *  occupancy  the same, with seats
 *  upcoming   on sale, leaving in the next 7 days (no period)
 *  forgotten  see {@link forgottenTrips} (no period)
 */
export function dashboardTrips(
  scope: DashboardScope,
  onlyOperator?: Types.ObjectId,
  now = new Date(),
): Filter {
  const base = tripScope(scope, onlyOperator);
  if (scope.dashboardCard === 'upcoming') {
    return {
      ...base,
      status: 'SCHEDULED',
      departureAt: { $gte: now, $lt: new Date(now.getTime() + 7 * 86_400_000) },
    };
  }
  if (scope.dashboardCard === 'forgotten') return { ...base, ...forgottenTrips(now) };
  return {
    ...base,
    status: { $ne: 'CANCELLED' },
    departureAt: indiaDayRange(scope, now),
    ...(scope.dashboardCard === 'occupancy' ? { 'seatCounts.total': { $gt: 0 } } : {}),
  };
}
