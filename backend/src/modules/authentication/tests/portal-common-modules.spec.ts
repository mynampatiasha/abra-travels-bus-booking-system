import { randomBytes } from 'node:crypto';
import { Logger } from '@nestjs/common';
import {
  configOf,
  InMemoryRateLimiter,
} from '../../../common/rate-limit/tests/in-memory-rate-limiter.fixture';
import { type AuthenticatedUserActor } from '../../../common/request-context/request-actor';
import { type SessionsService } from '../../sessions/services/sessions.service';
import { CommonModulesService } from '../portal_common_modules';
import { FleetBridge } from '../portal_sign_in';
import { AccessTokenService } from '../services/access-token.service';
import { failureOf, InMemoryUsers, testUser } from './authentication-test.fixtures';

const SECRET = 'portal-secret-that-is-long-enough-123';
const TMS = {
  id: 'tms',
  title: 'TMS',
  pages: [{ id: 'my_tickets', title: 'My Tickets', groups: [] }],
};

function setup(options: { on?: boolean; fleet?: boolean; userType?: 'STAFF' | 'CUSTOMER' } = {}) {
  const config = configOf({
    JWT_ACCESS_SECRET: randomBytes(64).toString('base64'),
    JWT_ISSUER: 'abra-travels',
    JWT_ACCESS_TTL_SECONDS: 900,
    JWT_AUDIENCE: 'abra-travels-apps',
    COMMON_MODULES_ENABLED: options.on ?? true,
    ...((options.fleet ?? true)
      ? {
          FLEET_API_URL: 'https://fleet-api.example.com/',
          FLEET_WEB_URL: 'https://fleet.example.com/',
          FLEET_PORTAL_SECRET: SECRET,
        }
      : {}),
  });
  const calls: { url: string; headers: Record<string, string>; body: unknown }[] = [];
  const fleet = { modules: [TMS] as unknown, mode: 'ok' as 'ok' | 'down' | 'refused' };
  const bridge = new FleetBridge(config);
  bridge.fetchFn = ((url: string, init: { headers: Record<string, string>; body: string }) => {
    calls.push({ url, headers: init.headers, body: JSON.parse(init.body) });
    if (fleet.mode === 'down') return Promise.reject(new Error('connection refused'));
    return Promise.resolve({
      ok: fleet.mode === 'ok',
      json: () => Promise.resolve({ success: true, data: { modules: fleet.modules } }),
    });
  }) as never;
  const users = new InMemoryUsers();
  const user = users.add(
    testUser({ userType: options.userType ?? 'STAFF', email: 'person@test.com' }),
  );
  const userId = user._id.toHexString();
  const active = new Set(['session-1']);
  const sessions = {
    findActive: (sessionId: string, owner: string) =>
      Promise.resolve(active.has(sessionId) && owner === userId ? {} : null),
  } as unknown as SessionsService;
  const accessTokens = new AccessTokenService(config);
  const service = new CommonModulesService(
    bridge,
    config,
    new InMemoryRateLimiter().asService(),
    accessTokens,
    sessions,
    users.asService(),
  );
  const actor = {
    userId,
    userType: user.userType,
    sessionId: 'session-1',
  } as unknown as AuthenticatedUserActor;
  return { service, actor, calls, fleet, active, accessTokens };
}

