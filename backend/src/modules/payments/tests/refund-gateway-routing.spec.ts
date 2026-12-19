import { Types } from 'mongoose';
import { type AppConfigService } from '../../../config/app-config.service';
import { type IntegrationSettingsStore } from '../../system-settings/integrations_admin_manage.service';
import { RefundsAdminService } from '../../refunds/refunds_admin_manage.service';
import {
  DevelopmentPaymentGateway,
  PaymentGatewayProvider,
  RazorpayPaymentGateway,
  RefundGatewayUnavailable,
} from '../payment_gateway';
import { PaymentsCustomerService } from '../payments_customer.service';

/*
 * A refund goes back through the gateway that took the payment (its recorded `gateway`), never
 * through the server's current PAYMENT_GATEWAY. No real gateway is called here: Razorpay's
 * createRefund and fetch are replaced by spies.
 */

const RAZORPAY_KEYS = { keyId: 'rzp_test_abcdef12', keySecret: 'secret-secret-1', webhookSecret: 'hook-secret-1' };

function gatewaysFor(server: 'razorpay' | 'development', enabled = true): PaymentGatewayProvider {
  const config = {
    get: (key: string) => (key === 'PAYMENT_GATEWAY' ? server : 'a-development-secret-of-some-length'),
  } as unknown as AppConfigService;
  const store = {
    effective: () => Promise.resolve({ enabled, values: RAZORPAY_KEYS, sources: {} }),
  } as unknown as IntegrationSettingsStore;
  return new PaymentGatewayProvider(config, store);
}

function paidPayment(gateway: string) {
  return {
    _id: new Types.ObjectId(),
    bookingId: new Types.ObjectId(),
    customerId: new Types.ObjectId(),
    gateway,
    gatewayOrderId: 'order_1',
    keyId: 'k',
    gatewayPaymentId: 'pay_ABC123',
    amountPaise: 88_000,
    currency: 'INR',
    status: 'SUCCESS',
    refunds: [],
    refundedPaise: 0,
  };
}

function paymentsService(payment: ReturnType<typeof paidPayment>, gateways: PaymentGatewayProvider) {
  const model = {
    findById: () => ({ lean: () => ({ exec: () => Promise.resolve(payment) }) }),
    updateOne: jest.fn().mockResolvedValue({ modifiedCount: 1 }),
  };
  const service = new PaymentsCustomerService(
    {} as never,
    model as never,
    {} as never,
    {} as never,
    gateways,
    {} as never,
    {} as never,
    {} as never,
  );
  return { service, model };
}

