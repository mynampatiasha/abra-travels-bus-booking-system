import { Injectable } from '@nestjs/common';
import { InjectConnection } from '@nestjs/mongoose';
import { type Connection, Types } from 'mongoose';

type Filter = Record<string, unknown>;
import { ApiException } from '../../common/errors/api-exception';
import { AUDIT_ACTION_LABELS } from '../audit-logs/audit_log_admin_manage.service';
import { type AuditAction } from '../audit-logs/schemas/audit-log.schema';
import {
  changePercent,
  csvOf,
  type DashboardDateRange,
  type DateRange,
  inrText,
  rangeOf,
  type RangeKey,
  resolveDashboardRange,
  rupees,
} from './report_ranges';
import { formatIndiaYmdHm } from '../../common/format/india-time';
import { isTripOver } from '../trips/trip_over';
import { STALE_AFTER_SECONDS } from '../live-tracking/route_progress';
import { bucketLabel, bucketOf, bucketTotals, refundedStages, statusRows } from './booking_buckets';
import {
  bookingScope,
  type DashboardScope,
  forgottenTrips,
  fullyCancelledExpr,
  paymentScope,
  ratingScope,
  refundScope,
  tripScope,
} from './dashboard_scope';

/**
 * Admin dashboard and reports (master plan Appendix D.1 and D.32). Read-only: every number is
 * counted from the real collections at the moment of the call, so a report always matches the
 * transactions. Money is integer paise.
 *
 * "Sold" bookings are the ones a customer paid for: CONFIRMED, PARTIALLY_CANCELLED, COMPLETED,
 * CANCELLED, REFUND_PENDING and REFUNDED (C2). Sales are counted on the day the booking was made
 * (India time). Gross sales = what customers paid (amountPaise); commission = Abra's commission on
 * the booking (commissionPaise) less the part given back when the operator refunded fare (the same
 * rule as the settlements: commission x refunded fare / paid fare, half up, never more than the
 * commission). So "commission earned" is what Abra really keeps.
 *
 * Refunds: "refunded" is the refund money of the booking (every refund not rejected by an admin,
 * booking_buckets.ts). "Sales after refunds" (net) = gross less refunded. The Bookings number
 * leaves out bookings cancelled in full; a booking with some seats cancelled still counts.
 * Status counts use the booking buckets (Upcoming, Completed, Part cancelled, Cancelled).
 */
export const SOLD_STATUSES = [
  'CONFIRMED',
  'PARTIALLY_CANCELLED',
  'COMPLETED',
  'CANCELLED',
  'REFUND_PENDING',
  'REFUNDED',
] as const;
export const CANCELLED_STATUSES = [
  'PARTIALLY_CANCELLED',
  'CANCELLED',
  'REFUND_PENDING',
  'REFUNDED',
] as const;
export const RUNNING_TRIP_STATUSES = ['BOARDING', 'DEPARTED', 'IN_TRANSIT', 'DELAYED'] as const;
export const REPORT_TYPES = [
  'sales',
  'operators',
  'routes',
  'cancellations',
  'refunds',
  'occupancy',
  'commission',
] as const;
export type ReportType = (typeof REPORT_TYPES)[number];

const TZ = 'Asia/Kolkata';
/** Rows a report shows on screen. */
const MAX_ROWS = 500;
/** Rows a report file may hold. */
const MAX_FILE_ROWS = 20_000;

export interface NumberCard {
  key: string;
  label: string;
  value: number | null;
  /** 'count', 'paise', 'percent' or 'rating', so the page formats it. */
  unit: 'count' | 'paise' | 'percent' | 'rating';
  /** Change against the previous period in percent, null when there is nothing to compare. */
  changePercent: number | null;
  note: string;
  /** Admin page that lists the records behind the number. */
  goTo: string;
}

export interface AttentionItem {
  key: string;
  title: string;
  count: number;
  goTo: string;
}

export interface DashboardQuery {
  range?: RangeKey;
  from?: string;
  to?: string;
  operatorId?: string;
  routeId?: string;
  busType?: string;
}

export interface DashboardFilterOptions {
  operators: Array<{ id: string; name: string }>;
  routes: Array<{ id: string; name: string }>;
  busTypes: Array<{ key: string; name: string }>;
}

export interface DashboardView {
  range: string;
  from: string;
  to: string;
  fromDay: string;
  toDay: string;
  dayCount: number;
  granularity: 'day' | 'month';
  filterOptions: DashboardFilterOptions;
  cards: NumberCard[];
  attention: AttentionItem[];
  bookingsByDay: Array<{
    day: string;
    bookings: number;
    grossPaise: number;
    /** Refund money of the bookings made that day. */
    refundedPaise: number;
    /** grossPaise less refundedPaise. */
    netPaise: number;
    commissionPaise: number;
  }>;
  bookingStatus: Array<{ status: string; label: string; count: number }>;
  topRoutes: Array<{ route: string; bookings: number; grossPaise: number; netPaise: number }>;
  topOperators: Array<{
    operatorId: string;
    operator: string;
    bookings: number;
    grossPaise: number;
    netPaise: number;
  }>;
  latestActivity: Array<{
    at: string;
    action: string;
    label: string;
    actor: string;
    entityType: string;
  }>;
}

/** What a report covers: the days (or a 7/30/90 day range) and the dashboard's filters. */
export interface ReportScope extends DashboardScope {
  range?: RangeKey | undefined;
}

export interface ReportView {
  type: ReportType;
  /** '7d', '30d', '90d', or 'custom' for the days `fromDay` to `toDay`. */
  range: string;
  /** First and last India day of the report, YYYY-MM-DD. */
  fromDay: string;
  toDay: string;
  columns: string[];
  rows: Array<Record<string, string | number | null>>;
  /** Rows there are; more than `rows` when the screen shows only the newest {@link MAX_ROWS}. */
  totalRows: number;
  /** Only for the sales report: gross sales by India day. */
  byDay?: DashboardView['bookingsByDay'];
  totals: Record<string, number>;
}

/**
 * Adds commissionKeptPaise to each booking: its commission less the share given back for fare the
 * operator refunded (completed refunds borne by the operator). Same maths as settlement_maths.ts
 * commissionReversalTotal, so the reports agree with the settlements.
 */
