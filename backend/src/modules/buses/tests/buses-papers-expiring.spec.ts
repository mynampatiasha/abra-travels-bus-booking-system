import { Types } from 'mongoose';
import { BusesAdminManageService } from '../buses_admin_manage.service';

describe('BusesAdminManageService papersExpiring filter', () => {
  it('filters buses to those with bus_documents validTill within the next 14 days', async () => {
    const opId = new Types.ObjectId();
    const busId = new Types.ObjectId();

    const distinctCalls: Array<{ field: string; filter: Record<string, unknown> }> = [];
    const findFilters: Array<Record<string, unknown>> = [];

    const busesRepo = {
      findMany: jest.fn(async (filter: Record<string, unknown>) => {
        findFilters.push(filter);
        return [];
      }),
      count: jest.fn(async () => 0),
    };

    const connection = {
      collection: jest.fn((name: string) => ({
        distinct: jest.fn(async (field: string, filter: Record<string, unknown>) => {
          if (name === 'bus_documents') distinctCalls.push({ field, filter });
          return [busId];
        }),
      })),
    };

    const service = new BusesAdminManageService(
      busesRepo as never,
      {} as never,
      {} as never,
      { findMany: jest.fn(async () => []) } as never,
      {} as never,
      {} as never,
      {} as never,
      connection as never,
    );

    const res = await service.list({
      papersExpiring: true,
      operatorId: opId.toHexString(),
      page: 1,
      pageSize: 20,
    } as unknown as Parameters<typeof service.list>[0]);

    expect(res.total).toBe(0);
    expect(distinctCalls).toHaveLength(1);
    expect(distinctCalls[0]!.field).toBe('busId');
    expect(distinctCalls[0]!.filter).toMatchObject({
      isDeleted: { $ne: true },
      operatorId: opId,
    });
    const validTill = distinctCalls[0]!.filter.validTill as { $gte: Date; $lt: Date };
    const windowMs = validTill.$lt.getTime() - validTill.$gte.getTime();
    expect(windowMs).toBe(14 * 86_400_000);
    expect(findFilters[0]!._id).toEqual({ $in: [busId] });
  });
});
