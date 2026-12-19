import { Types } from 'mongoose';
import { SettlementsCoreService } from '../settlements_admin_manage.service';
import { ABRA_REFUND_KIND, cycleKeyText, cycleText, SettlementsStatementsService } from '../settlements_statements.service';
import { SETTLEMENT_EXPORT_KIND } from '../settlements_client_manage';

/*
 * 1. A refund Abra paid itself (bearer PLATFORM) is shown in the settlement detail and lowers the
 *    fare in the draft GST statement, without changing the operator's money.
 * 2. An operator never sees a DRAFT settlement, and drafts are not in its totals.
 * No database: the models and the connection are fakes.
 */

const operatorId = new Types.ObjectId();
const bookingId = new Types.ObjectId();
const settlementId = new Types.ObjectId();
const lean = <T>(value: T) => ({ lean: () => ({ exec: () => Promise.resolve(value) }) });

function settlement(status: string) {
  return {
    _id: settlementId,
    settlementNo: 'ST-6002',
    operatorId,
    operatorName: 'Asha',
    cycleKey: '2026-12-09..2026-12-09',
    cycleFrom: '2026-12-09',
    cycleTo: '2026-12-09',
    mode: 'MANUAL',
    status,
    grossPaise: 176_000,
    commissionPaise: 16_000,
    commissionGrossPaise: 16_000,
    commissionReversedPaise: 0,
    refundsPaise: 0,
    adjustmentsPaise: 0,
    carriedForwardPaise: 0,
    netPaise: 160_000,
    lineCount: 1,
    rules: { holdDays: 0, minPayoutPaise: 0, gstPct: 0, gstPctIsFallback: false, couponFunding: 'PLATFORM' },
    paidAt: new Date('2026-12-09T04:42:53Z'),
    paymentReference: 'TESTREF',
    history: [],
    queries: [],
  };
}

const bookingLine = {
  _id: new Types.ObjectId(),
  settlementId,
  operatorId,
  kind: 'BOOKING',
  bookingId,
  pnr: 'ABRLWASZWS',
  routeText: 'Hyderabad to Bengaluru',
  paymentsPaise: 176_000,
  grossPaise: 176_000,
  commissionPaise: 16_000,
  refundPaise: 0,
  operatorGetsPaise: 160_000,
  gstCollectedPaise: 0,
  convenienceFeePaise: 0,
  gstOnCommissionPaise: 0,
};

const abraRefund = {
  _id: new Types.ObjectId(),
  refundNo: 'RF-M8FKW3C',
  bookingId,
  pnr: 'ABRLWASZWS',
  seatIds: ['2'],
  bearer: 'PLATFORM',
  status: 'COMPLETED',
  amountPaise: 88_000,
  taxAndFeePaise: 0,
  completedAt: new Date('2026-12-09T04:39:00Z'),
  rejected: null,
};

function build(status = 'PAID') {
  const refundQueries: Array<Record<string, unknown>> = [];
  const aggregate = jest.fn().mockResolvedValue([]);
  const connection = {
    collection: (name: string) => ({
      find: (filter: Record<string, unknown>) => {
        if (name === 'refunds') refundQueries.push(filter);
        const rows = name === 'refunds' && (!filter.status || filter.status === 'COMPLETED') ? [abraRefund] : [];
        return { sort: () => ({ toArray: () => Promise.resolve(rows) }), toArray: () => Promise.resolve(rows) };
      },
    }),
  };
  const settlements = {
    findById: () => lean(settlement(status)),
    findOne: () => lean(settlement(status)),
    find: () => ({ sort: () => lean([settlement(status)]) }),
    aggregate,
  };
  const lines = { find: () => ({ sort: () => lean([bookingLine]) }) };
  const adjustments = { find: () => ({ sort: () => lean([]) }) };
  const core = new SettlementsCoreService(
    connection as never,
    settlements as never,
    lines as never,
    adjustments as never,
    {} as never,
    {} as never,
    {} as never,
    {} as never,
    {} as never,
  );
  const statements = new SettlementsStatementsService(connection as never, settlements as never, lines as never, core, {
    run: () => Promise.resolve({}),
  } as never);
  return { core, statements, refundQueries, aggregate, settlements };
}

