import { Injectable } from '@nestjs/common';
import { InjectModel } from '@nestjs/mongoose';
import { type Model, Schema, type Types } from 'mongoose';
import { ALL_PERMISSIONS_WILDCARD } from '../rbac/permissions/permission-registry';
import { RoleRepository } from '../rbac/repositories/role.repository';
import { UsersService } from '../users/services/users.service';

/**
 * Who Abra has chosen to be told about each kind of work: KYC files, bank accounts, and the
 * three SOS levels. A chosen person counts only while they are an active staff member whose role
 * holds the matching permission, so a person who left or lost the role is never the only one told.
 */

export const APPROVER_KINDS = ['kyc', 'bank', 'sosL1', 'sosL2', 'sosL3'] as const;
export type ApproverKind = (typeof APPROVER_KINDS)[number];

export const APPROVER_PERMISSION: Readonly<Record<ApproverKind, string>> = {
  kyc: 'documents.review',
  bank: 'operators.approve',
  // Whoever is told about an SOS must be able to acknowledge it
  sosL1: 'safety.manage',
  sosL2: 'safety.manage',
  sosL3: 'safety.manage',
};

export const NOTIFICATION_APPROVERS_MODEL = 'NotificationApprovers';
export const APPROVERS_KEY = 'global';

export type NotificationApprovers = { key: string } & Partial<
  Record<ApproverKind, Types.ObjectId[]>
>;

export const notificationApproversSchema = new Schema<NotificationApprovers>(
  {
    key: { type: String, required: true, unique: true },
    kyc: [{ type: Schema.Types.ObjectId }],
    bank: [{ type: Schema.Types.ObjectId }],
    sosL1: [{ type: Schema.Types.ObjectId }],
    sosL2: [{ type: Schema.Types.ObjectId }],
    sosL3: [{ type: Schema.Types.ObjectId }],
  },
  { collection: 'notification_approvers', timestamps: true, versionKey: false },
);

export interface StaffPerson {
  _id: Types.ObjectId;
  name?: string | undefined;
  email?: string | undefined;
  phone?: string | undefined;
}

@Injectable()
export class ApproverDirectory {
  constructor(
    @InjectModel(NOTIFICATION_APPROVERS_MODEL)
    private readonly model: Model<NotificationApprovers>,
    private readonly roles: RoleRepository,
    private readonly users: UsersService,
  ) {}

  /** Active staff whose role holds the permission this kind needs. */
  async eligible(kind: ApproverKind): Promise<StaffPerson[]> {
    const permission = APPROVER_PERMISSION[kind];
    const roleIds = (await this.roles.findAll())
      .filter(
        (role) =>
          role.permissionKeys.includes(ALL_PERMISSIONS_WILDCARD) ||
          role.permissionKeys.includes(permission),
      )
      .map((role) => role._id);
    const users = await this.users.findActiveByRoleIds(roleIds);
    return users.filter((user) => user.userType === 'STAFF');
  }

  /** The stored choice, whether or not each person still qualifies. */
  async stored(): Promise<Record<ApproverKind, string[]>> {
    const doc = await this.model
      .findOne({ key: APPROVERS_KEY })
      .lean<NotificationApprovers>()
      .exec();
    return Object.fromEntries(
      APPROVER_KINDS.map((kind) => [kind, (doc?.[kind] ?? []).map((id) => id.toHexString())]),
    ) as Record<ApproverKind, string[]>;
  }

  /** The chosen people who still qualify; empty when nobody was chosen. */
  async chosen(kind: ApproverKind): Promise<StaffPerson[]> {
    const ids = new Set((await this.stored())[kind]);
    if (ids.size === 0) return [];
    return (await this.eligible(kind)).filter((person) => ids.has(person._id.toHexString()));
  }

  /** Who to tell about KYC or bank work: the chosen people, else everybody who could do it. */
  async recipientsFor(kind: 'kyc' | 'bank'): Promise<StaffPerson[]> {
    const chosen = await this.chosen(kind);
    return chosen.length > 0 ? chosen : this.eligible(kind);
  }
}
