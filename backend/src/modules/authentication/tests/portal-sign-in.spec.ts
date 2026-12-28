import { Logger } from '@nestjs/common';
import { randomBytes } from 'node:crypto';
import {
  configOf,
  InMemoryRateLimiter,
} from '../../../common/rate-limit/tests/in-memory-rate-limiter.fixture';
import { type AuthenticatedUserActor } from '../../../common/request-context/request-actor';
import { SessionsService } from '../../sessions/services/sessions.service';
import { InMemoryAuthSessionRepository } from '../../sessions/tests/in-memory-auth-session.repository';
import { FleetBridge, PortalSignInService, sameSecret } from '../portal_sign_in';
import { AccessTokenService } from '../services/access-token.service';
import { AuthSessionIssuer } from '../services/auth-session-issuer.service';
import { LoginThrottleService } from '../services/login-throttle.service';
import { MfaService } from '../services/mfa.service';
import { PasswordHasher } from '../services/password-hasher.service';
import { PasswordLoginService } from '../services/password-login.service';
import { failureOf, InMemoryUsers, testEncryption, testUser } from './authentication-test.fixtures';

const SECRET = 'portal-secret-that-is-long-enough-123';
const CLIENT = { ip: '203.0.113.7' };
const PASSWORD = 'violet-river-lantern';

interface FleetCall {
  url: string;
  headers: Record<string, string>;
  body: { email: string; password: string };
}

/** A pretend Fleet system: says yes for the listed email and password, no for anything else. */
function fakeFleet(accepted: Record<string, string>, mode: 'ok' | 'down' | 'error' = 'ok') {
  const calls: FleetCall[] = [];
  const fetchFn = (
    url: string,
    init: { method: string; headers: Record<string, string>; body: string },
  ) => {
    calls.push({ url, headers: init.headers, body: JSON.parse(init.body) });
    if (mode === 'down') return Promise.reject(new Error('connection refused'));
    if (mode === 'error') return Promise.resolve({ ok: false, json: () => Promise.resolve({}) });
    const body = JSON.parse(init.body) as { email: string; password: string };
    const ok = accepted[body.email] === body.password;
    return Promise.resolve({
      ok: true,
      json: () => Promise.resolve({ success: ok, data: { ok } }),
    });
  };
  return { fetchFn, calls };
}

function setup(
  options: {
    enabled?: boolean;
    accepted?: Record<string, string>;
    mode?: 'ok' | 'down' | 'error';
  } = {},
) {
  const enabled = options.enabled ?? true;
  const config = configOf({
    JWT_ACCESS_SECRET: randomBytes(64).toString('base64'),
    JWT_ISSUER: 'abra-travels',
    JWT_ACCESS_TTL_SECONDS: 900,
    JWT_AUDIENCE: 'abra-travels-apps',
    LOGIN_MAX_FAILED_ATTEMPTS: 3,
    LOGIN_LOCKOUT_SECONDS: 900,
    LOGIN_MAX_ATTEMPTS_PER_IP_PER_WINDOW: 50,
    ...(enabled
      ? {
          FLEET_API_URL: 'https://fleet-api.example.com/',
          FLEET_WEB_URL: 'https://fleet.example.com/',
          FLEET_PORTAL_SECRET: SECRET,
        }
      : {}),
  });
  const fleet = fakeFleet(options.accepted ?? { 'admin@test.com': PASSWORD }, options.mode);
  const bridge = new FleetBridge(config);
  bridge.fetchFn = fleet.fetchFn as never;
  const limiter = new InMemoryRateLimiter();
  const users = new InMemoryUsers();
  const staff = users.add(testUser({ userType: 'STAFF', email: 'admin@test.com' }));
  const throttle = new LoginThrottleService(limiter.asService(), config);
  const accessTokens = new AccessTokenService(config);
  const service = new PortalSignInService(
    bridge,
    limiter.asService(),
    accessTokens,
    throttle,
    users.asService(),
  );
  const actorOf = (user = staff): AuthenticatedUserActor =>
    ({
      userId: user._id.toHexString(),
      userType: user.userType,
      sessionId: 'sid',
    }) as unknown as AuthenticatedUserActor;
  return { service, fleet, limiter, users, staff, actorOf, accessTokens, config, throttle };
}

