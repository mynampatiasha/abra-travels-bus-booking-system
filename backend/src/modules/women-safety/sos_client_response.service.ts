import { Injectable } from '@nestjs/common';
import { InjectModel } from '@nestjs/mongoose';
import { type Model, Types } from 'mongoose';
import { ApiException } from '../../common/errors/api-exception';
import { type ClientRequestInfo } from '../../common/http/client-request-info';
import { type AuthenticatedUserActor } from '../../common/request-context/request-actor';
import { AuditedChangeRunner } from '../rbac/services/audited-change.service';
import { LivePublisher } from '../realtime/live_updates_channel.service';
import { SOS_MODEL, type SosAlert, type SosStatus } from './schemas/sos.schema';

const OPEN: SosStatus[] = ['TRIGGERED', 'ACKNOWLEDGED', 'ESCALATED'];
const MOST_UPDATES = 50;

/** What the operator did about an SOS on their own bus, as both portals show it. */
export interface OperatorSosResponse {
  operatorHandling?: { byName: string; at: string };
  operatorUpdates: { note: string; authorName: string; createdAt: string }[];
}

type StoredAlert = SosAlert & { _id: Types.ObjectId };

/**
 * The operator's answer to an SOS on their own bus: "I am handling this" and short updates.
 * It never changes the alert's status and never stops the approver levels or the escalation:
 * only the Abra safety team acknowledges and closes an alert.
 */
@Injectable()
export class SosClientResponseService {
  constructor(
    @InjectModel(SOS_MODEL) private readonly sosAlerts: Model<SosAlert>,
    private readonly auditedChanges: AuditedChangeRunner,
    private readonly livePublisher: LivePublisher,
  ) {}

  /** Adds the operator's own answers to the list they already get. Admin notes are never added. */
  async addResponses(rows: Array<Record<string, unknown>>): Promise<Array<Record<string, unknown>>> {
    const ids = rows
      .map((row) => String(row.id))
      .filter((id) => Types.ObjectId.isValid(id))
      .map((id) => new Types.ObjectId(id));
    if (ids.length === 0) return rows;
    const answers = await this.sosAlerts
      .find({ _id: { $in: ids } })
      .select({ operatorHandling: 1, operatorUpdates: 1 })
      .lean<StoredAlert[]>()
      .exec();
    const byId = new Map(answers.map((alert) => [String(alert._id), this.view(alert)]));
    return rows.map((row) => ({ ...row, ...byId.get(String(row.id)) }));
  }

  /** "I am handling this". The first person stays on record; pressing it again changes nothing. */
  async startHandling(
    sosId: string,
    actor: AuthenticatedUserActor,
    client: ClientRequestInfo,
  ): Promise<OperatorSosResponse> {
    const alert = await this.openAlertOf(sosId, actor);
    if (alert.operatorHandling) return this.view(alert);
    const handling = {
      byId: new Types.ObjectId(actor.userId),
      byName: await this.nameOf(actor),
      at: new Date(),
    };
    const saved = await this.change(
      alert,
      actor,
      client,
      'safety.sos.operator-handling',
      { operatorHandling: { $exists: false } },
      { $set: { operatorHandling: handling } },
      { operatorHandlingBy: handling.byName },
    );
    if (saved) return this.view(saved);
    // A colleague pressed it at the same moment, or the alert was just closed
    const latest = await this.openAlertOf(sosId, actor);
    return this.view(latest);
  }

  async addUpdate(
    sosId: string,
    actor: AuthenticatedUserActor,
    note: string,
    client: ClientRequestInfo,
  ): Promise<OperatorSosResponse> {
    const alert = await this.openAlertOf(sosId, actor);
    const update = {
      note: note.trim(),
      authorId: new Types.ObjectId(actor.userId),
      authorName: await this.nameOf(actor),
      createdAt: new Date(),
    };
    const saved = await this.change(
      alert,
      actor,
      client,
      'safety.sos.operator-update',
      // Full when the last place is taken
      { [`operatorUpdates.${MOST_UPDATES - 1}`]: { $exists: false } },
      { $push: { operatorUpdates: update } },
      { operatorUpdate: update.note },
    );
    if (saved) return this.view(saved);
    await this.openAlertOf(sosId, actor);
    throw new ApiException(
      'INVALID_STATE_TRANSITION',
      'This SOS already has the most updates it can hold. Please phone the Abra safety team.',
    );
  }