const commissionKeptStages = (): Array<Record<string, unknown>> => [
  {
    $lookup: {
      from: 'refunds',
      localField: '_id',
      foreignField: 'bookingId',
      pipeline: [
        { $match: { bearer: 'OPERATOR', status: 'COMPLETED' } },
        {
          $project: {
            _id: 0,
            fare: {
              $max: [
                0,
                {
                  $subtract: [
                    { $ifNull: ['$amountPaise', 0] },
                    { $max: [0, { $ifNull: ['$taxAndFeePaise', 0] }] },
                  ],
                },
              ],
            },
          },
        },
      ],
      as: '_operatorRefunds',
    },
  },
  {
    $addFields: {
      _commission: { $ifNull: ['$commissionPaise', 0] },
      _paidFare: {
        $max: [
          0,
          {
            $subtract: [
              { $ifNull: ['$baseFarePaise', 0] },
              { $max: [0, { $ifNull: ['$discountPaise', 0] }] },
            ],
          },
        ],
      },
      _refundedFare: { $sum: '$_operatorRefunds.fare' },
    },
  },
  {
    $addFields: {
      commissionKeptPaise: {
        $cond: [
          {
            $or: [
              { $lte: ['$_paidFare', 0] },
              { $lte: ['$_commission', 0] },
              { $lte: ['$_refundedFare', 0] },
            ],
          },
          '$_commission',
          {
            $subtract: [
              '$_commission',
              {
                $min: [
                  '$_commission',
                  {
                    $floor: {
                      $divide: [
                        {
                          $add: [
                            {
                              $multiply: [
                                2,
                                '$_commission',
                                { $min: ['$_refundedFare', '$_paidFare'] },
                              ],
                            },
                            '$_paidFare',
                          ],
                        },
                        { $multiply: [2, '$_paidFare'] },
                      ],
                    },
                  },
                ],
              },
            ],
          },
        ],
      },
    },
  },
  { $project: { _operatorRefunds: 0, _commission: 0, _paidFare: 0, _refundedFare: 0 } },
];

const soldIn = (range: DateRange, from = range.from) => ({
  status: { $in: [...SOLD_STATUSES] },
  createdAt: { $gte: from, $lt: from === range.from ? range.to : range.from },
});

function idOf(value: unknown): string {
  if (value instanceof Types.ObjectId) return value.toHexString();
  return typeof value === 'string' ? value : '';
}

@Injectable()
export class DashboardAdminManageService {
  constructor(@InjectConnection() private readonly connection: Connection) {}

  private col(name: string) {
    return this.connection.collection(name);
  }

  private async operatorNames(ids: unknown[]): Promise<Map<string, string>> {
    const objectIds = [...new Set(ids.map(idOf).filter((id) => Types.ObjectId.isValid(id)))].map(
      (id) => new Types.ObjectId(id),
    );
    if (objectIds.length === 0) return new Map();
    const rows = await this.col('operators')
      .find({ _id: { $in: objectIds } }, { projection: { displayName: 1, companyName: 1 } })
      .toArray();
    return new Map(rows.map((r) => [idOf(r._id), String(r.displayName || r.companyName || '')]));
  }

  private async salesTotals(match: Filter): Promise<SalesTotals> {
    const [row] = await this.col('bookings')
      .aggregate<{
        bookings: number;
        cancelled: number;
        grossPaise: number;
        refundedPaise: number;
        commissionPaise: number;
      }>([
        { $match: match },
        ...commissionKeptStages(),
        ...refundedStages(),
        {
          $group: {
            _id: null,
            bookings: { $sum: 1 },
            cancelled: { $sum: { $cond: [fullyCancelledExpr, 1, 0] } },
            grossPaise: { $sum: '$amountPaise' },
            refundedPaise: { $sum: '$refundedPaise' },
            commissionPaise: { $sum: '$commissionKeptPaise' },
          },
        },
      ])
      .toArray();
    const grossPaise = row?.grossPaise ?? 0;
    const refundedPaise = row?.refundedPaise ?? 0;
    return {
      bookings: (row?.bookings ?? 0) - (row?.cancelled ?? 0),
      cancelled: row?.cancelled ?? 0,
      grossPaise,
      refundedPaise,
      netPaise: Math.max(0, grossPaise - refundedPaise),
      commissionPaise: row?.commissionPaise ?? 0,
    };
  }

  private async salesBySeries(
    range: DashboardDateRange,
    bookingExtra: Filter = {},
  ): Promise<DashboardView['bookingsByDay']> {
    const format = range.granularity === 'month' ? '%Y-%m' : '%Y-%m-%d';
    const rows = await this.col('bookings')
      .aggregate<{
        _id: string;
        bookings: number;
        grossPaise: number;
        refundedPaise: number;
        commissionPaise: number;
      }>([
        {
          $match: {
            status: { $in: [...SOLD_STATUSES] },
            createdAt: { $gte: range.from, $lt: range.to },
            ...bookingExtra,
          },
        },
        ...commissionKeptStages(),
        ...refundedStages(),
        {
          $group: {
            _id: { $dateToString: { date: '$createdAt', format, timezone: TZ } },
            bookings: { $sum: { $cond: [fullyCancelledExpr, 0, 1] } },
            grossPaise: { $sum: '$amountPaise' },
            refundedPaise: { $sum: '$refundedPaise' },
            commissionPaise: { $sum: '$commissionKeptPaise' },
          },
        },
      ])
      .toArray();
    const byBucket = new Map(rows.map((r) => [r._id, r]));
    const keys = range.granularity === 'month' ? range.months : range.days;
    return keys.map((bucket) => {
      const grossPaise = byBucket.get(bucket)?.grossPaise ?? 0;
      const refundedPaise = byBucket.get(bucket)?.refundedPaise ?? 0;
      return {
        day: bucket,
        bookings: byBucket.get(bucket)?.bookings ?? 0,
        grossPaise,
        refundedPaise,
        netPaise: Math.max(0, grossPaise - refundedPaise),
        commissionPaise: byBucket.get(bucket)?.commissionPaise ?? 0,
      };
    });
  }

