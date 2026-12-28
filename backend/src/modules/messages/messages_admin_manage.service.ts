import { Inject, Injectable, Logger } from '@nestjs/common';
import { ModuleRef } from '@nestjs/core';
import { TicketsCustomerService } from '../tickets/tickets_customer.service';
import { ABRA_LOGO_PNG_BASE64 } from '../tickets/ticket_logo';
import {
  CUSTOMER_MESSAGE_TEMPLATES,
  fillCustomerMessage,
  type CustomerTemplateKey,
} from '../notification-templates/customer_message_templates';
import { EMAIL_LOGO_CID, renderEmail } from './message_templates';
import { InjectModel } from '@nestjs/mongoose';
import { type QueryFilter, isValidObjectId, type Model, Schema, Types } from 'mongoose';
import { ApiException } from '../../common/errors/api-exception';
import { type ClientRequestInfo } from '../../common/http/client-request-info';
import { PaginatedResult } from '../../common/interceptors/response-envelope.interceptor';
import { dayRange, escapeRegExp, skipOf } from '../../common/pipes/list-query';
import { type AuthenticatedUserActor } from '../../common/request-context/request-actor';
import { EmailDeliveryError, EmailService } from '../../integrations/email/email.service';
import { SMS_PROVIDER, type SmsProvider } from '../../integrations/sms/sms-provider.interface';
import {
  WHATSAPP_PROVIDER,
  WhatsAppDeliveryError,
  type WhatsAppProvider,
} from '../../integrations/whatsapp/whatsapp-provider.interface';
import { WhatsAppSettingsStore } from '../../integrations/whatsapp/whatsapp-settings.store';
import { AuditedChangeRunner } from '../rbac/services/audited-change.service';

// ===== 0. SCHEMA ====================================================================
// `messages`: a copy of every WhatsApp message, SMS and email sent to a person (master plan,
// Appendix A). It sits here, in the file the service needs it from, so the files do not import
// each other in a circle. The customer feature reads the same collection.

export const MESSAGE_MODEL = 'Message';

export const MESSAGE_CHANNELS = ['WHATSAPP', 'SMS', 'EMAIL', 'PUSH'] as const;
export type MessageChannel = (typeof MESSAGE_CHANNELS)[number];

export const MESSAGE_KINDS = [
  'BOOKING_CONFIRMED',
  'BOOKING_CANCELLED',
  'REFUND_PAID',
  'PAYMENT_FAILED',
  'TRIP_DELAYED',
  'BOARDING_STARTED',
  'TRIP_STARTED',
  'TRAVEL_REMINDER',
  'TRIP_CANCELLED',
  'BUS_CHANGED',
  'TRIP_FEEDBACK',
  'SUPPORT_REPLIED',
  'SUPPORT_RECEIVED',
  'SOS_ALERT',
  'TRIP_SHARED',
  'ANNOUNCEMENT',
  'GENERAL',
  'TRIP_REMINDER',
  'FEEDBACK_REQUEST',
  'SUPPORT_REPLY',
  /** The assistant on WhatsApp: the person's message (INBOUND) and the reply (OUTBOUND). */
  'ASSISTANT',
  'WELCOME_OFFER',
] as const;
export type MessageKind = (typeof MESSAGE_KINDS)[number];

/**
 * QUEUED: stored, not tried yet. SENT. SKIPPED: the channel is not set up (or, for a WhatsApp
 * reply, the 24-hour window was closed). FAILED: refused. RECEIVED: a message the person sent us.
 */
export const MESSAGE_STATUSES = ['QUEUED', 'SENT', 'SKIPPED', 'FAILED', 'RECEIVED'] as const;
export type MessageStatus = (typeof MESSAGE_STATUSES)[number];

/** OUTBOUND: we sent it (every message before the assistant on WhatsApp). INBOUND: the person sent it. */
export const MESSAGE_DIRECTIONS = ['OUTBOUND', 'INBOUND'] as const;
export type MessageDirection = (typeof MESSAGE_DIRECTIONS)[number];

/** What WhatsApp reports after accepting a message (its webhook). */
export const DELIVERY_STATUSES = ['SENT', 'DELIVERED', 'READ', 'FAILED'] as const;
export type DeliveryStatus = (typeof DELIVERY_STATUSES)[number];

