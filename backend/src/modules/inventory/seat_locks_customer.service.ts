import { randomUUID } from 'node:crypto';
import { Injectable, Logger, type OnModuleDestroy, Optional } from '@nestjs/common';
import { InjectConnection, InjectModel } from '@nestjs/mongoose';
import { type ClientSession, type Connection, type Model, Schema, Types } from 'mongoose';
import { ApiException } from '../../common/errors/api-exception';
import { type AuthenticatedUserActor } from '../../common/request-context/request-actor';
import { TransactionRetriesExhaustedError } from '../../database/transaction-errors';
import { TransactionRunner } from '../../database/transaction-runner.service';
import { CommissionService, shownSeatFare } from '../commissions/commission_admin_manage.service';
import { LivePublisher } from '../realtime/live_updates_channel.service';

/*
 * Seat map and seat hold of a trip, for customers (documentation/seat-locking.md).
 *
 * The hold lives in MongoDB, in the same row as the seat, and is taken with one conditional update
 * per seat inside a transaction: two customers asking for the same seat can never both win. A hold
 * that has run out counts as free at once (lazy expiry); the expiry job in the worker only tidies
 * the rows and the counters. Redis is not needed for correctness.
 */

/** 10 minutes, as in the demo. */
export const SEAT_HOLD_SECONDS = 600;
/** Tries of one hold transaction: a popular trip gets many holds at the same moment. */
export const SEAT_LOCK_TRANSACTION_ATTEMPTS = 6;
/** At most this many seats in one hold. */
export const MAX_SEATS_PER_HOLD = 6;

export const SEAT_LOCK_GROUP_MODEL = 'SeatLockGroup';
export const LOCK_GROUP_STATUSES = ['ACTIVE', 'RELEASED', 'EXPIRED', 'CONSUMED'] as const;
export type LockGroupStatus = (typeof LOCK_GROUP_STATUSES)[number];

export interface SeatLockGroup {
  lockId: string;
  tripId: Types.ObjectId;
  holderId: Types.ObjectId;
  /** CUSTOMER when missing (holds made before partners). */
  holderType?: 'CUSTOMER' | 'PARTNER';
  seatNumbers: string[];
  boardingPointId?: string;
  droppingPointId?: string;
  status: LockGroupStatus;
  expiresAt: Date;
  idempotencyKey?: string | undefined;
  createdAt?: Date;
  updatedAt?: Date;
}

/** `seat_lock_groups`: one row per hold, so a hold can be found, released or expired as a whole. */
export const seatLockGroupSchema = new Schema<SeatLockGroup>(
  {
    lockId: { type: String, required: true },
    tripId: { type: Schema.Types.ObjectId, required: true },
    holderId: { type: Schema.Types.ObjectId, required: true },
    holderType: { type: String, enum: ['CUSTOMER', 'PARTNER'] },
    seatNumbers: { type: [String], required: true },
    boardingPointId: { type: String },
    droppingPointId: { type: String },
    status: { type: String, enum: LOCK_GROUP_STATUSES, required: true, default: 'ACTIVE' },
    expiresAt: { type: Date, required: true },
    idempotencyKey: { type: String },
  },
  { collection: 'seat_lock_groups', timestamps: true, versionKey: false },
);
seatLockGroupSchema.index({ lockId: 1 }, { unique: true });
seatLockGroupSchema.index({ tripId: 1, holderId: 1, status: 1 });
seatLockGroupSchema.index({ status: 1, expiresAt: 1 });
seatLockGroupSchema.index(
  { holderId: 1, idempotencyKey: 1 },
  { unique: true, partialFilterExpression: { idempotencyKey: { $type: 'string' } } },
);

// ===== Views =====

export type SeatMapStatus = 'AVAILABLE' | 'BOOKED' | 'LADIES_ONLY' | 'BLOCKED';

export interface SeatView {
  id: string;
  seatNumber?: string;
  type?: 'seat' | 'sleeper';
  seatType?: string;
  deck: 'LOWER' | 'UPPER';
  row: number;
  column: number;
  status: SeatMapStatus;
  farePaise: number;
  pricePaise?: number;
  /**
   * Where the operator's seat layout of this trip puts the seat, and what it is there. Only when
   * the trip has a layout that names every seat; `row` and `column` above stay the derived places
   * the women-only rule is worked out on.
   */
  layout?: SeatLayoutPlace;
  /** A booked seat whose passenger is a woman (the seat the women-only rule starts from). */
  bookedByWoman?: boolean;
}

