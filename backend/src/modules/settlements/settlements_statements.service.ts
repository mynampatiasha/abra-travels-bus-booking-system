import { Injectable } from '@nestjs/common';
import { InjectConnection, InjectModel } from '@nestjs/mongoose';
import { type Connection, type Model, Types } from 'mongoose';
import { type ClientRequestInfo } from '../../common/http/client-request-info';
import { type AuthenticatedUserActor } from '../../common/request-context/request-actor';
import { formatIndiaDate, formatIndiaDayTime } from '../../common/format/india-time';
import { CSV_BOM, cellText, csvLine, readable } from '../catalogue-shared/catalogue_export_manage.service';
import { AuditedChangeRunner } from '../rbac/services/audited-change.service';
import {
  SETTLEMENT_LINE_MODEL,
  SETTLEMENT_MODEL,
  type SettlementLineRow,
  type SettlementRow,
} from './settlements_core';
import { type SettlementDoc, SettlementsCoreService } from './settlements_admin_manage.service';
import { renderSettlementStatementPdf } from './settlement_statement_pdf';

/**
 * The words that must travel with every GST statement, in the file itself. The accountant has not
 * signed the rule off (contract C24): until the owner records that sign-off, this is a DRAFT.
 */
export const GST_DRAFT_NOTICE =
  'DRAFT - NOT ACCOUNTANT-APPROVED. Worked from stored bookings and the saved GST percent. For review only: do not file or issue invoices from this.';

export interface GstStatementRow {
  settlementNo: string;
  cycle: string;
  settlementStatus: string;
  operator: string;
  operatorGstin: string;
  kind: string;
  pnr: string;
  route: string;
  farePaise: number;
  gstCollectedPaise: number;
  convenienceFeePaise: number;
  commissionPaise: number;
  gstOnCommissionPaise: number;
  gstPct: number;
}

export interface GstStatement {
  status: 'DRAFT - NOT ACCOUNTANT-APPROVED';
  notice: string;
  cycle: string;
  generatedAt: string;
  gstPctIsFallback: boolean;
  rows: GstStatementRow[];
  totals: {
    farePaise: number;
    gstCollectedPaise: number;
    convenienceFeePaise: number;
    commissionPaise: number;
    gstOnCommissionPaise: number;
  };
}

const rupees = (paise: number): string => (paise / 100).toFixed(2);

/** A settlement cycle for people: "9 Dec 2026", or "2 Dec 2026 to 8 Dec 2026". */
export function cycleText(from: string, to: string): string {
  const a = formatIndiaDate(from);
  const b = formatIndiaDate(to);
  return !b || a === b ? a : `${a} to ${b}`;
}

/** A cycle key (YYYY-MM-DD..YYYY-MM-DD) for people; anything else unchanged. */
export function cycleKeyText(key: string): string {
  const [from, to] = key.split('..');
  return from && to ? cycleText(from, to) : key;
}

/** Line kind in the GST statement for a refund Abra paid itself (no settlement line of its own). */
export const ABRA_REFUND_KIND = 'REFUND (paid by Abra)';

@Injectable()
export class SettlementsStatementsService {
  constructor(
    @InjectConnection() private readonly connection: Connection,
    @InjectModel(SETTLEMENT_MODEL) private readonly settlements: Model<SettlementRow>,
    @InjectModel(SETTLEMENT_LINE_MODEL) private readonly lines: Model<SettlementLineRow>,
    private readonly core: SettlementsCoreService,
    private readonly changes: AuditedChangeRunner,
  ) {}

