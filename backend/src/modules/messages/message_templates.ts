import { type MessageKind } from './messages_admin_manage.service';

/*
 * The branded emails (subject, plain text and an HTML page with the Abra logo). The WhatsApp
 * templates are not here: they are the 14 approved in Meta, kept in
 * notification-templates/customer_message_templates.ts (documentation/whatsapp-templates.md).
 *
 * No emojis anywhere: plain words, and the Abra logo in the email header.
 */

export type MessageVars = Readonly<Record<string, string | undefined>>;

interface EmailParts {
  subject: string;
  heading: string;
  intro: string;
  rows: ReadonlyArray<readonly [string, string]>;
  footnote?: string;
}

interface TemplateDef {
  email: (v: MessageVars) => EmailParts;
}

const v = (vars: MessageVars, key: string, fallback = '-'): string => {
  const value = vars[key];
  return value === undefined || value === '' ? fallback : value;
};

const row = (label: string, value: string): readonly [string, string] => [label, value];

export const MESSAGE_TEMPLATES: Partial<Record<MessageKind, TemplateDef>> = {
  BOOKING_CONFIRMED: {
    email: (vars) => ({
      subject: `Booking confirmed: ${v(vars, 'pnr')}`,
      heading: 'Your booking is confirmed',
      intro: `Hello ${v(vars, 'contactName', 'there')}, your seats are booked. Your ticket is attached as a PDF.`,
      rows: [
        row('Booking reference (PNR)', v(vars, 'pnr')),
        row('Route', v(vars, 'route')),
        row('Departure', v(vars, 'departureText')),
        row('Seats', v(vars, 'seatsText')),
        row('Boarding point', v(vars, 'boardingPoint')),
        row('Amount paid', v(vars, 'amountText')),
      ],
      footnote:
        'Show the QR code on your ticket, or your PNR, to the conductor when you board. Please reach the boarding point 15 minutes early.',
    }),
  },
  BOOKING_CANCELLED: {
    email: (vars) => ({
      subject: `Booking cancelled: ${v(vars, 'pnr')}`,
      heading: 'Your booking is cancelled',
      intro: `Your booking ${v(vars, 'pnr')} on ${v(vars, 'route')} is cancelled.`,
      rows: [row('Booking reference (PNR)', v(vars, 'pnr')), row('Route', v(vars, 'route'))],
      footnote:
        'The refund has started and reaches the account you paid from in 5 to 7 working days.',
    }),
  },
  REFUND_PAID: {
    email: (vars) => ({
      subject: `Refund processed: ${v(vars, 'pnr')}`,
      heading: 'Your refund is sent',
      intro: `Your refund for booking ${v(vars, 'pnr')} has been sent to your bank.`,
      rows: [
        row('Booking reference (PNR)', v(vars, 'pnr')),
        row('Refund amount', v(vars, 'amountText')),
        row('Reference', v(vars, 'reference')),
      ],
      footnote: 'It can take 5 to 7 working days to show in your account, depending on your bank.',
    }),
  },
  PAYMENT_FAILED: {
    email: (vars) => ({
      subject: 'Your payment did not go through',
      heading: 'Payment not completed',
      intro:
        `Your payment of ${v(vars, 'amountText')} did not go through. ${v(vars, 'reason', '')}`.trim(),
      rows: [row('Route', v(vars, 'route')), row('Amount', v(vars, 'amountText'))],
      footnote:
        'Your seats are held for a short time. Please open the app and try again. If money was taken from your account, it is returned automatically.',
    }),
  },
  TRIP_DELAYED: {
    email: (vars) => ({
      subject: `Bus delayed: ${v(vars, 'pnr')}`,
      heading: 'Your bus is running late',
      intro:
        `Your bus on ${v(vars, 'route')} is about ${v(vars, 'minutes')} minutes late. ${v(vars, 'reason', '')}`.trim(),
      rows: [
        row('Booking reference (PNR)', v(vars, 'pnr')),
        row('Route', v(vars, 'route')),
        row('Delay', `${v(vars, 'minutes')} minutes`),
      ],
      footnote: 'You can follow the bus live in the app.',
    }),
  },
  BOARDING_STARTED: {
    email: (vars) => ({
      subject: `Boarding now: ${v(vars, 'pnr')}`,
      heading: 'Boarding has started',
      intro: `Bus ${v(vars, 'busRegistration')} is boarding. Please reach your boarding point.`,
      rows: [
        row('Booking reference (PNR)', v(vars, 'pnr')),
        row('Bus', v(vars, 'busRegistration')),
      ],
    }),
  },
  TRAVEL_REMINDER: {
    email: (vars) => ({
      subject: `Your trip is coming up: ${v(vars, 'pnr')}`,
      heading: 'Your trip is coming up',
      intro: `A reminder for your trip on ${v(vars, 'route')}.`,
      rows: [
        row('Booking reference (PNR)', v(vars, 'pnr')),
        row('Departure', v(vars, 'departureText', v(vars, 'departureTime'))),
        row('Boarding point', v(vars, 'boardingPoint')),
        row('Seats', v(vars, 'seatsText')),
      ],
      footnote:
        'Please reach the boarding point 15 minutes early and keep your ticket and a photo ID with you.',
    }),
  },
  TRIP_FEEDBACK: {
    email: (vars) => {
      const rateUrl = v(vars, 'rateUrl', '');
      return {
        subject: 'How was your trip?',
        heading: 'How was your trip?',
        intro: `Thank you for travelling with ${v(vars, 'operatorName', 'us')} on ${v(vars, 'route')}. Your feedback helps other travellers and helps us improve.`,
        rows: [row('Booking reference (PNR)', v(vars, 'pnr')), row('Route', v(vars, 'route'))],
        footnote: rateUrl
          ? `Rate your trip here: ${rateUrl}. It takes less than a minute, and your feedback helps us make every journey better.`
          : 'Open the Abra Travels app, go to My trips and rate this journey. It takes less than a minute.',
      };
    },
  },
  SUPPORT_REPLIED: {
    email: (vars) => ({
      subject: `Reply to your support request ${v(vars, 'ticketRef', '')}`.trim(),
      heading: 'We have replied to your request',
      intro: v(vars, 'replyText', 'Our team has answered your support request.'),
      rows: [row('Request', v(vars, 'ticketRef')), row('Subject', v(vars, 'subject'))],
      footnote: 'You can see the whole conversation and reply in the app, under Support.',
    }),
  },
};


