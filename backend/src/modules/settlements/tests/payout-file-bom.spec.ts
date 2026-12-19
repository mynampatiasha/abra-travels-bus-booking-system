import { Types } from 'mongoose';
import { PayoutsCoreService } from '../payouts_admin_manage.service';

/** The bank file must start with exactly one byte order mark (two broke the first header). */
describe('payout bank file', () => {
  function service(): PayoutsCoreService {
    const operatorId = new Types.ObjectId();
    const settlements = {
      find: () => ({
        sort: () => ({
          lean: () => ({
            exec: () =>
              Promise.resolve([
                {
                  settlementNo: 'ST-1',
                  operatorId,
                  operatorName: 'Alpha Lines',
                  netPaise: 160000,
                  cycleKey: '2026-12-09',
                },
              ]),
          }),
        }),
      }),
    };
    const connection = {
      collection: () => ({
        findOne: () =>
          Promise.resolve({
            _id: operatorId,
            bank: {
              status: 'VERIFIED',
              holderName: 'Alpha',
              bankName: 'Test Bank',
              ifsc: 'TEST0000001',
              accountNumberEncrypted: 'x',
            },
          }),
      }),
    };
    const changes = { run: () => Promise.resolve({ _id: new Types.ObjectId() }) };
    const encryption = { decrypt: () => '000111222333' };
    const ctor = PayoutsCoreService as unknown as new (...args: unknown[]) => PayoutsCoreService;
    return new ctor(connection, settlements, {}, {}, {}, changes, {}, encryption, {}, {});
  }

  it('has one BOM and then the header', async () => {
    const file = await service().payoutFile(
      {} as never,
      {} as never,
      { cycle: '2026-12-09' },
    );
    const bytes = file.body;
    expect([...bytes.subarray(0, 3)]).toEqual([0xef, 0xbb, 0xbf]);
    expect(bytes.subarray(3, 6).toString('utf8')).not.toBe('﻿');
    expect(bytes.toString('utf8').replace(/^﻿/, '').startsWith('Settlement,Operator')).toBe(true);
    expect(file.rows).toBe(1);
  });
});
