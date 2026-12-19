import { Controller, Get, Query } from '@nestjs/common';
import { ApiOperation, ApiTags } from '@nestjs/swagger';
import { Types } from 'mongoose';
import { z } from 'zod';
import { CurrentActor } from '../../common/decorators/current-actor.decorator';
import { ApiException } from '../../common/errors/api-exception';
import { type AuthenticatedUserActor } from '../../common/request-context/request-actor';
import { createZodDto } from '../../common/pipes/zod-dto.factory';
import { RequirePermission } from '../rbac/decorators/require-permission.decorator';
import { DASHBOARD_PERIODS, resolvePeriod } from './dashboard_rows';
import {
  DashboardClientManageService,
  type DashboardRowsView,
  type OperatorDashboardView,
} from './dashboard_client_manage.service';

const indiaDayText = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, 'must be YYYY-MM-DD');

export class DashboardRowsQueryDto extends createZodDto(
  z
    .object({
      period: z.enum(DASHBOARD_PERIODS).default('30d'),
      from: indiaDayText.optional(),
      to: indiaDayText.optional(),
    })
    .strict(),
) {}

/** The operator of the signed-in user; staff and customers are refused. */
export function ownOperator(actor: AuthenticatedUserActor): Types.ObjectId {
  if (
    actor.userType !== 'OPERATOR_STAFF' ||
    !actor.operatorId ||
    !Types.ObjectId.isValid(actor.operatorId)
  ) {
    throw new ApiException(
      'PERMISSION_DENIED',
      'Only an operator account can open the operator dashboard.',
    );
  }
  return new Types.ObjectId(actor.operatorId);
}

/** Operator dashboard (master plan E.1): own operator only. */
@ApiTags('client-dashboard')
@Controller('client/dashboard')
export class DashboardClientManageController {
  constructor(private readonly dashboard: DashboardClientManageService) {}

  @Get()
  @RequirePermission('bookings.read')
  @ApiOperation({
    summary: 'Number cards, items that need attention and charts of the caller operator',
  })
  view(@CurrentActor() actor: AuthenticatedUserActor): Promise<OperatorDashboardView> {
    return this.dashboard.dashboard(ownOperator(actor));
  }

  @Get('rows')
  @RequirePermission('bookings.read')
  @ApiOperation({
    summary: 'The rows behind the dashboard cards and charts, for one period (read-only, own operator)',
    description:
      'period = today | 7d | 30d | all | custom (with from and to, India days YYYY-MM-DD). Bookings with their money split like the Earnings page, trips of the period, trips of the next 7 days, buses, captains and ratings.',
  })
  rows(
    @CurrentActor() actor: AuthenticatedUserActor,
    @Query() query: DashboardRowsQueryDto,
  ): Promise<DashboardRowsView> {
    const operatorId = ownOperator(actor);
    const now = new Date();
    return this.dashboard.rows(operatorId, resolvePeriod(query.period, now, query), now);
  }
}
