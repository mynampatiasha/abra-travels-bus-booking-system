import { Types } from 'mongoose';
import { type AuthenticatedUserActor } from '../../../common/request-context/request-actor';
import { CreateLocationDto, UpdateLocationDto } from '../dto/location.dto';
import {
  PlaceRequestsAdminService,
  placeRequestViewOf,
  type StoredPlaceRequest,
} from '../places_admin_manage.service';
import { CreatePlaceRequestDto } from '../places_client_manage';
import { type StoredLocation } from '../repositories/location.repository';
import { LocationsService } from '../services/locations.service';

/**
 * The landmark of a place: saved on create, changed and cleared on edit, and returned by the
 * `catalogue/locations` list and detail that both the admin and the operator portal read.
 * No database: the repositories are stand-ins.
 */

const cityId = new Types.ObjectId();
const placeId = new Types.ObjectId();
const client = { ipAddress: '127.0.0.1', userAgent: 'jest' } as never;

const admin = {
  actorType: 'USER',
  userId: new Types.ObjectId().toHexString(),
  userType: 'PLATFORM_STAFF',
  dataScope: { type: 'ALL' },
} as unknown as AuthenticatedUserActor;

function stored(extra: Partial<StoredLocation> = {}): StoredLocation {
  return {
    _id: placeId,
    cityId,
    name: 'ITI Gate',
    address: 'Iti Gate',
    usedFor: 'BOTH',
    source: 'ADMIN',
    isActive: true,
    ...extra,
  } as StoredLocation;
}

function setup(existing: StoredLocation = stored()) {
  const locations = {
    insertOne: jest.fn(async (doc: object) => ({ _id: placeId, ...doc })),
    getById: jest.fn(async () => existing),
    findOneAndUpdate: jest.fn(),
    findVisible: jest.fn(async () => ({ items: [existing], total: 1 })),
    findVisibleById: jest.fn(async () => existing),
    tripCounts: jest.fn(async () => new Map<string, number>()),
  };
  const cities = { findById: jest.fn(async () => ({ _id: cityId, isActive: true })) };
  const operators = { getById: jest.fn() };
  const changes = {
    run: jest.fn(async (change: { apply: (session: unknown) => Promise<unknown> }) =>
      change.apply(undefined),
    ),
  };
  const service = new LocationsService(
    locations as never,
    cities as never,
    operators as never,
    changes as never,
  );
  return { service, locations };
}

