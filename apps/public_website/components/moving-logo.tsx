import type { CSSProperties } from 'react';

/** How far each of the logo's eight arrows drifts, as in the apps. */
const DRIFT = [
  ['7.0%', '2.1%'],
  ['4.9%', '-4.9%'],
  ['1.1%', '7.0%'],
  ['4.9%', '-4.9%'],
  ['-4.9%', '4.9%'],
  ['-4.9%', '4.9%'],
  ['-1.1%', '-7.0%'],
  ['-7.0%', '-2.1%'],
];

/** The Abra Travels logo with drifting arrows. Decorative: the name is written next to it. */
export function MovingLogo() {
  return (
    <i className="mlogo" aria-hidden="true">
      {DRIFT.map(([x, y], index) => (
        <i
          key={index}
          style={
            {
              '--x': x,
              '--y': y,
              backgroundImage: `url(/logo/arrow${index}.png)`,
              animationDelay: `${(index * 0.18).toFixed(2)}s`,
            } as CSSProperties
          }
        />
      ))}
    </i>
  );
}
