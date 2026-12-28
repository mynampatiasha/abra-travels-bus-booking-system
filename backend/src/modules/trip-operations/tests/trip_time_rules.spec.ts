import { assertNotTooEarly, endTripWarning } from '../trip_time_rules';

const now = new Date('2026-12-29T10:00:00Z');
const inHours = (h: number) => new Date(now.getTime() + h * 3_600_000);

describe('trip time rules', () => {
  it('opens boarding 3 hours before and starting 1 hour before', () => {
    expect(() => assertNotTooEarly({ departureAt: inHours(3) }, 'BOARDING', now)).not.toThrow();
    expect(() => assertNotTooEarly({ departureAt: inHours(3.1) }, 'BOARDING', now)).toThrow(/Boarding opens on/);
    expect(() => assertNotTooEarly({ departureAt: inHours(1) }, 'START', now)).not.toThrow();
    expect(() => assertNotTooEarly({ departureAt: inHours(48) }, 'START', now)).toThrow(/You can start it from/);
    expect(() => assertNotTooEarly({ departureAt: inHours(-5) }, 'START', now)).not.toThrow();
    expect(() => assertNotTooEarly({}, 'START', now)).not.toThrow();
  });

  const trip = (arrivalAt: Date) => ({
    arrivalAt,
    droppingPoints: [
      { name: 'Gandhipuram', time: inHours(1), location: { coordinates: [76.9669, 11.0183] } },
      { name: 'Salem', time: inHours(-2), location: { coordinates: [78.1393, 11.669] } },
    ],
  });
  const salem = { latitude: 11.669, longitude: 78.1393, recordedAt: now };
  const gandhipuram = { latitude: 11.02, longitude: 76.97, recordedAt: now };

  it('says nothing for a normal end at the last stop', () => {
    expect(endTripWarning(trip(inHours(0.5)), gandhipuram, now)).toBeUndefined();
    expect(endTripWarning(trip(inHours(-1)), null, now)).toBeUndefined();
  });

  it('asks when it is well before the planned arrival, counting the delay', () => {
    expect(endTripWarning(trip(inHours(20)), gandhipuram, now)?.plannedArrivalText).toBeTruthy();
    expect(endTripWarning({ ...trip(inHours(0.5)), delayMinutes: 120 }, gandhipuram, now)?.plannedArrivalText).toBeTruthy();
  });

  it('asks when the bus is far from the last stop, but not from an old position', () => {
    const w = endTripWarning(trip(inHours(0)), salem, now);
    expect(w?.lastStop).toBe('Gandhipuram');
    expect(w?.awayKm).toBeGreaterThan(130);
    expect(w?.awayKm).toBeLessThan(160);
    expect(endTripWarning(trip(inHours(0)), { ...salem, recordedAt: inHours(-2) }, now)).toBeUndefined();
  });
});
