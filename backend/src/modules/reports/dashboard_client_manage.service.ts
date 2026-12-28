import { Injectable } from '@nestjs/common';
import { InjectConnection } from '@nestjs/mongoose';
import { type Connection, Types } from 'mongoose';
import { STALE_AFTER_SECONDS } from '../live-tracking/route_progress';
import { RUNNING_TRIP_STATUSES, SOLD_STATUSES } from './dashboard_admin_manage.service';
import { forgottenTrips } from './dashboard_scope';
import { indiaDay, rangeOf } from './report_ranges';
import {
  bucketLabel,
  bucketOf,
  bucketTotals,
  couponFundingFor,
  overTrips,
  type FareBooking,
  operatorFareOf,
  operatorRefundFareByBooking,
  statusRows,
} from './booking_buckets';
import {
  bookingMoneyOf,
  DASHBOARD_MAX_BOOKINGS,
  type ResolvedPeriod,
  seatTypeOf,
} from './dashboard_rows';

/**
 * Operator dashboard (master plan E.1). The same definitions as the admin dashboard (contract C34),
 * always limited to one operator: the operator id comes from the signed-in user, never from the
 * request. "Your fare" = what the settlements pay for the bookings (booking_buckets.ts
 * operatorFareOf): the seat fare less a coupon the operator funds, less Abra commission, less the
 * fare of refunds charged to the operator. It is not what customers paid (an Abra-funded coupon
 * makes the customer pay less, the operator still gets the fare).
 */
export interface OperatorCard {
  key: string;
  label: string;
  /** null when there is no data for it (the customer rating: no reviews are collected yet). */
  value: number | null;
  unit: 'count' | 'paise' | 'percent';
  note: string;
  goTo: string;
}

export interface OperatorDashboardView {
  cards: OperatorCard[];
  attention: Array<{ key: string; title: string; count: number; goTo: string; info?: boolean }>;
  /** Bus IDs that already have an INSURANCE document in bus_documents (so the UI avoids duplicate alerts). */
  insuranceDocBusIds?: string[];
  /** Bus IDs whose latest INSURANCE document in bus_documents is expired (already counted in expiredPapers). */
  expiredInsuranceDocBusIds?: string[];
  bookingsByDay: Array<{ day: string; bookings: number }>;
  earningsByDay: Array<{ day: string; earningsPaise: number }>;
  /** Each paid booking in one group: CONFIRMED (upcoming), COMPLETED, PARTIALLY_CANCELLED, CANCELLED... */
  bookingStatus: Array<{ status: string; label: string; count: number }>;
  occupancyByRoute: Array<{ route: string; occupancyPercent: number; trips: number }>;
}

/** One paid booking made in the period, with its money split like the Earnings page. */
export interface DashboardBookingRow {
  id: string;
  pnr: string;
  bookedAt: string;
  /** India day of bookedAt, YYYY-MM-DD. */
  day: string;
  tripId: string;
  tripCode: string;
  routeId: string;
  route: string;
  busId: string;
  busReg: string;
  seatType: string;
  /** Seats in the booking (a booking of 2 seats is 1 booking and 2 seats). */
  seats: number;
  /** Of those, seats cancelled later. */
  cancelledSeats: number;
  /** Bucket (booking_buckets.ts): CONFIRMED, COMPLETED, PARTIALLY_CANCELLED, CANCELLED... */
  status: string;
  statusLabel: string;
  grossPaise: number;
  commissionPaise: number;
  refundBorePaise: number;
  yourFarePaise: number;
  /** Completed refunds Abra paid itself (not charged to the operator): shown for information only. */
  refundedByAbraPaise: number;
}

export interface DashboardTripRow {
  id: string;
  tripCode: string;
  departureAt: string;
  day: string;
  routeId: string;
  route: string;
  busId: string;
  busReg: string;
  seatType: string;
  status: string;
  seatsTotal: number;
  seatsBooked: number;
  captainId: string | null;
  captainName: string | null;
}

