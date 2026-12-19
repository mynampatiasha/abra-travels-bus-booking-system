import { Types } from 'mongoose';
import { AdminCancelDto } from '../refunds_admin_manage';
import { RefundsAdminService } from '../refunds_admin_manage.service';
import { bearerOf, refundPercentFor, RefundsCoreService, refundView, type RefundDoc } from '../refunds_customer.service';

/*
 * Admin "Cancel and refund": the admin chooses who pays (Abra or the operator). Without a choice
 * (older callers) Abra pays, as before. No database: the models and the connection are fakes.
 */

describe('who pays a refund (bearerOf)', () => {
  it('an admin cancel without a choice is paid by Abra, as before', () => {
    expect(bearerOf({ cancelledBy: 'ADMIN' })).toBe('PLATFORM');
  });
  it('an admin can choose the operator or Abra', () => {
    expect(bearerOf({ cancelledBy: 'ADMIN', bearer: 'OPERATOR' })).toBe('OPERATOR');
    expect(bearerOf({ cancelledBy: 'ADMIN', bearer: 'PLATFORM' })).toBe('PLATFORM');
  });
  it('every other cancel stays with the operator; a bearer cannot be forced there', () => {
    for (const by of ['CUSTOMER', 'OPERATOR', 'PARTNER', 'TRIP_CANCELLED'] as const) {
      expect(bearerOf({ cancelledBy: by })).toBe('OPERATOR');
      expect(bearerOf({ cancelledBy: by, bearer: 'PLATFORM' })).toBe('OPERATOR');
    }
  });
});

describe('admin cancel request', () => {
  const schema = (AdminCancelDto as unknown as { zodSchema: { safeParse: (v: unknown) => { success: boolean } } }).zodSchema;
  it('accepts refundBearer OPERATOR or PLATFORM, and no refundBearer at all', () => {
    expect(schema.safeParse({ reason: 'Customer asked', refundBearer: 'OPERATOR' }).success).toBe(true);
    expect(schema.safeParse({ reason: 'Customer asked', refundBearer: 'PLATFORM' }).success).toBe(true);
    expect(schema.safeParse({ reason: 'Customer asked' }).success).toBe(true);
  });
  it('refuses any other value', () => {
    expect(schema.safeParse({ reason: 'Customer asked', refundBearer: 'ABRA' }).success).toBe(false);
  });

  it('the service passes the choice on, and Abra when none was given', async () => {
    const cancel = jest.fn().mockResolvedValue({});
    const service = new RefundsAdminService({} as never, {} as never, {} as never, { cancel } as never, {} as never, {} as never, {} as never, {} as never);
    const actor = { userId: new Types.ObjectId().toHexString() } as never;
    await service.cancelBooking(actor, {} as never, 'b1', { reason: 'r1', refundBearer: 'OPERATOR' });
    await service.cancelBooking(actor, {} as never, 'b1', { reason: 'r2' });
    expect(cancel.mock.calls[0][3]).toEqual({ reason: 'r1', cancelledBy: 'ADMIN', bearer: 'OPERATOR' });
    expect(cancel.mock.calls[1][3]).toEqual({ reason: 'r2', cancelledBy: 'ADMIN', bearer: 'PLATFORM' });
  });
});

