import type { Metadata } from 'next';
import { getPublicApiClient } from '../../../lib/abra-public-api-client';
import { RateUsClient } from '../../../components/rate-us-client';

export const dynamic = 'force-dynamic';

export const metadata: Metadata = {
  title: 'Rate your trip | Abra Travels',
  description: 'Share feedback about your recent Abra Travels bus journey.',
  robots: {
    index: false,
    follow: false,
    nocache: true,
  },
};

interface PageProps {
  params: Promise<{ token: string }>;
}

export default async function RateTripPage({ params }: PageProps) {
  const { token } = await params;
  const initial = await getPublicApiClient().publicRating(token);
  return <RateUsClient token={token} initial={initial} />;
}
