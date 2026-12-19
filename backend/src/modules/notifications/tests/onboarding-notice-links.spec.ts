import { type DomainEventMessage } from '../../../events/domain-event.types';
import { onboardingNotice } from '../services/onboarding-notifications';

function event(type: string, payload: Record<string, unknown>): DomainEventMessage {
  return {
    eventId: 'e1',
    type,
    aggregateType: 'onboarding_submission',
    aggregateId: 's1',
    payload: { submissionId: 's1', operatorId: 'o1', subjectType: 'OPERATOR', ...payload },
    occurredAt: '2026-12-12T10:00:00.000Z',
  };
}

describe('onboarding notice links (no database ids in the owner link)', () => {
  it('sends the owner of an approved company to the KYC page', () => {
    const notice = onboardingNotice(event('onboarding.approved', { companyName: 'Alpha Lines' }));
    expect(notice?.data.route).toBe('/kyc');
    // The id stays in the data for old app versions
    expect(notice?.data.submissionId).toBe('s1');
  });

  it('sends the owner of a bus file to the bus by its registration number', () => {
    for (const type of ['onboarding.approved', 'onboarding.rejected']) {
      const notice = onboardingNotice(
        event(type, {
          companyName: 'Alpha Lines',
          subjectType: 'BUS',
          busId: 'b1',
          busRegistrationNumber: 'ka 01-ab 1234',
        }),
      );
      expect(notice?.audience).toBe('OWNERS');
      expect(notice?.data.route).toBe('/bus-kyc/KA01AB1234');
    }
  });

  it('keeps the old link for a bus without a registration number', () => {
    const notice = onboardingNotice(
      event('onboarding.rejected', { companyName: 'Alpha Lines', subjectType: 'BUS', busId: 'b1' }),
    );
    expect(notice?.data.route).toBe('/onboarding/s1');
  });

  it('leaves the reviewers’ link as it was', () => {
    const notice = onboardingNotice(
      event('onboarding.submitted', {
        companyName: 'Alpha Lines',
        subjectType: 'BUS',
        busRegistrationNumber: 'KA01AB1234',
      }),
    );
    expect(notice?.data.route).toBe('/onboarding/s1');
  });
});
