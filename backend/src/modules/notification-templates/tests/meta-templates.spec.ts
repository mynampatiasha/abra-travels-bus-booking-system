import {
  CUSTOMER_MESSAGE_TEMPLATES,
  fieldsOf,
  fillCustomerMessage,
  META_TEMPLATE_PARAMETERS,
  metaTemplateBody,
} from '../customer_message_templates';

/** The templates created in Meta WhatsApp Manager: 14 approved, then 9 more. */
const META_NAMES = [
  // Still to be created in Meta
  'trip_started',
  'sos_safety_team',
  'support_received',
  'booking_cancelled_operator',
  'booking_confirmed',
  'booking_cancelled',
  'refund_processed',
  'payment_failed',
  'bus_delayed',
  'boarding_started',
  'travel_reminder_24h',
  'travel_reminder_2h',
  'trip_completed_feedback',
  'support_replied',
  'bus_changed',
  'trip_cancelled',
  'trip_share',
  'sos_acknowledged',
  'trip_published_operator',
  'trip_cancelled_operator',
  'trip_cancelled_driver',
  'driver_assigned_driver',
  'driver_assigned_operator',
  'trip_delayed_operator',
  'trip_delayed_driver',
  'sos_emergency_contact',
  'welcome_offer',
];

describe('the WhatsApp templates created in Meta', () => {
  it('has every Meta template, under its exact name', () => {
    const keys = CUSTOMER_MESSAGE_TEMPLATES.map((t) => t.key);
    for (const name of META_NAMES) expect(keys).toContain(name);
    expect(Object.keys(META_TEMPLATE_PARAMETERS).sort()).toEqual([...META_NAMES].sort());
  });

  it("sends the body variables in Meta's order and number", () => {
    const counts: Record<string, number> = {
      trip_started: 4,
      sos_safety_team: 5,
      support_received: 3,
      booking_confirmed: 7,
      booking_cancelled: 5,
      booking_cancelled_operator: 5,
      refund_processed: 4,
      payment_failed: 5,
      bus_delayed: 6,
      boarding_started: 5,
      travel_reminder_24h: 6,
      travel_reminder_2h: 6,
      trip_completed_feedback: 2,
      support_replied: 3,
      bus_changed: 6,
      trip_cancelled: 5,
      trip_share: 4,
      sos_acknowledged: 0,
      trip_published_operator: 4,
      trip_cancelled_operator: 3,
      trip_cancelled_driver: 4,
      driver_assigned_driver: 4,
      driver_assigned_operator: 4,
      trip_delayed_operator: 4,
      trip_delayed_driver: 4,
      sos_emergency_contact: 4,
      welcome_offer: 3,
    };
    for (const template of CUSTOMER_MESSAGE_TEMPLATES) {
      const expected = META_TEMPLATE_PARAMETERS[template.key];
      if (!expected) continue;
      expect([template.key, fieldsOf(template.text)]).toEqual([template.key, expected]);
      expect([template.key, expected.length]).toEqual([template.key, counts[template.key]]);
    }
  });

  it('fills the parameters from the payload, never empty, and sends no button parameter for static buttons', () => {
    const filled = fillCustomerMessage('bus_delayed', {
      contactName: 'Asha Rao',
      route: 'Hyderabad to Bengaluru',
      pnr: 'ABR7K2M9QX',
      minutes: 25,
      reason: '',
      newDepartureTime: '10:05 pm',
      tripId: 'abc',
    });
    expect(filled.whatsAppParameters).toEqual([
      'Asha Rao',
      'Hyderabad to Bengaluru',
      'ABR7K2M9QX',
      '25',
      '-',
      '10:05 pm',
    ]);
    expect(filled.whatsAppButtonParameter).toBeUndefined();
    expect(metaTemplateBody(filled.text)).not.toContain('{{7}}');
  });

  it('sends an approved template in place of a new one only when the variables are the same', () => {
    for (const template of CUSTOMER_MESSAGE_TEMPLATES) {
      if (!('whatsAppUntilApproved' in template)) continue;
      expect(META_TEMPLATE_PARAMETERS[template.key]).toEqual(
        META_TEMPLATE_PARAMETERS[template.whatsAppUntilApproved],
      );
    }
  });

  it('keeps the approved WhatsApp words of refund_processed; the email says 5 to 7 working days', () => {
    const filled = fillCustomerMessage('refund_processed', { amountText: 'Rs 1' });
    expect(filled.text).toContain('1–3 working days');
    expect(filled.emailText).toContain('5 to 7 working days');
  });

  it('marks the two templates with a ticket PDF header', () => {
    expect(fillCustomerMessage('booking_confirmed', {}).whatsAppDocument).toBe(true);
    expect(fillCustomerMessage('bus_changed', {}).whatsAppDocument).toBe(true);
    expect(fillCustomerMessage('booking_cancelled', {}).whatsAppDocument).toBe(false);
  });
});
