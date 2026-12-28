import { Injectable, Logger, Optional } from '@nestjs/common';
import { ApiException } from '../../../common/errors/api-exception';
import { type ClientRequestInfo } from '../../../common/http/client-request-info';
import { TransactionRunner } from '../../../database/transaction-runner.service';
import { OutboxService } from '../../../events/outbox.service';
import { WelcomeOfferService } from '../../coupons/welcome_offer.service';
import { CustomersService } from '../../customers/services/customers.service';
import { type StoredUser } from '../../users/repositories/user.repository';
import { UsersService } from '../../users/services/users.service';
import {
  type AuthenticationResult,
  AuthSessionIssuer,
  type DeviceInfo,
  type MfaRequiredResult,
} from './auth-session-issuer.service';
import { type OtpRequestResult, OtpService } from './otp.service';
import { PasswordHasher } from './password-hasher.service';
import { assertPasswordAcceptable } from './password-policy';
import { type OtpPurpose } from '../schemas/otp-challenge.schema';
import { accountTypesOf, type SignInApp, updateAppToChooseAccount } from '../sign-in-app';

export interface RegistrationInput {
  phone: string;
  code: string;
  name: string;
  email?: string;
  password?: string;
  preferredLanguage?: string;
  marketingConsent: boolean;
}

/** User types that may sign in with a phone OTP alone (authentication.md §1). */
const OTP_SIGN_IN_USER_TYPES: readonly StoredUser['userType'][] = ['CUSTOMER', 'DRIVER'];

/**
 * Phone OTP sign-in and customer registration. Possession of the phone is proven by the code
 * before anything about the account is revealed or created.
 */
@Injectable()
export class OtpLoginService {
  private readonly logger = new Logger(OtpLoginService.name);

  constructor(
    private readonly otp: OtpService,
    private readonly users: UsersService,
    private readonly customers: CustomersService,
    private readonly transactions: TransactionRunner,
    private readonly issuer: AuthSessionIssuer,
    private readonly hasher: PasswordHasher,
    @Optional() private readonly outbox?: OutboxService,
    @Optional() private readonly welcomeOffer?: WelcomeOfferService,
  ) {}

  /**
   * SIGN_IN codes are sent to any valid number (the account is created on first verification).
   * PASSWORD_RESET codes are sent only to an active account, but the answer is identical either
   * way, so the endpoint cannot be used to find out which numbers are registered.
   */
  async requestCode(
    phone: string,
    purpose: OtpPurpose,
    client: ClientRequestInfo,
    app?: SignInApp,
  ): Promise<OtpRequestResult> {
    // The app's account kind: the email backup and password reset only look at that account
    const userTypes = accountTypesOf(app);
    if (purpose === 'SIGN_IN') {
      return this.otp.request(phone, purpose, client, { deliver: true, userTypes });
    }
    const accounts = await this.users.findAccountsByPhone(phone, userTypes);
    return this.otp.request(phone, purpose, client, {
      deliver: accounts.some((account) => account.status === 'ACTIVE'),
      userTypes,
    });
  }

  /**
   * Signs in the owner of the phone to the account of the app's kind: the customer app signs in
   * to the customer account (created on first use) even when the phone also has a driver or
   * operator account, and the driver app only to the driver account.
   */
  async signIn(
    input: { phone: string; code: string; app?: SignInApp | undefined },
    device: DeviceInfo,
    client: ClientRequestInfo,
  ): Promise<AuthenticationResult | MfaRequiredResult> {
    await this.otp.verify(input.phone, 'SIGN_IN', input.code);

    const appTypes = accountTypesOf(input.app);
    const otpTypes = appTypes
      ? appTypes.filter((type) => OTP_SIGN_IN_USER_TYPES.includes(type))
      : OTP_SIGN_IN_USER_TYPES;
    if (otpTypes.length === 0) {
      throw new ApiException(
        'PERMISSION_DENIED',
        'This account signs in with its password, not with a verification code.',
      );
    }
    const accounts = await this.users.findAccountsByPhone(input.phone, otpTypes);
    // Only an older app that does not say which app it is can find two
    if (accounts.length > 1) throw updateAppToChooseAccount();
    const existing = accounts[0];
    if (!existing) {
      if (input.app === 'driver') {
        throw new ApiException(
          'PERMISSION_DENIED',
          'There is no driver account for this phone number. Ask your bus operator to create your login.',
        );
      }
      const created = await this.createCustomer({ phone: input.phone, marketingConsent: false });
      return this.issuer.issue(created, device, client, { mfaVerified: false });
    }

    this.issuer.assertCanSignIn(existing);
    if (existing.mfa.enabled) return this.issuer.mfaChallengeFor(existing);
    return this.issuer.issue(existing, device, client, { mfaVerified: false });
  }

  /** Customer sign-up with profile details; the phone must be verified by a SIGN_IN code. */
  async register(
    input: RegistrationInput,
    device: DeviceInfo,
    client: ClientRequestInfo,
  ): Promise<AuthenticationResult> {
    if (input.password !== undefined) {
      assertPasswordAcceptable(input.password, input);
    }
    await this.otp.verify(input.phone, 'SIGN_IN', input.code);

    const passwordHash =
      input.password !== undefined ? await this.hasher.hash(input.password) : undefined;
    const user = await this.createCustomer({
      phone: input.phone,
      name: input.name,
      ...(input.email ? { email: input.email } : {}),
      ...(passwordHash ? { passwordHash } : {}),
      ...(input.preferredLanguage ? { preferredLanguage: input.preferredLanguage } : {}),
      marketingConsent: input.marketingConsent,
    });
    return this.issuer.issue(user, device, client, { mfaVerified: false });
  }

  /** User and customer profile are created together or not at all. */
  private async createCustomer(input: {
    phone: string;
    name?: string;
    email?: string;
    passwordHash?: string;
    preferredLanguage?: string;
    marketingConsent: boolean;
  }): Promise<StoredUser> {
    const { marketingConsent, ...userInput } = input;
    const user = await this.transactions.run(async (session) => {
      const created = await this.users.createCustomer(userInput, session);
      await this.customers.createForUser(created._id, { marketingConsent }, session);
      if (this.outbox && this.welcomeOffer && created.phone) {
        const payload = await this.welcomeOffer.signupPayloadFor(
          created._id.toHexString(),
          created.name ?? '',
          created.phone,
        );
        if (payload) {
          await this.outbox.record(
            {
              type: 'customer.signed-up',
              aggregateType: 'customer',
              aggregateId: created._id.toHexString(),
              payload,
            },
            session,
          );
        }
      }
      return created;
    });
    this.logger.log({ userId: user._id.toHexString() }, 'Customer account created');
    return user;
  }
}