export interface DashboardRowsView {
  now: string;
  today: string;
  period: { key: string; fromDay: string | null; toDay: string };
  /** More bookings than DASHBOARD_MAX_BOOKINGS: none are sent, the portal asks for a shorter period. */
  tooMany: boolean;
  bookings: DashboardBookingRow[];
  /** Trips that departed in the period (not cancelled, with seats). */
  trips: DashboardTripRow[];
  /** Trips open for booking in the next 7 days (always the next 7 days). */
  upcoming: DashboardTripRow[];
  buses: Array<{ id: string; reg: string; name: string; status: string; active: boolean; liveNow: boolean }>;
  captains: Array<{ id: string; name: string; status: string; onDuty: boolean }>;
  ratings: Array<{ id: string; day: string; tripId: string; tripCode: string; routeId: string; busId: string; stars: number }>;
}

interface TripDoc {
  _id: Types.ObjectId;
  tripCode?: string;
  routeId?: Types.ObjectId;
  route?: string;
  busId?: Types.ObjectId;
  bus?: { registrationNumber?: string; busTypeName?: string; isAc?: boolean; berthType?: string };
  departureAt: Date;
  status: string;
  seatCounts?: { total?: number; booked?: number };
  driverId?: Types.ObjectId | null;
  driverName?: string | null;
}

const TRIP_PROJECTION = {
  tripCode: 1,
  routeId: 1,
  route: 1,
  busId: 1,
  'bus.registrationNumber': 1,
  'bus.busTypeName': 1,
  'bus.isAc': 1,
  'bus.berthType': 1,
  departureAt: 1,
  status: 1,
  seatCounts: 1,
  driverId: 1,
  driverName: 1,
};

function tripRowOf(t: TripDoc): DashboardTripRow {
  return {
    id: t._id.toHexString(),
    tripCode: t.tripCode ?? t._id.toHexString().slice(-6).toUpperCase(),
    departureAt: t.departureAt.toISOString(),
    day: indiaDay(t.departureAt),
    routeId: t.routeId ? String(t.routeId) : '',
    route: t.route || 'Unknown route',
    busId: t.busId ? String(t.busId) : '',
    busReg: t.bus?.registrationNumber ?? '',
    seatType: seatTypeOf(t.bus),
    status: t.status,
    seatsTotal: t.seatCounts?.total ?? 0,
    seatsBooked: t.seatCounts?.booked ?? 0,
    captainId: t.driverId ? String(t.driverId) : null,
    captainName: t.driverId ? (t.driverName ?? null) : null,
  };
}

const TZ = 'Asia/Kolkata';
const notDeleted = { $or: [{ deletedAt: null }, { deletedAt: { $exists: false } }] };

@Injectable()
export class DashboardClientManageService {
  constructor(@InjectConnection() private readonly connection: Connection) {}

  private col(name: string) {
    return this.connection.collection(name);
  }

