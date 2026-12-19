import { type ClientSession, type Connection, Types } from 'mongoose';
import { type DomainEvent } from '../../events/domain-event.types';
import { type OutboxService } from '../../events/outbox.service';
import {
  ACTIVE_BOOKING_STATUSES,
  bookingContact,
  customerBookingsOnTrip,
  departureWords,
  driverFactsOfTrip,
  LIVE_BOOKING_STATUSES,
  recordBookingEvents,
  type TripPeopleRow,
} from './trip_message_facts';

export * from './trip_message_events';
export {
  ACTIVE_BOOKING_STATUSES,
  customerBookingsOnTrip,
  driverFactsOfTrip,
  LIVE_BOOKING_STATUSES,
};

/*
 * Trip events on the outbox (api-architecture.md "Webhooks out"). A trip change (delayed,
 * cancelled, departed, arrived) is recorded with OutboxService.record in the same transaction as
 * the change. The worker hands it to every handler registered for its type: the event router
 * (customer, driver and operator notices, exactly once, from this one event) and the partner
 * webhooks (one delivery per partner that has live bookings on the trip and subscribed).
 *
 * The partners' bookings are read inside the same transaction and travel with the event as ids
 * only (`partnerBookings`), so a cancellation still reaches the partner even if the refund
 * worker has already cancelled its bookings by the time the event is handled.
 */

/** Trip events a partner can subscribe to. */
export const TRIP_WEBHOOK_EVENTS = [
  'trip.delayed',
  'trip.cancelled',
  'trip.departed',
  'trip.arrived',
] as const;
export type TripWebhookEvent = (typeof TRIP_WEBHOOK_EVENTS)[number];

export interface PartnerBookingRef {
  partnerId: string;
  bookingId: string;
}

interface BookingIdsRow {
  _id: Types.ObjectId;
  partnerId?: Types.ObjectId | null;
}

/** The partner bookings live on a trip right now (read in the caller's transaction). */
export async function partnerBookingsOnTrip(
  connection: Connection,
  tripId: Types.ObjectId,
  session?: ClientSession,
): Promise<PartnerBookingRef[]> {
  const rows = await connection
    .collection<BookingIdsRow>('bookings')
    .find(
      {
        tripId,
        partnerId: { $exists: true, $ne: null },
        status: { $in: [...LIVE_BOOKING_STATUSES] },
      },
      { ...(session ? { session } : {}), projection: { _id: 1, partnerId: 1 } },
    )
    .toArray();
  return rows
    .filter((row) => row.partnerId)
    .map((row) => ({ partnerId: row.partnerId!.toHexString(), bookingId: row._id.toHexString() }));
}

/** The trip events whose payload carries `customerIds` (the router's passenger audience). */
const EVENTS_WITH_CUSTOMERS: ReadonlySet<TripWebhookEvent> = new Set<TripWebhookEvent>([
  'trip.delayed',
  'trip.cancelled',
  'trip.arrived',
]);

/**
 * Records a trip event on the outbox inside `session` (the transaction of the change), with the
 * partner bookings of the trip attached. trip.delayed, trip.cancelled and trip.arrived also carry
 * `customerIds` (the Abra customers of the trip's bookings, CUSTOMER accounts only, never partner
 * ids), so the router tells each passenger once in the app. A delay also records one
 * `booking.trip-delayed` per active customer booking in the same transaction: the WhatsApp and
 * e-mail "bus delayed" message to that booking's contact (router rule with BOOKING_CONTACT).
 * A cancellation does not: the refund worker cancels each booking and its `booking.cancelled`
 * (cancelledBy TRIP_CANCELLED) already sends the trip_cancelled message (contract C22).
 */
