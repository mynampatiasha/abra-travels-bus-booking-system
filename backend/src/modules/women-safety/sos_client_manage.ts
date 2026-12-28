import { Body, Controller, Get, HttpCode, Param, Post, Req } from '@nestjs/common';
import { ApiOperation, ApiTags } from '@nestjs/swagger';
import { type Request } from 'express';
import { z } from 'zod';
import { CurrentActor } from '../../common/decorators/current-actor.decorator';
import { ApiException } from '../../common/errors/api-exception';
import { clientRequestInfo } from '../../common/http/client-request-info';
import { ZodApiBody } from '../../common/openapi/zod-api-body';
import { createZodDto } from '../../common/pipes/zod-dto.factory';
import { type AuthenticatedUserActor } from '../../common/request-context/request-actor';
import { RequirePermission } from '../rbac/decorators/require-permission.decorator';
import { SosClientResponseService } from './sos_client_response.service';
import { SosCoreService } from './sos_core.service';

export const ClientSosUpdateSchema = z.object({
  note: z.string().trim().min(1).max(500),
});
export class ClientSosUpdateDto extends createZodDto(ClientSosUpdateSchema) {}

/** Not behind a feature switch: an alert already raised must stay visible. */
@ApiTags('Client SOS')
@RequirePermission('trips.read')
@Controller('client')
export class SosClientManageController {
  constructor(
    private readonly sosService: SosCoreService,
    private readonly responses: SosClientResponseService,
  ) {}

  @Get('sos')
  @RequirePermission('trips.read')
  @ApiOperation({ summary: 'SOS alerts on the operator’s own buses, with the operator’s own answers' })
  async list(@CurrentActor() actor: AuthenticatedUserActor) {
    const operatorIds = actor.dataScope?.operatorIds ?? [];
    if (operatorIds.length === 0) {
      throw new ApiException('PERMISSION_DENIED', 'Operator not identified.');
    }
    return this.responses.addResponses(await this.sosService.listOperatorSos(operatorIds));
  }

  @Post('sos/:id/handling')
  @HttpCode(200)
  @RequirePermission('trips.read')
  @ApiOperation({ summary: 'Operator staff: "I am handling this". Does not close or acknowledge the alert' })
  async handling(
    @CurrentActor() actor: AuthenticatedUserActor,
    @Param('id') id: string,
    @Req() req: Request,
  ) {
    return this.responses.startHandling(id, actor, clientRequestInfo(req));
  }

  @Post('sos/:id/updates')
  @HttpCode(200)
  @RequirePermission('trips.read')
  @ApiOperation({ summary: 'Operator staff: an update the safety team sees on the alert' })
  @ZodApiBody(ClientSosUpdateDto)
  async addUpdate(
    @CurrentActor() actor: AuthenticatedUserActor,
    @Param('id') id: string,
    @Body() body: ClientSosUpdateDto,
    @Req() req: Request,
  ) {
    return this.responses.addUpdate(id, actor, body.note, clientRequestInfo(req));
  }
}
