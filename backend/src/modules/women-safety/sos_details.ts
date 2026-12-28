import { type Connection, Types } from 'mongoose';
import { cityNamesOf, routeEnds } from '../trips/route_ends';
import { type SosAlert } from './schemas/sos.schema';

export interface SosDetails {
  id: string;
  route?: string;
  operatorName?: string;
  operatorPhone?: string;
  driverName?: string;
  driverPhone?: string;
  /** Where the bus last was; the alert's own position is `latitude` / `longitude`. */
  busLatitude?: number;
  busLongitude?: number;
  busSeenAt?: string;
}

type Row = Record<string, any> & { _id: Types.ObjectId };

async function rowsById(db: Connection, name: string, key: string, ids: Types.ObjectId[]): Promise<Map<string, Row>> {
  if (ids.length === 0) return new Map();
  const rows = await db
    .collection<Row>(name)
    .find({ [key]: { $in: ids } } as never)
    .toArray();
  return new Map(rows.map((row) => [String(row[key]), row]));
}

/** What older alerts saved when the customer had no name on their profile yet. */
const PLACEHOLDER_NAMES = new Set(['', 'customer', 'passenger']);

/** True when the alert holds no real name of the person who raised it. */
export function needsRaiserName(alert: Pick<SosAlert, 'raisedByName'>): boolean {
  return PLACEHOLDER_NAMES.has((alert.raisedByName ?? '').trim().toLowerCase());
}

/** The mobile number typed when booking; empty when the booking has none. */
export function bookingMobile(booking: { contact?: { mobile?: string } } | null | undefined): string {
  return `${booking?.contact?.mobile ?? ''}`.trim();
}

/**
 * The phone of customers whose alert was saved without one, by alert id: the number on their
 * profile, else the one on that alert's own booking. Never another booking's number. Nothing is
 * written, and nothing is returned when it cannot be read.
 */
export async function missingCustomerPhones(
  db: Connection | undefined,
  alerts: readonly SosAlert[],
): Promise<Map<string, string>> {
  const phones = new Map<string, string>();
  const without = alerts.filter((a) => a.raisedBy === 'CUSTOMER' && !a.contactPhone?.trim());
  if (!db || without.length === 0) return phones;
  const read = (name: string, ids: (Types.ObjectId | undefined)[]): Promise<Map<string, Row>> =>
    rowsById(db, name, '_id', ids.filter((id): id is Types.ObjectId => Boolean(id))).catch(() => new Map<string, Row>());
  const [profiles, bookings] = await Promise.all([
    read('users', without.map((a) => a.raisedById)),
    read('bookings', without.map((a) => a.bookingId)),
  ]);
  for (const alert of without) {
    const profile = `${profiles.get(String(alert.raisedById))?.phone ?? ''}`.trim();
    const phone = profile || bookingMobile(bookings.get(String(alert.bookingId)) as { contact?: { mobile?: string } } | undefined);
    if (phone) phones.set(String(alert._id), phone);
  }
  return phones;
}

/**
 * Adds what a safety officer needs to act: route, operator, driver and where the bus is.
 * If any of it cannot be read, the alerts are still returned.
 */
export async function withSosDetails(db: Connection | undefined, alerts: SosAlert[]): Promise<(SosAlert & SosDetails)[]> {
  const phones = await missingCustomerPhones(db, alerts).catch(() => new Map<string, string>());
  const base = alerts.map((alert) => {
    const phone = phones.get(String(alert._id));
    return { ...alert, ...(phone ? { contactPhone: phone } : {}), id: String(alert._id) };
  });
  if (!db || alerts.length === 0) return base;
  try {
    const ids = (list: (Types.ObjectId | undefined | null)[]) => list.filter((id): id is Types.ObjectId => Boolean(id));
    const trips = await rowsById(db, 'trips', '_id', ids(alerts.map((a) => a.tripId)));
    const tripList = [...trips.values()];
    const [operators, crew, positions, cities] = await Promise.all([
      rowsById(db, 'operators', '_id', ids(alerts.map((a) => a.operatorId))),
      rowsById(db, 'operator_crew', '_id', ids(tripList.map((t) => t.driverId))),
      rowsById(db, 'live_tracking', 'tripId', ids(alerts.map((a) => a.tripId))),
      cityNamesOf(db, tripList as unknown as Parameters<typeof cityNamesOf>[1]),
    ]);
    // Older trips hold the driver's user id instead of the crew record's id
    const users = await rowsById(
      db,
      'users',
      '_id',
      ids(tripList.map((t) => t.driverId)).filter((id) => !crew.has(String(id))),
    );
    // Alerts saved with only "Customer": today's profile name, else the first passenger on the booking
    const unnamed = alerts.filter(needsRaiserName);
    const [raisers, bookings] = await Promise.all([
      rowsById(db, 'users', '_id', ids(unnamed.map((a) => a.raisedById))),
      rowsById(db, 'bookings', '_id', ids(unnamed.map((a) => a.bookingId))),
    ]);
    const realName = (alert: SosAlert): string | undefined => {
      if (!needsRaiserName(alert)) return undefined;
      const profile = `${raisers.get(String(alert.raisedById))?.name ?? ''}`.trim();
      if (profile) return profile;
      const passengers = bookings.get(String(alert.bookingId))?.passengers;
      const first = Array.isArray(passengers) ? `${passengers[0]?.name ?? ''}`.trim() : '';
      return first || undefined;
    };
    return base.map((alert) => {
      const trip = trips.get(String(alert.tripId));
      const operator = operators.get(String(alert.operatorId));
      const driver = crew.get(String(trip?.driverId)) ?? users.get(String(trip?.driverId));
      const position = positions.get(String(alert.tripId));
      const ends = trip ? routeEnds(trip as unknown as Parameters<typeof routeEnds>[0], cities) : undefined;
      const name = realName(alert);
      return {
        ...alert,
        ...(name ? { raisedByName: name } : {}),
        route: ends?.from && ends.to ? `${ends.from} to ${ends.to}` : undefined,
        operatorName: operator?.displayName || operator?.companyName,
        operatorPhone: operator?.contact?.supportPhone,
        driverName: trip?.driverName || driver?.name,
        driverPhone: driver?.phone,
        busLatitude: position?.latitude,
        busLongitude: position?.longitude,
        busSeenAt: position?.recordedAt ? new Date(position.recordedAt).toISOString() : undefined,
      };
    });
  } catch {
    return base;
  }
}
