import { textFor } from '../lib/text';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getPublicApiClient } from '../lib/abra-public-api-client';
import { Icon } from '../components/icon';
import { PopularRouteGrid } from '../components/popular-route-grid';
import { StructuredDataScript } from '../components/structured-data-script';
import { buildBreadcrumbJsonLd } from '../lib/seo-metadata-builder';

interface CityViewProps {
  citySlug: string;
  locale?: string;
}

export async function CityView({ citySlug, locale = 'en' }: CityViewProps) {
  const tx = textFor(locale);
  const api = getPublicApiClient();
  const data = await api.cityPage(citySlug);

  if (!data) {
    notFound();
  }

  const getLocalizedHref = (path: string) => {
    if (!locale || locale === 'en') return path;
    return `/${locale}${path}`;
  };

  const breadcrumbsJsonLd = buildBreadcrumbJsonLd([
    { name: 'Home', item: getLocalizedHref('/') },
    { name: 'Routes', item: getLocalizedHref('/routes') },
    { name: `From ${data.city.name}`, item: getLocalizedHref(`/bus-tickets/from-${data.city.slug}`) },
  ]);

  return (
    <>
      <StructuredDataScript data={breadcrumbsJsonLd} />

      <section>
        <div className="w">
          <div className="crumb">
            <Link href={getLocalizedHref('/')}>{tx('Home')}</Link> /{' '}
            <Link href={getLocalizedHref('/routes')}>{tx('Routes')}</Link> /{' '}
            {data.city.name}
          </div>

          <h2>{tx('Bus tickets from {city}', { city: data.city.name })}</h2>
          <p className="lead">
            {tx('Explore popular intercity bus routes, boarding terminals, and verified operators from {city}, {state}.', { city: data.city.name, state: data.city.state })}
          </p>

          <h3 style={{ margin: '24px 0 14px' }}>{tx('Popular routes from {city}', { city: data.city.name })}</h3>
          {data.popularRoutesFromCity.length > 0 ? (
            <PopularRouteGrid routes={data.popularRoutesFromCity} locale={locale} />
          ) : (
            <div className="c">
              <p className="m">{tx('No bus routes from {city} are listed yet.', { city: data.city.name })}</p>
            </div>
          )}

          {data.boardingPoints.length > 0 && (
            <>
            <h3 style={{ margin: '36px 0 14px' }}>{tx('Major boarding points in {city}', { city: data.city.name })}</h3>
            <div className="g3">
              {data.boardingPoints.map((bp) => (
                <div key={bp.id} className="c">
                  <div className="row">
                    <Icon name="pin" size={18} className="m" />
                    <b>{bp.name}</b>
                  </div>
                  <p className="sm m" style={{ marginTop: '6px' }}>
                    {bp.address}
                  </p>
                </div>
              ))}
            </div>
            </>
          )}
        </div>
      </section>
    </>
  );
}
