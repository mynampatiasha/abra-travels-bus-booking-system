import { Types } from 'mongoose';
import { RequestContextService } from '../../../common/request-context/request-context.service';
import { OperatorsAdminService } from '../operators_admin_manage.service';

describe('OperatorsAdminService dashboardCard scope', () => {
  it('filters operators to those with paid bookings in the India-day dashboard scope', async () => {
    const opA = new Types.ObjectId();
    const routeId = new Types.ObjectId();
    const tripId = new Types.ObjectId();

    const distinctCalls: Array<{ field: string; filter: Record<string, unknown> }> = [];
    const operatorCountFilters: Array<Record<string, unknown>> = [];

    const operatorModel = {
      find: jest.fn(() => ({
        sort: jest.fn().mockReturnThis(),
        skip: jest.fn().mockReturnThis(),
        limit: jest.fn().mockReturnThis(),
        lean: jest.fn().mockReturnThis(),
        exec: jest.fn().mockResolvedValue([]),
      })),
      countDocuments: jest.fn((f: Record<string, unknown>) => {
        operatorCountFilters.push(f);
        return { exec: jest.fn().mockResolvedValue(0) };
      }),
    };

    const connection = {
      model: jest.fn(() => operatorModel),
      collection: jest.fn((name: string) => ({
        distinct: jest.fn(async (field: string, filter: Record<string, unknown>) => {
          distinctCalls.push({ field, filter });
          return [opA];
        }),
        find: jest.fn(() => ({
          toArray: jest.fn().mockResolvedValue(name === 'trips' ? [{ _id: tripId }] : []),
        })),
      })),
    };

    const service = new OperatorsAdminService(
      connection as never,
      {} as never,
      {} as never,
      {} as never,
      {} as never,
      {} as never,
      {} as never,
    );

    const actor = {
      actorType: 'USER' as const,
      userId: new Types.ObjectId().toHexString(),
      userType: 'STAFF' as const,
      roleKeys: ['SUPER_ADMIN'],
      permissions: ['operators.read'],
      dataScope: { type: 'ALL' as const },
      sessionId: 'sess-1',
    };

    await RequestContextService.run(
      { requestId: 'req-1', actor: actor as never },
      () =>
        service.list({
          dashboardCard: 'operators',
          from: '2026-12-20',
          to: '2026-12-20',
          routeId: routeId.toHexString(),
          busType: 'AC_SLEEPER',
          page: 1,
          pageSize: 20,
        }),
    );

    expect(distinctCalls).toHaveLength(1);
    expect(distinctCalls[0]!.field).toBe('operatorId');
    expect(distinctCalls[0]!.filter).toMatchObject({
      createdAt: {
        $gte: new Date('2026-12-19T18:30:00.000Z'),
        $lt: new Date('2026-12-20T18:30:00.000Z'),
      },
      tripId: { $in: [tripId] },
    });
    expect(operatorCountFilters[0]!._id).toEqual({ $in: [opA] });
  });
});
