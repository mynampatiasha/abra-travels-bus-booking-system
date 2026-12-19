/**
 * Where the live Abra apps are. Used when a deployment does not set the matching variable, so a
 * link sent to a person never points to an address that does not open. Local development sets its
 * own values in the environment file.
 */
export const LIVE_ADDRESSES = {
  /** The public booking website: bookings, tracking, trip sharing, offers. */
  website: 'https://booking.abra-travels.com',
  /** The bus operator app (apps/client_portal). */
  operatorApp: 'https://operator.abra-travels.com',
  /** The Abra staff app (apps/admin_app). */
  adminApp: 'https://workspace.abra-travels.com',
} as const;
