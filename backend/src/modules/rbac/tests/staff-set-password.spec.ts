import { type ExecutionContext } from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { Types } from 'mongoose';
import { ApiException } from '../../../common/errors/api-exception';
import { type ClientRequestInfo } from '../../../common/http/client-request-info';
import {
  type AuthenticatedUserActor,
  type RequestActor,
} from '../../../common/request-context/request-actor';
import { RequestContextService } from '../../../common/request-context/request-context.service';
import { REQUIRED_PERMISSIONS } from '../decorators/require-permission.decorator';
import { PermissionGuard } from '../guards/permission.guard';
import { type AuthorizationService } from '../services/authorization.service';
import { findUndeclaredEndpoints } from '../services/endpoint-access-declaration.check';
import { SetStaffPasswordDto, StaffAdminManageController } from '../staff_admin_manage';
import { StaffAdminManageService } from '../staff_admin_manage.service';

/*
 * POST admin/staff/:id/password: an admin gives a staff member a new password. Unit checks with
 * fakes only (no database): permission, password policy, hashing, sign-out, audit, self-reset.
 */

const ADMIN_ID = new Types.ObjectId().toHexString();
const STAFF_ID = new Types.ObjectId();
const PASSWORD = 'Blue-Harbour-42';
const HASH = 'hashed:Blue-Harbour-42';

const ADMIN: AuthenticatedUserActor = {
  actorType: 'USER',
  userId: ADMIN_ID,
  dataScope: { type: 'ALL', operatorIds: [] },
  userType: 'STAFF',
  sessionId: 'admin-session',
  permissionVersion: 1,
  roleIds: [],
  mfaEnrollmentPending: false,
} as unknown as AuthenticatedUserActor;

const CLIENT = { ip: '127.0.0.1', userAgent: 'jest' } as unknown as ClientRequestInfo;

interface AuditCall {
  action: string;
  entityType: string;
  before: Record<string, unknown>;
  after: Record<string, unknown>;
}

function setup(staff: Record<string, unknown> | null = defaultStaff()) {
  const order: string[] = [];
  const audits: AuditCall[] = [];
  const updates: Array<{ id: unknown; update: Record<string, unknown>; options: unknown }> = [];
  const revokes: Array<{ userId: string; reason: string; options: unknown }> = [];
  const hashed: string[] = [];

  const userModel = {
    findOne: jest.fn(() => ({ exec: () => Promise.resolve(staff) })),
    findByIdAndUpdate: jest.fn((id: unknown, update: Record<string, unknown>, options: unknown) => {
      order.push('update');
      updates.push({ id, update, options });
      const set = (update.$set ?? {}) as Record<string, unknown>;
      return { exec: () => Promise.resolve({ ...staff, ...set }) };
    }),
  };
  const sessionsService = {
    revokeAllForUser: jest.fn((userId: string, reason: string, options: unknown) => {
      order.push('revoke');
      revokes.push({ userId, reason, options });
      return Promise.resolve(3);
    }),
  };
  const hasher = {
    hash: jest.fn((plain: string) => {
      hashed.push(plain);
      return Promise.resolve(`hashed:${plain}`);
    }),
  };
  const auditedChanges = {
    run: jest.fn(
      async (change: {
        action: string;
        entityType: string;
        before: Record<string, unknown>;
        apply: (session: unknown) => Promise<unknown>;
        describe: (record: unknown) => Record<string, unknown>;
      }) => {
        const record = await change.apply('db-session');
        order.push('audit');
        audits.push({
          action: change.action,
          entityType: change.entityType,
          before: change.before,
          after: change.describe(record),
        });
        return record;
      },
    ),
  };

  const service = new StaffAdminManageService(
    userModel as never,
    {} as never,
    {} as never,
    {} as never,
    {} as never,
    sessionsService as never,
    {} as never,
    hasher as never,
    {} as never,
    {} as never,
    auditedChanges as never,
  );
  return { service, userModel, sessionsService, hasher, audits, updates, revokes, hashed, order };
}

