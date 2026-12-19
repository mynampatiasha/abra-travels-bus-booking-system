import { mkdirSync, writeFileSync } from 'node:fs';
import * as path from 'node:path';
import { pdfPagesText, pdfText } from '../../../common/pdf/tests/pdf_text';
import { DEFAULT_TERMS, renderTicketPdf, type TicketPdfInput } from '../ticket_pdf';
import { buildQr, readQr } from '../tickets_customer.service';

const now = new Date('2026-12-18T08:35:00Z'); // 14:05 IST

function keepSample(name: string, pdf: Buffer): void {
  const dir = process.env.ABRA_PDF_SAMPLES;
  if (!dir) return;
  mkdirSync(dir, { recursive: true });
  writeFileSync(path.join(dir, name), pdf);
}

const ticket: TicketPdfInput['ticket'] = {
  bookingId: '6af0c0ffee0000000000aaaa',
  tripId: '6af0c0ffee0000000000bbbb',
  pnr: 'ABR7K2M9QX',
  status: 'CONFIRMED',
  operatorName: 'Demo Travels',
  operatorPhone: '9000011111',
  busTypeName: 'AC Sleeper',
  originName: 'Hyderabad',
  destinationName: 'Bengaluru',
  travelDate: '2026-11-01',
  timezone: 'Asia/Kolkata',
  departureAt: '2026-11-01T16:00:00.000Z',
  arrivalAt: '2026-11-02T01:00:00.000Z',
  durationMinutes: 540,
  passengers: [
    { name: 'Asha Rao', seatId: '1', age: 31, gender: 'FEMALE', status: 'ACTIVE' },
    { name: 'Ravi Rao', seatId: '2', age: 34, gender: 'MALE', status: 'ACTIVE' },
  ],
  boarding: { name: 'Ameerpet Metro', time: '2026-11-01T16:00:00.000Z', address: 'Ameerpet Metro Station, Hyderabad' },
  dropping: { name: 'Majestic', time: '2026-11-02T01:00:00.000Z', address: 'Kempegowda Bus Station, Bengaluru' },
  baseFarePaise: 170000,
  gstPaise: 8500,
  convenienceFeePaise: 4900,
  discountPaise: 10000,
  paidPaise: 173400,
  currency: 'INR',
  contactEmail: 'asha@example.com',
  qrPayload: buildQr('s'.repeat(40), 'ABR7K2M9QX'),
};

const policy = [
  { hoursBefore: 24, refundPct: 90 },
  { hoursBefore: 12, refundPct: 50 },
  { hoursBefore: 0, refundPct: 0 },
];

describe('the ticket PDF', () => {
  it('is a real PDF with the trip, ₹ amounts to 2 decimals, and house footer', async () => {
    const pdf = await renderTicketPdf({ ticket, policy, supportPhone: '1800 000 000', supportEmail: 'help@abra.example', now });
    expect(pdf.subarray(0, 5).toString('latin1')).toBe('%PDF-');
    expect(pdf.length).toBeGreaterThan(20_000);
    // Written in plain text inside the file when the document is not compressed: the structure is checked, not the pixels
    expect(pdf.toString('latin1')).toContain('/Type /Page');
    const text = pdfText(pdf);
    expect(text).toContain('ABR7K2M9QX');
    expect(text).toContain('₹1,700.00');
    expect(text).toContain('₹85.00');
    expect(text).toContain('₹49.00');
    expect(text).toContain('- ₹100.00');
    expect(text).toContain('₹1,734.00');
    expect(text).not.toMatch(/\bRs\b/);
    expect(text).toContain('Generated 18 Dec 2026, 14:05 IST');
    expect(text).toContain('Page 1 of 1');
    if (process.env.TICKET_PDF_SAMPLE) writeFileSync(process.env.TICKET_PDF_SAMPLE, pdf);
    keepSample('ticket-ABR7K2M9QX.pdf', pdf);
  }, 60_000);

  it('carries the QR text a scanner can verify', () => {
    expect(readQr('s'.repeat(40), ticket.qrPayload)).toEqual({ pnr: ticket.pnr });
    expect(ticket.qrPayload).not.toContain(ticket.bookingId);
    expect(ticket.qrPayload.startsWith('ABR1.')).toBe(true);
  });

  it('copes with many passengers, no policy, no discount and long terms with footer on every page', async () => {
    const many = {
      ...ticket,
      discountPaise: 0,
      passengers: Array.from({ length: 6 }, (_, i) => ({ name: `Passenger number ${i + 1} with a rather long name`, seatId: `${i + 1}`, age: 20 + i, gender: 'OTHER', status: 'ACTIVE' })),
      boarding: { name: 'A very long boarding point name that goes on and on', time: ticket.boarding.time },
    };
    const long = Array.from({ length: 30 }, (_, i) => `${i + 1}. ${DEFAULT_TERMS[i % DEFAULT_TERMS.length] ?? ''}`);
    const pdf = await renderTicketPdf({ ticket: many, policy: [], terms: long, now });
    expect(pdf.subarray(0, 5).toString('latin1')).toBe('%PDF-');
    // Long terms run on to a second page instead of falling off the first, with footer on every page
    const pages = pdfPagesText(pdf);
    expect(pages.length).toBeGreaterThanOrEqual(2);
    pages.forEach((page, i) => {
      expect(page).toContain('Generated 18 Dec 2026, 14:05 IST');
      expect(page).toContain(`Page ${i + 1} of ${pages.length}`);
    });
  }, 60_000);

  it('ticket PDF contains the embedded Abra logo image', async () => {
    const pdf = await renderTicketPdf({ ticket, policy });
    const pdfStr = pdf.toString('latin1');
    expect(pdfStr).toContain('/Subtype /Image');
  }, 60_000);
});
