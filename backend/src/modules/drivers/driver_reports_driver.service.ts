import { Injectable } from '@nestjs/common';
import { InjectModel } from '@nestjs/mongoose';
import { type Model, Types } from 'mongoose';
import { ApiException } from '../../common/errors/api-exception';
import { type AuthenticatedUserActor } from '../../common/request-context/request-actor';
import { TransactionRunner } from '../../database/transaction-runner.service';
import { OutboxService } from '../../events/outbox.service';
import { AuditLogService } from '../audit-logs/services/audit-log.service';
import { BOOKING_MODEL, type BookingRow } from '../bookings/bookings_customer.service';
import { EffectivePermissionsService } from '../rbac/services/effective-permissions.service';
import { TRIP_MODEL, type Trip } from '../trips/schemas/trip.schema';
import { USER_MODEL, type User } from '../users/schemas/user.schema';
import {
  addDaysStr,
  addMonthsStr,
  computeDriverSnapshot,
  computeReportDueAt,
  istDateString,
  istMonthStart,
  istWeekMonday,
  isValidYmd,
} from './driver_reports_snapshot';
import { mergeDefaultReportTypes } from './driver_rules_effective';
import { type SubmitReportDto } from './dto/driver_rules.dto';
import { DRIVER_REPORT_MODEL, type DriverReport } from './schemas/driver-report.schema';
import { DRIVER_RULE_MODEL, type DriverRule } from './schemas/driver-rule.schema';
import { RULE_DEFAULT_MODEL, type RuleDefault } from './schemas/rule-default.schema';
import { DEFAULT_REPORTS, type ReportType } from './schemas/rule-item.types';
import { TRIP_CHECK_MODEL, type TripCheck } from './schemas/trip-check.schema';
import { crewIdsOfUser, crewTripFilter } from './driver_identity';

@Injectable()
export class DriverReportsDriverService {
  constructor(
    @InjectModel(DRIVER_REPORT_MODEL) private readonly driverReports: Model<DriverReport>,
    @InjectModel(DRIVER_RULE_MODEL) private readonly driverRules: Model<DriverRule>,
    @InjectModel(RULE_DEFAULT_MODEL) private readonly ruleDefaults: Model<RuleDefault>,
    @InjectModel(TRIP_MODEL) private readonly trips: Model<Trip>,
    @InjectModel(BOOKING_MODEL) private readonly bookings: Model<BookingRow>,
    @InjectModel(TRIP_CHECK_MODEL) private readonly tripChecks: Model<TripCheck>,
    @InjectModel(USER_MODEL) private readonly users: Model<User>,
    private readonly outbox: OutboxService,
    private readonly audit: AuditLogService,
    private readonly permissions: EffectivePermissionsService,
    private readonly transactions: TransactionRunner,
  ) {}

  private async getDriverContext(driverId: string): Promise<{ driver: User & { _id: Types.ObjectId }; operatorId: Types.ObjectId }> {
    if (!Types.ObjectId.isValid(driverId)) {
      throw new ApiException('PERMISSION_DENIED', 'Invalid captain ID.');
    }
    const dOid = new Types.ObjectId(driverId);
    const driver = await this.users.findById(dOid).lean<User & { _id: Types.ObjectId }>().exec();
    if (!driver) {
      throw new ApiException('PERMISSION_DENIED', 'Captain user not found.');
    }

    let operatorId = driver.operatorId;
    if (!operatorId) {
      const trip = await this.trips
        .findOne(crewTripFilter(await crewIdsOfUser(this.trips.db, dOid)))
        .lean<Trip>()
        .exec();
      if (trip?.operatorId) {
        operatorId = trip.operatorId;
      }
    }

    return {
      driver,
      operatorId: operatorId ?? new Types.ObjectId(),
    };
  }

  private async getReportTypes(operatorId?: Types.ObjectId): Promise<ReportType[]> {
    if (operatorId) {
      const opRules = await this.driverRules.findOne({ operatorId }).lean<DriverRule>().exec();
      if (opRules && opRules.reports && opRules.reports.length) {
        return mergeDefaultReportTypes(opRules.reports, opRules.deletedReportIds);
      }
    }
    const def = await this.ruleDefaults.findOne().lean<RuleDefault>().exec();
    return mergeDefaultReportTypes(def?.reports ?? DEFAULT_REPORTS, def?.deletedReportIds);
  }

