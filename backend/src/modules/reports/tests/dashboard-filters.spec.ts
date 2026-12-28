import { Types, type Connection } from 'mongoose';
import { DashboardQueryDto } from '../dashboard_admin_manage';
import { DashboardAdminManageService } from '../dashboard_admin_manage.service';
import { indiaDay } from '../report_ranges';

describe('DashboardQueryDto validation', () => {
  const schema = DashboardQueryDto.zodSchema;

  it('accepts valid from/to and optional filters', () => {
    const today = indiaDay(new Date());
    const parsed = schema.safeParse({
      from: today,
      to: today,
      operatorId: new Types.ObjectId().toHexString(),
      routeId: new Types.ObjectId().toHexString(),
      busType: 'AC_SLEEPER',
    });
    expect(parsed.success).toBe(true);
  });

  it('rejects from > to', () => {
    const parsed = schema.safeParse({ from: '2026-12-10', to: '2026-12-05' });
    expect(parsed.success).toBe(false);
  });

  it('rejects future to date', () => {
    const parsed = schema.safeParse({ from: '2026-12-01', to: '2099-01-01' });
    expect(parsed.success).toBe(false);
  });

  it('rejects ranges over ~2 years', () => {
    const parsed = schema.safeParse({ from: '2023-01-01', to: '2026-12-01' });
    expect(parsed.success).toBe(false);
  });
});