/** A seat as the operator drew it in Seat layouts. */
export interface SeatLayoutPlace {
  deck: 'LOWER' | 'UPPER';
  row: number;
  column: number;
  /** SEAT or SLEEPER, as the layout says. */
  type: string;
  /** Marked "L" (ladies) in the layout. Only a woman can book it ([layoutLadiesSeats]). */
  reservedForLadies: boolean;
}

/** The shape of the operator's layout, for drawing. */
export interface SeatLayoutShape {
  decks: number;
  /** Columns of each deck, counting empty places. */
  columns: { LOWER: number; UPPER: number };
  /** Columns that are the walkway (an aisle in every row, no seat in any). */
  aisleColumns: { LOWER: number[]; UPPER: number[] };
}

export interface SeatMapView {
  tripId: string;
  berthType: string;
  /** The aisle runs between this column and the next. */
  aisleAfterColumn: number;
  seats: SeatView[];
  /** Present when every seat carries `layout`. */
  layout?: SeatLayoutShape;
  /** The operator's rating from customers' trip ratings: average to one decimal (null when none) and count. */
  operatorRating?: { average: number | null; count: number };
}

interface StoredLayout {
  decks?: number;
  map?: string[];
  upperDeckMap?: string[];
  seats?: Array<{ seatNumber: string; deck?: number; row: number; col: number; type?: string; isLadies?: boolean }>;
}

/** The walkway columns of one deck's map: "_" in some row and a seat in none ("." is an empty place). */
export function aisleColumnsOf(map: readonly string[] | undefined): { columns: number; aisles: number[] } {
  const rows = map ?? [];
  const columns = rows.reduce((max, row) => Math.max(max, row.length), 0);
  const aisles: number[] = [];
  for (let c = 0; c < columns; c++) {
    const chars = rows.map((row) => row[c] ?? '.');
    if (chars.some((ch) => ch === '_') && chars.every((ch) => ch === '_' || ch === '.')) aisles.push(c);
  }
  return { columns, aisles };
}

/**
 * The places of [seats] in the operator's [layout], by seat number. Null unless the layout names
 * every seat, so a map is never half from the layout and half derived.
 */
export function layoutPlaces(
  layout: StoredLayout | null | undefined,
  seats: readonly { id: string }[],
): { places: Map<string, SeatLayoutPlace>; shape: SeatLayoutShape } | null {
  const items = layout?.seats ?? [];
  if (items.length === 0 || seats.length === 0) return null;
  const byNumber = new Map(items.map((item) => [item.seatNumber, item]));
  if (seats.some((seat) => !byNumber.has(seat.id))) return null;
  const places = new Map<string, SeatLayoutPlace>();
  for (const seat of seats) {
    const item = byNumber.get(seat.id)!;
    places.set(seat.id, {
      deck: item.deck === 2 ? 'UPPER' : 'LOWER',
      row: item.row,
      column: item.col,
      type: (item.type ?? 'SEAT').toUpperCase(),
      reservedForLadies: item.isLadies === true,
    });
  }
  const lower = aisleColumnsOf(layout?.map);
  const upper = aisleColumnsOf(layout?.upperDeckMap);
  const widest = (deck: 'LOWER' | 'UPPER') =>
    [...places.values()].filter((p) => p.deck === deck).reduce((max, p) => Math.max(max, p.column + 1), 0);
  return {
    places,
    shape: {
      decks: [...places.values()].some((p) => p.deck === 'UPPER') ? 2 : 1,
      columns: { LOWER: Math.max(lower.columns, widest('LOWER')), UPPER: Math.max(upper.columns, widest('UPPER')) },
      aisleColumns: { LOWER: lower.aisles, UPPER: upper.aisles },
    },
  };
}

export interface SeatLockView {
  lockId: string;
  tripId: string;
  seatIds: string[];
  expiresAt: string;
  holdSeconds: number;
}

interface TripRow {
  _id: Types.ObjectId;
  status: string;
  departureAt: Date;
  operatorId?: Types.ObjectId;
  routeId?: Types.ObjectId;
  bus?: { berthType?: string; busTypeKey?: string };
  seatLayoutVersionId?: Types.ObjectId;
  boardingPoints?: Array<{ pointId: Types.ObjectId; time?: Date | null }>;
  droppingPoints?: Array<{ pointId: Types.ObjectId; time?: Date | null }>;
}

