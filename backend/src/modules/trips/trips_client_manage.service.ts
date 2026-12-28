import { indiaInstant } from './services/trip-plan';
import { Injectable, Optional } from '@nestjs/common';
import { InjectConnection, InjectModel } from '@nestjs/mongoose';
import {
  type ClientSession,
  type Connection,
  type HydratedDocument,
  type Model,
  Types,
} from 'mongoose';
import { type StoredDocument } from '../../database/scoped-repository.base';
import { ApiException } from '../../common/errors/api-exception';
import { formatIndiaDayTime } from '../../common/format/india-time';
import { type ClientRequestInfo } from '../../common/http/client-request-info';
import { escapeRegExp, skipOf } from '../../common/pipes/list-query';
import { type AuthenticatedUserActor } from '../../common/request-context/request-actor';
import { AuditedChangeRunner } from '../rbac/services/audited-change.service';
import { type DashboardScope, dashboardTrips } from '../reports/dashboard_scope';
import { indiaDay } from '../reports/report_ranges';
import { ProofFilesService } from '../files/files_core.service';
import { OutboxService } from '../../events/outbox.service';
import {
  recordBusChangedMessages,
  recordTripEvent,
  recordTripPeopleEvent,
} from '../partner-webhooks/trip_webhook_events';
import { busChangeProblem, type HeldSeat, type LayoutSeat } from './bus_change';
import { TRIP_MODEL, type Trip, type TripPoint, type TripStatus } from './schemas/trip.schema';
import { SEAT_INVENTORY_MODEL, type SeatInventoryItem } from './schemas/seat-inventory.schema';
import { layoutPlaces, type SeatLayoutPlace } from '../inventory/seat_locks_customer.service';
import { assertBusDocumentsValid } from './bus_document_check';
import { allocateTripCodes, tripCodeOf } from './trip_codes';
import { insertTripSeats, layoutSeatsOf } from './trip_seat_inventory';
import {
  busSnapshotOf,
  crewFieldsFor,
  defaultCrewOf,
  healRouteCities,
  requireBusType,
  routePointsOf,
} from './trip_snapshots';

export type StoredTripDoc = StoredDocument<Trip>;
export type TripHydratedDoc = HydratedDocument<Trip>;

/** Seat row returned to the operator portal, with optional placement from the bus's seat layout. */
export type ClientSeatInventoryView = SeatInventoryItem & {
  layout?: SeatLayoutPlace & { columns: number; aisleColumns: number[] };
};

/**
 * One seat of a trip that has no seat inventory yet (a draft): the bus's seat layout shown as a
 * read-only preview, every seat AVAILABLE. Nothing is stored.
 */
export interface ClientSeatPreviewView {
  seatNumber: string;
  deck: 'LOWER' | 'UPPER';
  seatType: string;
  status: 'AVAILABLE';
  preview: true;
  layout?: SeatLayoutPlace & { columns: number; aisleColumns: number[] };
}

/** The bus's seat layout as stored in `seat_layouts` (only what the portal and manifest need). */
interface TripSeatLayoutDoc {
  decks?: number;
  map?: string[];
  upperDeckMap?: string[];
  seats?: Array<{
    seatNumber: string;
    deck?: number;
    row: number;
    col: number;
    type?: string;
    isLadies?: boolean;
  }>;
}

export interface ClientTripKpis {
  onSale: number;
  drafts: number;
  running: number;
  noDriver: number;
}

export interface ClientTripView {
  id: string;
  /** Short code shown on screens, e.g. TRP-1042. The id is only for the app to call the server. */
  code: string;
  operatorId: string;
  routeId: string;
  route: string;
  busId: string;
  bus: string;
  busName?: string;
  busType: string;
  travelDate: string;
  departureAt: string;
  arrivalAt: string;
  departureTime: string;
  startingFarePaise: number;
  seatLayoutVersionId?: string;
  fareRuleSetVersionId?: string;
  status: TripStatus;
  totalSeats: number;
  availableSeats: number;
  bookedSeats: number;
  heldSeats: number;
  blockedSeats: number;
  driver?: string;
  conductor?: string;
  delayMinutes?: number;
  delayReason?: string;
  cancellationReason?: string;
  boardingPoints?: TripPoint[];
  droppingPoints?: TripPoint[];
  createdAt?: string;
  updatedAt?: string;
}

export interface CreateClientTripInput {
  routeId: string;
  busId: string;
  travelDate: string; // YYYY-MM-DD
  departureTime: string; // HH:mm
  startingFarePaise: number;
  publish?: boolean;
  driverId?: string;
  conductorId?: string;
}

export interface UpdateClientTripInput {
  travelDate?: string;
  departureTime?: string;
  startingFarePaise?: number;
  busId?: string;
  routeId?: string;
}

export interface ClientTripQueryInput extends DashboardScope {
  status?: string;
  when?: 'up' | 'today' | 'past' | 'all';
  routeId?: string;
  busId?: string;
  travelDate?: string;
  search?: string;
  page?: number;
  pageSize?: number;
  sort?: string;
  dir?: number;
}

export interface TripManifestView {
  trip: {
    id: string;
    code: string;
    route: string;
    departureAt: string;
    bus?: string;
    busType?: string;
    driver?: string;
  };
  totalSeats?: number;
  /** Every seat of the trip's layout (or its seat inventory), in seat order: the manifest lists them all. */
  seats?: string[];
  passengers: Array<{
    seat: string;
    name: string;
    age: number;
    gender: string;
    pnr: string;
    mobile: string;
    boardingPoint: string;
    droppingPoint: string;
    /** CHECKED_IN, NO_SHOW or NOT_YET. */
    checkIn: string;
  }>;
  message: string;
}

@Injectable()
export class TripsClientManageService {
  constructor(
    @InjectModel(TRIP_MODEL) private readonly tripModel: Model<Trip>,
    @InjectModel(SEAT_INVENTORY_MODEL) private readonly seatModel: Model<SeatInventoryItem>,
    @InjectConnection() private readonly connection: Connection,
    private readonly auditedChanges: AuditedChangeRunner,
    private readonly proofFiles: ProofFilesService,
    /** Trip events (cancelled, delayed) go on the outbox in the transaction of the change. */
    @Optional() private readonly outbox?: OutboxService,
  ) {}