describe('refunds Abra paid itself, in a settlement', () => {
  it('the detail lists them, without changing the operator money', async () => {
    const { core, refundQueries } = build();
    const detail = await core.detail('ST-6002');
    expect(detail.platformRefunds).toEqual([
      expect.objectContaining({ refundNo: 'RF-M8FKW3C', pnr: 'ABRLWASZWS', seatIds: ['2'], amountPaise: 88_000, farePaise: 88_000, status: 'COMPLETED' }),
    ]);
    expect(detail.platformRefundsPaise).toBe(88_000);
    expect(detail.netPaise).toBe(160_000);
    expect(detail.refundsPaise).toBe(0);
    // Only Abra-paid, not rejected, of this settlement's bookings
    expect(refundQueries[0]).toMatchObject({ bearer: 'PLATFORM', rejected: null, bookingId: { $in: [bookingId] } });
  });

  it('the operator sees them too in its own settlement', async () => {
    const { core } = build();
    const detail = await core.detail('ST-6002', operatorId);
    expect(detail.platformRefundsPaise).toBe(88_000);
  });

  it('the draft GST statement takes the refunded fare off: 1,760 - 880 = 880 kept', async () => {
    const { statements, refundQueries } = build();
    const gst = await statements.gstStatement(undefined, new Date('2026-12-12T00:00:00Z'));
    const kinds = gst.rows.map((r) => [r.kind, r.farePaise, r.commissionPaise]);
    expect(kinds).toEqual([
      ['BOOKING', 176_000, 16_000],
      [ABRA_REFUND_KIND, -88_000, 0],
    ]);
    expect(gst.totals.farePaise).toBe(88_000);
    expect(gst.totals.commissionPaise).toBe(16_000);
    // only refunds that were really paid
    expect(refundQueries.at(-1)).toMatchObject({ status: 'COMPLETED' });
  });

  it('the statement PDF is made with the refund line (no error)', async () => {
    const { statements } = build();
    const file = await statements.statementPdf('ST-6002');
    expect(file.fileName).toBe('ST-6002-statement.pdf');
    expect(file.body.subarray(0, 4).toString()).toBe('%PDF');
  });
});

describe('drafts are hidden from the operator', () => {
  it('a draft reads as not found for the operator, but opens for Abra staff', async () => {
    const { core } = build('DRAFT');
    await expect(core.detail('ST-6002', operatorId)).rejects.toThrow('That settlement was not found.');
    await expect(core.detail('ST-6002')).resolves.toMatchObject({ status: 'DRAFT' });
  });

  it('the operator totals leave drafts (and carried ones) out', async () => {
    const { core, aggregate } = build();
    await core.summaryForOperator(operatorId);
    const match = (aggregate.mock.calls[0][0] as Array<{ $match: { status: unknown } }>)[0]!.$match;
    expect(match.status).toEqual({ $nin: ['CARRIED', 'DRAFT'] });
  });

  it('the operator list never asks for drafts; the admin list is unchanged', async () => {
    const { core, settlements } = build();
    const countDocuments = jest.fn().mockResolvedValue(0);
    const find = jest.fn(() => ({ sort: () => ({ skip: () => ({ limit: () => lean([]) }) }) }));
    Object.assign(settlements, { countDocuments, find });
    await core.list({ page: 1, pageSize: 20 }, operatorId);
    expect(countDocuments.mock.calls[0][0]).toMatchObject({ operatorId, status: { $nin: ['DRAFT'] } });
    await core.list({ page: 1, pageSize: 20 });
    expect(countDocuments.mock.calls[1][0]).toEqual({});
    await core.list({ page: 1, pageSize: 20, card: 'WAITING' });
    expect(countDocuments.mock.calls[2][0]).toEqual({ status: 'DRAFT' });
  });
});

describe('readable dates in settlements', () => {
  it('cycle as a date, not YYYY-MM-DD..YYYY-MM-DD', () => {
    expect(cycleText('2026-12-09', '2026-12-09')).toBe('9 Dec 2026');
    expect(cycleText('2026-12-02', '2026-12-08')).toBe('2 Dec 2026 to 8 Dec 2026');
    expect(cycleKeyText('2026-12-02..2026-12-08')).toBe('2 Dec 2026 to 8 Dec 2026');
    expect(cycleKeyText('all cycles')).toBe('all cycles');
  });
  it('the export shows the cycle and Paid on in India time', () => {
    const col = (h: string) => SETTLEMENT_EXPORT_KIND.columns.find((c) => c.header === h)!;
    const names = {} as never;
    const row = { cycleFrom: '2026-12-09', cycleTo: '2026-12-09', paidAt: '2026-12-09T04:42:53.043Z' } as never;
    expect(col('Cycle').value(row, names)).toBe('9 Dec 2026');
    expect(col('Paid on').value(row, names)).toBe('9 Dec 2026, 10:12 am IST');
    expect(col('Paid on').value({ paidAt: null } as never, names)).toBe('');
  });
});