describe('One admin sign-in (portal)', () => {
  beforeAll(() => {
    Logger.overrideLogger(false);
    jest.setTimeout(30_000);
  });

  it('is off without the three settings: only Abra Travels, nothing is sent to Fleet', async () => {
    const { service, fleet, staff, actorOf } = setup({ enabled: false });
    await service.noteFleetAccess(staff, PASSWORD);
    expect(fleet.calls).toHaveLength(0);
    expect(await service.systemsFor(actorOf())).toEqual([{ key: 'ABRA_TRAVELS' }]);
    expect((await failureOf(service.launch(actorOf(), 'FLEET'))).code).toBe('PERMISSION_DENIED');
    expect((await failureOf(service.fleetOnly({ identifier: 'a@b.com', password: 'x' }, CLIENT))).code).toBe(
      'INVALID_CREDENTIALS',
    );
  });

  it('shows both systems when Fleet accepts the same email and password', async () => {
    const { service, fleet, staff, actorOf } = setup();
    await service.noteFleetAccess(staff, PASSWORD);
    expect(fleet.calls).toHaveLength(1);
    expect(fleet.calls[0]!.url).toBe('https://fleet-api.example.com/api/auth/portal-verify');
    expect(fleet.calls[0]!.headers['x-portal-secret']).toBe(SECRET);
    expect(fleet.calls[0]!.body).toEqual({ email: 'admin@test.com', password: PASSWORD });
    expect(await service.systemsFor(actorOf())).toEqual([
      { key: 'ABRA_TRAVELS' },
      { key: 'FLEET' },
    ]);
  });

  it('shows only Abra Travels when Fleet says no (different password) and forgets an earlier yes', async () => {
    const { service, staff, actorOf, limiter } = setup({ accepted: { 'admin@test.com': 'other' } });
    await limiter.setFlag(limiter.key('auth', 'portal', 'fleet', staff._id.toHexString()), 600);
    expect((await service.systemsFor(actorOf())).map((s) => s.key)).toContain('FLEET');
    await service.noteFleetAccess(staff, PASSWORD);
    expect(await service.systemsFor(actorOf())).toEqual([{ key: 'ABRA_TRAVELS' }]);
    expect((await failureOf(service.launch(actorOf(), 'FLEET'))).code).toBe('PERMISSION_DENIED');
  });

  it.each(['down', 'error'] as const)(
    'a Fleet that is %s never breaks the sign-in and gives no Fleet choice',
    async (mode) => {
      const { service, staff, actorOf } = setup({ mode });
      await expect(service.noteFleetAccess(staff, PASSWORD)).resolves.toBeUndefined();
      expect(await service.systemsFor(actorOf())).toEqual([{ key: 'ABRA_TRAVELS' }]);
    },
  );

  it('only staff are asked about Fleet', async () => {
    const { service, fleet, users, actorOf } = setup();
    const customer = users.add(testUser({ userType: 'CUSTOMER', email: 'admin@test.com' }));
    await service.noteFleetAccess(customer, PASSWORD);
    expect(fleet.calls).toHaveLength(0);
    expect(await service.systemsFor(actorOf(customer))).toEqual([{ key: 'ABRA_TRAVELS' }]);
  });

  it('opens Fleet with a one-minute pass that works exactly once, and only for the right secret', async () => {
    const { service, staff, actorOf } = setup();
    await service.noteFleetAccess(staff, PASSWORD);
    const { url } = await service.launch(actorOf(), 'FLEET');
    expect(url.startsWith('https://fleet.example.com/#/sso?token=')).toBe(true);
    const token = decodeURIComponent(url.split('token=')[1]!);

    expect((await failureOf(service.verifyLaunch(token, 'wrong-secret', CLIENT))).code).toBe(
      'UNAUTHENTICATED',
    );
    expect((await failureOf(service.verifyLaunch(token, undefined, CLIENT))).code).toBe(
      'UNAUTHENTICATED',
    );
    expect(await service.verifyLaunch(token, SECRET, CLIENT)).toEqual({
      email: 'admin@test.com',
      abraAccess: true,
    });
    expect((await failureOf(service.verifyLaunch(token, SECRET, CLIENT))).code).toBe(
      'UNAUTHENTICATED',
    );
  });

  it('refuses a made-up or foreign pass, and an access token used as a pass', async () => {
    const { service, accessTokens, staff } = setup();
    expect((await failureOf(service.verifyLaunch('not-a-token-not-a-token-1', SECRET, CLIENT))).code).toBe(
      'UNAUTHENTICATED',
    );
    const access = await accessTokens.issue({
      userId: staff._id.toHexString(),
      userType: 'STAFF',
      sessionId: 'sid',
      permissionVersion: 1,
    });
    expect((await failureOf(service.verifyLaunch(access.token, SECRET, CLIENT))).code).toBe(
      'UNAUTHENTICATED',
    );
    // and the pass is no access token either
    const pass = await accessTokens.issuePortalLaunch('admin@test.com', 'FLEET');
    expect((await failureOf(accessTokens.verify(pass.token))).code).toBe('UNAUTHENTICATED');
  });

  it('lets an admin who exists only in Fleet get a single-use ticket, exchange it once, and counts wrong passwords', async () => {
    const { service, fleet } = setup({ accepted: { 'fleet@only.com': 'right-password' } });
    const issued = await service.fleetOnly(
      { identifier: ' Fleet@Only.com ', password: 'right-password' },
      CLIENT,
    );
    expect(issued.email).toBe('fleet@only.com');
    expect(issued.ticket).toBeTruthy();
    expect(issued.expiresInSeconds).toBeGreaterThan(60);
    expect(fleet.calls[0]!.body.email).toBe('fleet@only.com');

    const { url } = await service.fleetLaunch(issued.ticket, CLIENT);
    expect(url).toContain('/#/sso?token=');
    // Fleet is told that this person has no Abra Travels access, so it hides its switch button.
    const launchToken = decodeURIComponent(url.split('token=')[1]!);
    expect(await service.verifyLaunch(launchToken, SECRET, CLIENT)).toEqual({
      email: 'fleet@only.com',
      abraAccess: false,
    });
    // Single-use: a second exchange is refused.
    expect((await failureOf(service.fleetLaunch(issued.ticket, CLIENT))).code).toBe(
      'UNAUTHENTICATED',
    );

    // Cancelling a pending ticket on sign-out makes it unusable.
    const issued2 = await service.fleetOnly(
      { identifier: 'fleet@only.com', password: 'right-password' },
      CLIENT,
    );
    expect(await service.fleetCancel(issued2.ticket)).toEqual({ cancelled: true });
    expect((await failureOf(service.fleetLaunch(issued2.ticket, CLIENT))).code).toBe(
      'UNAUTHENTICATED',
    );

    for (let attempt = 0; attempt < 3; attempt += 1) {
      expect(
        (await failureOf(service.fleetOnly({ identifier: 'fleet@only.com', password: 'bad' }, CLIENT)))
          .code,
      ).toBe('INVALID_CREDENTIALS');
    }
    // locked now, even for the right password; and nothing more is sent to Fleet
    const sent = fleet.calls.length;
    expect(
      (await failureOf(service.fleetOnly({ identifier: 'fleet@only.com', password: 'right-password' }, CLIENT)))
        .code,
    ).toBe('ACCOUNT_LOCKED');
    expect(fleet.calls).toHaveLength(sent);
  });

  it('correct Fleet-only sign-ins never lock the person, but an Abra account keeps its count', async () => {
    const { service, throttle } = setup({
      accepted: { 'fleet@only.com': 'right-password', 'admin@test.com': 'fleet-password' },
    });
    // What the app does: the Abra sign-in fails first, then Fleet accepts. Twice the lock limit.
    for (let attempt = 0; attempt < 6; attempt += 1) {
      await throttle.assertNotLocked('password', 'fleet@only.com');
      await throttle.recordFailure('password', 'fleet@only.com');
      await service.fleetOnly({ identifier: 'Fleet@Only.com', password: 'right-password' }, CLIENT);
    }
    await throttle.assertNotLocked('password', 'fleet@only.com');

    // admin@test.com has an account here: a Fleet password must not give more guesses at it
    for (let attempt = 0; attempt < 3; attempt += 1) {
      await throttle.recordFailure('password', 'admin@test.com');
      await service.fleetOnly({ identifier: 'admin@test.com', password: 'fleet-password' }, CLIENT);
    }
    expect((await failureOf(throttle.assertNotLocked('password', 'admin@test.com'))).code).toBe(
      'ACCOUNT_LOCKED',
    );
  });

  it.each(['down', 'error'] as const)(
    'a Fleet that is %s is not called a wrong password and never locks the person',
    async (mode) => {
      const { service, fleet } = setup({ mode });
      // One more than the lock limit: every try still reaches Fleet
      for (let attempt = 0; attempt < 4; attempt += 1) {
        expect(
          (await failureOf(service.fleetOnly({ identifier: 'fleet@only.com', password: 'any' }, CLIENT)))
            .code,
        ).toBe('SERVICE_UNAVAILABLE');
      }
      expect(fleet.calls).toHaveLength(4);
    },
  );

  it('does not take a phone number for the Fleet-only path', async () => {
    const { service, fleet } = setup();
    expect((await failureOf(service.fleetOnly({ identifier: '9876543210', password: 'x' }, CLIENT))).code).toBe(
      'INVALID_CREDENTIALS',
    );
    expect(fleet.calls).toHaveLength(0);
  });

  it('compares secrets safely', () => {
    expect(sameSecret(SECRET, SECRET)).toBe(true);
    expect(sameSecret(SECRET, `${SECRET}x`)).toBe(false);
    expect(sameSecret(undefined, SECRET)).toBe(false);
    expect(sameSecret(SECRET, undefined)).toBe(false);
    expect(sameSecret('', '')).toBe(false);
  });
});

