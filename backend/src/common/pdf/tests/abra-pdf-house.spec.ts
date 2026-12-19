import { createRequire } from 'node:module';
import * as path from 'node:path';
import { createHousePdf, drawKeyValues, drawNotes, drawTable, drawTitle, groupIndian, inr, istStamp } from '../abra_pdf_house';
import { pdfPageCount, pdfPagesText, pdfText } from './pdf_text';

/*
 * The house style every Abra PDF uses: money, time, the ₹ glyph in the embedded font, tables that
 * repeat their header row on every page, and the "Page X of Y" footer.
 */

const now = new Date('2026-12-18T08:35:00Z'); // 14:05 IST

describe('the house money and time formats', () => {
  it('rupees with the ₹ sign, Indian grouping and two decimals', () => {
    expect(inr(176_000)).toBe('₹1,760.00');
    expect(inr(16_000)).toBe('₹160.00');
    expect(inr(0)).toBe('₹0.00');
    expect(inr(5)).toBe('₹0.05');
    expect(inr(12_345_678_90)).toBe('₹1,23,45,678.90');
    expect(inr(-4_000)).toBe('-₹40.00');
    expect(inr(176_000, false)).toBe('Rs 1,760.00');
    expect(groupIndian('100000')).toBe('1,00,000');
    expect(groupIndian('999')).toBe('999');
  });

  it('times in India, 24-hour', () => {
    expect(istStamp(now)).toBe('18 Dec 2026, 14:05 IST');
    expect(istStamp('2026-12-09T18:45:00Z')).toBe('10 Dec 2026, 00:15 IST');
  });

  it('the bundled Noto Sans fonts have the ₹ glyph', () => {
    const fontkit = createRequire(require.resolve('pdfkit'))('fontkit') as {
      openSync(file: string): { hasGlyphForCodePoint(code: number): boolean };
    };
    for (const file of ['NotoSans-Regular.ttf', 'NotoSans-Bold.ttf']) {
      const font = fontkit.openSync(path.resolve(__dirname, '../../../assets/fonts', file));
      expect(font.hasGlyphForCodePoint(0x20b9)).toBe(true);
    }
  });
});

describe('a house PDF', () => {
  it('prints ₹ amounts that read back, and the footer on every page', async () => {
    const h = createHousePdf({ title: 'Test', now, header: { subtitle: 'Test document', refLabel: 'NO.', refValue: 'T-1' } });
    drawTitle(h, 'Test document');
    drawKeyValues(h, [['Operator', 'Asha'], ['Status', 'Paid']]);
    drawTable(h, {
      columns: [{ title: 'Item', width: 3 }, { title: 'Amount', width: 1, align: 'right' }],
      rows: [{ cells: ['Gross', h.money(176_000)] }],
      totals: ['Net payable', h.money(160_000)],
    });
    drawNotes(h, 'Notes', ['net = gross - commission - refunds + adjustments + carried forward.']);
    const pdf = await h.finish();
    const text = pdfText(pdf);
    expect(pdf.subarray(0, 5).toString('latin1')).toBe('%PDF-');
    expect(text).toContain('₹1,760.00');
    expect(text).toContain('₹1,600.00');
    expect(text).toContain('Net payable');
    expect(text).toContain('net = gross - commission - refunds + adjustments + carried forward.');
    expect(text).toContain('Generated 18 Dec 2026, 14:05 IST');
    expect(text).toContain('Page 1 of 1');
    expect(text).not.toContain('Rs ');
    expect(pdfPageCount(pdf)).toBe(1);
  }, 30_000);

  it('a long table goes over pages and repeats its header row on each', async () => {
    const h = createHousePdf({ title: 'Long', now, header: { subtitle: 'Long', refLabel: 'NO.', refValue: 'L-1' } });
    drawTable(h, {
      columns: [{ title: 'PNR', width: 1 }, { title: 'You get', width: 1, align: 'right' }],
      rows: Array.from({ length: 90 }, (_, i) => ({ cells: [`ABR${String(i).padStart(6, '0')}`, h.money(i * 100)] })),
      totals: ['Total', h.money(400_500)],
    });
    const pdf = await h.finish();
    const pages = pdfPagesText(pdf);
    expect(pages.length).toBeGreaterThanOrEqual(3);
    pages.forEach((page, i) => {
      expect(page).toContain('YOU GET');
      expect(page).toContain(`Page ${i + 1} of ${pages.length}`);
    });
    const all = pages.join('\n');
    for (let i = 0; i < 90; i++) expect(all).toContain(`ABR${String(i).padStart(6, '0')}`);
    expect(all).toContain('₹4,005.00');
  }, 30_000);
});
