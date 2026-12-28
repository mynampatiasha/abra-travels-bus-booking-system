import { Types } from 'mongoose';
import { ApiException } from '../../../common/errors/api-exception';
import { MetaCloudWhatsAppProvider } from '../../../integrations/whatsapp/meta-cloud-whatsapp.provider';
import { type WhatsAppTemplateMessage } from '../../../integrations/whatsapp/whatsapp-provider.interface';
import { SubmissionReviewService } from '../../onboarding/services/submission-review.service';
import { ApprovalActionsService, REASON_WINDOW_MS } from '../approval_actions.service';
import { WhatsAppApprovalSender } from '../approval_sender.service';
import { type ApprovalKind, buttonPayload, parseButtonPayload } from '../approval_store';

// Everything here is faked: no database, and no WhatsApp message is ever sent.

const PHONE = '+919800000001';
const CLIENT = { ip: '203.0.113.7' };

type Row = Record<string, any>;

function fakeApprovals() {
  const rows: Row[] = [];
  const matches = (row: Row, filter: Row) =>
    Object.entries(filter).every(([key, value]) => {
      if (value && typeof value === 'object' && '$gt' in value) {
        return row[key] instanceof Date && row[key] > value.$gt;
      }
      return String(row[key]) === String(value);
    });
  const chain = (value: unknown) => ({ lean: () => ({ exec: () => Promise.resolve(value) }) });
  return {
    rows,
    create(row: Row) {
      if (rows.some((r) => r.eventId === row.eventId && String(r.userId) === String(row.userId))) {
        return Promise.reject(Object.assign(new Error('dup'), { code: 11000 }));
      }
      rows.push({ _id: new Types.ObjectId(), ...row });
      return Promise.resolve({});
    },
    findOne: (filter: Row) => chain(rows.find((r) => matches(r, filter)) ?? null),
    findOneAndUpdate(filter: Row, update: { $set: Row }) {
      const row = rows.find((r) => matches(r, filter));
      const before = row ? { ...row } : null;
      if (row) Object.assign(row, update.$set);
      return chain(before);
    },
    updateOne(filter: Row, update: { $set: Row }) {
      const row = rows.find((r) => matches(r, filter));
      if (row) Object.assign(row, update.$set);
      return Promise.resolve({});
    },
    updateMany(filter: Row, update: { $set: Row }) {
      rows.filter((r) => matches(r, filter)).forEach((r) => Object.assign(r, update.$set));
      return Promise.resolve({});
    },
    deleteOne(filter: Row) {
      const index = rows.findIndex((r) => matches(r, filter));
      if (index >= 0) rows.splice(index, 1);
      return Promise.resolve({});
    },
  };
}

function sender(settings: Row = {}, fail = false) {
  const approvals = fakeApprovals();
  const sent: WhatsAppTemplateMessage[] = [];
  const service = new WhatsAppApprovalSender(
    approvals as any,
    {
      providerKey: 'test',
      sendTemplate: (message: WhatsAppTemplateMessage) => {
        if (fail) return Promise.reject(new Error('refused'));
        sent.push(message);
        return Promise.resolve();
      },
    },
    {
      effective: () =>
        Promise.resolve({
          enabled: true,
          appSecret: 'secret',
          approvedTemplateKeys: ['abra_kyc_approval', 'abra_sos_alert'],
          templateLanguages: { abra_kyc_approval: 'en' },
          notificationTemplateLanguage: 'en_US',
          ...settings,
        }),
    } as any,
  );
  return { service, approvals, sent };
}

const kyc = (eventId = 'e1') => ({
  eventId,
  submissionId: 'a'.repeat(24),
  version: 'v1',
  approverName: 'Asha',
  subject: 'Blue Bus',
  isBus: false,
});

