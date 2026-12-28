'use client';

import { textFor } from '../lib/text';
import Link from 'next/link';
import { MovingLogo } from './moving-logo';
import { usePathname } from 'next/navigation';
import { SocialIcon } from './social-icon';
import { COMPANY, companyContact } from '../lib/company';
import { whatsAppLink } from '../lib/share-links';
import { getDictionary, localeOfPath } from '../lib/i18n';
import type { ContactView } from '../lib/types';

interface FooterProps {
  locale?: string;
  contact?: ContactView;
  /** Policy pages the backend has not published: their links are left out. */
  unpublished?: string[];
}

export function Footer({ locale: fallback = 'en', contact, unpublished = [] }: FooterProps) {
  const locale = localeOfPath(usePathname(), fallback);
  const dict = getDictionary(locale);
  const tx = textFor(locale);
  const getLocalizedHref = (path: string) => {
    if (!locale || locale === 'en') {
      return path;
    }
    return `/${locale}${path}`;
  };

  const { phone, whatsapp, emails, address } = companyContact(contact);

  const contacts: Array<[icon: string, label: string, value: string, href?: string]> = [
    ['phone', 'Phone', phone, `tel:${phone.replace(/[^\d+]/g, '')}`],
    ['whatsapp', 'WhatsApp', whatsapp, whatsAppLink('', whatsapp)],
    ...emails.map((email): [string, string, string, string] => ['email', 'Email', email, `mailto:${email}`]),
    ['web', 'Website', COMPANY.website, `https://${COMPANY.website}`],
    ['pin', 'Office', address, `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(address)}`],
  ];

  return (
    <footer className="foot">
      <div className="w foot-contacts">
        {contacts.map(([icon, label, value, href]) => {
          const inner = (
            <>
              <span className={`foot-icon ic-${icon}`}>
                <SocialIcon name={icon} />
              </span>
              <span className="grow">
                <small>{tx(label)}</small>
                {value}
              </span>
            </>
          );
          return href ? (
            <a
              key={`${icon}-${value}`}
              className="foot-card"
              href={href}
              {...(href.startsWith('https://') ? { target: '_blank', rel: 'noopener noreferrer' } : {})}
            >
              {inner}
            </a>
          ) : (
            <div key={`${icon}-${value}`} className="foot-card">
              {inner}
            </div>
          );
        })}
      </div>

      <div className="w foot-cols">
        <div>
          <div className="logo" style={{ color: '#fff' }}>
            <MovingLogo />
            Abra Travels
          </div>
          <p className="sm" style={{ marginTop: '10px' }}>
            {dict.footer.tagline}
          </p>
          <div className="foot-social">
            {COMPANY.social.map(([name, url]) => (
              <a key={name} href={url} target="_blank" rel="noopener noreferrer" aria-label={name} title={name}>
                <SocialIcon name={name} />
              </a>
            ))}
          </div>
        </div>

        <div>
          <h4>{dict.footer.company}</h4>
          {!unpublished.includes('about') && <Link href={getLocalizedHref('/about')}>{dict.footer.aboutUs}</Link>}
          <Link href={getLocalizedHref('/contact')}>{dict.footer.contactUs}</Link>
          <Link href={getLocalizedHref('/partner')}>{dict.footer.partnerWithUs}</Link>
          <Link href={getLocalizedHref('/help')}>{dict.footer.help}</Link>
        </div>

        <div>
          <h4>{dict.footer.travel}</h4>
          <Link href={getLocalizedHref('/routes')}>{dict.popularRoutes.title}</Link>
          <Link href={getLocalizedHref('/offers')}>{dict.offers.title}</Link>
          <Link href={getLocalizedHref('/track')}>{dict.nav.trackBus}</Link>
        </div>

        <div>
          <h4>{dict.footer.legal}</h4>
          {!unpublished.includes('terms') && <Link href={getLocalizedHref('/terms')}>{dict.footer.terms}</Link>}
          {!unpublished.includes('privacy') && <Link href={getLocalizedHref('/privacy')}>{dict.footer.privacy}</Link>}
          {!unpublished.includes('refund') && <Link href={getLocalizedHref('/refund')}>{dict.footer.refund}</Link>}
          {!unpublished.includes('grievance') && <Link href={getLocalizedHref('/grievance')}>{dict.footer.grievance}</Link>}
        </div>
      </div>

      <div className="w sm foot-end">© {new Date().getFullYear()} Abra Travels</div>
    </footer>
  );
}
