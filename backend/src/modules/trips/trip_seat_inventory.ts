import { type ClientSession, type Connection, type Types } from 'mongoose';

/*
 * The seats customers choose from (`seat_inventory`), made when a trip goes on sale. The operator's
 * Publish and the admin's Publish both use this, so a trip on sale always has its seats.
 */

interface LayoutSeatRow {
  seatNumber: string;
  /** 1 and 2 as the seat layout stores it, or LOWER and UPPER. */
  deck?: string | number;
  /** SEAT or SLEEPER, as the seat layout stores it. */
  type?: string;
  seatType?: string;
}

const isUpper = (deck: string | number | undefined) => deck === 2 || deck === 'UPPER';

function seatTypeOf(seat: LayoutSeatRow): string {
  return seat.seatType ?? (seat.type === 'SLEEPER' ? 'SLEEPER' : 'SEATER');
}

/** The seats of a bus's seat layout; empty when there is no layout or nothing is drawn in it. */
export async function layoutSeatsOf(
  connection: Connection,
  layoutVersionId: Types.ObjectId | undefined,
  session?: ClientSession,
): Promise<LayoutSeatRow[]> {
  if (!layoutVersionId) return [];
  const layout = await connection
    .collection('seat_layouts')
    .findOne<{ seats?: LayoutSeatRow[] }>(
      { _id: layoutVersionId },
      { ...(session ? { session } : {}) },
    );
  return layout?.seats ?? [];
}

/** Makes one available seat for each of `seats` on the trip. */
export async function insertTripSeats(
  connection: Connection,
  trip: { _id: Types.ObjectId; operatorId: Types.ObjectId },
  seats: readonly LayoutSeatRow[],
  pricePaise: number,
  session?: ClientSession,
): Promise<void> {
  if (seats.length === 0) return;
  const now = new Date();
  await connection.collection('seat_inventory').insertMany(
    seats.map((seat) => ({
      tripId: trip._id,
      operatorId: trip.operatorId,
      seatNumber: seat.seatNumber,
      deck: isUpper(seat.deck) ? 'UPPER' : 'LOWER',
      seatType: seatTypeOf(seat),
      status: 'AVAILABLE',
      pricePaise,
      createdAt: now,
      updatedAt: now,
    })),
    { ...(session ? { session } : {}) },
  );
}

/** The seat counts of a trip that has just gone on sale. */
export function allSeatsFree(total: number) {
  return { total, available: total, locked: 0, booked: 0, blocked: 0 };
}
