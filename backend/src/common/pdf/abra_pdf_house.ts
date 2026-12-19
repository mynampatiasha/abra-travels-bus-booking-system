import PDFDocument from 'pdfkit';
import { toIndiaTime } from '../format/india-time';
import { ABRA_LOGO_PNG_BASE64 } from '../../modules/tickets/ticket_logo';
import { registerIndianFonts, type RegisteredPdfFonts } from './pdf_fonts';

/*
 * The Abra Travels house style for every PDF the platform makes, taken from the customer ticket:
 * the navy header band with the logo on a white tile and a sky-blue rule, the document reference
 * on the right, a small key-value block, real tables (navy header row, light borders, right-aligned
 * amounts, a totals row, the header row repeated on every page), a notes section, and a footer on
 * every page with the company line, the time it was made (IST, 24-hour) and "Page X of Y".
 *
 * Only the look lives here: every document passes in its own words and figures, already worked out.
 */

type Doc = InstanceType<typeof PDFDocument>;

export const HOUSE = {
  NAVY: '#12304A',
  BLUE: '#1677C8',
  SKY: '#36BDF5',
  INK: '#0F2233',
  MUTED: '#5C6F82',
  LINE: '#D9E2EA',
  SOFT: '#F2F7FB',
  TOTAL: '#E4EEF6',
  GREEN: '#1B8A5A',
  ORANGE: '#F28C28',
  RED: '#DC2626',
  ON_NAVY: '#B9D3E8',
} as const;

/** The company line printed in every footer. */
export const HOUSE_COMPANY_LINE = 'Abra Travels  ·  Bus ticket booking platform  ·  Computer-generated document, no signature needed';

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/** Digits grouped the Indian way: 1234567 -> "12,34,567". */
export function groupIndian(digits: string): string {
  if (digits.length <= 3) return digits;
  const head = digits.slice(0, -3).replace(/\B(?=(\d{2})+(?!\d))/g, ',');
  return `${head},${digits.slice(-3)}`;
}

/**
 * Paise as rupees with the ₹ sign, Indian grouping and two decimals: 176000 -> "₹1,760.00",
 * -4000 -> "-₹40.00". Without a font that has the ₹ glyph, "Rs " is the only honest fallback.
 */
export function inr(paise: number, hasRupeeGlyph = true): string {
  const abs = Math.round(Math.abs(paise));
  const whole = groupIndian(Math.floor(abs / 100).toString());
  const rest = (abs % 100).toString().padStart(2, '0');
  return `${paise < 0 && abs > 0 ? '-' : ''}${hasRupeeGlyph ? '₹' : 'Rs '}${whole}.${rest}`;
}

/** An instant in India time, 24-hour: "18 Dec 2026, 14:05 IST". */
export function istStamp(instant: Date | string): string {
  const ist = toIndiaTime(instant);
  const hh = String(ist.getUTCHours()).padStart(2, '0');
  const mm = String(ist.getUTCMinutes()).padStart(2, '0');
  return `${ist.getUTCDate()} ${MONTHS[ist.getUTCMonth()]} ${ist.getUTCFullYear()}, ${hh}:${mm} IST`;
}

export interface HouseHeader {
  /** Under "Abra Travels" in the band, e.g. "Settlement statement". */
  subtitle: string;
  /** The small caps label over the reference on the right, e.g. "SETTLEMENT NO.". */
  refLabel: string;
  refValue: string;
  /** A pill under the reference. */
  status?: { text: string; color: string };
}

export interface HousePdfOptions {
  /** PDF metadata title. */
  title: string;
  subject?: string;
  layout?: 'portrait' | 'landscape';
  header: HouseHeader;
  /** When the document was made (the footer prints it). Defaults to now. */
  now?: Date;
  /** Words of the document's own printed after the generated time in the footer. */
  footerNote?: string;
}

export interface HousePdf {
  doc: Doc;
  fonts: RegisteredPdfFonts;
  /** The page width and height. */
  W: number;
  H: number;
  left: number;
  right: number;
  inner: number;
  /** The drawing cursor. */
  y: number;
  /** Lowest y the body may reach: below it is the footer. */
  readonly bottom: number;
  /** Money in the house format, with the ₹ glyph when the font has it. */
  money: (paise: number) => string;
  /** Starts a new page (with the slim continuation band) when `height` does not fit below the cursor. */
  ensure: (height: number) => boolean;
  newPage: () => void;
  /** Draws the footer on every page and closes the document. */
  finish: () => Promise<Buffer>;
}

const MARGIN = 40;
const FIRST_BAND = 92;
const NEXT_BAND = 44;
const FOOTER_H = 40;

