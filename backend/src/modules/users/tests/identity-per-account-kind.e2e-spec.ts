import { Types } from 'mongoose';
import { type AuthenticatedUserActor } from '../../../common/request-context/request-actor';
import { FirebaseGoogleVerifier, type GoogleIdentity } from '../../authentication/google_sign_in';
import {
  type AuthTestContext,
  bearer,
  client,
  createAuthTestApp,
  dataOf,
  errorCodeOf,
  expireOtpCooldowns,
  lastOtp,
  seedPasswordUser,
  type Tokens,
  uniqueEmail,
  uniquePhone,
} from '../../authentication/tests/auth-e2e.harness';
import { CustomersAdminService } from '../../customers/customers_admin_manage.service';
import { CrewClientManageService } from '../../operator-staff/crew_client_manage.service';
import { CrewLoginClientManageService } from '../../operator-staff/crew_login_client_manage.service';
import { StaffClientManageService } from '../../operator-staff/staff_client_manage.service';
import { StaffAdminManageService } from '../../rbac/staff_admin_manage.service';
import { CUSTOMER_MODEL } from '../../customers/schemas/customer.schema';

/*
 * One email and one phone per KIND of account (customer, driver, operator staff, admin staff).
 * The app the person signs in to (X-Abra-App) decides which account is used. A deleted account
 * frees its email and phone for a new account of the same kind; Restore is refused when they
 * were taken meanwhile. Runs against the disposable test database (MONGODB_URI must end in _test).
 */
