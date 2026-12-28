import { Injectable } from '@nestjs/common';
import { InjectConnection, InjectModel } from '@nestjs/mongoose';
import { type Connection, type HydratedDocument, type Model, Types } from 'mongoose';
import { type StoredDocument } from '../../database/scoped-repository.base';
import { ApiException } from '../../common/errors/api-exception';
import { type ClientRequestInfo } from '../../common/http/client-request-info';
import { escapeRegExp, skipOf } from '../../common/pipes/list-query';
import { type AuthenticatedUserActor } from '../../common/request-context/request-actor';
import { AuditedChangeRunner } from '../rbac/services/audited-change.service';
import { type DashboardScope, dashboardTrips } from '../reports/dashboard_scope';
import { indiaDay } from '../reports/report_ranges';
import { TRIP_MODEL, type Trip, type TripStatus } from './schemas/trip.schema';
import { tripCodeOf } from './trip_codes';
import { SEAT_INVENTORY_MODEL, type SeatInventoryItem } from './schemas/seat-inventory.schema';

export type StoredTripDoc = StoredDocument<Trip>;
export type TripHydratedDoc = HydratedDocument<Trip>;

export interface AdminTripKpis {
  tripsOnSale: number;
  seatsSold: number;
  seatsHeld: number;
  lowOccupancyCount: number;
  onSale: number;
  drafts: number;
  running: number;
  noDriver: number;
}

export interface AdminTripView {
  id: string;
  /** Short code shown on screens, e.g. TRP-1042. */
  code: string;
  operatorId: string;
  operatorName: string;
  routeId: string;
  route: string;
  routeRemoved: boolean;
  busId: string;
  bus: string;
  busName?: string;
  busType: string;
  travelDate: string;
  departureAt: string;
  arrivalAt: string;
  departureTime: string;
  startingFarePaise: number;
  status: TripStatus;
  totalSeats: number;
  availableSeats: number;
  bookedSeats: number;
  heldSeats: number;
  blockedSeats: number;
  occupancyPercent: number;
  driver?: string;
  conductor?: string;
  delayMinutes?: number;
  delayReason?: string;
  cancellationReason?: string;
  createdAt?: string;
}

export interface AdminTripQueryInput extends DashboardScope {
  operatorId?: string;
  status?: string;
  routeId?: string;
  busId?: string;
  when?: 'up' | 'today' | 'past' | 'all';
  travelDate?: string;
  from?: string;
  to?: string;
  search?: string;
  occupancy?: 'low' | 'high' | 'all';
  page?: number;
  pageSize?: number;
  sort?: string;
  dir?: number;
}

@Injectable()
export class TripsAdminManageService {
  constructor(
    @InjectModel(TRIP_MODEL) private readonly tripModel: Model<Trip>,
    @InjectModel(SEAT_INVENTORY_MODEL) private readonly seatModel: Model<SeatInventoryItem>,
    @InjectConnection() private readonly connection: Connection,
    private readonly auditedChanges: AuditedChangeRunner,
  ) {}

