import { Types } from 'mongoose';
import { needsRaiserName, withSosDetails } from '../sos_details';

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
