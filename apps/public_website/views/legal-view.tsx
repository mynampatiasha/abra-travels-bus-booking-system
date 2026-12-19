import { textFor } from '../lib/text';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { getPublicApiClient } from '../lib/abra-public-api-client';
import { StructuredDataScript } from '../components/structured-data-script';
import { PlainTextBody } from '../components/plain-text-body';
import { buildBreadcrumbJsonLd } from '../lib/seo-metadata-builder';

interface LegalViewProps {
  pageKey: 'terms' | 'privacy' | 'refund' | 'grievance' | 'about';
  locale?: string;
}

export async function LegalView({ pageKey, locale = 'en' }: LegalViewProps) {
  const tx = textFor(locale);
  const api = getPublicApiClient();
  const page = await api.contentPage(pageKey);

  if (!page) {
    notFound();
  }

  const slabs = pageKey === 'refund' ? await api.refundSlabs() : [];

  const getLocalizedHref = (path: string) => {
    if (!locale || locale === 'en') return path;
    return `/${locale}${path}`;
  };

  const breadcrumbsJsonLd = buildBreadcrumbJsonLd([
    { name: 'Home', item: getLocalizedHref('/') },
    { name: page.title, item: getLocalizedHref(`/${pageKey}`) },
  ]);

  const formatDate = (iso: string) => {
    try {
      return new Date(iso).toLocaleDateString('en-IN', {
        timeZone: 'Asia/Kolkata',
        day: 'numeric',
        month: 'long',
        year: 'numeric',
      });
    } catch {
      return '';
    }
  };

  return (
    <>
      <StructuredDataScript data={breadcrumbsJsonLd} />

      <section>
        <div className="w legal" style={{ maxWidth: '820px' }}>
          <div className="crumb">
            <Link href={getLocalizedHref('/')}>{tx('Home')}</Link> / {page.title}
          </div>

          <h2>{page.title}</h2>
          {page.updatedAt && (
            <p className="sm m" style={{ marginBottom: '20px' }}>
              {tx('Last updated {date}.', { date: formatDate(page.updatedAt) })}
            </p>
          )}

          <PlainTextBody content={page.body} />

          {slabs.length > 0 && (
            <div style={{ marginTop: '30px' }}>
              <h3>{tx('Cancellation refunds')}</h3>
              <table style={{ width: '100%', borderCollapse: 'collapse', marginTop: '12px' }}>
                <thead>
                  <tr style={{ textAlign: 'left' }}>
                    <th style={{ padding: '10px', border: '1px solid var(--ln)' }}>{tx('Cancelled before departure')}</th>
                    <th style={{ padding: '10px', border: '1px solid var(--ln)' }}>{tx('Refund')}</th>
                  </tr>
                </thead>
                <tbody>
                  {slabs.map((slab) => (
                    <tr key={slab.hoursBefore}>
                      <td style={{ padding: '10px', border: '1px solid var(--ln)' }}>{tx('{hours} hours or more', { hours: String(slab.hoursBefore) })}</td>
                      <td style={{ padding: '10px', border: '1px solid var(--ln)' }}>{slab.refundPct}%</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      </section>
    </>
  );
}
