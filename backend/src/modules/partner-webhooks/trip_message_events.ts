import { type ClientSession, type Connection, type Types } from 'mongoose';
import { type OutboxService } from '../../events/outbox.service';
import {
  ACTIVE_BOOKING_STATUSES,
  bookingContact,
  customerBookingsOnTrip,
  departureWords,
  driverFactsOfTrip,
  recordBookingEvents,
  type TripPeopleRow,
} from './trip_message_facts';

/*
 * Message events about a trip, each recorded on the outbox inside the transaction of the change:
 * boarding and departure, the operator and the driver, reminders, and a change of bus.
 */

/**
 * Records one per-booking message event (`booking.boarding-started` or `booking.trip-started`) for
 * every active customer booking, inside the transaction that changes the trip's status (the app
 * notice comes from the trip event itself).
 */
async function recordStatusMessages(
  outbox: OutboxService,
  connection: Connection,
  type: 'booking.boarding-started' | 'booking.trip-started',
  tripId: Types.ObjectId,
  session: ClientSession,
): Promise<void> {
  const bookings = await customerBookingsOnTrip(
    connection,
    tripId,
    ACTIVE_BOOKING_STATUSES,
    session,
  );
  if (bookings.length === 0) return;
  const trip = await connection
    .collection<{
      operatorId?: Types.ObjectId;
      route?: string;
      bus?: { registrationNumber?: string };
      boardingPoints?: Array<{ pointId: Types.ObjectId; name?: string }>;
    }>('trips')
    .findOne(
      { _id: tripId },
      { session, projection: { operatorId: 1, route: 1, bus: 1, boardingPoints: 1 } },
    );
  await recordBookingEvents(
    outbox,
    type,
    tripId,
    bookings,
    (booking) => ({
      ...(trip?.operatorId ? { operatorId: trip.operatorId.toHexString() } : {}),
      route: trip?.route ?? '',
      busRegistration: trip?.bus?.registrationNumber ?? 'Bus',
      boardingPoint:
        trip?.boardingPoints?.find(
          (p) => p.pointId.toHexString() === String(booking.boardingPointId),
        )?.name ?? 'your boarding point',
      seatsText: (booking.passengers ?? [])
        .filter((p) => p.status !== 'CANCELLED')
        .map((p) => p.seatId)
        .join(', '),
    }),
    session,
  );
}

/** Records the "boarding has started" message of every active customer booking. */
export function recordBoardingMessages(
  outbox: OutboxService,
  connection: Connection,
  tripId: Types.ObjectId,
  session: ClientSession,
): Promise<void> {
  return recordStatusMessages(outbox, connection, 'booking.boarding-started', tripId, session);
}

/** Records the "your bus has started" message of every active customer booking. */
export function recordTripStartedMessages(
  outbox: OutboxService,
  connection: Connection,
  tripId: Types.ObjectId,
  session: ClientSession,
): Promise<void> {
  return recordStatusMessages(outbox, connection, 'booking.trip-started', tripId, session);
}

/**
 * Records an event about the trip's operator or driver (`trip.published`, `trip.driver-assigned`,
 * `trip.driver-changed`) inside the transaction of the change. The facts are read from the trip as
 * saved: route, departure, bus, and the driver's account, name and phone.
 */
export async function recordTripPeopleEvent(
  outbox: OutboxService,
  connection: Connection,
  type: 'trip.published' | 'trip.driver-assigned' | 'trip.driver-changed',
  tripId: Types.ObjectId,
  session: ClientSession,
): Promise<void> {
  const trip = await connection
    .collection<
      TripPeopleRow & {
        operatorId?: Types.ObjectId;
        route?: string;
        departureAt?: Date;
        timezone?: string;
        bus?: { registrationNumber?: string };
        driverName?: string;
      }
    >('trips')
    .findOne(
      { _id: tripId },
      {
        session,
        projection: {
          operatorId: 1,
          route: 1,
          departureAt: 1,
          timezone: 1,
          bus: 1,
          driverId: 1,
          driverName: 1,
        },
      },
    );
  if (!trip?.operatorId) return;
  const driver = await driverFactsOfTrip(connection, trip, session);
  const operator = await connection
    .collection<{ companyName?: string }>('operators')
    .findOne({ _id: trip.operatorId }, { session, projection: { companyName: 1 } });
  await outbox.record(
    {
      type,
      aggregateType: 'trip',
      aggregateId: tripId.toHexString(),
      payload: {
        tripId: tripId.toHexString(),
        operatorId: trip.operatorId.toHexString(),
        ...(operator?.companyName ? { operatorName: operator.companyName } : {}),
        route: trip.route ?? '',
        departureText: trip.departureAt
          ? departureWords(trip.departureAt, trip.timezone ?? 'Asia/Kolkata')
          : '',
        busRegistration: trip.bus?.registrationNumber ?? '',
        ...(trip.driverName ? { driverName: trip.driverName } : {}),
        ...driver,
      },
    },
    session,
  );
}