function drawLogoTile(doc: Doc, x: number, y: number, size: number): void {
  doc.save().roundedRect(x, y, size, size, size * 0.23).fill('#FFFFFF').restore();
  const pad = size * 0.08;
  try {
    doc.image(Buffer.from(ABRA_LOGO_PNG_BASE64, 'base64'), x + pad, y + pad, { fit: [size - pad * 2, size - pad * 2], align: 'center', valign: 'center' });
  } catch {
    // The tile stays; the words beside it still name the company
  }
}

export function createHousePdf(options: HousePdfOptions): HousePdf {
  const layout = options.layout ?? 'portrait';
  const doc = new PDFDocument({
    size: 'A4',
    layout,
    margin: 0,
    bufferPages: true,
    info: { Title: options.title, Author: 'Abra Travels', Subject: options.subject ?? options.title },
  });
  const chunks: Buffer[] = [];
  doc.on('data', (chunk: Buffer) => chunks.push(chunk));
  const finished = new Promise<Buffer>((resolve, reject) => {
    doc.on('end', () => resolve(Buffer.concat(chunks)));
    doc.on('error', reject);
  });
  const fonts = registerIndianFonts(doc);
  const W = doc.page.width;
  const H = doc.page.height;
  const left = MARGIN;
  const right = W - MARGIN;
  const { header } = options;
  const now = options.now ?? new Date();

  // --- the first page: the ticket's band
  doc.rect(0, 0, W, FIRST_BAND).fill(HOUSE.NAVY);
  doc.rect(0, FIRST_BAND, W, 4).fill(HOUSE.SKY);
  drawLogoTile(doc, left, 20, 52);
  doc.fillColor('#FFFFFF').font(fonts.bold).fontSize(20).text('Abra Travels', left + 66, 28, { lineBreak: false });
  doc.font(fonts.regular).fontSize(10).fillColor(HOUSE.ON_NAVY).text(header.subtitle, left + 66, 54, { lineBreak: false });
  doc.font(fonts.bold).fontSize(9).fillColor(HOUSE.ON_NAVY).text(header.refLabel, right - 240, 26, { width: 240, align: 'right', lineBreak: false });
  doc.font(fonts.fontForText(header.refValue, true)).fontSize(20).fillColor('#FFFFFF').text(header.refValue, right - 240, 42, { width: 240, align: 'right', lineBreak: false, ellipsis: true });
  if (header.status) {
    doc.font(fonts.bold).fontSize(8);
    const pillW = Math.max(92, doc.widthOfString(header.status.text) + 20);
    doc.save().roundedRect(right - pillW, 70, pillW, 16, 8).fill(header.status.color).restore();
    doc.font(fonts.bold).fontSize(8).fillColor('#FFFFFF').text(header.status.text, right - pillW, 74, { width: pillW, align: 'center', lineBreak: false });
  }

  const house: HousePdf = {
    doc,
    fonts,
    W,
    H,
    left,
    right,
    inner: right - left,
    y: FIRST_BAND + 22,
    bottom: H - FOOTER_H - 14,
    money: (paise) => inr(paise, fonts.hasIndianSupport),
    ensure: (height) => {
      if (house.y + height <= house.bottom) return false;
      house.newPage();
      return true;
    },
    newPage: () => {
      doc.addPage({ size: 'A4', layout, margin: 0 });
      // A slim band: the logo, the company, the document and its reference
      doc.rect(0, 0, W, NEXT_BAND).fill(HOUSE.NAVY);
      doc.rect(0, NEXT_BAND, W, 3).fill(HOUSE.SKY);
      drawLogoTile(doc, left, 7, 30);
      doc.font(fonts.bold).fontSize(12).fillColor('#FFFFFF').text('Abra Travels', left + 40, 10, { lineBreak: false });
      doc.font(fonts.regular).fontSize(8).fillColor(HOUSE.ON_NAVY).text(header.subtitle, left + 40, 27, { lineBreak: false });
      doc.font(fonts.fontForText(header.refValue, true)).fontSize(11).fillColor('#FFFFFF').text(header.refValue, right - 240, 16, { width: 240, align: 'right', lineBreak: false, ellipsis: true });
      house.y = NEXT_BAND + 16;
    },
    finish: () => {
      const range = doc.bufferedPageRange();
      const stamp = `Generated ${istStamp(now)}${options.footerNote ? `  ·  ${options.footerNote}` : ''}`;
      for (let i = range.start; i < range.start + range.count; i++) {
        doc.switchToPage(i);
        const top = H - FOOTER_H;
        doc.rect(0, top, W, FOOTER_H).fill(HOUSE.SOFT);
        doc.rect(0, top, W, 0.8).fill(HOUSE.LINE);
        doc.font(fonts.regular).fontSize(7.5).fillColor(HOUSE.MUTED);
        doc.text(HOUSE_COMPANY_LINE, left, top + 10, { width: right - left - 90, lineBreak: false, ellipsis: true });
        doc.text(stamp, left, top + 22, { width: right - left - 90, lineBreak: false, ellipsis: true });
        doc.font(fonts.bold).fontSize(8).fillColor(HOUSE.INK).text(`Page ${i - range.start + 1} of ${range.count}`, right - 90, top + 15, { width: 90, align: 'right', lineBreak: false });
      }
      doc.end();
      return finished;
    },
  };
  return house;
}