function defaultStaff(): Record<string, unknown> {
  return {
    _id: STAFF_ID,
    name: 'Asha Menon',
    email: 'asha.menon@abra.example',
    phone: '+919876543210',
    userType: 'STAFF',
    status: 'ACTIVE',
    mustChangePassword: false,
    passwordHash: 'hashed:old',
  };
}

async function codeOf(work: Promise<unknown>): Promise<string | undefined> {
  try {
    await work;
    return undefined;
  } catch (error) {
    if (error instanceof ApiException) return error.code;
    throw error;
  }
}

describe('POST admin/staff/:id/password — permission', () => {
  const prototype = StaffAdminManageController.prototype as unknown as Record<string, () => void>;

  it('requires users.update (staff management)', () => {
    expect(Reflect.getMetadata(REQUIRED_PERMISSIONS, prototype.setPassword as () => void)).toEqual([
      'users.update',
    ]);
    expect(findUndeclaredEndpoints([StaffAdminManageController])).toEqual([]);
  });

  function guardHolding(...held: string[]) {
    const authorization = {
      require: (_actor: RequestActor, permission: string) =>
        held.includes(permission)
          ? Promise.resolve()
          : Promise.reject(new ApiException('PERMISSION_DENIED', 'denied')),
    } as unknown as AuthorizationService;
    return new PermissionGuard(new Reflector(), authorization);
  }

  function context(): ExecutionContext {
    return {
      getType: () => 'http',
      getHandler: () => prototype.setPassword,
      getClass: () => StaffAdminManageController,
    } as unknown as ExecutionContext;
  }

  it('without users.update → PERMISSION_DENIED; with it → allowed', async () => {
    const denied = guardHolding('users.read');
    expect(
      await codeOf(
        RequestContextService.run({ requestId: 't', actor: ADMIN }, () =>
          denied.canActivate(context()),
        ),
      ),
    ).toBe('PERMISSION_DENIED');

    const allowed = guardHolding('users.update');
    await expect(
      RequestContextService.run({ requestId: 't', actor: ADMIN }, () =>
        allowed.canActivate(context()),
      ),
    ).resolves.toBe(true);
  });
});

describe('POST admin/staff/:id/password — request body', () => {
  const schema = SetStaffPasswordDto.zodSchema;

  it('asks for a change at next sign-in by default', () => {
    const parsed = schema.safeParse({ password: PASSWORD });
    expect(parsed.success).toBe(true);
    expect(parsed.data).toEqual({ password: PASSWORD, mustChangePassword: true });
  });

  it('refuses a password shorter than 10 characters', () => {
    expect(schema.safeParse({ password: 'short1234' }).success).toBe(false);
  });
});