/**
 * Designs picked by the template's own key. They win over the kind's design, so a trip message to
 * an operator or a driver does not read like the one a passenger gets (several templates share
 * the kinds TRIP_CANCELLED, TRIP_DELAYED and SOS_ALERT).
 */
export const TEMPLATE_DESIGNS: Readonly<Record<string, TemplateDef>> = {
  booking_cancelled_operator: {
    email: (vars) => ({
      subject: `Booking cancelled by the bus operator: ${v(vars, 'pnr')}`,
      heading: 'Your booking is cancelled',
      intro: `We are sorry. The bus operator cancelled your booking ${v(vars, 'pnr')} on ${v(vars, 'route')}.`,
      rows: [
        row('Booking reference (PNR)', v(vars, 'pnr')),
        row('Route', v(vars, 'route')),
        row('Departure', v(vars, 'departureText')),
        row('Full refund', v(vars, 'refundAmountText')),
      ],
      footnote:
        'The refund goes back to the account you paid from in 5 to 7 working days after it is approved.',
    }),
  },
  support_received: {
    email: (vars) => ({
      subject: `We have your request ${v(vars, 'ticketRef', '')}`.trim(),
      heading: 'We have received your request',
      intro: `Hello ${v(vars, 'contactName', 'there')}, our team will reply soon.`,
      rows: [row('Request', v(vars, 'ticketRef')), row('Subject', v(vars, 'subject'))],
      footnote: 'You can follow your ticket in the app, under Support.',
    }),
  },
  trip_started: {
    email: (vars) => ({
      subject: `Your bus has started: ${v(vars, 'pnr')}`,
      heading: 'Your bus has started',
      intro: `Hello ${v(vars, 'contactName', 'there')}, your journey on ${v(vars, 'route')} has begun.`,
      rows: [
        row('Booking reference (PNR)', v(vars, 'pnr')),
        row('Route', v(vars, 'route')),
        row('Bus', v(vars, 'busRegistration')),
      ],
      footnote: 'You can follow the bus live in the Abra Travels app. Have a safe journey.',
    }),
  },
  trip_cancelled: {
    email: (vars) => ({
      subject: `Trip cancelled: ${v(vars, 'pnr')}`,
      heading: 'Your trip is cancelled',
      intro: `We are sorry. The operator cancelled your trip on ${v(vars, 'route')}.`,
      rows: [
        row('Booking reference (PNR)', v(vars, 'pnr')),
        row('Route', v(vars, 'route')),
        row('Departure', v(vars, 'departureText')),
        row('Refund started', v(vars, 'refundAmountText')),
      ],
      footnote: 'The refund goes back to the account you paid from. Contact support if you need help.',
    }),
  },
  bus_changed: {
    email: (vars) => ({
      subject: `Bus changed for your trip: ${v(vars, 'pnr')}`,
      heading: 'Your bus has changed',
      intro: `Hello ${v(vars, 'contactName', 'there')}, there is a new bus for your trip. Your updated ticket is attached as a PDF.`,
      rows: [
        row('Booking reference (PNR)', v(vars, 'pnr')),
        row('New bus', v(vars, 'busRegistration')),
        row('Bus type', v(vars, 'busTypeLabel')),
        row('Seats', v(vars, 'seatsText')),
        row('Departure', v(vars, 'departureText')),
      ],
      footnote: 'Please check the new bus details before boarding.',
    }),
  },
  trip_published_operator: {
    email: (vars) => ({
      subject: `Trip published: ${v(vars, 'route')}`,
      heading: 'Your trip is published',
      intro: `Hello ${v(vars, 'operatorName', 'there')}, your trip is open for bookings.`,
      rows: [
        row('Route', v(vars, 'route')),
        row('Departure', v(vars, 'departureText')),
        row('Bus', v(vars, 'busRegistration')),
      ],
    }),
  },
  driver_assigned_operator: {
    email: (vars) => ({
      subject: `Driver assigned: ${v(vars, 'driverName')}`,
      heading: 'Driver assigned to a trip',
      intro: `${v(vars, 'driverName')} is the driver for this trip.`,
      rows: [
        row('Route', v(vars, 'route')),
        row('Departure', v(vars, 'departureText')),
        row('Bus', v(vars, 'busRegistration')),
      ],
    }),
  },
  driver_assigned_driver: {
    email: (vars) => ({
      subject: `Trip assigned: ${v(vars, 'route')}`,
      heading: 'You have a new trip',
      intro: `Hello ${v(vars, 'driverName', 'there')}, you are assigned to a trip.`,
      rows: [
        row('Route', v(vars, 'route')),
        row('Departure', v(vars, 'departureText')),
        row('Bus', v(vars, 'busRegistration')),
      ],
      footnote: 'Please report 30 minutes early and complete the pre-trip checklist in the driver app.',
    }),
  },
  trip_delayed_operator: {
    email: (vars) => ({
      subject: `Trip delayed: ${v(vars, 'route')}`,
      heading: 'A trip is delayed',
      intro: 'A delay was recorded for one of your trips. Passengers have been told.',
      rows: [
        row('Route', v(vars, 'route')),
        row('Departure', v(vars, 'departureText')),
        row('Delay', `${v(vars, 'minutes')} minutes`),
        row('Reason', v(vars, 'reason')),
      ],
    }),
  },
  trip_delayed_driver: {
    email: (vars) => ({
      subject: `Delay recorded: ${v(vars, 'route')}`,
      heading: 'Delay recorded for your trip',
      intro: `Hello ${v(vars, 'driverName', 'there')}, a delay is recorded for your trip.`,
      rows: [
        row('Route', v(vars, 'route')),
        row('Delay', `${v(vars, 'minutes')} minutes`),
        row('Reason', v(vars, 'reason')),
      ],
      footnote: 'Drive safely and keep your status updated in the driver app.',
    }),
  },
  trip_cancelled_operator: {
    email: (vars) => ({
      subject: `Trip cancelled: ${v(vars, 'route')}`,
      heading: 'Trip cancelled',
      intro: 'The trip below is cancelled. Passenger refunds start automatically.',
      rows: [
        row('Route', v(vars, 'route')),
        row('Departure', v(vars, 'departureText')),
        row('Reason', v(vars, 'reason')),
      ],
    }),
  },
  trip_cancelled_driver: {
    email: (vars) => ({
      subject: `Trip cancelled: ${v(vars, 'route')}`,
      heading: 'Your trip is cancelled',
      intro: `Hello ${v(vars, 'driverName', 'there')}, your assigned trip is cancelled.`,
      rows: [
        row('Route', v(vars, 'route')),
        row('Departure', v(vars, 'departureText')),
        row('Reason', v(vars, 'reason')),
      ],
      footnote: 'Please check your driver app for your updated schedule.',
    }),
  },
  sos_safety_team: {
    email: (vars) => ({
      subject: `SOS alert ${v(vars, 'alertNumber')}`,
      heading: 'SOS alert: act now',
      intro: `${v(vars, 'customerName', 'A passenger')} raised an SOS alert.`,
      rows: [
        row('Alert', v(vars, 'alertNumber')),
        row('Bus', v(vars, 'busRegistration')),
        row('Route', v(vars, 'route')),
        row('Live location', v(vars, 'trackingUrl')),
      ],
      footnote: 'Open the Abra admin app and respond now.',
    }),
  },
};

