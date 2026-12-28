'use client';

import { useCallback, useEffect, useState, type CSSProperties, type FormEvent } from 'react';
import { createPortal } from 'react-dom';
import Link from 'next/link';
import { getPublicApiClient } from '../lib/abra-public-api-client';
import { getAppStoreUrl, getPlayStoreUrl } from '../lib/app-store-links';
import type { PublicRatingState, PublicRatingTag, PublicRatingTripInfo } from '../lib/types';
import styles from './rate-us.module.css';

interface RateUsClientProps {
  token: string;
  initial: PublicRatingState | null;
}

type ViewMode =
  | 'form'
  | 'done'
  | 'rated'
  | 'edit_expired'
  | 'trip_not_finished'
  | 'expired_or_invalid'
  | 'offline';

type DeviceKind = 'android' | 'ios' | 'pc';

const WORDS = ['Tap a star to rate', 'Very bad', 'Not good', 'Okay', 'Good', 'Excellent!'] as const;
const FACES = ['🙂', '😞', '🙁', '😐', '😊', '🤩'] as const;
const FLY_EMOJIS: Partial<Record<number, readonly string[]>> = {
  4: ['👍', '💙', '✨'],
  5: ['🎉', '⭐', '💙', '✨', '👏'],
};

const TAG_OPTIONS: ReadonlyArray<{ id: PublicRatingTag; label: string }> = [
  { id: 'CLEANLINESS', label: 'Cleanliness' },
  { id: 'PUNCTUALITY', label: 'Punctuality' },
  { id: 'STAFF_BEHAVIOUR', label: 'Staff behaviour' },
  { id: 'OVERALL_EXPERIENCE', label: 'Overall experience' },
];

function StarIcon({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 24 24" className={className} aria-hidden="true">
      <path d="M12 2.6l2.9 6 6.6.9-4.8 4.6 1.2 6.5L12 17.5l-5.9 3.1 1.2-6.5L2.5 9.5l6.6-.9z" />
    </svg>
  );
}

function BusIcon() {
  return (
    <svg viewBox="0 0 24 24" fill="#fff" aria-hidden="true">
      <path d="M5 5h14a2 2 0 0 1 2 2v9h-2a2 2 0 0 1-4 0H9a2 2 0 0 1-4 0H3V7a2 2 0 0 1 2-2zm0 2v4h4V7zm6 0v4h4V7zm6 0v4h2V7z" />
    </svg>
  );
}

function PlayIcon() {
  return (
    <svg viewBox="0 0 24 24" aria-hidden="true">
      <path fill="#36BDF5" d="M4 2.8v18.4L13 12z" />
      <path fill="#4CD07D" d="M4 2.8 13 12l3-3z" />
      <path fill="#FF6B5E" d="M4 21.2 13 12l3 3z" />
      <path fill="#FFC83D" d="m16 9 4.6 3L16 15l-3-3z" />
    </svg>
  );
}

function AppleIcon() {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="#fff" strokeWidth="2.4" strokeLinecap="round" aria-hidden="true">
      <path d="M13.5 4 6.6 16M10.5 4l7.8 13.5M3.5 16H14M17.4 16h3.1M5 19l-.7 1.2" />
    </svg>
  );
}

function formatIndiaDateTime(iso: string | null | undefined): string {
  if (!iso) return '';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '';
  return new Intl.DateTimeFormat('en-IN', {
    day: 'numeric',
    month: 'short',
    year: 'numeric',
    hour: 'numeric',
    minute: '2-digit',
    hour12: true,
    timeZone: 'Asia/Kolkata',
  }).format(d);
}

function formatEditDeadline(iso: string | null | undefined): string {
  if (!iso) return '';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '';
  return new Intl.DateTimeFormat('en-IN', {
    day: 'numeric',
    month: 'short',
    hour: 'numeric',
    minute: '2-digit',
    hour12: true,
    timeZone: 'Asia/Kolkata',
  }).format(d);
}

function splitRoute(routeName: string): [string, string] {
  const parts = routeName.split(/\s+to\s+/i);
  if (parts.length >= 2) {
    return [parts[0].trim(), parts.slice(1).join(' to ').trim()];
  }
  return [routeName, ''];
}

function detectDevice(): DeviceKind {
  if (typeof navigator === 'undefined') return 'pc';
  const ua = navigator.userAgent || '';
  if (/Android/i.test(ua)) return 'android';
  if (/iPhone|iPad|iPod/i.test(ua)) return 'ios';
  return 'pc';
}

