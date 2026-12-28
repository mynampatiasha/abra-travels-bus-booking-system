import { mkdirSync, writeFileSync } from 'node:fs';
import * as path from 'node:path';
import { pdfPageCount, pdfPagesText, pdfText } from '../../../common/pdf/tests/pdf_text';
import { renderSettlementStatementPdf, type SettlementStatementData } from '../settlement_statement_pdf';

/*
 * The settlement statement PDF, rendered from fixture data: the figures the settlement holds, the
 * PNR line, the refund Abra paid itself and the notes all read back from the file.
 * Set ABRA_PDF_SAMPLES to a folder to keep the rendered samples.
 */

const now = new Date('2026-12-18T08:35:00Z');

export const statementFixture: SettlementStatementData = {
  settlementNo: 'ST-6002',
  operator: 'Asha Travels',
  cycleFrom: '2026-12-09',
  cycleTo: '2026-12-09',
  status: 'PAID',
  mode: 'MANUAL',
  paidAt: '2026-12-09T04:42:53.000Z',
  paymentReference: 'TESTREF',
  grossPaise: 176_000,
  commissionPaise: 16_000,
  refundsPaise: 0,
  adjustmentsPaise: 0,
  carriedForwardPaise: 0,
  netPaise: 160_000,
  lines: [
    {
      id: 'l1',
      kind: 'BOOKING',
      pnr: 'ABRLWASZWS',
      route: 'Hyderabad to Bengaluru',
      paymentsPaise: 176_000,
      farePaise: 176_000,
      seatFarePaise: 176_000,
      couponSharePaise: 0,
      commissionPaise: 16_000,
      refundPaise: 0,
      operatorGetsPaise: 160_000,
      refundNo: null,
    },
  ],
  platformRefunds: [
    {
      refundNo: 'RF-M8FKW3C',
      pnr: 'ABRLWASZWS',
      seatIds: ['2'],
      amountPaise: 88_000,
      farePaise: 88_000,
      status: 'COMPLETED',
      completedAt: '2026-12-09T04:39:00.000Z',
    },
  ],
};

function keepSample(name: string, pdf: Buffer): void {
  const dir = process.env.ABRA_PDF_SAMPLES;
  if (!dir) return;
  mkdirSync(dir, { recursive: true });
  writeFileSync(path.join(dir, name), pdf);
}

