import { type Connection, Types } from 'mongoose';
import { BookingListQueryDto } from '../../bookings/bookings_admin_manage';
import {
  dashboardBookings,
  type DashboardScope,
  dashboardTrips,
  indiaDayRange,
  paymentScope,
  refundScope,
} from '../dashboard_scope';

/*
 * What a dashboard card counted and what the page it opens lists come from the same conditions.
 * Here those conditions are applied to a few records made by hand, with bookings a minute before
 * and after midnight in India.
 */

type Doc = Record<string, unknown>;

const same = (a: unknown, b: unknown): boolean =>
  a instanceof Types.ObjectId && b instanceof Types.ObjectId ? a.equals(b) : a === b;

function matches(doc: Doc, filter: Doc): boolean {
  return Object.entries(filter).every(([key, want]) => {
    if (key === '$or') return (want as Doc[]).some((f) => matches(doc, f));
    if (key === '$and') return (want as Doc[]).every((f) => matches(doc, f));
    const value = key.split('.').reduce<unknown>((at, part) => (at as Doc | undefined)?.[part], doc);
    const isOps =
      want !== null && typeof want === 'object' && !(want instanceof Types.ObjectId) && !(want instanceof Date);
    if (!isOps) return same(value, want);
    return Object.entries(want as Doc).every(([op, arg]) => {
      switch (op) {
        case '$in':
          return (arg as unknown[]).some((x) => same(x, value));
        case '$ne':
          return !same(value, arg);
        case '$gt':
          return (value as number) > (arg as number);
        case '$gte':
          return (value as Date) >= (arg as Date);
        case '$lt':
          return (value as Date) < (arg as Date);
        case '$exists':
          return (value !== undefined) === arg;
        case '$size':
          return (value as unknown[] | undefined)?.length === arg;
        case '$elemMatch':
          return ((value as Doc[] | undefined) ?? []).some((item) => matches(item, arg as Doc));
        default:
          throw new Error(`The test does not know ${op}`);
      }
    });
  });
}

const now = new Date('2026-12-26T06:00:00.000Z');
const operatorA = new Types.ObjectId();
const operatorB = new Types.ObjectId();
const routeA = new Types.ObjectId();
const routeB = new Types.ObjectId();
const busA = new Types.ObjectId();
const busB = new Types.ObjectId();

const trip = (over: Doc = {}): Doc => ({
  _id: new Types.ObjectId(),
  operatorId: operatorA,
  routeId: routeA,
  busId: busA,
  status: 'SCHEDULED',
  departureAt: new Date('2026-12-20T10:00:00.000Z'),
  seatCounts: { booked: 10, total: 40 },
  bus: { busTypeKey: 'AC_SLEEPER', busTypeName: 'AC Sleeper', isAc: true, berthType: 'SLEEPER' },
  ...over,
});
const seater = { busTypeKey: 'NON_AC_SEATER', busTypeName: 'Non-AC Seater', isAc: false, berthType: 'SEATER' };

const tripA = trip();
const tripB = trip({ operatorId: operatorB, routeId: routeB, busId: busB, bus: seater });

const booking = (createdAt: string, over: Doc = {}): Doc => ({
  _id: new Types.ObjectId(),
  operatorId: operatorA,
  tripId: tripA._id,
  status: 'CONFIRMED',
  passengers: [{ status: 'CONFIRMED' }],
  createdAt: new Date(createdAt),
  ...over,
});

const beforeMidnight = booking('2026-12-19T18:29:00.000Z'); // 19 Dec 11:59 pm in India
const afterMidnight = booking('2026-12-19T18:31:00.000Z'); // 20 Dec 12:01 am in India
const lastMinute = booking('2026-12-20T18:29:00.000Z'); // 20 Dec 11:59 pm in India
const ofB = booking('2026-12-20T08:00:00.000Z', { operatorId: operatorB, tripId: tripB._id });
const cancelledInFull = booking('2026-12-20T09:00:00.000Z', { passengers: [{ status: 'CANCELLED' }] });
const partCancelled = booking('2026-12-20T09:00:00.000Z', {
  status: 'PARTIALLY_CANCELLED',
  passengers: [{ status: 'CANCELLED' }, { status: 'CONFIRMED' }],
});
const refunded = booking('2026-12-20T09:30:00.000Z', { status: 'REFUNDED', passengers: [{ status: 'CANCELLED' }] });
const unpaid = booking('2026-12-20T09:00:00.000Z', { status: 'PAYMENT_PENDING' });
const bookings = [beforeMidnight, afterMidnight, lastMinute, ofB, cancelledInFull, partCancelled, refunded, unpaid];

const collections: Record<string, Doc[]> = { trips: [tripA, tripB], bookings };
const connection = {
  collection: (name: string) => ({
    find: (filter: Doc) => ({
      toArray: () => Promise.resolve((collections[name] ?? []).filter((d) => matches(d, filter))),
    }),
  }),
} as unknown as Connection;

const day20: DashboardScope = { from: '2026-12-20', to: '2026-12-20' };
const found = async (scope: DashboardScope, onlyOperator?: Types.ObjectId): Promise<Doc[]> => {
  const filter = await dashboardBookings(connection, scope, onlyOperator, now);
  return bookings.filter((b) => matches(b, filter));
};

describe('the days of a dashboard', () => {
  it('are India days, midnight to midnight', () => {
    expect(indiaDayRange(day20, now)).toEqual({
      $gte: new Date('2026-12-19T18:30:00.000Z'),
      $lt: new Date('2026-12-20T18:30:00.000Z'),
    });
  });

  it('end now when the last day is today, and have no start for all time', () => {
    expect(indiaDayRange({ from: '2026-12-26', to: '2026-12-26' }, now)).toEqual({
      $gte: new Date('2026-12-25T18:30:00.000Z'),
      $lt: now,
    });
    expect(indiaDayRange({}, now)).toEqual({ $lt: now });
  });
});