function EmojiFace({ stars, animateFly }: { stars: number; animateFly: boolean }) {
  const faceClass = [styles.face, styles[`e${stars}`]].join(' ');
  const flyList = animateFly ? FLY_EMOJIS[stars] : undefined;
  return (
    <span className={faceClass} aria-hidden="true">
      <b>{FACES[stars] ?? FACES[0]}</b>
      {flyList?.map((emoji, i, arr) => (
        <i
          key={`${stars}-${i}`}
          className={styles.fly}
          style={
            {
              fontStyle: 'normal',
              '--x': `${Math.round((i / (arr.length - 1) - 0.5) * 110)}px`,
              '--y': `${-46 - (i % 2) * 18}px`,
              animationDelay: `${0.12 + i * 0.05}s`,
            } as CSSProperties
          }
        >
          {emoji}
        </i>
      ))}
    </span>
  );
}

function TripCard({ trip, animateBus }: { trip: PublicRatingTripInfo; animateBus?: boolean }) {
  const [from, to] = splitRoute(trip.routeName);
  const dateText = formatIndiaDateTime(trip.departureAt);
  return (
    <section className={`${styles.trip} ${animateBus ? styles.go : ''}`}>
      <div className={styles.ends}>
        <span>{from}</span>
        {to ? <span>{to}</span> : null}
      </div>
      <div className={styles.line}>
        <i />
        <i />
        <BusIcon />
      </div>
      {dateText ? <p>{dateText}</p> : null}
      {trip.operatorName ? <p>{trip.operatorName}</p> : null}
    </section>
  );
}

function MiniStars({ stars }: { stars: number }) {
  return (
    <div className={styles.mini} role="img" aria-label={`${stars} out of 5 stars`}>
      {[1, 2, 3, 4, 5].map((i) => (
        <StarIcon key={i} className={i <= stars ? styles.on : undefined} />
      ))}
    </div>
  );
}

function initialViewFrom(state: PublicRatingState | null): ViewMode {
  if (!state) return 'offline';
  switch (state.state) {
    case 'FORM':
      return 'form';
    case 'RATED':
      return 'rated';
    case 'EDIT_EXPIRED':
      return 'edit_expired';
    case 'TRIP_NOT_FINISHED':
      return 'trip_not_finished';
    default:
      return 'expired_or_invalid';
  }
}

