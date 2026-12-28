import { Types } from 'mongoose';
import { needsRaiserName, withSosDetails } from '../sos_details';

/** Alerts saved without the customer's phone show it when read; nothing is written. */
describe('SOS customer phone', () => {
  const withPhone = new Types.ObjectId();
  const withoutPhone = new Types.ObjectId();
  const booking = new Types.ObjectId();
  const otherBooking = new Types.ObjectId();
  const rows: Record<string, Array<Record<string, any>>> = {
    users: [
      { _id: withPhone, name: 'Asha', phone: '9000000001' },
      { _id: withoutPhone, name: 'Meena' },
    ],
    bookings: [
      { _id: booking, customerId: withoutPhone, contact: { mobile: '9000000002' } },
      { _id: otherBooking, customerId: withoutPhone, contact: { mobile: '9000000003' } },
    ],
  };
  const dbThatFailsOn = (broken: string) =>
    ({
      collection: (name: string) => ({
        find: (filter: Record<string, any>) => ({
          toArray: () => {
            if (name === broken) return Promise.reject(new Error('database'));
            const [key, cond] = Object.entries(filter)[0] ?? ['', { $in: [] }];
            const wanted = new Set((cond.$in as Types.ObjectId[]).map(String));
            return Promise.resolve((rows[name] ?? []).filter((row) => wanted.has(String(row[key]))));
          },
        }),
      }),
    }) as any;
  const alert = (over: object) =>
    ({ _id: new Types.ObjectId(), raisedBy: 'CUSTOMER', raisedByName: 'Meena', contactPhone: '', ...over }) as any;
  const phoneOf = async (over: object, broken = '') =>
    (await withSosDetails(dbThatFailsOn(broken), [alert(over)]))[0]?.contactPhone;

  it('keeps the saved phone', async () => {
    expect(await phoneOf({ raisedById: withPhone, bookingId: booking, contactPhone: '9000000009' })).toBe('9000000009');
  });

  it('is the profile phone before the booking phone', async () => {
    expect(await phoneOf({ raisedById: withPhone, bookingId: booking })).toBe('9000000001');
  });

  it("is the phone of the alert's own booking when the profile has none", async () => {
    expect(await phoneOf({ raisedById: withoutPhone, bookingId: booking })).toBe('9000000002');
  });

  it('stays empty without a booking, and never uses another booking of the customer', async () => {
    expect(await phoneOf({ raisedById: withoutPhone })).toBe('');
  });

  it('leaves a driver alert as it is', async () => {
    expect(await phoneOf({ raisedBy: 'DRIVER', raisedById: withoutPhone, bookingId: booking })).toBe('');
  });

  it('still returns the alert when the bookings cannot be read', async () => {
    expect(await phoneOf({ raisedById: withoutPhone, bookingId: booking }, 'bookings')).toBe('');
  });
});

/** Older alerts saved only "Customer" as the name; the lists show the real person instead. */
describe('SOS raiser name', () => {
  const named = new Types.ObjectId();
  const noProfileName = new Types.ObjectId();
  const booking = new Types.ObjectId();

  const collections: Record<string, Array<Record<string, any>>> = {
    users: [
      { _id: named, name: 'Asha Rani' },
      { _id: noProfileName, name: '' },
    ],
    bookings: [{ _id: booking, passengers: [{ name: 'Meena K' }] }],
  };
  const db = {
    collection: (name: string) => ({
      find: (filter: Record<string, any>) => ({
        toArray: () => {
          const [key, cond] = Object.entries(filter)[0] ?? ['', { $in: [] }];
          const wanted = new Set((cond.$in as Types.ObjectId[]).map(String));
          return Promise.resolve((collections[name] ?? []).filter((row) => wanted.has(String(row[key]))));
        },
      }),
    }),
  };

  const alert = (raisedById: Types.ObjectId, raisedByName: string, bookingId?: Types.ObjectId) =>
    ({ _id: new Types.ObjectId(), raisedById, raisedByName, bookingId }) as any;

  it('knows which names are only placeholders', () => {
    expect(needsRaiserName({ raisedByName: 'Customer' })).toBe(true);
    expect(needsRaiserName({ raisedByName: ' ' })).toBe(true);
    expect(needsRaiserName({ raisedByName: 'Asha' })).toBe(false);
  });

  it('shows the profile name, then the first passenger, and keeps real names', async () => {
    const rows = await withSosDetails(db as any, [
      alert(named, 'Customer'),
      alert(noProfileName, 'Customer', booking),
      alert(named, 'Ravi Kumar'),
    ]);
    expect(rows.map((r) => r.raisedByName)).toEqual(['Asha Rani', 'Meena K', 'Ravi Kumar']);
  });

  it('leaves "Customer" when no name is known anywhere', async () => {
    const rows = await withSosDetails(db as any, [alert(new Types.ObjectId(), 'Customer')]);
    expect(rows[0]?.raisedByName).toBe('Customer');
  });
});
