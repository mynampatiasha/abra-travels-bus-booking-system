import { MessageSenderService } from '../messages_admin_manage.service';

/* WhatsApp's delivery report: which rows it may change, and what a failure records. */

function build(found: boolean) {
  const calls: Array<{ filter: Record<string, unknown>; update: { $set: object } }> = [];
  const model = {
    findOneAndUpdate: (filter: Record<string, unknown>, update: { $set: object }) => {
      calls.push({ filter, update });
      const value = found ? { _id: { toHexString: () => 'id' } } : null;
      return { lean: () => ({ exec: () => Promise.resolve(value) }) };
    },
  };
  const none = {} as never;
  const sender = new MessageSenderService(model as never, none, none, none, none);
  return { sender, calls };
}

describe('WhatsApp delivery reports', () => {
  it('marks a failed delivery FAILED with Meta’s error code', async () => {
    const { sender, calls } = build(true);
    await expect(
      sender.applyDeliveryReport({
        providerMessageId: 'wamid.1',
        status: 'FAILED',
        errorCode: 131042,
      }),
    ).resolves.toBe(true);
    expect(calls[0]!.update.$set).toEqual({
      deliveryStatus: 'FAILED',
      status: 'FAILED',
      detail: 'WhatsApp could not deliver it (error 131042).',
    });
    expect(calls[0]!.filter.deliveryStatus).toEqual({ $in: [null, 'SENT'] });
  });

  it('records delivered without touching the message status, and never goes back from read', async () => {
    const { sender, calls } = build(true);
    await sender.applyDeliveryReport({ providerMessageId: 'wamid.2', status: 'DELIVERED' });
    expect(calls[0]!.update.$set).toEqual({ deliveryStatus: 'DELIVERED' });
    expect(calls[0]!.filter.deliveryStatus).toEqual({ $in: [null, 'SENT'] });
  });

  it('does nothing for a message that is not ours', async () => {
    const { sender } = build(false);
    await expect(
      sender.applyDeliveryReport({ providerMessageId: 'wamid.other', status: 'READ' }),
    ).resolves.toBe(false);
  });
});
