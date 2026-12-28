import { Types } from 'mongoose';
import { CORE_EVENT_RULES } from '../../notifications/event_router_core';
import { EventRouter } from '../../notifications/event_router_core.service';
import { payload, setup, textMessage } from '../../whatsapp/tests/whatsapp-unit.fixture';

// Everything here is faked: no database, and no WhatsApp message is ever sent.

describe('SOS levels on WhatsApp', () => {
  const run = async (buttonsGo: boolean) => {
    const userId = new Types.ObjectId();
    const delivered: Array<Set<string>> = [];
    const asked: Array<Record<string, unknown>> = [];
    const router = new EventRouter(
      { register: () => undefined } as any,
      {
        deliver: (_to: unknown, _content: unknown, options: { covered: Set<string> }) => {
          delivered.push(options.covered);
          return Promise.resolve(true);
        },
      } as any,
      {} as any,
      {} as any,
      {} as any,
      {
        findContacts: () => Promise.resolve([{ _id: userId, phone: '+919800000001' }]),
      } as any,
      {} as any,
      undefined,
      {
        sendSos: (_person: unknown, input: Record<string, unknown>) => {
          asked.push(input);
          return Promise.resolve(buttonsGo);
        },
      } as any,
    );
    router.addRules(CORE_EVENT_RULES.filter((rule) => rule.event === 'sos.level-alert'));
    await router.handle({
      eventId: 'e1',
      type: 'sos.level-alert',
      occurredAt: new Date().toISOString(),
      aggregateType: 'sos',
      aggregateId: 'x',
      payload: {
        sosId: 'a'.repeat(24),
        sosStaffIds: [userId.toHexString()],
        raisedBy: 'DRIVER',
        raisedByName: 'Ravi',
        alertNumber: 'SOS-1',
        level: 2,
        minutes: 2,
      },
    });
    return { delivered, asked };
  };

  it('sends the Acknowledge message in place of the plain WhatsApp notice', async () => {
    const { delivered, asked } = await run(true);
    expect(asked[0]).toMatchObject({ alertNumber: 'SOS-1', raisedBy: 'Driver Ravi' });
    expect(delivered[0]!.has('WHATSAPP')).toBe(true);
  });

  it('keeps the plain notice when the buttons could not be sent', async () => {
    const { delivered } = await run(false);
    expect(delivered[0]!.has('WHATSAPP')).toBe(false);
  });
});

describe('SOS: nobody waits for somebody else', () => {
  const slow = new Types.ObjectId();
  const next = new Types.ObjectId();
  const world = (deliver: (id: string) => Promise<boolean>) => {
    const asked: string[] = [];
    const router = new EventRouter(
      { register: () => undefined } as any,
      { deliver: (to: { userId: Types.ObjectId }) => deliver(to.userId.toHexString()) } as any,
      {} as any,
      {} as any,
      {} as any,
      {
        findContacts: (ids: Types.ObjectId[]) =>
          Promise.resolve(ids.map((id) => ({ _id: id, phone: '+919800000001' }))),
      } as any,
      {} as any,
      undefined,
      {
        sendSos: (person: { userId: Types.ObjectId }) => {
          asked.push(person.userId.toHexString());
          return Promise.resolve(true);
        },
      } as any,
    );
    router.addRules(CORE_EVENT_RULES.filter((rule) => rule.event === 'sos.level-alert'));
    const done = router.handle({
      eventId: 'e2',
      type: 'sos.level-alert',
      occurredAt: new Date().toISOString(),
      aggregateType: 'sos',
      aggregateId: 'x',
      payload: { sosId: 'a'.repeat(24), sosStaffIds: [slow.toHexString(), next.toHexString()] },
    });
    return { asked, done };
  };

  it('sends the second WhatsApp while the first person is still being told', async () => {
    let release: (ok: boolean) => void = () => undefined;
    const { asked, done } = world((id) =>
      id === slow.toHexString() ? new Promise<boolean>((resolve) => (release = resolve)) : Promise.resolve(true),
    );
    await new Promise((resolve) => setTimeout(resolve, 20));
    expect(asked).toEqual([slow.toHexString(), next.toHexString()]);
    release(true);
    await done;
  });

  it('still tells the second person, and asks for a retry, when the first one fails', async () => {
    const told: string[] = [];
    const { done } = world((id) => {
      told.push(id);
      return id === slow.toHexString() ? Promise.reject(new Error('mail server')) : Promise.resolve(true);
    });
    await expect(done).rejects.toThrow('1 delivery(ies) failed');
    expect(told).toContain(next.toHexString());
  });
});

describe('the webhook', () => {
  const tap = (id: string) => ({
    from: '919812345678',
    id,
    timestamp: String(Math.floor(Date.now() / 1000)),
    type: 'button',
    button: { payload: 'abra_appr:x:approve', text: 'Approve' },
  });

  it('gives an approval tap to the approvals and not to the assistant', async () => {
    const world = setup();
    const seen: unknown[] = [];
    (world.service as any).approvals = {
      handle: (message: unknown) => {
        seen.push(message);
        return Promise.resolve('ANSWERED');
      },
    };
    const result = await world.post(payload([tap('wamid.tap1')]));
    expect(result.outcomes).toEqual(['ANSWERED']);
    expect(seen[0]).toMatchObject({ type: 'button', buttonPayload: 'abra_appr:x:approve' });
    expect(world.chats).toHaveLength(0);
  });

  it('lets an ordinary chat reach the assistant', async () => {
    const world = setup();
    (world.service as any).approvals = { handle: () => Promise.resolve(undefined) };
    await world.post(payload([textMessage('Hello')]));
    expect(world.chats).toHaveLength(1);
  });

  it('refuses a tap when there is no app secret to check it with', async () => {
    const world = setup({ appSecret: undefined });
    let called = false;
    (world.service as any).approvals = {
      handle: () => {
        called = true;
        return Promise.resolve('ANSWERED');
      },
    };
    await expect(world.post(payload([tap('wamid.tap2')]))).rejects.toThrow();
    expect(called).toBe(false);
  });
});