  /** The change, its audit entry and the live refresh of both portals. Null when nothing matched. */
  private async change(
    alert: StoredAlert,
    actor: AuthenticatedUserActor,
    client: ClientRequestInfo,
    action: 'safety.sos.operator-handling' | 'safety.sos.operator-update',
    condition: Record<string, unknown>,
    update: Record<string, unknown>,
    after: Record<string, unknown>,
  ): Promise<StoredAlert | null> {
    const missed = new Error('sos-not-matched');
    let saved: StoredAlert;
    try {
      saved = await this.auditedChanges.run<StoredAlert>({
        actor,
        client,
        action,
        entityType: 'sos_alert',
        operatorIdOf: () => alert.operatorId,
        before: {},
        describe: () => after,
        apply: async (session) => {
          const doc = await this.sosAlerts
            .findOneAndUpdate(
              { _id: alert._id, operatorId: alert.operatorId, status: { $in: OPEN }, ...condition },
              update,
              { new: true, session },
            )
            .lean<StoredAlert>()
            .exec();
          if (!doc) throw missed;
          return doc;
        },
      });
    } catch (error) {
      if (error === missed) return null;
      throw error;
    }
    const payload = {
      alertId: saved._id.toHexString(),
      alertNumber: saved.alertNumber,
      status: saved.status,
    };
    this.livePublisher.toStaff('sos.updated', payload);
    if (saved.operatorId) {
      this.livePublisher.toOperator(saved.operatorId.toHexString(), 'sos.updated', payload);
    }
    return saved;
  }

  /** The open alert, only for staff of the operator whose bus it is. */
  private async openAlertOf(sosId: string, actor: AuthenticatedUserActor): Promise<StoredAlert> {
    // Drivers and partners can also read trips, but do not answer for the operator
    if (actor.userType !== 'OPERATOR_STAFF') {
      throw new ApiException('PERMISSION_DENIED', 'Only the operator’s own staff can answer an SOS.');
    }
    const operatorIds = (actor.dataScope?.operatorIds ?? [])
      .filter((id) => Types.ObjectId.isValid(id))
      .map((id) => new Types.ObjectId(id));
    if (operatorIds.length === 0) {
      throw new ApiException('PERMISSION_DENIED', 'Operator not identified.');
    }
    const alert = Types.ObjectId.isValid(sosId)
      ? await this.sosAlerts
          .findOne({ _id: new Types.ObjectId(sosId), operatorId: { $in: operatorIds } })
          .lean<StoredAlert>()
          .exec()
      : null;
    if (!alert) throw new ApiException('RESOURCE_NOT_FOUND', 'SOS alert not found.');
    if (!OPEN.includes(alert.status)) {
      throw new ApiException('INVALID_STATE_TRANSITION', 'This SOS alert is already closed.');
    }
    return alert;
  }

  private async nameOf(actor: AuthenticatedUserActor): Promise<string> {
    const user = await this.sosAlerts.db
      .collection('users')
      .findOne({ _id: new Types.ObjectId(actor.userId) }, { projection: { name: 1 } });
    return `${(user?.name as string | undefined) ?? ''}`.trim() || 'Operator staff';
  }

  private view(alert: StoredAlert): OperatorSosResponse {
    const { operatorHandling: handling, operatorUpdates: updates } = alert;
    return {
      ...(handling
        ? { operatorHandling: { byName: handling.byName, at: new Date(handling.at).toISOString() } }
        : {}),
      operatorUpdates: (updates ?? []).map((u) => ({
        note: u.note,
        authorName: u.authorName,
        createdAt: new Date(u.createdAt).toISOString(),
      })),
    };
  }
}
