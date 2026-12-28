import { type ClientSession, type Model, type Types } from 'mongoose';
import { ApiException } from '../../common/errors/api-exception';
import { type UserType } from '../../common/request-context/request-actor';
import { identityHoldingStatusFilter, type User } from './schemas/user.schema';

/*
 * One email and one phone number may be used once per kind of account: a person can be a
 * customer, a driver, operator staff and admin staff with the same contact details. The app the
 * person signs in to decides which account is used. Deleted accounts (DEACTIVATED) keep their
 * details for Restore but no longer reserve them.
 */

/** How the account kind is named in messages to people. */
export function accountKindLabel(userType: UserType): string {
  switch (userType) {
    case 'CUSTOMER':
      return 'customer';
    case 'DRIVER':
      return 'driver';
    case 'OPERATOR_STAFF':
      return 'operator';
    case 'STAFF':
      return 'staff';
    case 'PARTNER_USER':
      return 'partner';
  }
}

/** "This email is already used by another customer account." */
export function identityTakenMessage(field: 'email' | 'phone', userType: UserType): string {
  const what = field === 'email' ? 'email' : 'phone number';
  return `This ${what} is already used by another ${accountKindLabel(userType)} account.`;
}

/**
 * Before a deleted account is brought back: its email and phone must not have been taken by
 * another (not deleted) account of the same kind in the meantime.
 */
export async function assertIdentityFreeForRestore(
  users: Model<User>,
  account: { _id: Types.ObjectId; userType: UserType; email?: string | null; phone?: string | null },
  session?: ClientSession,
): Promise<void> {
  for (const field of ['phone', 'email'] as const) {
    const value = account[field];
    if (typeof value !== 'string' || value === '') continue;
    const taken = await users
      .exists({
        [field]: value,
        userType: account.userType,
        _id: { $ne: account._id },
        ...identityHoldingStatusFilter(),
      })
      .session(session ?? null)
      .exec();
    if (taken) {
      const what = field === 'email' ? 'email' : 'phone';
      throw new ApiException(
        'ALREADY_REGISTERED',
        `This ${what} is now used by another ${accountKindLabel(account.userType)} account. Change it before restoring.`,
        { field },
      );
    }
  }
}

/** Which identity field a MongoDB duplicate-key error is about, when it can tell. */
export function duplicateIdentityField(error: unknown): 'email' | 'phone' | undefined {
  const pattern = (error as { keyPattern?: Record<string, unknown> }).keyPattern ?? {};
  if ('phone' in pattern) return 'phone';
  if ('email' in pattern) return 'email';
  return undefined;
}