export interface Message {
  channel: MessageChannel;
  /** Absent on rows written before inbound messages existed: those are OUTBOUND. */
  direction?: MessageDirection;
  kind: MessageKind;
  /** The account the message belongs to; absent for a guest booking. */
  userId?: Types.ObjectId;
  recipientName: string;
  /** E.164 phone number for WhatsApp and SMS, email address for email. */
  address: string;
  subject: string;
  body: string;
  /** The customer message template (customer_message_templates.ts) the text was made from. */
  templateKey?: string;
  /** Values of the template's own WhatsApp `{{1}}, {{2}}, ...`, used once Meta approved it. */
  templateParameters?: string[];
  templateButtonParameter?: string;
  /** A WhatsApp free-text reply (inside the 24-hour window), not a template. */
  freeText?: boolean;
  /** Meta's id of a WhatsApp message, received or sent. */
  providerMessageId?: string;
  /** The latest delivery report for a message we sent; empty until WhatsApp sends one. */
  deliveryStatus?: DeliveryStatus | null;
  bookingId?: Types.ObjectId;
  /** The domain event behind the message; with channel and address it makes sending safe to repeat. */
  eventId?: string;
  status: MessageStatus;
  /** Why it was not sent, in words for people. */
  detail?: string | null;
  attempts: number;
  lastAttemptAt?: Date;
  sentAt?: Date;
  /** Set on a message that was created by resending another one. */
  resendOf?: Types.ObjectId;
  createdAt?: Date;
  updatedAt?: Date;
}

export const messageSchema = new Schema<Message>(
  {
    channel: { type: String, enum: MESSAGE_CHANNELS, required: true },
    direction: { type: String, enum: MESSAGE_DIRECTIONS },
    kind: { type: String, enum: MESSAGE_KINDS, required: true },
    userId: { type: Schema.Types.ObjectId },
    recipientName: { type: String, required: true, maxlength: 120 },
    address: { type: String, required: true, maxlength: 254 },
    subject: { type: String, required: true, maxlength: 200 },
    body: { type: String, required: true, maxlength: 4000 },
    templateKey: { type: String, maxlength: 64 },
    templateParameters: { type: [String], default: undefined },
    templateButtonParameter: { type: String, maxlength: 200 },
    freeText: { type: Boolean },
    providerMessageId: { type: String, maxlength: 200 },
    deliveryStatus: { type: String, enum: [...DELIVERY_STATUSES, null] },
    bookingId: { type: Schema.Types.ObjectId },
    eventId: { type: String, maxlength: 120 },
    status: { type: String, enum: MESSAGE_STATUSES, required: true, default: 'QUEUED' },
    detail: { type: String, maxlength: 300, default: null },
    attempts: { type: Number, required: true, default: 0, min: 0 },
    lastAttemptAt: { type: Date },
    sentAt: { type: Date },
    resendOf: { type: Schema.Types.ObjectId },
  },
  { collection: 'messages', timestamps: true, versionKey: false },
);

messageSchema.index({ createdAt: -1 });
messageSchema.index({ userId: 1, createdAt: -1 });
messageSchema.index({ bookingId: 1 });
messageSchema.index(
  { providerMessageId: 1 },
  { partialFilterExpression: { providerMessageId: { $type: 'string' } } },
);
messageSchema.index(
  { eventId: 1, channel: 1, address: 1 },
  { unique: true, partialFilterExpression: { eventId: { $type: 'string' } } },
);

// ===== 1. VIEWS =====================================================================

export interface MessageView {
  id: string;
  at: string;
  channel: MessageChannel;
  direction: MessageDirection;
  kind: MessageKind;
  toName: string;
  address: string;
  subject: string;
  body: string;
  status: MessageStatus;
  /** WhatsApp's own report: whether the message reached the phone. Null until reported. */
  deliveryStatus: DeliveryStatus | null;
  /** Why it was not sent, in words for people. Empty when it was sent. */
  detail: string | null;
  attempts: number;
  bookingId: string | null;
  /** The booking's PNR, which screens show in place of the booking id. */
  pnr: string | null;
  sentAt: string | null;
  resendOfId: string | null;
}

type StoredMessage = Message & { _id: Types.ObjectId; createdAt: Date };