  private async busPaperAttention(
    operatorId: Types.ObjectId,
    now: Date,
  ): Promise<{
    expiredPapers: number;
    expiringPapers: number;
    insuranceDocBusIds: string[];
    expiredInsuranceDocBusIds: string[];
  }> {
    const activeBuses = await this.col('buses')
      .find(
        { operatorId, ...notDeleted, isDeleted: { $ne: true }, status: { $ne: 'DELETED' } },
        { projection: { _id: 1 } },
      )
      .toArray();
    const activeBusIds = activeBuses.map((b) => b._id as Types.ObjectId);
    if (activeBusIds.length === 0) {
      return {
        expiredPapers: 0,
        expiringPapers: 0,
        insuranceDocBusIds: [],
        expiredInsuranceDocBusIds: [],
      };
    }
    const docs = await this.col('bus_documents')
      .find(
        { operatorId, busId: { $in: activeBusIds }, isDeleted: { $ne: true } },
        { projection: { busId: 1, docType: 1, docName: 1, validTill: 1 } },
      )
      .toArray();

    // Group by (bus, paper kind) and keep the latest validTill so a replaced old paper is ignored.
    const latestByPaper = new Map<string, Date>();
    const latestInsuranceByBus = new Map<string, Date>();
    for (const d of docs) {
      const busId = String(d.busId ?? '');
      const docType = String(d.docType ?? '');
      const validTill = d.validTill instanceof Date ? d.validTill : new Date(String(d.validTill ?? ''));
      if (!busId || Number.isNaN(validTill.getTime())) continue;
      if (docType === 'INSURANCE') {
        const prevIns = latestInsuranceByBus.get(busId);
        if (!prevIns || validTill.getTime() > prevIns.getTime()) {
          latestInsuranceByBus.set(busId, validTill);
        }
      }
      const kindKey =
        docType === 'OTHER'
          ? `OTHER:${String(d.docName ?? '').trim().toLowerCase()}`
          : docType;
      const key = `${busId}::${kindKey}`;
      const prev = latestByPaper.get(key);
      if (!prev || validTill.getTime() > prev.getTime()) {
        latestByPaper.set(key, validTill);
      }
    }

    const todayDay = indiaDay(now);
    const in14DaysDay = indiaDay(new Date(now.getTime() + 14 * 86_400_000));
    let expiredPapers = 0;
    let expiringPapers = 0;
    for (const validTill of latestByPaper.values()) {
      const docDay = validTill.toISOString().slice(0, 10);
      if (docDay < todayDay) {
        expiredPapers += 1;
      } else if (docDay < in14DaysDay) {
        expiringPapers += 1;
      }
    }
    const insuranceDocBusIds = [...latestInsuranceByBus.keys()];
    const expiredInsuranceDocBusIds: string[] = [];
    for (const [busId, validTill] of latestInsuranceByBus.entries()) {
      if (validTill.toISOString().slice(0, 10) < todayDay) {
        expiredInsuranceDocBusIds.push(busId);
      }
    }
    return {
      expiredPapers,
      expiringPapers,
      insuranceDocBusIds,
      expiredInsuranceDocBusIds,
    };
  }

  /**
   * "Your fare" of the paid bookings made since `from`, per India day and as a total from any
   * later instant. Worked out booking by booking with the settlement rule.
   */
  private async fareByDay(
    operatorId: Types.ObjectId,
    from: Date,
    now: Date,
  ): Promise<{ byDay: Map<string, number>; total: (since: Date) => number }> {
    const rows = await this.col('bookings')
      .find(
        { operatorId, status: { $in: [...SOLD_STATUSES] }, createdAt: { $gte: from, $lt: now } },
        { projection: { baseFarePaise: 1, discountPaise: 1, commissionPaise: 1, couponCode: 1, createdAt: 1 } },
      )
      .toArray();
    const bookings = rows as unknown as Array<FareBooking & { createdAt: Date }>;
    const funding = await couponFundingFor(this.connection, bookings);
    const refunded = await operatorRefundFareByBooking(this.connection, bookings.map((b) => b._id));
    const fareOf = bookings.map((b) => ({
      at: b.createdAt,
      paise: operatorFareOf(
        b,
        funding.byBooking.get(b._id.toHexString()) ?? funding.fallback,
        refunded.get(b._id.toHexString()) ?? 0,
      ),
    }));
    const byDay = new Map<string, number>();
    for (const f of fareOf) byDay.set(indiaDay(f.at), (byDay.get(indiaDay(f.at)) ?? 0) + f.paise);
    return {
      byDay,
      total: (since) => fareOf.filter((f) => f.at >= since).reduce((sum, f) => sum + f.paise, 0),
    };
  }