describe('sending the approval message', () => {
  const who = { userId: new Types.ObjectId(), phone: PHONE };

  it('sends Approve, Reject and the View Details page', async () => {
    const { service, sent, approvals } = sender();
    expect(await service.sendKyc(who, kyc())).toBe(true);
    const token = approvals.rows[0]!.token;
    expect(sent[0]).toMatchObject({
      to: PHONE,
      templateName: 'abra_kyc_approval',
      languageCode: 'en',
      bodyParameters: ['Asha', 'Blue Bus', 'company documents'],
      quickReplyPayloads: [buttonPayload(token, 'approve'), buttonPayload(token, 'reject')],
      urlButtonParameter: `reviews/${'a'.repeat(24)}`,
      urlButtonIndex: 2,
    });
    // The same event again does not send twice
    expect(await service.sendKyc(who, kyc())).toBe(true);
    expect(sent).toHaveLength(1);
  });

  it('sends only View Details for KYC once the view template is approved', async () => {
    const { service, sent } = sender({
      approvedTemplateKeys: ['abra_kyc_approval', 'abra_kyc_review'],
      templateLanguages: { abra_kyc_review: 'en' },
      // No buttons to check, so the app secret is not needed
      appSecret: undefined,
    });
    expect(await service.sendKyc(who, kyc())).toBe(true);
    expect(sent[0]).toMatchObject({
      templateName: 'abra_kyc_review',
      languageCode: 'en',
      bodyParameters: ['Asha', 'Blue Bus', 'company documents'],
      urlButtonParameter: `reviews/${'a'.repeat(24)}`,
      urlButtonIndex: 0,
    });
    expect(sent[0]!.quickReplyPayloads).toBeUndefined();
    // The same event again does not send twice
    expect(await service.sendKyc(who, kyc())).toBe(true);
    expect(sent).toHaveLength(1);
  });

  it.each([
    ['only View Details once its view template is approved', ['abra_bank_review'], 'abra_bank_review', 0],
    ['Approve and Reject until then', ['abra_kyc_review'], 'abra_bank_approval', 2],
  ])('sends the bank message with %s', async (_what, ticked, templateName, buttons) => {
    const { service, sent } = sender({ approvedTemplateKeys: ['abra_bank_approval', ...ticked] });
    const ok = await service.sendBank(who, {
      eventId: 'e3',
      operatorId: 'c'.repeat(24),
      version: 'v1',
      approverName: 'Asha',
      company: 'Blue Bus',
      holderName: 'Test Holder',
      accountLast4: '0000',
    });
    expect(ok).toBe(true);
    expect(sent[0]).toMatchObject({
      templateName,
      bodyParameters: ['Asha', 'Blue Bus', 'Test Holder', '0000'],
      urlButtonParameter: `operators/${'c'.repeat(24)}?tab=payout`,
      urlButtonIndex: buttons,
    });
    expect(sent[0]!.quickReplyPayloads ?? []).toHaveLength(buttons);
  });

  it('sends SOS with one Acknowledge button and no empty values', async () => {
    const { service, sent } = sender();
    await service.sendSos(who, {
      eventId: 'e2',
      sosId: 'b'.repeat(24),
      alertNumber: 'SOS-1',
      raisedBy: 'Ravi',
      bus: '',
      route: undefined,
      location: 'not available',
    });
    expect(sent[0]!.quickReplyPayloads).toHaveLength(1);
    expect(sent[0]!.urlButtonIndex).toBe(1);
    expect(sent[0]!.languageCode).toBe('en_US');
    expect(sent[0]!.bodyParameters).toEqual([
      'SOS-1',
      'Ravi',
      'not available',
      'not available',
      'not available',
    ]);
  });

  it('sends only View Details for SOS once the view template is approved', async () => {
    const { service, sent } = sender({
      approvedTemplateKeys: ['abra_sos_alert', 'abra_sos_review'],
      templateLanguages: { abra_sos_review: 'en' },
      appSecret: undefined,
    });
    const ok = await service.sendSos(who, {
      eventId: 'e4',
      sosId: 'b'.repeat(24),
      alertNumber: 'SOS-1',
      raisedBy: 'Ravi',
      bus: 'TS09AB1234',
      route: 'Hyderabad to Bengaluru',
      location: undefined,
    });
    expect(ok).toBe(true);
    expect(sent[0]).toMatchObject({
      templateName: 'abra_sos_review',
      languageCode: 'en',
      bodyParameters: ['SOS-1', 'Ravi', 'TS09AB1234', 'Hyderabad to Bengaluru', 'not available'],
      urlButtonParameter: 'sos/SOS-1',
      urlButtonIndex: 0,
    });
    expect(sent[0]!.quickReplyPayloads).toBeUndefined();
  });

  it.each([
    ['WhatsApp is off', { enabled: false }],
    ['there is no app secret', { appSecret: undefined }],
    ['the template is not approved', { approvedTemplateKeys: [] }],
  ])('says it did not send when %s', async (_why, settings) => {
    const { service, sent } = sender(settings);
    expect(await service.sendKyc(who, kyc())).toBe(false);
    expect(sent).toHaveLength(0);
  });

  it('says it did not send when WhatsApp refuses, and keeps no row', async () => {
    const { service, approvals } = sender({}, true);
    expect(await service.sendKyc(who, kyc())).toBe(false);
    expect(approvals.rows).toHaveLength(0);
  });

  it('puts the buttons in template order for Meta', async () => {
    let body: any;
    const provider = new MetaCloudWhatsAppProvider(
      { accessToken: 't', phoneNumberId: '1', apiVersion: 'v1' },
      (async (_url: unknown, init: { body: string }) => {
        body = JSON.parse(init.body);
        return { ok: true, json: () => Promise.resolve({ messages: [{ id: 'm' }] }) };
      }) as any,
    );
    await provider.sendTemplate({
      to: PHONE,
      templateName: 'abra_kyc_approval',
      languageCode: 'en',
      bodyParameters: ['a'],
      quickReplyPayloads: ['yes', 'no'],
      urlButtonParameter: 'reviews/1',
      urlButtonIndex: 2,
      purpose: 'NOTIFICATION',
    });
    expect(
      body.template.components.slice(1).map((c: any) => [c.sub_type, c.index]),
    ).toEqual([
      ['quick_reply', '0'],
      ['quick_reply', '1'],
      ['url', '2'],
    ]);
  });
});

