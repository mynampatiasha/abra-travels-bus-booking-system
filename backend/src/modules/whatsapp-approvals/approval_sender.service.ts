import { Inject, Injectable, Logger } from '@nestjs/common';
import { InjectModel } from '@nestjs/mongoose';
import { type Model, type Types } from 'mongoose';
import {
  WHATSAPP_PROVIDER,
  type WhatsAppProvider,
} from '../../integrations/whatsapp/whatsapp-provider.interface';
import { WhatsAppSettingsStore } from '../../integrations/whatsapp/whatsapp-settings.store';
import {
  APPROVAL_TEMPLATE_OF,
  type ApprovalAction,
  type ApprovalKind,
  KEEP_APPROVALS_DAYS,
  VIEW_TEMPLATE_OF,
  WHATSAPP_APPROVAL_MODEL,
  type WhatsAppApproval,
  buttonPayload,
  newApprovalToken,
} from './approval_store';

export interface ApprovalPerson {
  userId: Types.ObjectId;
  phone?: string | undefined;
}

interface ApprovalMessage {
  eventId: string;
  targetId: string;
  version?: string;
  bodyParameters: string[];
}

const BUTTONS: Readonly<Record<ApprovalKind, ApprovalAction[]>> = {
  KYC: ['approve', 'reject'],
  BANK: ['approve', 'reject'],
  SOS: ['ack'],
};

/** WhatsApp refuses empty values, line breaks and long runs of spaces in a template value. */
export const templateValue = (value: unknown): string => {
  const text = typeof value === 'string' || typeof value === 'number' ? String(value) : '';
  return text.replace(/\s+/g, ' ').trim().slice(0, 200) || 'not available';
};

/**
 * Sends the approval templates with their buttons to a chosen approver. It never throws and says
 * whether the message went out; when it did not (template not approved yet, WhatsApp off, no app
 * secret to check the taps with, no phone, refused) the caller sends the general notification.
 */
@Injectable()
export class WhatsAppApprovalSender {
  private readonly logger = new Logger(WhatsAppApprovalSender.name);

  constructor(
    @InjectModel(WHATSAPP_APPROVAL_MODEL) private readonly approvals: Model<WhatsAppApproval>,
    @Inject(WHATSAPP_PROVIDER) private readonly whatsApp: WhatsAppProvider,
    private readonly settings: WhatsAppSettingsStore,
  ) {}

  /** KYC documents waiting. {{1}} approver, {{2}} company (and bus), {{3}} what was sent. */
  sendKyc(
    person: ApprovalPerson,
    input: {
      eventId: string;
      submissionId: string;
      version: string;
      approverName: string | undefined;
      subject: string;
      isBus: boolean;
    },
  ): Promise<boolean> {
    return this.send(
      'KYC',
      person,
      {
        eventId: input.eventId,
        targetId: input.submissionId,
        version: input.version,
        bodyParameters: [
          templateValue(input.approverName ?? 'there'),
          templateValue(input.subject),
          input.isBus ? 'bus documents' : 'company documents',
        ],
      },
      `reviews/${input.submissionId}`,
    );
  }

  /** A bank account to check. {{1}} approver, {{2}} company, {{3}} holder, {{4}} last digits. */
  sendBank(
    person: ApprovalPerson,
    input: {
      eventId: string;
      operatorId: string;
      version: string;
      approverName: string | undefined;
      company: string;
      holderName: string;
      accountLast4: string;
    },
  ): Promise<boolean> {
    return this.send(
      'BANK',
      person,
      {
        eventId: input.eventId,
        targetId: input.operatorId,
        version: input.version,
        bodyParameters: [
          templateValue(input.approverName ?? 'there'),
          templateValue(input.company),
          templateValue(input.holderName),
          templateValue(input.accountLast4),
        ],
      },
      `operators/${input.operatorId}?tab=payout`,
    );
  }

  /** An SOS. {{1}} number, {{2}} who, {{3}} bus, {{4}} route, {{5}} map link. */
  sendSos(
    person: ApprovalPerson,
    input: {
      eventId: string;
      sosId: string;
      alertNumber: unknown;
      raisedBy: unknown;
      bus: unknown;
      route: unknown;
      location: unknown;
    },
  ): Promise<boolean> {
    return this.send(
      'SOS',
      person,
      {
        eventId: input.eventId,
        targetId: input.sosId,
        bodyParameters: [
          input.alertNumber,
          input.raisedBy,
          input.bus,
          input.route,
          input.location,
        ].map(templateValue),
      },
      // The alert number people read (SOS-2026-9882); the admin page opens it by number
      `sos/${String(input.alertNumber ?? '') || input.sosId}`,
    );
  }

  private async send(
    kind: ApprovalKind,
    person: ApprovalPerson,
    message: ApprovalMessage,
    page: string,
  ): Promise<boolean> {
    try {
      const settings = await this.settings.effective();
      const viewTemplate = VIEW_TEMPLATE_OF[kind];
      const viewOnly = settings.approvedTemplateKeys.includes(viewTemplate);
      const templateName = viewOnly ? viewTemplate : APPROVAL_TEMPLATE_OF[kind];
      const actions = viewOnly ? [] : BUTTONS[kind];
      if (!settings.enabled || !person.phone) return false;
      // Without the app secret a tap could not be checked, so no buttons are sent
      if (actions.length > 0 && !settings.appSecret) return false;
      if (!settings.approvedTemplateKeys.includes(templateName)) return false;
      const languageCode =
        settings.templateLanguages[templateName] ?? settings.notificationTemplateLanguage;
      if (!languageCode) return false;

      const token = newApprovalToken();
      try {
        await this.approvals.create({
          token,
          kind,
          targetId: message.targetId,
          version: message.version ?? '',
          userId: person.userId,
          phone: person.phone,
          eventId: message.eventId,
          expiresAt: new Date(Date.now() + KEEP_APPROVALS_DAYS * 86_400_000),
        });
      } catch (error) {
        if ((error as { code?: number }).code !== 11000) throw error;
        // The same event again: nothing to do when its message already went out
        const earlier = await this.approvals
          .findOne({ eventId: message.eventId, userId: person.userId })
          .lean<WhatsAppApproval>()
          .exec();
        return Boolean(earlier?.sentAt);
      }

      try {
        await this.whatsApp.sendTemplate({
          to: person.phone,
          templateName,
          languageCode,
          bodyParameters: message.bodyParameters,
          ...(actions.length > 0
            ? { quickReplyPayloads: actions.map((action) => buttonPayload(token, action)) }
            : {}),
          // "View Details" comes after the quick replies in the template
          urlButtonParameter: page,
          urlButtonIndex: actions.length,
          purpose: 'NOTIFICATION',
        });
      } catch (error) {
        await this.approvals.deleteOne({ token });
        throw error;
      }
      await this.approvals.updateOne({ token }, { $set: { sentAt: new Date() } });
      return true;
    } catch (error) {
      this.logger.warn(
        { eventId: message.eventId, kind },
        `Approval buttons not sent: ${error instanceof Error ? error.message : 'error'}`,
      );
      return false;
    }
  }
}