  /** The report types this driver's company asks for (daily, weekly and the "when it happens" ones). */
  async getReportTypesFor(driverId: string) {
    const { operatorId } = await this.getDriverContext(driverId);
    const types = await this.getReportTypes(operatorId);
    return types.filter((r) => r.active);
  }

  async getDueReports(driverId: string) {
    const { driver, operatorId } = await this.getDriverContext(driverId);
    const driverName = driver.name || driver.email || 'Captain';

    const reportTypes = await this.getReportTypes(operatorId);
    const now = new Date();

    const dueList: Array<{
      key: string;
      type: ReportType;
      period: string;
      label: string;
      due: Date;
      report: DriverReport | null;
      state: 'DUE' | 'OVERDUE' | 'SUBMITTED' | 'APPROVED' | 'RETURNED' | 'DRAFT';
    }> = [];

    const pastDays = new Date(now.getTime() - 7 * 86_400_000);
    const myIds = await crewIdsOfUser(this.trips.db, driver._id);
    const driverTrips = await this.trips
      .find({
        $or: [{ driverId: { $in: myIds } }, { driver: driverName }],
        status: { $nin: ['CANCELLED', 'DRAFT'] },
        departureAt: { $gte: pastDays, $lte: now },
      })
      .lean<Trip[]>()
      .exec();

    const existingReports = await this.driverReports
      .find({
        $or: [{ driverId: driver._id }, { driver: driverName }],
      })
      .lean<DriverReport[]>()
      .exec();

    const findExisting = (typeId: string, period: string) =>
      existingReports.find((r) => r.typeId === typeId && r.period === period);

    // A captain does not owe reports for weeks and months that ended before they joined
    const joinedAt = (driver as { createdAt?: Date }).createdAt;
    const joinedIst = joinedAt ? istDateString(new Date(joinedAt)) : '';

    const todayIst = istDateString(now);
    const thisMondayIst = istWeekMonday(now);
    const thisMonthIst = istMonthStart(now);

    for (const rt of reportTypes.filter((r) => r.active && r.freq === 'DAILY')) {
      for (let k = 0; k <= 3; k++) {
        const ds = addDaysStr(todayIst, -k);
        const hadTrip = driverTrips.some(
          (t) => t.departureAt && istDateString(new Date(t.departureAt)) === ds,
        );
        if (!hadTrip && k > 0) continue;

        const due = computeReportDueAt(ds, rt);
        const rep = findExisting(rt.id, ds);
        const isLate = now.getTime() > due.getTime();

        const state: any = rep ? rep.status : isLate ? 'OVERDUE' : 'DUE';
        dueList.push({
          key: `${rt.id}|${ds}`,
          type: rt,
          period: ds,
          label: new Date(`${ds}T00:00:00.000Z`).toLocaleDateString('en-IN', {
            weekday: 'short',
            day: 'numeric',
            month: 'short',
            timeZone: 'UTC',
          }),
          due,
          report: rep ?? null,
          state,
        });
      }
    }

    for (const rt of reportTypes.filter((r) => r.active && r.freq === 'WEEKLY')) {
      for (let k = 0; k <= 1; k++) {
        const weekKey = addDaysStr(thisMondayIst, -k * 7);

        const rep = findExisting(rt.id, weekKey);
        if (!rep && addDaysStr(weekKey, 7) <= joinedIst) continue;
        const due = computeReportDueAt(weekKey, rt);
        const isLate = now.getTime() > due.getTime();

        const state: any = rep ? rep.status : isLate ? 'OVERDUE' : 'DUE';
        dueList.push({
          key: `${rt.id}|${weekKey}`,
          type: rt,
          period: weekKey,
          label: `Week of ${new Date(`${weekKey}T00:00:00.000Z`).toLocaleDateString('en-IN', {
            day: 'numeric',
            month: 'short',
            timeZone: 'UTC',
          })}`,
          due,
          report: rep ?? null,
          state,
        });
      }
    }

    for (const rt of reportTypes.filter((r) => r.active && r.freq === 'MONTHLY')) {
      for (let k = 0; k <= 1; k++) {
        const monthKey = addMonthsStr(thisMonthIst, -k);
        if (monthKey < '2026-12-01') continue;

        const rep = findExisting(rt.id, monthKey);
        if (!rep && addMonthsStr(monthKey, 1) <= joinedIst) continue;
        const due = computeReportDueAt(monthKey, rt);
        const isLate = now.getTime() > due.getTime();

        const state: any = rep ? rep.status : isLate ? 'OVERDUE' : 'DUE';
        dueList.push({
          key: `${rt.id}|${monthKey}`,
          type: rt,
          period: monthKey,
          label: new Date(`${monthKey}T00:00:00.000Z`).toLocaleDateString('en-IN', {
            month: 'long',
            year: 'numeric',
            timeZone: 'UTC',
          }),
          due,
          report: rep ?? null,
          state,
        });
      }
    }

    const dueCount = dueList.filter((x) => x.state === 'DUE' || x.state === 'OVERDUE' || x.state === 'RETURNED').length;
    const overdueCount = dueList.filter((x) => x.state === 'OVERDUE').length;

    return {
      dueCount,
      overdueCount,
      dueList,
    };
  }

