import { Types } from 'mongoose';
import { operatorFareOf } from '../booking_buckets';
import { bookingMoneyOf, resolvePeriod, seatTypeOf, startOfDay } from '../dashboard_rows';

describe('operator dashboard rows (pure helpers)', () => {
  // 18 Dec 2026, 06:30 UTC = 12:00 India time
  const now = new Date('2026-12-18T06:30:00.000Z');

  describe('money of one booking, split like the Earnings page', () => {
    // ST-6002: one booking (ABRLWASZWS), 2 seats, gross Rs 1,760, commission Rs 160, net Rs 1,600
    const st6002 = { baseFarePaise: 176_000, discountPaise: 0, commissionPaise: 16_000 };

    it('ST-6002: gross 1,760 = your fare 1,600 + commission 160 + refunds you bore 0', () => {
      const m = bookingMoneyOf(st6002, 'PLATFORM', 0);
      expect(m).toEqual({ grossPaise: 176_000, commissionPaise: 16_000, refundBorePaise: 0, yourFarePaise: 160_000 });
    });

    it('a refund Abra paid (seat 2, RF-M8FKW3C) is not charged: the operator fare stays 1,600', () => {
      // Abra-borne refunds never reach operatorRefundFareByBooking (bearer OPERATOR only), so the input is 0
      expect(bookingMoneyOf(st6002, 'PLATFORM', 0).yourFarePaise).toBe(160_000);
    });

    it('a refund the operator bore is taken from the gross and gives back its commission share', () => {
      const m = bookingMoneyOf(st6002, 'PLATFORM', 88_000); // one of 2 seats refunded, fare part Rs 880
      expect(m.refundBorePaise).toBe(88_000);
      expect(m.commissionPaise).toBe(8_000);
      expect(m.yourFarePaise).toBe(80_000);
      expect(m.yourFarePaise + m.commissionPaise + m.refundBorePaise).toBe(m.grossPaise);
    });

    it('always equals the settlement rule (operatorFareOf) and the parts always add up to the gross', () => {
      const cases: Array<[typeof st6002, 'PLATFORM' | 'OPERATOR', number]> = [
        [st6002, 'PLATFORM', 0],
        [st6002, 'OPERATOR', 176_000],
        [{ baseFarePaise: 100_000, discountPaise: 10_000, commissionPaise: 9_000 }, 'OPERATOR', 30_000],
        [{ baseFarePaise: 100_000, discountPaise: 10_000, commissionPaise: 9_000 }, 'PLATFORM', 90_000],
      ];
      for (const [fare, funding, refunded] of cases) {
        const m = bookingMoneyOf(fare, funding, refunded);
        expect(m.yourFarePaise).toBe(operatorFareOf({ _id: new Types.ObjectId(), ...fare }, funding, refunded));
        expect(m.yourFarePaise + m.commissionPaise + m.refundBorePaise).toBe(m.grossPaise);
      }
    });
  });

  describe('periods in India days', () => {
    it('today, 7 and 30 days start at an India midnight and end now', () => {
      const today = resolvePeriod('today', now);
      expect(today.from?.toISOString()).toBe('2026-12-17T18:30:00.000Z');
      expect(today.to).toBe(now);
      expect([today.fromDay, today.toDay]).toEqual(['2026-12-18', '2026-12-18']);
      expect(resolvePeriod('7d', now).fromDay).toBe('2026-12-12');
      expect(resolvePeriod('30d', now).fromDay).toBe('2026-11-19');
    });

    it('all time has no start', () => {
      const all = resolvePeriod('all', now);
      expect(all.from).toBeNull();
      expect(all.fromDay).toBeNull();
      expect(all.toDay).toBe('2026-12-18');
    });

    it('a custom range covers whole India days, is put in order and never ends after now', () => {
      const p = resolvePeriod('custom', now, { from: '2026-12-09', to: '2026-12-07' });
      expect(p.from?.toISOString()).toBe(startOfDay('2026-12-07').toISOString());
      expect(p.to.toISOString()).toBe('2026-12-09T18:30:00.000Z');
      const future = resolvePeriod('custom', now, { from: '2026-12-10', to: '2027-01-31' });
      expect(future.toDay).toBe('2026-12-18');
      expect(future.to).toEqual(now);
    });

    it('custom without both days is all time', () => {
      expect(resolvePeriod('custom', now, { from: '2026-12-01' }).key).toBe('all');
    });
  });

  it('seat type is the bus type name of the trip, as on the Fares page', () => {
    expect(seatTypeOf({ busTypeName: 'AC Semi-sleeper' })).toBe('AC Semi-sleeper');
    expect(seatTypeOf({ isAc: false, berthType: 'SEMI_SLEEPER' })).toBe('Non-AC Semi-sleeper');
    expect(seatTypeOf(undefined)).toBe('Unknown');
  });
});
