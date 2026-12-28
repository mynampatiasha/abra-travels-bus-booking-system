import { Controller, Get, Param, Query, Res, StreamableFile, UseGuards } from '@nestjs/common';
import { ApiOperation, ApiTags } from '@nestjs/swagger';
import { type Response } from 'express';
import { z } from 'zod';
import { ApiException } from '../../common/errors/api-exception';
import { createZodDto } from '../../common/pipes/zod-dto.factory';
import { RequirePermission } from '../rbac/decorators/require-permission.decorator';
import { PlatformStaffOnlyGuard } from '../settlements/settlements_platform_only.guard';
import {
  DashboardAdminManageService,
  type DashboardView,
  REPORT_TYPES,
  type ReportType,
  type ReportView,
} from './dashboard_admin_manage.service';
import {
  DASHBOARD_RANGES,
  inclusiveDaysBetween,
  indiaDay,
  isValidYmd,
  MAX_DASHBOARD_DAYS,
  REPORT_RANGES,
} from './report_ranges';

const ymdSchema = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'Use YYYY-MM-DD date format.');
const objectIdSchema = z.string().regex(/^[0-9a-fA-F]{24}$/, 'Invalid identifier.');

/** `from` and `to` come together, are real days, in order, not in the future and at most 2 years. */
function checkDays(val: { from?: string | undefined; to?: string | undefined }, ctx: z.RefinementCtx): void {
  if ((val.from && !val.to) || (!val.from && val.to)) {
    ctx.addIssue({
      code: 'custom',
      message: 'Provide both from and to dates.',
      path: [val.from ? 'to' : 'from'],
    });
    return;
  }
  if (val.from && val.to) {
    if (!isValidYmd(val.from)) {
      ctx.addIssue({ code: 'custom', message: 'Invalid from date.', path: ['from'] });
      return;
    }
    if (!isValidYmd(val.to)) {
      ctx.addIssue({ code: 'custom', message: 'Invalid to date.', path: ['to'] });
      return;
    }
    if (val.from > val.to) {
      ctx.addIssue({
        code: 'custom',
        message: 'from date must be on or before to date.',
        path: ['from'],
      });
      return;
    }
    const today = indiaDay(new Date());
    if (val.to > today) {
      ctx.addIssue({
        code: 'custom',
        message: 'to date cannot be in the future.',
        path: ['to'],
      });
      return;
    }
    if (inclusiveDaysBetween(val.from, val.to) > MAX_DASHBOARD_DAYS) {
      ctx.addIssue({
        code: 'custom',
        message: `Date range cannot exceed ${MAX_DASHBOARD_DAYS} days.`,
        path: ['from'],
      });
    }
  }
}

/** The dashboard's filters, for a report opened from it. `from` and `to` win over `range`. */
const reportScopeShape = {
  range: z.enum(REPORT_RANGES).default('30d'),
  from: ymdSchema.optional(),
  to: ymdSchema.optional(),
  operatorId: objectIdSchema.optional(),
  routeId: objectIdSchema.optional(),
  busType: z.string().trim().min(1).max(60).optional(),
};

export class DashboardQueryDto extends createZodDto(
  z
    .object({
      range: z.enum(DASHBOARD_RANGES).optional(),
      from: ymdSchema.optional(),
      to: ymdSchema.optional(),
      operatorId: objectIdSchema.optional(),
      routeId: objectIdSchema.optional(),
      busType: z.string().trim().min(1).max(60).optional(),
    })
    .superRefine(checkDays),
) {}

export class ReportQueryDto extends createZodDto(
  z
    .object({
      ...reportScopeShape,
      search: z.string().trim().max(100).optional(),
    })
    .superRefine(checkDays),
) {}

export class ReportExportQueryDto extends createZodDto(
  z
    .object({
      type: z.enum(REPORT_TYPES),
      ...reportScopeShape,
      search: z.string().trim().max(100).optional(),
      /** Excel opens the CSV file; there is no separate xlsx writer. */
      format: z.enum(['csv', 'xlsx']).default('csv'),
    })
    .superRefine(checkDays),
) {}

export class ReportRowsQueryDto extends createZodDto(
  z
    .object({
      ...reportScopeShape,
      key: z.string().trim().min(1, 'Choose a row.').max(200),
    })
    .superRefine(checkDays),
) {}

