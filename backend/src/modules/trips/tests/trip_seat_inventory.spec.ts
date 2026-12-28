import { type Connection, Types } from 'mongoose';
import { insertTripSeats } from '../trip_seat_inventory';

describe('insertTripSeats', () => {
  it('keeps the kind and deck the seat layout stores (SLEEPER, deck 2)', async () => {
    let rows: Array<{ seatNumber: string; deck: string; seatType: string }> = [];
    const connection = {
      collection: () => ({ insertMany: (docs: typeof rows) => ((rows = docs), Promise.resolve()) }),
    } as unknown as Connection;
    const trip = { _id: new Types.ObjectId(), operatorId: new Types.ObjectId() };
    await insertTripSeats(
      connection,
      trip,
      [
        { seatNumber: 'L1', deck: 1, type: 'SLEEPER' },
        { seatNumber: 'U1', deck: 2, type: 'SLEEPER' },
        { seatNumber: '3', deck: 1, type: 'SEAT' },
        { seatNumber: '4' },
      ],
      90_000,
    );
    expect(rows.map((r) => [r.seatNumber, r.deck, r.seatType])).toEqual([
      ['L1', 'LOWER', 'SLEEPER'],
      ['U1', 'UPPER', 'SLEEPER'],
      ['3', 'LOWER', 'SEATER'],
      ['4', 'LOWER', 'SEATER'],
    ]);
  });
});
