// The customer app's store pages. A build setting can replace either address.
const PLAY_STORE_URL = 'https://play.google.com/store/apps/details?id=com.abratravels.customer';
const APP_STORE_URL = 'https://apps.apple.com/in/app/abra-travels/id6842296965';

export function getPlayStoreUrl(): string {
  return process.env.NEXT_PUBLIC_PLAY_STORE_URL || PLAY_STORE_URL;
}

export function getAppStoreUrl(): string {
  return process.env.NEXT_PUBLIC_APP_STORE_URL || APP_STORE_URL;
}