  private async salesByDay(range: DateRange, bookingExtra: Filter): Promise<DashboardView['bookingsByDay']> {
    const rows = await this.col('bookings')
      .aggregate<{
        _id: string;
        bookings: number;
        grossPaise: number;
        refundedPaise: number;
        commissionPaise: number;
      }>([
        { $match: { ...soldIn(range), ...bookingExtra } },
        ...commissionKeptStages(),
        ...refundedStages(),
        {
          $group: {
            _id: { $dateToString: { date: '$createdAt', format: '%Y-%m-%d', timezone: TZ } },
            bookings: { $sum: { $cond: [fullyCancelledExpr, 0, 1] } },
            grossPaise: { $sum: '$amountPaise' },
            refundedPaise: { $sum: '$refundedPaise' },
            commissionPaise: { $sum: '$commissionKeptPaise' },
          },
        },
      ])
      .toArray();
    const byDay = new Map(rows.map((r) => [r._id, r]));
    return range.days.map((day) => {
      const grossPaise = byDay.get(day)?.grossPaise ?? 0;
      const refundedPaise = byDay.get(day)?.refundedPaise ?? 0;
      return {
        day,
        bookings: byDay.get(day)?.bookings ?? 0,
        grossPaise,
        refundedPaise,
        netPaise: Math.max(0, grossPaise - refundedPaise),
        commissionPaise: byDay.get(day)?.commissionPaise ?? 0,
      };
    });
  }

  /** Booked seats over total seats of the trips that left in the range, in whole percent. */
  private async occupancy(from: Date, to: Date, tripExtra: Filter = {}): Promise<number> {
    const [row] = await this.col('trips')
      .aggregate<{ booked: number; total: number }>([
        {
          $match: {
            departureAt: { $gte: from, $lt: to },
            status: { $ne: 'CANCELLED' },
            'seatCounts.total': { $gt: 0 },
            ...tripExtra,
          },
        },
        {
          $group: {
            _id: null,
            booked: { $sum: '$seatCounts.booked' },
            total: { $sum: '$seatCounts.total' },
          },
        },
      ])
      .toArray();
    return row && row.total > 0 ? Math.round((row.booked / row.total) * 100) : 0;
  }

  private async activeOperatorCount(from: Date, to: Date, bookingExtra: Filter = {}): Promise<number> {
    const rows = await this.col('bookings')
      .aggregate<{ _id: unknown }>([
        {
          $match: {
            status: { $in: [...SOLD_STATUSES] },
            createdAt: { $gte: from, $lt: to },
            ...bookingExtra,
          },
        },
        { $group: { _id: '$operatorId' } },
      ])
      .toArray();
    return rows.length;
  }

  private async tripCount(from: Date, to: Date, tripExtra: Filter = {}): Promise<number> {
    return this.col('trips').countDocuments({
      departureAt: { $gte: from, $lt: to },
      status: { $ne: 'CANCELLED' },
      ...tripExtra,
    });
  }

  /**
   * Buses on a running trip whose phone sent a position lately: the ones the Live tracking page
   * shows as live (same rule and same time limit), and the operator dashboard too.
   */
  private async liveBusCount(tripExtra: Filter, now: Date): Promise<number> {
    const recent = await this.col('live_tracking').distinct('tripId', {
      recordedAt: { $gte: new Date(now.getTime() - STALE_AFTER_SECONDS * 1000) },
    });
    if (recent.length === 0) return 0;
    const trips = await this.col('trips')
      .find(
        { ...tripExtra, _id: { $in: recent as Types.ObjectId[] }, status: { $in: [...RUNNING_TRIP_STATUSES] } },
        { projection: { busId: 1 } },
      )
      .toArray();
    return new Set(trips.map((t) => idOf(t.busId) || idOf(t._id))).size;
  }

  private async ratingSummary(
    from: Date,
    to: Date,
    ratingExtra: Filter = {},
  ): Promise<{ avg: number | null; count: number }> {
    const [stat] = await this.col('booking_ratings')
      .aggregate<{ avg: number; count: number }>([
        { $match: { createdAt: { $gte: from, $lt: to }, ...ratingExtra } },
        { $group: { _id: null, avg: { $avg: '$stars' }, count: { $sum: 1 } } },
      ])
      .toArray();
    const avg = stat && stat.count > 0 ? Math.round(stat.avg * 10) / 10 : null;
    return { avg, count: stat?.count ?? 0 };
  }

  private async loadFilterOptions(notDeleted: Filter): Promise<DashboardFilterOptions> {
    const [ops, routes, busTypes] = await Promise.all([
      this.col('operators')
        .find(
          { status: 'ACTIVE', ...notDeleted },
          { projection: { displayName: 1, companyName: 1 } },
        )
        .toArray(),
      this.col('routes')
        .find(
          { isDeleted: { $ne: true }, ...notDeleted },
          { projection: { name: 1, from: 1, to: 1 } },
        )
        .toArray(),
      this.col('bus_types')
        .find(
          { isActive: { $ne: false }, ...notDeleted },
          { projection: { key: 1, name: 1 } },
        )
        .toArray(),
    ]);

    const operators = ops
      .map((o) => ({
        id: idOf(o._id),
        name: String(o.displayName || o.companyName || '').trim(),
      }))
      .filter((o) => o.id && o.name)
      .sort((a, b) => a.name.localeCompare(b.name));

    const routeList = routes
      .map((r) => ({
        id: idOf(r._id),
        name: String(r.name || (r.from && r.to ? `${r.from} → ${r.to}` : '')).trim(),
      }))
      .filter((r) => r.id && r.name)
      .sort((a, b) => a.name.localeCompare(b.name));

    const typeList = busTypes
      .map((b) => ({
        key: String(b.key || '').trim(),
        name: String(b.name || b.key || '').trim(),
      }))
      .filter((b) => b.key && b.name)
      .sort((a, b) => a.name.localeCompare(b.name));

    return { operators, routes: routeList, busTypes: typeList };
  }

