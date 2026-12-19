import { PHONE_NUMBER_ID, setup, sign } from './whatsapp-unit.fixture';

/* Meta's delivery reports arrive on the same signed webhook as people's messages. */

const reports = (statuses: object[], phoneNumberId = PHONE_NUMBER_ID) =>
  JSON.stringify({
    object: 'whatsapp_business_account',
    entry: [
      {
        changes: [
          { field: 'messages', value: { metadata: { phone_number_id: phoneNumberId }, statuses } },
        ],
      },
    ],
  });

function world() {
  const made = setup();
  const applied: unknown[] = [];
  const messages = (made.service as unknown as { messages: Record<string, unknown> }).messages;
  messages.applyDeliveryReport = (report: unknown) => {
    applied.push(report);
    return Promise.resolve(true);
  };
  return { ...made, applied };
}

describe('WhatsApp delivery reports on the webhook', () => {
  it('passes each report on, with the error code of a failure', async () => {
    const { postSigned, applied } = world();
    const body = reports([
      { id: 'wamid.a', status: 'delivered' },
      { id: 'wamid.b', status: 'failed', errors: [{ code: 131026 }] },
      { id: 'wamid.c', status: 'something-new' },
      { status: 'read' },
    ]);
    await postSigned(body, sign(body));
    expect(applied).toEqual([
      { providerMessageId: 'wamid.a', status: 'DELIVERED', errorCode: undefined },
      { providerMessageId: 'wamid.b', status: 'FAILED', errorCode: 131026 },
    ]);
  });

  it('refuses an unsigned report and ignores another number’s', async () => {
    const { postSigned, applied } = world();
    const body = reports([{ id: 'wamid.a', status: 'delivered' }]);
    await expect(postSigned(body, undefined)).rejects.toMatchObject({ code: 'UNAUTHENTICATED' });
    const other = reports([{ id: 'wamid.a', status: 'delivered' }], '999999999999');
    await postSigned(other, sign(other));
    expect(applied).toEqual([]);
  });
});