// ===== the email page =====

const escapeHtml = (text: string): string =>
  text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/** Id of the logo inside the email (an attached image, not a link that a mail app may block). */
export const EMAIL_LOGO_CID = 'abra-logo';

function htmlOf(parts: EmailParts): string {
  const rows = parts.rows
    .map(
      ([label, value]) =>
        `<tr><td style="padding:9px 0;border-bottom:1px solid #E6EDF3;color:#5C6F82;font-size:14px;width:44%">${escapeHtml(label)}</td>` +
        `<td style="padding:9px 0;border-bottom:1px solid #E6EDF3;color:#0F2233;font-size:14px;font-weight:600;text-align:right">${escapeHtml(value)}</td></tr>`,
    )
    .join('');
  return (
    '<!doctype html><html><body style="margin:0;background:#F2F7FB;font-family:Arial,Helvetica,sans-serif">' +
    '<table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="background:#F2F7FB"><tr><td align="center" style="padding:24px 12px">' +
    '<table role="presentation" width="560" cellspacing="0" cellpadding="0" style="max-width:560px;width:100%;background:#FFFFFF;border-radius:12px;overflow:hidden">' +
    '<tr><td style="background:#12304A;padding:18px 24px;border-bottom:4px solid #36BDF5">' +
    `<img src="cid:${EMAIL_LOGO_CID}" width="40" height="40" alt="Abra Travels" style="vertical-align:middle;border-radius:8px;background:#FFFFFF">` +
    '<span style="color:#FFFFFF;font-size:20px;font-weight:bold;vertical-align:middle;margin-left:12px">Abra Travels</span></td></tr>' +
    '<tr><td style="padding:24px">' +
    `<h1 style="margin:0 0 10px;font-size:22px;color:#0F2233">${escapeHtml(parts.heading)}</h1>` +
    `<p style="margin:0 0 18px;font-size:15px;line-height:1.5;color:#33475B">${escapeHtml(parts.intro)}</p>` +
    (rows
      ? `<table role="presentation" width="100%" cellspacing="0" cellpadding="0">${rows}</table>`
      : '') +
    (parts.footnote
      ? `<p style="margin:18px 0 0;font-size:13px;line-height:1.5;color:#5C6F82">${escapeHtml(parts.footnote)}</p>`
      : '') +
    '</td></tr>' +
    '<tr><td style="background:#F2F7FB;padding:14px 24px;font-size:12px;color:#7A8B9C">This message was sent by Abra Travels. If you did not expect it, you can ignore it.</td></tr>' +
    '</table></td></tr></table></body></html>'
  );
}

export interface RenderedEmail {
  subject: string;
  text: string;
  html: string;
}

/** The email for [kind] with its values, or null when the kind has no template (the plain words are used then). */
export function renderEmail(
  kind: MessageKind,
  vars: MessageVars,
  templateKey?: string,
): RenderedEmail | null {
  const def = (templateKey ? TEMPLATE_DESIGNS[templateKey] : undefined) ?? MESSAGE_TEMPLATES[kind];
  if (!def) return null;
  const parts = def.email(vars);
  const text = [
    parts.heading,
    '',
    parts.intro,
    '',
    ...parts.rows.map(([label, value]) => `${label}: ${value}`),
    ...(parts.footnote ? ['', parts.footnote] : []),
    '',
    'Abra Travels',
  ].join('\n');
  return { subject: parts.subject, text, html: htmlOf(parts) };
}