  async dashboard(queryInput: DashboardQuery | RangeKey = {}, now = new Date()): Promise<DashboardView> {
    const query: DashboardQuery =
      typeof queryInput === 'string' ? { range: queryInput } : queryInput;
    const range = resolveDashboardRange(query, now);
    const notDeleted = { $or: [{ deletedAt: null }, { deletedAt: { $exists: false } }] };
    const in14Days = new Date(now.getTime() + 14 * 86_400_000);

    const operatorObjId =
      query.operatorId && Types.ObjectId.isValid(query.operatorId)
        ? new Types.ObjectId(query.operatorId)
        : undefined;
    const scope: DashboardScope = {
      operatorId: query.operatorId,
      routeId: query.routeId,
      busType: query.busType?.trim() || undefined,
    };
    const tripExtra = tripScope(scope);
    const [bookingExtra, ratingExtra, refundExtra, paymentExtra] = await Promise.all([
      bookingScope(this.connection, scope),
      ratingScope(this.connection, scope),
      refundScope(this.connection, scope),
      paymentScope(this.connection, scope),
    ]);

    const currentSoldMatch: Filter = {
      status: { $in: [...SOLD_STATUSES] },
      createdAt: { $gte: range.from, $lt: range.to },
      ...bookingExtra,
    };
    const previousSoldMatch: Filter = {
      status: { $in: [...SOLD_STATUSES] },
      createdAt: { $gte: range.previousFrom, $lt: range.previousTo },
      ...bookingExtra,
    };

    const [
      current,
      previous,
      activeOperators,
      previousOperators,
      tripsCount,
      previousTripsCount,
      liveBuses,
      refundsPending,
      previousRefundsPending,
      occupancy,
      previousOccupancy,
      ratingCur,
      ratingPrev,
      filterOptions,
    ] = await Promise.all([
      this.salesTotals(currentSoldMatch),
      this.salesTotals(previousSoldMatch),
      this.activeOperatorCount(range.from, range.to, bookingExtra),
      this.activeOperatorCount(range.previousFrom, range.previousTo, bookingExtra),
      this.tripCount(range.from, range.to, tripExtra),
      this.tripCount(range.previousFrom, range.previousTo, tripExtra),
      this.liveBusCount(tripExtra, now),
      this.col('refunds').countDocuments({
        status: { $in: ['INITIATED', 'PROCESSING'] },
        createdAt: { $gte: range.from, $lt: range.to },
        ...refundExtra,
      }),
      this.col('refunds').countDocuments({
        status: { $in: ['INITIATED', 'PROCESSING'] },
        createdAt: { $gte: range.previousFrom, $lt: range.previousTo },
        ...refundExtra,
      }),
      this.occupancy(range.from, range.to, tripExtra),
      this.occupancy(range.previousFrom, range.previousTo, tripExtra),
      this.ratingSummary(range.from, range.to, ratingExtra),
      this.ratingSummary(range.previousFrom, range.previousTo, ratingExtra),
      this.loadFilterOptions(notDeleted),
    ]);

    const cards: NumberCard[] = [
      {
        key: 'bookings',
        label: 'Bookings',
        value: current.bookings,
        unit: 'count',
        changePercent: changePercent(current.bookings, previous.bookings),
        note:
          current.cancelled > 0
            ? `Paid bookings made in this period, not counting ${current.cancelled} cancelled in full`
            : 'Paid bookings made in this period',
        goTo: '/bookings',
      },
      {
        key: 'gross',
        label: 'Sales after refunds',
        value: current.netPaise,
        unit: 'paise',
        changePercent: changePercent(current.netPaise, previous.netPaise),
        note: `Customers paid ${inrText(current.grossPaise)}, ${inrText(current.refundedPaise)} refunded or being refunded`,
        goTo: '/reports?type=sales',
      },
      {
        key: 'commission',
        label: 'Commission earned',
        value: current.commissionPaise,
        unit: 'paise',
        changePercent: changePercent(current.commissionPaise, previous.commissionPaise),
        note: 'Abra commission on these bookings',
        goTo: '/reports?type=commission',
      },
      {
        key: 'operators',
        label: 'Active operators',
        value: activeOperators,
        unit: 'count',
        changePercent: changePercent(activeOperators, previousOperators),
        note: 'Operators with bookings in this period',
        goTo: '/operators',
      },
      {
        key: 'trips',
        label: 'Trips',
        value: tripsCount,
        unit: 'count',
        changePercent: changePercent(tripsCount, previousTripsCount),
        note: 'Scheduled or completed trips in this period',
        goTo: '/trips',
      },
      {
        key: 'live',
        label: 'Buses live now',
        value: liveBuses,
        unit: 'count',
        changePercent: null,
        note: 'Live right now (not affected by dates)',
        goTo: '/tracking',
      },
      {
        key: 'refunds',
        label: 'Refunds pending',
        value: refundsPending,
        unit: 'count',
        changePercent: changePercent(refundsPending, previousRefundsPending),
        note: 'Waiting for approval or payment',
        goTo: '/refunds',
      },
      {
        key: 'occupancy',
        label: 'Average occupancy',
        value: occupancy,
        unit: 'percent',
        changePercent: previousOccupancy === 0 ? null : changePercent(occupancy, previousOccupancy),
        note: 'Booked seats of trips that left',
        goTo: '/reports?type=occupancy',
      },
      {
        key: 'rating',
        label: 'Customer rating',
        value: ratingCur.avg,
        unit: 'rating',
        changePercent:
          ratingCur.avg != null && ratingPrev.avg != null
            ? changePercent(ratingCur.avg, ratingPrev.avg)
            : null,
        note:
          ratingCur.avg != null
            ? `${ratingCur.avg} / 5 from ${ratingCur.count} ${ratingCur.count === 1 ? 'review' : 'reviews'}`
            : 'No customer reviews in this period',
        goTo: '/ratings',
      },
    ];

    const [kyc, sos, failedPayments, settlementsToApprove, expiringPapers, placeRequests, forgotten] =
      await Promise.all([
        this.col('onboarding_submissions').countDocuments({ status: 'PENDING' }),
        this.col('sos_alerts').countDocuments({
          status: { $in: ['TRIGGERED', 'ACKNOWLEDGED', 'ESCALATED'] },
        }),
        this.col('payments').countDocuments({
          status: 'FAILED',
          createdAt: { $gte: range.from, $lt: range.to },
          ...paymentExtra,
        }),
        this.col('settlements').countDocuments({
          status: 'DRAFT',
          ...(operatorObjId ? { operatorId: operatorObjId } : {}),
        }),
        this.col('bus_documents').countDocuments({
          validTill: { $gte: now, $lt: in14Days },
          isDeleted: { $ne: true },
          ...(operatorObjId ? { operatorId: operatorObjId } : {}),
        }),
        this.col('place_requests').countDocuments({ status: 'PENDING' }),
        this.col('trips').countDocuments({ ...tripExtra, ...forgottenTrips(now) }),
      ]);
    const attention: AttentionItem[] = [
      { key: 'kyc', title: 'KYC waiting for review', count: kyc, goTo: '/reviews' },
      { key: 'sos', title: 'Open SOS alerts', count: sos, goTo: '/sos' },
      { key: 'payments', title: 'Failed payments', count: failedPayments, goTo: '/payments' },
      {
        key: 'settlements',
        title: 'Settlements to approve',
        count: settlementsToApprove,
        goTo: '/settlements',
      },
      {
        key: 'papers',
        title: 'Bus documents expiring in 14 days',
        count: expiringPapers,
        goTo: '/buses',
      },
      { key: 'places', title: 'Place requests', count: placeRequests, goTo: '/places' },
      {
        key: 'forgotten',
        title: 'Old trips never started or ended',
        count: forgotten,
        goTo: '/trips',
      },
    ];

    const [bookingsByDay, statusTotals, routeRows, operatorRows, activity] = await Promise.all([
      this.salesBySeries(range, bookingExtra),
      bucketTotals(
        this.connection,
        { createdAt: { $gte: range.from, $lt: range.to }, ...bookingExtra },
        now,
      ),
      this.byRouteMatch(currentSoldMatch, 5),
      this.byOperatorMatch(currentSoldMatch, 5),
      this.col('audit_logs')
        .find(
          {
            at: { $gte: range.from, $lt: range.to },
            ...(operatorObjId ? { operatorId: operatorObjId } : {}),
          },
          { projection: { at: 1, action: 1, actor: 1, entityType: 1 } },
        )
        .sort({ at: -1 })
        .limit(8)
        .toArray(),
    ]);
    const names = await this.operatorNames(operatorRows.map((r) => r._id));
    const actorIds = activity
      .map((a) => (a.actor as { userId?: Types.ObjectId } | undefined)?.userId)
      .filter((id): id is Types.ObjectId => id instanceof Types.ObjectId);
    const people = actorIds.length
      ? await this.col('users')
          .find({ _id: { $in: actorIds } }, { projection: { name: 1, email: 1 } })
          .toArray()
      : [];
    const personName = new Map(people.map((p) => [idOf(p._id), String(p.name || p.email || '')]));

    return {
      range: range.key,
      from: range.from.toISOString(),
      to: range.to.toISOString(),
      fromDay: range.fromDay,
      toDay: range.toDay,
      dayCount: range.dayCount,
      granularity: range.granularity,
      filterOptions,
      cards,
      attention,
      bookingsByDay,
      bookingStatus: statusRows(statusTotals.counts),
      topRoutes: routeRows.map((r) => ({
        route: r._id || 'Unknown route',
        bookings: r.bookings,
        grossPaise: r.grossPaise,
        netPaise: Math.max(0, r.grossPaise - r.refundedPaise),
      })),
      topOperators: operatorRows.map((r) => ({
        operatorId: idOf(r._id),
        operator: names.get(idOf(r._id)) ?? '',
        bookings: r.bookings,
        grossPaise: r.grossPaise,
        netPaise: Math.max(0, r.grossPaise - r.refundedPaise),
      })),
      latestActivity: activity.map((a) => ({
        at: (a.at as Date | undefined)?.toISOString() ?? '',
        action: String(a.action ?? ''),
        label: AUDIT_ACTION_LABELS[a.action as AuditAction] ?? String(a.action ?? ''),
        actor: personName.get(idOf((a.actor as { userId?: unknown } | undefined)?.userId)) ?? '',
        entityType: String(a.entityType ?? ''),
      })),
    };
  }

