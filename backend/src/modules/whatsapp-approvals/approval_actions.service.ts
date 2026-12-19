import { Injectable, Logger } from '@nestjs/common';
import { InjectConnection, InjectModel } from '@nestjs/mongoose';
import { type Connection, type Model, Types } from 'mongoose';
import { ApiException } from '../../common/errors/api-exception';
import { type ClientRequestInfo } from '../../common/http/client-request-info';
import { type AuthenticatedUserActor } from '../../common/request-context/request-actor';
import { RequestContextService } from '../../common/request-context/request-context.service';
import {
  APPROVER_PERMISSION,
  ApproverDirectory,
  type ApproverKind,
} from '../approvers/approver_directory.service';
import { MessageSenderService } from '../messages/messages_admin_manage.service';
import {
  ONBOARDING_SUBMISSION_MODEL,
  type OnboardingSubmission,
} from '../onboarding/schemas/onboarding-submission.schema';
import { SubmissionReviewService } from '../onboarding/services/submission-review.service';
import { type PermissionKey } from '../rbac/permissions/permission-catalog';
import { OperatorsAdminService } from '../operators/operators_admin_manage.service';
import { OPERATOR_MODEL, type Operator } from '../operators/schemas/operator.schema';
import { EffectivePermissionsService } from '../rbac/services/effective-permissions.service';
import { type StoredUser } from '../users/repositories/user.repository';
import { UsersService } from '../users/services/users.service';
import { SOS_MODEL, type SosAlert } from '../women-safety/schemas/sos.schema';
import { SosCoreService } from '../women-safety/sos_core.service';
import {
  type ApprovalAction,
  type ApprovalKind,
  PAYLOAD_PREFIX,
  type StoredApproval,
  WHATSAPP_APPROVAL_MODEL,
  type WhatsAppApproval,
  parseButtonPayload,
} from './approval_store';

/*
 * What happens when an approver taps a button of an approval message, or types why they reject.
 * The caller has already checked Meta's signature over the webhook call. Here: the number must be
 * the one the message was sent to, and its owner must still be an active staff member who is
 * chosen for that work and holds the permission. The work itself goes through the same services
 * as the admin pages, as that user, so every rule and audit entry is the same.
 */

/** How long after "Reject" the next typed message counts as the reason. */
export const REASON_WINDOW_MS = 10 * 60_000;
const MIN_REASON = 3;
const MAX_REASON = 300;
const SESSION = 'whatsapp-approval';

const KINDS_OF: Readonly<Record<ApprovalKind, readonly ApproverKind[]>> = {
  KYC: ['kyc'],
  BANK: ['bank'],
  SOS: ['sosL1', 'sosL2', 'sosL3'],
};

export interface ApprovalInbound {
  id: string;
  type?: string | undefined;
  buttonPayload?: string | undefined;
  text?: string | undefined;
}

export type ApprovalOutcome = 'ANSWERED' | 'IGNORED';

@Injectable()
export class ApprovalActionsService {
  private readonly logger = new Logger(ApprovalActionsService.name);

  constructor(
    @InjectModel(WHATSAPP_APPROVAL_MODEL) private readonly approvals: Model<WhatsAppApproval>,
    @InjectConnection() private readonly connection: Connection,
    private readonly users: UsersService,
    private readonly permissions: EffectivePermissionsService,
    private readonly approvers: ApproverDirectory,
    private readonly reviews: SubmissionReviewService,
    private readonly operators: OperatorsAdminService,
    private readonly sos: SosCoreService,
    private readonly messages: MessageSenderService,
  ) {}

  /**
   * Handles a message that belongs to an approval. Returns nothing for every other message, so
   * ordinary chats reach the assistant unchanged.
   */
  async handle(
    message: ApprovalInbound,
    phone: string,
    client: ClientRequestInfo,
    now: Date = new Date(),
  ): Promise<ApprovalOutcome | undefined> {
    if (message.type === 'button' && message.buttonPayload?.startsWith(PAYLOAD_PREFIX)) {
      return this.tapped(message, phone, client, now);
    }
    if (message.type !== 'text' || !message.text?.trim()) return undefined;
    // Taken first, so one typed reason is used once
    const waiting = await this.approvals
      .findOneAndUpdate(
        { phone, awaitingReasonUntil: { $gt: now } },
        { $set: { awaitingReasonUntil: null } },
      )
      .lean<StoredApproval>()
      .exec();
    if (!waiting) return undefined;
    return this.reason(waiting, message, phone, client, now);
  }