  async getReportPreview(driverId: string, typeId: string, period: string) {
    const { driver, operatorId } = await this.getDriverContext(driverId);
    const driverName = driver.name || driver.email || 'Captain';

    const reportTypes = await this.getReportTypes(operatorId);
    const rt: ReportType = reportTypes.find((r) => r.id === typeId) ?? {
      id: typeId,
      name:
        typeId === 'daily'
          ? 'Daily report'
          : typeId === 'weekly'
            ? 'Weekly report'
            : typeId === 'monthly'
              ? 'Monthly report'
              : 'Report',
      freq: typeId === 'weekly' ? 'WEEKLY' : typeId === 'monthly' ? 'MONTHLY' : 'DAILY',
      fields: [],
      active: true,
    };

    const normalizedPeriod =
      isValidYmd(period) && rt.freq === 'WEEKLY'
        ? istWeekMonday(period)
        : isValidYmd(period) && rt.freq === 'MONTHLY'
          ? istMonthStart(period)
          : period;

    const snapshot = await computeDriverSnapshot({
      operatorId,
      driverId: driver._id,
      driverName,
      freq: rt.freq,
      period: normalizedPeriod,
      tripsModel: this.trips,
      bookingsModel: this.bookings,
      tripChecksModel: this.tripChecks,
    });

    const autoValues: Record<string, string> = {
      trips: `${snapshot.totals.done} of ${snapshot.totals.trips} trips completed`,
      km: `${snapshot.totals.km} km · about ${snapshot.totals.hours} hours driving`,
      pax: `${snapshot.totals.pax} passengers in ${snapshot.totals.bookings} bookings`,
      noshow: `${snapshot.totals.noshow} bookings`,
      delays: snapshot.totals.delays ? `${snapshot.totals.delays} delayed, ${snapshot.totals.delayMin} min in total` : 'None',
      ontime: snapshot.totals.onTime !== null ? `${snapshot.totals.onTime}% of trips on time` : 'No trip has run yet',
      sos: snapshot.totals.sos ? `${snapshot.totals.sos} SOS alerts` : 'None',
      checks: snapshot.totals.warn ? `${snapshot.totals.warn} checklist(s) with warnings` : 'All checklists clear',
      week: `${snapshot.totals.done} of ${snapshot.totals.trips} trips, ${snapshot.totals.km} km, ${snapshot.totals.pax} passengers`,
      month: `${snapshot.totals.done} of ${snapshot.totals.trips} trips, ${snapshot.totals.km} km, ${snapshot.totals.pax} passengers`,
    };

    const questionsWithValues = (rt.fields ?? []).map((f) => ({
      ...f,
      computedValue: f.type === 'auto' && f.auto ? (autoValues[f.auto] ?? '') : undefined,
    }));

    return {
      type: rt,
      period: normalizedPeriod,
      snapshot,
      questions: questionsWithValues,
    };
  }

