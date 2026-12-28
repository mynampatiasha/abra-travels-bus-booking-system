import { Injectable, Logger, Optional } from '@nestjs/common';
import { ApiException } from '../../../common/errors/api-exception';
import { type ClientRequestInfo } from '../../../common/http/client-request-info';
import { RateLimiterService } from '../../../common/rate-limit/rate-limiter.service';
import {
  normalizeEmail,
  normalizePhoneNumber,
} from '../../../common/validation/contact-identifiers';
import { UsersService } from '../../users/services/users.service';
import { PortalSignInService } from '../portal_sign_in';
import { accountTypesOf, type SignInApp, updateAppToChooseAccount } from '../sign-in-app';
import { type StoredUser } from '../../users/repositories/user.repository';
import { AccessTokenService } from './access-token.service';
import {
  type AuthenticationResult,
  AuthSessionIssuer,
  type DeviceInfo,
  type MfaRequiredResult,
} from './auth-session-issuer.service';
import { LoginThrottleService } from './login-throttle.service';
import { MfaService, type SecondFactor } from './mfa.service';
import { PasswordHasher } from './password-hasher.service';

/** The same key for every spelling of one identifier, so lockout cannot be dodged by re-typing. */
export function canonicalLoginIdentifier(identifier: string): string {
  if (identifier.includes('@')) return normalizeEmail(identifier);
  return normalizePhoneNumber(identifier) ?? identifier.trim().toLowerCase();
}

function invalidCredentials(): ApiException {
  return new ApiException(
    'INVALID_CREDENTIALS',
    'The email, phone number or password is incorrect.',
  );
}

/**
 * Sign-in with identifier (email or phone) and password, plus the second-factor step for
 * accounts with MFA.
 *
 * Enumeration resistance: an unknown identifier, an account without a password and a wrong
 * password all cost one Argon2id verification, count as a failure for that identifier and answer
 * INVALID_CREDENTIALS. Account status is revealed only after the password was correct.
 */
@Injectable()
export class PasswordLoginService {
  private readonly logger = new Logger(PasswordLoginService.name);

  constructor(
    private readonly users: UsersService,
    private readonly hasher: PasswordHasher,
    private readonly throttle: LoginThrottleService,
    private readonly issuer: AuthSessionIssuer,
    private readonly mfa: MfaService,
    private readonly accessTokens: AccessTokenService,
    private readonly rateLimiter: RateLimiterService,
    // Optional: only the one admin sign-in feature uses it, and nothing depends on its answer
    @Optional() private readonly portal?: PortalSignInService,
  ) {}

  async login(
    input: { identifier: string; password: string; app?: SignInApp | undefined },
    device: DeviceInfo,
    client: ClientRequestInfo,
  ): Promise<AuthenticationResult | MfaRequiredResult> {
    await this.throttle.assertIpAllowed(client.ip);
    const identifier = canonicalLoginIdentifier(input.identifier);
    await this.throttle.assertNotLocked('password', identifier);

    // The app decides the account kind; deleted accounts are never found
    const candidates = await this.users.findAccountsByLoginIdentifier(
      input.identifier,
      accountTypesOf(input.app),
    );
    const { user, passwordCorrect } = await this.checkPassword(candidates, input.password);

    if (!user || !passwordCorrect) {
      const locked = await this.throttle.recordFailure('password', identifier);
      if (locked) this.logger.warn({ userId: user?._id.toHexString() }, 'Sign-in locked');
      throw invalidCredentials();
    }
    await this.throttle.recordSuccess('password', identifier);
    this.issuer.assertCanSignIn(user);

    if (user.passwordHash && this.hasher.needsRehash(user.passwordHash)) {
      await this.users.setPassword(user._id.toHexString(), await this.hasher.hash(input.password));
    }

    // One admin sign-in: also ask the Fleet system about the same email and password (it never
    // throws, and does nothing unless the feature is switched on)
    await this.portal?.noteFleetAccess(user, input.password);

    if (user.mfa.enabled) return this.issuer.mfaChallengeFor(user);
    return this.issuer.issue(user, device, client, { mfaVerified: false });
  }

  /**
   * One account: its password decides. Several (only an older app that does not say which app it
   * is): the account whose password matches; if more than one matches, the app must be updated.
   */
  private async checkPassword(
    candidates: StoredUser[],
    password: string,
  ): Promise<{ user: StoredUser | undefined; passwordCorrect: boolean }> {
    if (candidates.length <= 1) {
      const user = candidates[0];
      const passwordCorrect = user?.passwordHash
        ? await this.hasher.verify(password, user.passwordHash)
        : await this.hasher.verifyAgainstDummy(password);
      return { user, passwordCorrect };
    }
    const matching: StoredUser[] = [];
    for (const candidate of candidates) {
      if (candidate.passwordHash && (await this.hasher.verify(password, candidate.passwordHash))) {
        matching.push(candidate);
      }
    }
    if (matching.length > 1) throw updateAppToChooseAccount();
    return { user: matching[0] ?? candidates[0], passwordCorrect: matching.length === 1 };
  }

  /** Second step of a sign-in for an account with MFA: challenge token + TOTP or recovery code. */
  async completeMfa(
    input: { mfaToken: string } & SecondFactor,
    device: DeviceInfo,
    client: ClientRequestInfo,
  ): Promise<AuthenticationResult> {
    await this.throttle.assertIpAllowed(client.ip);
    const challenge = await this.accessTokens.verifyMfaChallenge(input.mfaToken);

    const user = await this.users.findById(challenge.userId);
    if (!user?.mfa.enabled) {
      throw new ApiException(
        'MFA_INVALID',
        'The verification step has expired. Please sign in again.',
      );
    }
    this.issuer.assertCanSignIn(user);
    await this.mfa.assertSecondFactor(user, {
      ...(input.code !== undefined ? { code: input.code } : {}),
      ...(input.recoveryCode !== undefined ? { recoveryCode: input.recoveryCode } : {}),
    });

    // A challenge token completes at most one sign-in
    const firstUse = await this.rateLimiter.setFlag(
      this.rateLimiter.key('auth', 'mfa-challenge-used', challenge.challengeId),
      challenge.expiresInSeconds + 10,
      true,
    );
    if (!firstUse) {
      throw new ApiException(
        'MFA_INVALID',
        'The verification step has expired. Please sign in again.',
      );
    }
    return this.issuer.issue(user, device, client, { mfaVerified: true });
  }
}
