'use client';

import { textFor } from '../lib/text';
import { Children, useEffect, useRef, useState, type ReactNode } from 'react';

/** One banner at a time: it moves on by itself, and by the arrows, dots or a swipe. */
export function BannerSlider({ children, locale = 'en' }: { children: ReactNode; locale?: string }) {
  const tx = textFor(locale);
  const slides = Children.toArray(children);
  const count = slides.length;
  const [index, setIndex] = useState(0);
  const touchX = useRef<number | null>(null);
  const current = index % count;
  const go = (to: number) => setIndex((to + count) % count);

  useEffect(() => {
    if (count < 2) return;
    const timer = setTimeout(() => setIndex((i) => (i + 1) % count), 4000);
    return () => clearTimeout(timer);
  }, [index, count]);

  return (
    <div
      className="slider"
      role="region"
      aria-roledescription="carousel"
      aria-label={tx('Banners')}
      onTouchStart={(e) => {
        touchX.current = e.touches[0]?.clientX ?? null;
      }}
      onTouchEnd={(e) => {
        const end = e.changedTouches[0]?.clientX;
        if (touchX.current !== null && end !== undefined && Math.abs(end - touchX.current) > 40) {
          go(current + (end < touchX.current ? 1 : -1));
        }
        touchX.current = null;
      }}
    >
      <div className="slider-window">
        <div className="slider-track" style={{ transform: `translateX(-${current * 100}%)` }}>
          {slides.map((slide, i) => (
            <div key={i} className="slide" inert={i !== current}>
              {slide}
            </div>
          ))}
        </div>
      </div>
      {count > 1 && (
        <div className="slider-controls">
          <button type="button" aria-label={tx('Previous banner')} onClick={() => go(current - 1)}>
            ‹
          </button>
          {slides.map((_, i) => (
            <button
              key={i}
              type="button"
              className={i === current ? 'dot on' : 'dot'}
              aria-label={`Banner ${i + 1}`}
              aria-current={i === current}
              onClick={() => go(i)}
            />
          ))}
          <button type="button" aria-label={tx('Next banner')} onClick={() => go(current + 1)}>
            ›
          </button>
        </div>
      )}
    </div>
  );
}
