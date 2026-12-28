import { createHash } from 'node:crypto';
import { Types } from 'mongoose';
import { RatingsService } from '../ratings.service';

describe('RatingsService public links', () => {
  const customerId = new Types.ObjectId();
  const operatorId = new Types.ObjectId();
  const tripId = new Types.ObjectId();
  const bookingId = new Types.ObjectId();

  function buildService(options: {
    bookingStatus?: string;
    departureAt?: Date;
    arrivalAt?: Date;
    tripStatus?: string;
    existingRatings?: any[];
    existingLinks?: any[];
  } = {}) {
    const storedRatings: any[] = [...(options.existingRatings ?? [])];
    const storedLinks: any[] = [...(options.existingLinks ?? [])];
    const execOf = (v: unknown) => ({ lean: () => ({ exec: () => Promise.resolve(v) }) });
    const now = new Date('2026-12-26T10:00:00.000Z');
    const booking = {
      _id: bookingId,
      customerId,
      operatorId,
      tripId,
      pnr: 'ABR998877',
      status: options.bookingStatus ?? 'COMPLETED',
      departureAt: options.departureAt ?? new Date(now.getTime() - 86_400_000),
      passengers: [{ name: 'Asha Rao' }],
      contact: { mobile: '+919876543210' },
    };
    const trip = {
      _id: tripId,
      operatorId,
      route: 'Hyderabad to Bengaluru',
      status: options.tripStatus ?? 'ARRIVED',
      departureAt: options.departureAt ?? new Date(now.getTime() - 86_400_000),
      arrivalAt: options.arrivalAt ?? new Date(now.getTime() - 3_600_000),
    };
    const connection = {
      collection: jest.fn(() => ({
        find: () => ({ toArray: () => Promise.resolve([{ _id: operatorId, displayName: 'Abra Travels' }]) }),
        findOne: () => Promise.resolve({ _id: operatorId, displayName: 'Abra Travels' }),
      })),
    };
    const ratingsModel = {
      findOne: jest.fn((q: Record<string, unknown>) =>
        execOf(
          storedRatings.find((r) => {
            if (q.bookingId && !r.bookingId.equals(q.bookingId)) return false;
            return true;
          }) ?? null,
        ),
      ),
      create: jest.fn(async (doc: Record<string, unknown>) => {
        const created = { _id: new Types.ObjectId(), createdAt: now, updatedAt: now, ...doc };
        storedRatings.push(created);
        return { toObject: () => created };
      }),
      findByIdAndUpdate: jest.fn((id: Types.ObjectId, update: { $set: Record<string, unknown> }) => {
        const found = storedRatings.find((r) => r._id.equals(id));
        if (found) Object.assign(found, update.$set);
        return execOf(found ?? null);
      }),
    };
    const ratingLinksModel = {
      findOne: jest.fn((q: { tokenHash: string }) =>
        execOf(storedLinks.find((l) => l.tokenHash === q.tokenHash) ?? null),
      ),
      findOneAndUpdate: jest.fn(
        (q: { bookingId: Types.ObjectId }, update: { $set: { tokenHash: string; expiresAt: Date } }) => ({
          exec: async () => {
            let link = storedLinks.find((l) => l.bookingId.equals(q.bookingId));
            if (!link) {
              link = { _id: new Types.ObjectId(), bookingId: q.bookingId, ...update.$set };
              storedLinks.push(link);
            } else {
              Object.assign(link, update.$set);
            }
            return link;
          },
        }),
      ),
    };
    const bookingsModel = {
      findById: jest.fn((id: Types.ObjectId) => execOf(id.equals(bookingId) ? booking : null)),
      findOne: jest.fn(() => execOf(null)),
    };
    const tripsModel = { findById: jest.fn(() => execOf(trip)) };
    const changes = { run: jest.fn() };
    const rateLimiter = {
      key: (...parts: string[]) => parts.join(':'),
      hit: jest.fn(async () => ({ allowed: true, count: 1, retryAfterSeconds: 0 })),
    };

    const service = new RatingsService(
      connection as never,
      ratingsModel as never,
      bookingsModel as never,
      tripsModel as never,
      changes as never,
      ratingLinksModel as never,
      rateLimiter as never,
    );
    return { service, storedRatings, storedLinks, now, rateLimiter };
  }

  it('issues a random token, stores only its SHA-256 hash, and expires 30 days after the trip', async () => {
    const { service, storedLinks, now } = buildService();
    const token = await service.issuePublicLink(bookingId.toHexString(), now);
    expect(token).toBeTruthy();
    expect(token!.length).toBeGreaterThanOrEqual(24);
    expect(storedLinks).toHaveLength(1);
    expect(storedLinks[0].tokenHash).toBe(createHash('sha256').update(token!).digest('hex'));
    expect(storedLinks[0].tokenHash).not.toBe(token);
    const days = Math.round((storedLinks[0].expiresAt.getTime() - now.getTime()) / 86_400_000);
    expect(days).toBe(30);
  });

  it('returns FORM with only firstName, route, date and operator (never PNR, phone or bookingId)', async () => {
    const { service, now } = buildService();
    const token = (await service.issuePublicLink(bookingId.toHexString(), now))!;
    const state = await service.getPublicByToken(token, '127.0.0.1', now);
    expect(state.state).toBe('FORM');
    expect(state.trip).toEqual({
      firstName: 'Asha',
      routeName: 'Hyderabad to Bengaluru',
      departureAt: expect.any(String),
      operatorName: 'Abra Travels',
    });
    const serialized = JSON.stringify(state);
    expect(serialized).not.toContain('ABR998877');
    expect(serialized).not.toContain('9876543210');
    expect(serialized).not.toContain(bookingId.toHexString());
  });

  it('returns EXPIRED_OR_INVALID for wrong or expired links', async () => {
    const { service, now } = buildService();
    const token = (await service.issuePublicLink(bookingId.toHexString(), now))!;
    expect(await service.getPublicByToken('wrong-token-1234567890', '127.0.0.1', now)).toEqual({
      state: 'EXPIRED_OR_INVALID',
    });
    const day31 = new Date(now.getTime() + 31 * 86_400_000);
    expect(await service.getPublicByToken(token, '127.0.0.1', day31)).toEqual({
      state: 'EXPIRED_OR_INVALID',
    });
  });

  it('blocks rating when trip is not finished', async () => {
    const future = new Date('2026-12-28T10:00:00.000Z');
    const { service, now } = buildService({
      bookingStatus: 'CONFIRMED',
      tripStatus: 'SCHEDULED',
      departureAt: future,
      arrivalAt: future,
    });
    const token = (await service.issuePublicLink(bookingId.toHexString(), now))!;
    const view = await service.getPublicByToken(token, '127.0.0.1', now);
    expect(view.state).toBe('TRIP_NOT_FINISHED');
    await expect(
      service.submitByToken(token, { stars: 5, tags: ['CLEANLINESS'] }, '127.0.0.1', now),
    ).rejects.toThrow('once the journey is completed');
  });

  it('prevents double submit and enforces 24-hour edit window', async () => {
    const { service, storedRatings, now } = buildService();
    const token = (await service.issuePublicLink(bookingId.toHexString(), now))!;

    const submitted = await service.submitByToken(
      token,
      { stars: 5, tags: ['CLEANLINESS', 'PUNCTUALITY'], comment: 'Great ride' },
      '127.0.0.1',
      now,
    );
    expect(submitted.state).toBe('RATED');
    expect(submitted.rating?.stars).toBe(5);
    expect(storedRatings).toHaveLength(1);

    await expect(
      service.submitByToken(token, { stars: 4, tags: [] }, '127.0.0.1', now),
    ).rejects.toThrow('already rated');

    const within24h = new Date(now.getTime() + 12 * 3_600_000);
    const edited = await service.updateByToken(
      token,
      { stars: 4, tags: ['OVERALL_EXPERIENCE'], comment: 'Updated' },
      '127.0.0.1',
      within24h,
    );
    expect(edited.state).toBe('RATED');
    expect(edited.rating?.stars).toBe(4);
    expect(edited.rating?.comment).toBe('Updated');

    const after24h = new Date(now.getTime() + 25 * 3_600_000);
    const expiredView = await service.getPublicByToken(token, '127.0.0.1', after24h);
    expect(expiredView.state).toBe('EDIT_EXPIRED');
    expect(expiredView.rating?.canEdit).toBe(false);

    await expect(
      service.updateByToken(token, { stars: 3, tags: [] }, '127.0.0.1', after24h),
    ).rejects.toThrow('edit window for this rating has closed');
  });
});
