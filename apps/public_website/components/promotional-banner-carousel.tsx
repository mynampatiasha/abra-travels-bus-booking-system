import { BannerSlider } from './banner-slider';
import Link from 'next/link';
import type { CityView, PublicBannerView } from '../lib/types';

interface PromotionalBannerCarouselProps {
  banners: PublicBannerView[];
  cities?: CityView[];
  locale?: string;
}

/** The background behind the picture, and what is seen when the picture cannot load. */
const COLOURS: Record<string, string> = { NAVY_BLUE: 'ban0', BLUE_SKY: 'ban1', GREEN_NAVY: 'ban2', NONE: 'ban0' };

/** A stored picture is a path under the API; a hosted one is already a full address. */
function imageAddress(path: string | null): string | null {
  if (!path) return null;
  if (/^https?:\/\//.test(path)) return path;
  const base = (process.env.NEXT_PUBLIC_API_BASE_URL || process.env.API_BASE_URL || 'http://localhost:4000').replace(
    /\/+$/,
    '',
  );
  return `${base}/api/v1/${path}`;
}

/** Where the banner leads on the website; null when the website has no page for it. */
export function bannerHref(banner: PublicBannerView, cities: CityView[] = [], locale = 'en'): string | null {
  const prefix = locale === 'en' ? '' : `/${locale}`;
  const value = (banner.linkValue || '').trim();
  switch (banner.linkType) {
    case 'OFFER':
      return value ? `${prefix}/offers?offer=${encodeURIComponent(value)}` : `${prefix}/offers`;
    case 'ROUTE_SEARCH': {
      const [from, to] = value.split(':').map((id) => cities.find((c) => c.id === id)?.name);
      return from && to
        ? `${prefix}/search?from=${encodeURIComponent(from)}&to=${encodeURIComponent(to)}`
        : null;
    }
    case 'SCREEN': {
      const screen = value.toLowerCase().replace(/[^a-z]/g, '');
      if (screen === 'offers') return `${prefix}/offers`;
      if (screen === 'support') return `${prefix}/help`;
      if (screen === 'search' || screen === 'home') return prefix || '/';
      return null;
    }
    case 'URL':
      return value.startsWith('https://') ? value : null;
    default:
      return null;
  }
}

export function PromotionalBannerCarousel({ banners, cities = [], locale = 'en' }: PromotionalBannerCarouselProps) {
  if (!banners || banners.length === 0) return null;

  return (
    <section>
      <div className="w">
        <BannerSlider locale={locale}>
        {banners.map((b) => {
          const className = `ban ${COLOURS[b.colourStyle] ?? 'ban0'}`;
          const mobile = imageAddress(b.imageUrl ?? b.desktopImageUrl);
          const desktop = imageAddress(b.desktopImageUrl);
          const href = bannerHref(b, cities, locale);
          const words = (
            <>
              <b style={{ fontSize: '20px' }}>{b.title}</b>
              {b.subtitle && <span>{b.subtitle}</span>}
              {href && b.buttonText && <span className="ban-btn">{b.buttonText}</span>}
            </>
          );
          // A picture has its own words, so the title and button sit under it, not on it
          const content = mobile ? (
            <>
              <picture>
                {desktop && <source media="(min-width: 901px)" srcSet={desktop} />}
                {/* The API serves the picture already sized */}
                <img src={mobile} alt="" />
              </picture>
              <span className="ban-words">{words}</span>
            </>
          ) : (
            words
          );
          if (!href) {
            return (
              <div key={b.id} className={className}>
                {content}
              </div>
            );
          }
          return href.startsWith('https://') ? (
            <a key={b.id} className={className} href={href} target="_blank" rel="noopener noreferrer">
              {content}
            </a>
          ) : (
            <Link key={b.id} className={className} href={href}>
              {content}
            </Link>
          );
        })}
        </BannerSlider>
      </div>
    </section>
  );
}