export function toMessageView(message: StoredMessage, pnr: string | null = null): MessageView {
  return {
    id: message._id.toHexString(),
    at: message.createdAt.toISOString(),
    channel: message.channel,
    direction: message.direction ?? 'OUTBOUND',
    kind: message.kind,
    toName: message.recipientName,
    address: message.address,
    subject: message.subject,
    body: message.body,
    status: message.status,
    deliveryStatus: message.deliveryStatus ?? null,
    detail: message.detail ?? null,
    attempts: message.attempts,
    bookingId: message.bookingId ? message.bookingId.toHexString() : null,
    pnr,
    sentAt: message.sentAt ? message.sentAt.toISOString() : null,
    resendOfId: message.resendOf ? message.resendOf.toHexString() : null,
  };
}

// ===== 2. SENDING (used by every feature that tells a customer something) ============

export interface SendMessageInput {
  channel: MessageChannel;
  kind: MessageKind;
  /** The account the message belongs to, so the person sees it in "Messages sent to me". */
  userId?: Types.ObjectId | undefined;
  recipientName: string;
  /** E.164 phone number for WhatsApp and SMS, email address for email. */
  address: string;
  subject: string;
  body: string;
  /** The template the text was made from, with the values of its own WhatsApp parameters. */
  template?:
    { key: string; parameters: string[]; buttonParameter?: string | undefined } | undefined;
  bookingId?: Types.ObjectId | undefined;
  /** The domain event that caused this message: sending it twice for one event does nothing. */
  eventId?: string | undefined;
  /**
   * The values behind the message (PNR, route, amount ...). With them, a kind that has a template
   * (message_templates.ts) goes out as its branded email and its approved WhatsApp template; without
   * them the plain subject and body are sent, as before.
   */
  variables?: Readonly<Record<string, string | undefined>> | undefined;
  /** The ticket PDF, sent with the email and as the WhatsApp header. Not stored with the message. */
  attachment?: { filename: string; content: Buffer; contentType: string } | undefined;
  /**
   * Email only: the text actually delivered when it holds a secret that must not be kept, such as
   * an invitation link (whoever has it can set the password). `body` is then the copy the log
   * keeps and shows, written without the secret. Not stored; a resend from the log sends `body`.
   */
  privateBody?: string | undefined;
  /**
   * WhatsApp only: send `body` as a free-text reply instead of a template. Allowed by Meta only
   * inside the 24-hour customer-care window; the caller (the WhatsApp assistant) checks it.
   */
  freeText?: boolean | undefined;
  /** Pre-determined delivery outcome (used e.g. for PUSH logged from notification dispatcher). */
  status?: MessageStatus | undefined;
  detail?: string | null | undefined;
}

/** What is only needed while the message is being delivered. */
interface DeliveryExtras {
  variables?: SendMessageInput['variables'];
  attachment?: SendMessageInput['attachment'];
  privateBody?: SendMessageInput['privateBody'];
}

const escapeHtml = (text: string): string =>
  text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

/** Whether the template carries the ticket PDF (its WhatsApp header). */
const needsTicketPdf = (templateKey: string | undefined): boolean =>
  CUSTOMER_MESSAGE_TEMPLATES.some(
    (template) => template.key === templateKey && 'document' in template && template.document,
  );

/** The approved template to send on WhatsApp while Meta has not approved `templateKey` yet. */
const untilApproved = (templateKey: string): CustomerTemplateKey | undefined => {
  const found = CUSTOMER_MESSAGE_TEMPLATES.find((template) => template.key === templateKey);
  return found && 'whatsAppUntilApproved' in found
    ? (found.whatsAppUntilApproved as CustomerTemplateKey)
    : undefined;
};

/** WhatsApp template parameters cannot hold line breaks, tabs or long runs of spaces. */
const forTemplate = (text: string): string => text.replace(/\s+/g, ' ').trim().slice(0, 900);

/**
 * Sends one WhatsApp message, SMS or email and keeps a copy in the `messages` log, whatever the
 * outcome: SENT, SKIPPED (the channel is not set up) or FAILED (the provider refused it). A
 * provider being down never throws to the caller, so a booking is never lost because a message
 * could not be sent. The log is what the customer reads in "Messages sent to me" and what an
 * administrator resends from.
 */
@Injectable()
export class MessageSenderService {
  private readonly logger = new Logger(MessageSenderService.name);

  constructor(
    @InjectModel(MESSAGE_MODEL) private readonly model: Model<Message>,
    private readonly email: EmailService,
    private readonly whatsAppSettings: WhatsAppSettingsStore,
    @Inject(WHATSAPP_PROVIDER) private readonly whatsApp: WhatsAppProvider,
    @Inject(SMS_PROVIDER) private readonly sms: SmsProvider,
  ) {}

