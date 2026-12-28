import { type Request } from 'express';
import { ApiException } from '../../common/errors/api-exception';
import { type UserType } from '../../common/request-context/request-actor';
import { WEB_APP_HEADER } from './refresh-token-cookie';

/*
 * Which account a sign-in uses. One person may have a customer, a driver, an operator and a staff
 * account with the same email or phone; the app decides. Every Abra app names itself in the
 * X-Abra-App header (shared_network ApiClient):
 *
 *   customer (and the public website) → CUSTOMER
 *   driver                            → DRIVER
 *   operator (bus owner portal)       → OPERATOR_STAFF
 *   partner                           → PARTNER_USER
 *   admin                             → STAFF
 *
 * An older app build that does not send the header is still served: when the email or phone has
 * exactly one account (as before), that account is used; when it has several, the person is asked
 * to update the app instead of being signed into the wrong one.
 */

export const SIGN_IN_APPS = ['customer', 'driver', 'operator', 'partner', 'admin'] as const;
export type SignInApp = (typeof SIGN_IN_APPS)[number];

export const ACCOUNT_TYPES_BY_APP: Readonly<Record<SignInApp, readonly UserType[]>> = {
  customer: ['CUSTOMER'],
  driver: ['DRIVER'],
  operator: ['OPERATOR_STAFF'],
  partner: ['PARTNER_USER'],
  admin: ['STAFF'],
};

/** The app named by the request's X-Abra-App header, or undefined (older builds). */
export function signInAppOf(request: Pick<Request, 'headers'> | undefined): SignInApp | undefined {
  const value = request?.headers?.[WEB_APP_HEADER];
  const app = (Array.isArray(value) ? value[0] : value)?.trim().toLowerCase();
  if (app === 'website') return 'customer';
  return SIGN_IN_APPS.find((kind) => kind === app);
}

/** The account kinds the app signs in to; undefined (any kind) when the app is unknown. */
export function accountTypesOf(app: SignInApp | undefined): readonly UserType[] | undefined {
  return app === undefined ? undefined : ACCOUNT_TYPES_BY_APP[app];
}

/** An older app found accounts of several kinds and cannot say which one is meant. */
export function updateAppToChooseAccount(): ApiException {
  return new ApiException(
    'VALIDATION_FAILED',
    'This email or phone number has accounts in more than one Abra app. Update this app to the latest version and sign in again.',
    { accountChoiceRequired: true },
  );
}