  private toView(t: StoredTripDoc): ClientTripView {
    const busReg = t.bus?.registrationNumber ?? 'Bus';
    const busType = t.bus?.busTypeName ?? t.bus?.busTypeKey ?? 'AC Sleeper';
    const busName = t.bus?.name;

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

    return {
      id: t._id.toString(),
      code: tripCodeOf(t),
      operatorId: t.operatorId.toString(),
      routeId: t.routeId.toString(),
      route: (t as unknown as { route?: string }).route ?? 'General Route',
      busId: t.busId.toString(),
      bus: busReg,
      busName,
      busType,
      travelDate: t.travelDate,
      departureAt: t.departureAt.toISOString(),
      arrivalAt: t.arrivalAt.toISOString(),
      departureTime: depTime,
      startingFarePaise: t.startingFarePaise,
      seatLayoutVersionId: t.seatLayoutVersionId ? t.seatLayoutVersionId.toString() : undefined,
      fareRuleSetVersionId: t.fareRuleSetVersionId ? t.fareRuleSetVersionId.toString() : undefined,
      status: t.status,
      totalSeats: total,
      availableSeats: available,
      bookedSeats: booked,
      heldSeats: held,
      blockedSeats: blocked,
      driver: t.driverName,
      conductor: t.conductorName,
      delayMinutes: t.delayMinutes,
      delayReason: t.delayReason,
      cancellationReason: t.cancellationReason,
      boardingPoints: t.boardingPoints,
      droppingPoints: t.droppingPoints,
      createdAt: t.createdAt ? t.createdAt.toISOString() : undefined,
      updatedAt: t.updatedAt ? t.updatedAt.toISOString() : undefined,
    };
  }

  async list(
    actor: AuthenticatedUserActor,
    query: ClientTripQueryInput,
  ): Promise<{
    items: ClientTripView[];
    page: number;
    pageSize: number;
    total: number;
    kpis: ClientTripKpis;
  }> {
    if (!actor.operatorId) {
      throw new ApiException('PERMISSION_DENIED', 'Operator ID required');
    }
    const operatorId = new Types.ObjectId(actor.operatorId);
    const filter: Record<string, unknown> = {
      operatorId,
    };

    if (query.status && query.status !== 'ALL') {
      filter.status = query.status.toUpperCase();
    }

    const now = new Date();
    // travelDate is an India day, so "today" is India's date too
    const todayStr = indiaDay(now);

    // Opened from a dashboard card: exactly the trips that card counted
    if (query.dashboardCard) {
      const { status, ...card } = dashboardTrips(query, operatorId, now);
      filter.$and = [card, ...(filter.status ? [] : [{ status }])];
    }

    if (query.when === 'up') {
      filter.departureAt = { $gt: now };
    } else if (query.when === 'today') {
      filter.travelDate = todayStr;
    } else if (query.when === 'past') {
      filter.departureAt = { $lt: now };
    }

    if (query.travelDate) {
      filter.travelDate = query.travelDate;
    }

    if (query.routeId && Types.ObjectId.isValid(query.routeId)) {
      filter.routeId = new Types.ObjectId(query.routeId);
    }

    if (query.busId && Types.ObjectId.isValid(query.busId)) {
      filter.busId = new Types.ObjectId(query.busId);
    }

    if (query.search && query.search.trim().length > 0) {
      const s = query.search.trim();
      filter.$or = [
        { tripCode: { $regex: escapeRegExp(s), $options: 'i' } },
        { route: { $regex: s, $options: 'i' } },
        { 'bus.registrationNumber': { $regex: s, $options: 'i' } },
        { 'bus.name': { $regex: s, $options: 'i' } },
        { driverName: { $regex: s, $options: 'i' } },
      ];
    }

    const page = Math.max(1, query.page ?? 1);
    const pageSize = Math.min(100, Math.max(1, query.pageSize ?? 50));
    const skip = skipOf({ page, pageSize });

    const sortField = query.sort === 'depart' ? 'departureAt' : 'departureAt';
    const sortDir = (query.dir ?? 1) === -1 ? -1 : 1;

    const [total, trips, onSale, drafts, running, noDriver] = await Promise.all([
      this.tripModel.countDocuments(filter).exec(),
      this.tripModel
        .find(filter)
        .sort({ [sortField]: sortDir })
        .skip(skip)
        .limit(pageSize)
        .lean<StoredTripDoc[]>()
        .exec(),
      this.tripModel.countDocuments({
        operatorId,
        departureAt: { $gt: now },
        status: 'SCHEDULED',
      }),
      this.tripModel.countDocuments({ operatorId, status: 'DRAFT' }),
      this.tripModel.countDocuments({
        operatorId,
        status: { $in: ['BOARDING', 'IN_TRANSIT', 'DEPARTED', 'DELAYED'] },
      }),
      this.tripModel.countDocuments({
        operatorId,
        departureAt: { $gt: now },
        status: { $ne: 'CANCELLED' },
        $or: [{ driverName: null }, { driverName: { $exists: false } }, { driverName: '' }],
      }),
    ]);

    const items = trips.map((t) => this.toView(t));
    return {
      items,
      page,
      pageSize,
      total,
      kpis: { onSale, drafts, running, noDriver },
    };
  }

  async get(actor: AuthenticatedUserActor, id: string): Promise<ClientTripView> {
    if (!Types.ObjectId.isValid(id)) {
      throw new ApiException('VALIDATION_FAILED', 'Invalid trip ID');
    }
    if (!actor.operatorId) {
      throw new ApiException('PERMISSION_DENIED', 'Operator ID required');
    }

    const trip = await this.tripModel
      .findOne({
        _id: new Types.ObjectId(id),
        operatorId: new Types.ObjectId(actor.operatorId),
      })
      .lean<StoredTripDoc>()
      .exec();

    if (!trip) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Trip not found');
    }

