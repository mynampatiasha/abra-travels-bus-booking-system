import { Types } from 'mongoose';
import { DriverReportsClientManageService } from '../driver_reports_client_manage.service';

describe('DriverReportsClientManageService review rules', () => {
  function makeService(reviewerName: string | undefined) {
    const operatorId = new Types.ObjectId();
    const reportId = new Types.ObjectId();
    const userId = new Types.ObjectId();
    const updates: Array<Record<string, unknown>> = [];

    const reportDoc = {
      _id: reportId,
      operatorId,
      driver: 'Ramesh',
      typeName: 'Trip Expense',
      period: '2026-12-26',
      status: 'SUBMITTED',
      toObject: () => ({ ...reportDoc, status: reportDoc.status }),
    };

    const driverReports = {
      findOne: () => ({ exec: async () => reportDoc }),
      updateOne: (_f: unknown, u: { $set: Record<string, unknown> }) => ({
        exec: async () => {
          updates.push(u.$set);
          return { modifiedCount: 1 };
        },
      }),
    };
    const users = {
      findById: () => ({
        lean: () => ({
          exec: async () => (reviewerName ? { name: reviewerName } : null),
        }),
      }),
    };
    const outbox = { record: async () => undefined };
    const audit = { record: async () => undefined };
    const permissions = { forActor: async () => ({ roleKeys: ['OPERATOR_ADMIN'] }) };
    const transactions = { run: async (fn: (s: unknown) => Promise<unknown>) => fn(undefined) };

    const service = new DriverReportsClientManageService(
      driverReports as never,
      {} as never,
      users as never,
      outbox as never,
      audit as never,
      permissions as never,
      transactions as never,
    );

    return {
      service,
      operatorId: operatorId.toHexString(),
      reportId: reportId.toHexString(),
      actor: { userId: userId.toHexString(), userType: 'OPERATOR_STAFF' } as never,
      updates,
    };
  }

  it('saves the signed-in user real name on approve instead of "Operator"', async () => {
    const { service, operatorId, reportId, actor, updates } = makeService('Suresh Manager');
    await service.approveReport(operatorId, reportId, actor);
    expect(updates[0]!.reviewedBy).toBe('Suresh Manager');
  });

  it('rejects empty or whitespace-only reason on send back', async () => {
    const { service, operatorId, reportId, actor } = makeService('Suresh Manager');
    await expect(service.returnReport(operatorId, reportId, '   ', actor)).rejects.toThrow(
      'A reason is required to send a report back.',
    );
  });

  it('saves the signed-in user real name on send back with a valid reason', async () => {
    const { service, operatorId, reportId, actor, updates } = makeService('Suresh Manager');
    await service.returnReport(operatorId, reportId, 'Attach fuel receipt', actor);
    expect(updates[0]!.reviewedBy).toBe('Suresh Manager');
    expect(updates[0]!.reviewComment).toBe('Attach fuel receipt');
  });
});
