import { createHash } from 'node:crypto';
import { Body, Controller, Get, Headers, HttpCode, Injectable, Logger, Post } from '@nestjs/common';
import { ApiOperation, ApiResponse, ApiTags } from '@nestjs/swagger';
import { z } from 'zod';
import { AuthenticatedOnly } from '../../common/decorators/authenticated-only.decorator';
import { CurrentActor } from '../../common/decorators/current-actor.decorator';
import { PublicEndpoint } from '../../common/decorators/public-endpoint.decorator';
import { ApiException } from '../../common/errors/api-exception';
import { ZodApiBody } from '../../common/openapi/zod-api-body';
import { createZodDto } from '../../common/pipes/zod-dto.factory';
import { RateLimiterService } from '../../common/rate-limit/rate-limiter.service';
import { type AuthenticatedUserActor } from '../../common/request-context/request-actor';
import { AppConfigService } from '../../config/app-config.service';
import { SessionsService } from '../sessions/services/sessions.service';
import { UsersService } from '../users/services/users.service';
import { FleetBridge, sameSecret } from './portal_sign_in';
import { AccessTokenService } from './services/access-token.service';

/*
 * HRM, TMS and Sales & Marketing of Corporate Travels (Fleet) inside the Abra Travels admin app.
 *
 * Fleet keeps the only copy of the pages, the data and the access ticks. This file only
 *   1. asks Fleet which pages the signed-in person's email may open (names only, for the menu),
 *   2. gives the frame a one-minute, single-use code, which Fleet checks back here,
 *   3. tells Fleet when the person signs out.
 *
 * Off unless COMMON_MODULES_ENABLED=true and the three Fleet settings of the one sign-in are set.
 * Fleet being slow or down never affects anything else in Abra.
 */

const FLEET_TIMEOUT_MS = 4000;
/** How long "this person had these menus" is remembered, for the message while Fleet is down. */
const SEEN_SECONDS = 7 * 24 * 60 * 60;
const CODE_SYSTEM = 'FLEET_COMMON';

const pageSchema = z.object({
  id: z.string().regex(/^[a-z0-9_]{1,60}$/),
  title: z.string().min(1).max(80),
  groups: z.array(z.string().min(1).max(60)).max(3),
});
const moduleSchema = z.object({
  id: z.enum(['hrm', 'tms', 'sales_marketing']),
  title: z.string().min(1).max(60),
  pages: z.array(pageSchema).max(100),
});
const menuSchema = z.object({ data: z.object({ modules: z.array(moduleSchema).max(3) }) });
type CommonModule = z.infer<typeof moduleSchema>;

const MODULE_TITLES: Record<CommonModule['id'], string> = {
  hrm: 'HRM',
  tms: 'TMS',
  sales_marketing: 'Sales & Marketing',
};
const MODULE_IDS = Object.keys(MODULE_TITLES) as CommonModule['id'][];

export interface CommonModulesView {
  /** The switch: while false the app does not ask again. */
  enabled: boolean;
  /** False while Corporate Travels does not answer: the menus then only show a message. */
  available: boolean;
  modules: CommonModule[];
  /** The page to show in the frame. It holds no code and no personal detail. */
  frameUrl: string | null;
}

const OFF: CommonModulesView = { enabled: false, available: true, modules: [], frameUrl: null };
const NO_ACCESS: CommonModulesView = { ...OFF, enabled: true };

/** A name for a session that says nothing about it, for Fleet to end its frames by. */
const sessionRefOf = (sessionId: string): string =>
  createHash('sha256').update(`common-modules:${sessionId}`).digest('hex');

function unauthenticated(): ApiException {
  return new ApiException('UNAUTHENTICATED', 'Authentication is required');
}

@Injectable()
export class CommonModulesService {
  private readonly logger = new Logger(CommonModulesService.name);

  constructor(
    private readonly bridge: FleetBridge,
    private readonly config: AppConfigService,
    private readonly limiter: RateLimiterService,
    private readonly accessTokens: AccessTokenService,
    private readonly sessions: SessionsService,
    private readonly users: UsersService,
  ) {}

  get enabled(): boolean {
    return this.config.get('COMMON_MODULES_ENABLED') === true && this.bridge.enabled;
  }

  /** The common pages this person may open. Never throws because of Fleet. */
  async menuFor(actor: AuthenticatedUserActor): Promise<CommonModulesView> {
    if (!this.enabled || actor.userType !== 'STAFF') return OFF;
    const email = await this.staffEmail(actor);
    if (!email) return NO_ACCESS;
    let modules: CommonModule[];
    try {
      const answer = await this.askFleet('menu', { email });
      modules = menuSchema.parse(answer).data.modules.filter((module) => module.pages.length > 0);
    } catch {
      return { enabled: true, available: false, modules: await this.lastSeen(actor.userId), frameUrl: null };
    }
    await this.remember(actor.userId, modules);
    if (modules.length === 0) return NO_ACCESS;
    return { enabled: true, available: true, modules, frameUrl: this.frameUrl() };
  }

  /** A one-minute, single-use code for the frame. Fleet decides what it opens. */
  async issueCode(
    actor: AuthenticatedUserActor,
  ): Promise<{ code: string; expiresInSeconds: number }> {
    const email = await this.staffEmail(actor);
    if (!email) throw new ApiException('PERMISSION_DENIED', 'These pages are not available.');
    const pass = await this.accessTokens.issuePortalLaunch(
      email,
      [CODE_SYSTEM, actor.userId, actor.sessionId].join(':'),
    );
    return { code: pass.token, expiresInSeconds: pass.expiresInSeconds };
  }

