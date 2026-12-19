import { Body, Controller, Get, Injectable, Module, Put, Req } from '@nestjs/common';
import { InjectModel } from '@nestjs/mongoose';
import { ApiOperation, ApiTags } from '@nestjs/swagger';
import { type Request } from 'express';
import { type Model, Types } from 'mongoose';
import { z } from 'zod';
import { CurrentActor } from '../../common/decorators/current-actor.decorator';
import { ApiException } from '../../common/errors/api-exception';
import { type ClientRequestInfo, clientRequestInfo } from '../../common/http/client-request-info';
import { ZodApiBody } from '../../common/openapi/zod-api-body';
import { objectIdString } from '../../common/pipes/list-query';
import { createZodDto } from '../../common/pipes/zod-dto.factory';
import { type AuthenticatedUserActor } from '../../common/request-context/request-actor';
import { RequirePermission } from '../rbac/decorators/require-permission.decorator';
import { RbacModule } from '../rbac/rbac.module';
import { AuditedChangeRunner } from '../rbac/services/audited-change.service';
import {
  APPROVER_KINDS,
  APPROVERS_KEY,
  type ApproverKind,
  ApproverDirectory,
  NOTIFICATION_APPROVERS_MODEL,
  type NotificationApprovers,
} from './approver_directory.service';
import { ApproversModule } from './approvers.module';

const ids = z.array(objectIdString).max(20).optional();
export const UpdateApproversSchema = z
  .object({ kyc: ids, bank: ids, sosL1: ids, sosL2: ids, sosL3: ids })
  .strict();
export class UpdateApproversDto extends createZodDto(UpdateApproversSchema) {}

export type ApproversView = Record<
  ApproverKind,
  {
    selected: string[];
    people: Array<{ id: string; name: string; email: string; phone: string }>;
  }
>;

@Injectable()
export class ApproversAdminService {
  constructor(
    @InjectModel(NOTIFICATION_APPROVERS_MODEL)
    private readonly model: Model<NotificationApprovers>,
    private readonly directory: ApproverDirectory,
    private readonly changes: AuditedChangeRunner,
  ) {}

  async view(): Promise<ApproversView> {
    const stored = await this.directory.stored();
    const entries = await Promise.all(
      APPROVER_KINDS.map(async (kind) => {
        const people = (await this.directory.eligible(kind)).map((person) => ({
          id: person._id.toHexString(),
          name: person.name ?? '',
          email: person.email ?? '',
          phone: person.phone ?? '',
        }));
        const may = new Set(people.map((person) => person.id));
        return [kind, { selected: stored[kind].filter((id) => may.has(id)), people }] as const;
      }),
    );
    return Object.fromEntries(entries) as ApproversView;
  }

  /** Only the lists that are sent change. Everybody chosen must hold the matching permission. */
  async update(
    actor: AuthenticatedUserActor,
    input: Partial<Record<ApproverKind, string[] | undefined>>,
    client: ClientRequestInfo,
  ): Promise<ApproversView> {
    const set: Partial<Record<ApproverKind, Types.ObjectId[]>> = {};
    for (const kind of APPROVER_KINDS) {
      const wanted = input[kind];
      if (!wanted) continue;
      const may = new Set((await this.directory.eligible(kind)).map((p) => p._id.toHexString()));
      if (wanted.some((id) => !may.has(id))) {
        throw new ApiException(
          'VALIDATION_FAILED',
          'Someone you chose does not have the permission for this work. Reload the page.',
        );
      }
      set[kind] = [...new Set(wanted)].map((id) => new Types.ObjectId(id));
    }
    const before = await this.directory.stored();
    await this.changes.run<NotificationApprovers & { _id: Types.ObjectId }>({
      actor,
      client,
      action: 'settings.approvers-updated',
      entityType: 'notification_approvers',
      before,
      apply: async (session) => {
        const saved = await this.model
          .findOneAndUpdate(
            { key: APPROVERS_KEY },
            { $set: set, $setOnInsert: { key: APPROVERS_KEY } },
            { upsert: true, returnDocument: 'after', session },
          )
          .lean<NotificationApprovers & { _id: Types.ObjectId }>()
          .exec();
        return saved;
      },
      describe: (record) =>
        Object.fromEntries(
          APPROVER_KINDS.map((kind) => [kind, (record[kind] ?? []).map((id) => id.toHexString())]),
        ),
    });
    return this.view();
  }
}

/** The admin Approvers page: who gets KYC, bank and SOS messages. */
@ApiTags('Admin Approvers')
@Controller('admin/approvers')
export class ApproversAdminController {
  constructor(private readonly approvers: ApproversAdminService) {}

  @Get()
  @RequirePermission('settings.read')
  @ApiOperation({ summary: 'Who is told about KYC, bank accounts and SOS, and who could be' })
  view(): Promise<ApproversView> {
    return this.approvers.view();
  }

  @Put()
  @RequirePermission('settings.update')
  @ZodApiBody(UpdateApproversDto)
  @ApiOperation({
    summary: 'Choose who is told',
    description:
      'Requires settings.update. An empty KYC or bank list means everybody who can do that work; ' +
      'empty SOS levels mean everybody who can see SOS. Audited.',
  })
  update(
    @CurrentActor() actor: AuthenticatedUserActor,
    @Body() body: UpdateApproversDto,
    @Req() request: Request,
  ): Promise<ApproversView> {
    return this.approvers.update(actor, body, clientRequestInfo(request));
  }
}

@Module({
  imports: [ApproversModule, RbacModule],
  controllers: [ApproversAdminController],
  providers: [ApproversAdminService],
})
export class ApproversAdminModule {}