describe('Corporate Travels modules in the admin app', () => {
  beforeAll(() => {
    Logger.overrideLogger(false);
  });

  it.each([
    ['the switch is off', { on: false }],
    ['the Fleet settings are missing', { fleet: false }],
    ['the person is not staff', { userType: 'CUSTOMER' as const }],
  ])('shows nothing and asks nothing when %s', async (_, options) => {
    const { service, actor, calls } = setup(options);
    expect(await service.menuFor(actor)).toEqual({
      enabled: false,
      available: true,
      modules: [],
      frameUrl: null,
    });
    expect((await failureOf(service.issueCode(actor))).code).toBe('PERMISSION_DENIED');
    expect(calls).toHaveLength(0);
  });

  it('switched off: verifying and signing out do not touch Fleet', async () => {
    const { service, calls } = setup({ on: false });
    expect((await failureOf(service.verifyCode('x'.repeat(30), SECRET))).code).toBe(
      'UNAUTHENTICATED',
    );
    await service.endSession('session-1');
    expect(calls).toHaveLength(0);
  });

  it('asks Fleet by email and passes on its answer', async () => {
    const { service, actor, calls } = setup();
    expect(await service.menuFor(actor)).toEqual({
      enabled: true,
      available: true,
      modules: [TMS],
      frameUrl: 'https://fleet.example.com/common.html',
    });
    expect(calls[0]).toMatchObject({
      url: 'https://fleet-api.example.com/api/common-modules/menu',
      body: { email: 'person@test.com' },
    });
    expect(calls[0]!.headers['x-portal-secret']).toBe(SECRET);
  });

  it('no Corporate access: no menus and no frame address', async () => {
    const { service, actor, fleet } = setup();
    fleet.modules = [];
    expect(await service.menuFor(actor)).toEqual({
      enabled: true,
      available: true,
      modules: [],
      frameUrl: null,
    });
  });

  it.each(['down', 'refused'] as const)(
    'Fleet %s: only people who had access see the menu names',
    async (mode) => {
      const { service, actor, fleet } = setup();
      fleet.mode = mode;
      expect(await service.menuFor(actor)).toEqual({
        enabled: true,
        available: false,
        modules: [],
        frameUrl: null,
      });
      fleet.mode = 'ok';
      await service.menuFor(actor);
      fleet.mode = mode;
      expect(await service.menuFor(actor)).toEqual({
        enabled: true,
        available: false,
        modules: [{ id: 'tms', title: 'TMS', pages: [] }],
        frameUrl: null,
      });
      fleet.mode = 'ok';
      fleet.modules = [];
      await service.menuFor(actor);
      fleet.mode = mode;
      expect((await service.menuFor(actor)).modules).toEqual([]);
    },
  );

  it('does not pass on an answer it does not understand', async () => {
    const { service, actor, fleet } = setup();
    fleet.modules = [{ id: 'finance', title: 'Finance', pages: [] }];
    expect(await service.menuFor(actor)).toMatchObject({ available: false, modules: [] });
  });

  it('a code works once, only with the secret, and only while signed in', async () => {
    const { service, actor, active, accessTokens } = setup();
    const { code, expiresInSeconds } = await service.issueCode(actor);
    expect(expiresInSeconds).toBe(60);
    expect((await failureOf(service.verifyCode(code, 'wrong'))).code).toBe('UNAUTHENTICATED');
    const answer = await service.verifyCode(code, SECRET);
    expect(answer.email).toBe('person@test.com');
    expect(answer.sessionRef).toMatch(/^[0-9a-f]{64}$/);
    expect((await failureOf(service.verifyCode(code, SECRET))).code).toBe('UNAUTHENTICATED');

    const late = await service.issueCode(actor);
    active.clear(); // signed out before the code was used
    expect((await failureOf(service.verifyCode(late.code, SECRET))).code).toBe('UNAUTHENTICATED');

    // The pass of the "open Corporate Travels" button is not a frame code
    const launch = await accessTokens.issuePortalLaunch('person@test.com', 'FLEET');
    expect((await failureOf(service.verifyCode(launch.token, SECRET))).code).toBe(
      'UNAUTHENTICATED',
    );
  });

  it('signing out tells Fleet the same session reference, and never fails', async () => {
    const { service, actor, calls, fleet } = setup();
    const { sessionRef } = await service.verifyCode((await service.issueCode(actor)).code, SECRET);
    await service.endSession('session-1');
    expect(calls.at(-1)).toMatchObject({
      url: 'https://fleet-api.example.com/api/common-modules/end',
      body: { sessionRef },
    });
    fleet.mode = 'down';
    await expect(service.endSession('session-1')).resolves.toBeUndefined();
    const before = calls.length;
    await service.endSession(null);
    expect(calls).toHaveLength(before);
  });
});
