import { textFor } from '../lib/text';
import Link from 'next/link';
import { getPublicApiClient } from '../lib/abra-public-api-client';
import { Icon } from '../components/icon';
import { StructuredDataScript } from '../components/structured-data-script';
import { buildBreadcrumbJsonLd } from '../lib/seo-metadata-builder';

interface RoutesListViewProps {
  locale?: string;
}

export async function RoutesListView({ locale = 'en' }: RoutesListViewProps) {
  const tx = textFor(locale);
  const api = getPublicApiClient();
  const routes = await api.popularRoutes();

  const getLocalizedHref = (path: string) => {
    if (!locale || locale === 'en') return path;
    return `/${locale}${path}`;
  };

  const breadcrumbsJsonLd = buildBreadcrumbJsonLd([
    { name: 'Home', item: getLocalizedHref('/') },
    { name: 'Bus Routes', item: getLocalizedHref('/routes') },
  ]);

  return (
    <>
      <StructuredDataScript data={breadcrumbsJsonLd} />

      <section>
        <div className="w">
          <div className="crumb">
            <Link href={getLocalizedHref('/')}>{tx('Home')}</Link> / {tx('Bus Routes')}
          </div>

          <h2>{tx('Bus routes')}</h2>
          <p className="lead">{tx('Every route served by verified Abra operators.')}</p>

          {routes.length === 0 && (
            <div className="c">
              <p className="m">{tx('No bus routes are listed yet.')}</p>
            </div>
          )}

          <div className="g3">
            {routes.map((r) => (
              <Link
                key={r.slug}
                href={getLocalizedHref(`/bus-tickets/${r.slug}`)}
                className="rt"
              >
                <Icon name="pin" size={20} />
                <span className="grow">
                  <b>{r.name.replace(' to ', ' → ')}</b>
                  <div className="sm m">
                    {[r.distanceKm !== null ? `${r.distanceKm} km` : '', r.durationHours !== null ? `${r.durationHours} h` : '', r.minFarePaise !== null ? tx('from {fare}', { fare: `₹${(r.minFarePaise / 100).toFixed(0)}` }) : tx('{count} buses this week', { count: String(r.busesThisWeek) })].filter(Boolean).join(' · ')}
                  </div>
                </span>
                <Icon name="chevR" size={16} />
              </Link>
            ))}
          </div>
        </div>
      </section>
    </>
  );
}
