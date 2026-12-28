import { createHash, timingSafeEqual } from 'node:crypto';
import { Body, Controller, Get, Headers, HttpCode, Injectable, Post, Req } from '@nestjs/common';
import { ApiOperation, ApiResponse, ApiTags } from '@nestjs/swagger';
import { type Request } from 'express';
import { AuthenticatedOnly } from '../../common/decorators/authenticated-only.decorator';
import { CurrentActor } from '../../common/decorators/current-actor.decorator';
import { PublicEndpoint } from '../../common/decorators/public-endpoint.decorator';
import { ApiException } from '../../common/errors/api-exception';
import { clientRequestInfo, type ClientRequestInfo } from '../../common/http/client-request-info';
import { ZodApiBody } from '../../common/openapi/zod-api-body';
import { createZodDto } from '../../common/pipes/zod-dto.factory';
import { RateLimiterService } from '../../common/rate-limit/rate-limiter.service';
import { type AuthenticatedUserActor } from '../../common/request-context/request-actor';
import { AppConfigService } from '../../config/app-config.service';
import { z } from 'zod';
import { normalizeEmail } from '../../common/validation/contact-identifiers';
import { UsersService } from '../users/services/users.service';
import { AccessTokenService } from './services/access-token.service';
import { LoginThrottleService } from './services/login-throttle.service';

/*
 * One admin sign-in for Abra Travels and Corporate travels (the Fleet Management system).
 *
 * The Abra Travels admin sign-in stays exactly as it is. When this is switched on (FLEET_API_URL,
 * FLEET_WEB_URL and FLEET_PORTAL_SECRET all set) and a staff member signs in, the same email and
 * password are also checked with the Fleet system, server to server. The Fleet answer is only
 * remembered as "this person may also open Fleet" for a few hours. Nothing about the sign-in
 * itself changes if Fleet does not answer, says no, or is not configured.
 *
 * To open Fleet, the signed-in person asks for a one-minute pass. The Fleet side checks the pass
 * here (verify-launch, which makes it single-use) and then signs the person in on its own.
 * A person who is an admin only in Fleet (no staff account here) can use fleet-only: their
 * password is checked with Fleet and they get a pass the same way.
 */

export const PORTAL_SYSTEMS = ['ABRA_TRAVELS', 'FLEET'] as const;
export type PortalSystem = (typeof PORTAL_SYSTEMS)[number];

const FLEET_ACCESS_SECONDS = 12 * 60 * 60;
const FLEET_TIMEOUT_MS = 4000;

export interface PortalSystemView {
  key: PortalSystem;
}

const sha = (value: string): Buffer => createHash('sha256').update(value).digest();

/** Compares two secrets without leaking where they differ. */
export function sameSecret(given: string | undefined, expected: string | undefined): boolean {
  if (!given || !expected) return false;
  return timingSafeEqual(sha(given), sha(expected));
}

type FetchFn = (
  url: string,
  init: { method: string; headers: Record<string, string>; body: string; signal: AbortSignal },
) => Promise<{ ok: boolean; json: () => Promise<unknown> }>;

/** The server-to-server call to the Fleet system. It never throws and never logs a password. */
@Injectable()
export class FleetBridge {
  /** Replaced in tests; the real network call otherwise. */
  fetchFn: FetchFn = fetch as unknown as FetchFn;

  constructor(private readonly config: AppConfigService) {}

  get enabled(): boolean {
    return Boolean(
      this.config.get('FLEET_API_URL') &&
      this.config.get('FLEET_WEB_URL') &&
      this.config.get('FLEET_PORTAL_SECRET'),
    );
  }

  get secret(): string | undefined {
    return this.config.get('FLEET_PORTAL_SECRET');
  }

  /** Where the Fleet web app takes a pass: `<Fleet web>/#/sso?token=...`. */
  launchUrl(token: string): string {
    const base = (this.config.get('FLEET_WEB_URL') ?? '').replace(/\/+$/, '');
    return `${base}/#/sso?token=${encodeURIComponent(token)}`;
  }