  private async toView(
    t: StoredTripDoc,
    opNameMap?: Map<string, string>,
    routeMap?: Map<string, string>,
  ): Promise<AdminTripView> {
    let operatorName = opNameMap?.get(t.operatorId.toString());
    if (!operatorName) {
      const op = await this.connection.collection('operators').findOne<{ companyName?: string; displayName?: string }>({
        _id: t.operatorId,
      });
      operatorName = op?.displayName ?? op?.companyName ?? 'Operator';
    }

    const routeIdStr = t.routeId.toString();
    let routeName = (t as unknown as { route?: string }).route ?? '';
    let routeRemoved = false;
    if (routeMap) {
      const liveName = routeMap.get(routeIdStr);
      if (liveName === undefined) {
        routeRemoved = true;
      } else if (!routeName) {
        routeName = liveName;
      }
    } else if (!routeName) {
      routeName = 'General Route';
    }

    const busReg = t.bus?.registrationNumber ?? 'Bus';
    const busName = t.bus?.name;
    const busType = t.bus?.busTypeName ?? t.bus?.busTypeKey ?? 'AC Sleeper';

    const [hh, mm] = t.departureTimeLocal
      ? t.departureTimeLocal.split(':')
      : [
          String(Math.floor(t.departureMinuteOfDay / 60)).padStart(2, '0'),
          String(t.departureMinuteOfDay % 60).padStart(2, '0'),
        ];
    const depTime = `${hh}:${mm}`;

    const total = t.seatCounts?.total ?? 40;
    const available = t.seatCounts?.available ?? total;
    const booked = t.seatCounts?.booked ?? 0;
    const held = t.seatCounts?.locked ?? 0;
    const blocked = t.seatCounts?.blocked ?? 0;
    const occupancyPercent = total > 0 ? Math.round((booked / total) * 100) : 0;

    return {
      id: t._id.toString(),
      code: tripCodeOf(t),
      operatorId: t.operatorId.toString(),
      operatorName,
      routeId: routeIdStr,
      route: routeRemoved ? '' : routeName,
      routeRemoved,
      busId: t.busId.toString(),
      bus: busReg,
      busName,
      busType,
      travelDate: t.travelDate,
      departureAt: t.departureAt.toISOString(),
      arrivalAt: t.arrivalAt.toISOString(),
      departureTime: depTime,
      startingFarePaise: t.startingFarePaise,
      status: t.status,
      totalSeats: total,
      availableSeats: available,
      bookedSeats: booked,
      heldSeats: held,
      blockedSeats: blocked,
      occupancyPercent,
      driver: t.driverName,
      conductor: t.conductorName,
      delayMinutes: t.delayMinutes,
      delayReason: t.delayReason,
      cancellationReason: t.cancellationReason,
      createdAt: t.createdAt ? t.createdAt.toISOString() : undefined,
    };
  }

