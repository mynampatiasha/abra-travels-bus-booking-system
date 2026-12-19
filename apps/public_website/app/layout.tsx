import type { Metadata } from 'next';
import { Inter } from 'next/font/google';
import './globals.css';
import { Header } from '../components/header';
import { Footer } from '../components/footer';
import { CookieBanner } from '../components/cookie-banner';
import { getPublicApiClient } from '../lib/abra-public-api-client';

const inter = Inter({ subsets: ['latin'], weight: ['400', '600', '800'] });

export const metadata: Metadata = {
  title: 'Abra Travels',
  description:
    'Book bus tickets between cities in South India. Compare operators, timings and fares, and track your bus live.',
};

export default async function RootLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  const api = getPublicApiClient();
  let contact = undefined;
  try {
    contact = await api.contact();
  } catch {
    // fallback if api error
  }

  // A policy page that is not published has no footer link (it would open "not found")
  const keys = ['terms', 'privacy', 'refund', 'grievance', 'about'];
  const pages = await Promise.all(keys.map((key) => api.contentPage(key)));
  // When none can be read the backend is unreachable, so the links are left as they are
  const unpublished = pages.some(Boolean) ? keys.filter((_, i) => !pages[i]) : [];

  return (
    <html lang="en">
      <body className={inter.className}>
        <Header locale="en" />
        <main>{children}</main>
        <Footer locale="en" contact={contact} unpublished={unpublished} />
        <CookieBanner locale="en" />
      </body>
    </html>
  );
}
