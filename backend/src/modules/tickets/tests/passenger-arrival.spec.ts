import { Types } from 'mongoose';
import { passengerArrival } from '../tickets_customer.service';

/** ABRTQJ44AG: departs 7 Dec 5:30 pm IST, route ends 3:30 am, Tin Factory (the drop) is 3:00 am. */
describe('passengerArrival', () => {
  const departureAt = new Date('2026-12-07T12:00:00.000Z');
  const tinFactory = new Date('2026-12-07T21:30:00.000Z');
  const trip = {
    departureAt,
    arrivalAt: new Date('2026-12-07T22:00:00.000Z'),
    durationMinutes: 600,
    droppingPoints: [{ pointId: new Types.ObjectId(), name: 'Tin Factory', time: tinFactory }],
  };

  it('is the time at the passenger’s dropping point, as printed next to it', () => {
    const result = passengerArrival(trip, { name: 'Tin Factory', time: tinFactory.toISOString() });
    expect(result.arrivalAt.toISOString()).toBe(tinFactory.toISOString());
    expect(result.durationMinutes).toBe(570);
  });

  it('is the trip’s arrival when the trip has no dropping points', () => {
    const result = passengerArrival(
      { ...trip, droppingPoints: [] },
      { name: '', time: departureAt.toISOString() },
    );
    expect(result.arrivalAt.toISOString()).toBe('2026-12-07T22:00:00.000Z');
    expect(result.durationMinutes).toBe(600);
  });

  it('ignores a dropping time that is not after departure', () => {
    const result = passengerArrival(trip, { name: 'Tin Factory', time: departureAt.toISOString() });
    expect(result.arrivalAt.toISOString()).toBe('2026-12-07T22:00:00.000Z');
  });
});