  async dashboard(operatorId: Types.ObjectId, now = new Date()): Promise<OperatorDashboardView> {
    const today = rangeOf('today', now);
    const week = rangeOf('7d', now);
    const fortnight = { ...rangeOf('30d', now), days: [] as string[] };
    const twoWeeksFrom = new Date(today.from.getTime() - 13 * 86_400_000);
    for (let i = 0; i < 14; i += 1)
      fortnight.days.push(indiaDay(new Date(twoWeeksFrom.getTime() + i * 86_400_000 + 1)));
    const sold = { operatorId, status: { $in: [...SOLD_STATUSES] } };
    const in48h = new Date(now.getTime() + 48 * 3_600_000);
    const in7d = new Date(now.getTime() + 7 * 86_400_000);

    const [
      bookingsToday,
      fares,
      occ7d,
      upcomingTrips,
      activeBuses,
      running,
      unassigned,
      paperAttention,
      reportsWaiting,
      lowRatingsPending,
      refundsOpen,
      ratingAgg,
      forgotten,
    ] = await Promise.all([
      this.col('bookings').countDocuments({ ...sold, createdAt: { $gte: today.from, $lt: now } }),
      this.fareByDay(operatorId, twoWeeksFrom, now),
      this.col('trips')
        .aggregate<{ booked: number; total: number }>([
          {
            $match: {
              operatorId,
              departureAt: { $gte: week.from, $lt: now },
              status: { $ne: 'CANCELLED' },
              'seatCounts.total': { $gt: 0 },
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
        .toArray(),
      this.col('trips').countDocuments({
        operatorId,
        status: 'SCHEDULED',
        departureAt: { $gte: now, $lt: in7d },
      }),
      this.col('buses').countDocuments({ operatorId, status: 'ACTIVE', ...notDeleted }),
      this.col('trips')
        .find(
          { operatorId, status: { $in: [...RUNNING_TRIP_STATUSES] } },
          { projection: { _id: 1, driverId: 1 } },
        )
        .toArray(),
      this.col('trips').countDocuments({
        operatorId,
        status: 'SCHEDULED',
        departureAt: { $gte: now, $lt: in48h },
        $or: [{ driverId: null }, { driverId: { $exists: false } }],
      }),
      this.busPaperAttention(operatorId, now),
      this.col('driverReports').countDocuments({ operatorId, status: 'SUBMITTED' }),
      this.col('booking_ratings').countDocuments({
        operatorId,
        stars: { $lte: 3 },
        followUpStatus: 'PENDING',
      }),
      this.col('refunds').countDocuments({
        operatorId,
        status: { $in: ['INITIATED', 'PROCESSING'] },
      }),
      this.col('booking_ratings')
        .aggregate<{ avg: number; count: number }>([
          { $match: { operatorId } },
          { $group: { _id: null, avg: { $avg: '$stars' }, count: { $sum: 1 } } },
        ])
        .toArray(),
      this.col('trips').countDocuments({ operatorId, ...forgottenTrips(now) }),
    ]);
    const liveNow = running.length
      ? await this.col('live_tracking').countDocuments({
          tripId: { $in: running.map((t) => t._id) },
          recordedAt: { $gte: new Date(now.getTime() - STALE_AFTER_SECONDS * 1000) },
        })
      : 0;
    const driversOnDuty = new Set(
      running.map((t) => (t.driverId ? String(t.driverId) : '')).filter(Boolean),
    ).size;
    const occ = occ7d[0];
    const ratingStat = ratingAgg[0];
    const ratingAvg = ratingStat && ratingStat.count > 0 ? Math.round(ratingStat.avg * 10) / 10 : null;
    const ratingCount = ratingStat?.count ?? 0;

    const cards: OperatorCard[] = [
      {
        key: 'bookingsToday',
        label: 'Bookings today',
        value: bookingsToday,
        unit: 'count',
        note: 'Paid bookings made today',
        goTo: '/bookings',
      },
      {
        key: 'earnings7d',
        label: 'Your fare, 7 days',
        value: fares.total(week.from),
        unit: 'paise',
        note: 'Bookings made in the last 7 days: your fare after Abra commission and refunds you pay. Paid in settlements (Earnings).',
        goTo: '/earnings',
      },
      {
        key: 'occupancy',
        label: 'Average occupancy',
        value: occ && occ.total > 0 ? Math.round((occ.booked / occ.total) * 100) : 0,
        unit: 'percent',
        note: 'Trips that left in the last 7 days',
        goTo: '/trips',
      },
      {
        key: 'upcomingTrips',
        label: 'Upcoming trips',
        value: upcomingTrips,
        unit: 'count',
        note: 'Open for booking in the next 7 days',
        goTo: '/trips',
      },
      {
        key: 'activeBuses',
        label: 'Active buses',
        value: activeBuses,
        unit: 'count',
        note: 'Buses ready to run',
        goTo: '/buses',
      },
      {
        key: 'liveNow',
        label: 'Buses live now',
        value: liveNow,
        unit: 'count',
        note: 'Sent a position in the last 5 minutes',
        goTo: '/live-tracking',
      },
      {
        key: 'driversOnDuty',
        label: 'Captains on duty',
        value: driversOnDuty,
        unit: 'count',
        note: 'Driving a trip that is running',
        goTo: '/crew',
      },
      {
        key: 'rating',
        label: 'Customer rating',
        value: ratingAvg,
        unit: 'count',
        note:
          ratingAvg != null
            ? `${ratingAvg} / 5 from ${ratingCount} ${ratingCount === 1 ? 'review' : 'reviews'}`
            : 'No customer reviews yet',
        goTo: '/ratings',
      },
    ];
    const attention = [
      {
        key: 'noDriver',
        title: 'Trips in the next 48 hours without a captain',
        count: unassigned,
        goTo: '/trips',
      },
      {
        key: 'forgotten',
        title: 'Old trips never started or ended, so not in your payouts',
        count: forgotten,
        goTo: '/trips?dashboardCard=forgotten',
      },
      {
        key: 'expiredPapers',
        title: 'Expired bus documents',
        count: paperAttention.expiredPapers,
        goTo: '/buses',
      },
      {
        key: 'papers',
        title: 'Bus documents expiring in 14 days',
        count: paperAttention.expiringPapers,
        goTo: '/buses',
      },
      {
        key: 'reports',
        title: 'Captain reports waiting for your review',
        count: reportsWaiting,
        goTo: '/driver-reports',
      },
      {
        key: 'lowRatings',
        title: '1-3 star ratings needing follow-up',
        count: lowRatingsPending,
        goTo: '/ratings?maxStars=3&followUpStatus=PENDING',
      },
      {
        key: 'refunds',
        title: 'Refunds being processed by Abra',
        count: refundsOpen,
        goTo: '/bookings',
        info: true,
      },
    ];

    const [byDay, status, routes] = await Promise.all([
      this.col('bookings')
        .aggregate<{ _id: string; bookings: number }>([
          { $match: { ...sold, createdAt: { $gte: twoWeeksFrom, $lt: now } } },
          {
            $group: {
              _id: { $dateToString: { date: '$createdAt', format: '%Y-%m-%d', timezone: TZ } },
              bookings: { $sum: 1 },
            },
          },
        ])
        .toArray(),
      bucketTotals(this.connection, { operatorId, createdAt: { $gte: week.from, $lt: now } }, now),
      this.col('trips')
        .aggregate<{ _id: string; booked: number; total: number; trips: number }>([
          {
            $match: {
              operatorId,
              departureAt: { $gte: week.from, $lt: now },
              status: { $ne: 'CANCELLED' },
              'seatCounts.total': { $gt: 0 },
            },
          },
          {
            $group: {
              _id: '$route',
              booked: { $sum: '$seatCounts.booked' },
              total: { $sum: '$seatCounts.total' },
              trips: { $sum: 1 },
            },
          },
          { $sort: { trips: -1 } },
          { $limit: 10 },
        ])
        .toArray(),
    ]);
    const day = new Map(byDay.map((d) => [d._id, d]));
    return {
      cards,
      attention,
      insuranceDocBusIds: paperAttention.insuranceDocBusIds,
      expiredInsuranceDocBusIds: paperAttention.expiredInsuranceDocBusIds,
      bookingsByDay: fortnight.days.map((d) => ({ day: d, bookings: day.get(d)?.bookings ?? 0 })),
      earningsByDay: fortnight.days.map((d) => ({
        day: d,
        earningsPaise: fares.byDay.get(d) ?? 0,
      })),
      bookingStatus: statusRows(status.counts),
      occupancyByRoute: routes.map((r) => ({
        route: r._id || 'Unknown route',
        trips: r.trips,
        occupancyPercent: r.total > 0 ? Math.round((r.booked / r.total) * 100) : 0,
      })),
    };
  }

  /**
   * The rows behind every card, chart and pop-up of the portal dashboard, for one period. Read-only
   * and always one operator (from the signed-in user). The portal applies the route, bus and seat
   * type filters to these rows and adds them up, so a card, its chart and its pop-up agree.
   */
  async rows(operatorId: Types.ObjectId, period: ResolvedPeriod, now = new Date()): Promise<DashboardRowsView> {
    const inPeriod = period.from ? { $gte: period.from, $lt: period.to } : { $lt: period.to };
    const bookingMatch = { operatorId, status: { $in: [...SOLD_STATUSES] }, createdAt: inPeriod };
    const in7d = new Date(now.getTime() + 7 * 86_400_000);

    const [bookingCount, periodTrips, upcomingTrips, buses, crew, running, ratings] = await Promise.all([
      this.col('bookings').countDocuments(bookingMatch),
      this.col('trips')
        .find(
          { operatorId, departureAt: inPeriod, status: { $ne: 'CANCELLED' }, 'seatCounts.total': { $gt: 0 } },
          { projection: TRIP_PROJECTION },
        )
        .sort({ departureAt: 1 })
        .toArray() as unknown as Promise<TripDoc[]>,
      this.col('trips')
        .find({ operatorId, status: 'SCHEDULED', departureAt: { $gte: now, $lt: in7d } }, { projection: TRIP_PROJECTION })
        .sort({ departureAt: 1 })
        .toArray() as unknown as Promise<TripDoc[]>,
      this.col('buses')
        .find({ operatorId, ...notDeleted }, { projection: { registrationNumber: 1, name: 1, status: 1 } })
        .sort({ registrationNumber: 1 })
        .toArray(),
      this.col('operator_crew')
        .find({ operatorId, role: 'DRIVER', isDeleted: { $ne: true } }, { projection: { name: 1, status: 1 } })
        .sort({ name: 1 })
        .toArray(),
      this.col('trips')
        .find({ operatorId, status: { $in: [...RUNNING_TRIP_STATUSES] } }, { projection: { _id: 1, busId: 1, driverId: 1 } })
        .toArray(),
      this.col('booking_ratings')
        .find({ operatorId, createdAt: inPeriod }, { projection: { tripId: 1, stars: 1, createdAt: 1 } })
        .sort({ createdAt: 1 })
        .toArray(),
    ]);

    const tooMany = bookingCount > DASHBOARD_MAX_BOOKINGS;
    const bookings = tooMany
      ? []
      : ((await this.col('bookings')
          .find(bookingMatch, {
            projection: {
              pnr: 1,
              tripId: 1,
              status: 1,
              'passengers.status': 1,
              createdAt: 1,
              baseFarePaise: 1,
              discountPaise: 1,
              commissionPaise: 1,
              couponCode: 1,
            },
          })
          .sort({ createdAt: 1 })
          .toArray()) as unknown as Array<
          FareBooking & {
            pnr?: string;
            tripId?: Types.ObjectId;
            status: string;
            passengers?: Array<{ status?: string }>;
            createdAt: Date;
          }
        >);

    // the trips of the bookings and ratings (a booking made now may be for a trip next month)
    const known = new Map<string, TripDoc>();
    for (const t of [...periodTrips, ...upcomingTrips]) known.set(t._id.toHexString(), t);
    const missing = [
      ...new Set(
        [...bookings.map((b) => b.tripId), ...ratings.map((r) => r.tripId as Types.ObjectId | undefined)]
          .filter((id): id is Types.ObjectId => !!id && !known.has(String(id)))
          .map(String),
      ),
    ].map((id) => new Types.ObjectId(id));
    if (missing.length) {
      const more = (await this.col('trips')
        .find({ _id: { $in: missing }, operatorId }, { projection: TRIP_PROJECTION })
        .toArray()) as unknown as TripDoc[];
      for (const t of more) known.set(t._id.toHexString(), t);
    }

    const [funding, refunded, over, abraRefunds] = await Promise.all([
      couponFundingFor(this.connection, bookings),
      operatorRefundFareByBooking(this.connection, bookings.map((b) => b._id)),
      overTrips(
        this.connection,
        [
          ...new Set(
            bookings.filter((b) => b.status === 'CONFIRMED' && b.tripId).map((b) => String(b.tripId)),
          ),
        ].map((id) => new Types.ObjectId(id)),
        now,
      ),
      bookings.length
        ? this.col('refunds')
            .aggregate<{ _id: Types.ObjectId; paise: number }>([
              { $match: { bookingId: { $in: bookings.map((b) => b._id) }, bearer: { $ne: 'OPERATOR' }, status: 'COMPLETED' } },
              { $group: { _id: '$bookingId', paise: { $sum: '$amountPaise' } } },
            ])
            .toArray()
        : Promise.resolve([] as Array<{ _id: Types.ObjectId; paise: number }>),
    ]);
    const abraRefunded = new Map(abraRefunds.map((r) => [String(r._id), r.paise ?? 0]));

    const bookingRows: DashboardBookingRow[] = bookings.map((b) => {
      const key = b._id.toHexString();
      const trip = b.tripId ? known.get(String(b.tripId)) : undefined;
      const tripRow = trip ? tripRowOf(trip) : null;
      const passengers = b.passengers ?? [];
      const bucket = bucketOf(
        b.status,
        passengers.map((p) => p.status),
        b.tripId ? over.has(String(b.tripId)) : true,
      );
      const money = bookingMoneyOf(
        { baseFarePaise: b.baseFarePaise ?? 0, discountPaise: b.discountPaise ?? 0, commissionPaise: b.commissionPaise ?? 0 },
        funding.byBooking.get(key) ?? funding.fallback,
        refunded.get(key) ?? 0,
      );
      return {
        id: key,
        pnr: b.pnr ?? '',
        bookedAt: b.createdAt.toISOString(),
        day: indiaDay(b.createdAt),
        tripId: b.tripId ? String(b.tripId) : '',
        tripCode: tripRow?.tripCode ?? '',
        routeId: tripRow?.routeId ?? '',
        route: tripRow?.route ?? 'Unknown route',
        busId: tripRow?.busId ?? '',
        busReg: tripRow?.busReg ?? '',
        seatType: tripRow?.seatType ?? 'Unknown',
        seats: passengers.length,
        cancelledSeats: passengers.filter((p) => p.status === 'CANCELLED').length,
        status: bucket,
        statusLabel: bucketLabel(bucket),
        ...money,
        refundedByAbraPaise: abraRefunded.get(key) ?? 0,
      };
    });

    const liveTrips = running.length
      ? await this.col('live_tracking').distinct('tripId', {
          tripId: { $in: running.map((t) => t._id) },
          recordedAt: { $gte: new Date(now.getTime() - STALE_AFTER_SECONDS * 1000) },
        })
      : [];
    const liveTripIds = new Set(liveTrips.map(String));
    const liveBusIds = new Set(
      running.filter((t) => liveTripIds.has(String(t._id)) && t.busId).map((t) => String(t.busId)),
    );
    const onDuty = new Set(running.map((t) => (t.driverId ? String(t.driverId) : '')).filter(Boolean));

    return {
      now: now.toISOString(),
      today: indiaDay(now),
      period: { key: period.key, fromDay: period.fromDay, toDay: period.toDay },
      tooMany,
      bookings: bookingRows,
      trips: periodTrips.map(tripRowOf),
      upcoming: upcomingTrips.map(tripRowOf),
      buses: buses.map((b) => ({
        id: String(b._id),
        reg: String(b.registrationNumber ?? ''),
        name: String(b.name ?? ''),
        status: String(b.status ?? ''),
        active: b.status === 'ACTIVE',
        liveNow: liveBusIds.has(String(b._id)),
      })),
      captains: crew.map((c) => ({
        id: String(c._id),
        name: String(c.name ?? ''),
        status: String(c.status ?? ''),
        onDuty: onDuty.has(String(c._id)),
      })),
      ratings: ratings.map((r) => {
        const trip = r.tripId ? known.get(String(r.tripId)) : undefined;
        return {
          id: String(r._id),
          day: indiaDay(r.createdAt as Date),
          tripId: r.tripId ? String(r.tripId) : '',
          tripCode: trip ? tripRowOf(trip).tripCode : '',
          routeId: trip?.routeId ? String(trip.routeId) : '',
          busId: trip?.busId ? String(trip.busId) : '',
          stars: Number(r.stars) || 0,
        };
      }),
    };
  }
}