  /**
   * Whether Fleet knows this email and password as an active admin. `null`: Fleet gave no answer
   * (switched off, too slow, an error), so nothing is known about the password.
   */
  async isFleetAdmin(email: string, password: string): Promise<boolean | null> {
    if (!this.enabled) return false;
    try {
      const base = (this.config.get('FLEET_API_URL') ?? '').replace(/\/+$/, '');
      const response = await this.fetchFn(`${base}/api/auth/portal-verify`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-portal-secret': this.config.get('FLEET_PORTAL_SECRET') ?? '',
        },
        body: JSON.stringify({ email, password }),
        signal: AbortSignal.timeout(FLEET_TIMEOUT_MS),
      });
      if (!response.ok) return null;
      const body = (await response.json()) as { success?: unknown; data?: { ok?: unknown } };
      if (typeof body.data?.ok !== 'boolean') return null;
      return body.success === true && body.data.ok;
    } catch {
      return null;
    }
  }
}

@Injectable()
export class PortalSignInService {
  constructor(
    private readonly bridge: FleetBridge,
    private readonly limiter: RateLimiterService,
    private readonly accessTokens: AccessTokenService,
    private readonly throttle: LoginThrottleService,
    private readonly users: UsersService,
  ) {}

  private fleetFlag(userId: string): string {
    return this.limiter.key('auth', 'portal', 'fleet', userId);
  }

  private fleetTicketKey(ticketId: string): string {
    return this.limiter.key('auth', 'portal', 'fleet-ticket', ticketId);
  }

  private fleetTicketUsedKey(ticketId: string): string {
    return this.limiter.key('auth', 'portal', 'fleet-ticket-used', ticketId);
  }

  /**
   * Called after a staff password was proven here. Remembers whether Fleet also accepts the same
   * email and password. Never throws: the sign-in must not depend on Fleet.
   */
  async noteFleetAccess(
    user: { _id: { toHexString(): string }; userType: string; email?: string | undefined },
    password: string,
  ): Promise<void> {
    if (!this.bridge.enabled || user.userType !== 'STAFF' || !user.email) return;
    try {
      const key = this.fleetFlag(user._id.toHexString());
      if (await this.bridge.isFleetAdmin(user.email, password)) {
        await this.limiter.setFlag(key, FLEET_ACCESS_SECONDS);
      } else {
        await this.limiter.clear(key);
      }
    } catch {
      // Redis or Fleet trouble: the person simply sees no Fleet choice this time
    }
  }

  /** The systems this staff member may open now. Abra Travels first; Fleet only if Fleet said yes. */
  async systemsFor(actor: AuthenticatedUserActor): Promise<PortalSystemView[]> {
    const systems: PortalSystemView[] = [{ key: 'ABRA_TRAVELS' }];
    if (actor.userType !== 'STAFF' || !this.bridge.enabled) return systems;
    if ((await this.limiter.secondsRemaining(this.fleetFlag(actor.userId))) > 0) {
      systems.push({ key: 'FLEET' });
    }
    return systems;
  }

  /** The address that signs the person in to Fleet. Refused unless Fleet said yes at sign-in. */
  async launch(actor: AuthenticatedUserActor, system: PortalSystem): Promise<{ url: string }> {
    if (system !== 'FLEET') {
      throw new ApiException('VALIDATION_FAILED', 'Only the Fleet system needs a launch address.');
    }
    const allowed = (await this.systemsFor(actor)).some((entry) => entry.key === 'FLEET');
    if (!allowed) {
      throw new ApiException('PERMISSION_DENIED', 'You cannot open the Fleet system from here.');
    }
    const user = await this.users.getById(actor.userId);
    if (!user.email) {
      throw new ApiException('PERMISSION_DENIED', 'You cannot open the Fleet system from here.');
    }
    const pass = await this.accessTokens.issuePortalLaunch(user.email, 'FLEET', true);
    return { url: this.bridge.launchUrl(pass.token) };
  }

