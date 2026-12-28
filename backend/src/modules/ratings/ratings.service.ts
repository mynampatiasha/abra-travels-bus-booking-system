import { createHash, randomBytes } from 'node:crypto';
import { Injectable, Logger, Optional } from '@nestjs/common';
import { InjectConnection, InjectModel } from '@nestjs/mongoose';
import { type Connection, type Model, Types } from 'mongoose';
import { ApiException } from '../../common/errors/api-exception';
import { isDuplicateKeyError } from '../../common/errors/duplicate-key';
import { type ClientRequestInfo } from '../../common/http/client-request-info';
import { dayRange, skipOf } from '../../common/pipes/list-query';
import { RateLimiterService } from '../../common/rate-limit/rate-limiter.service';
import { hasPlatformScope } from '../../common/request-context/operator-scope';
import { type AuthenticatedUserActor } from '../../common/request-context/request-actor';
import { TransactionRunner } from '../../database/transaction-runner.service';
import { OutboxService } from '../../events/outbox.service';
import { AuditedChangeRunner } from '../rbac/services/audited-change.service';
import { type DashboardScope, indiaDayRange, ratingScope } from '../reports/dashboard_scope';
import {
  BOOKING_MODEL,
  type BookingRow,
} from '../bookings/bookings_customer.service';
import { TRIP_MODEL, type Trip } from '../trips/schemas/trip.schema';
import { isTripOver } from '../trips/trip_over';
import {
  type BookingRating,
  RATING_EDIT_WINDOW_MS,
  RATING_LINK_MODEL,
  RATING_LINK_TTL_MS,
  RATING_MODEL,
  type RatingFollowUpStatus,
  type RatingLink,
  type RatingTag,
} from './rating.schema';

export interface RatingInput {
  stars: number;
  tags: RatingTag[];
  comment?: string | undefined;
}

export interface RatingView {
  id: string;
  bookingId: string;
  pnr: string;
  operatorId: string;
  operatorName: string;
  tripId: string;
  routeId: string | null;
  busId: string | null;
  routeName: string;
  tripDepartureAt: string | null;
  customerName: string;
  customerPhone: string;
  stars: number;
  tags: RatingTag[];
  comment: string | null;
  followUpStatus: RatingFollowUpStatus;
  followUpNote: string | null;
  followUpCompletedAt: string | null;
  editableUntil: string;
  canEdit: boolean;
  createdAt: string;
  updatedAt: string;
}

export interface CustomerBookingRatingState {
  rating: RatingView | null;
  canRate: boolean;
  canEdit: boolean;
  routeName: string;
  operatorName: string;
  departureAt: string | null;
}

export type PublicRatingStatus =
  | 'FORM'
  | 'RATED'
  | 'EDIT_EXPIRED'
  | 'TRIP_NOT_FINISHED'
  | 'EXPIRED_OR_INVALID';

export interface PublicRatingTripInfo {
  firstName: string;
  routeName: string;
  departureAt: string | null;
  operatorName: string;
}

export interface PublicRatingEntry {
  stars: number;
  tags: RatingTag[];
  comment: string | null;
  editableUntil: string;
  canEdit: boolean;
}

export interface PublicRatingState {
  state: PublicRatingStatus;
  trip?: PublicRatingTripInfo;
  rating?: PublicRatingEntry;
}

const sha256Hex = (value: string): string => createHash('sha256').update(value).digest('hex');

const firstNameOf = (name: string | undefined): string => {
  const first = (name ?? '').trim().split(/\s+/)[0];
  return first || 'Traveller';
};

const VALID_PUBLIC_TOKEN = /^[A-Za-z0-9_-]{16,128}$/;

export interface RatingSummary {
  average: number | null;
  total: number;
  breakdown: Record<'5' | '4' | '3' | '2' | '1', number>;
}

export interface RatingsListView {
  summary: RatingSummary;
  items: RatingView[];
  page: number;
  pageSize: number;
  total: number;
}

export interface RatingsListQuery extends DashboardScope {
  operatorId?: string | undefined;
  from?: string | undefined;
  to?: string | undefined;
  stars?: number | undefined;
  maxStars?: number | undefined;
  followUpStatus?: RatingFollowUpStatus | undefined;
  page: number;
  pageSize: number;
}

/**
 * Decides whether a rating needs follow-up from its stars and free-text comment.
 * Whitespace-only comments and rating tags do not count as a comment.
 */
