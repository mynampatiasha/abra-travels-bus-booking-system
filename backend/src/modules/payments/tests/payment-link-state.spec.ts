import { afterEach, describe, expect, it, jest } from '@jest/globals';
import { RazorpayPaymentGateway } from '../payment_gateway';

const answer = (body: unknown) =>
  jest.spyOn(globalThis, 'fetch').mockResolvedValue(new Response(JSON.stringify(body), { status: 200 }));

describe('asking Razorpay about a shared link', () => {
  const gateway = new RazorpayPaymentGateway('rzp_test_abcdef12', 'secret_value_1234');
  afterEach(() => {
    jest.restoreAllMocks();
  });

  it('reports a fully paid link with its payment', async () => {
    answer({ status: 'paid', amount_paid: 100, payments: [{ payment_id: 'pay_1', status: 'captured' }] });
    await expect(gateway.fetchPaymentLink('plink_1')).resolves.toEqual({
      paid: { gatewayPaymentId: 'pay_1', amountPaise: 100 },
    });
  });

  it('reports nothing while the link is not paid', async () => {
    answer({ status: 'created', amount_paid: 0, payments: null });
    await expect(gateway.fetchPaymentLink('plink_1')).resolves.toEqual({});
  });

  it('closes a link with the cancel call', async () => {
    const sent = answer({});
    await gateway.cancelPaymentLink('plink_1');
    expect(sent).toHaveBeenCalledWith(
      'https://api.razorpay.com/v1/payment_links/plink_1/cancel',
      expect.objectContaining({ method: 'POST' }),
    );
  });
});
