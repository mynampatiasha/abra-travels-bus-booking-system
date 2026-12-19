'use client';

import { textFor } from '../lib/text';
import type { JourneyStop } from '../lib/types';
import { BusMap } from './bus-map';
import { Icon } from './icon';

export interface LivePositionProps {
  latitude?: number | undefined;
  longitude?: number | undefined;
  lastSeenSecondsAgo?: number | undefined;
  isLive?: boolean | undefined;
  etaMinutes?: number | undefined;
  speed?: number | undefined;
  delayMinutes?: number | undefined;
  nextStopName?: string | undefined;
  progressPercent?: number | undefined;
  stops?: JourneyStop[] | undefined;
  routePolyline?: string | undefined;
  waitingText: string;
  locale?: string | undefined;
}

type Translate = ReturnType<typeof textFor>;

function agoText(tx: Translate, seconds: number): string {
  if (seconds < 60) return tx('just now');
  const minutes = Math.round(seconds / 60);
  if (minutes < 60) return tx('{count} min ago', { count: String(minutes) });
  return tx('{count} h ago', { count: String(Math.round(minutes / 60)) });
}

function durationText(tx: Translate, minutes: number): string {
  if (minutes < 60) return tx('{count} min', { count: String(minutes) });
  return tx('{hours} h {count} min', { hours: String(Math.floor(minutes / 60)), count: String(minutes % 60) });
}

/**
 * Where the bus is, from the last position the driver app sent. No position means no map:
 * the page says so plainly instead of drawing one.
 */
export function LivePosition(props: LivePositionProps) {
  const { latitude, longitude, lastSeenSecondsAgo, isLive, etaMinutes, speed, delayMinutes, nextStopName, progressPercent } = props;
  const stops = props.stops ?? [];
  const tx = textFor(props.locale);
  // The estimate stops at nought once the timetable time has gone by; a bus that is still
  // far away must not be shown as "0 min" from arriving
  const overdue = etaMinutes === 0 && typeof progressPercent === 'number' && progressPercent < 95;

  if (typeof latitude !== 'number' || typeof longitude !== 'number') {
    return (
      <div className="hb b" style={{ marginTop: '16px' }}>
        <Icon name="nav" size={18} />
        <div>{props.waitingText}</div>
      </div>
    );
  }
  const mapUrl = `https://www.google.com/maps/search/?api=1&query=${latitude.toFixed(5)},${longitude.toFixed(5)}`;
  return (
    <div style={{ marginTop: '16px' }}>
      <div className={`hb ${isLive ? 'g' : 'a'}`}>
        <Icon name="nav" size={18} />
        <div>
          {isLive ? tx('Live position') : tx('Signal lost. Last known position')}
          {typeof lastSeenSecondsAgo === 'number' ? `, ${agoText(tx, lastSeenSecondsAgo)}` : ''}
        </div>
      </div>

      {typeof progressPercent === 'number' && (
        <div className="progress" role="progressbar" aria-label={tx('Journey progress')} aria-valuenow={progressPercent} aria-valuemin={0} aria-valuemax={100}>
          <div style={{ width: `${Math.min(100, Math.max(0, progressPercent))}%` }} />
        </div>
      )}

      <div className="facts">
        {overdue && (
          <div>
            <span className="sm m">{tx('Arrival')}</span>
            <b>{tx('Scheduled time has passed')}</b>
          </div>
        )}
        {!overdue && typeof etaMinutes === 'number' && (
          <div>
            <span className="sm m">{tx('Arrives in about')}</span>
            <b>{durationText(tx, etaMinutes)}</b>
          </div>
        )}
        {nextStopName && (
          <div>
            <span className="sm m">{tx('Next stop')}</span>
            <b>{nextStopName}</b>
          </div>
        )}
        {isLive && typeof speed === 'number' && (
          <div>
            <span className="sm m">{tx('Speed')}</span>
            <b>{Math.round(speed)} km/h</b>
          </div>
        )}
        {typeof delayMinutes === 'number' && delayMinutes > 0 && (
          <div>
            <span className="sm m">{tx('Delay')}</span>
            <b>{durationText(tx, delayMinutes)}</b>
          </div>
        )}
      </div>

      <BusMap latitude={latitude} longitude={longitude} stops={stops} routePolyline={props.routePolyline} />
      <p style={{ marginTop: '8px' }}>
        <a href={mapUrl} target="_blank" rel="noopener noreferrer">
          {tx('Open the bus position on a map')}
        </a>
      </p>

      {stops.length > 0 && (
        <ol className="stops" aria-label={tx('Stops')}>
          {stops.map((stop, index) => (
            <li key={`${stop.name}-${index}`}>
              <span className={stop.arrived ? 'm' : undefined}>{stop.name}</span>
              <span className="sm m">
                {stop.arrived
                  ? tx('Passed')
                  : typeof stop.etaMinutes === 'number' && !(overdue && stop.etaMinutes === 0)
                    ? tx('in {time}', { time: durationText(tx, stop.etaMinutes) })
                    : ''}
              </span>
            </li>
          ))}
        </ol>
      )}
    </div>
  );
}