export function computeFollowUpStatus(
  stars: number,
  comment?: string | null,
): RatingFollowUpStatus {
  const hasComment = (comment ?? '').trim().length > 0;
  if (stars >= 4 && !hasComment) return 'NO_FOLLOW_UP_NEEDED';
  return 'PENDING';
}

const COMPLETED_ELIGIBLE = ['CONFIRMED', 'PARTIALLY_CANCELLED', 'COMPLETED'] as const;

type StoredRating = BookingRating & { _id: Types.ObjectId };

@Injectable()
export class RatingsService {
  private readonly logger = new Logger(RatingsService.name);

  constructor(
    @InjectConnection() private readonly connection: Connection,
    @InjectModel(RATING_MODEL) private readonly ratings: Model<BookingRating>,
    @InjectModel(BOOKING_MODEL) private readonly bookings: Model<BookingRow>,
    @InjectModel(TRIP_MODEL) private readonly trips: Model<Trip>,
    private readonly changes: AuditedChangeRunner,
    @Optional() @InjectModel(RATING_LINK_MODEL) private readonly ratingLinks?: Model<RatingLink>,
    @Optional() private readonly rateLimiter?: RateLimiterService,
    @Optional() private readonly transactions?: TransactionRunner,
    @Optional() private readonly outbox?: OutboxService,
  ) {}

  /**
   * Tells the operator, and Abra about 1 or 2 stars (rule `rating.submitted` of the event router).
   * Runs after the feedback is stored: a problem here is logged and never costs the customer's words.
   */
  private async announce(rating: StoredRating, operatorName: string): Promise<void> {
    const { transactions, outbox } = this;
    if (!transactions || !outbox) return;
    const ratingId = rating._id.toHexString();
    try {
      await transactions.run((session) =>
        outbox.record(
          {
            type: 'rating.submitted',
            aggregateType: 'rating',
            aggregateId: ratingId,
            payload: {
              ratingId,
              operatorId: rating.operatorId.toHexString(),
              operatorName,
              pnr: rating.pnr,
              route: rating.routeName,
              stars: rating.stars,
            },
          },
          session,
        ),
      );
    } catch (error) {
      this.logger.warn({ ratingId }, `New feedback was saved but not announced: ${String(error)}`);
    }
  }

  private isBookingCompleted(
    booking: Pick<BookingRow, 'status' | 'departureAt'>,
    trip: Pick<Trip, 'status' | 'arrivalAt' | 'departureAt' | 'delayMinutes'> | null,
    now = new Date(),
  ): boolean {
    if (booking.status === 'COMPLETED') return true;
    if (!COMPLETED_ELIGIBLE.includes(booking.status as (typeof COMPLETED_ELIGIBLE)[number])) {
      return false;
    }
    // A bus still on the road cannot be rated, however late it is
    if (trip) return trip.status !== 'CANCELLED' && isTripOver(trip, now);
    return Boolean(booking.departureAt && booking.departureAt <= now);
  }

  private async namesFor(rows: readonly StoredRating[]): Promise<Map<string, string>> {
    const ids = [...new Set(rows.map((r) => r.operatorId.toHexString()))].map(
      (id) => new Types.ObjectId(id),
    );
    if (ids.length === 0) return new Map();
    const operators = await this.connection
      .collection<{ _id: Types.ObjectId; displayName?: string; companyName?: string }>('operators')
      .find({ _id: { $in: ids } }, { projection: { displayName: 1, companyName: 1 } })
      .toArray();
    return new Map(
      operators.map((op) => [op._id.toHexString(), op.displayName || op.companyName || '']),
    );
  }

  private async presentMany(rows: readonly StoredRating[], now = new Date()): Promise<RatingView[]> {
    const opNames = await this.namesFor(rows);
    return rows.map((row) => ({
      id: row._id.toHexString(),
      bookingId: row.bookingId.toHexString(),
      pnr: row.pnr,
      operatorId: row.operatorId.toHexString(),
      operatorName: opNames.get(row.operatorId.toHexString()) ?? '',
      tripId: row.tripId.toHexString(),
      routeId: row.routeId?.toHexString() ?? null,
      busId: row.busId?.toHexString() ?? null,
      routeName: row.routeName,
      tripDepartureAt: row.tripDepartureAt?.toISOString() ?? null,
      customerName: row.customerName,
      customerPhone: row.customerPhone,
      stars: row.stars,
      tags: [...row.tags],
      comment: row.comment ?? null,
      followUpStatus: row.followUpStatus,
      followUpNote: row.followUpNote ?? null,
      followUpCompletedAt: row.followUpCompletedAt?.toISOString() ?? null,
      editableUntil: row.editableUntil.toISOString(),
      canEdit: now <= row.editableUntil,
      createdAt: (row.createdAt ?? now).toISOString(),
      updatedAt: (row.updatedAt ?? now).toISOString(),
    }));
  }

