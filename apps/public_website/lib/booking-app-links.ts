export function getBookingAppBaseUrl(): string {
  return process.env.NEXT_PUBLIC_BOOKING_APP_URL || '';
}

/** False until the booking app's address is configured: its buttons are then left out. */
export function hasBookingApp(): boolean {
  return getBookingAppBaseUrl() !== '';
}

export function buildSearchHandoverUrl(from: string, to: string, date: string): string {
  const base = getBookingAppBaseUrl();
  const params = new URLSearchParams({
    from: from.toLowerCase().trim(),
    to: to.toLowerCase().trim(),
    date: date.trim(),
  });
  return `${base}/search?${params.toString()}`;
}

export function buildTripBookingUrl(tripId: string): string {
  const base = getBookingAppBaseUrl();
  return `${base}#trip=${encodeURIComponent(tripId)}`;
}
