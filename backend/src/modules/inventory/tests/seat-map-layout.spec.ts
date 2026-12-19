import { Types } from 'mongoose';
import { aisleColumnsOf, ladiesOnlySeats, layoutPlaces, placeSeats, SeatLocksService } from '../seat_locks_customer.service';

/*
 * The seat map (GET /trips/:tripId/seats) carries the operator's own layout for drawing, while the
 * women-only seats stay exactly the ones the booking refuses to men.
 */

const tripId = new Types.ObjectId();
const operatorId = new Types.ObjectId();
const layoutId = new Types.ObjectId();

/** The real "2+1 Sleeper Layout" shape: two berths, the walkway, a seat (rows 1-8). */
const map = ['BB_.', 'BB_S'];
const layoutSeats = [
  { seatNumber: '1', deck: 1, row: 0, col: 0, type: 'SLEEPER' },
  { seatNumber: '2', deck: 1, row: 0, col: 1, type: 'SLEEPER' },
  { seatNumber: '3', deck: 1, row: 1, col: 0, type: 'SLEEPER' },
  { seatNumber: '4', deck: 1, row: 1, col: 1, type: 'SLEEPER', isLadies: true },
  { seatNumber: '5', deck: 1, row: 1, col: 3, type: 'SEAT' },
  { seatNumber: 'U1', deck: 2, row: 0, col: 0, type: 'SLEEPER' },
];

function inventory(statuses: Record<string, 'AVAILABLE' | 'BOOKED' | 'BLOCKED'> = {}) {
  return layoutSeats.map((seat) => ({
    _id: new Types.ObjectId(),
    tripId,
    seatNumber: seat.seatNumber,
    // As stored today: every seat LOWER and SEATER, whatever the layout says
    deck: 'LOWER' as const,
    seatType: 'SEATER',
    status: statuses[seat.seatNumber] ?? 'AVAILABLE',
    pricePaise: 80_000,
  }));
}

function service(rows: ReturnType<typeof inventory>, women: string[], ratings: number[] = []) {
  const collections: Record<string, unknown> = {
    trips: {
      findOne: jest.fn(() =>
        Promise.resolve({
          _id: tripId,
          status: 'SCHEDULED',
          departureAt: new Date(Date.now() + 86_400_000),
          operatorId,
          bus: { berthType: 'SEMI_SLEEPER', busTypeKey: 'AC_SEMI_SLEEPER' },
          seatLayoutVersionId: layoutId,
        }),
      ),
    },
    seat_inventory: { find: jest.fn(() => ({ toArray: () => Promise.resolve(rows) })) },
    seat_layouts: { findOne: jest.fn(() => Promise.resolve({ decks: 2, map, upperDeckMap: ['B_.'], seats: layoutSeats })) },
    bookings: {
      find: jest.fn(() => ({
        toArray: () => Promise.resolve([{ passengers: women.map((seatId) => ({ seatId, gender: 'FEMALE', status: 'ACTIVE' })) }]),
      })),
    },
    booking_ratings: {
      aggregate: jest.fn(() => ({
        toArray: () =>
          Promise.resolve(ratings.length ? [{ total: ratings.reduce((a, b) => a + b, 0), count: ratings.length }] : []),
      })),
    },
  };
  const connection = { collection: jest.fn((name: string) => collections[name]) };
  return new SeatLocksService(connection as never, {} as never, {} as never);
}

describe('seat map with the operator layout', () => {
  it('aisleColumnsOf finds the walkway, not the empty places', () => {
    expect(aisleColumnsOf(['BB_.', 'BB_S'])).toEqual({ columns: 4, aisles: [2] });
    expect(aisleColumnsOf(undefined)).toEqual({ columns: 0, aisles: [] });
  });

  it('layoutPlaces needs the layout to name every seat', () => {
    expect(layoutPlaces({ seats: layoutSeats }, [{ id: '1' }, { id: '99' }])).toBeNull();
    expect(layoutPlaces(null, [{ id: '1' }])).toBeNull();
  });

  it('sends the layout deck, row, column, type and ladies mark, keeping fares, ids and derived places', async () => {
    const view = await service(inventory(), []).seatMap(tripId.toHexString());
    const byId = new Map(view.seats.map((seat) => [seat.id, seat]));

    expect(view.layout).toEqual({
      decks: 2,
      columns: { LOWER: 4, UPPER: 3 },
      aisleColumns: { LOWER: [2], UPPER: [1] },
    });
    expect(byId.get('5')?.layout).toEqual({ deck: 'LOWER', row: 1, column: 3, type: 'SEAT', reservedForLadies: false });
    expect(byId.get('4')?.layout?.reservedForLadies).toBe(true);
    expect(byId.get('U1')?.layout?.deck).toBe('UPPER');
    // The seat numbers and fares are the ones the hold and the booking use
    expect(view.seats.map((s) => s.id).sort()).toEqual(layoutSeats.map((s) => s.seatNumber).sort());
    expect(view.seats.every((s) => s.farePaise === 80_000)).toBe(true);
    // The derived places stay as before (partners and the women-only rule use them)
    const derived = placeSeats(inventory() as never, 'SEMI_SLEEPER');
    expect(view.seats.map((s) => [s.id, s.deck, s.row, s.column])).toEqual(derived.map((s) => [s.id, s.deck, s.row, s.column]));
  });

  it('women-only seats are exactly the ones the booking check refuses to men, and the woman\'s seat is marked', async () => {
    const rows = inventory({ '1': 'BOOKED' });
    const view = await service(rows, ['1']).seatMap(tripId.toHexString());

    const booking = await ladiesOnlySeats(
      {
        collection: () => ({
          find: () => ({ toArray: () => Promise.resolve([{ passengers: [{ seatId: '1', gender: 'FEMALE' }] }]) }),
        }),
      } as never,
      tripId,
      placeSeats(rows as never, 'SEMI_SLEEPER'),
    );
    const shown = view.seats.filter((s) => s.status === 'LADIES_ONLY').map((s) => s.id);
    expect(shown).toEqual([...booking].filter((id) => id !== '1'));
    expect(shown.length).toBeGreaterThan(0);
    expect(view.seats.find((s) => s.id === '1')).toMatchObject({ status: 'BOOKED', bookedByWoman: true });
    expect(view.seats.filter((s) => s.bookedByWoman)).toHaveLength(1);
  });

  it('gives the operator rating like the Ratings page: average to one decimal and the count', async () => {
    expect((await service(inventory(), [], [5, 4, 4]).seatMap(tripId.toHexString())).operatorRating).toEqual({
      average: 4.3,
      count: 3,
    });
    expect((await service(inventory(), []).seatMap(tripId.toHexString())).operatorRating).toEqual({ average: null, count: 0 });
  });
});