/**
 * Records `booking.reminder` for every active customer booking of a trip that has not had this
 * reminder yet, and marks the booking in the same transaction, so a reminder is sent once.
 * @returns how many reminders were recorded
 */
export async function recordReminderMessages(
  outbox: OutboxService,
  connection: Connection,
  tripId: Types.ObjectId,
  reminder: '24H' | '2H',
  session: ClientSession,
): Promise<number> {
  const bookings = await customerBookingsOnTrip(
    connection,
    tripId,
    ACTIVE_BOOKING_STATUSES,
    session,
  );
  if (bookings.length === 0) return 0;
  const trip = await connection
    .collection<
      TripPeopleRow & {
        operatorId?: Types.ObjectId;
        route?: string;
        departureAt?: Date;
        timezone?: string;
        driverName?: string;
        bus?: { registrationNumber?: string };
        boardingPoints?: Array<{ pointId: Types.ObjectId; name?: string }>;
      }
    >('trips')
    .findOne({ _id: tripId }, { session });
  if (!trip?.departureAt) return 0;
  const driver = await driverFactsOfTrip(connection, trip, session);
  const departs = departureWords(trip.departureAt, trip.timezone ?? 'Asia/Kolkata');
  let recorded = 0;
  for (const booking of bookings) {
    const claimed = await connection
      .collection('bookings')
      .updateOne(
        { _id: booking._id, remindersSent: { $ne: reminder } },
        { $addToSet: { remindersSent: reminder } },
        { session },
      );
    if (claimed.modifiedCount !== 1) continue;
    await outbox.record(
      {
        type: 'booking.reminder',
        aggregateType: 'booking',
        aggregateId: booking._id.toHexString(),
        payload: {
          reminder,
          bookingId: booking._id.toHexString(),
          customerId: booking.customerId.toHexString(),
          tripId: tripId.toHexString(),
          ...(trip.operatorId ? { operatorId: trip.operatorId.toHexString() } : {}),
          pnr: booking.pnr ?? '',
          route: trip.route ?? '',
          departureTime: departs,
          departureText: departs,
          busRegistration: trip.bus?.registrationNumber ?? '',
          driverName: driver.driverName ?? trip.driverName ?? '',
          driverPhone: driver.driverPhone ?? '',
          boardingPoint:
            trip.boardingPoints?.find(
              (p) => p.pointId.toHexString() === String(booking.boardingPointId),
            )?.name ?? 'your boarding point',
          seatsText: (booking.passengers ?? [])
            .filter((p) => p.status !== 'CANCELLED')
            .map((p) => p.seatId)
            .join(', '),
          ...bookingContact(booking),
        },
      },
      session,
    );
    recorded += 1;
  }
  return recorded;
}

/**
 * Records `booking.bus-changed` for every active customer booking, inside the transaction that puts
 * another bus on the trip: the contact gets the new bus and an updated ticket.
 */
export async function recordBusChangedMessages(
  outbox: OutboxService,
  connection: Connection,
  tripId: Types.ObjectId,
  session: ClientSession,
): Promise<void> {
  const bookings = await customerBookingsOnTrip(
    connection,
    tripId,
    ACTIVE_BOOKING_STATUSES,
    session,
  );
  if (bookings.length === 0) return;
  const trip = await connection
    .collection<{
      operatorId?: Types.ObjectId;
      route?: string;
      departureAt?: Date;
      timezone?: string;
      bus?: { registrationNumber?: string; busTypeName?: string };
    }>('trips')
    .findOne({ _id: tripId }, { session });
  for (const booking of bookings) {
    await outbox.record(
      {
        type: 'booking.bus-changed',
        aggregateType: 'booking',
        aggregateId: booking._id.toHexString(),
        payload: {
          bookingId: booking._id.toHexString(),
          customerId: booking.customerId.toHexString(),
          tripId: tripId.toHexString(),
          ...(trip?.operatorId ? { operatorId: trip.operatorId.toHexString() } : {}),
          pnr: booking.pnr ?? '',
          route: trip?.route ?? '',
          departureText: trip?.departureAt
            ? departureWords(trip.departureAt, trip.timezone ?? 'Asia/Kolkata')
            : '',
          busRegistration: trip?.bus?.registrationNumber ?? '',
          busTypeLabel: trip?.bus?.busTypeName ?? '',
          seatsText: (booking.passengers ?? [])
            .filter((p) => p.status !== 'CANCELLED')
            .map((p) => p.seatId)
            .join(', '),
          ...bookingContact(booking),
        },
      },
      session,
    );
  }
}