describe('Place landmark', () => {
  it('keeps the landmark in the create and edit bodies, and lets edit clear it', () => {
    expect(
      CreateLocationDto.zodSchema.parse({
        cityId: cityId.toHexString(),
        name: 'ITI Gate',
        address: 'Iti Gate',
        landmark: 'Opposite GAIL Gas Station',
      }).landmark,
    ).toBe('Opposite GAIL Gas Station');
    expect(UpdateLocationDto.zodSchema.parse({ landmark: 'Near the flyover' }).landmark).toBe(
      'Near the flyover',
    );
    expect(UpdateLocationDto.zodSchema.parse({ landmark: null }).landmark).toBeNull();
  });

  it('saves the landmark when a place is created', async () => {
    const { service, locations } = setup();
    const view = await service.create(
      admin,
      {
        cityId: cityId.toHexString(),
        name: 'ITI Gate',
        address: 'Iti Gate',
        landmark: 'Opposite GAIL Gas Station',
      },
      client,
    );
    expect(locations.insertOne.mock.calls[0]?.[0]).toMatchObject({
      landmark: 'Opposite GAIL Gas Station',
    });
    expect(view.landmark).toBe('Opposite GAIL Gas Station');
  });

  it('changes the landmark when a place is edited', async () => {
    const { service, locations } = setup();
    locations.findOneAndUpdate.mockResolvedValue(stored({ landmark: 'Near the flyover' }));
    const view = await service.update(admin, placeId.toHexString(), { landmark: 'Near the flyover' }, client);
    expect(locations.findOneAndUpdate.mock.calls[0]?.[1]).toEqual({
      $set: { landmark: 'Near the flyover' },
    });
    expect(view.landmark).toBe('Near the flyover');
  });

  it('clears the landmark when the edit sends null', async () => {
    const { service, locations } = setup(stored({ landmark: 'Old landmark' }));
    locations.findOneAndUpdate.mockResolvedValue(stored());
    const view = await service.update(admin, placeId.toHexString(), { landmark: null }, client);
    expect(locations.findOneAndUpdate.mock.calls[0]?.[1]).toEqual({ $unset: { landmark: '' } });
    expect(view.landmark).toBeNull();
  });

  it('returns the landmark in the list and detail the operator portal reads', async () => {
    const { service } = setup(stored({ landmark: 'Opposite GAIL Gas Station' }));
    const page = await service.list({ page: 1, pageSize: 20 } as never);
    expect(JSON.parse(JSON.stringify(page))).toMatchObject({
      items: [{ name: 'ITI Gate', landmark: 'Opposite GAIL Gas Station' }],
    });
    expect((await service.get(placeId.toHexString())).landmark).toBe('Opposite GAIL Gas Station');
  });

  it('carries the landmark of an operator request', () => {
    expect(
      CreatePlaceRequestDto.zodSchema.parse({
        cityId: cityId.toHexString(),
        name: 'Hosur Bus Stand Gate 2',
        address: 'Hosur Bus Stand',
        landmark: 'Gate 2',
      }).landmark,
    ).toBe('Gate 2');
    const view = placeRequestViewOf({
      _id: new Types.ObjectId(),
      operatorId: new Types.ObjectId(),
      operatorName: 'Tester',
      cityId,
      cityName: 'Hosur',
      name: 'Hosur Bus Stand Gate 2',
      address: 'Hosur Bus Stand',
      landmark: 'Gate 2',
      status: 'PENDING',
      requestedBy: new Types.ObjectId(),
    } as StoredPlaceRequest);
    expect(view.landmark).toBe('Gate 2');
  });

  it('puts the landmark of an approved request on the new place', async () => {
    const request = {
      _id: new Types.ObjectId(),
      operatorId: new Types.ObjectId(),
      operatorName: 'Tester',
      cityId,
      cityName: 'Hosur',
      name: 'Hosur Bus Stand Gate 2',
      address: 'Hosur Bus Stand',
      landmark: 'Gate 2',
      status: 'PENDING',
      requestedBy: new Types.ObjectId(),
    } as StoredPlaceRequest;
    const chain = (value: unknown) => {
      const q = { session: () => q, lean: () => q, exec: async () => value };
      return q;
    };
    const createPlace = jest.fn(async (docs: object[]) => [{ _id: placeId, ...docs[0] }]);
    const connection = {
      model: (name: string) =>
        name === 'City'
          ? { findById: () => chain({ _id: cityId, name: 'Hosur', isActive: true }) }
          : { findOne: () => chain(null), create: createPlace },
    };
    const requests = {
      findById: () => chain(request),
      findOneAndUpdate: () => chain({ ...request, status: 'APPROVED', placeId }),
    };
    const changes = {
      run: jest.fn(async (change: { apply: (session: unknown) => Promise<unknown> }) =>
        change.apply(undefined),
      ),
    };
    const service = new PlaceRequestsAdminService(
      requests as never,
      connection as never,
      changes as never,
      { record: jest.fn() } as never,
    );
    const staff = { ...admin, userType: 'STAFF' } as unknown as AuthenticatedUserActor;
    await service.approve(staff, request._id.toHexString(), client);
    expect(createPlace.mock.calls[0]?.[0]?.[0]).toMatchObject({
      name: 'Hosur Bus Stand Gate 2',
      landmark: 'Gate 2',
    });
  });
});