describe('Password sign-in with the portal switched on', () => {
  beforeAll(() => Logger.overrideLogger(false));

  async function build() {
    const config = configOf({
      JWT_ACCESS_SECRET: randomBytes(64).toString('base64'),
      JWT_ACCESS_TTL_SECONDS: 900,
      JWT_ISSUER: 'abra-travels',
      JWT_AUDIENCE: 'abra-travels-apps',
      MFA_CHALLENGE_TTL_SECONDS: 300,
      MFA_TOTP_ISSUER: 'Abra Travels',
      MFA_REQUIRED_FOR_STAFF: false,
      LOGIN_MAX_FAILED_ATTEMPTS: 5,
      LOGIN_LOCKOUT_SECONDS: 900,
      LOGIN_MAX_ATTEMPTS_PER_IP_PER_WINDOW: 50,
      REFRESH_TOKEN_TTL_DAYS: 30,
      REFRESH_TOKEN_TTL_DAYS_STAFF: 7,
    });
    const hasher = new PasswordHasher();
    const users = new InMemoryUsers();
    users.add(
      testUser({
        userType: 'STAFF',
        email: 'admin@test.com',
        passwordHash: await hasher.hash(PASSWORD),
      }),
    );
    const sessionRepository = new InMemoryAuthSessionRepository();
    const sessions = new SessionsService(sessionRepository.asRepository(), config);
    const limiter = new InMemoryRateLimiter();
    const throttle = new LoginThrottleService(limiter.asService(), config);
    const accessTokens = new AccessTokenService(config);
    const mfa = new MfaService(users.asService(), sessions, testEncryption(), throttle, config);
    const issuer = new AuthSessionIssuer(sessions, accessTokens, users.asService(), mfa);
    const noteFleetAccess = jest.fn().mockResolvedValue(undefined);
    const service = new PasswordLoginService(
      users.asService(),
      hasher,
      throttle,
      issuer,
      mfa,
      accessTokens,
      limiter.asService(),
      { noteFleetAccess } as unknown as PortalSignInService,
    );
    return { service, noteFleetAccess };
  }

  const DEVICE = { clientType: 'WEB' as const };

  it('asks about Fleet only after the password was right, once, and still signs in', async () => {
    const { service, noteFleetAccess } = await build();
    await failureOf(service.login({ identifier: 'admin@test.com', password: 'wrong' }, DEVICE, CLIENT));
    expect(noteFleetAccess).not.toHaveBeenCalled();

    const result = await service.login(
      { identifier: 'admin@test.com', password: PASSWORD },
      DEVICE,
      CLIENT,
    );
    expect(result).toMatchObject({ tokenType: 'Bearer' });
    expect(noteFleetAccess).toHaveBeenCalledTimes(1);
    expect(noteFleetAccess.mock.calls[0]![1]).toBe(PASSWORD);
  });
});