describe('Refunds go through the gateway that took the payment', () => {
  let razorpayRefund: jest.SpyInstance;
  let developmentRefund: jest.SpyInstance;
  let fetchSpy: jest.SpyInstance;

  beforeEach(() => {
    razorpayRefund = jest
      .spyOn(RazorpayPaymentGateway.prototype, 'createRefund')
      .mockResolvedValue({ gatewayRefundId: 'rfnd_test_1', status: 'PENDING' });
    developmentRefund = jest.spyOn(DevelopmentPaymentGateway.prototype, 'createRefund');
    fetchSpy = jest.spyOn(globalThis, 'fetch').mockRejectedValue(new Error('no network in unit tests'));
  });

  afterEach(() => jest.restoreAllMocks());

  it('a development payment never reaches Razorpay, even on a server set to Razorpay', async () => {
    const { service, model } = paymentsService(paidPayment('development'), gatewaysFor('razorpay'));
    await service.refund(new Types.ObjectId(), 88_000, 'refund:abc');
    expect(razorpayRefund).not.toHaveBeenCalled();
    expect(fetchSpy).not.toHaveBeenCalled();
    expect(developmentRefund).toHaveBeenCalledTimes(1);
    const pushed = model.updateOne.mock.calls[0][1].$push.refunds;
    expect(pushed.gatewayRefundId).toMatch(/^dev_refund_/);
    expect(pushed.status).toBe('COMPLETED');
  });

  it('a Razorpay payment is refunded through Razorpay', async () => {
    const { service, model } = paymentsService(paidPayment('razorpay'), gatewaysFor('razorpay'));
    await service.refund(new Types.ObjectId(), 88_000, 'refund:abc');
    expect(razorpayRefund).toHaveBeenCalledTimes(1);
    expect(razorpayRefund.mock.calls[0][0]).toMatchObject({ gatewayPaymentId: 'pay_ABC123', amountPaise: 88_000 });
    expect(developmentRefund).not.toHaveBeenCalled();
    expect(model.updateOne.mock.calls[0][1].$push.refunds.gatewayRefundId).toBe('rfnd_test_1');
  });

  it('a Razorpay payment on a development server calls nothing (never a fake refund for real money)', async () => {
    const { service, model } = paymentsService(paidPayment('razorpay'), gatewaysFor('development'));
    const sent = service.refund(new Types.ObjectId(), 88_000, 'refund:abc');
    await expect(sent).rejects.toBeInstanceOf(RefundGatewayUnavailable);
    await expect(sent).rejects.toThrow(/Razorpay/);
    expect(razorpayRefund).not.toHaveBeenCalled();
    expect(developmentRefund).not.toHaveBeenCalled();
    expect(model.updateOne).not.toHaveBeenCalled();
  });

  it('a Razorpay payment with the Razorpay card switched off calls nothing', async () => {
    const { service } = paymentsService(paidPayment('razorpay'), gatewaysFor('razorpay', false));
    await expect(service.refund(new Types.ObjectId(), 88_000, 'refund:abc')).rejects.toBeInstanceOf(
      RefundGatewayUnavailable,
    );
    expect(razorpayRefund).not.toHaveBeenCalled();
    expect(fetchSpy).not.toHaveBeenCalled();
  });

  it('an unknown gateway calls nothing and gives a readable reason', async () => {
    for (const server of ['razorpay', 'development'] as const) {
      const { service, model } = paymentsService(paidPayment('paypal'), gatewaysFor(server));
      const sent = service.refund(new Types.ObjectId(), 88_000, 'refund:abc');
      await expect(sent).rejects.toBeInstanceOf(RefundGatewayUnavailable);
      await expect(sent).rejects.toThrow(/unknown gateway \("paypal"\).*mark it paid/);
      expect(model.updateOne).not.toHaveBeenCalled();
    }
    expect(razorpayRefund).not.toHaveBeenCalled();
    expect(developmentRefund).not.toHaveBeenCalled();
    expect(fetchSpy).not.toHaveBeenCalled();
  });
});

describe('Refund worker when the gateway is not available', () => {
  it('keeps the refund waiting with the reason, counts no try and does not fail it', async () => {
    const now = new Date('2026-12-09T10:00:00Z');
    const refund = {
      _id: new Types.ObjectId(),
      bookingId: new Types.ObjectId(),
      paymentId: new Types.ObjectId(),
      amountPaise: 88_000,
      status: 'PROCESSING',
      attempts: 0,
      nextAttemptAt: now,
    };
    const refunds = {
      find: () => ({ limit: () => ({ lean: () => ({ exec: () => Promise.resolve([refund]) }) }) }),
      updateOne: jest.fn().mockResolvedValue({ modifiedCount: 1 }),
    };
    const payments = {
      refund: jest.fn().mockRejectedValue(new RefundGatewayUnavailable('This payment was taken by an unknown gateway.')),
    };
    const transactions = { run: jest.fn() };
    const core = { recordRefundEvent: jest.fn(), settleBooking: jest.fn() };
    const service = new RefundsAdminService(
      {} as never,
      refunds as never,
      {} as never,
      core as never,
      payments as never,
      {} as never,
      transactions as never,
      {} as never,
    );
    jest.spyOn((service as unknown as { logger: { warn: () => void } }).logger, 'warn').mockImplementation(() => undefined);

    expect(await service.sendDue(now)).toEqual({ sent: 0, failed: 0 });

    // First update: the claim. Second: the reason for the admin, checked again later
    expect(refunds.updateOne).toHaveBeenCalledTimes(2);
    const set = refunds.updateOne.mock.calls[1][1].$set;
    expect(set.lastError).toBe('This payment was taken by an unknown gateway.');
    expect(set.nextAttemptAt.getTime()).toBeGreaterThan(now.getTime());
    expect(set).not.toHaveProperty('status');
    expect(set).not.toHaveProperty('attempts');
    expect(transactions.run).not.toHaveBeenCalled();
    expect(core.recordRefundEvent).not.toHaveBeenCalled();
  });
});
