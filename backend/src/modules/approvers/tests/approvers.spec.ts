import { Types } from 'mongoose';
import { BankAutoVerifyService, sameHolderName } from '../../operators/bank_auto_verify.service';
import { SosCoreService } from '../../women-safety/sos_core.service';
import { ApproverDirectory } from '../approver_directory.service';

// Everything here is faked: nothing connects to a database or to Razorpay.

const query = (value: unknown) => ({ lean: () => ({ exec: () => Promise.resolve(value) }) });
const person = (userType = 'STAFF') => ({ _id: new Types.ObjectId(), userType, name: 'P' });

describe('who is told', () => {
  const chosen = person();
  const other = person();
  const left = new Types.ObjectId();

  const directory = (stored: Record<string, Types.ObjectId[]>) =>
    new ApproverDirectory(
      { findOne: () => query(stored) } as any,
      {
        findAll: () =>
          Promise.resolve([{ _id: new Types.ObjectId(), permissionKeys: ['operators.approve'] }]),
      } as any,
      {
        findActiveByRoleIds: () => Promise.resolve([chosen, other, person('OPERATOR_STAFF')]),
      } as any,
    );

  it('is only the chosen people', async () => {
    const told = await directory({ bank: [chosen._id] }).recipientsFor('bank');
    expect(told).toEqual([chosen]);
  });

  it('is everybody with the permission when nobody was chosen', async () => {
    expect(await directory({}).recipientsFor('bank')).toEqual([chosen, other]);
  });

  it('is everybody with the permission when the chosen person no longer qualifies', async () => {
    expect(await directory({ bank: [left] }).recipientsFor('bank')).toEqual([chosen, other]);
  });
});

describe('automatic bank verification', () => {
  const operatorId = new Types.ObjectId();
  const userId = new Types.ObjectId().toHexString();
  const operator = {
    _id: operatorId,
    companyName: 'Sri Travels',
    payoutMode: 'MANUAL',
    bank: { holderName: 'Sri Travels', accountNumberEncrypted: 'x', ifsc: 'I', status: 'PENDING' },
  };

  const run = async (options: {
    available?: boolean;
    status?: string;
    registeredName?: string | null;
  }) => {
    const verified: Array<Record<string, any>> = [];
    const events: string[] = [];
    const checks = {
      availability: () => Promise.resolve({ available: options.available ?? true }),
      start: jest.fn().mockResolvedValue({
        validationId: 'fav_1',
        status: options.status ?? 'ACTIVE',
        registeredName: options.registeredName === undefined ? 'SRI TRAVELS' : options.registeredName,
      }),
    };
    const operators = {
      findById: () => query(operator),
      updateOne: () => ({ exec: () => Promise.resolve() }),
      findOneAndUpdate: (_filter: unknown, update: Record<string, any>) => {
        verified.push(update.$set);
        return query(operator);
      },
    };
    const service = new BankAutoVerifyService(
      { model: () => operators } as any,
      checks as any,
      { decrypt: () => '123456789' } as any,
      { run: (work: (session: unknown) => unknown) => work({}) } as any,
      { record: () => Promise.resolve() } as any,
      { record: (event: { type: string }) => Promise.resolve(events.push(event.type)) } as any,
      { toStaff: () => undefined, toOperator: () => undefined } as any,
    );
    const passed = await service.tryVerify(operatorId.toHexString(), userId);
    return { passed, verified, events, checks };
  };

  it('verifies a passing account, tells the owner and leaves the payout mode alone', async () => {
    const result = await run({});
    expect(result.passed).toBe(true);
    expect(result.verified[0]?.['bank.status']).toBe('VERIFIED');
    expect(Object.keys(result.verified[0] ?? {})).not.toContain('payoutMode');
    expect(result.events).toEqual(['operator.bank-verified']);
  });

  it('never verifies on a development or unfinished gateway', async () => {
    const result = await run({ available: false });
    expect(result.passed).toBe(false);
    expect(result.verified).toEqual([]);
    expect(result.checks.start).not.toHaveBeenCalled();
  });

  it.each([
    ['an inactive account', { status: 'INVALID' }],
    ['a check still running', { status: 'PENDING' }],
    ['another holder name', { registeredName: 'Ravi Kumar' }],
    ['no holder name from the bank', { registeredName: null }],
  ])('leaves %s for a person', async (_name, options) => {
    const result = await run(options);
    expect(result.passed).toBe(false);
    expect(result.verified).toEqual([]);
  });

  it('compares names without punctuation or titles', () => {
    expect(sameHolderName('M/s. Sri Travels', 'SRI  TRAVELS')).toBe(true);
    expect(sameHolderName('Sri Travels', 'Sri Tours')).toBe(false);
    expect(sameHolderName('', '')).toBe(false);
  });
});

describe('SOS levels', () => {
  const second = { _id: new Types.ObjectId() };
  const alert = {
    _id: new Types.ObjectId(),
    alertNumber: 'SOS-1',
    raisedById: new Types.ObjectId(),
  };

  const build = (levels: Record<string, unknown[]>, claimed: unknown = alert) => {
    const finds: Array<Record<string, any>> = [];
    const sent: Array<{ type: string; payload: Record<string, any> }> = [];
    const alerts = {
      find: (filter: Record<string, any>) => {
        finds.push(filter);
        const due = filter.notifiedLevels.$ne === 2 ? [alert] : [];
        return { exec: () => Promise.resolve(due) };
      },
      findOneAndUpdate: () => ({ exec: () => Promise.resolve(claimed) }),
      updateOne: jest.fn(),
    };
    const router = {
      handle: (message: any) => Promise.resolve(void sent.push(message)),
    };
    const service = new SosCoreService(
      alerts as any,
      {} as any,
      { db: {} } as any,
      {} as any,
      {} as any,
      {} as any,
      {} as any,
      router as any,
      undefined,
      { chosen: (kind: string) => Promise.resolve(levels[kind] ?? []) } as any,
    );
    return { service, finds, sent, alerts };
  };

  it('tells L2 about an alert nobody acknowledged for 2 minutes, and L3 after 5', async () => {
    const { service, finds, sent } = build({ sosL2: [second] });
    const now = new Date('2026-12-08T10:00:00Z');
    expect(await service.tellNextLevels(now)).toBe(1);
    expect(sent[0]?.type).toBe('sos.level-alert');
    expect(sent[0]?.payload.sosStaffIds).toEqual([second._id.toHexString()]);
    expect(finds.map((f) => now.getTime() - f.createdAt.$lte.getTime())).toEqual([120000, 300000]);
    expect(finds[0]?.acknowledgedAt).toEqual({ $exists: false });
  });

  it('tells nobody twice when another worker claimed the level', async () => {
    const { service, sent } = build({ sosL2: [second] }, null);
    expect(await service.tellNextLevels()).toBe(0);
    expect(sent).toEqual([]);
  });

  it('names L1 at once, and nobody in particular when no levels are set up', async () => {
    const withLevels = build({ sosL1: [second] });
    expect(await (withLevels.service as any).startLevels(alert._id)).toEqual({
      sosStaffIds: [second._id.toHexString()],
    });
    const without = build({});
    expect(await (without.service as any).startLevels(alert._id)).toEqual({});
    expect(without.alerts.updateOne).not.toHaveBeenCalled();
  });
});
