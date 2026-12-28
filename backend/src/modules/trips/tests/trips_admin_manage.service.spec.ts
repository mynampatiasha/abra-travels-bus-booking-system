import { Types } from 'mongoose';
import { TripsAdminManageService } from '../trips_admin_manage.service';
import { type AuthenticatedUserActor } from '../../../common/request-context/request-actor';

function makeActor(): AuthenticatedUserActor {
  return {
    actorType: 'USER',
    userId: new Types.ObjectId().toString(),
    roleKeys: ['SUPER_ADMIN'],
    permissions: ['trips.read', 'trips.update'],
    sessionId: 'sess-1',
    hasPlatformScope: true,
  } as unknown as AuthenticatedUserActor;
}

describe('TripsAdminManageService list() filters & KPIs', () => {
  it('applies busId, when, travelDate, from/to filters and returns extended KPIs', async () => {
    const busId = new Types.ObjectId().toString();
    const opId = new Types.ObjectId();
    const routeId = new Types.ObjectId();
    const now = new Date();
    const futureDep = new Date(now.getTime() + 3600_000);

    const sampleDoc = {
      _id: new Types.ObjectId(),
      tripCode: 'TRP-2001',
      operatorId: opId,
      routeId,
      route: 'Hyderabad - Bangalore',
      busId: new Types.ObjectId(busId),
      bus: { registrationNumber: 'TS09AB1234', name: 'Garuda', busTypeName: 'AC Sleeper' },
      travelDate: '2026-12-25',
      departureAt: futureDep,
      arrivalAt: new Date(futureDep.getTime() + 8 * 3600_000),
      departureTimeLocal: '21:00',
      departureMinuteOfDay: 1260,
      startingFarePaise: 90000,
      status: 'SCHEDULED',
      seatCounts: { total: 40, available: 30, booked: 10, locked: 0, blocked: 0 },
    };

    const countQueries: Array<Record<string, unknown>> = [];
    const tripModel = {
      countDocuments: jest.fn((q: Record<string, unknown>) => {
        countQueries.push(q);
        return { exec: jest.fn().mockResolvedValue(1) };
      }),
      find: jest.fn(() => ({
        sort: jest.fn().mockReturnThis(),
        skip: jest.fn().mockReturnThis(),
        limit: jest.fn().mockReturnThis(),
        lean: jest.fn().mockReturnThis(),
        exec: jest.fn().mockResolvedValue([sampleDoc]),
      })),
      aggregate: jest.fn(() => ({
        exec: jest.fn().mockResolvedValue([sampleDoc]),
      })),
    };

    const connection = {
      collection: jest.fn((name: string) => ({
        find: jest.fn(() => ({
          toArray: jest.fn().mockResolvedValue(
            name === 'operators'
              ? [{ _id: opId, displayName: 'Abra Fleet' }]
              : [{ _id: routeId, name: 'Hyderabad - Bangalore' }],
          ),
        })),
      })),
    };

    const service = new TripsAdminManageService(
      tripModel as never,
      {} as never,
      connection as never,
      {} as never,
    );

    const res = await service.list(makeActor(), {
      busId,
      when: 'up',
      from: '2026-12-24',
      to: '2026-12-30',
      page: 1,
      pageSize: 20,
    });

    expect(res.total).toBe(1);
    expect(res.items[0]!.code).toBe('TRP-2001');
    expect(res.items[0]!.bus).toBe('TS09AB1234');
    expect(res.items[0]!.busName).toBe('Garuda');
    expect(res.items[0]!.routeRemoved).toBe(false);
    expect(res.kpis).toMatchObject({
      onSale: 1,
      drafts: 1,
      running: 1,
      noDriver: 1,
    });

    const mainFilter = countQueries[0]!;
    expect((mainFilter.busId as Types.ObjectId).toString()).toBe(busId);
    expect(mainFilter.departureAt).toBeDefined();
    expect(mainFilter.travelDate).toEqual({ $gte: '2026-12-24', $lte: '2026-12-30' });
  });

  it('marks routeRemoved when route document no longer exists', async () => {
    const opId = new Types.ObjectId();
    const missingRouteId = new Types.ObjectId();
    const doc = {
      _id: new Types.ObjectId(),
      tripCode: 'TRP-2002',
      operatorId: opId,
      routeId: missingRouteId,
      busId: new Types.ObjectId(),
      bus: { registrationNumber: 'KA01AA1111' },
      travelDate: '2026-12-25',
      departureAt: new Date(),
      arrivalAt: new Date(),
      departureTimeLocal: '10:00',
      departureMinuteOfDay: 600,
      startingFarePaise: 50000,
      status: 'DRAFT',
      seatCounts: { total: 40, available: 40, booked: 0, locked: 0, blocked: 0 },
    };

    const tripModel = {
      countDocuments: jest.fn(() => ({ exec: jest.fn().mockResolvedValue(1) })),
      find: jest.fn(() => ({
        lean: jest.fn().mockReturnThis(),
        exec: jest.fn().mockResolvedValue([]),
      })),
      aggregate: jest.fn(() => ({
        exec: jest.fn().mockResolvedValue([doc]),
      })),
    };
    const connection = {
      collection: jest.fn((name: string) => ({
        find: jest.fn(() => ({
          toArray: jest.fn().mockResolvedValue(
            name === 'operators' ? [{ _id: opId, companyName: 'Op' }] : [],
          ),
        })),
      })),
    };

    const service = new TripsAdminManageService(
      tripModel as never,
      {} as never,
      connection as never,
      {} as never,
    );

    const res = await service.list(makeActor(), {});
    expect(res.items[0]!.routeRemoved).toBe(true);
    expect(res.items[0]!.route).toBe('');
  });

  it('applies comma-separated status, occupancy filter, and future-only inventory KPIs', async () => {
    const countQueries: Array<Record<string, unknown>> = [];
    const findQueries: Array<Record<string, unknown>> = [];

    const tripModel = {
      countDocuments: jest.fn((q: Record<string, unknown>) => {
        countQueries.push(q);
        return { exec: jest.fn().mockResolvedValue(0) };
      }),
      find: jest.fn((q: Record<string, unknown>) => {
        findQueries.push(q);
        return {
          sort: jest.fn().mockReturnThis(),
          skip: jest.fn().mockReturnThis(),
          limit: jest.fn().mockReturnThis(),
          lean: jest.fn().mockReturnThis(),
          exec: jest.fn().mockResolvedValue([]),
        };
      }),
      aggregate: jest.fn(() => ({
        exec: jest.fn().mockResolvedValue([]),
      })),
    };
    const connection = {
      collection: jest.fn(() => ({
        find: jest.fn(() => ({ toArray: jest.fn().mockResolvedValue([]) })),
      })),
    };

    const service = new TripsAdminManageService(
      tripModel as never,
      {} as never,
      connection as never,
      {} as never,
    );

    await service.list(makeActor(), {
      status: 'SCHEDULED,BOARDING',
      when: 'up',
      occupancy: 'low',
    });

    const mainFilter = countQueries[0]!;
    expect(mainFilter.status).toEqual({ $in: ['SCHEDULED', 'BOARDING'] });
    expect(mainFilter.departureAt).toHaveProperty('$gte');
    expect(mainFilter.$expr).toBeDefined();

    // Inventory KPI query must also enforce departureAt >= now and wrap mainFilter
    const inventoryFilter = findQueries[0]!;
    expect(inventoryFilter.$and).toBeDefined();
    expect(JSON.stringify(inventoryFilter)).toContain('$gte');
  });

  it('applies dashboardCard scope (trips, occupancy, upcoming) with busType and India-day range', async () => {
    const opId = new Types.ObjectId().toString();
    const routeId = new Types.ObjectId().toString();
    const countQueries: Array<Record<string, unknown>> = [];

    const tripModel = {
      countDocuments: jest.fn((q: Record<string, unknown>) => {
        countQueries.push(q);
        return { exec: jest.fn().mockResolvedValue(0) };
      }),
      find: jest.fn(() => ({
        sort: jest.fn().mockReturnThis(),
        skip: jest.fn().mockReturnThis(),
        limit: jest.fn().mockReturnThis(),
        lean: jest.fn().mockReturnThis(),
        exec: jest.fn().mockResolvedValue([]),
      })),
      aggregate: jest.fn(() => ({
        exec: jest.fn().mockResolvedValue([]),
      })),
    };
    const connection = {
      collection: jest.fn(() => ({
        find: jest.fn(() => ({ toArray: jest.fn().mockResolvedValue([]) })),
      })),
    };

    const service = new TripsAdminManageService(
      tripModel as never,
      {} as never,
      connection as never,
      {} as never,
    );

    await service.list(makeActor(), {
      dashboardCard: 'occupancy',
      from: '2026-12-20',
      to: '2026-12-20',
      operatorId: opId,
      routeId,
      busType: 'AC_SLEEPER',
    });

    const mainFilter = countQueries[0]!;
    const andClauses = mainFilter.$and as Array<Record<string, unknown>>;
    expect(andClauses).toBeDefined();
    expect(andClauses[0]).toMatchObject({
      'seatCounts.total': { $gt: 0 },
      departureAt: {
        $gte: new Date('2026-12-19T18:30:00.000Z'),
        $lt: new Date('2026-12-20T18:30:00.000Z'),
      },
      $or: [{ 'bus.busTypeKey': 'AC_SLEEPER' }, { 'bus.busTypeName': 'AC_SLEEPER' }],
    });
    expect(andClauses[1]).toEqual({ status: { $ne: 'CANCELLED' } });
    expect(mainFilter.travelDate).toBeUndefined();
  });
});
