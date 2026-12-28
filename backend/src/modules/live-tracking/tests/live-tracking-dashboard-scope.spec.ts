import { Types } from 'mongoose';
import { LiveTrackingCoreService } from '../live_tracking_core.service';

describe('LiveTrackingCoreService getAdminTrackingTrips dashboard filters', () => {
  it('passes operatorId, routeId, and busType from tripScope to active trips query', async () => {
    const opId = new Types.ObjectId();
    const routeId = new Types.ObjectId();
    const tripQueries: Array<Record<string, unknown>> = [];

    const tripsModel = {
      find: jest.fn((q: Record<string, unknown>) => {
        tripQueries.push(q);
        return {
          sort: jest.fn().mockReturnThis(),
          lean: jest.fn().mockReturnThis(),
          exec: jest.fn().mockResolvedValue([]),
        };
      }),
    };

    const service = new LiveTrackingCoreService(
      {} as never,
      {} as never,
      tripsModel as never,
      {} as never,
      {} as never,
      {} as never,
    );

    const res = await service.getAdminTrackingTrips({
      operatorId: opId.toHexString(),
      routeId: routeId.toHexString(),
      busType: 'AC_SLEEPER',
    });

    expect(res).toEqual([]);
    expect(tripQueries[0]).toMatchObject({
      operatorId: opId,
      routeId,
      $or: [{ 'bus.busTypeKey': 'AC_SLEEPER' }, { 'bus.busTypeName': 'AC_SLEEPER' }],
    });
  });
});