describe('RefundsCoreService.cancel writes the chosen bearer on the refund and in the audit', () => {
  const bookingId = new Types.ObjectId();
  const tripId = new Types.ObjectId();
  const operatorId = new Types.ObjectId();
  const booking = {
    _id: bookingId,
    pnr: 'ABRTEST001',
    customerId: new Types.ObjectId(),
    tripId,
    operatorId,
    status: 'CONFIRMED',
    currency: 'INR',
    amountPaise: 176_000,
    discountPaise: 0,
    gstPaise: 0,
    convenienceFeePaise: 0,
    departureAt: new Date('2026-12-20T10:00:00Z'),
    cancellationPolicy: [],
    contact: { mobile: '9000000000', email: 'test@example.invalid' },
    updatedAt: new Date('2026-12-01T00:00:00Z'),
    passengers: [
      { seatId: '1', name: 'One', farePaise: 88_000, status: 'ACTIVE' },
      { seatId: '2', name: 'Two', farePaise: 88_000, status: 'ACTIVE' },
    ],
  };

  function harness() {
    const created: Array<Record<string, unknown>> = [];
    const described: Array<Record<string, unknown>> = [];
    const lean = <T>(value: T) => ({ lean: () => ({ exec: () => Promise.resolve(value) }) });
    const bookings = {
      findById: () => lean({ ...booking, status: 'PARTIALLY_CANCELLED' }),
      updateOne: jest.fn().mockResolvedValue({ modifiedCount: 1 }),
    };
    const refunds = {
      find: () => lean([]),
      create: jest.fn((rows: Array<Record<string, unknown>>) => {
        created.push(...rows);
        return Promise.resolve(rows.map((r) => ({ ...r, _id: new Types.ObjectId() })));
      }),
      findById: () => lean(null),
      findOne: () => ({ sort: () => lean(null) }),
    };
    const collection = (name: string) => ({
      findOne: () =>
        Promise.resolve(
          name === 'trips'
            ? { _id: tripId, status: 'SCHEDULED', departureAt: booking.departureAt, operatorId }
            : name === 'payments'
              ? { _id: new Types.ObjectId(), amountPaise: 176_000 }
              : null,
        ),
      find: () => ({ toArray: () => Promise.resolve([]) }),
      updateMany: () => Promise.resolve({}),
    });
    const changes = {
      run: jest.fn(async (args: { apply: (s: unknown) => Promise<unknown>; describe: (r: unknown) => Record<string, unknown> }) => {
        const record = await args.apply({});
        described.push(args.describe(record));
        return record;
      }),
    };
    const core = new RefundsCoreService(
      { collection } as never,
      bookings as never,
      refunds as never,
      { recount: () => Promise.resolve() } as never,
      { record: () => Promise.resolve() } as never,
      changes as never,
      { attach: () => Promise.resolve() } as never,
      {} as never,
    );
    // The booking read at the start
    jest.spyOn(core, 'bookingById').mockResolvedValue(booking as never);
    return { core, created, described };
  }

  const actor = { userId: new Types.ObjectId().toHexString() } as never;
  const now = new Date('2026-12-12T10:00:00Z');

  it('operator pays: bearer OPERATOR on the refund and in the audit entry', async () => {
    const { core, created, described } = harness();
    await core.cancel(actor, {} as never, bookingId.toHexString(), { seatIds: ['2'], reason: 'Asked by customer', cancelledBy: 'ADMIN', bearer: 'OPERATOR' }, now);
    expect(created).toHaveLength(1);
    expect(created[0]).toMatchObject({ bearer: 'OPERATOR', cancelledBy: 'ADMIN', amountPaise: 88_000, seatIds: ['2'] });
    expect(described[0]).toMatchObject({ bearer: 'OPERATOR', refundPaise: 88_000 });
  });

  it('no choice: Abra pays, as before', async () => {
    const { core, created, described } = harness();
    await core.cancel(actor, {} as never, bookingId.toHexString(), { seatIds: ['2'], reason: 'Old caller', cancelledBy: 'ADMIN' }, now);
    expect(created[0]).toMatchObject({ bearer: 'PLATFORM' });
    expect(described[0]).toMatchObject({ bearer: 'PLATFORM' });
  });

  it('a customer cancel with no refund slabs saved gets a full fare refund, so a refund record is made', async () => {
    const { core, created } = harness();
    await core.cancel(actor, {} as never, bookingId.toHexString(), { seatIds: ['1'], reason: 'Change of plans', cancelledBy: 'CUSTOMER' }, now);
    expect(created).toHaveLength(1);
    expect(created[0]).toMatchObject({ bearer: 'OPERATOR', refundPercent: 100, amountPaise: 88_000 });
  });
});

describe('refund view', () => {
  it('says when a refund was recorded by hand', () => {
    const row = {
      _id: new Types.ObjectId(),
      bookingId: new Types.ObjectId(),
      refundNo: 'RF-TEST',
      pnr: 'P',
      seatIds: ['2'],
      amountPaise: 88_000,
      refundPercent: 100,
      farePaise: 88_000,
      chargePaise: 0,
      taxAndFeePaise: 0,
      currency: 'INR',
      status: 'COMPLETED',
      reason: 'x',
      cancelledBy: 'ADMIN',
      bearer: 'PLATFORM',
      paidManually: true,
      attempts: 0,
    } as unknown as RefundDoc;
    expect(refundView(row).paidManually).toBe(true);
    expect(refundView({ ...row, paidManually: undefined } as RefundDoc).paidManually).toBe(false);
  });
  it('no slabs means a full refund; slabs that are too late still mean 0', () => {
    expect(refundPercentFor([], 1)).toBe(100);
    expect(refundPercentFor([{ hoursBefore: 24, refundPct: 50 }], 2)).toBe(0);
  });
});
