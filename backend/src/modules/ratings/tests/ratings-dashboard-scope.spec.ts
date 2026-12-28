import { Types } from 'mongoose';
import { type AuthenticatedUserActor } from '../../../common/request-context/request-actor';
import { RatingsService } from '../ratings.service';

function staffActor(): AuthenticatedUserActor {
  return {
    actorType: 'USER',
    userId: new Types.ObjectId().toHexString(),
    userType: 'STAFF',
    roleKeys: ['SUPER_ADMIN'],
    permissions: ['ratings.read'],
    dataScope: { type: 'ALL' },
    sessionId: 'sess-1',
    hasPlatformScope: true,
  } as unknown as AuthenticatedUserActor;
}

describe('RatingsService dashboardCard scope', () => {
  it('applies India-day range and ratingScope (ignoring seatType) when dashboardCard is set', async () => {
    const opId = new Types.ObjectId();
    const routeId = new Types.ObjectId();
    const tripId = new Types.ObjectId();

    const countQueries: Array<Record<string, unknown>> = [];
    const ratingModel = {
      find: jest.fn(() => ({
        sort: jest.fn().mockReturnThis(),
        skip: jest.fn().mockReturnThis(),
        limit: jest.fn().mockReturnThis(),
        lean: jest.fn().mockReturnThis(),
        exec: jest.fn().mockResolvedValue([]),
      })),
      countDocuments: jest.fn((q: Record<string, unknown>) => {
        countQueries.push(q);
        return Promise.resolve(0);
      }),
      aggregate: jest.fn(() => ({ exec: jest.fn().mockResolvedValue([]) })),
    };

    const tripFiltersSeen: Array<Record<string, unknown>> = [];
    const connection = {
      collection: jest.fn((name: string) => ({
        find: jest.fn((f: Record<string, unknown>) => {
          if (name === 'trips') tripFiltersSeen.push(f);
          return {
            toArray: jest.fn().mockResolvedValue(
              name === 'trips'
                ? [{ _id: tripId, bus: { busTypeName: 'AC Sleeper', isAc: true, berthType: 'SLEEPER' } }]
                : [],
            ),
          };
        }),
      })),
    };

    const service = new RatingsService(
      connection as never,
      ratingModel as never,
      {} as never,
      {} as never,
      {} as never,
    );

    const res = await service.listForAdmin(staffActor(), {
      dashboardCard: 'rating',
      from: '2026-12-20',
      to: '2026-12-20',
      operatorId: opId.toHexString(),
      routeId: routeId.toHexString(),
      seatType: 'Non-AC Seater', // must be ignored by ratingScope
      page: 1,
      pageSize: 20,
    });

    expect(res.total).toBe(0);
    expect(tripFiltersSeen[0]).toMatchObject({ operatorId: opId, routeId });
    expect(countQueries[0]).toMatchObject({
      operatorId: opId,
      tripId: { $in: [tripId] },
      createdAt: {
        $gte: new Date('2026-12-19T18:30:00.000Z'),
        $lt: new Date('2026-12-20T18:30:00.000Z'),
      },
    });
  });
});
