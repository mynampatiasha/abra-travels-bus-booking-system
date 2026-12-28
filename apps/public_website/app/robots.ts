import { MetadataRoute } from 'next';

const BASE_URL = process.env.NEXT_PUBLIC_SITE_URL || 'https://booking.abra-travels.com';

export default function robots(): MetadataRoute.Robots {
  return {
    rules: [
      {
        userAgent: '*',
        allow: '/',
        disallow: ['/api/', '/preview/', '/s/', '/rate/'],
      },
    ],
    sitemap: `${BASE_URL}/sitemap.xml`,
  };
}