describe('the settlement statement PDF', () => {
  it('prints the settlement figures in ₹, the PNR line and the Abra refund note', async () => {
    const pdf = await renderSettlementStatementPdf(statementFixture, now);
    keepSample('settlement-statement-ST-6002.pdf', pdf);
    const text = pdfText(pdf);
    // A cell that wraps reads back as several lines
    const flat = text.replace(/\s*\n\s*/g, ' ');
    expect(pdf.subarray(0, 5).toString('latin1')).toBe('%PDF-');
    expect(pdfPageCount(pdf)).toBe(1);

    // The header, key-value block and summary
    expect(text).toContain('Settlement statement');
    expect(text).toContain('ST-6002');
    expect(text).toContain('Asha Travels');
    expect(text).toContain('9 Dec 2026');
    expect(text).toContain('Paid');
    expect(text).toContain('Manual');
    expect(text).toContain('TESTREF');
    expect(text).toContain('9 Dec 2026, 10:12 IST');
    expect(text).toContain('Gross (fare of these bookings, before refunds)');
    expect(text).toContain('₹1,760.00');
    expect(text).toContain('Abra commission');
    expect(text).toContain('- ₹160.00');
    expect(text).toContain('Refunds you bore');
    expect(text).toContain('Carried forward from earlier');
    expect(text).toContain('Net payable');
    expect(text).toContain('₹1,600.00');

    // The PNR line, every value in its own cell without wrapping
    expect(text).toContain('ABRLWASZWS');
    expect(text).toContain('Hyderabad to Bengaluru');
    const cellLines = text.split('\n');
    expect(cellLines).toEqual(expect.arrayContaining(['Booking', 'ABRLWASZWS', 'Hyderabad to Bengaluru', '₹1,760.00', '₹160.00', '₹0.00', '₹1,600.00']));

    // The refund Abra paid itself, and the notes
    expect(flat).toContain('Refunded by Abra ₹880.00 — not charged to you. ABRLWASZWS, seat 2, RF-M8FKW3C');
    expect(flat).toContain('GST and the convenience fee are collected by Abra Travels and are not part of the operator payout.');
    expect(flat).toContain('net = gross - commission - refunds + adjustments + carried forward.');

    // Footer, and never "Rs"
    expect(text).toContain('Generated 18 Dec 2026, 14:05 IST');
    expect(text).toContain('Page 1 of 1');
    expect(text).not.toMatch(/\bRs\b/);
  }, 30_000);

  it('shows the seat fare, the coupon share and the commission apart, without changing the net', async () => {
    const pdf = await renderSettlementStatementPdf(
      {
        ...statementFixture,
        grossPaise: 44_800,
        commissionPaise: 9_600,
        netPaise: 35_200,
        lines: [
          { ...statementFixture.lines[0]!, farePaise: 44_800, seatFarePaise: 89_600, couponSharePaise: 44_800, commissionPaise: 9_600, operatorGetsPaise: 35_200 },
        ],
      },
      now,
    );
    const text = pdfText(pdf);
    expect(text).toContain('Seat fare');
    expect(text).toContain('₹896.00');
    expect(text).toContain('Coupon (your share)');
    expect(text).toContain('- ₹448.00');
    expect(text).toContain('- ₹96.00');
    expect(text).toContain('₹352.00');
  }, 30_000);

  it('a refund paid by the operator, an unpaid Abra refund, negatives and no payment yet', async () => {
    const pdf = await renderSettlementStatementPdf(
      {
        ...statementFixture,
        status: 'APPROVED',
        paidAt: null,
        paymentReference: null,
        refundsPaise: 44_000,
        adjustmentsPaise: -5_000,
        carriedForwardPaise: 1_23_456_78,
        netPaise: 1_24_571_78,
        lines: [
          ...statementFixture.lines,
          { id: 'l2', kind: 'REFUND', pnr: 'ABRQQ11', route: 'Pune to Goa', paymentsPaise: 0, farePaise: 0, seatFarePaise: 0, couponSharePaise: 0, commissionPaise: -4_000, refundPaise: 44_000, operatorGetsPaise: -40_000, refundNo: 'RF-1' },
        ],
        platformRefunds: [{ ...statementFixture.platformRefunds[0]!, status: 'PENDING', seatIds: ['2', '3'] }],
      },
      now,
    );
    const text = pdfText(pdf);
    // A cell that wraps reads back as several lines
    const flat = text.replace(/\s*\n\s*/g, ' ');
    expect(flat).toContain('Refund paid by you');
    expect(text).toContain('- ₹440.00');
    expect(text).toContain('-₹50.00');
    expect(text).toContain('₹1,23,456.78');
    expect(text).toContain('₹1,24,571.78');
    expect(text).toContain('-₹40.00');
    expect(text).toContain('-₹400.00');
    expect(flat).toContain('Refunded by Abra ₹880.00 (not paid out yet) — not charged to you. ABRLWASZWS, seats 2, 3, RF-M8FKW3C');
    expect(text).not.toContain('Paid on');
    expect(text).not.toContain('TESTREF');
  }, 30_000);

  it('many lines split over A4 pages with the header row repeated', async () => {
    const lines = Array.from({ length: 70 }, (_, i) => ({
      ...statementFixture.lines[0]!,
      id: `l${i}`,
      pnr: `ABRP${String(i).padStart(5, '0')}`,
    }));
    const pdf = await renderSettlementStatementPdf({ ...statementFixture, lines }, now);
    keepSample('settlement-statement-ST-6002-long.pdf', pdf);
    const pages = pdfPagesText(pdf);
    expect(pages.length).toBeGreaterThanOrEqual(2);
    pages.forEach((page, i) => expect(page).toContain(`Page ${i + 1} of ${pages.length}`));
    pages.slice(1).forEach((page) => expect(page).toContain('ST-6002'));
    // Every page that carries lines starts them under the header row
    for (const page of pages) if (/ABRP\d{5}/.test(page)) expect(page).toContain('COMMISSION');
    for (const line of lines) expect(pages.join('\n')).toContain(line.pnr);
    // A4 portrait
    expect(pdf.toString('latin1')).toMatch(/\/MediaBox \[0 0 595\.28 841\.89\]/);
  }, 30_000);
});