  private byRouteMatch(match: Filter, limit = MAX_ROWS) {
    return this.col('bookings')
      .aggregate<{
        _id: string;
        bookings: number;
        grossPaise: number;
        refundedPaise: number;
        commissionPaise: number;
        seatsBooked: number;
      }>([
        { $match: match },
        ...commissionKeptStages(),
        ...refundedStages(),
        {
          $lookup: {
            from: 'trips',
            localField: 'tripId',
            foreignField: '_id',
            as: 'trip',
            pipeline: [{ $project: { route: 1 } }],
          },
        },
        {
          $group: {
            _id: { $ifNull: [{ $first: '$trip.route' }, ''] },
            // like the Bookings card: a booking cancelled in full is not counted
            bookings: { $sum: { $cond: [fullyCancelledExpr, 0, 1] } },
            grossPaise: { $sum: '$amountPaise' },
            refundedPaise: { $sum: '$refundedPaise' },
            commissionPaise: { $sum: '$commissionKeptPaise' },
            seatsBooked: { $sum: { $size: { $ifNull: ['$passengers', []] } } },
          },
        },
        { $sort: { bookings: -1, _id: 1 } },
        { $limit: limit },
      ])
      .toArray();
  }

  private byOperatorMatch(match: Filter, limit = MAX_ROWS) {
    return this.col('bookings')
      .aggregate<{
        _id: unknown;
        bookings: number;
        grossPaise: number;
        refundedPaise: number;
        commissionPaise: number;
        cancelled: number;
      }>([
        { $match: match },
        ...commissionKeptStages(),
        ...refundedStages(),
        {
          $group: {
            _id: '$operatorId',
            bookings: { $sum: { $cond: [fullyCancelledExpr, 0, 1] } },
            grossPaise: { $sum: '$amountPaise' },
            refundedPaise: { $sum: '$refundedPaise' },
            commissionPaise: { $sum: '$commissionKeptPaise' },
            // bookings with a cancelled seat or cancelled in full
            cancelled: {
              $sum: {
                $cond: [
                  {
                    $or: [
                      { $in: ['$status', [...CANCELLED_STATUSES]] },
                      { $in: ['CANCELLED', { $ifNull: ['$passengers.status', []] }] },
                    ],
                  },
                  1,
                  0,
                ],
              },
            },
          },
        },
        { $sort: { grossPaise: -1 } },
        { $limit: limit },
      ])
      .toArray();
  }

