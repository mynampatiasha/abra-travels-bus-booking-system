import { type Model, Types } from 'mongoose';
import { type Trip } from './schemas/trip.schema';

/** What people read for a trip in place of its database id. */
export interface TripLabel {
  tripCode: string | null;
  route: string | null;
  travelDate: string | null;
  busNumber: string | null;
  /** "TRP-1001 · Hyderabad to Bengaluru · 7 Dec 2026", or what of it is known. */
  label: string;
}

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/** `2026-12-07` as `7 Dec 2026`; anything else unchanged. */
export function readableDate(isoDate: string | null | undefined): string | null {
  if (!isoDate) return null;
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(isoDate);
  if (!match) return isoDate;
  const month = MONTHS[Number(match[2]) - 1];
  return month ? `${Number(match[3])} ${month} ${match[1]}` : isoDate;
}

export function tripLabelOf(trip: Partial<Trip> | null | undefined): TripLabel {
  const tripCode = trip?.tripCode?.trim() || null;
  const route = trip?.route?.trim() || null;
  const travelDate = trip?.travelDate ?? null;
  const busNumber = trip?.bus?.registrationNumber?.trim() || null;
  const parts = [tripCode, route, readableDate(travelDate)].filter((p): p is string => !!p);
  return { tripCode, route, travelDate, busNumber, label: parts.length ? parts.join(' · ') : 'Trip' };
}

/** Labels for many trips in one query, by the trip's id text. Unknown ids are left out. */
export async function tripLabels(
  trips: Model<Trip>,
  ids: Array<Types.ObjectId | string | null | undefined>,
): Promise<Map<string, TripLabel>> {
  const wanted = [...new Set(ids.map((id) => (id ? String(id) : '')).filter((id) => Types.ObjectId.isValid(id)))];
  const labels = new Map<string, TripLabel>();
  if (wanted.length === 0) return labels;
  const rows = await trips
    .find(
      { _id: { $in: wanted.map((id) => new Types.ObjectId(id)) } },
      { tripCode: 1, route: 1, travelDate: 1, 'bus.registrationNumber': 1 },
    )
    .lean<Array<Partial<Trip> & { _id: Types.ObjectId }>>()
    .exec();
  for (const row of rows) labels.set(row._id.toHexString(), tripLabelOf(row));
  return labels;
}

/** The trip a person typed: its code (`TRP-1001`), or an id. Null when nothing matches. */
export async function findTripIdByCodeOrId(
  trips: Model<Trip>,
  typed: string | null | undefined,
): Promise<Types.ObjectId | null> {
  const text = typed?.trim();
  if (!text) return null;
  if (Types.ObjectId.isValid(text) && /^[a-f0-9]{24}$/i.test(text)) {
    const byId = await trips.exists({ _id: new Types.ObjectId(text) });
    if (byId) return new Types.ObjectId(text);
  }
  const byCode = await trips
    .findOne({ tripCode: { $regex: `^${text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}$`, $options: 'i' } }, { _id: 1 })
    .lean<{ _id: Types.ObjectId }>()
    .exec();
  return byCode?._id ?? null;
}