    return this.toView(trip);
  }

  async create(
    actor: AuthenticatedUserActor,
    input: CreateClientTripInput,
    info: ClientRequestInfo,
  ): Promise<ClientTripView> {
    if (!actor.operatorId) {
      throw new ApiException('PERMISSION_DENIED', 'Operator ID required');
    }
    if (!Types.ObjectId.isValid(input.routeId) || !Types.ObjectId.isValid(input.busId)) {
      throw new ApiException('VALIDATION_FAILED', 'Invalid route or bus ID');
    }

    const operatorId = new Types.ObjectId(actor.operatorId);
    const routeId = new Types.ObjectId(input.routeId);
    const busId = new Types.ObjectId(input.busId);

    const [operator, route, bus] = await Promise.all([
      this.connection.collection('operators').findOne<{ _id: Types.ObjectId; status: string }>({
        _id: operatorId,
        isDeleted: { $ne: true },
      }),
      this.connection.collection('routes').findOne<{
        _id: Types.ObjectId;
        name: string;
        from?: string;
        to?: string;
        hours?: number;
        originCityId?: Types.ObjectId;
        destinationCityId?: Types.ObjectId;
        stops?: unknown[];
      }>({ _id: routeId, isDeleted: { $ne: true } }),
      this.connection.collection('buses').findOne<{
        _id: Types.ObjectId;
        registrationNumber: string;
        name: string;
        busTypeId: Types.ObjectId;
        amenities?: string[];
        seatCapacity?: number;
        activeSeatLayoutVersionId?: Types.ObjectId;
        defaultDriverId?: Types.ObjectId;
        defaultConductorId?: Types.ObjectId;
        status: string;
      }>({ _id: busId, operatorId, isDeleted: { $ne: true } }),
    ]);

    if (!operator) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Operator not found');
    }
    if (!route) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Route not found');
    }
    if (!bus) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Bus not found');
    }

    // Check conflict: bus cannot have two non-cancelled trips on the same date
    const existing = await this.tripModel.findOne({
      busId,
      travelDate: input.travelDate,
      status: { $ne: 'CANCELLED' },
    });
    if (existing) {
      throw new ApiException('VALIDATION_FAILED', 'This bus already has a trip on this date');
    }

    const [hhStr, mmStr] = input.departureTime.split(':');
    const hh = parseInt(hhStr ?? '21', 10);
    const mm = parseInt(mmStr ?? '30', 10);
    const depMinute = hh * 60 + mm;

    // The operator types the time in India; stored as that instant, whatever the server's zone
    const depDate = indiaInstant(
      input.travelDate,
      `${String(hh).padStart(2, '0')}:${String(mm).padStart(2, '0')}`,
    );
    this.requireFuture(depDate);
    const durationHours = route.hours ?? 8;
    const arrDate = new Date(depDate.getTime() + durationHours * 3600000);

    const busReg = bus.registrationNumber ?? bus.name ?? 'Bus';
    const seatCap = bus.seatCapacity ?? 40;
    // What the trip says about the bus comes from the bus's real bus type
    const busType = await requireBusType(this.connection, {
      busTypeId: bus.busTypeId,
      registrationNumber: busReg,
    });
    // Real cities and boarding and dropping points of the route (a route with made-up ids is repaired)
    const routeCities = await healRouteCities(this.connection, route);
    const points = await routePointsOf(this.connection, routeCities.stops, depDate);

    let driverName: string | undefined;
    if (input.driverId && Types.ObjectId.isValid(input.driverId)) {
      const driverDoc = await this.connection.collection('operator_crew').findOne<{
        name: string;
        status: string;
        licenseExpiryDate?: Date;
      }>({
        _id: new Types.ObjectId(input.driverId),
        operatorId,
        isDeleted: { $ne: true },
      });
      if (driverDoc && driverDoc.status === 'ACTIVE') {
        if (driverDoc.licenseExpiryDate && new Date(driverDoc.licenseExpiryDate) < depDate) {
          throw new ApiException('VALIDATION_FAILED', 'Driving licence has expired');
        }
        driverName = driverDoc.name;
      }
    }

    const usualCrew = await defaultCrewOf(this.connection, bus);
    const initialStatus: TripStatus = input.publish ? 'SCHEDULED' : 'DRAFT';

    if (input.publish) {
      if (operator.status !== 'ACTIVE') {
        throw new ApiException('VALIDATION_FAILED', 'Operator KYC is not approved');
      }
      if (bus.status !== 'ACTIVE') {
        throw new ApiException('VALIDATION_FAILED', 'Bus KYC is not approved');
      }
      if (!bus.activeSeatLayoutVersionId) {
        throw new ApiException('VALIDATION_FAILED', 'Bus has no active seat layout');
      }
      await assertBusDocumentsValid(this.connection, bus, depDate);
    }

    const [tripCode] = await allocateTripCodes(this.connection, 1);
    const created = await this.auditedChanges.run<TripHydratedDoc>({
      actor,
      client: info,
      action: input.publish ? 'trip.published' : 'catalogue.created',
      entityType: 'trip',
      before: {},
      apply: async (session) => {
        const docs = await this.tripModel.create(
          [
            {
              tripCode,
              operatorId,
              routeId,
              route: route.name,
              busId,
              travelDate: input.travelDate,
              timezone: 'Asia/Kolkata',
              departureAt: depDate,
              arrivalAt: arrDate,
              departureMinuteOfDay: depMinute,
              durationMinutes: durationHours * 60,
              originCityId: routeCities.originCityId,
              destinationCityId: routeCities.destinationCityId,
              stopCityIds: [
                ...new Map(
                  points.stopCityIds
                    .filter(
                      (id) =>
                        !id.equals(routeCities.originCityId) &&
                        !id.equals(routeCities.destinationCityId),
                    )
                    .map((id) => [id.toHexString(), id] as const),
                ).values(),
              ],
              boardingPoints: points.boardingPoints,
              droppingPoints: points.droppingPoints,
              bus: busSnapshotOf(bus, busType),
              startingFarePaise: input.startingFarePaise,
              currency: 'INR',
              seatLayoutVersionId: bus.activeSeatLayoutVersionId,
              status: initialStatus,
              publishedAt: input.publish ? new Date() : undefined,
              departureTimeLocal: input.departureTime,
              // The bus's usual crew start the trip unless the owner chose someone for this trip
              ...(input.driverId ? {} : crewFieldsFor(usualCrew, depDate)),
              ...(input.driverId
                ? { driverId: new Types.ObjectId(input.driverId), driverName }
                : {}),
              seatCounts: {
                total: seatCap,
                available: seatCap,
                locked: 0,
                booked: 0,
                blocked: 0,
              },
            },
          ],
          { session },
        );
        const doc = docs[0];
        if (!doc) {
          throw new ApiException('INTERNAL_ERROR', 'Failed to create trip');
        }

        if (input.publish) {
          await this.populateSeatInventory(
            doc,
            bus.activeSeatLayoutVersionId,
            seatCap,
            input.startingFarePaise,
            session,
          );
          if (this.outbox) {
            await recordTripPeopleEvent(this.outbox, this.connection, 'trip.published', doc._id, session);
          }
        }

        return doc;
      },
      describe: (record) => ({
        id: record._id.toHexString(),
        route: record.bus?.name,
        status: record.status,
      }),
      operatorIdOf: (record) => record.operatorId,
    });

    return this.toView(created.toObject());
  }

  private requireFuture(departure: Date): void {
    if (departure.getTime() <= Date.now()) {
      throw new ApiException('VALIDATION_FAILED', 'This date and time have already passed. Choose a later one.');
    }
  }

  private async populateSeatInventory(
    trip: TripHydratedDoc,
    layoutVersionId: Types.ObjectId | undefined,
    seatCap: number,
    pricePaise: number,
    session?: ClientSession,
    /** Only these seat numbers (a bus change adds the seats the old bus did not have). */
    only?: ReadonlySet<string>,
  ): Promise<void> {
    const layoutSeats = await layoutSeatsOf(this.connection, layoutVersionId, session);
    const seats =
      layoutSeats.length > 0
        ? layoutSeats.filter((seat) => !only || only.has(seat.seatNumber))
        : Array.from({ length: seatCap }, (_, index) => ({ seatNumber: String(index + 1) }));
    await insertTripSeats(this.connection, trip, seats, pricePaise, session);
  }

  async update(
    actor: AuthenticatedUserActor,
    id: string,
    input: UpdateClientTripInput,
    info: ClientRequestInfo,
  ): Promise<ClientTripView> {
    if (!Types.ObjectId.isValid(id)) {
      throw new ApiException('VALIDATION_FAILED', 'Invalid trip ID');
    }
    const trip = await this.tripModel
      .findOne({
        _id: new Types.ObjectId(id),
        operatorId: new Types.ObjectId(actor.operatorId),
      })
      .exec();

    if (!trip) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Trip not found');
    }
    if (trip.status !== 'DRAFT') {
      throw new ApiException('INVALID_STATE_TRANSITION', 'Only a DRAFT can be edited');
    }

    const updated = await this.auditedChanges.run<TripHydratedDoc>({
      actor,
      client: info,
      action: 'catalogue.updated',
      entityType: 'trip',
      before: { id: trip._id.toHexString(), status: trip.status },
      apply: async () => {
        if (input.startingFarePaise !== undefined) {
          trip.startingFarePaise = input.startingFarePaise;
        }
        if (input.travelDate) {
          trip.travelDate = input.travelDate;
        }
        if (input.departureTime) {
          trip.departureTimeLocal = input.departureTime;
          const [hhStr, mmStr] = input.departureTime.split(':');
          const hh = parseInt(hhStr ?? '21', 10);
          const mm = parseInt(mmStr ?? '30', 10);
          trip.departureMinuteOfDay = hh * 60 + mm;
        }
        if (input.travelDate || input.departureTime) {
          // A new date or time moves the whole trip, its stops included, in India time
          const minutes = trip.departureMinuteOfDay;
          const dep = indiaInstant(
            trip.travelDate,
            `${String(Math.floor(minutes / 60)).padStart(2, '0')}:${String(minutes % 60).padStart(2, '0')}`,
          );
          this.requireFuture(dep);
          const shiftMs = dep.getTime() - trip.departureAt.getTime();
          const shift = (points: Array<{ time?: Date | null }>) => {
            for (const point of points) {
              if (point.time) point.time = new Date(point.time.getTime() + shiftMs);
            }
          };
          shift(trip.boardingPoints ?? []);
          shift(trip.droppingPoints ?? []);
          trip.departureAt = dep;
          trip.arrivalAt = new Date(dep.getTime() + trip.durationMinutes * 60000);
        }
        await trip.save();
        return trip;
      },
      describe: (record) => ({ id: record._id.toHexString(), status: record.status }),
      operatorIdOf: (record) => record.operatorId,
    });

    return this.toView(updated.toObject());
  }

  async publish(
    actor: AuthenticatedUserActor,
    id: string,
    info: ClientRequestInfo,
  ): Promise<ClientTripView> {
    if (!Types.ObjectId.isValid(id)) {
      throw new ApiException('VALIDATION_FAILED', 'Invalid trip ID');
    }
    const trip = await this.tripModel
      .findOne({
        _id: new Types.ObjectId(id),
        operatorId: new Types.ObjectId(actor.operatorId),
      })
      .exec();

    if (!trip) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Trip not found');
    }
    if (trip.status !== 'DRAFT') {
      throw new ApiException('INVALID_STATE_TRANSITION', 'Only DRAFT trips can be published');
    }

    const [operator, bus] = await Promise.all([
      this.connection.collection('operators').findOne<{ _id: Types.ObjectId; status: string }>({
        _id: trip.operatorId,
        isDeleted: { $ne: true },
      }),
      this.connection.collection('buses').findOne<{
        _id: Types.ObjectId;
        registrationNumber?: string;
        status: string;
        activeSeatLayoutVersionId?: Types.ObjectId;
        seatCapacity?: number;
      }>({ _id: trip.busId, isDeleted: { $ne: true } }),
    ]);

    if (!operator || operator.status !== 'ACTIVE') {
      throw new ApiException('VALIDATION_FAILED', 'Operator KYC is not approved');
    }
    if (!bus || bus.status !== 'ACTIVE') {
      throw new ApiException('VALIDATION_FAILED', 'Bus KYC is not approved');
    }
    if (!bus.activeSeatLayoutVersionId) {
      throw new ApiException('VALIDATION_FAILED', 'Bus has no active seat layout');
    }
    await assertBusDocumentsValid(this.connection, bus, trip.departureAt);

    // Lookup active fare for this route & seat type if trip has none
    let fareRuleSetVersionId = trip.fareRuleSetVersionId;
    if (!fareRuleSetVersionId) {
      const fare = await this.connection.collection('fares').findOne<{
        fareRuleSetVersionId?: Types.ObjectId;
      }>({
        operatorId: trip.operatorId,
        routeId: trip.routeId,
        status: 'ACTIVE',
        isDeleted: { $ne: true },
      });
      fareRuleSetVersionId = fare?.fareRuleSetVersionId;
    }

    const updated = await this.auditedChanges.run<TripHydratedDoc>({
      actor,
      client: info,
      action: 'trip.published',
      entityType: 'trip',
      before: { id: trip._id.toHexString(), status: trip.status },
      apply: async (session) => {
        trip.status = 'SCHEDULED';
        trip.publishedAt = new Date();
        trip.seatLayoutVersionId = bus.activeSeatLayoutVersionId;
        if (fareRuleSetVersionId) {
          trip.fareRuleSetVersionId = fareRuleSetVersionId;
        }
        await trip.save({ session });
        // The operator is told the trip is on sale, and the driver (if one is set) is told too
        if (this.outbox) {
          await recordTripPeopleEvent(this.outbox, this.connection, 'trip.published', trip._id, session);
        }

        await this.populateSeatInventory(
          trip,
          bus.activeSeatLayoutVersionId,
          bus.seatCapacity ?? trip.seatCounts.total,
          trip.startingFarePaise,
          session,
        );

        return trip;
      },
      describe: (record) => ({ id: record._id.toHexString(), status: record.status }),
      operatorIdOf: (record) => record.operatorId,
    });

    return this.toView(updated.toObject());
  }

  async cancel(
    actor: AuthenticatedUserActor,
    id: string,
    input: { reason: string; proofFileIds?: string[] },
    info: ClientRequestInfo,
  ): Promise<ClientTripView> {
    if (!Types.ObjectId.isValid(id)) {
      throw new ApiException('VALIDATION_FAILED', 'Invalid trip ID');
    }
    if (!input.reason || input.reason.trim().length === 0) {
      throw new ApiException('VALIDATION_FAILED', 'Cancellation reason is required');
    }

    const trip = await this.tripModel
      .findOne({
        _id: new Types.ObjectId(id),
        operatorId: new Types.ObjectId(actor.operatorId),
      })
      .exec();

    if (!trip) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Trip not found');
    }
    if (['CANCELLED', 'ARRIVED'].includes(trip.status)) {
      throw new ApiException('INVALID_STATE_TRANSITION', 'Trip cannot be cancelled');
    }

    const updated = await this.auditedChanges.run<TripHydratedDoc>({
      actor,
      client: info,
      action: 'trip.cancelled',
      entityType: 'trip',
      before: { id: trip._id.toHexString(), status: trip.status },
      reason: input.reason.trim(),
      apply: async (session) => {
        trip.status = 'CANCELLED';
        trip.cancelledAt = new Date();
        trip.cancellationReason = input.reason.trim();
        await trip.save({ session });
        if (this.outbox) {
          await recordTripEvent(
            this.outbox,
            this.connection,
            'trip.cancelled',
            trip._id,
            {
              operatorId: trip.operatorId.toHexString(),
              route: trip.route ?? '',
              departureText: trip.departureAt ? formatIndiaDayTime(trip.departureAt) : '',
              cancelledAt: trip.cancelledAt.toISOString(),
              status: 'CANCELLED',
            },
            session,
          );
        }

        if (input.proofFileIds && input.proofFileIds.length > 0) {
          await this.proofFiles.attach(
            input.proofFileIds,
            { type: 'trip-cancel', id: trip._id, operatorId: trip.operatorId },
            session,
          );
        }

        return trip;
      },
      describe: (record) => ({
        id: record._id.toHexString(),
        status: record.status,
        reason: record.cancellationReason,
      }),
      operatorIdOf: (record) => record.operatorId,
    });

    return this.toView(updated.toObject());
  }

  async delay(
    actor: AuthenticatedUserActor,
    id: string,
    input: { delayMinutes: number; reason: string; proofFileIds?: string[] },
    info: ClientRequestInfo,
  ): Promise<ClientTripView> {
    if (!Types.ObjectId.isValid(id)) {
      throw new ApiException('VALIDATION_FAILED', 'Invalid trip ID');
    }
    if (input.delayMinutes < 5 || input.delayMinutes > 720) {
      throw new ApiException('VALIDATION_FAILED', 'Delay must be between 5 and 720 minutes');
    }
    if (!input.reason || input.reason.trim().length === 0) {
      throw new ApiException('VALIDATION_FAILED', 'Delay reason is required');
    }

    const trip = await this.tripModel
      .findOne({
        _id: new Types.ObjectId(id),
        operatorId: new Types.ObjectId(actor.operatorId),
      })
      .exec();

    if (!trip) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Trip not found');
    }

    const updated = await this.auditedChanges.run<TripHydratedDoc>({
      actor,
      client: info,
      action: 'trip.delayed',
      entityType: 'trip',
      before: { id: trip._id.toHexString(), status: trip.status, delayMinutes: trip.delayMinutes },
      reason: input.reason.trim(),
      apply: async (session) => {
        trip.status = 'DELAYED';
        trip.delayMinutes = input.delayMinutes;
        trip.delayReason = input.reason.trim();
        trip.arrivalAt = new Date(trip.arrivalAt.getTime() + input.delayMinutes * 60000);
        await trip.save({ session });
        if (this.outbox) {
          await recordTripEvent(
            this.outbox,
            this.connection,
            'trip.delayed',
            trip._id,
            {
              operatorId: trip.operatorId.toHexString(),
              route: trip.route ?? '',
              departureText: trip.departureAt ? formatIndiaDayTime(trip.departureAt) : '',
              minutes: input.delayMinutes,
              delayMinutes: input.delayMinutes,
              reason: input.reason.trim(),
              expectedArrivalAt: trip.arrivalAt.toISOString(),
              status: 'DELAYED',
            },
            session,
          );
        }

        if (input.proofFileIds && input.proofFileIds.length > 0) {
          await this.proofFiles.attach(
            input.proofFileIds,
            { type: 'trip-delay', id: trip._id, operatorId: trip.operatorId },
            session,
          );
        }

        return trip;
      },
      describe: (record) => ({
        id: record._id.toHexString(),
        status: record.status,
        delayMinutes: record.delayMinutes,
      }),
      operatorIdOf: (record) => record.operatorId,
    });

    return this.toView(updated.toObject());
  }

  async assignCrew(
    actor: AuthenticatedUserActor,
    id: string,
    input: { driverId?: string; conductorId?: string },
    info: ClientRequestInfo,
  ): Promise<ClientTripView> {
    if (!Types.ObjectId.isValid(id)) {
      throw new ApiException('VALIDATION_FAILED', 'Invalid trip ID');
    }

    const trip = await this.tripModel
      .findOne({
        _id: new Types.ObjectId(id),
        operatorId: new Types.ObjectId(actor.operatorId),
      })
      .exec();

    if (!trip) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Trip not found');
    }

    let driverName: string | undefined;
    if (input.driverId && Types.ObjectId.isValid(input.driverId)) {
      const crew = await this.connection.collection('operator_crew').findOne<{
        name: string;
        role: string;
        status: string;
        licenseExpiryDate?: Date;
      }>({
        _id: new Types.ObjectId(input.driverId),
        operatorId: trip.operatorId,
        isDeleted: { $ne: true },
      });

      if (!crew) {
        throw new ApiException('RESOURCE_NOT_FOUND', 'Captain not found');
      }
      if (crew.role !== 'DRIVER') {
        throw new ApiException('VALIDATION_FAILED', 'Crew member is not a captain');
      }
      if (crew.status !== 'ACTIVE') {
        throw new ApiException('VALIDATION_FAILED', 'Captain is not active');
      }
      if (crew.licenseExpiryDate && new Date(crew.licenseExpiryDate) < trip.departureAt) {
        throw new ApiException('VALIDATION_FAILED', 'Driving licence has expired');
      }
      driverName = crew.name;
    }

    const updated = await this.auditedChanges.run<TripHydratedDoc>({
      actor,
      client: info,
      action: 'trip.crew-assigned',
      entityType: 'trip',
      before: { id: trip._id.toHexString(), driver: trip.driverName },
      apply: async (session) => {
        const previousDriverId = trip.driverId?.toHexString();
        trip.driverId = input.driverId ? new Types.ObjectId(input.driverId) : undefined;
        trip.driverName = driverName;
        await trip.save({ session });
        // A new or different driver is told, and so is the operator
        if (this.outbox && input.driverId && input.driverId !== previousDriverId) {
          await recordTripPeopleEvent(
            this.outbox,
            this.connection,
            previousDriverId ? 'trip.driver-changed' : 'trip.driver-assigned',
            trip._id,
            session,
          );
        }
        return trip;
      },
      describe: (record) => ({ id: record._id.toHexString(), driver: record.driverName }),
      operatorIdOf: (record) => record.operatorId,
    });

    return this.toView(updated.toObject());
  }

  /**
   * Puts another bus on a trip that is on sale (a breakdown, a swap). Sold and blocked seats keep
   * their numbers, so the new bus must have them all; every passenger is sent the new bus and an
   * updated ticket.
   */
  async changeBus(
    actor: AuthenticatedUserActor,
    id: string,
    input: { busId: string; reason: string },
    info: ClientRequestInfo,
  ): Promise<ClientTripView> {
    if (!Types.ObjectId.isValid(id) || !Types.ObjectId.isValid(input.busId)) {
      throw new ApiException('VALIDATION_FAILED', 'Invalid trip or bus ID');
    }
    const operatorId = new Types.ObjectId(actor.operatorId);
    const trip = await this.tripModel
      .findOne({ _id: new Types.ObjectId(id), operatorId })
      .exec();
    if (!trip) throw new ApiException('RESOURCE_NOT_FOUND', 'Trip not found');
    if (!['SCHEDULED', 'BOARDING', 'DELAYED'].includes(trip.status)) {
      throw new ApiException(
        'INVALID_STATE_TRANSITION',
        'The bus can be changed only for a trip on sale that has not left.',
      );
    }
    if (trip.departedAt) {
      throw new ApiException('INVALID_STATE_TRANSITION', 'The bus has already left.');
    }
    const busId = new Types.ObjectId(input.busId);
    if (trip.busId.equals(busId)) {
      throw new ApiException('VALIDATION_FAILED', 'This bus is already on the trip.');
    }
    const bus = await this.connection.collection('buses').findOne<{
      _id: Types.ObjectId;
      registrationNumber: string;
      name: string;
      busTypeId: Types.ObjectId;
      amenities?: string[];
      seatCapacity?: number;
      activeSeatLayoutVersionId?: Types.ObjectId;
      status: string;
    }>({ _id: busId, operatorId, isDeleted: { $ne: true } });
    if (!bus) throw new ApiException('RESOURCE_NOT_FOUND', 'Bus not found');
    if (bus.status !== 'ACTIVE') {
      throw new ApiException('VALIDATION_FAILED', 'Only an active bus can be used.');
    }
    const layoutId = bus.activeSeatLayoutVersionId;
    if (!layoutId) throw new ApiException('VALIDATION_FAILED', 'Bus has no active seat layout');
    await assertBusDocumentsValid(this.connection, bus, trip.departureAt);
    const busy = await this.tripModel.exists({
      _id: { $ne: trip._id },
      busId,
      status: { $nin: ['CANCELLED', 'ARRIVED', 'DRAFT'] },
      departureAt: { $lt: trip.arrivalAt },
      arrivalAt: { $gt: trip.departureAt },
    });
    if (busy) {
      throw new ApiException('VALIDATION_FAILED', 'This bus is already on another trip at that time.');
    }
    const busType = await requireBusType(this.connection, {
      busTypeId: bus.busTypeId,
      registrationNumber: bus.registrationNumber ?? bus.name ?? 'Bus',
    });
    const previousBus = trip.bus?.registrationNumber;

    const updated = await this.auditedChanges.run<TripHydratedDoc>({
      actor,
      client: info,
      action: 'trip.bus-changed',
      entityType: 'trip',
      reason: input.reason.trim(),
      before: { id: trip._id.toHexString(), bus: previousBus },
      apply: async (session) => {
        // Read inside the transaction: a seat taken meanwhile makes the write conflict
        const layouts = this.connection.collection<{ _id: Types.ObjectId; seats?: LayoutSeat[] }>(
          'seat_layouts',
        );
        const seats = this.connection.collection<HeldSeat & { _id: Types.ObjectId }>('seat_inventory');
        const newLayout = await layouts.findOne({ _id: layoutId }, { session });
        const oldLayout = trip.seatLayoutVersionId
          ? await layouts.findOne({ _id: trip.seatLayoutVersionId }, { session })
          : null;
        const inventory = await seats.find({ tripId: trip._id }, { session }).toArray();
        const newSeats = newLayout?.seats ?? [];
        const problem = busChangeProblem(inventory, oldLayout?.seats ?? [], newSeats);
        if (problem) throw new ApiException('VALIDATION_FAILED', problem);

        const wanted = new Set(newSeats.map((seat) => seat.seatNumber));
        const present = new Set(inventory.map((seat) => seat.seatNumber));
        await seats.deleteMany(
          { tripId: trip._id, seatNumber: { $nin: [...wanted] } },
          { session },
        );
        const added = newSeats.filter((seat) => !present.has(seat.seatNumber));
        if (added.length > 0) {
          await this.populateSeatInventory(
            trip,
            layoutId,
            added.length,
            trip.startingFarePaise,
            session,
            new Set(added.map((seat) => seat.seatNumber)),
          );
        }

        const kept = inventory.filter((seat) => wanted.has(seat.seatNumber));
        const booked = kept.filter((seat) => seat.status === 'BOOKED').length;
        const blocked = kept.filter((seat) => seat.status === 'BLOCKED').length;
        trip.busId = busId;
        trip.bus = busSnapshotOf(bus, busType);
        trip.seatLayoutVersionId = layoutId;
        trip.seatCounts = {
          total: wanted.size,
          available: wanted.size - booked - blocked,
          locked: 0,
          booked,
          blocked,
        };
        await trip.save({ session });
        // Seats whose payment hold has run out are free again
        await seats.updateMany(
          { tripId: trip._id, status: 'LOCKED' },
          { $set: { status: 'AVAILABLE' }, $unset: { lock: '' } },
          { session },
        );
        if (this.outbox) {
          await recordBusChangedMessages(this.outbox, this.connection, trip._id, session);
        }
        return trip;
      },
      describe: (record) => ({
        id: record._id.toHexString(),
        bus: record.bus?.registrationNumber,
      }),
      operatorIdOf: (record) => record.operatorId,
    });

    return this.toView(updated.toObject());
  }

  /**
   * The passenger list of one of the operator's trips (master plan E.13): every live passenger of
   * a paid booking, by seat, with the boarding point, the contact number and the check-in result.
   * (This used to answer an empty list whatever was sold.)
   */
  async manifest(actor: AuthenticatedUserActor, id: string): Promise<TripManifestView> {
    const trip = await this.get(actor, id);
    const tripId = new Types.ObjectId(id);
    const stored = await this.tripModel
      .findById(tripId, { boardingPoints: 1, droppingPoints: 1 })
      .lean<StoredTripDoc>()
      .exec();
    const pointName = new Map<string, string>();
    for (const p of [...(stored?.boardingPoints ?? []), ...(stored?.droppingPoints ?? [])]) {
      pointName.set(String(p.pointId), p.name);
    }
    const bookings = await this.connection
      .collection<{
        _id: Types.ObjectId;
        pnr: string;
        status: string;
        contact?: { mobile?: string };
        boardingPointId?: string;
        droppingPointId?: string;
        passengers?: Array<{
          seatId: string;
          name: string;
          age: number;
          gender: string;
          status?: string;
        }>;
      }>('bookings')
      .find({ tripId, status: { $in: ['CONFIRMED', 'PARTIALLY_CANCELLED', 'COMPLETED'] } })
      .toArray();
    const checks = await this.connection
      .collection<{ bookingId: Types.ObjectId; seatId: string; status: string }>('check_in_records')
      .find({ tripId })
      .toArray();
    const checked = new Map(
      checks.map((c) => [`${c.bookingId.toHexString()}|${c.seatId}`, c.status]),
    );
    const passengers: TripManifestView['passengers'] = [];
    for (const b of bookings) {
      for (const p of b.passengers ?? []) {
        if (p.status === 'CANCELLED') continue;
        passengers.push({
          seat: p.seatId,
          name: p.name,
          age: p.age,
          gender: p.gender,
          pnr: b.pnr,
          mobile: b.contact?.mobile ?? '',
          boardingPoint: pointName.get(String(b.boardingPointId)) ?? '',
          droppingPoint: pointName.get(String(b.droppingPointId)) ?? '',
          checkIn: checked.get(`${b._id.toHexString()}|${p.seatId}`) ?? 'NOT_YET',
        });
      }
    }
    passengers.sort((a, b) => a.seat.localeCompare(b.seat, undefined, { numeric: true }));
    // Every seat, so the conductor gets a full sheet: the layout's seats (works for drafts too),
    // else the seats on sale
    const layoutSeats = (await this.tripSeatLayout(tripId))?.seats ?? [];
    const seatNumbers =
      layoutSeats.length > 0
        ? layoutSeats.map((s) => s.seatNumber)
        : (
            await this.seatModel
              .find({ tripId }, { seatNumber: 1 })
              .lean<Array<{ seatNumber: string }>>()
              .exec()
          ).map((s) => s.seatNumber);
    const seats = [...new Set(seatNumbers)].sort((a, b) =>
      a.localeCompare(b, undefined, { numeric: true }),
    );
    return {
      trip: {
        id,
        code: trip.code ?? '',
        route: trip.route ?? '',
        departureAt: trip.departureAt ?? '',
        bus: trip.bus ?? '',
        busType: trip.busType ?? '',
        driver: trip.driver ?? '',
      },
      totalSeats: trip.totalSeats,
      seats,
      passengers,
      message:
        passengers.length === 0
          ? 'No bookings yet.'
          : `${passengers.length} passenger${passengers.length === 1 ? '' : 's'}.`,
    };
  }

  async listSeats(actor: AuthenticatedUserActor, tripId: string): Promise<ClientSeatInventoryView[]> {
    await this.get(actor, tripId);
    const id = new Types.ObjectId(tripId);
    const [rows, trip] = await Promise.all([
      this.seatModel.find({ tripId: id }).lean<SeatInventoryItem[]>().exec(),
      this.tripModel
        .findById(id, { seatLayoutVersionId: 1 })
        .lean<{ seatLayoutVersionId?: Types.ObjectId }>()
        .exec(),
    ]);
    const layout = trip?.seatLayoutVersionId
      ? layoutPlaces(
          await this.connection
            .collection<{
              decks?: number;
              map?: string[];
              upperDeckMap?: string[];
              seats?: Array<{
                seatNumber: string;
                deck?: number;
                row: number;
                col: number;
                type?: string;
                isLadies?: boolean;
              }>;
            }>('seat_layouts')
            .findOne(
              { _id: trip.seatLayoutVersionId },
              { projection: { decks: 1, map: 1, upperDeckMap: 1, seats: 1 } },
            ),
          rows.map((row) => ({ id: row.seatNumber })),
        )
      : null;
    if (!layout) return rows;
    return rows.map((row) => {
      const place = layout.places.get(row.seatNumber);
      if (!place) return row;
      return {
        ...row,
        layout: {
          ...place,
          columns: layout.shape.columns[place.deck],
          aisleColumns: layout.shape.aisleColumns[place.deck],
        },
      };
    });
  }

  /**
   * A trip without seat inventory (a draft: inventory is made when it is published): its bus's
   * seat layout as a read-only preview, every seat AVAILABLE. Reads only; creates nothing.
   */
  async previewSeats(actor: AuthenticatedUserActor, tripId: string): Promise<ClientSeatPreviewView[]> {
    await this.get(actor, tripId);
    const layoutDoc = await this.tripSeatLayout(new Types.ObjectId(tripId));
    const seats = layoutDoc?.seats ?? [];
    if (seats.length === 0) return [];
    const layout = layoutPlaces(
      layoutDoc,
      seats.map((s) => ({ id: s.seatNumber })),
    );
    return seats.map((s): ClientSeatPreviewView => {
      const place = layout?.places.get(s.seatNumber);
      return {
        seatNumber: s.seatNumber,
        deck: s.deck === 2 ? 'UPPER' : 'LOWER',
        seatType: (s.type ?? 'SEAT').toUpperCase(),
        status: 'AVAILABLE',
        preview: true,
        ...(place && layout
          ? {
              layout: {
                ...place,
                columns: layout.shape.columns[place.deck],
                aisleColumns: layout.shape.aisleColumns[place.deck],
              },
            }
          : {}),
      };
    });
  }

  /**
   * The trip's seat layout: the one it was published with (`seatLayoutVersionId`), else, for a
   * draft (the id is set at publishing), its bus's active layout, the one publishing will use.
   */
  private async tripSeatLayout(tripId: Types.ObjectId): Promise<TripSeatLayoutDoc | null> {
    const trip = await this.tripModel
      .findById(tripId, { seatLayoutVersionId: 1, busId: 1 })
      .lean<{ seatLayoutVersionId?: Types.ObjectId; busId?: Types.ObjectId }>()
      .exec();
    let layoutId = trip?.seatLayoutVersionId;
    if (!layoutId && trip?.busId) {
      const bus = await this.connection
        .collection('buses')
        .findOne<{ activeSeatLayoutVersionId?: Types.ObjectId }>(
          { _id: trip.busId, isDeleted: { $ne: true } },
          { projection: { activeSeatLayoutVersionId: 1 } },
        );
      layoutId = bus?.activeSeatLayoutVersionId;
    }
    if (!layoutId) return null;
    return this.connection
      .collection<TripSeatLayoutDoc>('seat_layouts')
      .findOne({ _id: layoutId }, { projection: { decks: 1, map: 1, upperDeckMap: 1, seats: 1 } });
  }

  async blockSeats(
    actor: AuthenticatedUserActor,
    tripId: string,
    seatNumbers: string[],
    reason: string,
    info: ClientRequestInfo,
  ): Promise<{ blockedCount: number }> {
    if (!seatNumbers || seatNumbers.length === 0) {
      throw new ApiException('VALIDATION_FAILED', 'Pick at least one seat');
    }
    const trip = await this.tripModel
      .findOne({
        _id: new Types.ObjectId(tripId),
        operatorId: new Types.ObjectId(actor.operatorId),
      })
      .exec();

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
      describe: (record) => ({
        tripId: record._id.toHexString(),
        blockedSeats: record.seatCounts.blocked,
      }),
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
    if (!seatNumbers || seatNumbers.length === 0) {
      throw new ApiException('VALIDATION_FAILED', 'Pick at least one seat');
    }
    const trip = await this.tripModel
      .findOne({
        _id: new Types.ObjectId(tripId),
        operatorId: new Types.ObjectId(actor.operatorId),
      })
      .exec();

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
      describe: (record) => ({
        tripId: record._id.toHexString(),
        blockedSeats: record.seatCounts.blocked,
      }),
      operatorIdOf: (record) => record.operatorId,
    });

    return { unblockedCount: seatNumbers.length };
  }
}
