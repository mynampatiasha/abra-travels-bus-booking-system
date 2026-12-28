import { Types } from 'mongoose';
import { BookingsAdminService } from '../bookings_admin_manage.service';

describe('BookingsAdminService dashboardCard scope', () => {
  it('queries bookings using India-day range, standingBookings, and trip filters when dashboardCard is set', async () => {
    const opId = new Types.ObjectId();
    const routeId = new Types.ObjectId();
    const tripId = new Types.ObjectId();

    const findQueries: Array<Record<string, unknown>> = [];
    const countQueries: Array<Record<string, unknown>> = [];

    const bookingModel = {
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
      countDocuments: jest.fn((q: Record<string, unknown>) => {
        countQueries.push(q);
        return Promise.resolve(0);
      }),
    };

    const tripFiltersSeen: Array<Record<string, unknown>> = [];
    const connection = {
      collection: jest.fn((name: string) => ({
        find: jest.fn((filter: Record<string, unknown>) => {
          if (name === 'trips') tripFiltersSeen.push(filter);
          return {
            sort: jest.fn().mockReturnThis(),
            toArray: jest.fn().mockResolvedValue(name === 'trips' ? [{ _id: tripId }] : []),
          };
        }),
      })),
    };

    const service = new BookingsAdminService(
      connection as never,
      bookingModel as never,
      {} as never,
      {} as never,
      {} as never,
    );

    const res = await service.rows({
      dashboardCard: 'bookings',
      from: '2026-12-20',
      to: '2026-12-20',
      operatorId: opId.toHexString(),
      routeId: routeId.toHexString(),
      busType: 'AC_SLEEPER',
      page: 1,
      pageSize: 20,
    });

    expect(res.total).toBe(0);
    expect(tripFiltersSeen[0]).toMatchObject({
      operatorId: opId,
      routeId,
      $or: [{ 'bus.busTypeKey': 'AC_SLEEPER' }, { 'bus.busTypeName': 'AC_SLEEPER' }],
    });

    const where = countQueries[0]!;
    expect(where.createdAt).toBeUndefined(); // should use dashboardBookings inside $and, not UTC day fallback
    const andClause = (where.$and as Array<Record<string, unknown>>)[0]!;
    expect(andClause.createdAt).toEqual({
      $gte: new Date('2026-12-19T18:30:00.000Z'),
      $lt: new Date('2026-12-20T18:30:00.000Z'),
    });
    expect(andClause.tripId).toEqual({ $in: [tripId] });
    expect(andClause.operatorId).toEqual(opId);
  });

  it('uses UTC day range when dashboardCard is absent', async () => {
    const countQueries: Array<Record<string, unknown>> = [];
    const bookingModel = {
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
    };
    const connection = {
      collection: jest.fn(() => ({
        find: jest.fn(() => ({
          sort: jest.fn().mockReturnThis(),
          toArray: jest.fn().mockResolvedValue([]),
        })),
      })),
    };

    const service = new BookingsAdminService(
      connection as never,
      bookingModel as never,
      {} as never,
      {} as never,
      {} as never,
    );

    await service.rows({
      from: '2026-12-20',
      to: '2026-12-20',
      page: 1,
      pageSize: 20,
    });

    expect(countQueries[0]!.createdAt).toEqual({
      $gte: new Date('2026-12-20T00:00:00.000Z'),
      $lt: new Date('2026-12-21T00:00:00.000Z'),
    });
  });
});
