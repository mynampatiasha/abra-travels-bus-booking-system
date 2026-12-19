import { model, Types } from 'mongoose';
import { CreateIncidentSchema } from '../incidents_admin_manage';
import { IncidentsAdminManageService } from '../incidents_admin_manage.service';
import { type Incident, incidentSchema } from '../schemas/incident.schema';

describe('logging an incident', () => {
  const body = {
    reporterType: 'STAFF' as const,
    reporterName: 'Anonymous',
    category: 'OTHER' as const,
    title: 'Rude behaviour',
    description: 'Rude behaviour',
  };
  // Validation only: nothing here connects to a database.
  const IncidentModel = model<Incident>('IncidentSpec', incidentSchema);
  const record = { ...body, incidentNumber: 'INC-2026-1000' };

  const tripId = new Types.ObjectId();
  // A trip TRP-1001 exists; nothing else does.
  const trips = {
    exists: jest.fn((q: { _id: Types.ObjectId }) => Promise.resolve(q._id.equals(tripId) ? { _id: tripId } : null)),
    findOne: jest.fn((q: { tripCode: { $regex: string } }) => ({
      lean: () => ({
        exec: () => Promise.resolve(new RegExp(q.tripCode.$regex, 'i').test('TRP-1001') ? { _id: tripId } : null),
      }),
    })),
  };

  const createWith = async (input: Record<string, unknown>) => {
    const create = jest.fn().mockResolvedValue({ _id: new Types.ObjectId() });
    const auditedChanges = { run: (change: any) => change.apply(undefined) };
    const service = new IncidentsAdminManageService(
      { create } as any,
      auditedChanges as any,
      {} as any,
      trips as any,
    );
    await service.create(
      { userId: new Types.ObjectId().toHexString() } as any,
      CreateIncidentSchema.parse({ ...body, ...input }),
      {} as any,
    );
    return create.mock.calls[0][0];
  };

  it('saves who the report is about', async () => {
    expect((await createWith({ about: 'CONDUCTOR' })).about).toBe('CONDUCTOR');
    await expect(new IncidentModel({ ...record, about: 'CONDUCTOR' }).validate()).resolves.toBeUndefined();
  });

  it('saves no phone number when none is given', async () => {
    expect((await createWith({})).reporterPhone).toBeUndefined();
    await expect(new IncidentModel(record).validate()).resolves.toBeUndefined();
  });

  it('keeps a phone number that is given, and refuses a short one', async () => {
    expect((await createWith({ reporterPhone: '9876543210' })).reporterPhone).toBe('9876543210');
    expect(CreateIncidentSchema.safeParse({ ...body, reporterPhone: '123' }).success).toBe(false);
  });

  it('refuses an unknown "about" value', () => {
    expect(CreateIncidentSchema.safeParse({ ...body, about: 'Someone' }).success).toBe(false);
  });

  it('finds the trip from the trip code people type', async () => {
    expect(String((await createWith({ tripId: 'trp-1001' })).tripId)).toBe(tripId.toHexString());
    expect(String((await createWith({ tripId: tripId.toHexString() })).tripId)).toBe(tripId.toHexString());
  });

  it('refuses a trip code that matches no trip instead of dropping it', async () => {
    await expect(createWith({ tripId: 'TRP-9999' })).rejects.toThrow('No trip found with the code TRP-9999.');
  });
});