const typeOf = (value: string): ReportType => {
  if (!(REPORT_TYPES as readonly string[]).includes(value)) {
    throw new ApiException('RESOURCE_NOT_FOUND', 'There is no such report.');
  }
  return value as ReportType;
};

function csvFile(response: Response, name: string, body: string): StreamableFile {
  response.setHeader('Content-Disposition', `attachment; filename="${name}"`);
  response.setHeader('Cache-Control', 'no-store');
  return new StreamableFile(Buffer.from(`\uFEFF${body}`, 'utf8'), {
    type: 'text/csv; charset=utf-8',
  });
}

/** Admin dashboard (master plan D.1). Abra staff only; Support and Accounts may look (bookings.read). */
@ApiTags('admin-dashboard')
@UseGuards(PlatformStaffOnlyGuard)
@Controller('admin/dashboard')
export class DashboardAdminManageController {
  constructor(private readonly dashboard: DashboardAdminManageService) {}

  @Get()
  @RequirePermission('bookings.read')
  @ApiOperation({
    summary:
      'Number cards, items that need attention, charts, top routes and operators, latest activity',
    description:
      'Accepts from/to (YYYY-MM-DD, Asia/Kolkata, inclusive) or legacy range (today, 7d, 30d), plus optional operatorId, routeId, and busType.',
  })
  view(@Query() query: DashboardQueryDto): Promise<DashboardView> {
    return this.dashboard.dashboard(query);
  }

  @Get('export')
  @RequirePermission('bookings.read')
  @ApiOperation({
    summary: 'The dashboard numbers as a CSV file for the active date range and filters',
    description:
      'Accepts the same from/to (or range), operatorId, routeId, and busType query parameters as GET /admin/dashboard.',
  })
  async export(
    @Query() query: DashboardQueryDto,
    @Res({ passthrough: true }) response: Response,
  ): Promise<StreamableFile> {
    const { csv, filename } = await this.dashboard.dashboardCsv(query);
    return csvFile(response, filename, csv);
  }
}

/** Admin reports (master plan D.32). Abra staff with reports.read (Admin, Accounts). */
@ApiTags('admin-reports')
@UseGuards(PlatformStaffOnlyGuard)
@Controller('admin/reports')
export class ReportsAdminManageController {
  constructor(private readonly reports: DashboardAdminManageService) {}

  @Get('export')
  @RequirePermission('reports.read')
  @ApiOperation({
    summary: 'One report as a CSV file (opens in Excel), same range and search as on screen',
  })
  async export(
    @Query() query: ReportExportQueryDto,
    @Res({ passthrough: true }) response: Response,
  ): Promise<StreamableFile> {
    return csvFile(
      response,
      `report-${query.type}-${query.from && query.to ? `${query.from}-to-${query.to}` : query.range}.csv`,
      await this.reports.reportCsv(query.type, query, query.search),
    );
  }

  @Get(':type')
  @RequirePermission('reports.read')
  @ApiOperation({
    summary:
      'Sales, operators, routes, cancellations, refunds, occupancy or commission for 7, 30 or 90 days, or from/to with the dashboard filters',
  })
  report(@Param('type') type: string, @Query() query: ReportQueryDto): Promise<ReportView> {
    return this.reports.report(typeOf(type), query, query.search);
  }

  @Get(':type/rows')
  @RequirePermission('reports.read')
  @ApiOperation({ summary: 'The bookings behind one row (the inline detail panel)' })
  rows(
    @Param('type') type: string,
    @Query() query: ReportRowsQueryDto,
  ): Promise<Array<Record<string, string | number | null>>> {
    return this.reports.reportRows(typeOf(type), query, query.key);
  }

  @Get(':type/export')
  @RequirePermission('reports.read')
  @ApiOperation({
    summary: 'The rows of the open detail panel as a CSV file ("Export these rows")',
  })
  async exportRows(
    @Param('type') type: string,
    @Query() query: ReportRowsQueryDto,
    @Res({ passthrough: true }) response: Response,
  ): Promise<StreamableFile> {
    const kind = typeOf(type);
    return csvFile(
      response,
      `report-${kind}-rows.csv`,
      await this.reports.reportRowsCsv(kind, query, query.key),
    );
  }
}
