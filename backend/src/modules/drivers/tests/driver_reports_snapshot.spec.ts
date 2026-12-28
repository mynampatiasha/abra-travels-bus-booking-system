import { Types } from 'mongoose';
import { currentAuthenticatedActor } from '../../../common/decorators/current-actor.decorator';
import { PlatformStaffGuard } from '../platform_staff.guard';
import {
  computeDriverSnapshot,
  computeReportDueAt,
  istDateString,
  istWeekMonday,
  parsePeriodDates,
} from '../driver_reports_snapshot';
import { mergeDefaultReportTypes } from '../driver_rules_effective';

const chain = (rows: unknown[]) => ({
  sort: () => ({ lean: () => ({ exec: () => Promise.resolve(rows) }) }),
  lean: () => ({ exec: () => Promise.resolve(rows) }),
});

jest.mock('../../../common/decorators/current-actor.decorator', () => ({ currentAuthenticatedActor: jest.fn() }));

describe('computeDriverSnapshot', () => {
  const tripA = new Types.ObjectId();
  const tripB = new Types.ObjectId();
  const operatorId = new Types.ObjectId();
  const driverId = new Types.ObjectId();

  const build = (opts: { odometer?: boolean } = {}) => {
    const trips = [
      { _id: tripA, status: 'ARRIVED', departureAt: new Date('2026-11-09T05:00:00Z'), durationMinutes: 480, delayMinutes: 0, route: 'A to B' },
      { _id: tripB, status: 'ARRIVED', departureAt: new Date('2026-11-09T15:00:00Z'), durationMinutes: 300, delayMinutes: 30, route: 'B to A' },
    ];
    const bookings = [
      { tripId: tripA, status: 'COMPLETED', passengers: [{ status: 'ACTIVE' }, { status: 'CANCELLED' }, { status: 'ACTIVE' }] },
      { tripId: tripB, status: 'COMPLETED', passengers: [{ status: 'ACTIVE' }] },
    ];
    const checks = opts.odometer
      ? [
          { tripId: tripA, kind: 'PRE', odometer: 1000, result: 'PASSED' },
          { tripId: tripA, kind: 'END', odometer: 1400, result: 'PASSED' },
        ]
      : [];
    const aggregate = jest.fn().mockReturnValue({ toArray: () => Promise.resolve([{ _id: tripA, n: 2 }]) });
    const countDocuments = jest.fn().mockResolvedValue(1);
    const tripsModel: any = {
      find: jest.fn().mockReturnValue(chain(trips)),
      db: { collection: jest.fn().mockImplementation((name: string) => (name === 'check_in_records' ? { aggregate } : { countDocuments })) },
    };
    const bookingsModel: any = { find: jest.fn().mockReturnValue(chain(bookings)) };
    const tripChecksModel: any = { find: jest.fn().mockReturnValue(chain(checks)) };
    return { tripsModel, bookingsModel, tripChecksModel, aggregate, countDocuments };
  };

  const run = (m: ReturnType<typeof build>) =>
    computeDriverSnapshot({
      operatorId, driverId, driverName: 'Ravi', isWeekly: false, period: '2026-11-09',
      tripsModel: m.tripsModel, bookingsModel: m.bookingsModel, tripChecksModel: m.tripChecksModel,
    });

  it('counts only live passengers, real no-shows and real SOS alerts', async () => {
    const m = build();
    const snap = await run(m);
    expect(snap.totals.pax).toBe(3);
    expect(snap.totals.bookings).toBe(2);
    expect(snap.totals.noshow).toBe(2);
    expect(snap.totals.sos).toBe(1);
    expect(snap.totals.delays).toBe(1);
    expect(snap.totals.delayMin).toBe(30);
    // only live bookings are read
    expect(m.bookingsModel.find.mock.calls[0][0].status).toEqual({ $in: ['CONFIRMED', 'PARTIALLY_CANCELLED', 'COMPLETED'] });
  });

  it('never invents a distance: no odometer means 0 km, with an odometer the difference', async () => {
    expect((await run(build())).totals.km).toBe(0);
    expect((await run(build({ odometer: true }))).totals.km).toBe(400);
  });

  it('works out the day, week, and month periods in India time (IST)', () => {
    const day = parsePeriodDates('2026-11-09', false);
    expect(day.end.getTime() - day.start.getTime()).toBe(86_400_000);
    expect(day.start.toISOString()).toBe('2026-11-08T18:30:00.000Z');
    const week = parsePeriodDates('2026-11-09', true);
    expect(week.end.getTime() - week.start.getTime()).toBe(7 * 86_400_000);
    const feb28 = parsePeriodDates('2026-02-01', 'MONTHLY');
    expect(Math.round((feb28.end.getTime() - feb28.start.getTime()) / 86_400_000)).toBe(28);
    const nov30 = parsePeriodDates('2026-11-01', 'MONTHLY');
    expect(Math.round((nov30.end.getTime() - nov30.start.getTime()) / 86_400_000)).toBe(30);
    const dec31 = parsePeriodDates('2026-12-01', 'MONTHLY');
    expect(Math.round((dec31.end.getTime() - dec31.start.getTime()) / 86_400_000)).toBe(31);
  });

  it('counts a trip at 1:00 am IST on the correct India day in monthly and weekly snapshots', async () => {
    // 2026-12-10 01:00:00 IST = 2026-12-09T19:30:00.000Z
    const trip1amIst = {
      _id: tripA,
      status: 'ARRIVED',
      departureAt: new Date('2026-12-09T19:30:00.000Z'),
      durationMinutes: 120,
      delayMinutes: 0,
      route: 'X to Y',
    };
    const tripsModel: any = {
      find: jest.fn().mockReturnValue(chain([trip1amIst])),
      db: {
        collection: jest.fn().mockImplementation((name: string) =>
          name === 'check_in_records'
            ? { aggregate: jest.fn().mockReturnValue({ toArray: () => Promise.resolve([]) }) }
            : { countDocuments: jest.fn().mockResolvedValue(0) },
        ),
      },
    };
    const bookingsModel: any = { find: jest.fn().mockReturnValue(chain([])) };
    const tripChecksModel: any = { find: jest.fn().mockReturnValue(chain([])) };

    const snap = await computeDriverSnapshot({
      operatorId,
      driverId,
      driverName: 'Ravi',
      freq: 'MONTHLY',
      period: '2026-12-01',
      tripsModel,
      bookingsModel,
      tripChecksModel,
    });
    expect(snap.kind as string).toBe('MONTHLY');
    expect(snap.days).toHaveLength(31);
    const dec10 = snap.days!.find((d) => d.date === '2026-12-10');
    const dec09 = snap.days!.find((d) => d.date === '2026-12-09');
    expect(dec10?.trips).toBe(1);
    expect(dec09?.trips).toBe(0);
    expect(istDateString(new Date('2026-12-09T19:30:00.000Z'))).toBe('2026-12-10');
    expect(istWeekMonday('2026-12-23')).toBe('2026-12-21');
  });

  it('computes due times in IST and merges monthly defaults safely', () => {
    const dailyDue = computeReportDueAt('2026-12-26', { freq: 'DAILY', dueTime: '22:00' });
    expect(dailyDue.toISOString()).toBe('2026-12-26T16:30:00.000Z');
    const beforeDue = new Date('2026-12-26T16:29:00.000Z'); // 21:59 IST
    const afterDue = new Date('2026-12-26T16:31:00.000Z'); // 22:01 IST
    expect(beforeDue.getTime() > dailyDue.getTime()).toBe(false);
    expect(afterDue.getTime() > dailyDue.getTime()).toBe(true);

    const monthlyDueFeb = computeReportDueAt('2026-02-01', { freq: 'MONTHLY', dueTime: '22:00' });
    expect(monthlyDueFeb.toISOString()).toBe('2026-02-28T16:30:00.000Z');

    // Merge does not duplicate existing monthly or bring back deleted monthly
    const merged = mergeDefaultReportTypes([{ id: 'daily', name: 'Daily', freq: 'DAILY', active: true, fields: [] }]);
    expect(merged.some((r) => r.id === 'monthly')).toBe(true);
    const deleted = mergeDefaultReportTypes(
      [{ id: 'daily', name: 'Daily', freq: 'DAILY', active: true, fields: [] }],
      ['monthly'],
    );
    expect(deleted.some((r) => r.id === 'monthly')).toBe(false);
    const customMonthly = mergeDefaultReportTypes([
      { id: 'custom-m', name: 'My Month', freq: 'MONTHLY', active: true, fields: [] },
    ]);
    expect(customMonthly.filter((r) => r.freq === 'MONTHLY')).toHaveLength(1);
  });
});

describe('PlatformStaffGuard', () => {
  it('lets Abra staff in and refuses operator staff', () => {
    const actor = currentAuthenticatedActor as jest.Mock;
    const guard = new PlatformStaffGuard();
    actor.mockReturnValueOnce({ userType: 'STAFF' });
    expect(guard.canActivate()).toBe(true);
    actor.mockReturnValueOnce({ userType: 'OPERATOR_STAFF' });
    expect(() => guard.canActivate()).toThrow('This is only for Abra staff.');
  });
});