  async send(input: SendMessageInput): Promise<MessageView> {
    const existing = input.eventId
      ? await this.model
          .findOne({ eventId: input.eventId, channel: input.channel, address: input.address })
          .lean<StoredMessage>()
          .exec()
      : null;
    // The same event again: leave what was delivered alone, retry only what failed
    if (existing && existing.status !== 'FAILED') return toMessageView(existing);

    if (input.channel === 'PUSH') {
      const status = input.status ?? 'SENT';
      const detail = input.detail ?? null;
      const now = new Date();
      if (existing) {
        const updated = await this.model
          .findByIdAndUpdate(
            existing._id,
            {
              $set: {
                status,
                detail,
                lastAttemptAt: now,
                ...(status === 'SENT' ? { sentAt: now } : {}),
              },
              $inc: { attempts: 1 },
            },
            { new: true },
          )
          .lean<StoredMessage>()
          .exec();
        return toMessageView(updated ?? { ...existing, status, detail });
      }
      const doc = await this.model.create({
        channel: 'PUSH',
        kind: input.kind,
        ...(input.userId ? { userId: input.userId } : {}),
        recipientName: input.recipientName,
        address: input.address,
        subject: input.subject,
        body: input.body,
        ...(input.bookingId ? { bookingId: input.bookingId } : {}),
        ...(input.eventId ? { eventId: input.eventId } : {}),
        status,
        detail,
        attempts: 1,
        lastAttemptAt: now,
        ...(status === 'SENT' ? { sentAt: now } : {}),
      });
      return toMessageView(doc.toObject() as StoredMessage);
    }

    if (!existing) input = await this.withApprovedWhatsApp(input);
    const record =
      existing ??
      ((
        await this.model.create({
          channel: input.channel,
          kind: input.kind,
          ...(input.userId ? { userId: input.userId } : {}),
          recipientName: input.recipientName,
          address: input.address,
          subject: input.subject,
          body: input.body,
          ...(input.freeText && input.channel === 'WHATSAPP' ? { freeText: true } : {}),
          ...(input.template
            ? {
                templateKey: input.template.key,
                templateParameters: input.template.parameters,
                ...(input.template.buttonParameter
                  ? { templateButtonParameter: input.template.buttonParameter }
                  : {}),
              }
            : {}),
          ...(input.bookingId ? { bookingId: input.bookingId } : {}),
          ...(input.eventId ? { eventId: input.eventId } : {}),
          status: 'QUEUED',
          attempts: 0,
        })
      ).toObject() as StoredMessage);
    return this.attempt(record, {
      variables: input.variables,
      attachment: input.attachment,
      privateBody: input.privateBody,
    });
  }

  /**
   * A new WhatsApp template Meta has not approved yet goes out as the approved one it replaces, and
   * the log keeps the words really sent.
   */
  private async withApprovedWhatsApp(input: SendMessageInput): Promise<SendMessageInput> {
    if (input.channel !== 'WHATSAPP' || !input.template || !input.variables) return input;
    const older = untilApproved(input.template.key);
    if (!older) return input;
    const { approvedTemplateKeys } = await this.whatsAppSettings.effective();
    if (approvedTemplateKeys.includes(input.template.key) || !approvedTemplateKeys.includes(older))
      return input;
    const filled = fillCustomerMessage(older, input.variables);
    return {
      ...input,
      subject: filled.subject,
      body: filled.text,
      template: { key: filled.key, parameters: filled.whatsAppParameters },
    };
  }

  /**
   * Keeps a copy of a WhatsApp message the person sent us (the assistant on WhatsApp). Nothing
   * is delivered. `userId` is set only when the number belongs to a verified customer account.
   */
  async recordInbound(input: {
    kind: MessageKind;
    userId?: Types.ObjectId | undefined;
    recipientName: string;
    address: string;
    subject: string;
    body: string;
    providerMessageId: string;
  }): Promise<MessageView> {
    const doc = await this.model.create({
      channel: 'WHATSAPP',
      direction: 'INBOUND',
      kind: input.kind,
      ...(input.userId ? { userId: input.userId } : {}),
      recipientName: input.recipientName.slice(0, 120),
      address: input.address,
      subject: input.subject.slice(0, 200),
      body: input.body.slice(0, 4000),
      providerMessageId: input.providerMessageId.slice(0, 200),
      status: 'RECEIVED',
      attempts: 0,
    });
    return toMessageView(doc.toObject() as StoredMessage);
  }

