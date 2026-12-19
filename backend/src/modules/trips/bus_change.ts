/*
 * The rules for putting another bus on a trip that is already on sale. Tickets name seat numbers,
 * so every sold or blocked seat must exist on the new bus as the same kind of seat.
 */

export interface LayoutSeat {
  seatNumber: string;
  seatType?: string;
  type?: string;
}

export interface HeldSeat {
  seatNumber: string;
  status: string;
  lock?: { expiresAt?: Date } | null;
}

/** A berth or a chair: all that matters to someone who bought the seat number. */
const kindOf = (seat: LayoutSeat | undefined): 'SLEEPER' | 'SEAT' =>
  /sleeper/i.test(seat?.seatType ?? seat?.type ?? '') ? 'SLEEPER' : 'SEAT';

/** Why the bus cannot be changed now, in words for the operator; null when it can. */
export function busChangeProblem(
  inventory: readonly HeldSeat[],
  oldSeats: readonly LayoutSeat[],
  newSeats: readonly LayoutSeat[],
  now: Date = new Date(),
): string | null {
  if (newSeats.length === 0) return 'The new bus has no seat layout.';
  const paying = inventory.some(
    (seat) => seat.status === 'LOCKED' && (seat.lock?.expiresAt?.getTime() ?? 0) > now.getTime(),
  );
  if (paying) return 'Someone is paying for a seat right now. Try again in a few minutes.';

  const before = new Map(oldSeats.map((seat) => [seat.seatNumber, seat]));
  const after = new Map(newSeats.map((seat) => [seat.seatNumber, seat]));
  const lost = inventory
    .filter((seat) => seat.status === 'BOOKED' || seat.status === 'BLOCKED')
    .filter((seat) => {
      const replacement = after.get(seat.seatNumber);
      if (!replacement) return true;
      const original = before.get(seat.seatNumber);
      return original !== undefined && kindOf(original) !== kindOf(replacement);
    })
    .map((seat) => seat.seatNumber);
  return lost.length > 0
    ? `The new bus does not have the same sold or blocked seats: ${lost.join(', ')}. Pick a bus with these seats.`
    : null;
}
