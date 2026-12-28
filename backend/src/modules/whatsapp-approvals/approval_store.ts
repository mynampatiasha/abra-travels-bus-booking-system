import { randomBytes } from 'node:crypto';
import { Schema, type Types } from 'mongoose';

/*
 * One row for each approval message sent on WhatsApp with buttons. The button carries only an
 * unguessable token; what it acts on, who it was sent to and which number may use it are read
 * from the row, never from the message.
 */

export const APPROVAL_KINDS = ['KYC', 'BANK', 'SOS'] as const;
export type ApprovalKind = (typeof APPROVAL_KINDS)[number];

/**
 * The names of the staff templates to create in WhatsApp Manager. An administrator ticks each
 * one as approved (with its language) in Settings; until then the general notification is sent.
 */
export const APPROVAL_TEMPLATE_KEYS = [
  'abra_kyc_approval',
  'abra_bank_approval',
  'abra_sos_alert',
  'abra_kyc_review',
  'abra_bank_review',
  'abra_sos_review',
] as const;
export const APPROVAL_TEMPLATE_OF: Readonly<Record<ApprovalKind, string>> = {
  KYC: APPROVAL_TEMPLATE_KEYS[0],
  BANK: APPROVAL_TEMPLATE_KEYS[1],
  SOS: APPROVAL_TEMPLATE_KEYS[2],
};
/**
 * The same messages with only the "View Details" button: the person approves, rejects or
 * acknowledges in the admin app. Once one is ticked as approved it replaces the template above.
 */
export const VIEW_TEMPLATE_OF: Readonly<Record<ApprovalKind, string>> = {
  KYC: APPROVAL_TEMPLATE_KEYS[3],
  BANK: APPROVAL_TEMPLATE_KEYS[4],
  SOS: APPROVAL_TEMPLATE_KEYS[5],
};

export const KEEP_APPROVALS_DAYS = 30;

export const WHATSAPP_APPROVAL_MODEL = 'WhatsAppApproval';

export interface WhatsAppApproval {
  token: string;
  kind: ApprovalKind;
  /** The onboarding submission, operator or SOS alert. */
  targetId: string;
  /** Which send of the thing this is about; a later one makes this message out of date. */
  version: string;
  userId: Types.ObjectId;
  /** E.164: only this number can use the buttons. */
  phone: string;
  eventId: string;
  sentAt?: Date | null;
  expiresAt: Date;
  /** Set while the person was asked why they reject; their next message is the reason. */
  awaitingReasonUntil?: Date | null;
}

export type StoredApproval = WhatsAppApproval & { _id: Types.ObjectId };

export const whatsAppApprovalSchema = new Schema<WhatsAppApproval>(
  {
    token: { type: String, required: true, unique: true },
    kind: { type: String, enum: APPROVAL_KINDS, required: true },
    targetId: { type: String, required: true },
    version: { type: String, default: '' },
    userId: { type: Schema.Types.ObjectId, required: true },
    phone: { type: String, required: true },
    eventId: { type: String, required: true },
    sentAt: { type: Date, default: null },
    expiresAt: { type: Date, required: true },
    awaitingReasonUntil: { type: Date, default: null },
  },
  { collection: 'whatsapp_approvals', timestamps: true, versionKey: false },
);
whatsAppApprovalSchema.index({ eventId: 1, userId: 1 }, { unique: true });
whatsAppApprovalSchema.index({ phone: 1, awaitingReasonUntil: 1 });
whatsAppApprovalSchema.index({ expiresAt: 1 }, { expireAfterSeconds: 0 });

export type ApprovalAction = 'approve' | 'reject' | 'ack';

const PAYLOAD = /^abra_appr:([a-f0-9]{32}):(approve|reject|ack)$/;
export const PAYLOAD_PREFIX = 'abra_appr:';

export const newApprovalToken = (): string => randomBytes(16).toString('hex');
export const buttonPayload = (token: string, action: ApprovalAction): string =>
  `${PAYLOAD_PREFIX}${token}:${action}`;

export function parseButtonPayload(
  payload: string,
): { token: string; action: ApprovalAction } | undefined {
  const match = PAYLOAD.exec(payload);
  return match ? { token: match[1]!, action: match[2] as ApprovalAction } : undefined;
}