  /** Tries the channel once more for an existing record and stores the outcome. */
  async attempt(record: StoredMessage, extras: DeliveryExtras = {}): Promise<MessageView> {
    const outcome = await this.deliver(record, extras);
    const now = new Date();
    const updated = await this.model
      .findByIdAndUpdate(
        record._id,
        {
          $set: {
            status: outcome.status,
            detail: outcome.detail ?? null,
            lastAttemptAt: now,
            // A new attempt has a new id; the old report no longer describes it
            ...(outcome.providerMessageId
              ? { providerMessageId: outcome.providerMessageId, deliveryStatus: null }
              : {}),
            ...(outcome.status === 'SENT' ? { sentAt: now } : {}),
          },
          $inc: { attempts: 1 },
        },
        { new: true },
      )
      .lean<StoredMessage>()
      .exec();
    return toMessageView(updated ?? { ...record, status: outcome.status });
  }

  /**
   * Records WhatsApp's delivery report for a message we sent. Reports can arrive out of order, so
   * a later stage is never replaced by an earlier one. A failure marks the message FAILED with
   * Meta's error code, so it shows in the message log and can be resent.
   */
  async applyDeliveryReport(report: {
    providerMessageId: string;
    status: DeliveryStatus;
    errorCode?: number | undefined;
  }): Promise<boolean> {
    const replaceable: Record<DeliveryStatus, Array<DeliveryStatus | null>> = {
      SENT: [null],
      DELIVERED: [null, 'SENT'],
      READ: [null, 'SENT', 'DELIVERED'],
      FAILED: [null, 'SENT'],
    };
    const failed = report.status === 'FAILED';
    const detail = failed
      ? `WhatsApp could not deliver it (error ${report.errorCode ?? 'unknown'}).`
      : null;
    const updated = await this.model
      .findOneAndUpdate(
        {
          providerMessageId: report.providerMessageId.slice(0, 200),
          channel: 'WHATSAPP',
          direction: { $ne: 'INBOUND' },
          deliveryStatus: { $in: replaceable[report.status] },
        },
        {
          $set: {
            deliveryStatus: report.status,
            ...(failed ? { status: 'FAILED', detail } : {}),
          },
        },
        { new: true },
      )
      .lean<StoredMessage>()
      .exec();
    if (updated && failed) {
      this.logger.warn({ messageId: updated._id.toHexString() }, detail);
    }
    return updated !== null;
  }