interface SeatRow {
  _id: Types.ObjectId;
  tripId: Types.ObjectId;
  seatNumber: string;
  deck?: 'LOWER' | 'UPPER';
  seatType?: string;
  status: 'AVAILABLE' | 'BLOCKED' | 'LOCKED' | 'BOOKED';
  pricePaise: number;
  lock?: { lockId: string; holderId: Types.ObjectId; expiresAt: Date } | null;
}

const ON_SALE_STATUSES = ['SCHEDULED', 'BOARDING'];

/** "2", "10", "A1" in the order a person reads them. */
function naturalOrder(a: string, b: string): number {
  return a.localeCompare(b, undefined, { numeric: true, sensitivity: 'base' });
}

function isSleeper(berthType: string | undefined): boolean {
  return (berthType ?? '').toUpperCase().includes('SLEEPER');
}

/** Rows and columns of the seats, front to back, when the layout does not say (2 + 2, or 2 + 1 per deck). */
export function placeSeats(seats: readonly SeatRow[], berthType: string | undefined): SeatView[] {
  const sleeper = isSleeper(berthType);
  const sorted = [...seats].sort((a, b) => naturalOrder(a.seatNumber, b.seatNumber));
  const perRow = sleeper ? 3 : 4;
  const hasUpperDeck = sorted.some((seat) => seat.deck === 'UPPER');
  const lowerCount = hasUpperDeck || !sleeper ? 0 : Math.ceil(sorted.length / 2);
  const decks = { LOWER: 0, UPPER: 0 };
  return sorted.map((seat, index) => {
    const deck: 'LOWER' | 'UPPER' = hasUpperDeck
      ? seat.deck === 'UPPER'
        ? 'UPPER'
        : 'LOWER'
      : sleeper && index >= lowerCount
        ? 'UPPER'
        : 'LOWER';
    const position = decks[deck]++;
    const now = new Date();
    const taken =
      seat.status === 'BOOKED' ||
      (seat.status === 'LOCKED' && seat.lock != null && seat.lock.expiresAt > now);
    const status: SeatMapStatus = seat.status === 'BLOCKED' ? 'BLOCKED' : taken ? 'BOOKED' : 'AVAILABLE';
    const seatIsSleeper =
      (seat.seatType && seat.seatType.toUpperCase().includes('SLEEP')) ||
      (!seat.seatType && sleeper);
    const type: 'seat' | 'sleeper' = seatIsSleeper ? 'sleeper' : 'seat';
    return {
      id: seat.seatNumber,
      seatNumber: seat.seatNumber,
      type,
      seatType: seat.seatType ?? (seatIsSleeper ? 'SLEEPER' : 'SEATER'),
      deck,
      row: Math.floor(position / perRow),
      column: position % perRow,
      status,
      farePaise: seat.pricePaise,
      pricePaise: seat.pricePaise,
    };
  });
}

/**
 * Seats kept for women: the seat beside (same deck, same row, same side of the aisle) a seat
 * booked for a female passenger. A booking still waiting for payment counts while its hold runs.
 */
export async function ladiesOnlySeats(
  connection: Connection,
  tripId: Types.ObjectId,
  seats: readonly SeatView[],
  /** Already read with [womenSeatIds]; read here when not given. */
  womenSeats?: ReadonlySet<string>,
): Promise<Set<string>> {
  const women = womenSeats ?? (await womenSeatIds(connection, tripId));
  const place = (seat: SeatView, column: number) => `${seat.deck}:${seat.row}:${column}`;
  const at = new Map(seats.map((seat) => [place(seat, seat.column), seat.id]));
  // Columns pair up either side of the aisle: 0 with 1, 2 with 3
  return new Set(
    seats
      .filter((seat) => {
        const beside = at.get(place(seat, seat.column ^ 1));
        return beside !== undefined && women.has(beside);
      })
      .map((seat) => seat.id),
  );
}