  /** Bookings of the range with their trip and operator, newest first (the sales rows). */
  private async bookingRows(
    match: Filter,
    limit = MAX_ROWS,
  ): Promise<Array<Record<string, string | number | null>>> {
    const rows = await this.col('bookings')
      .aggregate([
        { $match: match },
        { $sort: { createdAt: -1, _id: -1 } },
        { $limit: limit },
        ...commissionKeptStages(),
        ...refundedStages(),
        {
          $lookup: {
            from: 'trips',
            localField: 'tripId',
            foreignField: '_id',
            as: 'trip',
            pipeline: [
              {
                $project: {
                  route: 1,
                  tripCode: 1,
                  status: 1,
                  departureAt: 1,
                  arrivalAt: 1,
                  delayMinutes: 1,
                },
              },
            ],
          },
        },
      ])
      .toArray();
    const now = new Date();
    const names = await this.operatorNames(rows.map((r): unknown => r.operatorId));
    return rows.map((r) => {
      const trip = (
        r.trip as Array<{
          route?: string;
          tripCode?: string;
          status?: string;
          departureAt?: Date;
          arrivalAt?: Date;
          delayMinutes?: number;
        }>
      )[0];
      const passengers = (r.passengers as Array<{ name?: string; status?: string }> | undefined) ?? [];
      const amountPaise = Number(r.amountPaise ?? 0);
      const refundedPaise = Number(r.refundedPaise ?? 0);
      const bucket = bucketOf(
        String(r.status ?? ''),
        passengers.map((p) => p.status),
        !trip || isTripOver({ status: trip.status ?? '', departureAt: trip.departureAt, arrivalAt: trip.arrivalAt, delayMinutes: trip.delayMinutes }, now),
      );
      return {
        bookingId: idOf(r._id),
        pnr: String(r.pnr ?? ''),
        passenger: String(passengers[0]?.name ?? ''),
        route: trip?.route ?? '',
        trip: trip?.tripCode ?? '',
        operator: names.get(idOf(r.operatorId)) ?? '',
        amountPaise,
        refundedPaise,
        netPaise: Math.max(0, amountPaise - refundedPaise),
        commissionPaise: Number(r.commissionKeptPaise ?? r.commissionPaise ?? 0),
        /** The words of the booking bucket ("Part cancelled"), not the stored capital word. */
        status: bucketLabel(bucket),
        bookedAt: (r.createdAt as Date | undefined)?.toISOString() ?? '',
      };
    });
  }

  private searchFilter<T extends Record<string, string | number | null>>(
    rows: T[],
    search?: string,
  ): T[] {
    const q = search?.trim().toLowerCase();
    if (!q) return rows;
    return rows.filter((row) =>
      Object.values(row).some((v) => typeof v === 'string' && v.toLowerCase().includes(q)),
    );
  }

  /** The days of a report: whole India days when given, else the last 7, 30 or 90 days. */
  private reportRange(scope: ReportScope, now: Date): { range: DateRange; days: DashboardDateRange } {
    const key = scope.range ?? '30d';
    if (scope.from && scope.to) {
      const days = resolveDashboardRange({ from: scope.from, to: scope.to }, now);
      return { days, range: { ...days, key } };
    }
    return { range: rangeOf(key, now), days: resolveDashboardRange({ range: key }, now) };
  }

