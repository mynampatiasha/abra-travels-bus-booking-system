import { Types } from 'mongoose';
import { ApiException } from '../../../common/errors/api-exception';
import { SosCoreService } from '../sos_core.service';

describe('SosCoreService', () => {
  let service: SosCoreService;
  let mockSosAlertsModel: any;
  let mockContactsModel: any;
  let mockTripsModel: any;
  let mockBookingsModel: any;
  let mockAuditedChanges: any;
  let mockProofFiles: any;
  let mockLivePublisher: any;
  let mockEventRouter: any;

  const actor: any = {
    userId: new Types.ObjectId().toHexString(),
    role: 'STAFF',
    phone: '9876543210',
    name: 'Safety Agent',
  };
  const requestInfo: any = { ip: '127.0.0.1', userAgent: 'test-agent' };

  beforeEach(() => {
    mockSosAlertsModel = {
      countDocuments: jest.fn(),
      create: jest.fn(),
      findById: jest.fn(),
      find: jest.fn(),
      findOneAndUpdate: jest.fn(),
    };
    mockContactsModel = {
      countDocuments: jest.fn(),
      create: jest.fn(),
      find: jest.fn(),
      findOne: jest.fn().mockReturnValue({
        lean: jest.fn().mockReturnValue({
          exec: jest.fn().mockResolvedValue(null),
        }),
      }),
      findByIdAndDelete: jest.fn(),
    };
    mockTripsModel = {
      findById: jest.fn(),
    };
    mockBookingsModel = {
      findById: jest.fn(),
    };
    mockAuditedChanges = {
      run: jest.fn().mockImplementation(async (change) => change.apply({} as any)),
      recordAudit: jest.fn().mockResolvedValue(undefined),
    };
    mockProofFiles = {
      attach: jest.fn().mockResolvedValue(undefined),
    };
    mockLivePublisher = {
      toStaff: jest.fn(),
      toOperator: jest.fn(),
      toTopic: jest.fn(),
    };
    mockEventRouter = {
      handle: jest.fn().mockResolvedValue(undefined),
    };

    service = new SosCoreService(
      mockSosAlertsModel,
      mockContactsModel,
      mockTripsModel,
      mockBookingsModel,
      mockAuditedChanges,
      mockProofFiles,
      mockLivePublisher,
      mockEventRouter,
    );
  });

  describe('getOpenSosCount (C15)', () => {
    it('returns count of active SOS alerts', async () => {
      mockSosAlertsModel.countDocuments.mockResolvedValue(3);
      const count = await service.getOpenSosCount();
      expect(count).toBe(3);
      expect(mockSosAlertsModel.countDocuments).toHaveBeenCalledWith({
        status: { $in: ['TRIGGERED', 'ACKNOWLEDGED', 'ESCALATED'] },
      });
    });
  });

  describe('raiseCustomerSos', () => {
    it('creates SOS alert in TRIGGERED status and notifies staff', async () => {
      const createdAlert: any = {
        _id: new Types.ObjectId(),
        alertNumber: 'SOS-2026-1001',
        status: 'TRIGGERED',
        source: 'CUSTOMER',
      };
      mockSosAlertsModel.create.mockResolvedValue(createdAlert);

      const alert = await service.raiseCustomerSos(
        { userId: new Types.ObjectId().toHexString() } as any,
        { reason: 'Feeling unsafe', latitude: 17.385, longitude: 78.486 },
      );

      expect(alert.status).toBe('TRIGGERED');
      expect(mockSosAlertsModel.create).toHaveBeenCalled();
      expect(mockLivePublisher.toStaff).toHaveBeenCalledWith('sos.triggered', expect.anything());
    });
  });

  describe('raiseCustomerSos: what the app may tell the customer', () => {
    const raise = () =>
      service.raiseCustomerSos({ userId: new Types.ObjectId().toHexString() } as any, { reason: 'Feeling unsafe' });
    const savedContacts = (contacts: unknown[]) =>
      mockContactsModel.find.mockReturnValue({ lean: () => ({ exec: () => Promise.resolve(contacts) }) });

    beforeEach(() => {
      mockSosAlertsModel.create.mockResolvedValue({ _id: new Types.ObjectId(), status: 'TRIGGERED' });
    });

    it('reports zero when no emergency contact is saved', async () => {
      savedContacts([]);
      await expect(raise()).resolves.toMatchObject({ emergencyContactCount: 0 });
    });

    it('reports how many saved contacts a message was asked for', async () => {
      savedContacts([
        { name: 'Mother', phone: '9876500001' },
        { name: 'Friend', phone: '9876500002' },
      ]);
      await expect(raise()).resolves.toMatchObject({ emergencyContactCount: 2 });
      expect(mockEventRouter.handle).toHaveBeenCalledTimes(2);
    });
  });

  describe('acknowledgeSos', () => {
    it('acknowledges an alert and records audit log', async () => {
      const alertId = new Types.ObjectId();
      const mockAlert: any = {
        _id: alertId,
        alertNumber: 'SOS-2026-1002',
        status: 'TRIGGERED',
        operatorId: new Types.ObjectId(),
      };
      mockSosAlertsModel.findById.mockReturnValue({
        lean: jest.fn().mockReturnValue({
          exec: jest.fn().mockResolvedValue(mockAlert),
        }),
        exec: jest.fn().mockResolvedValue(mockAlert),
      });
      const updatedAlert = {
        ...mockAlert,
        status: 'ACKNOWLEDGED',
        acknowledgedBy: new Types.ObjectId(actor.userId),
      };
      mockSosAlertsModel.findOneAndUpdate.mockReturnValue({
        exec: jest.fn().mockResolvedValue(updatedAlert),
      });

      const res = await service.acknowledgeSos(alertId.toHexString(), actor, requestInfo);

      expect(res.status).toBe('ACKNOWLEDGED');
      expect(mockSosAlertsModel.findOneAndUpdate).toHaveBeenCalledWith(
        { _id: alertId, status: 'TRIGGERED' },
        expect.anything(),
        expect.anything(),
      );
      expect(mockAuditedChanges.run).toHaveBeenCalledWith(
        expect.objectContaining({
          action: 'safety.sos.acknowledged',
        }),
      );
    });

    it('throws INVALID_STATE when acknowledging an already closed or missing alert', async () => {
      const alertId = new Types.ObjectId();
      const mockAlert: any = {
        _id: alertId,
        alertNumber: 'SOS-2026-1002',
        status: 'RESOLVED',
        operatorId: new Types.ObjectId(),
      };
      mockSosAlertsModel.findById.mockReturnValue({
        lean: jest.fn().mockReturnValue({
          exec: jest.fn().mockResolvedValue(mockAlert),
        }),
        exec: jest.fn().mockResolvedValue(mockAlert),
      });
      mockSosAlertsModel.findOneAndUpdate.mockReturnValue({
        exec: jest.fn().mockResolvedValue(null),
      });

      await expect(
        service.acknowledgeSos(alertId.toHexString(), actor, requestInfo),
      ).rejects.toThrow('This SOS alert was already closed or not found.');
    });
  });

  describe('acknowledging an escalated alert nobody had seen', () => {
    it('records who saw it and keeps it escalated', async () => {
      const alertId = new Types.ObjectId();
      const alert: any = { _id: alertId, status: 'ESCALATED', operatorId: new Types.ObjectId() };
      mockSosAlertsModel.findById.mockReturnValue({
        lean: jest.fn().mockReturnValue({ exec: jest.fn().mockResolvedValue(alert) }),
        exec: jest.fn().mockResolvedValue(alert),
      });
      mockSosAlertsModel.findOneAndUpdate.mockReturnValue({
        exec: jest.fn().mockResolvedValue({ ...alert }),
      });

      await service.acknowledgeSos(alertId.toHexString(), actor, requestInfo);

      expect(mockSosAlertsModel.findOneAndUpdate).toHaveBeenCalledWith(
        { _id: alertId, status: 'ESCALATED', acknowledgedAt: { $exists: false } },
        { $set: expect.objectContaining({ status: 'ESCALATED', acknowledgedAt: expect.any(Date) }) },
        expect.anything(),
      );
    });
  });

  describe('resolveSos', () => {
    it('resolves alert with reason and attaches proofs', async () => {
      const alertId = new Types.ObjectId();
      const mockAlert: any = {
        _id: alertId,
        alertNumber: 'SOS-2026-1003',
        status: 'ACKNOWLEDGED',
        operatorId: new Types.ObjectId(),
      };
      mockSosAlertsModel.findById.mockReturnValue({
        lean: jest.fn().mockReturnValue({
          exec: jest.fn().mockResolvedValue(mockAlert),
        }),
        exec: jest.fn().mockResolvedValue(mockAlert),
      });
      const resolvedAlert = {
        ...mockAlert,
        status: 'RESOLVED',
        resolutionReason: 'Passenger contacted and safe',
      };
      mockSosAlertsModel.findOneAndUpdate.mockReturnValue({
        exec: jest.fn().mockResolvedValue(resolvedAlert),
      });

      const res = await service.resolveSos(
        alertId.toHexString(),
        actor,
        { reason: 'Passenger contacted and safe', proofFileIds: ['file-sos-proof'] },
        requestInfo,
      );

      expect(res.status).toBe('RESOLVED');
      expect(res.resolutionReason).toBe('Passenger contacted and safe');
      expect(mockProofFiles.attach).toHaveBeenCalledWith(['file-sos-proof'], expect.anything(), expect.anything());
      expect(mockAuditedChanges.run).toHaveBeenCalledWith(
        expect.objectContaining({
          action: 'safety.sos.resolved',
        }),
      );
    });

    it('throws INVALID_STATE when resolving an alert that was already resolved', async () => {
      const alertId = new Types.ObjectId();
      const mockAlert: any = {
        _id: alertId,
        alertNumber: 'SOS-2026-1003',
        status: 'RESOLVED',
        operatorId: new Types.ObjectId(),
      };
      mockSosAlertsModel.findById.mockReturnValue({
        lean: jest.fn().mockReturnValue({
          exec: jest.fn().mockResolvedValue(mockAlert),
        }),
        exec: jest.fn().mockResolvedValue(mockAlert),
      });
      mockSosAlertsModel.findOneAndUpdate.mockReturnValue({
        exec: jest.fn().mockResolvedValue(null),
      });

      await expect(
        service.resolveSos(
          alertId.toHexString(),
          actor,
          { reason: 'Duplicate resolution' },
          requestInfo,
        ),
      ).rejects.toThrow('This SOS alert was already closed or not found.');
    });
  });

  describe('emergency contacts', () => {
    it('limits emergency contacts to 5', async () => {
      mockContactsModel.countDocuments.mockResolvedValue(5);

      await expect(
        service.addContact(actor.userId, {
          name: 'Friend',
          phone: '9876543210',
          relationship: 'Friend',
        }),
      ).rejects.toThrow(/at most 5 emergency contacts/i);
    });
  });
  describe('the location in the SOS message', () => {
    const tripId = new Types.ObjectId();
    const raise = async (position: unknown, phone: { latitude?: number; longitude?: number } = {}) => {
      const findOne = jest.fn().mockImplementation(() =>
        position instanceof Error ? Promise.reject(position) : Promise.resolve(position),
      );
      mockTripsModel.db = { collection: (name: string) => ({ findOne: name === 'live_tracking' ? findOne : jest.fn() }) };
      mockTripsModel.findById.mockReturnValue({ lean: () => ({ exec: () => Promise.resolve({ _id: tripId }) }) });
      mockSosAlertsModel.create.mockImplementation((alert: object) =>
        Promise.resolve({ _id: new Types.ObjectId(), ...alert }),
      );
      await service.raiseDriverSos(
        { userId: new Types.ObjectId().toHexString() } as any,
        { tripId: tripId.toHexString(), reason: 'Threat or fight', ...phone } as any,
      );
      const event = mockEventRouter.handle.mock.calls.find(([e]: any) => e.type === 'sos.raised')[0];
      return { location: event.payload.trackingUrl, findOne };
    };
    const seen = (minutesAgo: number) => ({
      latitude: 13.5,
      longitude: 77.25,
      recordedAt: new Date(Date.now() - minutesAgo * 60_000 - 5_000),
    });

    it('is the place the phone reported', async () => {
      const { location } = await raise(seen(1), { latitude: 17.385, longitude: 78.486 });
      expect(location).toBe('https://maps.google.com/?q=17.385,78.486');
    });

    it.each([
      [0, 'under 1 min old'],
      [5, '5 min old'],
      [60, '1 hour old'],
      [2880, '2 days old'],
    ])('is the last place of the bus, with its age, when the phone reported none (%s min)', async (minutes, age) => {
      const { location, findOne } = await raise(seen(minutes));
      expect(location).toBe(`https://maps.google.com/?q=13.5,77.25 (bus location, ${age})`);
      expect(findOne).toHaveBeenCalledWith({ tripId }, expect.anything());
    });

    it.each([
      ['no position is known', null],
      ['its age is unknown', { latitude: 13.5, longitude: 77.25 }],
      ['it cannot be read', new Error('database')],
    ])('says "not available", and still goes out, when %s', async (_why, position) => {
      expect((await raise(position)).location).toBe('not available');
    });
  });

  describe("the customer's phone on the alert", () => {
    const customerId = new Types.ObjectId();
    const bookingId = new Types.ObjectId();
    const answers = (value: unknown) => ({
      lean: () => ({ exec: () => (value instanceof Error ? Promise.reject(value) : Promise.resolve(value)) }),
    });
    const booking = { _id: bookingId, customerId, pnr: 'PNR1', contact: { mobile: '9000000002', email: '' } };
    const raise = async (profile: object | null, found: unknown, input: object = { bookingId: bookingId.toHexString() }) => {
      mockTripsModel.db = {
        collection: () => ({
          findOne: () => Promise.resolve(profile),
          find: () => ({ toArray: () => Promise.resolve([]) }),
        }),
      };
      mockTripsModel.findById.mockReturnValue(answers(null));
      mockBookingsModel.findById.mockReturnValue(answers(found));
      mockBookingsModel.findOne = jest.fn().mockReturnValue(answers(found));
      mockSosAlertsModel.create.mockImplementation((alert: object) =>
        Promise.resolve({ _id: new Types.ObjectId(), ...alert }),
      );
      await service.raiseCustomerSos({ userId: customerId.toHexString() } as any, input as any);
      return mockSosAlertsModel.create.mock.calls[0][0];
    };

    it('is the profile phone first', async () => {
      expect((await raise({ name: 'Asha', phone: '9000000001' }, booking)).contactPhone).toBe('9000000001');
    });

    it('is the booking phone when the profile has none', async () => {
      expect((await raise({ name: 'Asha' }, booking)).contactPhone).toBe('9000000002');
    });

    it('is the phone of the booking on the trip when only the trip is sent', async () => {
      const saved = await raise({ name: 'Asha' }, booking, { tripId: new Types.ObjectId().toHexString() });
      expect(saved).toMatchObject({ contactPhone: '9000000002', bookingId });
    });

    it('is empty when neither has one', async () => {
      expect((await raise({ name: 'Asha' }, { ...booking, contact: undefined })).contactPhone).toBe('');
    });

    it.each([
      ['booking', { bookingId: bookingId.toHexString() }],
      ['trip', { tripId: new Types.ObjectId().toHexString() }],
    ])('never holds back the SOS when the %s lookup fails, and saves nothing unchecked', async (_what, input) => {
      const saved = await raise({ name: 'Asha' }, new Error('database'), input);
      expect(saved).toMatchObject({ contactPhone: '', status: 'TRIGGERED' });
      expect(saved.bookingId).toBeUndefined();
      expect(saved.tripId).toBeUndefined();
    });

    it("still refuses another customer's booking", async () => {
      await expect(raise({ name: 'Asha' }, { ...booking, customerId: new Types.ObjectId() })).rejects.toThrow(
        'This booking does not belong to you.',
      );
      expect(mockSosAlertsModel.create).not.toHaveBeenCalled();
    });

    it('is not shown in the list the operator gets', async () => {
      const alert = { _id: new Types.ObjectId(), raisedBy: 'CUSTOMER', raisedByName: 'Asha', raisedById: customerId, bookingId };
      mockTripsModel.db = {
        collection: (name: string) => ({
          find: () => ({ toArray: () => Promise.resolve(name === 'bookings' ? [booking] : []) }),
        }),
      };
      mockSosAlertsModel.find.mockReturnValue({ sort: () => ({ limit: () => answers([alert]) }) });
      const rows = await service.listOperatorSos([new Types.ObjectId().toHexString()]);
      expect(rows).toHaveLength(1);
      expect(JSON.stringify(rows)).not.toContain('9000000002');
    });

    it('is used for the acknowledged message of an older alert', async () => {
      const alert = { _id: new Types.ObjectId(), status: 'ACKNOWLEDGED', raisedBy: 'CUSTOMER', raisedById: customerId, bookingId };
      mockTripsModel.db = {
        collection: (name: string) => ({
          find: () => ({ toArray: () => Promise.resolve(name === 'bookings' ? [booking] : []) }),
        }),
      };
      jest.spyOn(service, 'getSosById').mockResolvedValue({ ...alert, status: 'TRIGGERED' } as any);
      mockSosAlertsModel.findOneAndUpdate.mockReturnValue({ exec: jest.fn().mockResolvedValue(alert) });
      await service.acknowledgeSos(alert._id.toHexString(), actor, requestInfo);
      expect(mockEventRouter.handle).toHaveBeenCalledWith(
        expect.objectContaining({ type: 'sos.updated', payload: expect.objectContaining({ contactPhone: '9000000002' }) }),
      );
    });
  });

  it('tells the person who raised the SOS when staff acknowledge it', async () => {
    const raisedById = new Types.ObjectId();
    const alert = { _id: new Types.ObjectId(), status: 'ACKNOWLEDGED', raisedBy: 'CUSTOMER', raisedById };
    jest.spyOn(service, 'getSosById').mockResolvedValue({ ...alert, status: 'TRIGGERED' } as any);
    mockSosAlertsModel.findOneAndUpdate.mockReturnValue({ exec: jest.fn().mockResolvedValue(alert) });

    await service.acknowledgeSos(alert._id.toHexString(), actor, requestInfo);

    expect(mockEventRouter.handle).toHaveBeenCalledWith(
      expect.objectContaining({
        type: 'sos.updated',
        payload: expect.objectContaining({ status: 'ACKNOWLEDGED', raisedById: raisedById.toHexString() }),
      }),
    );
  });

});
