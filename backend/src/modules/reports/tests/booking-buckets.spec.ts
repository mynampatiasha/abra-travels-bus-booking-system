import { Types } from 'mongoose';
import {
  bucketFilter,
  bucketLabel,
  bucketOf,
  emptyCounts,
  netPaid,
  operatorFareOf,
  seatSplit,
  statusRows,
} from '../booking_buckets';

describe('booking buckets (one state per paid booking)', () => {
  it('a booking left CONFIRMED after its trip is over counts as Completed (4 Dec test trips)', () => {
    expect(bucketOf('CONFIRMED', ['ACTIVE'], true)).toBe('COMPLETED');
    expect(bucketOf('CONFIRMED', ['ACTIVE'], false)).toBe('CONFIRMED');
    expect(bucketOf('COMPLETED', ['ACTIVE'], false)).toBe('COMPLETED');
  });

  it('a completed booking with a cancelled seat is Part cancelled (ABRLWASZWS)', () => {
    expect(bucketOf('COMPLETED', ['ACTIVE', 'CANCELLED'], true)).toBe('PARTIALLY_CANCELLED');
    expect(bucketOf('PARTIALLY_CANCELLED', ['ACTIVE', 'CANCELLED'], false)).toBe('PARTIALLY_CANCELLED');
  });

  it('every seat cancelled, or a cancelled status, is Cancelled', () => {
    expect(bucketOf('CONFIRMED', ['CANCELLED', 'CANCELLED'], false)).toBe('CANCELLED');
    expect(bucketOf('CANCELLED', ['CANCELLED'], true)).toBe('CANCELLED');
    expect(bucketOf('REFUNDED', ['CANCELLED'], true)).toBe('REFUNDED');
  });

  it('unpaid statuses are left as they are', () => {
    expect(bucketOf('PAYMENT_PENDING', ['ACTIVE'], false)).toBe('PAYMENT_PENDING');
  });

  it('labels are plain words, never capitals', () => {
    expect(bucketLabel('CONFIRMED')).toBe('Upcoming');
    expect(bucketLabel('PARTIALLY_CANCELLED')).toBe('Part cancelled');
    expect(bucketLabel('COMPLETED')).toBe('Completed');
    expect(bucketLabel('SUCCESS')).toBe('Success');
  });

  it('net paid takes off the refund money and never goes below 0', () => {
    expect(netPaid(176000, 88000)).toBe(88000);
    expect(netPaid(100, 0)).toBe(100);
    expect(netPaid(100, 500)).toBe(0);
  });

  it('splits standing and cancelled seats', () => {
    expect(seatSplit([{ seatId: '1', status: 'ACTIVE' }, { seatId: '2', status: 'CANCELLED' }])).toEqual({
      activeSeats: '1',
      cancelledSeats: '2',
    });
    expect(seatSplit([{ seatId: '7' }])).toEqual({ activeSeats: '7', cancelledSeats: '' });
  });

  it('status rows leave out empty groups, biggest first', () => {
    const counts = { ...emptyCounts(), COMPLETED: 3, PARTIALLY_CANCELLED: 1 };
    expect(statusRows(counts)).toEqual([
      { status: 'COMPLETED', label: 'Completed', count: 3 },
      { status: 'PARTIALLY_CANCELLED', label: 'Part cancelled', count: 1 },
    ]);
  });

  it('the Completed filter also takes CONFIRMED bookings of trips that are over', () => {
    const over = [new Types.ObjectId()];
    const filter = bucketFilter('COMPLETED', over) as { $or: unknown[] };
    expect(filter.$or).toEqual([{ status: 'COMPLETED' }, { status: 'CONFIRMED', tripId: { $in: over } }]);
    expect(bucketFilter('REFUNDED', [])).toEqual({ status: 'REFUNDED' });
  });
});

describe('operator fare (same rule as settlements)', () => {
  const id = new Types.ObjectId();

  it('an Abra-funded coupon does not lower the operator fare (ABRTQJ44AG: paid Rs 1, fare Rs 800)', () => {
    expect(operatorFareOf({ _id: id, baseFarePaise: 80000, discountPaise: 79900, commissionPaise: 0 }, 'PLATFORM', 0)).toBe(80000);
  });

  it('fare less commission (ABRLWASZWS: Rs 1,760 less Rs 160)', () => {
    expect(operatorFareOf({ _id: id, baseFarePaise: 176000, discountPaise: 0, commissionPaise: 16000 }, 'PLATFORM', 0)).toBe(160000);
  });

  it('a refund the operator pays takes off its fare and gives back that commission share', () => {
    expect(operatorFareOf({ _id: id, baseFarePaise: 176000, discountPaise: 0, commissionPaise: 16000 }, 'PLATFORM', 88000)).toBe(80000);
  });
});