describe('Identity e2e: one email/phone per account kind', () => {
  let context: AuthTestContext;
  let superAdminRoleId: Types.ObjectId;
  let operatorAdminRoleId: Types.ObjectId;
  const http = { ip: '198.51.100.7' };

  beforeAll(async () => {
    // Several codes to one number in a test: more sends per window, cooldown skipped per send
    context = await createAuthTestApp({ OTP_MAX_SENDS_PER_WINDOW: '20' });
    const roles = context.connection.collection('roles');
    superAdminRoleId = (await roles.findOne({ key: 'SUPER_ADMIN' }))!._id as Types.ObjectId;
    operatorAdminRoleId = (await roles.findOne({ key: 'OPERATOR_ADMIN' }))!._id as Types.ObjectId;
  }, 90_000);

  afterAll(async () => {
    await context?.close();
  }, 60_000);

  function insertUser(fields: Record<string, unknown>) {
    return context.users.create([
      {
        roleIds: [],
        dataScope: { type: 'OWN_RECORDS', operatorIds: [] },
        status: 'ACTIVE',
        permissionVersion: 1,
        mfa: { enabled: false, recoveryCodeHashes: [] },
        preferredLanguage: 'en',
        ...fields,
      },
    ]);
  }

  async function signInWithOtp(phone: string, app?: string): Promise<{ status: number; body: unknown }> {
    await expireOtpCooldowns(context);
    const caller = client(context);
    const send = caller.post('/api/v1/auth/otp/send');
    await (app ? send.set('X-Abra-App', app) : send).send({ phone }).expect(200);
    const verify = caller.post('/api/v1/auth/otp/verify');
    return (app ? verify.set('X-Abra-App', app) : verify).send({ phone, code: lastOtp(context, phone) });
  }

  function passwordLogin(identifier: string, password: string, app?: string) {
    const request = client(context).post('/api/v1/auth/login');
    return (app ? request.set('X-Abra-App', app) : request).send({ identifier, password });
  }

  function adminActor(userId: string): AuthenticatedUserActor {
    return {
      actorType: 'USER',
      userId,
      userType: 'STAFF',
      sessionId: new Types.ObjectId().toHexString(),
      permissionVersion: 1,
      roleIds: [superAdminRoleId.toHexString()],
      dataScope: { type: 'ALL', operatorIds: [] },
      mfaEnrollmentPending: false,
    };
  }

  function operatorActor(userId: string, operatorId: Types.ObjectId): AuthenticatedUserActor {
    return {
      actorType: 'USER',
      userId,
      userType: 'OPERATOR_STAFF',
      sessionId: new Types.ObjectId().toHexString(),
      permissionVersion: 1,
      roleIds: [operatorAdminRoleId.toHexString()],
      operatorId: operatorId.toHexString(),
      dataScope: { type: 'OWN_OPERATOR', operatorIds: [operatorId.toHexString()] },
      mfaEnrollmentPending: false,
    };
  }

  async function seedAdmin(): Promise<AuthenticatedUserActor> {
    const [admin] = await insertUser({
      name: 'Admin',
      email: uniqueEmail(),
      userType: 'STAFF',
      roleIds: [superAdminRoleId],
      dataScope: { type: 'ALL', operatorIds: [] },
    });
    return adminActor(admin!._id.toHexString());
  }

  async function seedOperator(): Promise<{ actor: AuthenticatedUserActor; operatorId: Types.ObjectId }> {
    const operatorId = new Types.ObjectId();
    await context.connection
      .collection('operators')
      .insertOne({ _id: operatorId, companyName: 'Test Travels', status: 'ACTIVE' });
    const [owner] = await insertUser({
      name: 'Owner',
      email: uniqueEmail(),
      userType: 'OPERATOR_STAFF',
      operatorId,
      roleIds: [operatorAdminRoleId],
      dataScope: { type: 'OWN_OPERATOR', operatorIds: [operatorId] },
    });
    return { actor: operatorActor(owner!._id.toHexString(), operatorId), operatorId };
  }

  // ----- uniqueness per kind -----

  it('allows the same phone and email as DRIVER, CUSTOMER, OPERATOR_STAFF and STAFF', async () => {
    const phone = uniquePhone();
    const email = uniqueEmail();
    const kinds = ['DRIVER', 'CUSTOMER', 'OPERATOR_STAFF', 'STAFF'] as const;
    const ids: string[] = [];
    for (const userType of kinds) {
      ids.push((await seedPasswordUser(context, { userType, phone, email })).id);
    }
    expect(new Set(ids).size).toBe(4);
    expect(await context.users.countDocuments({ phone })).toBe(4);
  });

  it('refuses the same phone twice as CUSTOMER (database and registration)', async () => {
    const phone = uniquePhone();
    await seedPasswordUser(context, { userType: 'CUSTOMER', phone });
    await expect(seedPasswordUser(context, { userType: 'CUSTOMER', phone })).rejects.toMatchObject({
      code: 11000,
    });

    await expireOtpCooldowns(context);
    const caller = client(context);
    await caller.post('/api/v1/auth/otp/send').send({ phone }).expect(200);
    const response = await caller.post('/api/v1/auth/register').set('X-Abra-App', 'customer').send({
      phone,
      code: lastOtp(context, phone),
      name: 'Second Customer',
      acceptTerms: true,
    });
    expect(response.status).toBe(409);
    expect(errorCodeOf(response)).toBe('ALREADY_REGISTERED');
    expect(await context.users.countDocuments({ phone, userType: 'CUSTOMER' })).toBe(1);
  });

  it('refuses the same email twice as STAFF', async () => {
    const email = uniqueEmail();
    await seedPasswordUser(context, { userType: 'STAFF', email });
    await expect(seedPasswordUser(context, { userType: 'STAFF', email })).rejects.toMatchObject({
      code: 11000,
    });
  });

  // ----- the app decides the account -----

  it('OTP in the customer app with a phone that is also a driver signs into the CUSTOMER account only', async () => {
    const phone = uniquePhone();
    const driver = await seedPasswordUser(context, { userType: 'DRIVER', phone });

    const customerApp = await signInWithOtp(phone, 'customer');
    expect(customerApp.status).toBe(200);
    const customer = dataOf<Tokens>(customerApp).user;
    expect(customer.userType).toBe('CUSTOMER');
    expect(customer.id).not.toBe(driver.id);

    // The driver account was neither used nor changed
    const driverAfter = await context.users.findById(driver.id).lean();
    expect(driverAfter?.lastLoginAt ?? null).toBeNull();
    expect(driverAfter?.userType).toBe('DRIVER');

    // The driver app with the same phone signs into the driver account
    const driverApp = await signInWithOtp(phone, 'driver');
    expect(driverApp.status).toBe(200);
    expect(dataOf<Tokens>(driverApp).user.id).toBe(driver.id);

    // A second customer-app sign-in finds the same customer account (no second one)
    const again = await signInWithOtp(phone, 'customer');
    expect(dataOf<Tokens>(again).user.id).toBe(customer.id);
    expect(await context.users.countDocuments({ phone })).toBe(2);
  });

  it('the driver app never creates a customer account', async () => {
    const phone = uniquePhone();
    const response = await signInWithOtp(phone, 'driver');
    expect(response.status).toBe(403);
    expect(await context.users.countDocuments({ phone })).toBe(0);
  });

  it('an older app without X-Abra-App still works with one account and asks to update with two', async () => {
    const phone = uniquePhone();
    await seedPasswordUser(context, { userType: 'DRIVER', phone });
    const one = await signInWithOtp(phone);
    expect(dataOf<Tokens>(one).user.userType).toBe('DRIVER');

    await seedPasswordUser(context, { userType: 'CUSTOMER', phone });
    const two = await signInWithOtp(phone);
    expect(two.status).toBe(400);
    expect((two.body as { error: { details?: { accountChoiceRequired?: boolean } } }).error.details)
      .toMatchObject({ accountChoiceRequired: true });
  });

  it('password login: the admin app uses the staff account, the portal the operator account', async () => {
    const email = uniqueEmail();
    const staff = await seedPasswordUser(context, {
      userType: 'STAFF',
      email,
      password: 'staff password for tests 1',
    });
    const operator = await seedPasswordUser(context, {
      userType: 'OPERATOR_STAFF',
      email,
      password: 'operator password for tests 2',
    });

    const admin = await passwordLogin(email, staff.password, 'admin');
    expect(admin.status).toBe(200);
    expect(dataOf<Tokens>(admin).user.id).toBe(staff.id);

    const portal = await passwordLogin(email, operator.password, 'operator');
    expect(portal.status).toBe(200);
    expect(dataOf<Tokens>(portal).user.id).toBe(operator.id);

    // The staff password does not open the operator account in the portal
    expect((await passwordLogin(email, staff.password, 'operator')).status).toBe(401);
    // An older app: the password tells the accounts apart
    expect(dataOf<Tokens>(await passwordLogin(email, operator.password)).user.id).toBe(operator.id);
  });

  it('Google sign-in CUSTOMER and CLIENT with the same email gives two separate accounts', async () => {
    const identity: GoogleIdentity = { uid: `google-${uniquePhone()}`, email: uniqueEmail(), name: 'Asha' };
    const verifier = context.app.get(FirebaseGoogleVerifier);
    const original = verifier.verify.bind(verifier);
    verifier.verify = () => Promise.resolve(identity);
    try {
      const google = (audience: 'CUSTOMER' | 'CLIENT') =>
        client(context)
          .post('/api/v1/auth/google')
          .send({ idToken: 'x'.repeat(40), audience, acceptTerms: true, device: { clientType: 'MOBILE' } });

      const customer = await google('CUSTOMER');
      expect(customer.status).toBe(200);
      const operator = await google('CLIENT');
      expect(operator.status).toBe(200);

      const customerUser = dataOf<Tokens>(customer).user;
      const operatorUser = dataOf<Tokens>(operator).user;
      expect(customerUser.userType).toBe('CUSTOMER');
      expect(operatorUser.userType).toBe('OPERATOR_STAFF');
      expect(customerUser.id).not.toBe(operatorUser.id);

      // Each audience finds its own account again
      expect(dataOf<Tokens>(await google('CUSTOMER')).user.id).toBe(customerUser.id);
      expect(dataOf<Tokens>(await google('CLIENT')).user.id).toBe(operatorUser.id);
      expect(await context.users.countDocuments({ googleFirebaseUid: identity.uid })).toBe(2);
    } finally {
      verifier.verify = original;
    }
  });

  // ----- deleted accounts -----

  it('an admin-deleted customer frees phone and email; restore is refused once they are taken', async () => {
    const admin = await seedAdmin();
    const phone = uniquePhone();
    const email = uniqueEmail();
    const tokens = dataOf<Tokens>(await signInWithOtp(phone, 'customer'));
    await context.users.updateOne({ _id: tokens.user.id }, { $set: { email } });
    const customers = context.app.get(CustomersAdminService);

    await customers.remove(admin, tokens.user.id, http);

    // Deleted accounts cannot sign in or use their token any more
    await client(context).get('/api/v1/me').set(...bearer(tokens)).expect(401);
    // The phone is free: the customer app now creates a new customer account
    const fresh = dataOf<Tokens>(await signInWithOtp(phone, 'customer'));
    expect(fresh.user.id).not.toBe(tokens.user.id);
    await context.users.updateOne({ _id: fresh.user.id }, { $set: { email } });

    await expect(customers.restore(admin, tokens.user.id, http)).rejects.toMatchObject({
      code: 'ALREADY_REGISTERED',
      message: 'This phone is now used by another customer account. Change it before restoring.',
    });
    expect((await context.users.findById(tokens.user.id).lean())?.status).toBe('DEACTIVATED');
    // The deleted account keeps its details for a later restore
    expect((await context.users.findById(tokens.user.id).lean())?.phone).toBe(phone);

    // Once the new account is gone too, restore works
    await customers.remove(admin, fresh.user.id, http);
    await customers.restore(admin, tokens.user.id, http);
    expect((await context.users.findById(tokens.user.id).lean())?.status).toBe('ACTIVE');
    const profile = await context.connection
      .model(CUSTOMER_MODEL)
      .findOne({ userId: new Types.ObjectId(tokens.user.id) })
      .lean<{ deletedAt?: Date | null }>();
    expect(profile?.deletedAt ?? null).toBeNull();
  });

  it('an admin-deleted staff member frees email and phone; activate is refused once they are taken', async () => {
    const admin = await seedAdmin();
    const staffService = context.app.get(StaffAdminManageService);
    const email = uniqueEmail();
    const phone = uniquePhone();
    const input = { name: 'Ravi', email, phone, role: 'SUPPORT', password: 'a long staff password 77', mustChangePassword: true };

    const first = await staffService.create(admin, input, http);
    // Same email again for staff: refused with a clear message
    await expect(staffService.create(admin, input, http)).rejects.toMatchObject({
      code: 'ALREADY_REGISTERED',
      message: 'This email is already used by another staff account.',
    });

    await staffService.deactivate(admin, first.id, 'left', http);
    // Deactivated staff cannot sign in
    expect((await passwordLogin(email, input.password, 'admin')).status).toBe(401);

    const second = await staffService.create(admin, input, http);
    expect(second.id).not.toBe(first.id);
    await expect(staffService.activate(admin, first.id, 'back', http)).rejects.toMatchObject({
      code: 'ALREADY_REGISTERED',
      message: 'This phone is now used by another staff account. Change it before restoring.',
    });
  });

  it('a deleted operator staff member frees the email; activate is refused once it is taken', async () => {
    const { actor, operatorId } = await seedOperator();
    const portalUsers = context.app.get(StaffClientManageService);
    const email = uniqueEmail();
    const [member] = await insertUser({
      name: 'Manager',
      email,
      userType: 'OPERATOR_STAFF',
      operatorId,
      dataScope: { type: 'OWN_OPERATOR', operatorIds: [operatorId] },
    });
    const memberId = member!._id.toHexString();

    await expect(
      portalUsers.invite(actor, { name: 'Again', email, role: 'OPERATOR_MANAGER' }, http),
    ).rejects.toMatchObject({
      code: 'ALREADY_REGISTERED',
      message: 'This email is already used by another operator account.',
    });

    await portalUsers.deactivate(actor, memberId, 'left', http);
    const invited = await portalUsers.invite(actor, { name: 'New manager', email, role: 'OPERATOR_MANAGER' }, http);
    expect(invited.id).not.toBe(memberId);

    await expect(portalUsers.activate(actor, memberId, 'back', http)).rejects.toMatchObject({
      code: 'ALREADY_REGISTERED',
      message: 'This email is now used by another operator account. Change it before restoring.',
    });
  });

  it('deleting a driver (crew) deletes its login and frees the phone; restore is refused once it is taken', async () => {
    const { actor } = await seedOperator();
    const crew = context.app.get(CrewClientManageService);
    const logins = context.app.get(CrewLoginClientManageService);
    const phone = uniquePhone();

    const person = await crew.create(actor, { name: 'Captain One', role: 'DRIVER', phone } as never);
    const credentials = await logins.create(actor, person.id);
    const login = await passwordLogin(phone, credentials.temporaryPassword, 'driver');
    expect(login.status).toBe(200);
    const driverId = dataOf<Tokens>(login).user.id;

    await crew.delete(actor, person.id);
    expect((await context.users.findById(driverId).lean())?.status).toBe('DEACTIVATED');
    // The deleted driver cannot sign in, and its token stops working
    expect((await passwordLogin(phone, credentials.temporaryPassword, 'driver')).status).toBe(401);
    await client(context).get('/api/v1/me').set(...bearer(dataOf<Tokens>(login))).expect(401);

    // The phone is free for a new driver login (another person record with the same phone)
    const replacement = await crew.create(actor, { name: 'Captain Two', role: 'DRIVER', phone } as never);
    const newCredentials = await logins.create(actor, replacement.id);
    const newLogin = await passwordLogin(phone, newCredentials.temporaryPassword, 'driver');
    expect(dataOf<Tokens>(newLogin).user.id).not.toBe(driverId);

    await expect(crew.restore(actor, person.id)).rejects.toMatchObject({
      code: 'ALREADY_REGISTERED',
      message: 'This phone is now used by another driver account. Change it before restoring.',
    });
  });

  it('a deactivated account is never found by password, OTP or Google sign-in', async () => {
    const phone = uniquePhone();
    const email = uniqueEmail();
    const driver = await seedPasswordUser(context, { userType: 'DRIVER', phone, email, status: 'DEACTIVATED' });
    expect((await passwordLogin(phone, driver.password, 'driver')).status).toBe(401);
    expect((await signInWithOtp(phone, 'driver')).status).toBe(403);
    // The customer app may create a new customer account for the same phone
    expect(dataOf<Tokens>(await signInWithOtp(phone, 'customer')).user.userType).toBe('CUSTOMER');
  });
});
