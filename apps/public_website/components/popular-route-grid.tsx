import { textFor } from '../lib/text';
import Link from 'next/link';
import { Icon } from './icon';
import type { PopularRouteView } from '../lib/types';

interface PopularRouteGridProps {
  routes: PopularRouteView[];
  locale?: string;
}

export function PopularRouteGrid({ routes, locale = 'en' }: PopularRouteGridProps) {
  const tx = textFor(locale);
  const getLocalizedHref = (slug: string) => {
    const path = `/bus-tickets/${slug}`;
    if (!locale || locale === 'en') {
      return path;
    }
    return `/${locale}${path}`;
  };

  return (
    <div className="g3">
      {routes.map((r) => (
        <Link
          key={r.slug}
          href={getLocalizedHref(r.slug)}
          className="rt"
        >
          <Icon name="pin" size={20} />
          <span className="grow">
            <b>{r.name.replace(' to ', ' → ')}</b>
            <div className="sm m">
              {tx('{count} buses this week', { count: String(r.busesThisWeek) })}{r.minFarePaise !== null ? ` · ${tx('from {fare}', { fare: `₹${(r.minFarePaise / 100).toFixed(0)}` })}` : ''}
            </div>
          </span>
          <Icon name="chevR" size={16} />
        </Link>
      ))}
    </div>
  );
}