/** The seats the operator marked for ladies in the trip's layout: the ones the seat map shows as reserved. */
export async function layoutLadiesSeats(
  connection: Connection,
  seatLayoutVersionId: Types.ObjectId | undefined,
  seats: readonly { id: string }[],
): Promise<Set<string>> {
  if (!seatLayoutVersionId) return new Set();
  const layout = await connection
    .collection<StoredLayout>('seat_layouts')
    .findOne({ _id: seatLayoutVersionId }, { projection: { seats: 1 } });
  const places = layoutPlaces(layout, seats)?.places ?? new Map<string, SeatLayoutPlace>();
  return new Set([...places].filter(([, place]) => place.reservedForLadies).map(([id]) => id));
}

/** The seats of a trip booked for a female passenger. A booking still waiting for payment counts while its hold runs. */
export async function womenSeatIds(connection: Connection, tripId: Types.ObjectId): Promise<Set<string>> {
  const bookings = await connection
    .collection<{ passengers?: Array<{ seatId: string; gender?: string; status?: string }> }>('bookings')
    .find(
      {
        tripId,
        $or: [
          { status: { $in: ['CONFIRMED', 'PARTIALLY_CANCELLED'] } },
          { status: 'PAYMENT_PENDING', holdExpiresAt: { $gt: new Date() } },
        ],
      },
      { projection: { passengers: 1 } },
    )
    .toArray();
  return new Set(
    bookings.flatMap((booking) =>
      (booking.passengers ?? [])
        .filter((p) => p.gender === 'FEMALE' && p.status !== 'CANCELLED')
        .map((p) => p.seatId),
    ),
  );
}

@Injectable()
export class SeatLocksService implements OnModuleDestroy {
  private readonly logger = new Logger(SeatLocksService.name);

  constructor(
    @InjectConnection() private readonly connection: Connection,
    @InjectModel(SEAT_LOCK_GROUP_MODEL) private readonly groups: Model<SeatLockGroup>,
    private readonly transactions: TransactionRunner,
    @Optional() private readonly live?: LivePublisher,
    @Optional() private readonly commission?: CommissionService,
  ) {}

  private readonly announcing = new Map<string, NodeJS.Timeout>();
  private closing = false;

  /**
   * The app is shutting down (before Redis is closed): drop the pending announcements. They only
   * say "fetch the map again", so nothing is lost; the seat state itself lives in MongoDB.
   */
  onModuleDestroy(): void {
    this.closing = true;
    for (const timer of this.announcing.values()) clearTimeout(timer);
    this.announcing.clear();
  }

  /**
   * Tells everyone looking at the seat map of this trip that a seat changed (held, released,
   * booked, expired). It carries no seat data: the app fetches the map again. Sent a moment
   * after the change and once for a burst, so the transaction that made it has been saved.
   */
  announce(tripId: Types.ObjectId): void {
    const key = tripId.toHexString();
    if (!this.live || this.closing || this.announcing.has(key)) return;
    const timer = setTimeout(() => {
      this.announcing.delete(key);
      try {
        this.live?.toTopic('trip', key, 'seat.changed', { tripId: key });
      } catch (error) {
        this.logger.warn({ message: error instanceof Error ? error.message : 'unknown' }, 'Seat change not announced');
      }
    }, 300);
    timer.unref();
    this.announcing.set(key, timer);
  }

  private trips() {
    return this.connection.collection<TripRow>('trips');
  }

  private seats() {
    return this.connection.collection<SeatRow>('seat_inventory');
  }

  private objectId(id: string, what: string): Types.ObjectId {
    if (!Types.ObjectId.isValid(id)) throw new ApiException('RESOURCE_NOT_FOUND', `${what} not found`);
    return new Types.ObjectId(id);
  }

