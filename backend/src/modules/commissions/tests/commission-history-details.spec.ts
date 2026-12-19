import { historyDetails } from '../commission_admin_manage.service';

/** The commission history says what each rule was, not only "CR-1: Created". */
describe('commission history details', () => {
  const rule = { targetName: 'Asha', mode: 'PERCENT' as const, value: 1000 };

  it('names the operator and the terms of a new rule', () => {
    expect(
      historyDetails({ ruleId: 'CR-1', before: null, after: { mode: 'PERCENT', value: 1000 } }, rule),
    ).toBe('Asha · 10%');
  });

  it('shows the change of terms on an edit', () => {
    expect(
      historyDetails(
        {
          ruleId: 'CR-1',
          before: { mode: 'PERCENT', value: 1000 },
          after: { mode: 'PERCENT', value: 1500 },
        },
        rule,
      ),
    ).toBe('Asha · 10% → 15%');
  });

  it('falls back to the rule itself for a deleted rule, whose row keeps no terms', () => {
    expect(historyDetails({ ruleId: 'CR-1', before: null, after: null }, rule)).toBe('Asha · 10%');
  });

  it('describes the default rule and flat amounts', () => {
    expect(
      historyDetails({ ruleId: 'Default', before: null, after: { mode: 'FLAT', value: 5000 } }),
    ).toBe('All bookings (default) · Rs 50 per seat');
  });

  it('is empty when nothing is known', () => {
    expect(historyDetails({ ruleId: 'CR-9', before: null, after: null }, null)).toBe('');
  });
});