  /**
   * For an admin who exists only in Fleet: the email and password are checked with Fleet. The
   * answer for a wrong password is the same as for an unknown email. When Fleet does not answer,
   * that is said (SERVICE_UNAVAILABLE) and not counted as a wrong password. Returns a short-lived,
   * single-use ticket so the select page can be shown before exchanging it for a one-minute pass.
   */
  async fleetOnly(
    input: { identifier: string; password: string },
    client: ClientRequestInfo,
  ): Promise<{ ticket: string; email: string; expiresInSeconds: number }> {
    if (!this.bridge.enabled || !input.identifier.includes('@')) {
      throw new ApiException(
        'INVALID_CREDENTIALS',
        'The email, phone number or password is incorrect.',
      );
    }
    await this.throttle.assertIpAllowed(client.ip);
    const email = normalizeEmail(input.identifier);
    const identifier = `fleet:${email}`;
    await this.throttle.assertNotLocked('password', identifier);
    const accepted = await this.bridge.isFleetAdmin(email, input.password);
    if (accepted === null) {
      throw new ApiException(
        'SERVICE_UNAVAILABLE',
        'Corporate Travels cannot be reached right now. Try again in a few minutes.',
      );
    }
    if (!accepted) {
      await this.throttle.recordFailure('password', identifier);
      throw new ApiException(
        'INVALID_CREDENTIALS',
        'The email, phone number or password is incorrect.',
      );
    }
    await this.throttle.recordSuccess('password', identifier);
    // The app asks the Abra Travels sign-in first, which counted this person as a failed try. With
    // no account here for this email there was nothing to guess, so those tries are forgotten;
    // otherwise a few correct sign-ins in a row would lock them. If an account exists, its count stays.
    if ((await this.users.findAccountsByLoginIdentifier(email, undefined)).length === 0) {
      await this.throttle.clear('password', email);
    }
    const ticket = await this.accessTokens.issueFleetTicket(email);
    await this.limiter.setFlag(this.fleetTicketKey(ticket.ticketId), ticket.expiresInSeconds);
    return { ticket: ticket.token, email, expiresInSeconds: ticket.expiresInSeconds };
  }

  /** Exchanges a Fleet-only ticket once for a one-minute Fleet launch URL. */
  async fleetLaunch(ticketStr: string, client: ClientRequestInfo): Promise<{ url: string }> {
    if (!this.bridge.enabled) {
      throw new ApiException('UNAUTHENTICATED', 'Authentication is required');
    }
    await this.throttle.assertIpAllowed(client.ip);
    const ticket = await this.accessTokens.verifyFleetTicket(ticketStr);
    const activeKey = this.fleetTicketKey(ticket.ticketId);
    const usedKey = this.fleetTicketUsedKey(ticket.ticketId);
    const active = (await this.limiter.secondsRemaining(activeKey)) > 0;
    const first = await this.limiter.setFlag(usedKey, ticket.expiresInSeconds + 10, true);
    await this.limiter.clear(activeKey);
    if (!active || !first) {
      throw new ApiException('UNAUTHENTICATED', 'Authentication is required');
    }
    const pass = await this.accessTokens.issuePortalLaunch(ticket.email, 'FLEET', false);
    return { url: this.bridge.launchUrl(pass.token) };
  }

  /** Cancels a pending Fleet-only ticket when the user signs out on the select page. */
  async fleetCancel(ticketStr: string): Promise<{ cancelled: true }> {
    try {
      const ticket = await this.accessTokens.verifyFleetTicket(ticketStr);
      await this.limiter.setFlag(
        this.fleetTicketUsedKey(ticket.ticketId),
        ticket.expiresInSeconds + 10,
        true,
      );
      await this.limiter.clear(this.fleetTicketKey(ticket.ticketId));
    } catch {
      // Expired or invalid tickets are already unusable.
    }
    return { cancelled: true };
  }

  /**
   * Called by the Fleet system with a pass. Answers with the email the pass was made for, once:
   * the same pass is refused the second time. Only for a caller that knows the shared secret.
   * abraAccess says whether the person is signed in to Abra Travels too, so Fleet offers its
   * "Switch to Abra Travels" button only to them.
   */
  async verifyLaunch(
    token: string,
    secret: string | undefined,
    client: ClientRequestInfo,
  ): Promise<{ email: string; abraAccess: boolean }> {
    if (!this.bridge.enabled || !sameSecret(secret, this.bridge.secret)) {
      throw new ApiException('UNAUTHENTICATED', 'Authentication is required');
    }
    await this.throttle.assertIpAllowed(client.ip);
    const pass = await this.accessTokens.verifyPortalLaunch(token);
    if (pass.system !== 'FLEET') {
      throw new ApiException('UNAUTHENTICATED', 'Authentication is required');
    }
    const first = await this.limiter.setFlag(
      this.limiter.key('auth', 'portal', 'pass-used', pass.tokenId),
      pass.expiresInSeconds + 10,
      true,
    );
    if (!first) throw new ApiException('UNAUTHENTICATED', 'Authentication is required');
    return { email: pass.email, abraAccess: pass.abraAccess === true };
  }
}

class PortalLaunchDto extends createZodDto(z.object({ system: z.enum(PORTAL_SYSTEMS) })) {}
class FleetOnlyDto extends createZodDto(
  z.object({
    identifier: z.string().trim().min(3).max(254),
    password: z.string().min(1).max(200),
  }),
) {}
class VerifyLaunchDto extends createZodDto(z.object({ token: z.string().min(20).max(2000) })) {}
class FleetTicketDto extends createZodDto(z.object({ ticket: z.string().min(20).max(2000) })) {}