  /**
   * Called by the Fleet server with a code. Answers once per code, and only while the Abra
   * session that asked for it is still signed in.
   */
  async verifyCode(
    code: string,
    secret: string | undefined,
  ): Promise<{ email: string; sessionRef: string }> {
    if (!this.enabled || !sameSecret(secret, this.bridge.secret)) throw unauthenticated();
    const pass = await this.accessTokens.verifyPortalLaunch(code);
    const [system, userId, sessionId] = pass.system.split(':');
    if (system !== CODE_SYSTEM || !userId || !sessionId) throw unauthenticated();
    const first = await this.limiter.setFlag(
      this.limiter.key('auth', 'portal', 'common-code-used', pass.tokenId),
      pass.expiresInSeconds + 10,
      true,
    );
    if (!first) throw unauthenticated();
    if (!(await this.sessions.findActive(sessionId, userId))) throw unauthenticated();
    return { email: pass.email, sessionRef: sessionRefOf(sessionId) };
  }

  /**
   * Ends the frames of a session that signed out. Never throws and is not waited for: when Fleet
   * cannot be reached, a frame's pass ends by itself within five minutes and cannot be renewed.
   */
  async endSession(sessionId: string | null): Promise<void> {
    if (!sessionId || !this.enabled) return;
    try {
      await this.askFleet('end', { sessionRef: sessionRefOf(sessionId) });
    } catch {
      this.logger.warn('Corporate Travels did not confirm the end of a common modules session');
    }
  }

  private async staffEmail(actor: AuthenticatedUserActor): Promise<string | null> {
    if (!this.enabled || actor.userType !== 'STAFF') return null;
    return (await this.users.getById(actor.userId)).email ?? null;
  }

  private frameUrl(): string {
    return `${(this.config.get('FLEET_WEB_URL') ?? '').replace(/\/+$/, '')}/common.html`;
  }

  private async askFleet(path: 'menu' | 'end', body: Record<string, string>): Promise<unknown> {
    const base = (this.config.get('FLEET_API_URL') ?? '').replace(/\/+$/, '');
    const response = await this.bridge.fetchFn(`${base}/api/common-modules/${path}`, {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        'x-portal-secret': this.bridge.secret ?? '',
      },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(FLEET_TIMEOUT_MS),
    });
    if (!response.ok) throw new Error('Fleet refused');
    return response.json();
  }

  private seenKey(userId: string, moduleId: string): string {
    return this.limiter.key('auth', 'portal', 'common-seen', userId, moduleId);
  }

  private async remember(userId: string, modules: CommonModule[]): Promise<void> {
    try {
      const has = new Set(modules.map((module) => module.id));
      await Promise.all(
        MODULE_IDS.map((id) =>
          has.has(id)
            ? this.limiter.setFlag(this.seenKey(userId, id), SEEN_SECONDS)
            : this.limiter.clear(this.seenKey(userId, id)),
        ),
      );
    } catch {
      // Only the message shown while Fleet is down depends on this.
    }
  }

  /** The module names (no pages) this person had when Fleet last answered. */
  private async lastSeen(userId: string): Promise<CommonModule[]> {
    try {
      const left = await Promise.all(
        MODULE_IDS.map((id) => this.limiter.secondsRemaining(this.seenKey(userId, id))),
      );
      return MODULE_IDS.filter((_, index) => (left[index] ?? 0) > 0).map((id) => ({
        id,
        title: MODULE_TITLES[id],
        pages: [],
      }));
    } catch {
      return [];
    }
  }
}

class VerifyCommonCodeDto extends createZodDto(z.object({ token: z.string().min(20).max(2000) })) {}

@ApiTags('authentication')
@Controller()
export class CommonModulesController {
  constructor(private readonly common: CommonModulesService) {}

  @Get('portal/common-modules')
  @AuthenticatedOnly()
  @ApiOperation({
    summary: 'The Corporate Travels pages (HRM, TMS, Sales & Marketing) this person may open',
    description:
      'Authenticated. Names only; the access ticks are kept in Corporate Travels and matched by ' +
      'email. Empty for anyone without access and while the feature is off.',
  })
  @ApiResponse({ status: 200, description: '{ enabled, available, modules, frameUrl }' })
  menu(@CurrentActor() actor: AuthenticatedUserActor): Promise<CommonModulesView> {
    return this.common.menuFor(actor);
  }

  @Post('portal/common-modules/code')
  @AuthenticatedOnly()
  @HttpCode(200)
  @ApiOperation({
    summary: 'A one-minute, single-use code that signs the Corporate Travels frame in',
    description: 'Authenticated. FORBIDDEN while the feature is off or for anyone who is not staff.',
  })
  @ApiResponse({ status: 200, description: '{ code, expiresInSeconds }' })
  code(
    @CurrentActor() actor: AuthenticatedUserActor,
  ): Promise<{ code: string; expiresInSeconds: number }> {
    return this.common.issueCode(actor);
  }

  @Post('auth/portal/verify-common')
  @PublicEndpoint()
  @HttpCode(200)
  @ZodApiBody(VerifyCommonCodeDto)
  @ApiOperation({
    summary: 'For the Fleet system: check a frame code once',
    description:
      'Server to server. Needs the shared secret in X-Portal-Secret. Answers with the email and ' +
      'a session reference; the same code is refused the second time.',
  })
  @ApiResponse({ status: 200, description: '{ email, sessionRef }' })
  @ApiResponse({ status: 401, description: 'UNAUTHENTICATED' })
  verify(
    @Body() body: VerifyCommonCodeDto,
    @Headers('x-portal-secret') secret: string | undefined,
  ): Promise<{ email: string; sessionRef: string }> {
    return this.common.verifyCode(body.token, secret);
  }
}