export function RateUsClient({ token, initial }: RateUsClientProps) {
  const [data, setData] = useState<PublicRatingState | null>(initial);
  const [view, setView] = useState<ViewMode>(() => initialViewFrom(initial));
  const [stars, setStars] = useState<number>(initial?.rating?.stars ?? 0);
  const [tags, setTags] = useState<PublicRatingTag[]>(initial?.rating?.tags ?? []);
  const [comment, setComment] = useState<string>(initial?.rating?.comment ?? '');
  const [hasExisting, setHasExisting] = useState<boolean>(Boolean(initial?.rating));
  const [flyKey, setFlyKey] = useState<number>(0);
  const [error, setError] = useState<string>('');
  const [submitting, setSubmitting] = useState<boolean>(false);
  const [popupOpen, setPopupOpen] = useState<boolean>(false);
  const [device, setDevice] = useState<DeviceKind>('pc');
  const [mounted, setMounted] = useState<boolean>(false);

  useEffect(() => {
    setMounted(true);
    setDevice(detectDevice());
  }, []);

  useEffect(() => {
    if (!popupOpen) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setPopupOpen(false);
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [popupOpen]);

  const reload = useCallback(async () => {
    setError('');
    const fresh = await getPublicApiClient().publicRating(token);
    if (!fresh) {
      setView('offline');
      return;
    }
    setData(fresh);
    setView(initialViewFrom(fresh));
    if (fresh.rating) {
      setStars(fresh.rating.stars);
      setTags(fresh.rating.tags);
      setComment(fresh.rating.comment ?? '');
      setHasExisting(true);
    }
  }, [token]);

  const toggleTag = (tag: PublicRatingTag) => {
    setTags((prev) => (prev.includes(tag) ? prev.filter((t) => t !== tag) : [...prev, tag]));
  };

  const handleStarSelect = (value: number) => {
    setStars(value);
    setFlyKey((k) => k + 1);
    setError('');
  };

  const handleSubmit = async (e: FormEvent) => {
    e.preventDefault();
    if (!stars) {
      setError('Select a star rating from 1 to 5');
      return;
    }
    if (typeof navigator !== 'undefined' && !navigator.onLine) {
      setView('offline');
      return;
    }
    setSubmitting(true);
    setError('');
    const api = getPublicApiClient();
    const payload = {
      stars,
      tags,
      ...(comment.trim() ? { comment: comment.trim() } : {}),
    };
    const res = hasExisting
      ? await api.updatePublicRating(token, payload)
      : await api.submitPublicRating(token, payload);
    setSubmitting(false);

    if (res.networkError) {
      setView('offline');
      return;
    }
    if (!res.ok || !res.data) {
      setError(res.message || 'Could not save your rating. Please try again.');
      return;
    }
    setData(res.data);
    setHasExisting(true);
    if (res.data.rating) {
      setStars(res.data.rating.stars);
      setTags(res.data.rating.tags);
      setComment(res.data.rating.comment ?? '');
    }
    setView('done');
  };

  const trip = data?.trip;
  const firstName = trip?.firstName || 'Traveller';
  const playUrl = getPlayStoreUrl().trim();
  const appleUrl = getAppStoreUrl().trim();
  const showPlay = device !== 'ios' && Boolean(playUrl);
  const showApple = device !== 'android' && Boolean(appleUrl);

  return (
    <div className={styles.page}>
      {view === 'offline' && (
        <div className={styles.wrap}>
          <div className={styles.done} style={{ paddingTop: '32px' }}>
            <h2>No internet connection</h2>
            <p>We couldn’t reach Abra Travels. Check your connection and try again.</p>
            <button type="button" className={styles.pri} onClick={reload}>
              Try again
            </button>
          </div>
        </div>
      )}

      {view === 'expired_or_invalid' && (
        <div className={styles.wrap}>
          <div className={styles.done} style={{ paddingTop: '40px' }}>
            <h2>This link no longer works</h2>
            <p>
              Rating links work for 30 days after a trip. You can still see your trips in the Abra
              Travels app.
            </p>
            <Link href="/" className={styles.pri}>
              Go to Abra Travels
            </Link>
          </div>
        </div>
      )}

      {view === 'trip_not_finished' && trip && (
        <div className={styles.wrap}>
          <TripCard trip={trip} />
          <div className={styles.done}>
            <h2>Your trip isn’t finished yet</h2>
            <p>
              You can rate this journey once your bus arrives. Please open this link again after
              your trip ends.
            </p>
            <Link href="/" className={styles.pri}>
              Go to Abra Travels
            </Link>
          </div>
        </div>
      )}

      {view === 'form' && trip && (
        <form className={styles.wrap} onSubmit={handleSubmit} noValidate>
          <TripCard trip={trip} />

          <div>
            <h2 className={styles.q} id="rate-question">
              Hi {firstName}, how was your journey?
            </h2>
            <div className={styles.stars} role="radiogroup" aria-labelledby="rate-question">
              {[1, 2, 3, 4, 5].map((i) => (
                <label key={i} className={i <= stars ? styles.on : undefined}>
                  <input
                    type="radio"
                    name="stars"
                    value={i}
                    aria-label={`${i} out of 5 stars`}
                    checked={stars === i}
                    onChange={() => handleStarSelect(i)}
                  />
                  <StarIcon />
                </label>
              ))}
            </div>
            <div className={styles.react}>
              <EmojiFace key={flyKey} stars={stars} animateFly={flyKey > 0} />
              <p
                className={`${styles.word} ${stars ? '' : styles.none}`}
                aria-live="polite"
              >
                {WORDS[stars]}
              </p>
            </div>
          </div>

          <div>
            <h3 className={styles.lab}>What was good or bad?</h3>
            <div className={styles.tags}>
              {TAG_OPTIONS.map((tag) => (
                <button
                  key={tag.id}
                  type="button"
                  aria-pressed={tags.includes(tag.id)}
                  onClick={() => toggleTag(tag.id)}
                >
                  {tag.label}
                </button>
              ))}
            </div>
          </div>

          <div>
            <label className={styles.lab} htmlFor="rate-comment">
              Comment (optional)
            </label>
            <textarea
              id="rate-comment"
              className={styles.textarea}
              maxLength={1000}
              placeholder="Share what went well or what we could improve"
              value={comment}
              onChange={(e) => setComment(e.target.value)}
            />
          </div>

          <div>
            <p className={styles.err} role="alert">
              {error}
            </p>
            <button type="submit" className={styles.pri} disabled={submitting}>
              {submitting ? 'Submitting...' : 'Submit rating'}
            </button>
          </div>
          <p className={styles.hint}>You can change your rating within 24 hours.</p>
        </form>
      )}

      {view === 'done' && trip && (
        <div className={styles.wrap}>
          <TripCard trip={trip} animateBus />
          <div className={styles.done}>
            <EmojiFace stars={stars} animateFly={false} />
            <MiniStars stars={stars} />
            <h2>
              {stars > 3
                ? `Thank you, ${firstName}!`
                : `Thank you for telling us, ${firstName}`}
            </h2>
            <p>
              {stars > 3
                ? 'Your feedback helps us make every journey better. We hope to see you on board again soon.'
                : 'We’re sorry this trip wasn’t better. Our team and the bus operator will read your feedback.'}
            </p>
            {comment.trim() ? <p className={styles.quote}>{comment.trim()}</p> : null}
            {data?.rating?.canEdit !== false && (
              <button
                type="button"
                className={styles.sec}
                onClick={() => {
                  setError('');
                  setView('form');
                }}
              >
                Change my rating
              </button>
            )}
            {(showPlay || showApple) && (
              <button type="button" className={styles.lnk} onClick={() => setPopupOpen(true)}>
                Review our app
              </button>
            )}
          </div>
        </div>
      )}

      {view === 'rated' && trip && data?.rating && (
        <div className={styles.wrap}>
          <TripCard trip={trip} />
          <div className={styles.done}>
            <MiniStars stars={data.rating.stars} />
            <h2>You’ve already rated this trip</h2>
            <p>
              You gave {data.rating.stars} out of 5. You can still change it until{' '}
              {formatEditDeadline(data.rating.editableUntil)}.
            </p>
            {data.rating.comment ? <p className={styles.quote}>{data.rating.comment}</p> : null}
            <button
              type="button"
              className={styles.sec}
              onClick={() => {
                setError('');
                setView('form');
              }}
            >
              Change my rating
            </button>
            {(showPlay || showApple) && (
              <button type="button" className={styles.lnk} onClick={() => setPopupOpen(true)}>
                Review our app
              </button>
            )}
          </div>
        </div>
      )}

      {view === 'edit_expired' && trip && data?.rating && (
        <div className={styles.wrap}>
          <TripCard trip={trip} />
          <div className={styles.done}>
            <MiniStars stars={data.rating.stars} />
            <h2>You’ve already rated this trip</h2>
            <p>
              You gave {data.rating.stars} out of 5. The 24-hour window to change this rating has
              ended.
            </p>
            {data.rating.comment ? <p className={styles.quote}>{data.rating.comment}</p> : null}
            {(showPlay || showApple) && (
              <button type="button" className={styles.lnk} onClick={() => setPopupOpen(true)}>
                Review our app
              </button>
            )}
          </div>
        </div>
      )}

      {mounted &&
        popupOpen &&
        (showPlay || showApple) &&
        createPortal(
          <div
            className={styles.veil}
            onClick={(e) => {
              if (e.target === e.currentTarget) setPopupOpen(false);
            }}
          >
            <div className={styles.pop} role="dialog" aria-modal="true" aria-labelledby="store-pop-title">
              <div className={styles.sky}>
                <div className={styles.big}>
                  {[1, 2, 3, 4, 5].map((i) => (
                    <StarIcon key={i} className={i <= stars ? styles.on : undefined} />
                  ))}
                </div>
              </div>
              <h2 id="store-pop-title">Review our app</h2>
              <p>Tell other travellers what you think of the Abra Travels app.</p>
              {showPlay && (
                <a
                  className={styles.store}
                  href={playUrl}
                  target="_blank"
                  rel="noopener noreferrer"
                  onClick={() => setPopupOpen(false)}
                >
                  <PlayIcon />
                  <span>
                    <small>Review us on</small>
                    <b>Google Play</b>
                  </span>
                </a>
              )}
              {showApple && (
                <a
                  className={styles.store}
                  href={appleUrl}
                  target="_blank"
                  rel="noopener noreferrer"
                  onClick={() => setPopupOpen(false)}
                >
                  <AppleIcon />
                  <span>
                    <small>Review us on</small>
                    <b>App Store</b>
                  </span>
                </a>
              )}
              <button type="button" className={styles.sec} onClick={() => setPopupOpen(false)}>
                Maybe later
              </button>
            </div>
          </div>,
          document.body,
        )}
    </div>
  );
}
