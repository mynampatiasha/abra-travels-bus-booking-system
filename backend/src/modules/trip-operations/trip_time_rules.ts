import { ApiException } from '../../common/errors/api-exception';
import { formatIndiaDayTime } from '../../common/format/india-time';

const HOUR_MS = 3_600_000;

/** Boarding opens this long before the planned departure. */
export const BOARDING_OPENS_MS = 3 * HOUR_MS;
/** The bus may leave at most this long before the planned departure. */
export const START_OPENS_MS = 1 * HOUR_MS;
/** Ending this long before the planned arrival is unusual, so the captain is asked to confirm. */
export const END_EARLY_MS = 1 * HOUR_MS;
/** A last known position further than this from the last stop is asked about too. */
export const END_FAR_KM = 10;
/** An older position says nothing about where the bus is now. */
const POSITION_FRESH_MS = 30 * 60_000;

/** Refuses boarding or starting a trip long before its time (a wrong tap on a later trip). */
export function assertNotTooEarly(
  trip: { departureAt?: Date },
  what: 'BOARDING' | 'START',
  now: Date = new Date(),
): void {
  if (!trip.departureAt) return;
  const departure = new Date(trip.departureAt).getTime();
  const opens = new Date(departure - (what === 'BOARDING' ? BOARDING_OPENS_MS : START_OPENS_MS));
  if (now >= opens) return;
  const leaves = formatIndiaDayTime(new Date(departure));
  const from = formatIndiaDayTime(opens);
  throw new ApiException(
    'VALIDATION_FAILED',
    what === 'BOARDING'
      ? `Too early. This trip leaves on ${leaves}. Boarding opens on ${from}.`
      : `Too early. This trip leaves on ${leaves}. You can start it from ${from}.`,
  );
}

export interface EndTripWarning {
  /** Set when it is well before the planned arrival. */
  plannedArrivalText?: string;
  /** Set when the bus was last seen far from the last stop. */
  awayKm?: number;
  lastStop?: string;
}

interface EndTripFacts {
  arrivalAt?: Date;
  delayMinutes?: number;
  droppingPoints?: { name: string; time: Date; location?: { coordinates?: number[] } }[];
}

function kmBetween(aLat: number, aLng: number, bLat: number, bLng: number): number {
  const rad = Math.PI / 180;
  const h =
    Math.sin(((bLat - aLat) * rad) / 2) ** 2 +
    Math.cos(aLat * rad) * Math.cos(bLat * rad) * Math.sin(((bLng - aLng) * rad) / 2) ** 2;
  return 2 * 6371 * Math.asin(Math.min(1, Math.sqrt(h)));
}

/** What to ask the captain about before this trip is ended; undefined when all looks normal. */
export function endTripWarning(
  trip: EndTripFacts,
  position: { latitude: number; longitude: number; recordedAt: Date } | null | undefined,
  now: Date = new Date(),
): EndTripWarning | undefined {
  const warning: EndTripWarning = {};
  if (trip.arrivalAt) {
    const planned = new Date(trip.arrivalAt).getTime() + (trip.delayMinutes ?? 0) * 60_000;
    if (planned - now.getTime() > END_EARLY_MS) {
      warning.plannedArrivalText = formatIndiaDayTime(new Date(planned));
    }
  }
  const last = [...(trip.droppingPoints ?? [])].sort(
    (a, b) => new Date(a.time).getTime() - new Date(b.time).getTime(),
  ).at(-1);
  const [lng, lat] = last?.location?.coordinates ?? [];
  if (
    last &&
    lat !== undefined &&
    lng !== undefined &&
    position &&
    now.getTime() - new Date(position.recordedAt).getTime() <= POSITION_FRESH_MS
  ) {
    const km = kmBetween(position.latitude, position.longitude, lat, lng);
    if (km > END_FAR_KM) {
      warning.awayKm = Math.round(km);
      warning.lastStop = last.name;
    }
  }
  return Object.keys(warning).length ? warning : undefined;
}