describe('DashboardAdminManageService filters', () => {
  const opA = new Types.ObjectId();
  const opB = new Types.ObjectId();
  const routeA = new Types.ObjectId();
  const routeB = new Types.ObjectId();
  const tripA = new Types.ObjectId();
  const tripB = new Types.ObjectId();

  const tripsData = [
    {
      _id: tripA,
      operatorId: opA,
      routeId: routeA,
      route: 'Hyderabad -> Bengaluru',
      status: 'COMPLETED',
      departureAt: new Date('2026-12-10T10:00:00.000Z'),
      seatCounts: { booked: 20, total: 40 },
      bus: { busTypeKey: 'AC_SLEEPER', busTypeName: 'AC Sleeper' },
    },
    {
      _id: tripB,
      operatorId: opB,
      routeId: routeB,
      route: 'Bengaluru -> Chennai',
      status: 'COMPLETED',
      departureAt: new Date('2026-12-12T10:00:00.000Z'),
      seatCounts: { booked: 10, total: 40 },
      bus: { busTypeKey: 'NON_AC_SEATER', busTypeName: 'Non-AC Seater' },
    },
  ];

  const bookingsData = [
    {
      _id: new Types.ObjectId(),
      operatorId: opA,
      tripId: tripA,
      status: 'CONFIRMED',
      amountPaise: 200_000,
      commissionPaise: 20_000,
      baseFarePaise: 200_000,
      discountPaise: 0,
      passengers: [{ seatId: '1', status: 'CONFIRMED' }],
      createdAt: new Date('2026-12-10T08:00:00.000Z'),
    },
    {
      _id: new Types.ObjectId(),
      operatorId: opB,
      tripId: tripB,
      status: 'CONFIRMED',
      amountPaise: 100_000,
      commissionPaise: 10_000,
      baseFarePaise: 100_000,
      discountPaise: 0,
      passengers: [{ seatId: '2', status: 'CONFIRMED' }],
      createdAt: new Date('2026-12-12T08:00:00.000Z'),
    },
  ];

  function matchesFilter(doc: Record<string, unknown>, filter: Record<string, unknown>): boolean {
    for (const [k, v] of Object.entries(filter)) {
      if (k === '$or' && Array.isArray(v)) {
        if (!v.some((sub) => matchesFilter(doc, sub as Record<string, unknown>))) return false;
        continue;
      }
      const val = k.split('.').reduce<unknown>((acc, part) => (acc && typeof acc === 'object' ? (acc as Record<string, unknown>)[part] : undefined), doc);
      if (v && typeof v === 'object' && !(v instanceof Types.ObjectId) && !(v instanceof Date)) {
        const ops = v as Record<string, unknown>;
        if ('$in' in ops && Array.isArray(ops.$in)) {
          const hit = ops.$in.some((item) =>
            item instanceof Types.ObjectId && val instanceof Types.ObjectId
              ? item.equals(val)
              : item === val,
          );
          if (!hit) return false;
        }
        if ('$ne' in ops && val === ops.$ne) return false;
        if ('$gt' in ops && !(typeof val === 'number' && val > (ops.$gt as number))) return false;
        if ('$gte' in ops && !(val instanceof Date && val >= (ops.$gte as Date))) return false;
        if ('$lt' in ops && !(val instanceof Date && val < (ops.$lt as Date))) return false;
        if ('$exists' in ops && ops.$exists === false && val !== undefined) return false;
      } else if (v instanceof Types.ObjectId) {
        if (!(val instanceof Types.ObjectId && val.equals(v))) return false;
      } else if (val !== v) {
        return false;
      }
    }
    return true;
  }

  function mockConnection(): Connection {
    const collections: Record<string, Array<Record<string, unknown>>> = {
      trips: tripsData as unknown as Array<Record<string, unknown>>,
      bookings: bookingsData as unknown as Array<Record<string, unknown>>,
      operators: [
        { _id: opA, displayName: 'Asha Travels', status: 'ACTIVE' },
        { _id: opB, displayName: 'Bala Travels', status: 'ACTIVE' },
      ],
      routes: [
        { _id: routeA, name: 'Hyderabad -> Bengaluru', isDeleted: false },
        { _id: routeB, name: 'Bengaluru -> Chennai', isDeleted: false },
      ],
      bus_types: [
        { _id: new Types.ObjectId(), key: 'AC_SLEEPER', name: 'AC Sleeper', isActive: true },
        { _id: new Types.ObjectId(), key: 'NON_AC_SEATER', name: 'Non-AC Seater', isActive: true },
      ],
      refunds: [],
      booking_ratings: [],
      live_tracking: [],
      onboarding_submissions: [],
      sos_alerts: [],
      payments: [],
      settlements: [],
      bus_documents: [],
      place_requests: [],
      audit_logs: [],
      users: [],
    };

    const makeCol = (name: string) => {
      const rows = collections[name] ?? [];
      return {
        find: (filter: Record<string, unknown> = {}) => {
          const matched = rows.filter((r) => matchesFilter(r, filter));
          const chain = {
            sort: () => chain,
            limit: (n: number) => ({ toArray: async () => matched.slice(0, n) }),
            toArray: async () => matched,
          };
          return chain;
        },
        distinct: async (field: string, filter: Record<string, unknown> = {}) => [
          ...new Set(rows.filter((r) => matchesFilter(r, filter)).map((r) => r[field])),
        ],
        countDocuments: async (filter: Record<string, unknown> = {}) =>
          rows.filter((r) => matchesFilter(r, filter)).length,
        aggregate: (pipeline: Array<Record<string, unknown>>) => ({
          toArray: async () => {
            const matchStage = pipeline.find((s) => '$match' in s)?.$match as Record<string, unknown> | undefined;
            const matched = matchStage ? rows.filter((r) => matchesFilter(r, matchStage)) : rows;

            // Handle the specific aggregations used by DashboardAdminManageService
            if (name === 'bookings') {
              if (pipeline.some((s) => '$group' in s && (s.$group as Record<string, unknown>)._id === null)) {
                if (matched.length === 0) return [];
                return [
                  {
                    _id: null,
                    bookings: matched.length,
                    cancelled: 0,
                    grossPaise: matched.reduce((s, r) => s + Number(r.amountPaise ?? 0), 0),
                    refundedPaise: 0,
                    commissionPaise: matched.reduce((s, r) => s + Number(r.commissionPaise ?? 0), 0),
                  },
                ];
              }
              if (pipeline.some((s) => '$group' in s && (s.$group as Record<string, unknown>)._id === '$operatorId')) {
                const byOp = new Map<string, { _id: unknown; bookings: number; grossPaise: number; refundedPaise: number; commissionPaise: number; cancelled: number }>();
                for (const r of matched) {
                  const id = String(r.operatorId);
                  const cur = byOp.get(id) ?? { _id: r.operatorId, bookings: 0, grossPaise: 0, refundedPaise: 0, commissionPaise: 0, cancelled: 0 };
                  cur.bookings += 1;
                  cur.grossPaise += Number(r.amountPaise ?? 0);
                  cur.commissionPaise += Number(r.commissionPaise ?? 0);
                  byOp.set(id, cur);
                }
                return [...byOp.values()];
              }
              // bucketTotals or series or byRoute
              return [];
            }
            if (name === 'trips' && pipeline.some((s) => '$group' in s)) {
              if (matched.length === 0) return [];
              return [
                {
                  _id: null,
                  booked: matched.reduce((s, t) => s + Number((t.seatCounts as { booked: number }).booked), 0),
                  total: matched.reduce((s, t) => s + Number((t.seatCounts as { total: number }).total), 0),
                },
              ];
            }
            return [];
          },
        }),
      };
    };

    return { collection: makeCol } as unknown as Connection;
  }

  it('changes returned numbers when date range, operator, route, or busType filters are applied', async () => {
    const svc = new DashboardAdminManageService(mockConnection());
    const now = new Date('2026-12-23T09:00:00.000Z');

    const all = await svc.dashboard({ from: '2026-12-01', to: '2026-12-23' }, now);
    expect(all.cards.find((c) => c.key === 'bookings')?.value).toBe(2);
    expect(all.cards.find((c) => c.key === 'gross')?.value).toBe(300_000);
    expect(all.cards.find((c) => c.key === 'operators')?.value).toBe(2);
    expect(all.cards.find((c) => c.key === 'occupancy')?.value).toBe(38); // 30/80
    expect(all.filterOptions.operators).toHaveLength(2);
    expect(all.filterOptions.routes).toHaveLength(2);
    expect(all.filterOptions.busTypes).toHaveLength(2);

    const onlyOpA = await svc.dashboard({ from: '2026-12-01', to: '2026-12-23', operatorId: opA.toHexString() }, now);
    expect(onlyOpA.cards.find((c) => c.key === 'bookings')?.value).toBe(1);
    expect(onlyOpA.cards.find((c) => c.key === 'gross')?.value).toBe(200_000);
    expect(onlyOpA.cards.find((c) => c.key === 'occupancy')?.value).toBe(50); // 20/40

    const onlyRouteB = await svc.dashboard({ from: '2026-12-01', to: '2026-12-23', routeId: routeB.toHexString() }, now);
    expect(onlyRouteB.cards.find((c) => c.key === 'bookings')?.value).toBe(1);
    expect(onlyRouteB.cards.find((c) => c.key === 'gross')?.value).toBe(100_000);

    const onlyAc = await svc.dashboard({ from: '2026-12-01', to: '2026-12-23', busType: 'AC_SLEEPER' }, now);
    expect(onlyAc.cards.find((c) => c.key === 'bookings')?.value).toBe(1);

    const dec11Only = await svc.dashboard({ from: '2026-12-11', to: '2026-12-11' }, now);
    expect(dec11Only.cards.find((c) => c.key === 'bookings')?.value).toBe(0);
    expect(dec11Only.cards.find((c) => c.key === 'gross')?.value).toBe(0);
  });
});
