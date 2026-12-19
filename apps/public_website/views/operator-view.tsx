import { textFor } from '../lib/text';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getPublicApiClient } from '../lib/abra-public-api-client';
import { Icon } from '../components/icon';
import { StructuredDataScript } from '../components/structured-data-script';
import { buildBreadcrumbJsonLd } from '../lib/seo-metadata-builder';
import { getBookingAppBaseUrl, hasBookingApp } from '../lib/booking-app-links';

interface OperatorViewProps {
  slug: string;
  locale?: string;
}

export async function OperatorView({ slug, locale = 'en' }: OperatorViewProps) {
  const tx = textFor(locale);
  const api = getPublicApiClient();
  const op = await api.operatorPage(slug);

  if (!op) {
    notFound();
  }

  const getLocalizedHref = (path: string) => {
    if (!locale || locale === 'en') return path;
    return `/${locale}${path}`;
  };

  const breadcrumbsJsonLd = buildBreadcrumbJsonLd([
    { name: 'Home', item: getLocalizedHref('/') },
    { name: 'Operators', item: getLocalizedHref('/routes') },
    { name: op.name, item: getLocalizedHref(`/operators/${op.slug}`) },
  ]);

  return (
    <>
      <StructuredDataScript data={breadcrumbsJsonLd} />

      <section>
        <div className="w">
          <div className="crumb">
            <Link href={getLocalizedHref('/')}>{tx('Home')}</Link> /{' '}
            <Link href={getLocalizedHref('/routes')}>{tx('Operators')}</Link> /{' '}
            {op.name}
          </div>

          <div className="row bt rw" style={{ marginBottom: '16px' }}>
            <div>
              <div className="row" style={{ gap: '10px' }}>
                <h2>{op.name}</h2>
                <span className="st g">{tx('Verified Partner')}</span>
              </div>
              <p className="lead" style={{ marginTop: '4px', marginBottom: 0 }}>
                {tx('{buses} buses · {routes} active routes', { buses: String(op.fleetSize), routes: String(op.routesServed) })}
              </p>
            </div>

            {hasBookingApp() && (
              <a
                href={`${getBookingAppBaseUrl()}#operator=${op.id}`}
                className="cta"
                target="_blank"
                rel="noopener noreferrer"
              >
                <Icon name="bus" size={18} /> {tx('Book with {name}', { name: op.name })}
              </a>
            )}
          </div>

          {op.amenities.length > 0 && <h3 style={{ margin: '28px 0 12px' }}>{tx('Bus amenities')}</h3>}
          <div className="g4">
            {op.amenities.map((am, idx) => (
              <div key={idx} className="c row">
                <Icon name="check" size={18} className="m" />
                <span style={{ fontWeight: 600 }}>{am}</span>
              </div>
            ))}
          </div>
        </div>
      </section>
    </>
  );
}
