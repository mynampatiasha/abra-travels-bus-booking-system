import { createHousePdf, drawKeyValues, drawNotes, drawSection, drawTable, drawTitle, HOUSE, istStamp } from '../../common/pdf/abra_pdf_house';
import { readable } from '../catalogue-shared/catalogue_export_manage.service';
import { type SettlementDetailView } from './settlements_admin_manage.service';
import { cycleText } from './settlements_statements.service';

/** The two sentences every settlement statement ends with. */
export const STATEMENT_GST_NOTE = 'GST and the convenience fee are collected by Abra Travels and are not part of the operator payout.';
export const STATEMENT_RULE_NOTE = 'net = gross - commission - refunds + adjustments + carried forward.';

const STATUS_COLOR: Record<string, string> = {
  PAID: HOUSE.GREEN,
  APPROVED: HOUSE.BLUE,
  PROCESSING: HOUSE.BLUE,
  ON_HOLD: HOUSE.ORANGE,
  FAILED: HOUSE.RED,
  DRAFT: HOUSE.MUTED,
  CARRIED: HOUSE.MUTED,
};

/** The fields of a settlement the statement prints. */
export type SettlementStatementData = Pick<
  SettlementDetailView,
  | 'settlementNo'
  | 'operator'
  | 'cycleFrom'
  | 'cycleTo'
  | 'status'
  | 'mode'
  | 'paidAt'
  | 'paymentReference'
  | 'grossPaise'
  | 'commissionPaise'
  | 'refundsPaise'
  | 'adjustmentsPaise'
  | 'carriedForwardPaise'
  | 'netPaise'
  | 'lines'
  | 'platformRefunds'
>;

/**
 * One settlement as a PDF statement for the operator (and for staff), in the house style of the
 * ticket. Every figure is the one the settlement already holds: nothing is worked out here.
 */
export function renderSettlementStatementPdf(detail: SettlementStatementData, now = new Date()): Promise<Buffer> {
  const h = createHousePdf({
    title: `Abra Travels settlement statement ${detail.settlementNo}`,
    subject: `${detail.settlementNo} ${detail.operator}`,
    now,
    header: {
      subtitle: 'Settlement statement',
      refLabel: 'SETTLEMENT NO.',
      refValue: detail.settlementNo,
      status: { text: readable(detail.status).toUpperCase(), color: STATUS_COLOR[detail.status] ?? HOUSE.MUTED },
    },
  });
  const rs = h.money;

  drawTitle(h, 'Settlement statement', detail.operator);
  const facts: Array<readonly [string, string]> = [
    ['Settlement no.', detail.settlementNo],
    ['Operator', detail.operator],
    ['Cycle', cycleText(detail.cycleFrom, detail.cycleTo)],
    ['Status', readable(detail.status)],
    ['Mode', readable(detail.mode)],
  ];
  if (detail.paymentReference) {
    facts.push(['Paid on', detail.paidAt ? istStamp(detail.paidAt) : '-']);
    facts.push(['Reference', detail.paymentReference]);
  }
  drawKeyValues(h, facts, 3);

  // The operator's share of coupons, so that the gross can be followed back to the seat fare
  const couponShare = detail.lines.reduce((sum, line) => sum + line.couponSharePaise, 0);

  // --- the money: the same six rows, net payable as the totals row
  drawSection(h, 'Summary');
  drawTable(h, {
    columns: [
      { title: 'Item', width: 3 },
      { title: 'Amount', width: 1.2, align: 'right' },
    ],
    rows: [
      ...(couponShare > 0
        ? [
            { cells: ['Seat fare', rs(detail.grossPaise + couponShare)] },
            { cells: ['Coupon (your share)', `- ${rs(couponShare)}`] },
          ]
        : []),
      { cells: ['Gross (fare of these bookings, before refunds)', rs(detail.grossPaise)] },
      { cells: ['Abra commission', `- ${rs(detail.commissionPaise)}`] },
      { cells: ['Refunds you bore', `- ${rs(detail.refundsPaise)}`] },
      { cells: ['Adjustments', rs(detail.adjustmentsPaise)] },
      { cells: ['Carried forward from earlier', rs(detail.carriedForwardPaise)] },
    ],
    totals: ['Net payable', rs(detail.netPaise)],
    fontSize: 9.5,
  });

  // --- refunds Abra paid itself: not in the money above, said here so the cancelled seats are visible
  const abraRefunds = detail.platformRefunds.map((refund) => {
    const seats = refund.seatIds.length === 1 ? `seat ${refund.seatIds[0]}` : `seats ${refund.seatIds.join(', ')}`;
    const state = refund.status === 'COMPLETED' ? '' : ' (not paid out yet)';
    return `Refunded by Abra ${rs(refund.amountPaise)}${state} — not charged to you. ${refund.pnr}, ${seats}, ${refund.refundNo}`;
  });
  drawNotes(h, 'Refunds paid by Abra', abraRefunds, { accent: HOUSE.GREEN });

  // --- the lines
  drawSection(h, 'Lines');
  drawTable(h, {
    columns: [
      { title: 'Line', width: 1.38 },
      { title: 'PNR', width: 1.08 },
      { title: 'Route', width: couponShare > 0 ? 1.3 : 1.88 },
      { title: 'Fare', width: 1, align: 'right' },
      ...(couponShare > 0 ? [{ title: 'Coupon', width: 1, align: 'right' as const }] : []),
      { title: 'Commission', width: 1.06, align: 'right' },
      { title: 'Refund', width: 1, align: 'right' },
      { title: 'You get', width: 1, align: 'right' },
    ],
    rows: detail.lines.map((line) => ({
      cells: [
        line.kind === 'REFUND' ? 'Refund paid by you' : readable(line.kind),
        line.pnr,
        line.route,
        rs(line.seatFarePaise),
        ...(couponShare > 0 ? [line.couponSharePaise > 0 ? `- ${rs(line.couponSharePaise)}` : '-'] : []),
        rs(line.commissionPaise),
        rs(line.refundPaise),
        rs(line.operatorGetsPaise),
      ],
    })),
    empty: 'No lines in this settlement.',
    fontSize: 8,
  });

  drawNotes(h, 'Notes', [STATEMENT_GST_NOTE, STATEMENT_RULE_NOTE]);
  return h.finish();
}
