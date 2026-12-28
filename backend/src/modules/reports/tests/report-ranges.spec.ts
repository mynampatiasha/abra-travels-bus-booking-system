import {
  changePercent,
  csvCell,
  csvOf,
  indiaDay,
  inrText,
  presetDates,
  rangeOf,
  resolveDashboardRange,
  rupees,
  startOfIndiaDay,
} from '../report_ranges';

describe('report ranges (India days)', () => {
  // 19 Nov 2026, 02:00 UTC = 07:30 India time
  const now = new Date('2026-11-19T02:00:00.000Z');

  it('an India day starts at 18:30 UTC the day before', () => {
    expect(indiaDay(new Date('2026-11-18T18:29:59.999Z'))).toBe('2026-11-18');
    expect(indiaDay(new Date('2026-11-18T18:30:00.000Z'))).toBe('2026-11-19');
    expect(startOfIndiaDay(now).toISOString()).toBe('2026-11-18T18:30:00.000Z');
  });

  it('today, 7 days and 30 days end now and start at an India midnight', () => {
    const today = rangeOf('today', now);
    expect(today.from.toISOString()).toBe('2026-11-18T18:30:00.000Z');
    expect(today.days).toEqual(['2026-11-19']);
    expect(today.previousFrom.toISOString()).toBe('2026-11-17T18:30:00.000Z');
    const week = rangeOf('7d', now);
    expect(week.days).toHaveLength(7);
    expect(week.days[0]).toBe('2026-11-13');
    expect(week.days[6]).toBe('2026-11-19');
    expect(week.from.toISOString()).toBe('2026-11-12T18:30:00.000Z');
    expect(rangeOf('90d', now).days).toHaveLength(90);
  });

  it('change against the previous period', () => {
    expect(changePercent(110, 100)).toBe(10);
    expect(changePercent(1, 3)).toBe(-66.7);
    expect(changePercent(5, 0)).toBeNull();
  });

  it('CSV cells are quoted and formula starts are neutralised', () => {
    expect(csvCell('a"b')).toBe('"a""b"');
    expect(csvCell('=SUM(A1)')).toBe('"\'=SUM(A1)"');
    expect(csvCell('+91 98765')).toBe('"\'+91 98765"');
    expect(csvCell(null)).toBe('""');
    expect(csvOf(['A', 'B'], [[1, 'x']])).toBe('"A","B"\r\n"1","x"\r\n');
    expect(rupees(10_001)).toBe('100.01');
    expect(inrText(37_382_800)).toBe('₹3,73,828');
    expect(inrText(100)).toBe('₹1');
    expect(inrText(150)).toBe('₹1.50');
  });

  describe('dashboard date presets and edge boundaries (Asia/Kolkata)', () => {
    it('1 April: Indian FY starts today, previous FY ended yesterday (31 March)', () => {
      // 2026-04-01 00:05 IST = 2026-03-31 18:35 UTC
      const apr1 = new Date('2026-03-31T18:35:00.000Z');
      expect(indiaDay(apr1)).toBe('2026-04-01');
      expect(presetDates('fy', apr1)).toEqual({ fromDay: '2026-04-01', toDay: '2026-04-01' });
      expect(presetDates('lastfy', apr1)).toEqual({ fromDay: '2025-04-01', toDay: '2026-03-31' });
      expect(presetDates('quarter', apr1)).toEqual({ fromDay: '2026-04-01', toDay: '2026-04-01' });
      expect(presetDates('lastquarter', apr1)).toEqual({ fromDay: '2026-01-01', toDay: '2026-03-31' });
    });

    it('31 March: still in the FY that started previous 1 April', () => {
      // 2026-03-31 23:55 IST = 2026-03-31 18:25 UTC
      const mar31 = new Date('2026-03-31T18:25:00.000Z');
      expect(indiaDay(mar31)).toBe('2026-03-31');
      expect(presetDates('fy', mar31)).toEqual({ fromDay: '2025-04-01', toDay: '2026-03-31' });
      expect(presetDates('lastfy', mar31)).toEqual({ fromDay: '2024-04-01', toDay: '2025-03-31' });
    });

    it('Monday and Sunday week boundaries', () => {
      // 2026-12-21 is a Monday (12:00 IST = 06:30 UTC)
      const monday = new Date('2026-12-21T06:30:00.000Z');
      expect(presetDates('week', monday)).toEqual({ fromDay: '2026-12-21', toDay: '2026-12-21' });
      // 2026-12-27 is a Sunday
      const sunday = new Date('2026-12-27T06:30:00.000Z');
      expect(presetDates('week', sunday)).toEqual({ fromDay: '2026-12-21', toDay: '2026-12-27' });
    });

    it('1 January crosses year boundary for lastmonth and lastquarter', () => {
      // 2026-01-01 00:10 IST = 2025-12-31 18:40 UTC
      const jan1 = new Date('2025-12-31T18:40:00.000Z');
      expect(indiaDay(jan1)).toBe('2026-01-01');
      expect(presetDates('month', jan1)).toEqual({ fromDay: '2026-01-01', toDay: '2026-01-01' });
      expect(presetDates('lastmonth', jan1)).toEqual({ fromDay: '2025-12-01', toDay: '2025-12-31' });
      expect(presetDates('quarter', jan1)).toEqual({ fromDay: '2026-01-01', toDay: '2026-01-01' });
      expect(presetDates('lastquarter', jan1)).toEqual({ fromDay: '2025-10-01', toDay: '2025-12-31' });
    });

    it('switches chart granularity from day (<= 62 days) to month (> 62 days)', () => {
      const d62 = resolveDashboardRange({ from: '2026-10-23', to: '2026-12-23' }, new Date('2026-12-23T09:00:00.000Z'));
      expect(d62.dayCount).toBe(62);
      expect(d62.granularity).toBe('day');
      expect(d62.days).toHaveLength(62);

      const d90 = resolveDashboardRange({ from: '2026-09-25', to: '2026-12-23' }, new Date('2026-12-23T09:00:00.000Z'));
      expect(d90.dayCount).toBe(90);
      expect(d90.granularity).toBe('month');
      expect(d90.months).toEqual(['2026-09', '2026-10', '2026-11', '2026-12']);
    });
  });
});
