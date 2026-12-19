import { Types } from 'mongoose';
import { type CouponRow, CouponsService, offerWords } from '../coupons.service';

/*
 * GET /coupons/eligible: the codes a customer can use on a booking. It must list exactly the codes
 * POST /coupons/validate would accept for the same customer, trip and base fare.
 */

const day = (offset: number) => new Date(Date.now() + offset * 86_400_000);
const ashaId = new Types.ObjectId();
const otherOperatorId = new Types.ObjectId();
const tripId = new Types.ObjectId();
const customerId = new Types.ObjectId();

type Row = CouponRow & { _id: Types.ObjectId };

function coupon(code: string, overrides: Partial<CouponRow> = {}): Row {
  return {
    _id: new Types.ObjectId(),
    code,
    title: `${code} title`,
    description: '',
    discountType: 'FLAT',
    value: 5_000,
    minBookingPaise: 0,
    usageLimit: 0,
    perCustomerLimit: 1,
    usedCount: 0,
    fundedBy: 'ABRA',
    restrictions: { operatorIds: [], routeIds: [], newUsersOnly: false },
    startsAt: day(-1),
    endsAt: day(30),
    status: 'ACTIVE',
    ...overrides,
  };
}

function service(rows: Row[], options: { usedByCustomer?: string[]; confirmedBookings?: number } = {}) {
  const lean = (value: unknown) => ({ lean: () => ({ exec: () => Promise.resolve(value) }) });
  const find = jest.fn(() => ({ sort: () => ({ limit: () => lean(rows) }) }));
  const model = {
    find,
    findOne: jest.fn((query: { code: string }) => lean(rows.find((row) => row.code === query.code) ?? null)),
  };
  const used = new Set(options.usedByCustomer ?? []);
  const collections: Record<string, unknown> = {
    trips: { findOne: jest.fn(() => Promise.resolve({ operatorId: ashaId })) },
    coupon_redemptions: {
      countDocuments: jest.fn((query: { couponId: Types.ObjectId }) =>
        Promise.resolve(rows.some((row) => row._id.equals(query.couponId) && used.has(row.code)) ? 1 : 0),
      ),
    },
    bookings: { countDocuments: jest.fn(() => Promise.resolve(options.confirmedBookings ?? 0)) },
  };
  const connection = { collection: jest.fn((name: string) => collections[name]) };
  return { coupons: new CouponsService(connection as never, model as never, {} as never), find };
}

describe('CouponsService.eligible', () => {
  it('lists only the codes the validate rules accept, best discount first, with the discount and conditions', async () => {
    const rows = [
      coupon('FLAT50'),
      coupon('TENPC', { discountType: 'PERCENT', value: 10, maxDiscountPaise: 10_000, minBookingPaise: 50_000 }),
      coupon('BIGSPEND', { minBookingPaise: 200_000 }),
      coupon('USEDUP', { usageLimit: 5, usedCount: 5 }),
      coupon('ASHAONLY', { value: 2_000, restrictions: { operatorIds: [ashaId], routeIds: [], newUsersOnly: false } }),
      coupon('OTHERBUS', { restrictions: { operatorIds: [otherOperatorId], routeIds: [], newUsersOnly: false } }),
      coupon('ONCE'),
      coupon('FIRSTRIDE', { restrictions: { operatorIds: [], routeIds: [], newUsersOnly: true } }),
    ];
    const { coupons } = service(rows, { usedByCustomer: ['ONCE'], confirmedBookings: 2 });

    const listed = await coupons.eligible(customerId, tripId.toHexString(), 80_000);

    expect(listed.map((c) => c.code)).toEqual(['TENPC', 'FLAT50', 'ASHAONLY']);
    expect(listed[0]).toMatchObject({
      code: 'TENPC',
      discountPaise: 8_000,
      offer: '10% off up to Rs 100',
      terms: ['Valid on bookings of Rs 500 or more.', 'One use for each customer.'],
    });
    // Every listed code is one "Apply" accepts with the same discount
    for (const item of listed) {
      const check = await coupons.check(customerId, tripId.toHexString(), item.code, 80_000);
      expect(check).toEqual({ code: item.code, valid: true, discountPaise: item.discountPaise });
    }
  });

  it('asks only for active, in-date codes and never lists a paused or expired one', async () => {
    const rows = [
      coupon('LIVE'),
      // Rows the query should not return; if they slipped through, the check still refuses them
      coupon('PAUSED', { status: 'PAUSED' }),
      coupon('EXPIRED', { endsAt: day(-1) }),
      coupon('LATER', { startsAt: day(2) }),
    ];
    const { coupons, find } = service(rows);

    const listed = await coupons.eligible(customerId, tripId.toHexString(), 80_000);

    expect(listed.map((c) => c.code)).toEqual(['LIVE']);
    const filter = (find.mock.calls[0] as unknown as [Record<string, unknown>])[0];
    expect(filter.status).toBe('ACTIVE');
    expect(filter).toHaveProperty('startsAt.$lte');
    expect(filter).toHaveProperty('endsAt.$gt');
  });

  it('a first-booking code is listed for a customer with no confirmed booking', async () => {
    const { coupons } = service([coupon('FIRSTRIDE', { restrictions: { operatorIds: [], routeIds: [], newUsersOnly: true } })]);
    const listed = await coupons.eligible(customerId, tripId.toHexString(), 80_000);
    expect(listed.map((c) => c.code)).toEqual(['FIRSTRIDE']);
    expect(listed[0]?.terms).toContain('For your first booking only.');
  });

  it('offerWords keeps the public offers wording', () => {
    expect(
      offerWords({
        discountType: 'FLAT',
        value: 15_000,
        maxDiscountPaise: null,
        minBookingPaise: 0,
        newUsersOnly: false,
        perCustomerLimit: 2,
        usageLimit: 10,
      }),
    ).toEqual({ gives: 'Rs 150 off', terms: ['Up to 2 uses for each customer.', 'Limited number of uses in total.'] });
  });
});