describe('StaffAdminManageService.setPassword', () => {
  it('stores only the hash, keeps the "change at next sign-in" choice and returns no password', async () => {
    const { service, updates, hashed } = setup();
    const result = await service.setPassword(
      ADMIN,
      STAFF_ID.toHexString(),
      { password: PASSWORD, mustChangePassword: true },
      CLIENT,
    );

    expect(hashed).toEqual([PASSWORD]);
    expect(updates).toHaveLength(1);
    const set = updates[0]!.update.$set as Record<string, unknown>;
    expect(set.passwordHash).toBe(HASH);
    expect(set.mustChangePassword).toBe(true);
    expect(set.passwordChangedAt).toBeInstanceOf(Date);
    expect(Object.values(set)).not.toContain(PASSWORD);

    expect(result).toEqual({
      id: STAFF_ID.toHexString(),
      email: 'asha.menon@abra.example',
      mustChangePassword: true,
      sessionsSignedOut: 3,
    });
    expect(JSON.stringify(result)).not.toContain(PASSWORD);
  });

  it('can leave "change at next sign-in" off', async () => {
    const { service, updates } = setup();
    const result = await service.setPassword(
      ADMIN,
      STAFF_ID.toHexString(),
      { password: PASSWORD, mustChangePassword: false },
      CLIENT,
    );
    expect((updates[0]!.update.$set as Record<string, unknown>).mustChangePassword).toBe(false);
    expect(result.mustChangePassword).toBe(false);
  });

  it('signs every device of the person out inside the same transaction', async () => {
    const { service, revokes, order } = setup();
    await service.setPassword(
      ADMIN,
      STAFF_ID.toHexString(),
      { password: PASSWORD, mustChangePassword: true },
      CLIENT,
    );
    expect(revokes).toEqual([
      {
        userId: STAFF_ID.toHexString(),
        reason: 'PASSWORD_CHANGED',
        options: { dbSession: 'db-session' },
      },
    ]);
    expect(order).toEqual(['update', 'revoke', 'audit']);
  });

  it('writes an audit entry without the password or its hash', async () => {
    const { service, audits } = setup();
    await service.setPassword(
      ADMIN,
      STAFF_ID.toHexString(),
      { password: PASSWORD, mustChangePassword: true },
      CLIENT,
    );
    expect(audits).toHaveLength(1);
    expect(audits[0]).toEqual({
      action: 'staff.password-reset',
      entityType: 'staff',
      before: { mustChangePassword: false },
      after: { passwordChanged: true, mustChangePassword: true, sessionsSignedOut: 3 },
    });
    const written = JSON.stringify(audits[0]);
    expect(written).not.toContain(PASSWORD);
    expect(written).not.toContain('hashed:');
  });

  it('refuses your own account (use me/password) before touching anything', async () => {
    const { service, userModel, hasher, sessionsService, audits } = setup({
      ...defaultStaff(),
      _id: new Types.ObjectId(ADMIN_ID),
    });
    expect(
      await codeOf(
        service.setPassword(
          ADMIN,
          ADMIN_ID,
          { password: PASSWORD, mustChangePassword: true },
          CLIENT,
        ),
      ),
    ).toBe('PERMISSION_DENIED');
    expect(userModel.findOne).not.toHaveBeenCalled();
    expect(hasher.hash).not.toHaveBeenCalled();
    expect(sessionsService.revokeAllForUser).not.toHaveBeenCalled();
    expect(audits).toEqual([]);
  });

  it.each([
    ['contains the email', 'x-asha.menon@abra.example'],
    ['contains the email name', 'my-asha.menon-pass'],
    ['contains the phone number', 'pw+919876543210'],
    ['contains the last 10 digits of the phone', 'call9876543210now'],
    ['is a repeated character', 'aaaaaaaaaaaa'],
  ])('applies the password policy: refuses a password that %s', async (_why, password) => {
    const { service, hasher, userModel, audits } = setup();
    expect(
      await codeOf(
        service.setPassword(
          ADMIN,
          STAFF_ID.toHexString(),
          { password, mustChangePassword: true },
          CLIENT,
        ),
      ),
    ).toBe('VALIDATION_FAILED');
    expect(hasher.hash).not.toHaveBeenCalled();
    expect(userModel.findByIdAndUpdate).not.toHaveBeenCalled();
    expect(audits).toEqual([]);
  });

  it('only finds staff accounts: anyone else, or an unknown id → RESOURCE_NOT_FOUND', async () => {
    const { service, userModel } = setup(null);
    expect(
      await codeOf(
        service.setPassword(
          ADMIN,
          STAFF_ID.toHexString(),
          { password: PASSWORD, mustChangePassword: true },
          CLIENT,
        ),
      ),
    ).toBe('RESOURCE_NOT_FOUND');
    expect(userModel.findOne).toHaveBeenCalledWith({
      _id: STAFF_ID.toHexString(),
      userType: 'STAFF',
    });
    expect(
      await codeOf(
        service.setPassword(
          ADMIN,
          'not-an-id',
          { password: PASSWORD, mustChangePassword: true },
          CLIENT,
        ),
      ),
    ).toBe('RESOURCE_NOT_FOUND');
  });
});