// ===== building blocks =====

/** The document title (and a line under it), where the body starts. */
export function drawTitle(h: HousePdf, title: string, subtitle?: string): void {
  const { doc, fonts } = h;
  doc.font(fonts.fontForText(title, true)).fontSize(16).fillColor(HOUSE.INK).text(title, h.left, h.y, { width: h.inner, lineBreak: false, ellipsis: true });
  h.y += 22;
  if (subtitle) {
    doc.font(fonts.fontForText(subtitle)).fontSize(9.5).fillColor(HOUSE.MUTED).text(subtitle, h.left, h.y, { width: h.inner });
    h.y = doc.y + 4;
  }
  h.y += 6;
}

/** A section heading with the blue accent the ticket uses for its icons. */
export function drawSection(h: HousePdf, title: string, keepWith = 60): void {
  h.ensure(24 + keepWith);
  const { doc, fonts } = h;
  doc.save().roundedRect(h.left, h.y + 1, 4, 13, 2).fill(HOUSE.BLUE).restore();
  doc.font(fonts.bold).fontSize(11).fillColor(HOUSE.INK).text(title, h.left + 12, h.y + 1, { lineBreak: false });
  h.y += 22;
}

/** A small block of label and value pairs, `columns` across, in the ticket's soft panel. */
export function drawKeyValues(h: HousePdf, pairs: ReadonlyArray<readonly [string, string]>, columns = 3): void {
  if (pairs.length === 0) return;
  const { doc, fonts } = h;
  const rows = Math.ceil(pairs.length / columns);
  const cellH = 32;
  const height = rows * cellH + 12;
  h.ensure(height);
  const colW = h.inner / columns;
  doc.save().roundedRect(h.left, h.y, h.inner, height, 8).fill(HOUSE.SOFT).restore();
  pairs.forEach(([label, value], index) => {
    const x = h.left + (index % columns) * colW + 12;
    const y = h.y + 8 + Math.floor(index / columns) * cellH;
    doc.font(fonts.bold).fontSize(7).fillColor(HOUSE.MUTED).text(label.toUpperCase(), x, y, { width: colW - 20, lineBreak: false, ellipsis: true });
    doc.font(fonts.fontForText(value, true)).fontSize(10).fillColor(HOUSE.INK).text(value || '-', x, y + 11, { width: colW - 20, lineBreak: false, ellipsis: true });
  });
  h.y += height + 16;
}

export interface HouseColumn {
  title: string;
  /** Share of the table width (any units; they are scaled to the width). */
  width: number;
  align?: 'left' | 'center' | 'right';
}

export interface HouseRow {
  cells: readonly string[];
  bold?: boolean;
  /** Colour of the text of the whole row. */
  color?: string;
}

export interface HouseTable {
  columns: readonly HouseColumn[];
  rows: readonly HouseRow[];
  /** The totals row, drawn bold on a tinted band under a navy rule. */
  totals?: readonly string[];
  /** Shown in one row when there are no rows. */
  empty?: string;
  fontSize?: number;
}

/**
 * A real table: navy header row, alternate row shading, light borders, cells that wrap, right-aligned
 * amounts. A row that does not fit goes to the next page, and the header row is drawn again there.
 */