  private async tapped(
    message: ApprovalInbound,
    phone: string,
    client: ClientRequestInfo,
    now: Date,
  ): Promise<ApprovalOutcome> {
    const tap = parseButtonPayload(message.buttonPayload!);
    const row = tap
      ? await this.approvals.findOne({ token: tap.token }).lean<StoredApproval>().exec()
      : null;
    // Not ours, or tapped from another number: nothing is said and nothing is done
    if (!tap || !row || row.phone !== phone) return 'IGNORED';
    if ((row.kind === 'SOS') !== (tap.action === 'ack')) return 'IGNORED';

    // A new tap ends any earlier question for a reason
    await this.approvals.updateMany({ phone }, { $set: { awaitingReasonUntil: null } });

    const user = await this.allowed(row, phone);
    const reply = (body: string) => this.reply(message.id, phone, user, body);
    if (!user) {
      return reply('You can no longer act on this. Please ask your administrator.');
    }
    const done = await this.currentStatus(row);
    if (done) return reply(done);

    if (tap.action === 'reject') {
      await this.waitForReason(row, now);
      return reply('Please type the reason for rejecting. Type cancel to stop.');
    }
    return reply(await this.act(row, tap.action, user, client));
  }

  private async reason(
    row: StoredApproval,
    message: ApprovalInbound,
    phone: string,
    client: ClientRequestInfo,
    now: Date,
  ): Promise<ApprovalOutcome> {
    const user = await this.allowed(row, phone);
    const reply = (body: string) => this.reply(message.id, phone, user, body);
    if (!user) {
      return reply('You can no longer act on this. Please ask your administrator.');
    }
    const reason = message.text!.replace(/\s+/g, ' ').trim().slice(0, MAX_REASON);
    if (reason.toLowerCase() === 'cancel') return reply('Cancelled. Nothing was changed.');
    const done = await this.currentStatus(row);
    if (done) return reply(done);
    if (reason.length < MIN_REASON) {
      await this.waitForReason(row, now);
      return reply('Please type a longer reason, or type cancel.');
    }
    return reply(await this.act(row, 'reject', user, client, reason));
  }

  private async waitForReason(row: StoredApproval, now: Date): Promise<void> {
    await this.approvals.updateOne(
      { _id: row._id },
      { $set: { awaitingReasonUntil: new Date(now.getTime() + REASON_WINDOW_MS) } },
    );
  }

  /** The person, only while they may still do this work from this number. */
  private async allowed(row: StoredApproval, phone: string): Promise<StoredUser | null> {
    const user = await this.users.findById(row.userId.toHexString());
    if (!user || user.status !== 'ACTIVE' || user.userType !== 'STAFF' || user.phone !== phone) {
      return null;
    }
    const kinds = KINDS_OF[row.kind];
    const effective = await this.permissions.forUser(user);
    if (!effective.hasWildcard && !effective.permissions.has(APPROVER_PERMISSION[kinds[0]!] as PermissionKey)) {
      return null;
    }
    for (const kind of kinds) {
      const chosen = await this.approvers.chosen(kind);
      if (chosen.some((person) => person._id.equals(user._id))) return user;
    }
    return null;
  }

  private find<T>(model: string, id: string): Promise<T | null> {
    if (!Types.ObjectId.isValid(id)) return Promise.resolve(null);
    return this.connection.model<T>(model).findById(id).lean<T>().exec();
  }