  private async resolveRouteAndOperator(
    trip: (Trip & { _id: Types.ObjectId }) | null,
    operatorId?: Types.ObjectId,
  ): Promise<{ routeName: string; operatorName: string }> {
    let routeName = trip?.route?.trim() ?? '';
    if (!routeName && trip?.originCityId && trip?.destinationCityId) {
      const cities = await this.connection
        .collection<{ _id: Types.ObjectId; name: string }>('cities')
        .find({ _id: { $in: [trip.originCityId, trip.destinationCityId] } })
        .toArray();
      const from = cities.find((c) => c._id.equals(trip.originCityId))?.name ?? '';
      const to = cities.find((c) => c._id.equals(trip.destinationCityId))?.name ?? '';
      if (from && to) routeName = `${from} to ${to}`;
    }
    const opId = trip?.operatorId ?? operatorId;
    const operator = opId
      ? await this.connection
          .collection<{ _id: Types.ObjectId; displayName?: string; companyName?: string }>('operators')
          .findOne({ _id: opId }, { projection: { displayName: 1, companyName: 1 } })
      : null;
    return {
      routeName: routeName || 'Bus trip',
      operatorName: operator?.displayName || operator?.companyName || '',
    };
  }

  private async ownedCompletedBooking(
    actor: AuthenticatedUserActor,
    bookingIdText: string,
    now: Date,
  ) {
    if (actor.userType !== 'CUSTOMER') {
      throw new ApiException('PERMISSION_DENIED', 'Only customers can rate bookings.');
    }
    if (!Types.ObjectId.isValid(bookingIdText)) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Booking not found.');
    }
    const booking = await this.bookings
      .findOne({
        _id: new Types.ObjectId(bookingIdText),
        customerId: new Types.ObjectId(actor.userId),
      })
      .lean<BookingRow & { _id: Types.ObjectId }>()
      .exec();
    if (!booking) throw new ApiException('RESOURCE_NOT_FOUND', 'Booking not found.');

