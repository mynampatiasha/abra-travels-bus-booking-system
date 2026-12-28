import { afterEach, describe, expect, it, vi } from 'vitest';
import { getAppStoreUrl, getPlayStoreUrl } from '../lib/app-store-links';

describe('app store links', () => {
  afterEach(() => vi.unstubAllEnvs());

  it('points to the customer app on both stores by default', () => {
    vi.stubEnv('NEXT_PUBLIC_PLAY_STORE_URL', '');
    vi.stubEnv('NEXT_PUBLIC_APP_STORE_URL', '');
    expect(getPlayStoreUrl()).toBe('https://play.google.com/store/apps/details?id=com.abratravels.customer');
    expect(getAppStoreUrl()).toBe('https://apps.apple.com/in/app/abra-travels/id6842296965');
  });

  it('uses a build setting when one is given', () => {
    vi.stubEnv('NEXT_PUBLIC_PLAY_STORE_URL', 'https://example.test/play');
    vi.stubEnv('NEXT_PUBLIC_APP_STORE_URL', 'https://example.test/apple');
    expect(getPlayStoreUrl()).toBe('https://example.test/play');
    expect(getAppStoreUrl()).toBe('https://example.test/apple');
  });
});