function actions(
  kind: ApprovalKind,
  options: { user?: Row; chosen?: boolean; permitted?: boolean; record?: Row; fail?: Error } = {},
) {
  const userId = new Types.ObjectId();
  const user = {
    _id: userId,
    name: 'Asha',
    status: 'ACTIVE',
    userType: 'STAFF',
    phone: PHONE,
    permissionVersion: 1,
    roleIds: [],
    dataScope: { type: 'ALL', operatorIds: [] },
    ...options.user,
  };
  const addedAt = new Date('2026-01-02T00:00:00Z');
  const record =
    options.record ??
    (kind === 'KYC'
      ? { status: 'PENDING', submittedAt: addedAt }
      : kind === 'BANK'
        ? { bank: { status: 'PENDING', addedAt } }
        : { status: 'TRIGGERED', alertNumber: 'SOS-1' });
  const approvals = fakeApprovals();
  const token = 'c'.repeat(32);
  approvals.rows.push({
    _id: new Types.ObjectId(),
    token,
    kind,
    targetId: 'd'.repeat(24),
    version: kind === 'SOS' ? '' : addedAt.toISOString(),
    userId,
    phone: PHONE,
  });
  const done: unknown[][] = [];
  const replies: string[] = [];
  const work =
    (name: string) =>
    (_actor: unknown, ...args: unknown[]) => {
      if (options.fail) return Promise.reject(options.fail);
      done.push([name, ...args.slice(0, -1)]);
      return Promise.resolve();
    };
  const service = new ApprovalActionsService(
    approvals as any,
    {
      model: () => ({
        findById: () => ({ lean: () => ({ exec: () => Promise.resolve(record) }) }),
      }),
    } as any,
    { findById: () => Promise.resolve(user) } as any,
    {
      forUser: () =>
        Promise.resolve({ hasWildcard: options.permitted ?? true, permissions: new Set() }),
    } as any,
    { chosen: () => Promise.resolve((options.chosen ?? true) ? [{ _id: userId }] : []) } as any,
    { approveAll: work('approveAll'), rejectAll: work('rejectAll') } as any,
    { verifyBank: work('verifyBank') } as any,
    {
      acknowledgeSos: (id: string) => {
        done.push(['acknowledgeSos', id]);
        return Promise.resolve();
      },
    } as any,
    {
      send: (input: { body: string }) => {
        replies.push(input.body);
        return Promise.resolve();
      },
    } as any,
  );
  let n = 0;
  const tap = (action: 'approve' | 'reject' | 'ack', phone = PHONE, now = new Date()) =>
    service.handle(
      { id: `m${++n}`, type: 'button', buttonPayload: buttonPayload(token, action) },
      phone,
      CLIENT,
      now,
    );
  const type = (text: string, now = new Date()) =>
    service.handle({ id: `m${++n}`, type: 'text', text }, PHONE, CLIENT, now);
  return { service, tap, type, done, replies };
}

