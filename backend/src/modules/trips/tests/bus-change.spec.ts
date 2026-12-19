import { busChangeProblem, type HeldSeat, type LayoutSeat } from '../bus_change';

const now = new Date('2026-12-07T10:00:00Z');
const layout = (seats: Array<[string, string]>): LayoutSeat[] =>
  seats.map(([seatNumber, seatType]) => ({ seatNumber, seatType }));
const old = layout([
  ['1A', 'SEATER'],
  ['L1', 'SLEEPER'],
]);
const problem = (inventory: HeldSeat[], next: LayoutSeat[]) =>
  busChangeProblem(inventory, old, next, now);

describe('busChangeProblem', () => {
  it('allows a bus that has every sold and blocked seat as the same kind', () => {
    const inventory = [
      { seatNumber: '1A', status: 'BOOKED' },
      { seatNumber: 'L1', status: 'BLOCKED' },
    ];
    expect(problem(inventory, old)).toBeNull();
  });

  it('does not care about seats nobody holds', () => {
    expect(
      problem([{ seatNumber: 'L1', status: 'AVAILABLE' }], layout([['1A', 'SEATER']])),
    ).toBeNull();
  });

  it('names the sold seats the new bus does not have, or has as another kind', () => {
    const inventory = [
      { seatNumber: '1A', status: 'BOOKED' },
      { seatNumber: 'L1', status: 'BOOKED' },
    ];
    expect(problem(inventory, layout([['L1', 'SEATER']]))).toContain('1A, L1');
  });

  it('refuses a bus with no seats', () => {
    expect(problem([], [])).toBe('The new bus has no seat layout.');
  });

  it('waits while someone is paying, but not for an expired hold', () => {
    const held = (minutes: number) => [
      {
        seatNumber: '1A',
        status: 'LOCKED',
        lock: { expiresAt: new Date(now.getTime() + minutes * 60_000) },
      },
    ];
    expect(problem(held(5), old)).toContain('paying');
    expect(problem(held(-5), old)).toBeNull();
  });
});