  async createOrUpdateReport(
    driverId: string,
    actor: AuthenticatedUserActor,
    dto: SubmitReportDto,
    reportId?: string,
  ) {
    const { driver, operatorId } = await this.getDriverContext(driverId);
    const driverName = driver.name || driver.email || 'Captain';

    const reportTypes = await this.getReportTypes(operatorId);
    const rt = reportTypes.find((r) => r.id === dto.typeId && r.active);
    if (!rt) {
      throw new ApiException('VALIDATION_FAILED', "This report is not on your company's list.");
    }
    if (!isValidYmd(dto.period)) {
      throw new ApiException('VALIDATION_FAILED', 'The report date is not valid.');
    }

    const normalizedPeriod =
      rt.freq === 'WEEKLY'
        ? istWeekMonday(dto.period)
        : rt.freq === 'MONTHLY'
          ? istMonthStart(dto.period)
          : dto.period;

    // PATCH /driver/reports/:id: the id must be one of this driver's own reports, and a saved
    // report keeps its type and date (they are what makes it unique).
    if (reportId !== undefined) {
      const own = Types.ObjectId.isValid(reportId)
        ? await this.driverReports
            .findOne({ _id: new Types.ObjectId(reportId), operatorId, driverId: driver._id })
            .lean<{ typeId: string; period: string }>()
            .exec()
        : null;
      if (!own) {
        throw new ApiException('RESOURCE_NOT_FOUND', 'Report not found.');
      }
      if (own.typeId !== dto.typeId || own.period !== normalizedPeriod) {
        throw new ApiException('VALIDATION_FAILED', 'The report type and date of a saved report cannot be changed.');
      }
    }

    const now = new Date();
    const todayIst = istDateString(now);
    const minDateIst = addMonthsStr(todayIst, -3);

    if (rt.freq === 'WEEKLY') {
      if (normalizedPeriod > istWeekMonday(now)) {
        throw new ApiException('VALIDATION_FAILED', 'You cannot send a report for a week that has not come yet.');
      }
      if (normalizedPeriod < istWeekMonday(minDateIst)) {
        throw new ApiException('VALIDATION_FAILED', 'You can only send reports up to 3 months back.');
      }
    } else if (rt.freq === 'MONTHLY') {
      if (normalizedPeriod > istMonthStart(now)) {
        throw new ApiException('VALIDATION_FAILED', 'You cannot send a report for a month that has not come yet.');
      }
      if (normalizedPeriod < istMonthStart(minDateIst)) {
        throw new ApiException('VALIDATION_FAILED', 'You can only send reports up to 3 months back.');
      }
    } else {
      if (normalizedPeriod > todayIst) {
        throw new ApiException('VALIDATION_FAILED', 'You cannot send a report for a day that has not come yet.');
      }
      if (normalizedPeriod < minDateIst) {
        throw new ApiException('VALIDATION_FAILED', 'You can only send reports up to 3 months back.');
      }
    }
    if (dto.submit) {
      const missing = (rt.fields ?? []).find((f) => {
        if (!f.required || f.type === 'auto') return false;
        if (f.type === 'photo' || f.type === 'file') return !(dto.files[f.id]?.length);
        const v = dto.answers[f.id];
        return v === undefined || v === null || String(v).trim() === '';
      });
      if (missing) {
        throw new ApiException('VALIDATION_FAILED', `Please answer: ${missing.label}`);
      }
    }

    const isEvent = rt.freq === 'EVENT';
    let snapshot = null;

    if (dto.submit && !isEvent) {
      snapshot = await computeDriverSnapshot({
        operatorId,
        driverId: driver._id,
        driverName,
        freq: rt.freq,
        period: normalizedPeriod,
        tripsModel: this.trips,
        bookingsModel: this.bookings,
        tripChecksModel: this.tripChecks,
      });
    }

    const dueAt = computeReportDueAt(normalizedPeriod, rt);
    const isLate = now.getTime() > dueAt.getTime();

    const existing = await this.driverReports.findOne({
      operatorId,
      driverId: driver._id,
      typeId: dto.typeId,
      period: normalizedPeriod,
    }).exec();

    if (existing && (existing.status === 'SUBMITTED' || existing.status === 'APPROVED')) {
      throw new ApiException(
        'VALIDATION_FAILED',
        existing.status === 'APPROVED'
          ? 'This report was approved by your company and cannot be changed.'
          : 'This report was already sent. Wait for your company to approve it or send it back.',
      );
    }
    const wasReturned = existing?.status === 'RETURNED';
    const status = dto.submit ? 'SUBMITTED' : 'DRAFT';

    const saved = await this.driverReports.findOneAndUpdate(
      {
        operatorId,
        driverId: driver._id,
        typeId: dto.typeId,
        period: normalizedPeriod,
      },
      {
        operatorId,
        driverId: driver._id,
        driver: driverName,
        typeId: dto.typeId,
        typeName: rt.name,
        period: normalizedPeriod,
        status,
        answers: dto.answers,
        files: dto.files,
        ...(snapshot ? { snapshot } : {}),
        dueAt,
        ...(dto.submit ? { submittedAt: now, late: isLate } : {}),
      },
      { upsert: true, returnDocument: 'after' },
    ).exec();

    if (dto.submit) {
      const eventType = wasReturned ? 'report.resubmitted' : 'report.submitted';
      const roleKeys = (await this.permissions.forActor(actor)).roleKeys;

      await this.transactions.run(async (session) => {
        await this.outbox.record(
          {
            type: eventType,
            aggregateType: 'driver_report',
            aggregateId: saved._id.toHexString(),
            payload: {
              reportId: saved._id.toHexString(),
              driverId: driver._id.toHexString(),
              driverName,
              reportType: rt.name,
              period: normalizedPeriod,
              late: isLate,
              operatorId: operatorId.toHexString(),
            },
          },
          session,
        );

        await this.audit.record(
          {
            actor,
            actorRoleKeys: roleKeys,
            action: 'driver-report.submitted',
            entityType: 'driver_report',
            entityId: saved._id,
            before: {},
            after: { status, period: normalizedPeriod },
            reason: `Driver submitted ${rt.name} for ${normalizedPeriod}`,
          },
          session,
        );
      });
    }

    return saved.toObject();
  }