describe('a tap on a button', () => {
  it('approves the KYC file and thanks', async () => {
    const { tap, done, replies } = actions('KYC');
    expect(await tap('approve')).toBe('ANSWERED');
    expect(done).toEqual([['approveAll', 'd'.repeat(24)]]);
    expect(replies[0]).toContain('Thank you');
  });

  it('verifies the bank account as checked', async () => {
    const { tap, done } = actions('BANK');
    await tap('approve');
    expect(done[0]).toEqual([
      'verifyBank',
      'd'.repeat(24),
      { outcome: 'VERIFIED', note: 'Approved on WhatsApp', proofChecked: true },
    ]);
  });

  it('acknowledges an SOS', async () => {
    const { tap, done } = actions('SOS');
    await tap('ack');
    expect(done).toEqual([['acknowledgeSos', 'd'.repeat(24)]]);
  });

  it('does nothing and says nothing from another number', async () => {
    const { tap, done, replies } = actions('KYC');
    expect(await tap('approve', '+919800000002')).toBe('IGNORED');
    expect(done).toEqual([]);
    expect(replies).toEqual([]);
  });

  it.each([
    ['is no longer active', { user: { status: 'DISABLED' } }],
    ['is no longer chosen', { chosen: false }],
    ['lost the permission', { permitted: false }],
    ['has another number now', { user: { phone: '+919800000009' } }],
  ])('refuses a person who %s', async (_why, options) => {
    const { tap, done, replies } = actions('KYC', options);
    await tap('approve');
    expect(done).toEqual([]);
    expect(replies[0]).toContain('no longer act');
  });

  it.each([
    ['KYC', { status: 'APPROVED' }, 'Already approved'],
    ['KYC', { status: 'PENDING', submittedAt: new Date() }, 'sent again'],
    ['BANK', { bank: { status: 'VERIFIED', addedAt: new Date('2026-01-02') } }, 'already verified'],
    ['SOS', { status: 'ESCALATED', acknowledgedAt: new Date(), alertNumber: 'S' }, 'already ack'],
  ] as const)('answers a late %s tap with the status (%#)', async (kind, record, words) => {
    const { tap, done, replies } = actions(kind, { record });
    await tap(kind === 'SOS' ? 'ack' : 'approve');
    expect(done).toEqual([]);
    expect(replies[0]).toContain(words);
  });

  it('replies with the rule that refused it', async () => {
    const fail = new ApiException('INVALID_STATE_TRANSITION', 'Approve the company first.');
    const { tap, replies } = actions('KYC', { fail });
    await tap('approve');
    expect(replies[0]).toBe('Not done: Approve the company first. Please open View Details.');
  });
});

