import { type ClientSession, type Connection, Types } from 'mongoose';
import { type OutboxService } from '../../events/outbox.service';

/* The facts a trip's messages are written from: its bookings, their contacts and its driver. */

/** Booking states that count as "travelling on the trip" for a trip event. */
export const LIVE_BOOKING_STATUSES = ['CONFIRMED', 'PARTIALLY_CANCELLED', 'COMPLETED'] as const;

/** Booking states whose passengers are told about a delay or a cancellation (not yet travelled). */
export const ACTIVE_BOOKING_STATUSES = ['CONFIRMED', 'PARTIALLY_CANCELLED'] as const;

export interface CustomerBookingRow {
  _id: Types.ObjectId;
  customerId: Types.ObjectId;
  pnr?: string;
  contact?: { mobile?: string; email?: string };
  boardingPointId?: string;
  passengers?: Array<{ name?: string; status?: string; seatId?: string }>;
}

/**
 * The Abra customers' own bookings on a trip in the given states (read in the caller's
 * transaction): never partner bookings (a partner tells its own travellers, contract C37), and
 * only bookings whose buyer is a CUSTOMER account, so a partner id can never become a recipient.
 */
export async function customerBookingsOnTrip(
  connection: Connection,
  tripId: Types.ObjectId,
  statuses: readonly string[],
  session?: ClientSession,
): Promise<CustomerBookingRow[]> {
  const options = session ? { session } : {};
  const rows = await connection
    .collection<CustomerBookingRow & { partnerId?: Types.ObjectId | null; channel?: string }>(
      'bookings',
    )
    .find(
      {
        tripId,
        status: { $in: [...statuses] },
        $and: [
          { $or: [{ partnerId: { $exists: false } }, { partnerId: null }] },
          { channel: { $ne: 'PARTNER_API' } },
        ],
      },
      {
        ...options,
        projection: {
          _id: 1,
          customerId: 1,
          pnr: 1,
          contact: 1,
          passengers: 1,
          boardingPointId: 1,
        },
      },
    )
    .toArray();
  if (rows.length === 0) return [];
  const customerIds = [...new Set(rows.map((row) => row.customerId.toHexString()))].map(
    (id) => new Types.ObjectId(id),
  );
  const customers = await connection
    .collection<{ _id: Types.ObjectId; userType?: string }>('users')
    .find(
      { _id: { $in: customerIds }, userType: 'CUSTOMER' },
      { ...options, projection: { _id: 1 } },
    )
    .toArray();
  const isCustomer = new Set(customers.map((user) => user._id.toHexString()));
  return rows.filter((row) => isCustomer.has(row.customerId.toHexString()));
}

/** The person a booking's own message goes to. */
export function bookingContact(booking: CustomerBookingRow): Record<string, string> {
  const mobile = booking.contact?.mobile ?? '';
  return {
    contactName:
      booking.passengers?.find((p) => p.status !== 'CANCELLED')?.name ??
      booking.passengers?.[0]?.name ??
      'Customer',
    // WhatsApp needs the country code: the booking holds the ten digit Indian number
    ...(mobile ? { contactPhone: mobile.startsWith('+') ? mobile : `+91${mobile}` } : {}),
    ...(booking.contact?.email ? { contactEmail: booking.contact.email } : {}),
  };
}

/** One `booking.*` event per booking, so each booking's contact gets their own message. */
export async function recordBookingEvents(
  outbox: OutboxService,
  type: 'booking.boarding-started' | 'booking.trip-started' | 'booking.trip-arrived',
  tripId: Types.ObjectId,
  bookings: readonly CustomerBookingRow[],
  payload: (booking: CustomerBookingRow) => Record<string, unknown>,
  session: ClientSession,
): Promise<void> {
  for (const booking of bookings) {
    await outbox.record(
      {
        type,
        aggregateType: 'booking',
        aggregateId: booking._id.toHexString(),
        payload: {
          bookingId: booking._id.toHexString(),
          customerId: booking.customerId.toHexString(),
          tripId: tripId.toHexString(),
          pnr: booking.pnr ?? '',
          ...payload(booking),
          ...bookingContact(booking),
        },
      },
      session,
    );
  }
}

/** A phone number with its country code (the crew's numbers are saved as ten digits). */
function withCountryCode(phone: string): string {
  const trimmed = phone.trim();
  if (!trimmed) return '';
  return trimmed.startsWith('+') ? trimmed : `+91${trimmed.replace(/\D/g, '')}`;
}

export interface TripPeopleRow {
  driverId?: Types.ObjectId;
  cancellationReason?: string;
  delayReason?: string;
}

/**
 * Who drives the trip, so the driver's messages and app notices can be sent: `driverId` is the
 * driver's sign-in account (when the crew record has one), `driverName` and `driverPhone` come from
 * the crew record. Never throws: a trip without a known driver simply tells no driver.
 */
export async function driverFactsOfTrip(
  connection: Connection,
  trip: TripPeopleRow | null,
  session?: ClientSession,
): Promise<Record<string, string>> {
  if (!trip?.driverId) return {};
  try {
    const crew = await connection
      .collection<{ _id: Types.ObjectId; name?: string; phone?: string; userId?: Types.ObjectId }>(
        'operator_crew',
      )
      .findOne(
        { _id: trip.driverId },
        { ...(session ? { session } : {}), projection: { name: 1, phone: 1, userId: 1 } },
      );
    // Older trips may hold the driver's own user id instead of the crew record's
    const userId = crew?.userId ?? (crew ? undefined : trip.driverId);
    return {
      ...(userId ? { driverId: userId.toHexString() } : {}),
      ...(crew?.name ? { driverName: crew.name } : {}),
      ...(crew?.phone ? { driverPhone: withCountryCode(crew.phone) } : {}),
    };
  } catch {
    return {};
  }
}

/** "12 Jan, 10:30 pm" in the trip's time zone (the words of the customer messages). */
export function departureWords(at: Date, timeZone: string): string {
  return new Intl.DateTimeFormat('en-IN', {
    day: 'numeric',
    month: 'short',
    hour: 'numeric',
    minute: '2-digit',
    hour12: true,
    timeZone,
  }).format(at);
}