  private async deliver(
    record: StoredMessage,
    extras: DeliveryExtras,
  ): Promise<{
    status: Exclude<MessageStatus, 'QUEUED'>;
    detail?: string;
    providerMessageId?: string | undefined;
  }> {
    try {
      if (record.channel === 'PUSH') {
        return { status: 'SENT' };
      }
      if (record.channel === 'EMAIL') {
        const branded = extras.variables
          ? renderEmail(record.kind, extras.variables, record.templateKey)
          : null;
        const text = extras.privateBody ?? record.body;
        await this.email.send({
          to: record.address,
          subject: branded?.subject ?? record.subject,
          text: branded?.text ?? text,
          html:
            branded?.html ??
            `<p><strong>${escapeHtml(record.subject)}</strong></p><p>${escapeHtml(text).replaceAll('\n', '<br>')}</p>`,
          attachments: [
            ...(branded
              ? [
                  {
                    filename: 'abra-logo.png',
                    content: Buffer.from(ABRA_LOGO_PNG_BASE64, 'base64'),
                    contentType: 'image/png',
                    cid: EMAIL_LOGO_CID,
                  },
                ]
              : []),
            ...(extras.attachment ? [extras.attachment] : []),
          ],
        });
        return { status: 'SENT' };
      }
      if (record.channel === 'SMS') {
        await this.sms.send({
          to: record.address,
          body: record.body,
          purpose: 'NOTIFICATION',
          ...(record.templateKey ? { templateKey: record.templateKey } : {}),
        });
        return { status: 'SENT' };
      }
      const settings = await this.whatsAppSettings.effective();
      if (!settings.enabled) {
        return { status: 'SKIPPED', detail: 'WhatsApp is turned off.' };
      }
      if (record.freeText) {
        if (!this.whatsApp.sendText) {
          return { status: 'SKIPPED', detail: 'This WhatsApp provider cannot send replies.' };
        }
        const reply = await this.whatsApp.sendText({ to: record.address, text: record.body });
        return { status: 'SENT', providerMessageId: reply?.providerMessageId };
      }
      // The template's own version once Meta approved it; the general template until then
      if (record.templateKey && settings.approvedTemplateKeys.includes(record.templateKey)) {
        // The template's own language code from WhatsApp Manager; never guessed
        const languageCode =
          settings.templateLanguages[record.templateKey] ?? settings.notificationTemplateLanguage;
        if (!languageCode) {
          return {
            status: 'SKIPPED',
            detail: `No language code is set for the template ${record.templateKey}.`,
          };
        }
        const withDocument = needsTicketPdf(record.templateKey);
        if (withDocument && !extras.attachment) {
          return {
            status: 'FAILED',
            detail: 'The ticket PDF for the document header could not be made.',
          };
        }
        const sent = await this.whatsApp.sendTemplate({
          to: record.address,
          templateName: record.templateKey,
          languageCode,
          bodyParameters: record.templateParameters ?? [],
          ...(withDocument && extras.attachment ? { documentHeader: extras.attachment } : {}),
          ...(record.templateButtonParameter
            ? { urlButtonParameter: record.templateButtonParameter }
            : {}),
          purpose: 'NOTIFICATION',
        });
        return { status: 'SENT', providerMessageId: sent?.providerMessageId };
      }
      if (!settings.notificationTemplateName || !settings.notificationTemplateLanguage) {
        return { status: 'SKIPPED', detail: 'No WhatsApp notification template is set up.' };
      }
      const general = await this.whatsApp.sendTemplate({
        to: record.address,
        templateName: settings.notificationTemplateName,
        languageCode: settings.notificationTemplateLanguage,
        bodyParameters: [forTemplate(record.subject), forTemplate(record.body)],
        purpose: 'NOTIFICATION',
      });
      return { status: 'SENT', providerMessageId: general?.providerMessageId };
    } catch (error) {
      if (
        error instanceof EmailDeliveryError &&
        (error.code === 'NOT_CONFIGURED' || error.code === 'DISABLED')
      ) {
        return { status: 'SKIPPED', detail: error.message };
      }
      // Only text written for people is kept, never a provider's raw answer
      const detail =
        error instanceof EmailDeliveryError || error instanceof WhatsAppDeliveryError
          ? error.message
          : 'The channel could not be used.';
      this.logger.warn({ channel: record.channel, messageId: record._id.toHexString() }, detail);
      return { status: 'FAILED', detail };
    }
  }
}

// ===== 3. ADMIN: LIST, READ, RESEND ==================================================

export interface MessageListQuery {
  q?: string | undefined;
  channel?: MessageChannel | undefined;
  kind?: MessageKind | undefined;
  status?: MessageStatus | undefined;
  from?: string | undefined;
  to?: string | undefined;
  /** Only messages made today in India (the page's "Sent today" card). */
  today?: boolean | undefined;
  bookingId?: string | undefined;
  page: number;
  pageSize: number;
}

const IST_OFFSET_MS = 330 * 60 * 1000;

/** Today in India, from midnight to the next midnight, as instants. */
export function indiaToday(now: Date = new Date()): { $gte: Date; $lt: Date } {
  const shifted = new Date(now.getTime() + IST_OFFSET_MS);
  const midnight = Date.UTC(shifted.getUTCFullYear(), shifted.getUTCMonth(), shifted.getUTCDate()) - IST_OFFSET_MS;
  return { $gte: new Date(midnight), $lt: new Date(midnight + 24 * 60 * 60 * 1000) };
}

/** The admin "Messages sent" page: every WhatsApp message, SMS and email, newest first. */
@Injectable()
export class MessagesAdminManageService {
  private readonly logger = new Logger(MessagesAdminManageService.name);

  constructor(
    @InjectModel(MESSAGE_MODEL) private readonly model: Model<Message>,
    private readonly sender: MessageSenderService,
    private readonly changes: AuditedChangeRunner,
    // The tickets module is looked up when needed, so messages does not depend on it to start
    private readonly modules: ModuleRef,
  ) {}

