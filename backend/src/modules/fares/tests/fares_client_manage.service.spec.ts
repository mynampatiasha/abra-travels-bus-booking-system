import { Types } from 'mongoose';
import { calculateCustomerPays, FaresClientManageService } from '../fares_client_manage.service';

describe('FaresClientManageService pricing', () => {
  it('computes customer pays with real 10% commission, 18% GST and Rs 10 fee in integer paise', () => {
    const res = calculateCustomerPays(80000, {
      commissionMode: 'PERCENT',
      commissionValue: 1000, // 10%
      gstPct: 18,
      convenienceFeePaise: 1000, // Rs 10
    });
    expect(res).toEqual({
      fare: 80000,
      cm: 8000, // Rs 80
      gst: 15840, // 18% of (80000 + 8000) = Rs 158.40
      fee: 1000, // Rs 10
      total: 104840, // Rs 1,048.40
    });
  });

  it('supports flat per-seat commission and zero commission', () => {
    const flat = calculateCustomerPays(80000, {
      commissionMode: 'FLAT',
      commissionValue: 6000, // Rs 60 per seat
      gstPct: 5,
      convenienceFeePaise: 4900,
    });
    expect(flat).toEqual({
      fare: 80000,
      cm: 6000,
      gst: 4300, // 5% of 86000
      fee: 4900,
      total: 95200,
    });

    const zero = calculateCustomerPays(10000, {
      commissionMode: 'PERCENT',
      commissionValue: 0,
      gstPct: 0,
      convenienceFeePaise: 0,
    });
    expect(zero).toEqual({ fare: 10000, cm: 0, gst: 0, fee: 0, total: 10000 });
  });

  it('pricing() returns the real CommissionService rule and payout settings', async () => {
    const operatorId = new Types.ObjectId().toHexString();
    const routeId = new Types.ObjectId().toHexString();
    const seatRate = jest.fn().mockResolvedValue({
      ruleId: 'CR-2',
      version: 1,
      mode: 'PERCENT',
      value: 1000,
    });
    const feeRates = jest.fn().mockResolvedValue({ gstPct: 18, convenienceFeePaise: 1000 });
    const connection = {
      collection: jest.fn(() => ({
        find: jest.fn(() => ({
          toArray: jest.fn().mockResolvedValue([{ name: 'AC Seater', key: 'AC_SEATER' }]),
        })),
      })),
    };
    const service = new FaresClientManageService(
      {} as never,
      connection as never,
      {} as never,
      { seatRate, feeRates } as never,
    );

    const rates = await service.pricing({ operatorId } as never, {
      routeId,
      seatType: 'AC Seater',
    });

    expect(seatRate).toHaveBeenCalledWith({
      operatorId,
      routeId,
      busTypeKey: 'AC_SEATER',
    });
    expect(rates).toEqual({
      commissionMode: 'PERCENT',
      commissionValue: 1000,
      commissionLabel: '10%',
      gstPct: 18,
      convenienceFeePaise: 1000,
    });
  });

  it('pricing() falls back to DEFAULT_FEE_RATES and zero commission when nothing is saved', async () => {
    const service = new FaresClientManageService(
      {} as never,
      { collection: jest.fn() } as never,
      {} as never,
      {
        seatRate: jest.fn().mockResolvedValue(undefined),
        feeRates: jest.fn().mockResolvedValue(undefined),
      } as never,
    );

    const rates = await service.pricing({ operatorId: new Types.ObjectId().toHexString() } as never, {});
    expect(rates).toEqual({
      commissionMode: 'PERCENT',
      commissionValue: 0,
      commissionLabel: null,
      gstPct: 5,
      convenienceFeePaise: 4900,
    });
  });
});