  async list(
    actor: AuthenticatedUserActor,
    query: AdminTripQueryInput,
  ): Promise<{ items: AdminTripView[]; page: number; pageSize: number; total: number; kpis: AdminTripKpis }> {
    const filter: Record<string, unknown> = {};

    if (query.operatorId && Types.ObjectId.isValid(query.operatorId)) {
      filter.operatorId = new Types.ObjectId(query.operatorId);
    }

    if (query.status && query.status !== 'ALL') {
      const statuses = query.status
        .split(',')
        .map((s) => s.trim().toUpperCase())
        .filter(Boolean);
      if (statuses.length === 1) {
        filter.status = statuses[0];
      } else if (statuses.length > 1) {
        filter.status = { $in: statuses };
      }
    }

    if (query.routeId && Types.ObjectId.isValid(query.routeId)) {
      filter.routeId = new Types.ObjectId(query.routeId);
    }

    if (query.busId && Types.ObjectId.isValid(query.busId)) {
      filter.busId = new Types.ObjectId(query.busId);
    }

    const now = new Date();
    // travelDate is an India day, so "today" is India's date too
    const todayStr = indiaDay(now);

    // Opened from a dashboard card: exactly the trips that card counted
    if (query.dashboardCard) {
      const { status, ...card } = dashboardTrips(query, undefined, now);
      filter.$and = [card, ...(filter.status ? [] : [{ status }])];
    }

    if (query.when === 'up') {
      filter.departureAt = { $gte: now };
    } else if (query.when === 'today') {
      filter.travelDate = todayStr;
    } else if (query.when === 'past') {
      filter.departureAt = { $lt: now };
    }

    if (query.travelDate) {
      filter.travelDate = query.travelDate;
    } else if (!query.dashboardCard && (query.from || query.to)) {
      const range: Record<string, string> = {};
      if (query.from) range.$gte = query.from;
      if (query.to) range.$lte = query.to;
      filter.travelDate = range;
    }

    if (query.occupancy === 'low') {
      filter.$expr = {
        $and: [
          { $gt: [{ $ifNull: ['$seatCounts.total', 0] }, 0] },
          { $lt: [{ $divide: [{ $ifNull: ['$seatCounts.booked', 0] }, '$seatCounts.total'] }, 0.25] },
        ],
      };
    } else if (query.occupancy === 'high') {
      filter.$expr = {
        $and: [
          { $gt: [{ $ifNull: ['$seatCounts.total', 0] }, 0] },
          { $gt: [{ $divide: [{ $ifNull: ['$seatCounts.booked', 0] }, '$seatCounts.total'] }, 0.8] },
        ],
      };
    }

    if (query.search && query.search.trim().length > 0) {
      const s = query.search.trim();
      const rx = escapeRegExp(s);
      filter.$or = [
        { tripCode: { $regex: rx, $options: 'i' } },
        { route: { $regex: rx, $options: 'i' } },
        { 'bus.registrationNumber': { $regex: rx, $options: 'i' } },
        { 'bus.name': { $regex: rx, $options: 'i' } },
        { driverName: { $regex: rx, $options: 'i' } },
      ];
    }

    const page = Math.max(1, query.page ?? 1);
    const pageSize = Math.min(100, Math.max(1, query.pageSize ?? 50));
    const skip = skipOf({ page, pageSize });

    const useExplicitSort = query.sort === 'depart' || query.sort === 'departureAt';
    const sortDir = (query.dir ?? 1) === -1 ? -1 : 1;

    const tripsPromise = useExplicitSort
      ? this.tripModel
          .find(filter)
          .sort({ departureAt: sortDir })
          .skip(skip)
          .limit(pageSize)
          .lean<StoredTripDoc[]>()
          .exec()
      : this.tripModel
          .aggregate<StoredTripDoc>([
            { $match: filter },
            {
              $addFields: {
                _isPast: { $cond: [{ $lt: ['$departureAt', now] }, 1, 0] },
                _sortKey: {
                  $cond: [
                    { $lt: ['$departureAt', now] },
                    { $multiply: [{ $toLong: '$departureAt' }, -1] },
                    { $toLong: '$departureAt' },
                  ],
                },
              },
            },
            { $sort: { _isPast: 1, _sortKey: 1 } },
            { $skip: skip },
            { $limit: pageSize },
          ])
          .exec();

    const andFilter = (extra: Record<string, unknown>) =>
      Object.keys(filter).length === 0 ? extra : { $and: [filter, extra] };

    const [total, trips, upcomingTrips, onSale, drafts, running, noDriver] = await Promise.all([
      this.tripModel.countDocuments(filter).exec(),
      tripsPromise,
      this.tripModel
        .find(
          andFilter({
            status: { $in: ['SCHEDULED', 'BOARDING'] },
            departureAt: { $gte: now },
          }),
        )
        .lean<StoredTripDoc[]>()
        .exec(),
      this.tripModel
        .countDocuments(andFilter({ status: 'SCHEDULED', departureAt: { $gte: now } }))
        .exec(),
      this.tripModel
        .countDocuments(andFilter({ status: 'DRAFT', departureAt: { $gte: now } }))
        .exec(),
      this.tripModel
        .countDocuments(
          andFilter({ status: { $in: ['BOARDING', 'IN_TRANSIT', 'DEPARTED', 'DELAYED'] } }),
        )
        .exec(),
      this.tripModel
        .countDocuments(
          andFilter({
            departureAt: { $gte: now },
            status: { $ne: 'CANCELLED' },
            $or: [{ driverName: null }, { driverName: { $exists: false } }, { driverName: '' }],
          }),
        )
        .exec(),
    ]);

    // Gather operator and route names in bulk
    const opIds = [...new Set(trips.map((t) => t.operatorId))];
    const routeIds = [...new Set(trips.map((t) => t.routeId))];
    const [ops, routes] = await Promise.all([
      opIds.length
        ? this.connection
            .collection('operators')
            .find<{ _id: Types.ObjectId; companyName?: string; displayName?: string }>({
              _id: { $in: opIds },
            })
            .toArray()
        : Promise.resolve([]),
      routeIds.length
        ? this.connection
            .collection('routes')
            .find<{ _id: Types.ObjectId; name?: string }>({
              _id: { $in: routeIds },
            })
            .toArray()
        : Promise.resolve([]),
    ]);
    const opNameMap = new Map(ops.map((o) => [o._id.toString(), o.displayName ?? o.companyName ?? 'Operator']));
    const routeMap = new Map(routes.map((r) => [r._id.toString(), r.name ?? 'Route']));

    const items = await Promise.all(trips.map((t) => this.toView(t, opNameMap, routeMap)));

    // Calculate inventory KPIs
    const twoDaysMs = 2 * 24 * 60 * 60 * 1000;
    let seatsSold = 0;
    let seatsHeld = 0;
    let lowOccupancyCount = 0;

    for (const t of upcomingTrips) {
      const booked = t.seatCounts?.booked ?? 0;
      const locked = t.seatCounts?.locked ?? 0;
      const tot = t.seatCounts?.total ?? 40;
      seatsSold += booked;
      seatsHeld += locked;

      const dep = new Date(t.departureAt);
      if (dep.getTime() - now.getTime() < twoDaysMs && dep.getTime() > now.getTime()) {
        if (tot > 0 && booked / tot < 0.25) {
          lowOccupancyCount++;
        }
      }
    }

    return {
      items,
      page,
      pageSize,
      total,
      kpis: {
        tripsOnSale: upcomingTrips.length,
        seatsSold,
        seatsHeld,
        lowOccupancyCount,
        onSale,
        drafts,
        running,
        noDriver,
      },
    };
  }

