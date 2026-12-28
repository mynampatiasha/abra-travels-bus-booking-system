import { Types, type Connection } from 'mongoose';
import { computeFollowUpStatus, RatingsService } from '../ratings.service';

describe('Ratings follow-up rules and summary filtering', () => {
  it('computeFollowUpStatus handles 5★ no comment, 5★ with comment, spaces-only, and 3★ without comment', () => {
    expect(computeFollowUpStatus(5, undefined)).toBe('NO_FOLLOW_UP_NEEDED');
    expect(computeFollowUpStatus(4, '')).toBe('NO_FOLLOW_UP_NEEDED');
    expect(computeFollowUpStatus(5, '   \t\n  ')).toBe('NO_FOLLOW_UP_NEEDED');
    expect(computeFollowUpStatus(5, 'Great driver')).toBe('PENDING');
    expect(computeFollowUpStatus(4, 'Clean bus')).toBe('PENDING');
    expect(computeFollowUpStatus(3, undefined)).toBe('PENDING');
    expect(computeFollowUpStatus(1, '   ')).toBe('PENDING');
  });

  function makeService(initialDocs: Array<Record<string, unknown>> = []) {
    const docs = [...initialDocs];
    const auditLogs: Array<Record<string, unknown>> = [];

    const matches = (doc: Record<string, unknown>, filter: Record<string, unknown>) =>
      Object.entries(filter).every(([k, v]) => {
        const val = doc[k];
        if (v && typeof v === 'object' && !(v instanceof Types.ObjectId) && !(v instanceof Date)) {
          const ops = v as Record<string, unknown>;
          if ('$lte' in ops) return typeof val === 'number' && val <= (ops.$lte as number);
          if ('$gte' in ops && '$lt' in ops) {
            return val instanceof Date && val >= (ops.$gte as Date) && val < (ops.$lt as Date);
          }
        }
        if (v instanceof Types.ObjectId) return val instanceof Types.ObjectId && val.equals(v);
        return val === v;
      });

    const ratingsModel = {
      findOne: (filter: Record<string, unknown>) => ({
        lean: () => ({
          exec: async () => docs.find((d) => matches(d, filter)) ?? null,
        }),
      }),
      findByIdAndUpdate: (id: Types.ObjectId, update: { $set: Record<string, unknown> }) => ({
        lean: () => ({
          exec: async () => {
            const idx = docs.findIndex((d) => (d._id as Types.ObjectId).equals(id));
            if (idx < 0) return null;
            docs[idx] = { ...docs[idx], ...update.$set };
            return docs[idx];
          },
        }),
      }),
      find: (filter: Record<string, unknown>) => {
        const filtered = docs.filter((d) => matches(d, filter));
        let skipN = 0;
        let limitN = filtered.length;
        const chain = {
          sort: () => chain,
          skip: (n: number) => {
            skipN = n;
            return chain;
          },
          limit: (n: number) => {
            limitN = n;
            return chain;
          },
          lean: () => ({
            exec: async () => filtered.slice(skipN, skipN + limitN),
          }),
        };
        return chain;
      },
      countDocuments: async (filter: Record<string, unknown>) =>
        docs.filter((d) => matches(d, filter)).length,
      aggregate: (pipeline: Array<Record<string, unknown>>) => ({
        exec: async () => {
          const match = (pipeline[0]?.$match ?? {}) as Record<string, unknown>;
          const counts = new Map<number, number>();
          for (const d of docs.filter((row) => matches(row, match))) {
            const s = Number(d.stars);
            counts.set(s, (counts.get(s) ?? 0) + 1);
          }
          return [...counts.entries()].map(([_id, count]) => ({ _id, count }));
        },
      }),
    };

    const connection = {
      collection: (name: string) => ({
        find: () => ({ toArray: async () => [] }),
        insertOne: async (row: Record<string, unknown>) => {
          if (name === 'audit_logs') auditLogs.push(row);
          return { insertedId: new Types.ObjectId() };
        },
      }),
    } as unknown as Connection;

    const changes = {
      run: async (cfg: { apply: (s: unknown) => Promise<unknown> }) => cfg.apply(undefined),
    };

    const service = new RatingsService(
      connection,
      ratingsModel as never,
      {} as never,
      {} as never,
      changes as never,
    );
    return { service, docs, auditLogs };
  }

  it('customer edits recompute status in both directions and handle already-completed ratings', async () => {
    const customerId = new Types.ObjectId();
    const operatorId = new Types.ObjectId();
    const bookingId = new Types.ObjectId();
    const ratingId = new Types.ObjectId();
    const future = new Date(Date.now() + 60 * 60 * 1000);

    const { service, docs, auditLogs } = makeService([
      {
        _id: ratingId,
        bookingId,
        customerId,
        operatorId,
        tripId: new Types.ObjectId(),
        pnr: 'PNR1',
        routeName: 'Hyd -> Blr',
        customerName: 'Asha',
        customerPhone: '9999999999',
        stars: 5,
        tags: ['CLEANLINESS'],
        followUpStatus: 'NO_FOLLOW_UP_NEEDED',
        editableUntil: future,
        createdAt: new Date(),
        updatedAt: new Date(),
      },
    ]);

    // 5★ no comment -> edited to 3★ no comment -> PENDING
    const editedDown = await (service as unknown as {
      updateRatingForBooking: (b: unknown, i: unknown, n: Date) => Promise<Record<string, unknown>>;
    }).updateRatingForBooking(
      { _id: bookingId, customerId },
      { stars: 3, tags: ['CLEANLINESS'], comment: '   ' },
      new Date(),
    );
    expect(editedDown.followUpStatus).toBe('PENDING');

    // 3★ -> edited back to 5★ no comment -> NO_FOLLOW_UP_NEEDED
    const editedUp = await (service as unknown as {
      updateRatingForBooking: (b: unknown, i: unknown, n: Date) => Promise<Record<string, unknown>>;
    }).updateRatingForBooking(
      { _id: bookingId, customerId },
      { stars: 5, tags: ['CLEANLINESS'], comment: '' },
      new Date(),
    );
    expect(editedUp.followUpStatus).toBe('NO_FOLLOW_UP_NEEDED');

    // Already COMPLETED at 3★ -> edited to 4★ keeps COMPLETED and note
    docs[0]!.stars = 3;
    docs[0]!.followUpStatus = 'COMPLETED';
    docs[0]!.followUpNote = 'Spoke with passenger';
    const stayedComplete = await (service as unknown as {
      updateRatingForBooking: (b: unknown, i: unknown, n: Date) => Promise<Record<string, unknown>>;
    }).updateRatingForBooking(
      { _id: bookingId, customerId },
      { stars: 4, tags: [], comment: '' },
      new Date(),
    );
    expect(stayedComplete.followUpStatus).toBe('COMPLETED');
    expect(stayedComplete.followUpNote).toBe('Spoke with passenger');

    // Already COMPLETED at 3★ -> edited to 1★ (1-3★ and lower than before) -> PENDING + audit history keeps old note
    docs[0]!.stars = 3;
    docs[0]!.followUpStatus = 'COMPLETED';
    docs[0]!.followUpNote = 'Original follow-up note';
    const reopened = await (service as unknown as {
      updateRatingForBooking: (b: unknown, i: unknown, n: Date) => Promise<Record<string, unknown>>;
    }).updateRatingForBooking(
      { _id: bookingId, customerId },
      { stars: 1, tags: [], comment: 'Still bad' },
      new Date(),
    );
    expect(reopened.followUpStatus).toBe('PENDING');
    expect(auditLogs.length).toBe(1);
    expect((auditLogs[0]!.before as Record<string, unknown>).followUpNote).toBe(
      'Original follow-up note',
    );
  });

  it('refuses Mark complete when followUpStatus is NO_FOLLOW_UP_NEEDED', async () => {
    const operatorId = new Types.ObjectId();
    const ratingId = new Types.ObjectId();
    const { service } = makeService([
      {
        _id: ratingId,
        bookingId: new Types.ObjectId(),
        customerId: new Types.ObjectId(),
        operatorId,
        tripId: new Types.ObjectId(),
        pnr: 'PNR2',
        routeName: 'Hyd -> Blr',
        customerName: 'Asha',
        customerPhone: '9999999999',
        stars: 5,
        tags: [],
        followUpStatus: 'NO_FOLLOW_UP_NEEDED',
        editableUntil: new Date(),
        createdAt: new Date(),
        updatedAt: new Date(),
      },
    ]);

    await expect(
      service.markComplete(
        {
          userId: new Types.ObjectId().toHexString(),
          userType: 'OPERATOR_STAFF',
          operatorId: operatorId.toHexString(),
        } as never,
        { ip: '127.0.0.1' } as never,
        ratingId.toHexString(),
        'Done',
        'operator',
      ),
    ).rejects.toThrow('This rating does not need a follow-up.');
  });

  it('keeps summary average and star breakdown across all ratings when star or follow-up filter is active', async () => {
    const operatorId = new Types.ObjectId();
    const { service } = makeService([
      {
        _id: new Types.ObjectId(),
        bookingId: new Types.ObjectId(),
        customerId: new Types.ObjectId(),
        operatorId,
        tripId: new Types.ObjectId(),
        pnr: 'P1',
        routeName: 'R1',
        customerName: 'C1',
        customerPhone: '1',
        stars: 5,
        tags: [],
        followUpStatus: 'NO_FOLLOW_UP_NEEDED',
        editableUntil: new Date(),
        createdAt: new Date(),
        updatedAt: new Date(),
      },
      {
        _id: new Types.ObjectId(),
        bookingId: new Types.ObjectId(),
        customerId: new Types.ObjectId(),
        operatorId,
        tripId: new Types.ObjectId(),
        pnr: 'P2',
        routeName: 'R1',
        customerName: 'C2',
        customerPhone: '2',
        stars: 1,
        tags: [],
        followUpStatus: 'PENDING',
        editableUntil: new Date(),
        createdAt: new Date(),
        updatedAt: new Date(),
      },
    ]);

    const view = await service.listForOperator(
      {
        userId: new Types.ObjectId().toHexString(),
        userType: 'OPERATOR_STAFF',
        operatorId: operatorId.toHexString(),
      } as never,
      { stars: 1, page: 1, pageSize: 50 },
    );

    expect(view.items).toHaveLength(1);
    expect(view.items[0]!.stars).toBe(1);
    expect(view.total).toBe(1);
    expect(view.summary.total).toBe(2);
    expect(view.summary.average).toBe(3);
    expect(view.summary.breakdown['5']).toBe(1);
    expect(view.summary.breakdown['1']).toBe(1);
  });
});