export async function recordTripEvent(
  outbox: OutboxService,
  connection: Connection,
  type: TripWebhookEvent,
  tripId: Types.ObjectId,
  payload: Record<string, unknown>,
  session: ClientSession,
): Promise<string> {
  const partnerBookings = await partnerBookingsOnTrip(connection, tripId, session);
  const customerBookings = EVENTS_WITH_CUSTOMERS.has(type)
    ? await customerBookingsOnTrip(
        connection,
        tripId,
        type === 'trip.arrived' ? LIVE_BOOKING_STATUSES : ACTIVE_BOOKING_STATUSES,
        session,
      )
    : [];
  const customerIds = [...new Set(customerBookings.map((row) => row.customerId.toHexString()))];
  // The driver and the reason travel with every trip event, so the driver and the operator can be
  // told too; what the caller sent always wins
  const tripRow = await connection
    .collection<TripPeopleRow>('trips')
    .findOne(
      { _id: tripId },
      { session, projection: { driverId: 1, cancellationReason: 1, delayReason: 1 } },
    )
    .catch(() => null);
  const reason = type === 'trip.cancelled' ? tripRow?.cancellationReason : tripRow?.delayReason;
  const event: DomainEvent = {
    type,
    aggregateType: 'trip',
    aggregateId: tripId.toHexString(),
    payload: {
      ...(await driverFactsOfTrip(connection, tripRow, session)),
      ...(reason ? { reason } : {}),
      ...payload,
      tripId: tripId.toHexString(),
      partnerBookings,
      ...(EVENTS_WITH_CUSTOMERS.has(type) ? { customerIds } : {}),
    },
  };
  const eventId = await outbox.record(event, session);

  if (type === 'trip.delayed' && customerBookings.length > 0) {
    const trip = await connection
      .collection<{ departureAt?: Date; timezone?: string }>('trips')
      .findOne({ _id: tripId }, { session, projection: { departureAt: 1, timezone: 1 } });
    const minutes = Number(payload.delayMinutes ?? payload.minutes);
    const timeZone = trip?.timezone ?? 'Asia/Kolkata';
    const newDepartureTime =
      trip?.departureAt && Number.isFinite(minutes)
        ? departureWords(new Date(trip.departureAt.getTime() + minutes * 60_000), timeZone)
        : '';
    for (const booking of customerBookings) {
      await outbox.record(
        {
          type: 'booking.trip-delayed',
          aggregateType: 'booking',
          aggregateId: booking._id.toHexString(),
          payload: {
            bookingId: booking._id.toHexString(),
            customerId: booking.customerId.toHexString(),
            tripId: tripId.toHexString(),
            tripEventId: eventId,
            ...(typeof payload.operatorId === 'string' ? { operatorId: payload.operatorId } : {}),
            pnr: booking.pnr ?? '',
            route: typeof payload.route === 'string' ? payload.route : '',
            departureText: trip?.departureAt ? departureWords(trip.departureAt, timeZone) : '',
            minutes: Number.isFinite(minutes) ? minutes : '',
            reason: typeof payload.reason === 'string' ? payload.reason : '',
            newDepartureTime,
            ...bookingContact(booking),
          },
        },
        session,
      );
    }
  }
  // Each passenger booking is asked for a rating once the bus has arrived
  if (type === 'trip.arrived') {
    await recordBookingEvents(
      outbox,
      'booking.trip-arrived',
      tripId,
      customerBookings,
      () => ({
        tripEventId: eventId,
        ...(typeof payload.operatorId === 'string' ? { operatorId: payload.operatorId } : {}),
        route: typeof payload.route === 'string' ? payload.route : '',
      }),
      session,
    );
  }
  return eventId;
}

/** `partnerBookings` of an event payload, checked (anything malformed is left out). */
export function partnerBookingsOf(payload: Record<string, unknown>): PartnerBookingRef[] | null {
  const list = payload.partnerBookings;
  if (!Array.isArray(list)) return null;
  return list.filter(
    (item): item is PartnerBookingRef =>
      typeof item === 'object' &&
      item !== null &&
      Types.ObjectId.isValid(String((item as PartnerBookingRef).partnerId)) &&
      Types.ObjectId.isValid(String((item as PartnerBookingRef).bookingId)),
  );
}

/** Booking ids per partner, each once. */
export function bookingIdsByPartner(refs: readonly PartnerBookingRef[]): Map<string, string[]> {
  const byPartner = new Map<string, string[]>();
  for (const ref of refs) {
    const list = byPartner.get(ref.partnerId) ?? [];
    if (!list.includes(ref.bookingId)) list.push(ref.bookingId);
    byPartner.set(ref.partnerId, list);
  }
  return byPartner;
}

export interface TripFacts {
  _id: Types.ObjectId;
  status: string;
  departureAt?: Date;
}

/**
 * What every partner of the trip is told about it: the trip, its new status and the facts of
 * the change (minutes late, when it was cancelled, departed or arrived). Never the operator's or
 * driver's own words, never anything about a booking.
 */
export function tripWebhookFacts(
  type: string,
  payload: Record<string, unknown>,
  trip: TripFacts | null,
): Record<string, unknown> {
  const text = (key: string): string | undefined => {
    const value = payload[key];
    return typeof value === 'string' && value !== '' ? value : undefined;
  };
  const number = (key: string): number | undefined => {
    const value = payload[key];
    return typeof value === 'number' ? value : undefined;
  };
  const facts: Record<string, unknown> = {
    tripId: text('tripId') ?? trip?._id.toHexString() ?? '',
    status: text('status') ?? trip?.status ?? '',
  };
  if (trip?.departureAt) facts.departureAt = trip.departureAt.toISOString();
  const add = (key: string, value: unknown) => {
    if (value !== undefined) facts[key] = value;
  };
  if (type === 'trip.delayed') {
    add('delayMinutes', number('delayMinutes') ?? number('minutes'));
    add('expectedArrivalAt', text('expectedArrivalAt'));
  }
  if (type === 'trip.cancelled') add('cancelledAt', text('cancelledAt'));
  if (type === 'trip.departed') add('departedAt', text('departedAt'));
  if (type === 'trip.arrived') add('arrivedAt', text('arrivedAt'));
  return facts;
}
