import { Types } from 'mongoose';
import { InvitationsService } from '../services/invitations.service';
import { WEBSITE_INVITER_ID as WEBSITE_INVITER_ID_FOR_TEST } from '../services/website-invitation';

/** The invitation sent by itself from the public "Partner with us" form. No database, no mail. */
function build(options: { account?: boolean; invited?: boolean; mailFails?: boolean } = {}) {
  const rows: Array<Record<string, unknown>> = [];
  const invitations = {
    existsForEmail: jest.fn(() => Promise.resolve(options.invited ?? false)),
    insert: jest.fn((invitation: Record<string, unknown>) => {
      const row = { _id: new Types.ObjectId(), createdAt: new Date(), ...invitation };
      rows.push(row);
      return Promise.resolve(row);
    }),
    update: jest.fn((_id: unknown, _status: string, set: Record<string, unknown>) =>
      Promise.resolve(Object.assign(rows[0]!, set)),
    ),
  };
  const submissions = { insertOne: jest.fn(() => Promise.resolve({})) };
  const operators = { insertOne: jest.fn(() => Promise.resolve({ _id: new Types.ObjectId() })) };
  const users = {
    findByLoginIdentifier: jest.fn(() => Promise.resolve(options.account ? {} : null)),
  };
  const email = {
    send: jest.fn((_message: { to: string }) =>
      options.mailFails ? Promise.reject(new Error('down')) : Promise.resolve(),
    ),
  };
  const config = { get: () => 'https://portal.abra.test' };
  const transactions = { run: <T>(work: (session: unknown) => Promise<T>) => work({}) };
  const auditor = { recordFromWebsite: jest.fn(() => Promise.resolve()), record: jest.fn() };
  const service = new InvitationsService(
    invitations as never,
    submissions as never,
    operators as never,
    users as never,
    {} as never,
    {} as never,
    email as never,
    config as never,
    transactions as never,
    auditor as never,
  );
  return { service, rows, email, operators, auditor };
}

const input = {
  companyName: 'Sri Balaji Travels',
  ownerName: 'Ravi Kumar',
  email: 'ravi@balaji.test',
  phone: '+919876543210',
};

describe('automatic partner invitation', () => {
  it('invites a new address once and emails the link', async () => {
    const { service, rows, email, auditor } = build();
    await expect(service.inviteFromWebsite(input, {} as never)).resolves.toEqual({
      outcome: 'SENT',
    });
    expect(email.send).toHaveBeenCalledTimes(1);
    expect(email.send.mock.calls[0]![0].to).toBe(input.email);
    expect(String(rows[0]!.invitedBy)).toBe(WEBSITE_INVITER_ID_FOR_TEST);
    expect(auditor.recordFromWebsite).toHaveBeenCalledTimes(1);
    expect(auditor.record).not.toHaveBeenCalled();
  });

  it.each([
    ['an existing account', { account: true }, input],
    ['an address invited before', { invited: true }, input],
    ['a link in the company name', {}, { ...input, companyName: 'Win at www.bad.test' }],
  ])('creates and sends nothing for %s', async (_name, options, given) => {
    const { service, email, operators } = build(options);
    const result = await service.inviteFromWebsite(given, {} as never);
    expect(result.outcome).toBe('SKIPPED');
    expect(operators.insertOne).not.toHaveBeenCalled();
    expect(email.send).not.toHaveBeenCalled();
  });

  it('says so when the email could not be sent', async () => {
    const { service } = build({ mailFails: true });
    await expect(service.inviteFromWebsite(input, {} as never)).resolves.toMatchObject({
      outcome: 'EMAIL_FAILED',
    });
  });
});
