import { Types } from 'mongoose';
import { SosCoreService, sosLaterLevels } from '../sos_core.service';

/** SOS levels 2 and 3 are told at the times saved in Safety settings, not fixed times. */
describe('SOS level times follow Safety settings', () => {
  const alert = { _id: new Types.ObjectId(), alertNumber: 'SOS-1', raisedById: new Types.ObjectId() };

  const build = (settings: Record<string, unknown> | null) => {
    const finds: Array<Record<string, any>> = [];
    const alerts = {
      find: (filter: Record<string, any>) => {
        finds.push(filter);
        return { exec: () => Promise.resolve([]) };
      },
    };
    const settingsModel = {
      findOne: () => ({ lean: () => ({ exec: () => Promise.resolve(settings) }) }),
    };
    const service = new SosCoreService(
      alerts as any,
      {} as any,
      { db: {} } as any,
      {} as any,
      {} as any,
      {} as any,
      {} as any,
      undefined,
      settingsModel as any,
      { chosen: () => Promise.resolve([alert]) } as any,
    );
    return { service, finds };
  };

  const waited = (finds: Array<Record<string, any>>, now: Date) =>
    finds.map((f) => (now.getTime() - f.createdAt.$lte.getTime()) / 60_000);

  it('uses the saved acknowledge time for level 2 and escalate time for level 3', async () => {
    const { service, finds } = build({ acknowledgeWithinMinutes: 3, escalateAfterMinutes: 7 });
    const now = new Date('2026-12-12T10:00:00Z');
    await service.tellNextLevels(now);
    expect(waited(finds, now)).toEqual([3, 7]);
  });

  it('uses the defaults 2 and 5 when nothing is saved', async () => {
    const { service, finds } = build(null);
    const now = new Date('2026-12-12T10:00:00Z');
    await service.tellNextLevels(now);
    expect(waited(finds, now)).toEqual([2, 5]);
  });

  it('uses the times it is given by the escalation check', async () => {
    const { service, finds } = build({ acknowledgeWithinMinutes: 3, escalateAfterMinutes: 7 });
    const now = new Date('2026-12-12T10:00:00Z');
    await service.tellNextLevels(now, { acknowledgeMinutes: 4, escalateMinutes: 9 });
    expect(waited(finds, now)).toEqual([4, 9]);
  });

  it('names the levels', () => {
    expect(sosLaterLevels(3, 7).map((l) => [l.kind, l.minutes])).toEqual([
      ['sosL2', 3],
      ['sosL3', 7],
    ]);
  });
});
