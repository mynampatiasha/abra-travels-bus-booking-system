import mongoose, { Types } from 'mongoose';
import { sosAlertSchema } from '../schemas/sos.schema';
import { SosClientResponseService } from '../sos_client_response.service';

describe('SosClientResponseService', () => {
  const operatorId = new Types.ObjectId();
  const alertId = new Types.ObjectId();
  const staff = (over: object = {}): any => ({
    userId: new Types.ObjectId().toHexString(),
    userType: 'OPERATOR_STAFF',
    dataScope: { type: 'OWN_OPERATOR', operatorIds: [operatorId.toHexString()] },
    ...over,
  });
  const client: any = { ip: '127.0.0.1', userAgent: 'test' };
  const open = (over: object = {}): any => ({
    _id: alertId,
    alertNumber: 'SOS-2026-1',
    operatorId,
    status: 'ESCALATED',
    ...over,
  });
  const query = (value: unknown): any => {
    const q: any = { exec: jest.fn().mockResolvedValue(value) };
    q.lean = () => q;
    q.select = () => q;
    return q;
  };

  let model: any;
  let audited: any;
  let live: any;
  let service: SosClientResponseService;

  beforeEach(() => {
    model = {
      findOne: jest.fn().mockReturnValue(query(open())),
      find: jest.fn(),
      findOneAndUpdate: jest.fn(),
      db: { collection: () => ({ findOne: jest.fn().mockResolvedValue({ name: 'Tester' }) }) },
    };
    audited = { run: jest.fn().mockImplementation(async (change) => change.apply({})) };
    live = { toStaff: jest.fn(), toOperator: jest.fn() };
    service = new SosClientResponseService(model, audited, live);
  });

  it('records who handles it, tells both portals and never touches the status', async () => {
    const at = new Date('2026-12-24T11:05:00Z');
    model.findOneAndUpdate.mockReturnValue(
      query(open({ operatorHandling: { byName: 'Tester', at } })),
    );
    const result = await service.startHandling(alertId.toHexString(), staff(), client);
    expect(result.operatorHandling).toEqual({ byName: 'Tester', at: at.toISOString() });
    const [, update] = model.findOneAndUpdate.mock.calls[0];
    expect(Object.keys(update.$set)).toEqual(['operatorHandling']);
    expect(live.toStaff).toHaveBeenCalledWith('sos.updated', expect.objectContaining({ status: 'ESCALATED' }));
    expect(live.toOperator).toHaveBeenCalledWith(operatorId.toHexString(), 'sos.updated', expect.anything());
  });

  it('keeps the first person when it is pressed again', async () => {
    model.findOne.mockReturnValue(query(open({ operatorHandling: { byName: 'First', at: new Date() } })));
    const result = await service.startHandling(alertId.toHexString(), staff(), client);
    expect(result.operatorHandling?.byName).toBe('First');
    expect(audited.run).not.toHaveBeenCalled();
  });

  it('adds an update with its author', async () => {
    model.findOneAndUpdate.mockImplementation((_f: unknown, update: any) =>
      query(open({ operatorUpdates: [update.$push.operatorUpdates] })),
    );
    const result = await service.addUpdate(alertId.toHexString(), staff(), '  All safe ', client);
    expect(result.operatorUpdates).toEqual([
      { note: 'All safe', authorName: 'Tester', createdAt: expect.any(String) },
    ]);
  });

  it('refuses drivers, and looks only at the own operator’s alerts', async () => {
    await expect(
      service.startHandling(alertId.toHexString(), staff({ userType: 'DRIVER' }), client),
    ).rejects.toMatchObject({ code: 'PERMISSION_DENIED' });
    model.findOne.mockReturnValue(query(null));
    await expect(service.addUpdate(alertId.toHexString(), staff(), 'x', client)).rejects.toMatchObject({
      code: 'RESOURCE_NOT_FOUND',
    });
    expect(model.findOne).toHaveBeenCalledWith({ _id: alertId, operatorId: { $in: [operatorId] } });
    expect(audited.run).not.toHaveBeenCalled();
  });

  it('refuses a closed alert, also one closed a moment ago', async () => {
    model.findOne.mockReturnValue(query(open({ status: 'FALSE_ALARM' })));
    await expect(service.addUpdate(alertId.toHexString(), staff(), 'x', client)).rejects.toMatchObject({
      code: 'INVALID_STATE_TRANSITION',
    });
    model.findOne.mockReturnValueOnce(query(open())).mockReturnValue(query(open({ status: 'RESOLVED' })));
    model.findOneAndUpdate.mockReturnValue(query(null));
    await expect(service.startHandling(alertId.toHexString(), staff(), client)).rejects.toMatchObject({
      code: 'INVALID_STATE_TRANSITION',
    });
    expect(live.toStaff).not.toHaveBeenCalled();
  });

  it('gives the operator their own answers, never the admin notes', async () => {
    model.find.mockReturnValue(query([open({ notes: [{ note: 'private' }] })]));
    const rows = await service.addResponses([{ id: alertId.toHexString(), note: 'Threat' }]);
    expect(rows).toEqual([{ id: alertId.toHexString(), note: 'Threat', operatorUpdates: [] }]);
  });

  it('leaves an alert the operator never answered as it was, and stores an answer whole', () => {
    const Alert = mongoose.model('SosAlertSchemaCheck', sosAlertSchema);
    const plain = new Alert({ raisedByName: 'Asha' }).toObject();
    expect(plain).not.toHaveProperty('operatorHandling');
    expect(plain).not.toHaveProperty('operatorUpdates');
    const at = new Date();
    const answered = new Alert({
      operatorHandling: { byId: alertId, byName: 'Tester', at },
      operatorUpdates: [{ authorId: alertId, authorName: 'Tester', note: 'Safe', createdAt: at }],
    }).toObject();
    expect(answered.operatorHandling).toEqual({ byId: alertId, byName: 'Tester', at });
    expect(answered.operatorUpdates).toEqual([
      { authorId: alertId, authorName: 'Tester', note: 'Safe', createdAt: at },
    ]);
  });
});
