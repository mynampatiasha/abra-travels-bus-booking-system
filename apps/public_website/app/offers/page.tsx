import { Metadata } from 'next';
import { OffersView } from '../../views/offers-view';
import { getPublicApiClient } from '../../lib/abra-public-api-client';
import { buildPageMetadata } from '../../lib/seo-metadata-builder';

export const revalidate = 900;

export const metadata: Metadata = buildPageMetadata({
  title: 'Bus Ticket Offers & Coupons',
  description:
    'Current Abra Travels coupon codes for intercity bus tickets, with their terms and last dates.',
  path: '/offers',
  locale: 'en',
});

export default async function OffersPage() {
  const api = getPublicApiClient();
  const offers = await api.offers();
  return <OffersView offers={offers} />;
}