export function drawTable(h: HousePdf, table: HouseTable): void {
  const { doc, fonts } = h;
  const size = table.fontSize ?? 8.5;
  const pad = 6;
  const totalWeight = table.columns.reduce((sum, c) => sum + c.width, 0);
  const widths = table.columns.map((c) => (c.width / totalWeight) * h.inner);
  const headH = 20;

  const fontOf = (text: string, bold: boolean) => fonts.fontForText(text, bold);
  const rowHeight = (cells: readonly string[], bold: boolean): number => {
    let max = size * 1.25;
    cells.forEach((cell, i) => {
      doc.font(fontOf(cell, bold)).fontSize(size);
      max = Math.max(max, doc.heightOfString(cell || '-', { width: (widths[i] ?? 0) - pad * 2 }));
    });
    return max + 10;
  };

  let segmentTop = 0;
  const closeSegment = () => {
    doc.save().lineWidth(0.8).strokeColor(HOUSE.LINE).rect(h.left, segmentTop, h.inner, h.y - segmentTop).stroke().restore();
  };
  const drawHead = () => {
    segmentTop = h.y;
    doc.save().rect(h.left, h.y, h.inner, headH).fill(HOUSE.NAVY).restore();
    let x = h.left;
    table.columns.forEach((col, i) => {
      // A header that is wider than its column shrinks a little rather than losing letters
      const title = col.title.toUpperCase();
      let headSize = 7.5;
      while (headSize > 6 && doc.font(fonts.bold).fontSize(headSize).widthOfString(title) > (widths[i] ?? 0) - pad * 2) headSize -= 0.25;
      doc.font(fonts.bold).fontSize(headSize).fillColor('#FFFFFF').text(title, x + pad, h.y + 6.5, {
        width: (widths[i] ?? 0) - pad * 2,
        align: col.align ?? 'left',
        lineBreak: false,
        ellipsis: true,
      });
      x += widths[i] ?? 0;
    });
    h.y += headH;
  };
  const drawCells = (cells: readonly string[], bold: boolean, color: string, rowH: number) => {
    let x = h.left;
    table.columns.forEach((col, i) => {
      const cell = cells[i] ?? '';
      doc.font(fontOf(cell, bold)).fontSize(size).fillColor(color).text(cell, x + pad, h.y + 5, {
        width: (widths[i] ?? 0) - pad * 2,
        height: rowH - 6,
        align: col.align ?? 'left',
      });
      x += widths[i] ?? 0;
    });
  };

  h.ensure(headH + rowHeight(table.rows[0]?.cells ?? [table.empty ?? ''], false) + 4);
  drawHead();
  if (table.rows.length === 0 && table.empty) {
    const rowH = 30;
    doc.font(fonts.regular).fontSize(size + 0.5).fillColor(HOUSE.MUTED).text(table.empty, h.left, h.y + 10, { width: h.inner, align: 'center', lineBreak: false });
    h.y += rowH;
  }
  table.rows.forEach((row, index) => {
    const rowH = rowHeight(row.cells, !!row.bold);
    if (h.y + rowH > h.bottom) {
      closeSegment();
      h.newPage();
      drawHead();
    }
    if (index % 2 === 1) doc.save().rect(h.left, h.y, h.inner, rowH).fill(HOUSE.SOFT).restore();
    if (index > 0) doc.save().lineWidth(0.5).strokeColor(HOUSE.LINE).moveTo(h.left, h.y).lineTo(h.right, h.y).stroke().restore();
    drawCells(row.cells, !!row.bold, row.color ?? HOUSE.INK, rowH);
    h.y += rowH;
  });
  if (table.totals) {
    const rowH = rowHeight(table.totals, true);
    if (h.y + rowH > h.bottom) {
      closeSegment();
      h.newPage();
      drawHead();
    }
    doc.save().rect(h.left, h.y, h.inner, rowH).fill(HOUSE.TOTAL).restore();
    doc.save().lineWidth(1.2).strokeColor(HOUSE.NAVY).moveTo(h.left, h.y).lineTo(h.right, h.y).stroke().restore();
    drawCells(table.totals, true, HOUSE.INK, rowH);
    h.y += rowH;
  }
  closeSegment();
  h.y += 16;
}

/** A notes panel: a heading and short paragraphs, each with a bullet; the panel splits over pages. */
export function drawNotes(h: HousePdf, title: string, notes: readonly string[], options: { accent?: string } = {}): void {
  if (notes.length === 0) return;
  const { doc, fonts } = h;
  const accent = options.accent ?? HOUSE.BLUE;
  const size = 8.5;
  const textW = h.inner - 34;
  const heightOf = (note: string) => {
    doc.font(fonts.fontForText(note)).fontSize(size);
    return doc.heightOfString(note, { width: textW });
  };
  drawSection(h, title, heightOf(notes[0] ?? '') + 16);
  let top = h.y;
  let y = h.y + 8;
  const closePanel = (bottomY: number) => {
    doc.save().lineWidth(0.8).strokeColor(HOUSE.LINE).roundedRect(h.left, top, h.inner, bottomY - top, 6).stroke().restore();
    doc.save().rect(h.left, top + 6, 3, bottomY - top - 12).fill(accent).restore();
  };
  for (const note of notes) {
    const height = heightOf(note);
    if (y + height + 8 > h.bottom) {
      closePanel(y + 2);
      h.newPage();
      top = h.y;
      y = h.y + 8;
    }
    doc.save().circle(h.left + 17, y + size * 0.62, 1.8).fill(accent).restore();
    doc.font(fonts.fontForText(note)).fontSize(size).fillColor(HOUSE.INK).text(note, h.left + 26, y, { width: textW });
    y += height + 6;
  }
  closePanel(y + 2);
  h.y = y + 18;
}
