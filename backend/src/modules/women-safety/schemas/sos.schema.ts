import { Schema, type Types } from 'mongoose';

export const SOS_MODEL = 'SosAlert';

export type SosRaisedBy = 'CUSTOMER' | 'DRIVER';
export type SosStatus = 'TRIGGERED' | 'ACKNOWLEDGED' | 'ESCALATED' | 'RESOLVED' | 'FALSE_ALARM' | 'CANCELLED';
export type SosSeverity = 'HIGH' | 'CRITICAL';

export interface SosNote {
  authorId: Types.ObjectId;
  authorName: string;
  note: string;
  createdAt: Date;
}

export interface SosAlert {
  _id?: Types.ObjectId;
  alertNumber: string;
  tripId?: Types.ObjectId;
  bookingId?: Types.ObjectId;
  pnr?: string;
  operatorId?: Types.ObjectId;
  busRegistration?: string;
  raisedBy: SosRaisedBy;
  raisedById: Types.ObjectId;
  raisedByName: string;
  contactPhone: string;
  latitude?: number;
  longitude?: number;
  address?: string;
  reason?: string;
  severity: SosSeverity;
  status: SosStatus;
  acknowledgedAt?: Date;
  acknowledgedBy?: Types.ObjectId;
  acknowledgedByName?: string;
  escalatedAt?: Date;
  escalatedBy?: Types.ObjectId;
  escalatedTo?: string;
  /** The approver levels already told; empty when no levels were set up. */
  notifiedLevels?: number[];
  resolvedAt?: Date;
  resolvedBy?: Types.ObjectId;
  resolvedByName?: string;
  resolutionReason?: string;
  proofFileIds?: string[];
  notes?: SosNote[];
  /** The operator's staff member who said "I am handling this". Does not change the status. */
  operatorHandling?: { byId: Types.ObjectId; byName: string; at: Date };
  /** Short updates the operator wrote for the safety team. */
  operatorUpdates?: SosNote[];
  createdAt?: Date;
  updatedAt?: Date;
}

export const sosAlertSchema = new Schema<SosAlert>(
  {
    alertNumber: { type: String, required: true, unique: true, index: true },
    tripId: { type: Schema.Types.ObjectId, index: true },
    bookingId: { type: Schema.Types.ObjectId, index: true },
    pnr: { type: String },
    operatorId: { type: Schema.Types.ObjectId, index: true },
    busRegistration: { type: String },
    raisedBy: { type: String, enum: ['CUSTOMER', 'DRIVER'], required: true },
    raisedById: { type: Schema.Types.ObjectId, required: true, index: true },
    raisedByName: { type: String, required: true },
    contactPhone: { type: String, default: '' },
    latitude: { type: Number },
    longitude: { type: Number },
    address: { type: String },
    reason: { type: String },
    severity: { type: String, enum: ['HIGH', 'CRITICAL'], default: 'CRITICAL' },
    status: {
      type: String,
      enum: ['TRIGGERED', 'ACKNOWLEDGED', 'ESCALATED', 'RESOLVED', 'FALSE_ALARM', 'CANCELLED'],
      default: 'TRIGGERED',
      index: true,
    },
    acknowledgedAt: { type: Date },
    acknowledgedBy: { type: Schema.Types.ObjectId },
    acknowledgedByName: { type: String },
    escalatedAt: { type: Date },
    escalatedBy: { type: Schema.Types.ObjectId },
    escalatedTo: { type: String },
    notifiedLevels: { type: [Number], default: undefined },
    resolvedAt: { type: Date },
    resolvedBy: { type: Schema.Types.ObjectId },
    resolvedByName: { type: String },
    resolutionReason: { type: String },
    proofFileIds: [{ type: String }],
    notes: [
      {
        authorId: { type: Schema.Types.ObjectId },
        authorName: { type: String },
        note: { type: String },
        createdAt: { type: Date, default: Date.now },
      },
    ],
    // No defaults: alerts the operator never answered stay as they were
    operatorHandling: {
      type: new Schema(
        {
          byId: { type: Schema.Types.ObjectId },
          byName: { type: String },
          at: { type: Date },
        },
        { _id: false },
      ),
      default: undefined,
    },
    operatorUpdates: {
      type: [
        new Schema(
          {
            authorId: { type: Schema.Types.ObjectId },
            authorName: { type: String },
            note: { type: String },
            createdAt: { type: Date },
          },
          { _id: false },
        ),
      ],
      default: undefined,
    },
  },
  { collection: 'sos_alerts', timestamps: true, versionKey: false },
);