  async get(actor: AuthenticatedUserActor, id: string): Promise<AdminTripView> {
    if (!Types.ObjectId.isValid(id)) {
      throw new ApiException('VALIDATION_FAILED', 'Invalid trip ID');
    }

    const trip = await this.tripModel.findOne({ _id: new Types.ObjectId(id) }).lean<StoredTripDoc>().exec();
    if (!trip) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Trip not found');
    }

    return this.toView(trip);
  }

  async listSeats(actor: AuthenticatedUserActor, tripId: string): Promise<SeatInventoryItem[]> {
    if (!Types.ObjectId.isValid(tripId)) {
      throw new ApiException('VALIDATION_FAILED', 'Invalid trip ID');
    }
    return this.seatModel.find({ tripId: new Types.ObjectId(tripId) }).lean<SeatInventoryItem[]>().exec();
  }

  async blockSeats(
    actor: AuthenticatedUserActor,
    tripId: string,
    seatNumbers: string[],
    reason: string,
    info: ClientRequestInfo,
  ): Promise<{ blockedCount: number }> {
    if (!Types.ObjectId.isValid(tripId)) {
      throw new ApiException('VALIDATION_FAILED', 'Invalid trip ID');
    }
    if (!seatNumbers || seatNumbers.length === 0) {
      throw new ApiException('VALIDATION_FAILED', 'Pick at least one seat');
    }

    const trip = await this.tripModel.findOne({ _id: new Types.ObjectId(tripId) }).exec();
    if (!trip) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Trip not found');
    }

    await this.auditedChanges.run<TripHydratedDoc>({
      actor,
      client: info,
      action: 'seat.blocked',
      entityType: 'seat_inventory',
      before: { tripId: trip._id.toHexString(), seatNumbers },
      reason,
      apply: async (session) => {
        await this.seatModel.updateMany(
          {
            tripId: trip._id,
            seatNumber: { $in: seatNumbers },
            status: 'AVAILABLE',
          },
          {
            $set: {
              status: 'BLOCKED',
              blockReason: reason,
              blockedBy: { userId: new Types.ObjectId(actor.userId), userType: actor.userType },
              blockedAt: new Date(),
            },
          },
          { session },
        );

        const rows = await this.seatModel
          .find({ tripId: trip._id })
          .select({ status: 1, lock: 1 })
          .session(session)
          .lean()
          .exec();
        const now = new Date();
        const counts = { total: rows.length, available: 0, locked: 0, booked: 0, blocked: 0 };
        for (const row of rows) {
          if (row.status === 'BOOKED') counts.booked++;
          else if (row.status === 'BLOCKED') counts.blocked++;
          else if (row.status === 'LOCKED' && (row as any).lock && (row as any).lock.expiresAt > now) counts.locked++;
          else counts.available++;
        }
        trip.seatCounts = counts;
        await trip.save({ session });
        return trip;
      },
      describe: (record) => ({ tripId: record._id.toHexString(), blockedSeats: record.seatCounts.blocked }),
      operatorIdOf: (record) => record.operatorId,
    });

    return { blockedCount: seatNumbers.length };
  }

  async unblockSeats(
    actor: AuthenticatedUserActor,
    tripId: string,
    seatNumbers: string[],
    info: ClientRequestInfo,
  ): Promise<{ unblockedCount: number }> {
    if (!Types.ObjectId.isValid(tripId)) {
      throw new ApiException('VALIDATION_FAILED', 'Invalid trip ID');
    }
    if (!seatNumbers || seatNumbers.length === 0) {
      throw new ApiException('VALIDATION_FAILED', 'Pick at least one seat');
    }

    const trip = await this.tripModel.findOne({ _id: new Types.ObjectId(tripId) }).exec();
    if (!trip) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Trip not found');
    }

    await this.auditedChanges.run<TripHydratedDoc>({
      actor,
      client: info,
      action: 'seat.unblocked',
      entityType: 'seat_inventory',
      before: { tripId: trip._id.toHexString(), seatNumbers },
      apply: async (session) => {
        await this.seatModel.updateMany(
          {
            tripId: trip._id,
            seatNumber: { $in: seatNumbers },
            status: 'BLOCKED',
          },
          {
            $set: { status: 'AVAILABLE' },
            $unset: { blockReason: '', blockedBy: '', blockedAt: '' },
          },
          { session },
        );

        const rows = await this.seatModel
          .find({ tripId: trip._id })
          .select({ status: 1, lock: 1 })
          .session(session)
          .lean()
          .exec();
        const now = new Date();
        const counts = { total: rows.length, available: 0, locked: 0, booked: 0, blocked: 0 };
        for (const row of rows) {
          if (row.status === 'BOOKED') counts.booked++;
          else if (row.status === 'BLOCKED') counts.blocked++;
          else if (row.status === 'LOCKED' && (row as any).lock && (row as any).lock.expiresAt > now) counts.locked++;
          else counts.available++;
        }
        trip.seatCounts = counts;
        await trip.save({ session });
        return trip;
      },
      describe: (record) => ({ tripId: record._id.toHexString(), blockedSeats: record.seatCounts.blocked }),
      operatorIdOf: (record) => record.operatorId,
    });

    return { unblockedCount: seatNumbers.length };
  }

  async releaseExpiredHolds(_actor: AuthenticatedUserActor, _info: ClientRequestInfo): Promise<{ releasedCount: number }> {
    const now = new Date();
    await this.seatModel.updateMany(
      { status: 'LOCKED', 'lock.expiresAt': { $lte: now } },
      { $set: { status: 'AVAILABLE' }, $unset: { lock: '' } },
    );
    const trips = await this.tripModel.find({ 'seatCounts.locked': { $gt: 0 } }).exec();
    let count = 0;
    for (const t of trips) {
      const rows = await this.seatModel
        .find({ tripId: t._id })
        .select({ status: 1, lock: 1 })
        .lean()
        .exec();
      if (rows.length > 0) {
        const counts = { total: rows.length, available: 0, locked: 0, booked: 0, blocked: 0 };
        for (const row of rows) {
          if (row.status === 'BOOKED') counts.booked++;
          else if (row.status === 'BLOCKED') counts.blocked++;
          else if (row.status === 'LOCKED' && (row as any).lock && (row as any).lock.expiresAt > now) counts.locked++;
          else counts.available++;
        }
        const held = t.seatCounts.locked - counts.locked;
        if (held > 0) count += held;
        t.seatCounts = counts;
        await t.save();
      } else {
        const held = t.seatCounts.locked;
        if (held > 0) {
          t.seatCounts.locked = 0;
          t.seatCounts.available += held;
          await t.save();
          count += held;
        }
      }
    }
    return { releasedCount: count };
  }
}