  async sendReport(
    driverId: string,
    reportId: string,
    _actor: AuthenticatedUserActor,
  ) {
    if (!Types.ObjectId.isValid(reportId)) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Report not found.');
    }
    const report = await this.driverReports.findOne({
      _id: new Types.ObjectId(reportId),
      driverId: new Types.ObjectId(driverId),
    }).exec();

    if (!report) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Report not found.');
    }

    if (report.status === 'SUBMITTED' || report.status === 'APPROVED') {
      throw new ApiException('VALIDATION_FAILED', 'This report was already sent.');
    }
    const wasReturned = report.status === 'RETURNED';
    const now = new Date();
    const reportTypes = await this.getReportTypes(report.operatorId);
    const rt = reportTypes.find((r) => r.id === report.typeId) ?? {
      id: report.typeId,
      name: report.typeName,
      freq: (report.typeId === 'weekly'
        ? 'WEEKLY'
        : report.typeId === 'monthly'
          ? 'MONTHLY'
          : report.typeId === 'incident' || report.typeId === 'defect' || report.typeId === 'expense'
            ? 'EVENT'
            : 'DAILY') as ReportType['freq'],
      dueTime: report.typeId === 'weekly' ? '20:00' : '22:00',
      dueDay: 'Sun',
      active: true,
      fields: [],
    };
    const dueAt = report.dueAt ? new Date(report.dueAt) : computeReportDueAt(report.period, rt);
    const isLate = now.getTime() > dueAt.getTime();

    if (!report.snapshot && rt.freq !== 'EVENT') {
      report.snapshot = await computeDriverSnapshot({
        operatorId: report.operatorId,
        driverId: report.driverId,
        driverName: report.driver,
        freq: rt.freq,
        period: report.period,
        tripsModel: this.trips,
        bookingsModel: this.bookings,
        tripChecksModel: this.tripChecks,
      });
    }

    report.status = 'SUBMITTED';
    report.submittedAt = now;
    report.late = isLate;
    await report.save();

    const eventType = wasReturned ? 'report.resubmitted' : 'report.submitted';

    await this.transactions.run(async (session) => {
      await this.outbox.record(
        {
          type: eventType,
          aggregateType: 'driver_report',
          aggregateId: report._id.toHexString(),
          payload: {
            reportId: report._id.toHexString(),
            driverId,
            driverName: report.driver,
            reportType: report.typeName,
            period: report.period,
            late: isLate,
            operatorId: report.operatorId ? report.operatorId.toHexString() : '',
          },
        },
        session,
      );
    });

    return report.toObject();
  }

  async getMyReports(driverId: string) {
    if (!Types.ObjectId.isValid(driverId)) {
      return [];
    }
    const dOid = new Types.ObjectId(driverId);
    const rows = await this.driverReports
      .find({ driverId: dOid })
      .sort({ submittedAt: -1, createdAt: -1 })
      .lean<(DriverReport & { _id: Types.ObjectId })[]>()
      .exec();

    return rows.map((r) => ({
      ...r,
      id: r._id.toHexString(),
    }));
  }

  async getMyReportById(driverId: string, id: string) {
    if (!Types.ObjectId.isValid(id) || !Types.ObjectId.isValid(driverId)) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Report not found.');
    }
    const report = await this.driverReports
      .findOne({ _id: new Types.ObjectId(id), driverId: new Types.ObjectId(driverId) })
      .lean<DriverReport & { _id: Types.ObjectId }>()
      .exec();

    if (!report) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Report not found.');
    }

    return {
      ...report,
      id: report._id.toHexString(),
    };
  }
}