  /**
   * One report. With `from` and `to` (and the dashboard's filters) its totals are the numbers of
   * the dashboard cards. `forFile` gives every row, the screen gets the newest {@link MAX_ROWS};
   * the totals always cover every row.
   */
  async report(
    type: ReportType,
    query: ReportScope | RangeKey,
    search?: string,
    now = new Date(),
    forFile = false,
  ): Promise<ReportView> {
    const scope: ReportScope = typeof query === 'string' ? { range: query } : query;
    const custom = !!(scope.from && scope.to);
    const { range, days } = this.reportRange(scope, now);
    const q = search?.trim();
    // A search looks through every row, not only the ones on screen
    const readLimit = forFile || q ? MAX_FILE_ROWS : MAX_ROWS;
    const bookingExtra = await bookingScope(this.connection, scope);
    const sold = { ...soldIn(range), ...bookingExtra };
    const view = (
      columns: string[],
      found: Array<Record<string, string | number | null>>,
      totals: Record<string, number>,
      totalRows: number,
      byDay?: DashboardView['bookingsByDay'],
    ): ReportView => ({
      type,
      range: custom ? 'custom' : range.key,
      fromDay: days.fromDay,
      toDay: days.toDay,
      columns,
      rows: forFile ? found : found.slice(0, MAX_ROWS),
      totalRows: Math.max(totalRows, found.length),
      ...(byDay ? { byDay } : {}),
      totals,
    });
    switch (type) {
      case 'sales': {
        const rows = this.searchFilter(await this.bookingRows(sold, readLimit), search);
        const [byDay, totals] = await Promise.all([
          custom ? this.salesBySeries(days, bookingExtra) : this.salesByDay(range, bookingExtra),
          this.salesTotals(sold),
        ]);
        return view(
          [
            'PNR',
            'Passenger',
            'Route',
            'Operator',
            'Paid',
            'Refunded',
            'Net',
            'Commission',
            'Status',
            'Booked at',
          ],
          rows,
          { ...totals },
          q ? rows.length : totals.bookings + totals.cancelled,
          byDay,
        );
      }
      case 'operators':
      case 'commission': {
        const grouped = await this.byOperatorMatch(sold, MAX_FILE_ROWS);
        const names = await this.operatorNames(grouped.map((r) => r._id));
        const rows = this.searchFilter(
          grouped.map((r) => ({
            key: idOf(r._id),
            operator: names.get(idOf(r._id)) ?? '',
            bookings: r.bookings,
            salesPaise: Math.max(0, r.grossPaise - r.refundedPaise),
            refundedPaise: r.refundedPaise,
            cancelled: r.cancelled,
            commissionPaise: r.commissionPaise,
          })),
          search,
        );
        return view(
          type === 'operators'
            ? ['Operator', 'Bookings', 'Sales after refunds', 'Cancelled']
            : ['Operator', 'Bookings', 'Commission earned'],
          rows,
          {
            bookings: sum(rows, 'bookings'),
            salesPaise: sum(rows, 'salesPaise'),
            commissionPaise: sum(rows, 'commissionPaise'),
          },
          rows.length,
        );
      }
      case 'routes': {
        const grouped = await this.byRouteMatch(sold, MAX_FILE_ROWS);
        const seats = await this.col('trips')
          .aggregate<{ _id: string; booked: number; total: number }>([
            {
              $match: {
                departureAt: { $gte: range.from, $lt: range.to },
                status: { $ne: 'CANCELLED' },
                'seatCounts.total': { $gt: 0 },
                ...tripScope(scope),
              },
            },
            {
              $group: {
                _id: '$route',
                booked: { $sum: '$seatCounts.booked' },
                total: { $sum: '$seatCounts.total' },
              },
            },
          ])
          .toArray();
        const occ = new Map(
          seats.map((s) => [s._id, s.total > 0 ? Math.round((s.booked / s.total) * 100) : null]),
        );
        const rows = this.searchFilter(
          grouped.map((r) => ({
            key: r._id,
            route: r._id || 'Unknown route',
            bookings: r.bookings,
            salesPaise: Math.max(0, r.grossPaise - r.refundedPaise),
            occupancyPercent: occ.get(r._id) ?? null,
          })),
          search,
        );
        return view(
          ['Route', 'Bookings', 'Sales after refunds', 'Occupancy'],
          rows,
          { bookings: sum(rows, 'bookings'), salesPaise: sum(rows, 'salesPaise') },
          rows.length,
        );
      }
      case 'cancellations': {
        const match = {
          status: { $in: [...CANCELLED_STATUSES] },
          $or: [
            { cancelledAt: { $gte: range.from, $lt: range.to } },
            { 'passengers.cancelledAt': { $gte: range.from, $lt: range.to } },
          ],
          ...bookingExtra,
        };
        const rows = this.searchFilter(await this.bookingRows(match, readLimit), search);
        const all = q ? null : await this.salesTotals(match);
        return view(
          ['PNR', 'Route', 'Operator', 'Paid', 'Refunded', 'Status', 'Booked at'],
          rows,
          {
            bookings: all ? all.bookings + all.cancelled : rows.length,
            amountPaise: all?.grossPaise ?? sum(rows, 'amountPaise'),
            refundedPaise: all?.refundedPaise ?? sum(rows, 'refundedPaise'),
          },
          all ? all.bookings + all.cancelled : rows.length,
        );
      }
      case 'refunds': {
        const match = {
          createdAt: { $gte: range.from, $lt: range.to },
          ...(await refundScope(this.connection, scope)),
        };
        const [refunds, [all]] = await Promise.all([
          this.col('refunds').find(match).sort({ createdAt: -1 }).limit(readLimit).toArray(),
          this.col('refunds')
            .aggregate<{ refunds: number; amountPaise: number }>([
              { $match: match },
              { $group: { _id: null, refunds: { $sum: 1 }, amountPaise: { $sum: '$amountPaise' } } },
            ])
            .toArray(),
        ]);
        const names = await this.operatorNames(refunds.map((r): unknown => r.operatorId));
        const rows = this.searchFilter(
          refunds.map((r) => ({
            key: idOf(r._id),
            refundNo: String(r.refundNo ?? ''),
            pnr: String(r.pnr ?? ''),
            operator: names.get(idOf(r.operatorId)) ?? '',
            amountPaise: Number(r.amountPaise ?? 0),
            paidBy:
              r.bearer === 'PLATFORM'
                ? 'Abra'
                : r.bearer === 'OPERATOR'
                  ? 'Operator'
                  : String(r.bearer ?? ''),
            status: bucketLabel(String(r.status ?? '')),
            createdAt: (r.createdAt as Date | undefined)?.toISOString() ?? '',
          })),
          search,
        );
        const totals = q
          ? { refunds: rows.length, amountPaise: sum(rows, 'amountPaise') }
          : { refunds: all?.refunds ?? 0, amountPaise: all?.amountPaise ?? 0 };
        return view(['Refund', 'PNR', 'Amount', 'Paid by', 'Status'], rows, totals, totals.refunds);
      }
      case 'occupancy': {
        const match = {
          departureAt: { $gte: range.from, $lt: range.to },
          status: { $ne: 'CANCELLED' },
          'seatCounts.total': { $gt: 0 },
          ...tripScope(scope),
        };
        const [trips, [all]] = await Promise.all([
          this.col('trips')
            .find(match, {
              projection: { tripCode: 1, route: 1, operatorId: 1, seatCounts: 1, departureAt: 1 },
            })
            .sort({ departureAt: -1 })
            .limit(readLimit)
            .toArray(),
          this.col('trips')
            .aggregate<{ trips: number; booked: number; total: number }>([
              { $match: match },
              {
                $group: {
                  _id: null,
                  trips: { $sum: 1 },
                  booked: { $sum: '$seatCounts.booked' },
                  total: { $sum: '$seatCounts.total' },
                },
              },
            ])
            .toArray(),
        ]);
        const names = await this.operatorNames(trips.map((t): unknown => t.operatorId));
        const rows = this.searchFilter(
          trips.map((t) => {
            const seats = t.seatCounts as { booked?: number; total?: number } | undefined;
            return {
              key: idOf(t._id),
              trip: String(t.tripCode ?? ''),
              route: String(t.route ?? ''),
              operator: names.get(idOf(t.operatorId)) ?? '',
              booked: seats?.booked ?? 0,
              total: seats?.total ?? 0,
              occupancyPercent: seats?.total
                ? Math.round(((seats.booked ?? 0) / seats.total) * 100)
                : 0,
            };
          }),
          search,
        );
        const totals = q
          ? { trips: rows.length, booked: sum(rows, 'booked'), total: sum(rows, 'total') }
          : { trips: all?.trips ?? 0, booked: all?.booked ?? 0, total: all?.total ?? 0 };
        return view(['Trip', 'Route', 'Operator', 'Occupancy'], rows, totals, totals.trips);
      }
    }
  }