  async list(query: MessageListQuery): Promise<PaginatedResult<MessageView>> {
    const filter: QueryFilter<Message> = {};
    if (query.channel) filter.channel = query.channel;
    if (query.kind) filter.kind = query.kind;
    if (query.status) filter.status = query.status;
    const range = query.today ? indiaToday() : dayRange(query);
    if (range) filter.createdAt = range;
    if (query.bookingId && isValidObjectId(query.bookingId)) {
      filter.bookingId = new Types.ObjectId(query.bookingId);
    }
    if (query.q) {
      const pattern = new RegExp(escapeRegExp(query.q.trim()), 'i');
      filter.$or = [{ recipientName: pattern }, { address: pattern }, { subject: pattern }];
    }
    const [items, total] = await Promise.all([
      this.model
        .find(filter)
        .sort({ createdAt: -1, _id: -1 })
        .skip(skipOf(query))
        .limit(query.pageSize)
        .lean<StoredMessage[]>()
        .exec(),
      this.model.countDocuments(filter).exec(),
    ]);
    const pnrs = await this.pnrsOf(items);
    return new PaginatedResult(
      items.map((m) => toMessageView(m, m.bookingId ? (pnrs.get(m.bookingId.toHexString()) ?? null) : null)),
      query.page,
      query.pageSize,
      total,
    );
  }

  async get(id: string): Promise<MessageView> {
    const message = await this.find(id);
    const pnrs = await this.pnrsOf([message]);
    return toMessageView(message, message.bookingId ? (pnrs.get(message.bookingId.toHexString()) ?? null) : null);
  }

  /** PNRs of the bookings these messages are about, by booking id text. */
  private async pnrsOf(messages: Array<{ bookingId?: Types.ObjectId }>): Promise<Map<string, string>> {
    const ids = messages.map((m) => m.bookingId).filter((id): id is Types.ObjectId => !!id);
    if (ids.length === 0) return new Map();
    const rows = await this.model.db
      .collection<{ _id: Types.ObjectId; pnr?: string }>('bookings')
      .find({ _id: { $in: ids } }, { projection: { pnr: 1 } })
      .toArray();
    return new Map(rows.filter((r) => r.pnr).map((r) => [r._id.toHexString(), r.pnr!]));
  }

  /** Sends the same message again and writes who did it to the audit trail. */
  async resend(
    actor: AuthenticatedUserActor,
    id: string,
    client: ClientRequestInfo,
  ): Promise<MessageView> {
    const message = await this.find(id);
    if (message.channel === 'PUSH') {
      throw new ApiException('VALIDATION_FAILED', 'Push notifications cannot be resent.');
    }
    // A received message is not ours to send; a free-text reply may be outside Meta's 24-hour window
    if (message.direction === 'INBOUND' || message.freeText) {
      throw new ApiException(
        'VALIDATION_FAILED',
        'Assistant conversations on WhatsApp cannot be resent.',
      );
    }
    // The channel is tried first, outside any database transaction; the audit entry follows
    const result = await this.sender.attempt(message, await this.ticketFor(message));
    await this.changes.run<StoredMessage>({
      actor,
      client,
      action: 'message.resent',
      entityType: 'message',
      before: { status: message.status, attempts: message.attempts },
      apply: () => Promise.resolve(message),
      describe: () => ({ status: result.status, attempts: result.attempts }),
    });
    return result;
  }

  /** The ticket PDF is not stored with the message, so a resend makes it again. */
  private async ticketFor(message: StoredMessage): Promise<DeliveryExtras> {
    if (!message.bookingId || !needsTicketPdf(message.templateKey)) return {};
    try {
      const tickets = this.modules.get(TicketsCustomerService, { strict: false });
      const file = await tickets.pdfForBooking(message.bookingId.toHexString());
      return {
        attachment: {
          filename: file.fileName,
          content: file.body,
          contentType: 'application/pdf',
        },
      };
    } catch (error) {
      // For example a cancelled booking has no ticket; the attempt records what is missing
      this.logger.warn(
        { messageId: message._id.toHexString() },
        error instanceof Error ? error.message : 'The ticket PDF could not be made',
      );
      return {};
    }
  }

  private async find(id: string): Promise<StoredMessage> {
    const message = isValidObjectId(id)
      ? await this.model.findById(id).lean<StoredMessage>().exec()
      : null;
    if (!message) throw new ApiException('RESOURCE_NOT_FOUND', 'That message was not found');
    return message;
  }
}
