'use client';

import { textFor } from '../lib/text';
import { Fragment, useState } from 'react';
import { COMPANY, companyContact } from '../lib/company';
import { getPublicApiClient } from '../lib/abra-public-api-client';
import type { ContactView } from '../lib/types';

interface ContactViewProps {
  contactInfo: ContactView;
  locale?: string;
}

export function ContactView({ contactInfo, locale = 'en' }: ContactViewProps) {
  const tx = textFor(locale);
  const [name, setName] = useState('');
  const [mobile, setMobile] = useState('');
  const [pnr, setPnr] = useState('');
  const [message, setMessage] = useState('');
  const [feedback, setFeedback] = useState<{ type: 'error' | 'success'; text: string } | null>(null);
  const [submitting, setSubmitting] = useState(false);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setFeedback(null);

    const cleanName = name.trim();
    const cleanMobile = mobile.replace(/\D/g, '');
    const cleanMessage = message.trim();

    if (cleanName.length < 2) {
      setFeedback({ type: 'error', text: tx('Enter your name') });
      return;
    }
    if (cleanMobile.length < 10) {
      setFeedback({ type: 'error', text: tx('Enter a 10-digit mobile number') });
      return;
    }
    if (cleanMessage.length < 10) {
      setFeedback({ type: 'error', text: tx('Write a few words about your question') });
      return;
    }

    setSubmitting(true);
    try {
      const api = getPublicApiClient();
      const res = await api.sendContactMessage({
        name: cleanName,
        mobile: cleanMobile,
        pnr: pnr.trim() || undefined,
        message: cleanMessage,
      });

      if (!res.success) {
        // Keep what was typed so the visitor can correct it
        setFeedback({ type: 'error', text: res.message });
        return;
      }
      setFeedback({ type: 'success', text: res.message });
      setName('');
      setMobile('');
      setPnr('');
      setMessage('');
    } catch (err: unknown) {
      const msg = err instanceof Error ? err.message : 'Failed to send message. Please try again.';
      setFeedback({ type: 'error', text: msg });
    } finally {
      setSubmitting(false);
    }
  };

  const company = companyContact(contactInfo);
  const details = (
    [
      ['Phone', company.phone],
      ['WhatsApp', company.whatsapp],
      ['Email', company.emails.join(', ')],
      ['Hours', contactInfo.hours],
      ['Safety desk', contactInfo.emergency],
      ['Address', company.address],
      ['Website', COMPANY.website],
    ] as const
  ).filter(([, value]) => value);

  return (
    <section>
      <div className="w g2">
        <div>
          <h2>{tx('Contact us')}</h2>
          <p className="lead">{tx('We usually reply within a few hours.')}</p>

          <dl className="kv" style={{ overflowWrap: 'anywhere' }}>
              {details.map(([label, value]) => (
                <Fragment key={label}>
                  <dt>{tx(label)}</dt>
                  <dd>{value}</dd>
                </Fragment>
              ))}
            </dl>
        </div>

        <div className="c col">
          <h3>{tx('Send a message')}</h3>

          <form onSubmit={handleSubmit} className="col" noValidate>
            <div className="form-group">
              <label htmlFor="contact-name">{tx('Your name')}</label>
              <input
                id="contact-name"
                type="text"
                value={name}
                onChange={(e) => setName(e.target.value)}
                placeholder={tx('Enter your name')}
                required
              />
            </div>

            <div className="form-group">
              <label htmlFor="contact-mobile">{tx('Mobile number')}</label>
              <input
                id="contact-mobile"
                type="tel"
                value={mobile}
                onChange={(e) => setMobile(e.target.value)}
                placeholder={tx('10-digit mobile number')}
                required
              />
            </div>

            <div className="form-group">
              <label htmlFor="contact-pnr">{tx('PNR (if about a booking)')}</label>
              <input
                id="contact-pnr"
                type="text"
                value={pnr}
                onChange={(e) => setPnr(e.target.value)}
                placeholder="e.g. ABRK5001A"
              />
            </div>

            <div className="form-group">
              <label htmlFor="contact-message">{tx('Message')}</label>
              <textarea
                id="contact-message"
                value={message}
                onChange={(e) => setMessage(e.target.value)}
                placeholder={tx('How can our support team help you?')}
                rows={4}
                required
              />
            </div>

            <button type="submit" className="cta" disabled={submitting}>
              {submitting ? tx('Sending...') : tx('Send')}
            </button>

            {feedback && (
              <div
                className={`hb ${feedback.type === 'error' ? 'r' : 'g'}`}
                role="alert"
                style={{ marginTop: '10px' }}
              >
                <div>{feedback.text}</div>
              </div>
            )}
          </form>
        </div>
      </div>
    </section>
  );
}
