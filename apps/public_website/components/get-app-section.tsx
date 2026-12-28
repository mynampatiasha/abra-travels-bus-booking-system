import { getAppStoreUrl, getPlayStoreUrl } from '../lib/app-store-links';
import type { getDictionary } from '../lib/i18n';
import { Icon } from './icon';
import { MovingLogo } from './moving-logo';
import styles from './get-app-section.module.css';

type Dictionary = ReturnType<typeof getDictionary>;

function PlayStoreIcon() {
  return (
    <svg viewBox="0 0 24 24" aria-hidden="true">
      <path fill="#36BDF5" d="M4 2.8v18.4L13 12z" />
      <path fill="#4CD07D" d="M4 2.8 13 12l3-3z" />
      <path fill="#FF6B5E" d="M4 21.2 13 12l3 3z" />
      <path fill="#FFC83D" d="m16 9 4.6 3L16 15l-3-3z" />
    </svg>
  );
}

function AppStoreIcon() {
  return (
    <svg viewBox="0 0 24 24" aria-hidden="true">
      <defs>
        <linearGradient id="app-store-blue" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#1AC8FC" />
          <stop offset="1" stopColor="#1D70F2" />
        </linearGradient>
      </defs>
      <rect width="24" height="24" rx="5.5" fill="url(#app-store-blue)" />
      <path
        d="M13.2 5.6 7.6 15.2M10.8 5.6l6.1 10.6M5.2 15.2h8.4M16.4 15.2h2.4M6.6 17.6l-.5.9"
        fill="none"
        stroke="#fff"
        strokeWidth="1.9"
        strokeLinecap="round"
      />
    </svg>
  );
}

/** A small drawing of the app. It says nothing the text does not, so readers skip it. */
function PhonePicture() {
  return (
    <div className={styles.picture} aria-hidden="true">
      <span className={styles.glow} />
      <div className={styles.phone}>
        <div className={styles.phoneTop}>
          <MovingLogo />
          <span />
        </div>
        <div className={styles.map}>
          <svg viewBox="0 0 160 118" preserveAspectRatio="none">
            <path className={styles.road} d="M18 100C40 40 78 104 98 58S128 24 144 18" />
            <path className={styles.done} d="M18 100C40 40 78 104 98 58S128 24 144 18" />
          </svg>
          <span className={`${styles.stop} ${styles.from}`} />
          <span className={`${styles.stop} ${styles.to}`}>
            <Icon name="pin" size={14} />
          </span>
          <span className={styles.bus}>
            <Icon name="bus" size={18} />
          </span>
        </div>
        <div className={styles.ticket}>
          <span className={styles.ticketIcon}>
            <Icon name="ticket" size={16} />
          </span>
          <span className={styles.lines}>
            <i />
            <i />
          </span>
          <span className={styles.tick}>
            <Icon name="check" size={12} />
          </span>
        </div>
        <div className={styles.button} />
      </div>
    </div>
  );
}

export function GetAppSection({ dict }: { dict: Dictionary }) {
  // A store left without an address shows "Coming soon" and opens nothing
  const stores = [
    { name: 'Google Play', device: 'Android', url: getPlayStoreUrl(), icon: <PlayStoreIcon /> },
    { name: 'App Store', device: 'iPhone', url: getAppStoreUrl(), icon: <AppStoreIcon /> },
  ];
  const benefits = [
    { icon: 'nav', text: dict.why.liveTracking, tone: styles.blue },
    { icon: 'shield', text: dict.why.verifiedOperators, tone: styles.green },
    { icon: 'refresh', text: dict.why.easyRefunds, tone: styles.orange },
  ];

  return (
    <section id="get-app" className={styles.section}>
      <div className="w">
        <div className={styles.panel}>
          <div className={styles.text}>
            <h2>{dict.app.title}</h2>
            <p>{dict.app.subtitle}</p>
            <ul className={styles.benefits}>
              {benefits.map((benefit) => (
                <li key={benefit.icon}>
                  <span className={benefit.tone}>
                    <Icon name={benefit.icon} size={16} />
                  </span>
                  {benefit.text}
                </li>
              ))}
            </ul>
            <div className={styles.stores}>
              {stores.map((store) =>
                store.url ? (
                  <a key={store.name} className={styles.store} href={store.url} target="_blank" rel="noopener noreferrer">
                    {store.icon}
                    <span>
                      <small>{store.device}</small>
                      <b>{store.name}</b>
                    </span>
                  </a>
                ) : (
                  <span key={store.name} className={styles.store} aria-disabled="true">
                    {store.icon}
                    <span>
                      <small>{dict.app.comingSoon}</small>
                      <b>{store.name}</b>
                    </span>
                  </span>
                ),
              )}
            </div>
          </div>
          <PhonePicture />
        </div>
      </div>
    </section>
  );
}
