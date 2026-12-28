import { Types, type Connection } from 'mongoose';
import { DashboardClientManageService } from '../dashboard_client_manage.service';

function makeConnection(collections: Record<string, Array<Record<string, unknown>>>): Connection {
  function matches(doc: Record<string, unknown>, filter: Record<string, unknown>): boolean {
    for (const [k, v] of Object.entries(filter)) {
      if (k === '$or' && Array.isArray(v)) {
        if (!v.some((sub) => matches(doc, sub as Record<string, unknown>))) return false;
        continue;
      }
      const val = doc[k];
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

  return {
    collection: (name: string) => {
      const rows = collections[name] ?? [];
      return {
        find: (filter: Record<string, unknown> = {}) => ({
          toArray: async () => rows.filter((r) => matches(r, filter)),
        }),
        findOne: async (filter: Record<string, unknown> = {}) =>
          rows.find((r) => matches(r, filter)) ?? null,
        countDocuments: async (filter: Record<string, unknown> = {}) =>
          rows.filter((r) => matches(r, filter)).length,
        aggregate: () => ({ toArray: async () => [] }),
      };
    },
  } as unknown as Connection;
}

describe('DashboardClientManageService bus paper attention', () => {
  const operatorId = new Types.ObjectId();
  const activeBusId = new Types.ObjectId();
  const deletedBusId = new Types.ObjectId();
  const now = new Date('2026-12-26T09:00:00.000Z'); // 14:30 IST on 2026-12-26

  it('counts expired yesterday, ignores replaced old paper, counts expiring today in 14d, and ignores deleted bus', async () => {
    const conn = makeConnection({
      buses: [
        { _id: activeBusId, operatorId, status: 'ACTIVE' },
        { _id: deletedBusId, operatorId, status: 'ACTIVE', deletedAt: new Date('2026-12-20T00:00:00.000Z') },
      ],
      bus_documents: [
        // 1. Expired yesterday (not replaced) -> expiredPapers
        {
          _id: new Types.ObjectId(),
          operatorId,
          busId: activeBusId,
          docType: 'PERMIT',
          docName: 'Permit',
          validTill: new Date('2026-12-25T00:00:00.000Z'),
        },
        // 2. Old expired RC replaced by a newer valid RC -> ignored
        {
          _id: new Types.ObjectId(),
          operatorId,
          busId: activeBusId,
          docType: 'RC',
          docName: 'RC',
          validTill: new Date('2026-12-01T00:00:00.000Z'),
        },
        {
          _id: new Types.ObjectId(),
          operatorId,
          busId: activeBusId,
          docType: 'RC',
          docName: 'RC',
          validTill: new Date('2027-06-01T00:00:00.000Z'),
        },
        // 3. Insurance expiring today -> papers (not expiredPapers) & busId in insuranceDocBusIds
        {
          _id: new Types.ObjectId(),
          operatorId,
          busId: activeBusId,
          docType: 'INSURANCE',
          docName: 'Insurance',
          validTill: new Date('2026-12-26T00:00:00.000Z'),
        },
        // 4. Expired paper on a deleted bus -> ignored
        {
          _id: new Types.ObjectId(),
          operatorId,
          busId: deletedBusId,
          docType: 'FITNESS',
          docName: 'Fitness',
          validTill: new Date('2026-12-01T00:00:00.000Z'),
        },
      ],
    });

    const service = new DashboardClientManageService(conn);
    const view = await service.dashboard(operatorId, now);

    const keys = view.attention.map((a) => a.key);
    expect(keys.indexOf('expiredPapers')).toBeGreaterThan(-1);
    expect(keys.indexOf('expiredPapers')).toBeLessThan(keys.indexOf('papers'));

    const expired = view.attention.find((a) => a.key === 'expiredPapers');
    const expiring = view.attention.find((a) => a.key === 'papers');
    expect(expired?.count).toBe(1);
    expect(expiring?.count).toBe(1);
    expect(view.insuranceDocBusIds).toEqual([activeBusId.toHexString()]);
  });
});