    const trip = await this.trips
      .findById(booking.tripId)
      .lean<Trip & { _id: Types.ObjectId }>()
      .exec();
    const completed = this.isBookingCompleted(booking, trip, now);
    return { booking, trip, completed };
  }

  // ----- Customer -----

  async getForBooking(
    actor: AuthenticatedUserActor,
    bookingId: string,
    now = new Date(),
  ): Promise<CustomerBookingRatingState> {
    const { booking, trip, completed } = await this.ownedCompletedBooking(actor, bookingId, now);
    const existing = await this.ratings
      .findOne({ bookingId: booking._id })
      .lean<StoredRating>()
      .exec();
    const { routeName, operatorName } = await this.resolveRouteAndOperator(
      trip,
      booking.operatorId,
    );
    const view = existing ? (await this.presentMany([existing], now))[0] ?? null : null;
    return {
      rating: view,
      canRate: completed && !existing,
      canEdit: Boolean(view && view.canEdit),
      routeName,
      operatorName,
      departureAt: (trip?.departureAt ?? booking.departureAt)?.toISOString() ?? null,
    };
  }

  async submit(
    actor: AuthenticatedUserActor,
    bookingId: string,
    input: RatingInput,
    now = new Date(),
  ): Promise<RatingView> {
    const { booking, trip, completed } = await this.ownedCompletedBooking(actor, bookingId, now);
    const created = await this.createRatingForBooking(booking, trip, completed, input, now);
    return (await this.presentMany([created], now))[0] as RatingView;
  }

  async update(
    actor: AuthenticatedUserActor,
    bookingId: string,
    input: RatingInput,
    now = new Date(),
  ): Promise<RatingView> {
    const { booking } = await this.ownedCompletedBooking(actor, bookingId, now);
    const updated = await this.updateRatingForBooking(booking, input, now);
    return (await this.presentMany([updated], now))[0] as RatingView;
  }

  private async createRatingForBooking(
    booking: BookingRow & { _id: Types.ObjectId },
    trip: (Trip & { _id: Types.ObjectId }) | null,
    completed: boolean,
    input: RatingInput,
    now: Date,
  ): Promise<StoredRating> {
    if (!completed) {
      throw new ApiException(
        'INVALID_STATE_TRANSITION',
        'You can rate this trip once the journey is completed.',
      );
    }
    const existing = await this.ratings.findOne({ bookingId: booking._id }).lean().exec();
    if (existing) {
      throw new ApiException('ALREADY_REGISTERED', 'You have already rated this booking.');
    }
    const operatorId = booking.operatorId ?? trip?.operatorId;
    if (!operatorId) {
      throw new ApiException('VALIDATION_FAILED', 'Operator information for this booking is missing.');
    }
    const { routeName, operatorName } = await this.resolveRouteAndOperator(trip, operatorId);
    const editableUntil = new Date(now.getTime() + RATING_EDIT_WINDOW_MS);
    let stored: StoredRating;
    try {
      const created = await this.ratings.create({
        bookingId: booking._id,
        customerId: booking.customerId,
        operatorId,
        tripId: booking.tripId,
        ...(trip?.routeId ? { routeId: trip.routeId } : {}),
        ...(trip?.busId ? { busId: trip.busId } : {}),
        pnr: booking.pnr,
        routeName,
        ...(trip?.departureAt || booking.departureAt
          ? { tripDepartureAt: trip?.departureAt ?? booking.departureAt }
          : {}),
        customerName: booking.passengers[0]?.name ?? 'Customer',
        customerPhone: booking.contact.mobile ?? '',
        stars: input.stars,
        tags: [...new Set(input.tags)],
        ...(input.comment?.trim() ? { comment: input.comment.trim() } : {}),
        followUpStatus: computeFollowUpStatus(input.stars, input.comment),
        editableUntil,
      });
      stored = created.toObject() as StoredRating;
    } catch (error) {
      if (isDuplicateKeyError(error)) {
        throw new ApiException('ALREADY_REGISTERED', 'You have already rated this booking.');
      }
      throw error;
    }
    await this.announce(stored, operatorName);
    return stored;
  }

  private async updateRatingForBooking(
    booking: Pick<BookingRow, 'customerId'> & { _id: Types.ObjectId },
    input: RatingInput,
    now: Date,
  ): Promise<StoredRating> {
    const existing = await this.ratings
      .findOne({ bookingId: booking._id, customerId: booking.customerId })
      .lean<StoredRating>()
      .exec();
    if (!existing) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'No rating exists for this booking yet.');
    }
    if (now > existing.editableUntil) {
      throw new ApiException(
        'INVALID_STATE_TRANSITION',
        'The edit window for this rating has closed.',
      );
    }
    const trimmedComment = input.comment?.trim();
    const reopenedFromCompleted =
      existing.followUpStatus === 'COMPLETED' &&
      input.stars <= 3 &&
      input.stars < existing.stars;
    const nextFollowUpStatus: RatingFollowUpStatus =
      existing.followUpStatus === 'COMPLETED'
        ? reopenedFromCompleted
          ? 'PENDING'
          : 'COMPLETED'
        : computeFollowUpStatus(input.stars, trimmedComment);

    const updated = await this.ratings
      .findByIdAndUpdate(
        existing._id,
        {
          $set: {
            stars: input.stars,
            tags: [...new Set(input.tags)],
            ...(trimmedComment ? { comment: trimmedComment } : { comment: undefined }),
            followUpStatus: nextFollowUpStatus,
          },
        },
        { returnDocument: 'after' },
      )
      .lean<StoredRating>()
      .exec();
    if (!updated) throw new ApiException('RESOURCE_NOT_FOUND', 'Rating not found.');
    if (reopenedFromCompleted) {
      await this.connection
        .collection('audit_logs')
        .insertOne({
          action: 'rating.follow-up-reopened',
          entityType: 'rating',
          entityId: existing._id,
          operatorId: existing.operatorId,
          before: {
            stars: existing.stars,
            followUpStatus: existing.followUpStatus,
            followUpNote: existing.followUpNote ?? null,
          },
          after: {
            stars: input.stars,
            followUpStatus: 'PENDING',
          },
          createdAt: now,
        })
        .catch(() => undefined);
    }
    return updated;
  }

  // ----- Public token links (no login required; only hash stored) -----

  private async enforcePublicRateLimit(action: 'read' | 'write', clientIp?: string): Promise<void> {
    if (!clientIp || !this.rateLimiter) return;
    const limit = action === 'read' ? 30 : 15;
    const decision = await this.rateLimiter.hit(
      this.rateLimiter.key('ratings', 'public', action, sha256Hex(clientIp).slice(0, 32)),
      limit,
      60,
    );
    if (!decision.allowed) {
      throw new ApiException('RATE_LIMITED', 'Too many requests. Please wait a moment and try again.');
    }
  }

  /**
   * Issues a random one-booking rating token (192 bits of entropy), storing only its SHA-256
   * hash and an expiry 30 days after the trip. Returns the raw token for the notification link.
   */
  async issuePublicLink(bookingIdText: string, now = new Date()): Promise<string | null> {
    if (!this.ratingLinks || !Types.ObjectId.isValid(bookingIdText)) return null;
    const bookingId = new Types.ObjectId(bookingIdText);
    const booking = await this.bookings
      .findById(bookingId)
      .lean<BookingRow & { _id: Types.ObjectId }>()
      .exec();
    if (!booking) return null;
    const trip = await this.trips
      .findById(booking.tripId)
      .lean<Trip & { _id: Types.ObjectId }>()
      .exec();
    const tripReferenceDate = trip?.arrivalAt ?? trip?.departureAt ?? booking.departureAt ?? now;
    const expiresAt = new Date(
      Math.max(tripReferenceDate.getTime(), now.getTime()) + RATING_LINK_TTL_MS,
    );
    const rawToken = randomBytes(24).toString('base64url');
    const tokenHash = sha256Hex(rawToken);
    await this.ratingLinks
      .findOneAndUpdate(
        { bookingId },
        { $set: { tokenHash, expiresAt } },
        { upsert: true, returnDocument: 'after' },
      )
      .exec();
    return rawToken;
  }

  private async resolvePublicToken(token: string, now: Date) {
    if (!this.ratingLinks || !VALID_PUBLIC_TOKEN.test(token)) return null;
    const link = await this.ratingLinks
      .findOne({ tokenHash: sha256Hex(token) })
      .lean<RatingLink & { _id: Types.ObjectId }>()
      .exec();
    if (!link || now > link.expiresAt) return null;
    const booking = await this.bookings
      .findById(link.bookingId)
      .lean<BookingRow & { _id: Types.ObjectId }>()
      .exec();
    if (!booking) return null;
    const trip = await this.trips
      .findById(booking.tripId)
      .lean<Trip & { _id: Types.ObjectId }>()
      .exec();
    const completed = this.isBookingCompleted(booking, trip, now);
    const { routeName, operatorName } = await this.resolveRouteAndOperator(
      trip,
      booking.operatorId,
    );
    const tripInfo: PublicRatingTripInfo = {
      firstName: firstNameOf(booking.passengers[0]?.name),
      routeName,
      departureAt: (trip?.departureAt ?? booking.departureAt)?.toISOString() ?? null,
      operatorName,
    };
    return { booking, trip, completed, tripInfo };
  }

  private presentPublicState(
    tripInfo: PublicRatingTripInfo,
    completed: boolean,
    existing: StoredRating | null,
    now: Date,
  ): PublicRatingState {
    if (!completed && !existing) {
      return { state: 'TRIP_NOT_FINISHED', trip: tripInfo };
    }
    if (!existing) {
      return { state: 'FORM', trip: tripInfo };
    }
    const canEdit = now <= existing.editableUntil;
    return {
      state: canEdit ? 'RATED' : 'EDIT_EXPIRED',
      trip: tripInfo,
      rating: {
        stars: existing.stars,
        tags: [...existing.tags],
        comment: existing.comment ?? null,
        editableUntil: existing.editableUntil.toISOString(),
        canEdit,
      },
    };
  }

  async getPublicByToken(
    token: string,
    clientIp?: string,
    now = new Date(),
  ): Promise<PublicRatingState> {
    await this.enforcePublicRateLimit('read', clientIp);
    const resolved = await this.resolvePublicToken(token, now);
    if (!resolved) return { state: 'EXPIRED_OR_INVALID' };
    const existing = await this.ratings
      .findOne({ bookingId: resolved.booking._id })
      .lean<StoredRating>()
      .exec();
    return this.presentPublicState(resolved.tripInfo, resolved.completed, existing, now);
  }

  async submitByToken(
    token: string,
    input: RatingInput,
    clientIp?: string,
    now = new Date(),
  ): Promise<PublicRatingState> {
    await this.enforcePublicRateLimit('write', clientIp);
    const resolved = await this.resolvePublicToken(token, now);
    if (!resolved) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'This rating link is invalid or has expired.');
    }
    const created = await this.createRatingForBooking(
      resolved.booking,
      resolved.trip,
      resolved.completed,
      input,
      now,
    );
    return this.presentPublicState(resolved.tripInfo, true, created, now);
  }

  async updateByToken(
    token: string,
    input: RatingInput,
    clientIp?: string,
    now = new Date(),
  ): Promise<PublicRatingState> {
    await this.enforcePublicRateLimit('write', clientIp);
    const resolved = await this.resolvePublicToken(token, now);
    if (!resolved) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'This rating link is invalid or has expired.');
    }
    const updated = await this.updateRatingForBooking(resolved.booking, input, now);
    return this.presentPublicState(resolved.tripInfo, true, updated, now);
  }

  // ----- Operator & Admin list + follow-up -----

  private async filterFor(
    query: RatingsListQuery,
    forcedOperatorId?: Types.ObjectId,
  ): Promise<{ summaryWhere: Record<string, unknown>; listWhere: Record<string, unknown> }> {
    const summaryWhere: Record<string, unknown> = {};
    if (forcedOperatorId) {
      summaryWhere.operatorId = forcedOperatorId;
    } else if (query.operatorId) {
      summaryWhere.operatorId = Types.ObjectId.isValid(query.operatorId)
        ? new Types.ObjectId(query.operatorId)
        : { $in: [] };
    }
    if (query.dashboardCard) {
      // Opened from a dashboard card: the same India days, route and bus as its number
      summaryWhere.createdAt = indiaDayRange(query);
      const { tripId } = await ratingScope(this.connection, query, forcedOperatorId);
      if (tripId) summaryWhere.tripId = tripId;
    } else {
      const range = dayRange({ from: query.from, to: query.to });
      if (range) summaryWhere.createdAt = range;
    }
    const listWhere: Record<string, unknown> = { ...summaryWhere };
    if (query.stars !== undefined) {
      listWhere.stars = query.stars;
    } else if (query.maxStars !== undefined) {
      listWhere.stars = { $lte: query.maxStars };
    }
    if (query.followUpStatus) listWhere.followUpStatus = query.followUpStatus;
    return { summaryWhere, listWhere };
  }

  private async listWithSummary(
    where: { summaryWhere: Record<string, unknown>; listWhere: Record<string, unknown> },
    page: number,
    pageSize: number,
  ): Promise<RatingsListView> {
    const [rows, total, agg] = await Promise.all([
      this.ratings
        .find(where.listWhere)
        .sort({ createdAt: -1, _id: -1 })
        .skip(skipOf({ page, pageSize }))
        .limit(pageSize)
        .lean<StoredRating[]>()
        .exec(),
      this.ratings.countDocuments(where.listWhere),
      this.ratings
        .aggregate<{ _id: number; count: number }>([
          { $match: where.summaryWhere },
          { $group: { _id: '$stars', count: { $sum: 1 } } },
        ])
        .exec(),
    ]);

    const breakdown: RatingSummary['breakdown'] = { '5': 0, '4': 0, '3': 0, '2': 0, '1': 0 };
    let weighted = 0;
    let totalCount = 0;
    for (const bucket of agg) {
      const key = String(bucket._id) as keyof RatingSummary['breakdown'];
      if (key in breakdown) breakdown[key] = bucket.count;
      weighted += bucket._id * bucket.count;
      totalCount += bucket.count;
    }
    const average = totalCount > 0 ? Math.round((weighted / totalCount) * 10) / 10 : null;

    return {
      summary: { average, total: totalCount, breakdown },
      items: await this.presentMany(rows),
      page,
      pageSize,
      total,
    };
  }

  async listForOperator(
    actor: AuthenticatedUserActor,
    query: RatingsListQuery,
  ): Promise<RatingsListView> {
    if (actor.userType !== 'OPERATOR_STAFF' || !actor.operatorId) {
      throw new ApiException('PERMISSION_DENIED', 'Operator account required.');
    }
    const where = await this.filterFor(query, new Types.ObjectId(actor.operatorId));
    return this.listWithSummary(where, query.page, query.pageSize);
  }

  async listForAdmin(
    actor: AuthenticatedUserActor,
    query: RatingsListQuery,
  ): Promise<RatingsListView> {
    if (actor.userType !== 'STAFF') {
      throw new ApiException('PERMISSION_DENIED', 'Only platform staff can view all ratings.');
    }
    const where = await this.filterFor(query);
    const limit = staffOperatorLimit(actor);
    if (limit) {
      // Staff limited to selected operators see only those operators' ratings
      const asked = where.summaryWhere.operatorId;
      const scopedOperator =
        asked instanceof Types.ObjectId
          ? limit.some((id) => id.equals(asked))
            ? asked
            : { $in: [] }
          : asked === undefined
            ? { $in: limit }
            : { $in: [] };
      where.summaryWhere.operatorId = scopedOperator;
      where.listWhere.operatorId = scopedOperator;
    }
    return this.listWithSummary(where, query.page, query.pageSize);
  }

  async getOne(
    actor: AuthenticatedUserActor,
    id: string,
    scope: 'operator' | 'admin',
  ): Promise<RatingView> {
    // Notifications name a rating by its PNR (one rating per booking); the lists use the id
    const filter: Record<string, unknown> = /^[0-9a-f]{24}$/i.test(id)
      ? { _id: new Types.ObjectId(id) }
      : { pnr: id };
    if (scope === 'operator') {
      if (actor.userType !== 'OPERATOR_STAFF' || !actor.operatorId) {
        throw new ApiException('PERMISSION_DENIED', 'Operator account required.');
      }
      filter.operatorId = new Types.ObjectId(actor.operatorId);
    } else if (actor.userType !== 'STAFF') {
      throw new ApiException('PERMISSION_DENIED', 'Staff account required.');
    } else {
      const limit = staffOperatorLimit(actor);
      if (limit) filter.operatorId = { $in: limit };
    }
    const row = await this.ratings.findOne(filter).lean<StoredRating>().exec();
    if (!row) throw new ApiException('RESOURCE_NOT_FOUND', 'Rating not found.');
    return (await this.presentMany([row]))[0] as RatingView;
  }

  async markComplete(
    actor: AuthenticatedUserActor,
    client: ClientRequestInfo,
    id: string,
    note: string | undefined,
    scope: 'operator' | 'admin',
  ): Promise<RatingView> {
    const existing = await this.getOne(actor, id, scope);
    if (existing.followUpStatus === 'NO_FOLLOW_UP_NEEDED') {
      throw new ApiException(
        'INVALID_STATE_TRANSITION',
        'This rating does not need a follow-up.',
      );
    }
    if (existing.followUpStatus === 'COMPLETED') {
      return existing;
    }
    const now = new Date();
    const updated = await this.changes.run<StoredRating>({
      actor,
      client,
      action: 'rating.follow-up-completed',
      entityType: 'rating',
      before: { followUpStatus: existing.followUpStatus },
      ...(note?.trim() ? { reason: note.trim() } : {}),
      operatorIdOf: (record) => record.operatorId,
      apply: async (session) => {
        const row = await this.ratings
          .findOneAndUpdate(
            { _id: new Types.ObjectId(existing.id) },
            {
              $set: {
                followUpStatus: 'COMPLETED',
                followUpCompletedAt: now,
                followUpCompletedBy: new Types.ObjectId(actor.userId),
                ...(note?.trim() ? { followUpNote: note.trim() } : {}),
              },
            },
            { returnDocument: 'after', session },
          )
          .lean<StoredRating>()
          .exec();
        if (!row) throw new ApiException('RESOURCE_NOT_FOUND', 'Rating not found.');
        return row;
      },
      describe: (record) => ({
        followUpStatus: record.followUpStatus,
        stars: record.stars,
        pnr: record.pnr,
      }),
    });
    return (await this.presentMany([updated], now))[0] as RatingView;
  }
}

/**
 * The operators a platform staff member may see: undefined for staff who work across all
 * operators, otherwise the operators of their SELECTED_OPERATORS data scope.
 */
function staffOperatorLimit(actor: AuthenticatedUserActor): Types.ObjectId[] | undefined {
  if (hasPlatformScope(actor)) return undefined;
  return actor.dataScope.operatorIds.filter((id) => Types.ObjectId.isValid(id)).map((id) => new Types.ObjectId(id));
}