  /** The records behind one row (the inline detail panel): the bookings of that operator, route or trip. */
  async reportRows(
    type: ReportType,
    query: ReportScope | RangeKey,
    rowKey: string,
    now = new Date(),
    limit = MAX_ROWS,
  ): Promise<Array<Record<string, string | number | null>>> {
    const scope: ReportScope = typeof query === 'string' ? { range: query } : query;
    const { range } = this.reportRange(scope, now);
    switch (type) {
      case 'operators':
      case 'commission':
        if (!Types.ObjectId.isValid(rowKey))
          throw new ApiException('RESOURCE_NOT_FOUND', 'Operator not found.');
        return this.bookingRows(
          {
            ...soldIn(range),
            ...(await bookingScope(this.connection, scope)),
            operatorId: new Types.ObjectId(rowKey),
          },
          limit,
        );
      case 'routes': {
        const trips = await this.col('trips')
          .find({ ...tripScope(scope), route: rowKey }, { projection: { _id: 1 } })
          .toArray();
        return this.bookingRows({ ...soldIn(range), tripId: { $in: trips.map((t) => t._id) } }, limit);
      }
      case 'occupancy':
        if (!Types.ObjectId.isValid(rowKey))
          throw new ApiException('RESOURCE_NOT_FOUND', 'Trip not found.');
        return this.bookingRows(
          {
            status: { $in: [...SOLD_STATUSES] },
            tripId: new Types.ObjectId(rowKey),
          },
          limit,
        );
      case 'sales':
      case 'cancellations':
      case 'refunds': {
        const rows = await this.bookingRows({ pnr: rowKey.toUpperCase() });
        if (rows.length === 0) throw new ApiException('RESOURCE_NOT_FOUND', 'Booking not found.');
        return rows;
      }
    }
  }

  async reportCsv(type: ReportType, query: ReportScope | RangeKey, search?: string): Promise<string> {
    const report = await this.report(type, query, search, new Date(), true);
    return csvOf(...csvShape(report.type, report.rows));
  }

  async reportRowsCsv(type: ReportType, query: ReportScope | RangeKey, rowKey: string): Promise<string> {
    const rows = await this.reportRows(type, query, rowKey, new Date(), MAX_FILE_ROWS);
    return csvOf(...csvShape('sales', rows));
  }

  async dashboardCsv(queryInput: DashboardQuery | RangeKey = {}): Promise<{ csv: string; filename: string }> {
    const view = await this.dashboard(queryInput);
    const rows: unknown[][] = [
      ...view.cards.map((c) => [
        c.label,
        c.unit === 'paise' ? rupees(c.value ?? 0) : (c.value ?? '—'),
        c.unit === 'paise' ? '₹' : c.unit === 'percent' ? '%' : c.unit === 'rating' ? '/ 5' : '',
        c.note,
      ]),
      ...view.attention.map((a) => [a.title, a.count, '', 'Needs your attention']),
      ...view.bookingsByDay.map((d) => [
        `Bookings on ${d.day}`,
        d.bookings,
        '',
        `Paid ${inrText(d.grossPaise)}, refunded ${inrText(d.refundedPaise)}, after refunds ${inrText(d.netPaise)}, commission ${inrText(d.commissionPaise)}`,
      ]),
    ];
    return {
      csv: csvOf(['Item', 'Value', 'Unit', 'Note'], rows),
      filename: `dashboard-${view.fromDay}-to-${view.toDay}.csv`,
    };
  }
}

interface SalesTotals {
  /** Paid bookings, not counting those cancelled in full. */
  bookings: number;
  /** Paid bookings cancelled in full. */
  cancelled: number;
  /** What customers paid (all paid bookings). */
  grossPaise: number;
  /** Refund money (refunds not rejected). */
  refundedPaise: number;
  /** grossPaise less refundedPaise. */
  netPaise: number;
  commissionPaise: number;
}

/** "2026-12-09 10:07" in India time for an ISO text, empty when there is none. */
export function indiaTimeText(value: string | number | null | undefined): string {
  if (value === null || value === undefined || value === '') return '';
  return formatIndiaYmdHm(String(value));
}

function sum(rows: ReadonlyArray<Record<string, string | number | null>>, field: string): number {
  return rows.reduce((total, row) => total + (typeof row[field] === 'number' ? row[field] : 0), 0);
}

/** Header and rows of a CSV file for one report type (money in rupees with two decimals). */
export function csvShape(
  type: ReportType,
  rows: ReadonlyArray<Record<string, string | number | null>>,
): [string[], unknown[][]] {
  const money = (v: string | number | null | undefined) => rupees(Number(v ?? 0));
  switch (type) {
    case 'sales':
    case 'cancellations':
      return [
        [
          'PNR',
          'Passenger',
          'Route',
          'Trip',
          'Operator',
          'Paid (Rs)',
          'Refunded (Rs)',
          'After refunds (Rs)',
          'Commission (Rs)',
          'Status',
          'Booked at (India time)',
        ],
        rows.map((r) => [
          r.pnr,
          r.passenger,
          r.route,
          r.trip,
          r.operator,
          money(r.amountPaise),
          money(r.refundedPaise),
          money(r.netPaise ?? r.amountPaise),
          money(r.commissionPaise),
          r.status,
          indiaTimeText(r.bookedAt),
        ]),
      ];
    case 'operators':
      return [
        ['Operator', 'Bookings', 'Sales after refunds (Rs)', 'Cancelled'],
        rows.map((r) => [r.operator, r.bookings, money(r.salesPaise), r.cancelled]),
      ];
    case 'commission':
      return [
        ['Operator', 'Bookings', 'Commission earned (Rs)'],
        rows.map((r) => [r.operator, r.bookings, money(r.commissionPaise)]),
      ];
    case 'routes':
      return [
        ['Route', 'Bookings', 'Sales after refunds (Rs)', 'Occupancy (%)'],
        rows.map((r) => [r.route, r.bookings, money(r.salesPaise), r.occupancyPercent ?? '']),
      ];
    case 'refunds':
      return [
        ['Refund', 'PNR', 'Operator', 'Amount (Rs)', 'Paid by', 'Status', 'Created at (India time)'],
        rows.map((r) => [
          r.refundNo,
          r.pnr,
          r.operator,
          money(r.amountPaise),
          r.paidBy,
          r.status,
          indiaTimeText(r.createdAt),
        ]),
      ];
    case 'occupancy':
      return [
        ['Trip', 'Route', 'Operator', 'Booked seats', 'Seats', 'Occupancy (%)'],
        rows.map((r) => [r.trip, r.route, r.operator, r.booked, r.total, r.occupancyPercent]),
      ];
  }
}