  /** What to say when there is nothing left to do (a late or repeated tap), else nothing. */
  private async currentStatus(row: StoredApproval): Promise<string | undefined> {
    if (row.kind === 'KYC') {
      const file = await this.find<OnboardingSubmission>(ONBOARDING_SUBMISSION_MODEL, row.targetId);
      if (!file) return 'These documents are no longer there.';
      if (file.status === 'APPROVED') return 'Already approved. Nothing was changed.';
      if (file.status === 'REJECTED') {
        return 'Already sent back to the operator. Nothing was changed.';
      }
      if (file.status !== 'PENDING') return 'These documents are not waiting for approval.';
      if (row.version && file.submittedAt?.toISOString() !== row.version) {
        return 'These documents were sent again. Please use the newest message.';
      }
      return undefined;
    }
    if (row.kind === 'BANK') {
      const bank = (await this.find<Operator>(OPERATOR_MODEL, row.targetId))?.bank;
      if (!bank) return 'This bank account is no longer there.';
      if (new Date(bank.addedAt).toISOString() !== row.version) {
        return 'The bank account was changed again. Please use the newest message.';
      }
      if (bank.status === 'VERIFIED') return 'This bank account is already verified.';
      if (bank.status === 'FAILED') return 'This bank account was already marked as failed.';
      return undefined;
    }
    const alert = await this.find<SosAlert>(SOS_MODEL, row.targetId);
    if (!alert) return 'This SOS alert is no longer there.';
    if (alert.acknowledgedAt) return `SOS ${alert.alertNumber} is already acknowledged.`;
    if (alert.status !== 'TRIGGERED' && alert.status !== 'ESCALATED') {
      return `SOS ${alert.alertNumber} is already closed.`;
    }
    return undefined;
  }

  /** Does the work as that user and returns the words to answer with. */
  private async act(
    row: StoredApproval,
    action: ApprovalAction,
    user: StoredUser,
    from: ClientRequestInfo,
    reason = '',
  ): Promise<string> {
    const actor: AuthenticatedUserActor = {
      actorType: 'USER',
      userId: user._id.toHexString(),
      userType: user.userType,
      // Not a sign-in session: Meta's signature and the person's own number stand for it
      sessionId: SESSION,
      permissionVersion: user.permissionVersion,
      roleIds: user.roleIds.map((id) => id.toHexString()),
      dataScope: {
        type: user.dataScope.type,
        operatorIds: user.dataScope.operatorIds.map((id) => id.toHexString()),
      },
      mfaEnrollmentPending: false,
    };
    // The audit entry then says where the decision came from
    const client: ClientRequestInfo = { ...from, userAgent: 'WhatsApp approval buttons' };
    try {
      return await RequestContextService.runWithActor(
        actor,
        async () => {
          if (row.kind === 'SOS') {
            await this.sos.acknowledgeSos(row.targetId, actor, client);
            return 'Thank you. The SOS is acknowledged. Act on it now.';
          }
          if (row.kind === 'KYC') {
            if (action === 'approve') {
              await this.reviews.approveAll(actor, row.targetId, client);
              return 'Thank you. Approved. The operator has been told.';
            }
            await this.reviews.rejectAll(actor, row.targetId, reason, client);
            return 'Thank you. Sent back to the operator with your reason.';
          }
          const approved = action === 'approve';
          await this.operators.verifyBank(
            actor,
            row.targetId,
            approved
              ? { outcome: 'VERIFIED', note: 'Approved on WhatsApp', proofChecked: true }
              : { outcome: 'FAILED', note: reason },
            client,
          );
          return approved
            ? 'Thank you. The bank account is verified.'
            : 'Thank you. The bank account is marked as failed, with your reason.';
        },
        `${SESSION}:${row.token}`,
      );
    } catch (error) {
      if (error instanceof ApiException) {
        return `Not done: ${error.message} Please open View Details.`;
      }
      this.logger.error(
        { kind: row.kind, targetId: row.targetId },
        error instanceof Error ? error.message : 'A WhatsApp approval failed',
      );
      return 'Something went wrong. Please open View Details and check.';
    }
  }

  /** A free-text answer: allowed because the person has just written to us. */
  private async reply(
    inboundId: string,
    phone: string,
    user: StoredUser | null,
    body: string,
  ): Promise<ApprovalOutcome> {
    try {
      await this.messages.send({
        channel: 'WHATSAPP',
        kind: 'ASSISTANT',
        userId: user?._id,
        recipientName: (user?.name ?? phone).slice(0, 120),
        address: phone,
        subject: 'WhatsApp approval',
        body,
        freeText: true,
        eventId: `whatsapp-reply:${inboundId}`.slice(0, 120),
      });
    } catch (error) {
      // The decision stands even when the answer could not be sent
      this.logger.warn(error instanceof Error ? error.message : 'Approval reply not sent');
    }
    return 'ANSWERED';
  }
}