@ApiTags('authentication')
@Controller()
export class PortalController {
  constructor(private readonly portal: PortalSignInService) {}

  @Get('portal/systems')
  @AuthenticatedOnly()
  @ApiOperation({
    summary: 'Which systems this admin can open',
    description:
      'Authenticated. Always Abra Travels; also the Fleet system (Corporate travels) when that ' +
      'is switched on and the Fleet system accepted the same email and password at sign-in.',
  })
  @ApiResponse({ status: 200, description: '{ systems: [{ key }] }' })
  async systems(
    @CurrentActor() actor: AuthenticatedUserActor,
  ): Promise<{ systems: PortalSystemView[] }> {
    return { systems: await this.portal.systemsFor(actor) };
  }

  @Post('portal/launch')
  @AuthenticatedOnly()
  @HttpCode(200)
  @ZodApiBody(PortalLaunchDto)
  @ApiOperation({
    summary: 'The address that opens another system already signed in',
    description:
      'Authenticated. For FLEET: a one-minute, single-use address. FORBIDDEN unless the Fleet ' +
      'system accepted this admin at sign-in.',
  })
  @ApiResponse({ status: 200, description: '{ url }' })
  launch(
    @CurrentActor() actor: AuthenticatedUserActor,
    @Body() body: PortalLaunchDto,
  ): Promise<{ url: string }> {
    return this.portal.launch(actor, body.system);
  }

  @Post('auth/portal/fleet-only')
  @PublicEndpoint()
  @HttpCode(200)
  @ZodApiBody(FleetOnlyDto)
  @ApiOperation({
    summary: 'Sign in an admin who exists only in the Fleet system',
    description:
      'Public, throttled like the password sign-in. Checks the email and password with the Fleet ' +
      'system and answers with a short-lived, single-use ticket for the select page.',
  })
  @ApiResponse({ status: 200, description: '{ ticket, email, expiresInSeconds }' })
  @ApiResponse({ status: 401, description: 'INVALID_CREDENTIALS' })
  fleetOnly(
    @Body() body: FleetOnlyDto,
    @Req() request: Request,
  ): Promise<{ ticket: string; email: string; expiresInSeconds: number }> {
    return this.portal.fleetOnly(body, clientRequestInfo(request));
  }

  @Post('auth/portal/fleet-launch')
  @PublicEndpoint()
  @HttpCode(200)
  @ZodApiBody(FleetTicketDto)
  @ApiOperation({
    summary: 'Exchange a Fleet-only ticket once for a one-minute launch address',
  })
  @ApiResponse({ status: 200, description: '{ url }' })
  @ApiResponse({ status: 401, description: 'UNAUTHENTICATED' })
  fleetLaunch(@Body() body: FleetTicketDto, @Req() request: Request): Promise<{ url: string }> {
    return this.portal.fleetLaunch(body.ticket, clientRequestInfo(request));
  }

  @Post('auth/portal/fleet-cancel')
  @PublicEndpoint()
  @HttpCode(200)
  @ZodApiBody(FleetTicketDto)
  @ApiOperation({
    summary: 'Cancel a pending Fleet-only ticket on sign-out',
  })
  @ApiResponse({ status: 200, description: '{ cancelled: true }' })
  fleetCancel(@Body() body: FleetTicketDto): Promise<{ cancelled: true }> {
    return this.portal.fleetCancel(body.ticket);
  }

  @Post('auth/portal/verify-launch')
  @PublicEndpoint()
  @HttpCode(200)
  @ZodApiBody(VerifyLaunchDto)
  @ApiOperation({
    summary: 'For the Fleet system: check a launch pass once',
    description:
      'Server to server. Needs the shared secret in X-Portal-Secret. Answers with the email the ' +
      'pass was made for; the same pass is refused the second time.',
  })
  @ApiResponse({ status: 200, description: '{ email, abraAccess }' })
  @ApiResponse({ status: 401, description: 'UNAUTHENTICATED' })
  verifyLaunch(
    @Body() body: VerifyLaunchDto,
    @Headers('x-portal-secret') secret: string | undefined,
    @Req() request: Request,
  ): Promise<{ email: string; abraAccess: boolean }> {
    return this.portal.verifyLaunch(body.token, secret, clientRequestInfo(request));
  }
}
