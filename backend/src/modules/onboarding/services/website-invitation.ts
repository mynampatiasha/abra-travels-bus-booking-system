/** Stands for "the website form" where a record needs the id of the person who invited. */
export const WEBSITE_INVITER_ID = '000000000000000000000000';

/** Names go into the email we send, so a name carrying a link is left for staff to look at. */
export const LOOKS_LIKE_LINK = /:\/\/|www\.|[a-z0-9]\.(com|in|net|org|io|co|xyz|info)\b|[<>@]/i;

export type WebsiteInviteResult =
  | { outcome: 'SENT' }
  | { outcome: 'EMAIL_FAILED'; problem: string }
  | { outcome: 'SKIPPED'; problem: string };