  private async tripOnSale(tripId: Types.ObjectId, session?: ClientSession): Promise<TripRow> {
    const trip = await this.trips().findOne(
      { _id: tripId },
      session ? { session } : undefined,
    );
    if (!trip || !ON_SALE_STATUSES.includes(trip.status) || trip.departureAt <= new Date()) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'This trip is not on sale.');
    }
    return trip;
  }

  // ----- the seat map (public) -----

  async seatMap(tripIdText: string): Promise<SeatMapView> {
    const tripId = this.objectId(tripIdText, 'Trip');
    const trip = await this.tripOnSale(tripId);
    const rows = await this.seats().find({ tripId }).toArray();
    const berthType = trip.bus?.berthType ?? 'SEATER';
    // The fare of a seat is what the customer pays for it: the operator's fare plus Abra's commission
    const rate = await this.commission?.seatRate({
      operatorId: trip.operatorId?.toHexString(),
      routeId: trip.routeId?.toHexString(),
      busTypeKey: trip.bus?.busTypeKey,
    });
    const placed = placeSeats(rows, berthType);
    // The women-only seats are worked out exactly as the booking checks them (bookings_customer.service)
    const women = await womenSeatIds(this.connection, tripId);
    const ladies = await ladiesOnlySeats(this.connection, tripId, placed, women);
    const layout = trip.seatLayoutVersionId
      ? layoutPlaces(
          await this.connection
            .collection<StoredLayout>('seat_layouts')
            .findOne({ _id: trip.seatLayoutVersionId }, { projection: { decks: 1, map: 1, upperDeckMap: 1, seats: 1 } }),
          placed,
        )
      : null;
    return {
      tripId: tripId.toHexString(),
      berthType,
      aisleAfterColumn: 1,
      seats: placed.map((seat) => {
        const fare = shownSeatFare(rate, seat.farePaise).farePaise;
        const status: SeatMapStatus = seat.status === 'AVAILABLE' && ladies.has(seat.id) ? 'LADIES_ONLY' : seat.status;
        const place = layout?.places.get(seat.id);
        return {
          ...seat,
          status,
          farePaise: fare,
          pricePaise: fare,
          ...(place ? { layout: place } : {}),
          ...(status === 'BOOKED' && women.has(seat.id) ? { bookedByWoman: true } : {}),
        };
      }),
      ...(layout ? { layout: layout.shape } : {}),
      ...(trip.operatorId ? { operatorRating: await this.operatorRating(trip.operatorId) } : {}),
    };
  }

  private readonly ratingCache = new Map<string, { at: number; rating: { average: number | null; count: number } }>();

  /**
   * The operator's customer rating, as the operator's Ratings page works it out: every trip rating
   * of the operator, average rounded to one decimal. Kept for a minute (the map is read every 30 s).
   */
  private async operatorRating(operatorId: Types.ObjectId): Promise<{ average: number | null; count: number }> {
    const key = operatorId.toHexString();
    const cached = this.ratingCache.get(key);
    if (cached && Date.now() - cached.at < 60_000) return cached.rating;
    const [row] = await this.connection
      .collection('booking_ratings')
      .aggregate<{ total: number; count: number }>([
        { $match: { operatorId } },
        { $group: { _id: null, total: { $sum: '$stars' }, count: { $sum: 1 } } },
      ])
      .toArray();
    const count = row?.count ?? 0;
    const rating = { average: count > 0 ? Math.round(((row?.total ?? 0) / count) * 10) / 10 : null, count };
    this.ratingCache.set(key, { at: Date.now(), rating });
    return rating;
  }

  // ----- the hold -----

  /** Counts of a trip, from the seats themselves (a hold that has run out counts as free). */
  async recount(tripId: Types.ObjectId, session?: ClientSession): Promise<void> {
    const now = new Date();
    const rows = await this.seats()
      .find({ tripId }, session ? { session, projection: { status: 1, lock: 1 } } : { projection: { status: 1, lock: 1 } })
      .toArray();
    const counts = { total: rows.length, available: 0, locked: 0, booked: 0, blocked: 0 };
    for (const row of rows) {
      if (row.status === 'BOOKED') counts.booked++;
      else if (row.status === 'BLOCKED') counts.blocked++;
      else if (row.status === 'LOCKED' && row.lock && row.lock.expiresAt > now) counts.locked++;
      else counts.available++;
    }
    await this.trips().updateOne({ _id: tripId }, { $set: { seatCounts: counts } }, session ? { session } : undefined);
    this.announce(tripId);
  }

  private view(group: SeatLockGroup): SeatLockView {
    return {
      lockId: group.lockId,
      tripId: group.tripId.toHexString(),
      seatIds: group.seatNumbers,
      expiresAt: group.expiresAt.toISOString(),
      holdSeconds: SEAT_HOLD_SECONDS,
    };
  }

  async lock(
    actor: AuthenticatedUserActor,
    tripIdText: string,
    input: { seatIds: string[]; boardingPointId?: string | undefined; droppingPointId?: string | undefined },
    idempotencyKey?: string,
  ): Promise<SeatLockView> {
    if (actor.userType !== 'CUSTOMER') {
      throw new ApiException('PERMISSION_DENIED', 'Only a customer account can hold seats.');
    }
    return this.lockFor({ holderId: new Types.ObjectId(actor.userId), holderType: 'CUSTOMER' }, tripIdText, input, idempotencyKey);
  }

  /**
   * The one way seats are held, for a customer or a partner (seat-locking.md section 7). A customer
   * has one hold per trip: a new hold gives back the seats of the old one. A partner books for many
   * travellers at once, so its holds stand side by side.
   */
  async lockFor(
    holder: { holderId: Types.ObjectId; holderType: 'CUSTOMER' | 'PARTNER' },
    tripIdText: string,
    input: { seatIds: string[]; boardingPointId?: string | undefined; droppingPointId?: string | undefined },
    idempotencyKey?: string,
  ): Promise<SeatLockView> {
    const tripId = this.objectId(tripIdText, 'Trip');
    const holderId = holder.holderId;
    const replacesEarlier = holder.holderType === 'CUSTOMER';
    const seatNumbers = [...new Set(input.seatIds.map((id) => id.trim()).filter((id) => id !== ''))].sort(
      naturalOrder,
    );
    if (seatNumbers.length === 0) {
      throw new ApiException('VALIDATION_FAILED', 'Choose at least one seat.');
    }
    if (seatNumbers.length > MAX_SEATS_PER_HOLD) {
      throw new ApiException('VALIDATION_FAILED', `You can hold at most ${MAX_SEATS_PER_HOLD} seats at a time.`);
    }

    // The same request sent twice gives the same hold
    if (idempotencyKey) {
      const earlier = await this.groups.findOne({ holderId, idempotencyKey }).lean<SeatLockGroup>().exec();
      if (earlier && earlier.tripId.equals(tripId) && earlier.status === 'ACTIVE' && earlier.expiresAt > new Date()) {
        return this.view(earlier);
      }
    }

    const trip = await this.tripOnSale(tripId);
    const boarding = trip.boardingPoints?.find((point) => point.pointId.toHexString() === input.boardingPointId);
    const dropping = trip.droppingPoints?.find((point) => point.pointId.toHexString() === input.droppingPointId);
    const boardingOk = (trip.boardingPoints ?? []).length === 0 || boarding !== undefined;
    const droppingOk = (trip.droppingPoints ?? []).length === 0 || dropping !== undefined;
    if (!boardingOk) throw new ApiException('VALIDATION_FAILED', 'Choose a boarding point of this trip.');
    if (!droppingOk) throw new ApiException('VALIDATION_FAILED', 'Choose a dropping point of this trip.');
    // Nobody gets off before, or at the moment, they get on
    if (boarding?.time && dropping?.time && dropping.time.getTime() <= boarding.time.getTime()) {
      throw new ApiException('VALIDATION_FAILED', 'Choose a dropping point that comes after your boarding point.');
    }

    const lockId = randomUUID();
    const expiresAt = new Date(Date.now() + SEAT_HOLD_SECONDS * 1000);

    let group: SeatLockGroup;
    try {
      group = await this.transactions.run(async (session) => {
        const now = new Date();
        // Seats this customer already holds on this trip and does not ask for again go back on sale
        const previous = !replacesEarlier ? [] : await this.groups
          .find({ tripId, holderId, status: 'ACTIVE' }, null, { session })
          .lean<SeatLockGroup[]>()
          .exec();
        for (const old of previous) {
          await this.seats().updateMany(
            { tripId, 'lock.lockId': old.lockId, seatNumber: { $nin: seatNumbers } },
            { $set: { status: 'AVAILABLE' }, $unset: { lock: '' } },
            { session },
          );
          await this.groups.updateOne(
            { lockId: old.lockId },
            { $set: { status: 'RELEASED' }, $unset: { idempotencyKey: '' } },
            { session },
          );
        }
        // An old hold with the same request key (expired) frees the key
        if (idempotencyKey) {
          await this.groups.updateMany(
            { holderId, idempotencyKey },
            { $unset: { idempotencyKey: '' } },
            { session },
          );
        }

        // One conditional update per seat, in a fixed order: a seat is taken only if it is free,
        // its hold has run out, or this same customer already holds it
        for (const seatNumber of seatNumbers) {
          const taken = await this.seats().findOneAndUpdate(
            {
              tripId,
              seatNumber,
              $or: [
                { status: 'AVAILABLE' },
                { status: 'LOCKED', 'lock.expiresAt': { $lte: now } },
                ...(replacesEarlier ? [{ status: 'LOCKED' as const, 'lock.holderId': holderId }] : []),
              ],
            },
            {
              $set: { status: 'LOCKED', lock: { lockId, holderId, expiresAt }, updatedAt: now },
              $inc: { version: 1 },
            },
            { session, returnDocument: 'after' },
          );
          if (!taken) {
            throw new ApiException('SEAT_NOT_AVAILABLE', `Seat ${seatNumber} was just taken. Please choose another seat.`, {
              seatId: seatNumber,
            });
          }
        }

        const [created] = await this.groups.create(
          [
            {
              lockId,
              tripId,
              holderId,
              holderType: holder.holderType,
              seatNumbers,
              ...(input.boardingPointId ? { boardingPointId: input.boardingPointId } : {}),
              ...(input.droppingPointId ? { droppingPointId: input.droppingPointId } : {}),
              status: 'ACTIVE',
              expiresAt,
              ...(idempotencyKey ? { idempotencyKey } : {}),
            },
          ],
          { session },
        );
        if (!created) throw new Error('The hold could not be saved');
        await this.recount(tripId, session);
        return created.toObject();
      }, { maxAttempts: SEAT_LOCK_TRANSACTION_ATTEMPTS });
    } catch (error) {
      // Many holds on one trip at the same moment: after the retries this caller lost the race
      // (seat-locking.md step 6). Nothing was held.
      if (error instanceof TransactionRetriesExhaustedError) {
        throw new ApiException('SEAT_NOT_AVAILABLE', 'These seats are being booked right now. Please choose again.', {
          seatIds: seatNumbers,
        });
      }
      throw error;
    }
    return this.view(group);
  }

  async release(actor: AuthenticatedUserActor, lockId: string): Promise<{ released: boolean }> {
    return this.releaseFor(new Types.ObjectId(actor.userId), lockId);
  }

  /** Gives the seats of one hold back; only its holder can. */
  async releaseFor(holderId: Types.ObjectId, lockId: string): Promise<{ released: boolean }> {
    const group = await this.groups.findOne({ lockId, holderId }).lean<SeatLockGroup>().exec();
    if (!group) throw new ApiException('RESOURCE_NOT_FOUND', 'Hold not found.');
    if (group.status !== 'ACTIVE') return { released: false };
    await this.transactions.run(async (session) => {
      await this.seats().updateMany(
        { tripId: group.tripId, 'lock.lockId': lockId },
        { $set: { status: 'AVAILABLE' }, $unset: { lock: '' } },
        { session },
      );
      await this.groups.updateOne(
        { lockId, status: 'ACTIVE' },
        { $set: { status: 'RELEASED' }, $unset: { idempotencyKey: '' } },
        { session },
      );
      await this.recount(group.tripId, session);
    });
    return { released: true };
  }

  /** The expiry job: puts the seats of holds that ran out back on sale and keeps the counters right. */
  async expireOverdue(now = new Date()): Promise<{ groups: number; seats: number }> {
    const overdue = await this.groups
      .find({ status: 'ACTIVE', expiresAt: { $lte: now } })
      .limit(500)
      .lean<SeatLockGroup[]>()
      .exec();
    let seats = 0;
    const tripIds = new Map<string, Types.ObjectId>();
    for (const group of overdue) {
      try {
        await this.transactions.run(async (session) => {
          const result = await this.seats().updateMany(
            { tripId: group.tripId, status: 'LOCKED', 'lock.lockId': group.lockId, 'lock.expiresAt': { $lte: now } },
            { $set: { status: 'AVAILABLE' }, $unset: { lock: '' } },
            { session },
          );
          seats += result.modifiedCount;
          await this.groups.updateOne(
            { lockId: group.lockId, status: 'ACTIVE' },
            { $set: { status: 'EXPIRED' }, $unset: { idempotencyKey: '' } },
            { session },
          );
          await this.recount(group.tripId, session);
        });
        tripIds.set(group.tripId.toHexString(), group.tripId);
      } catch (error) {
        this.logger.warn(
          { lockId: group.lockId, message: error instanceof Error ? error.message : 'unknown' },
          'A seat hold could not be expired; it will be tried again',
        );
      }
    }
    return { groups: overdue.length, seats };
  }
}