  /** The GST statement as data. `cycle` is a cycle key (YYYY-MM-DD..YYYY-MM-DD); omitted: every settlement. */
  async gstStatement(cycle: string | undefined, now = new Date()): Promise<GstStatement> {
    const settlements = await this.settlements
      .find(cycle ? { cycleKey: cycle } : {})
      .sort({ settlementNo: 1 })
      .lean<SettlementDoc[]>()
      .exec();
    const operatorIds = [...new Set(settlements.map((s) => s.operatorId.toHexString()))].map((id) => new Types.ObjectId(id));
    const operators = operatorIds.length
      ? await this.connection
          .collection<{ _id: Types.ObjectId; contact?: { gstin?: string } }>('operators')
          .find({ _id: { $in: operatorIds } })
          .toArray()
      : [];
    const gstin = new Map(operators.map((o) => [o._id.toHexString(), o.contact?.gstin ?? '']));
    const rows: GstStatementRow[] = [];
    for (const settlement of settlements) {
      const lines = await this.lines.find({ settlementId: settlement._id }).sort({ kind: 1, pnr: 1 }).lean<Array<SettlementLineRow & { _id: Types.ObjectId }>>().exec();
      for (const line of lines) {
        rows.push({
          settlementNo: settlement.settlementNo,
          cycle: settlement.cycleKey,
          settlementStatus: settlement.status,
          operator: settlement.operatorName,
          operatorGstin: gstin.get(settlement.operatorId.toHexString()) ?? '',
          kind: line.kind,
          pnr: line.pnr,
          route: line.routeText,
          farePaise: line.kind === 'BOOKING' ? line.grossPaise : -line.refundPaise,
          gstCollectedPaise: line.gstCollectedPaise,
          convenienceFeePaise: line.convenienceFeePaise,
          commissionPaise: line.commissionPaise,
          gstOnCommissionPaise: line.gstOnCommissionPaise,
          gstPct: settlement.rules.gstPct,
        });
      }
      // A refund Abra paid itself has no settlement line, but the fare it gave back was not kept:
      // a negative fare row, so the fare total is what the customers really kept
      const abraRefunds = await this.core.platformRefundsOf(
        lines.filter((l) => l.kind === 'BOOKING').map((l) => l.bookingId),
        true,
      );
      const routeOf = new Map(lines.map((l) => [l.pnr, l.routeText]));
      for (const refund of abraRefunds) {
        rows.push({
          settlementNo: settlement.settlementNo,
          cycle: settlement.cycleKey,
          settlementStatus: settlement.status,
          operator: settlement.operatorName,
          operatorGstin: gstin.get(settlement.operatorId.toHexString()) ?? '',
          kind: ABRA_REFUND_KIND,
          pnr: refund.pnr,
          route: routeOf.get(refund.pnr) ?? '',
          farePaise: -refund.farePaise,
          gstCollectedPaise: 0,
          convenienceFeePaise: 0,
          commissionPaise: 0,
          gstOnCommissionPaise: 0,
          gstPct: settlement.rules.gstPct,
        });
      }
    }
    const sum = (pick: (row: GstStatementRow) => number) => rows.reduce((total, row) => total + pick(row), 0);
    return {
      status: 'DRAFT - NOT ACCOUNTANT-APPROVED',
      notice: GST_DRAFT_NOTICE,
      cycle: cycle ?? 'all cycles',
      generatedAt: now.toISOString(),
      gstPctIsFallback: settlements.some((s) => s.rules.gstPctIsFallback),
      rows,
      totals: {
        farePaise: sum((r) => r.farePaise),
        gstCollectedPaise: sum((r) => r.gstCollectedPaise),
        convenienceFeePaise: sum((r) => r.convenienceFeePaise),
        commissionPaise: sum((r) => r.commissionPaise),
        gstOnCommissionPaise: sum((r) => r.gstOnCommissionPaise),
      },
    };
  }

  /** The statement as a CSV whose first row says it is a draft; the download is audited. */
  async gstStatementFile(
    actor: AuthenticatedUserActor,
    client: ClientRequestInfo,
    cycle: string | undefined,
  ): Promise<{ fileName: string; body: Buffer; statement: GstStatement }> {
    const statement = await this.gstStatement(cycle);
    const out: string[] = [
      csvLine([statement.notice]),
      csvLine([`Cycle: ${cycleKeyText(statement.cycle)}`, `Generated: ${formatIndiaDayTime(statement.generatedAt)} IST`, statement.gstPctIsFallback ? 'GST percent: fallback 18% was used (Payout and fees not saved)' : '']),
      csvLine([
        'Settlement', 'Cycle', 'Settlement status', 'Operator', 'Operator GSTIN', 'Line', 'PNR', 'Route',
        'Fare (Rs, incl. commission; refunds negative)', 'GST collected from customer (Rs)', 'Convenience fee (Rs)',
        'Commission (Rs, reversals negative)', 'GST on commission (Rs)', 'GST percent used',
      ]),
    ];
    for (const row of statement.rows) {
      out.push(
        csvLine(
          [
            row.settlementNo, cycleKeyText(row.cycle), readable(row.settlementStatus), row.operator, row.operatorGstin, row.kind, row.pnr, row.route,
            rupees(row.farePaise), rupees(row.gstCollectedPaise), rupees(row.convenienceFeePaise), rupees(row.commissionPaise),
            rupees(row.gstOnCommissionPaise), String(row.gstPct),
          ].map(cellText),
        ),
      );
    }
    const t = statement.totals;
    out.push(csvLine(['TOTAL', '', '', '', '', '', '', '', rupees(t.farePaise), rupees(t.gstCollectedPaise), rupees(t.convenienceFeePaise), rupees(t.commissionPaise), rupees(t.gstOnCommissionPaise), '']));
    out.push(csvLine([statement.notice]));
    await this.changes.run<{ _id: Types.ObjectId }>({
      actor,
      client,
      action: 'gst-statement.downloaded',
      entityType: 'gst_statement',
      before: {},
      apply: () => Promise.resolve({ _id: new Types.ObjectId() }),
      describe: () => ({ cycle: statement.cycle, rows: statement.rows.length, status: statement.status }),
    });
    return {
      fileName: `gst-statement-DRAFT-${(cycle ?? 'all').replace(/\.\./g, '_to_')}.csv`,
      body: Buffer.from(CSV_BOM + out.join('\r\n') + '\r\n', 'utf8'),
      statement,
    };
  }

  /** One settlement as a PDF statement for the operator (and for staff), in the house style of the ticket. */
  async statementPdf(id: string, onlyOperator?: Types.ObjectId): Promise<{ fileName: string; body: Buffer }> {
    const detail = await this.core.detail(id, onlyOperator);
    return { fileName: `${detail.settlementNo}-statement.pdf`, body: await renderSettlementStatementPdf(detail) };
  }
}