describe('rejecting', () => {
  it('asks for the reason, then sends everything back with it, once', async () => {
    const { tap, type, done } = actions('KYC');
    await tap('reject');
    expect(done).toEqual([]);
    expect(await type('Photo is   blurred')).toBe('ANSWERED');
    expect(done).toEqual([['rejectAll', 'd'.repeat(24), 'Photo is blurred']]);
    // The next message is an ordinary chat again
    expect(await type('hello')).toBeUndefined();
  });

  it('marks the bank account failed with the reason', async () => {
    const { tap, type, done } = actions('BANK');
    await tap('reject');
    await type('Name differs');
    expect(done[0]![2]).toEqual({ outcome: 'FAILED', note: 'Name differs' });
  });

  it('can be cancelled, and asks again for a very short reason', async () => {
    const { tap, type, done, replies } = actions('KYC');
    await tap('reject');
    await type('no');
    expect(replies.at(-1)).toContain('longer reason');
    await type('cancel');
    expect(replies.at(-1)).toContain('Cancelled');
    expect(done).toEqual([]);
  });

  it('does not take a message as the reason after the time is over', async () => {
    const { tap, type, done } = actions('KYC');
    await tap('reject', PHONE, new Date(Date.now() - REASON_WINDOW_MS - 1000));
    expect(await type('Where is my ticket?')).toBeUndefined();
    expect(done).toEqual([]);
  });
});

describe('ordinary messages', () => {
  it('are left to the assistant', async () => {
    const { service, type } = actions('KYC');
    expect(await type('Hi')).toBeUndefined();
    expect(
      await service.handle({ id: 'x', type: 'button', buttonPayload: 'Yes' }, PHONE, CLIENT),
    ).toBeUndefined();
    expect(parseButtonPayload('abra_appr:nope:approve')).toBeUndefined();
  });
});

describe('approving the whole file', () => {
  const review = (documents: Row[], operatorStatus = 'ACTIVE', subjectType = 'OPERATOR') => {
    const service = new SubmissionReviewService(
      {
        getById: () =>
          Promise.resolve({
            status: 'PENDING',
            subjectType,
            operatorId: new Types.ObjectId(),
            documents,
          }),
      } as any,
      {} as any,
      { activeFor: () => Promise.resolve([]) } as any,
      { getById: () => Promise.resolve({ status: operatorStatus }) } as any,
      {} as any,
      {} as any,
      {} as any,
      {} as any,
      {} as any,
    );
    const calls: string[] = [];
    service.reviewDocument = ((_a: unknown, _i: unknown, _d: unknown, input: Row) => {
      calls.push(input.decision);
      return Promise.resolve();
    }) as any;
    service.approve = (() => {
      calls.push('approve');
      return Promise.resolve();
    }) as any;
    service.reject = (() => {
      calls.push('reject');
      return Promise.resolve();
    }) as any;
    return { service, calls };
  };
  const document = (status: string, extra: Row = {}) => ({
    documentTypeId: new Types.ObjectId(),
    documentTypeName: 'PAN',
    status,
    ...extra,
  });

  it('accepts the waiting documents, then approves', async () => {
    const { service, calls } = review([document('PENDING'), document('APPROVED')]);
    await service.approveAll({} as any, 'id', CLIENT);
    expect(calls).toEqual(['APPROVED', 'approve']);
  });

  it.each([
    ['a document was rejected', [document('REJECTED')], 'ACTIVE', 'OPERATOR'],
    [
      'a document expired',
      [document('PENDING', { expiryDate: new Date('2000-01-01') })],
      'ACTIVE',
      'OPERATOR',
    ],
    ['the company of a bus is not approved', [document('PENDING')], 'PENDING', 'BUS'],
  ])('changes nothing when %s', async (_why, documents, operator, subject) => {
    const { service, calls } = review(documents, operator, subject);
    await expect(service.approveAll({} as any, 'id', CLIENT)).rejects.toThrow();
    expect(calls).toEqual([]);
  });

  it('sends every document back', async () => {
    const { service, calls } = review([document('PENDING'), document('APPROVED')]);
    await service.rejectAll({} as any, 'id', 'Blurred', CLIENT);
    expect(calls).toEqual(['REJECTED', 'REJECTED', 'reject']);
  });
});