describe('the bookings behind a card', () => {
  it('of the admin are the paid ones of that India day that still stand', async () => {
    expect(await found(day20)).toEqual([afterMidnight, lastMinute, ofB, partCancelled]);
  });

  it('of the operator are all its own paid ones, cancelled ones too', async () => {
    expect(await found(day20, operatorA)).toEqual([
      afterMidnight,
      lastMinute,
      cancelledInFull,
      partCancelled,
      refunded,
    ]);
  });

  it('follow every filter', async () => {
    const onlyB: DashboardScope[] = [
      { operatorId: String(operatorB) },
      { routeId: String(routeB) },
      { busId: String(busB) },
      { busType: 'NON_AC_SEATER' },
      { busType: 'Non-AC Seater' },
    ];
    for (const filter of onlyB) expect(await found({ ...day20, ...filter })).toEqual([ofB]);
    expect(await found({ ...day20, operatorId: String(operatorA), routeId: String(routeB) })).toEqual([]);
  });

  it('never leave the signed-in operator, whatever the address asks for', async () => {
    const rows = await found({ ...day20, operatorId: String(operatorB) }, operatorA);
    expect(rows.every((b) => (b.operatorId as Types.ObjectId).equals(operatorA))).toBe(true);
  });
});

describe('the trips behind a card', () => {
  const left = trip({ departureAt: new Date('2026-12-19T18:31:00.000Z') });
  const cancelled = trip({ status: 'CANCELLED' });
  const noSeats = trip({ seatCounts: { booked: 0, total: 0 } });
  const laterToday = trip({ departureAt: new Date('2026-12-26T12:00:00.000Z') });
  const nextWeek = trip({ departureAt: new Date('2027-01-05T12:00:00.000Z') });
  const draft = trip({ status: 'DRAFT', departureAt: new Date('2026-12-26T12:00:00.000Z') });
  const all = [left, cancelled, noSeats, laterToday, nextWeek, draft, tripB];
  const of = (scope: DashboardScope): Doc[] => all.filter((t) => matches(t, dashboardTrips(scope, undefined, now)));

  it('left in the period and were not cancelled', () => {
    expect(of({ ...day20, dashboardCard: 'trips' })).toEqual([left, noSeats, tripB]);
    expect(of({ ...day20, dashboardCard: 'occupancy' })).toEqual([left, tripB]);
    expect(of({ ...day20, dashboardCard: 'trips', busId: String(busB) })).toEqual([tripB]);
  });

  it('of Upcoming are on sale and leave in the next 7 days', () => {
    expect(of({ dashboardCard: 'upcoming' })).toEqual([laterToday]);
  });
});

describe('old trips nobody started or ended', () => {
  const at = (iso: string, status: string): Doc =>
    trip({ status, departureAt: new Date(iso), arrivalAt: new Date(new Date(iso).getTime() + 8 * 3_600_000) });
  const neverStarted = at('2026-12-24T12:00:00.000Z', 'SCHEDULED');
  const neverEnded = at('2026-12-22T12:00:00.000Z', 'IN_TRANSIT');
  const runningLate = at('2026-12-25T16:00:00.000Z', 'IN_TRANSIT');
  const ended = at('2026-12-22T12:00:00.000Z', 'ARRIVED');
  const cancelled = at('2026-12-22T12:00:00.000Z', 'CANCELLED');
  const oldDraft = at('2026-12-22T12:00:00.000Z', 'DRAFT');
  const toCome = at('2026-12-28T12:00:00.000Z', 'SCHEDULED');
  const all = [neverStarted, neverEnded, runningLate, ended, cancelled, oldDraft, toCome];

  it('are counted; running, ended, cancelled, draft and coming trips are not', () => {
    const where = dashboardTrips({ dashboardCard: 'forgotten' }, undefined, now);
    expect(all.filter((t) => matches(t, where))).toEqual([neverStarted, neverEnded]);
  });

  it('are kept to the operator', () => {
    const where = dashboardTrips({ dashboardCard: 'forgotten' }, operatorB, now);
    expect(all.filter((t) => matches(t, where))).toEqual([]);
  });
});

describe('refunds and payments', () => {
  it('are found through the booking, because a payment has no operator of its own', async () => {
    const payment = { bookingId: ofB._id };
    const other = { bookingId: afterMidnight._id };
    const where = await paymentScope(connection, { operatorId: String(operatorB) });
    expect([payment, other].filter((p) => matches(p, where))).toEqual([payment]);
    expect(await paymentScope(connection, {})).toEqual({});
  });

  it('of refunds follow route and bus type too', async () => {
    const refund = { bookingId: ofB._id, operatorId: operatorB };
    const other = { bookingId: afterMidnight._id, operatorId: operatorA };
    for (const scope of [{ routeId: String(routeB) }, { busType: 'NON_AC_SEATER' }, { operatorId: String(operatorB) }]) {
      const where = await refundScope(connection, scope);
      expect([refund, other].filter((r) => matches(r, where))).toEqual([refund]);
    }
  });
});

describe('a list opened from a card', () => {
  it('accepts the filters of the dashboard and refuses a card it does not know', () => {
    const ok = BookingListQueryDto.zodSchema.safeParse({
      ...day20,
      dashboardCard: 'bookings',
      operatorId: String(operatorA),
      routeId: String(routeA),
      busType: 'AC_SLEEPER',
    });
    expect(ok.success).toBe(true);
    expect(BookingListQueryDto.zodSchema.safeParse({ dashboardCard: 'x' }).success).toBe(false);
  });
});
