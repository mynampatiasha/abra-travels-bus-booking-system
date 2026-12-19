import { textFor } from '../lib/text';
import { Icon } from './icon';
import { buildTripBookingUrl, hasBookingApp } from '../lib/booking-app-links';
import { formatIndiaTime } from '../lib/format-india-time';
import type { TripSummaryView } from '../lib/types';

interface RouteScheduleSummaryProps {
  trips: TripSummaryView[];
  locale?: string;
}

export function RouteScheduleSummary({ trips, locale = 'en' }: RouteScheduleSummaryProps) {
  const tx = textFor(locale);
  if (!trips || trips.length === 0) {
    return (
      <div className="c">
        <p className="m">{tx('No buses scheduled yet.')}</p>
      </div>
    );
  }

  const formatTime = (iso: string) => formatIndiaTime(iso);

  return (
    <div className="col">
      {trips.map((t) => {
        const startingPaise = t.fare?.startingPaise ?? 0;
        const fareRs = (startingPaise / 100).toFixed(0);
        const durationMinutes = t.durationMinutes ?? 0;
        const hours = (durationMinutes / 60).toFixed(1);
        const bookingUrl = buildTripBookingUrl(t.id);

        return (
          <div key={t.id} className="c bus">
            <div>
              <b>{t.operator?.name ?? 'Verified Operator'}</b>
              <div className="sm m">
                {t.bus?.typeName ?? ''}
              </div>
            </div>

            <div>
              <b>{formatTime(t.departureAt)}</b> → <b>{formatTime(t.arrivalAt)}</b>
              <div className="sm m">
                {hours} h · {t.seats?.available ?? 0} {tx('seats left')}
              </div>
            </div>

            <div>
              <span className="pr">₹{fareRs}</span>
              <div className="sm m">{tx('per seat')}</div>
            </div>

            {hasBookingApp() && (
              <a
                href={bookingUrl}
                className="cta"
                target="_blank"
                rel="noopener noreferrer"
              >
                {tx('Book in app')}
              </a>
            )}
          </div>
        );
      })}
    </div>
  );
}
