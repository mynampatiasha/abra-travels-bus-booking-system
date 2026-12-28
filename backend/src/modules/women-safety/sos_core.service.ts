import { Injectable, Logger, Optional } from '@nestjs/common';
import { InjectModel } from '@nestjs/mongoose';
import { type Model, Types } from 'mongoose';
import { ApiException } from '../../common/errors/api-exception';
import { type ClientRequestInfo } from '../../common/http/client-request-info';
import { type AuthenticatedUserActor } from '../../common/request-context/request-actor';
import { ApproverDirectory } from '../approvers/approver_directory.service';
import { BOOKING_MODEL, type BookingRow } from '../bookings/bookings_customer.service';
import { ProofFilesService } from '../files/files_core.service';
import { EventRouter } from '../notifications/event_router_core.service';
import { driverFactsOfTrip } from '../partner-webhooks/trip_webhook_events';
import { AuditedChangeRunner } from '../rbac/services/audited-change.service';
import { LivePublisher } from '../realtime/live_updates_channel.service';
import { TRIP_MODEL, type Trip } from '../trips/schemas/trip.schema';
import { EMERGENCY_CONTACT_MODEL, type EmergencyContact } from './schemas/emergency-contact.schema';
import { SAFETY_SETTINGS_MODEL, type SafetySettings } from './schemas/safety-settings.schema';
import {
  SOS_MODEL,
  type SosAlert,
  type SosSeverity,
  type SosStatus,
} from './schemas/sos.schema';

import { bookingMobile, missingCustomerPhones, withSosDetails, type SosDetails } from './sos_details';

export interface RaiseCustomerSosInput {
  bookingId?: string;
  tripId?: string;
  latitude?: number;
  longitude?: number;
  address?: string;
  reason?: string;
  severity?: SosSeverity;
}

export interface RaiseDriverSosInput {
  tripId: string;
  latitude?: number;
  longitude?: number;
  address?: string;
  reason: string;
  severity?: SosSeverity;
}

export interface ResolveSosInput {
  reason: string;
  proofFileIds?: string[];
}

export interface EmergencyContactInput {
  name: string;
  phone: string;
  relationship: string;
  isPrimary?: boolean;
}

/** Used only when no safety settings are saved (the same as the settings' own defaults). */
const DEFAULT_ACKNOWLEDGE_MINUTES = 2;
const DEFAULT_ESCALATE_MINUTES = 5;

/**
 * When the later approver levels are told: L2 when nobody acknowledged within the
 * acknowledge time, L3 at the escalate time. Both come from Safety settings.
 */
export function sosLaterLevels(acknowledgeMinutes: number, escalateMinutes: number) {
  return [
    { level: 2, kind: 'sosL2', minutes: acknowledgeMinutes },
    { level: 3, kind: 'sosL3', minutes: escalateMinutes },
  ] as const;
}

/** How old a position is, in words: "under 1 min old", "5 min old", "3 hours old". */
function ageInWords(recordedAt: Date, now: Date): string {
  const minutes = Math.floor((now.getTime() - recordedAt.getTime()) / 60_000);
  if (minutes < 1) return 'under 1 min old';
  if (minutes < 60) return `${minutes} min old`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `${hours} ${hours === 1 ? 'hour' : 'hours'} old`;
  const days = Math.floor(hours / 24);
  return `${days} ${days === 1 ? 'day' : 'days'} old`;
}

@Injectable()
export class SosCoreService {
  private readonly logger = new Logger(SosCoreService.name);

  constructor(
    @InjectModel(SOS_MODEL) private readonly sosAlerts: Model<SosAlert>,
    @InjectModel(EMERGENCY_CONTACT_MODEL) private readonly contacts: Model<EmergencyContact>,
    @InjectModel(TRIP_MODEL) private readonly trips: Model<Trip>,
    @InjectModel(BOOKING_MODEL) private readonly bookings: Model<BookingRow>,
    private readonly auditedChanges: AuditedChangeRunner,
    private readonly proofFiles: ProofFilesService,
    private readonly livePublisher: LivePublisher,
    @Optional() private readonly eventRouter?: EventRouter,
    @Optional() @InjectModel(SAFETY_SETTINGS_MODEL) private readonly safetySettings?: Model<SafetySettings>,
    @Optional() private readonly approvers?: ApproverDirectory,
  ) {}

  /**
   * C15 contract for Phase 7 (dashboard): Count of open SOS cases.
   */
  async getOpenSosCount(): Promise<number> {
    return this.sosAlerts.countDocuments({
      status: { $in: ['TRIGGERED', 'ACKNOWLEDGED', 'ESCALATED'] },
    });
  }

  private generateAlertNumber(): string {
    const year = new Date().getFullYear();
    const rand = Math.floor(1000 + Math.random() * 9000);
    return `SOS-${year}-${rand}`;
  }

  /** The real name and phone of who raised the alert; empty rather than made up. */
  private async raiserOf(userId: Types.ObjectId, fallbackName: string): Promise<{ raisedByName: string; contactPhone: string }> {
    try {
      const user = await this.trips.db
        .collection<{ name?: string; phone?: string }>('users')
        .findOne({ _id: userId }, { projection: { name: 1, phone: 1 } });
      return { raisedByName: user?.name || fallbackName, contactPhone: user?.phone ?? '' };
    } catch (error) {
      // An SOS is never held back because the profile could not be read
      this.logger.warn(`Could not read the SOS raiser: ${error instanceof Error ? error.message : 'error'}`);
      return { raisedByName: fallbackName, contactPhone: '' };
    }
  }

  /** Null when there is no such booking; undefined when it could not be read, which never holds back an SOS. */
  private async readBooking<T>(read: () => Promise<T | null>): Promise<T | null | undefined> {
    try {
      return await read();
    } catch (error) {
      this.logger.warn(`Could not read the SOS booking: ${error instanceof Error ? error.message : 'error'}`);
      return undefined;
    }
  }

  /** Alerts as staff see them: a customer's missing phone is filled in, not saved. */
  async withCustomerPhones(alerts: SosAlert[]): Promise<SosAlert[]> {
    const phones = await missingCustomerPhones(this.trips.db, alerts);
    return alerts.map((alert) => {
      const phone = phones.get(String(alert._id));
      return phone ? { ...alert, contactPhone: phone } : alert;
    });
  }

  /** The board's list, with route, operator, driver and bus position. */
  async listWithDetails(filters?: { status?: SosStatus | string; severity?: SosSeverity; search?: string }): Promise<(SosAlert & SosDetails)[]> {
    return withSosDetails(this.trips.db, await this.listSos(filters));
  }

  /** The operator's own alerts, newest first, without the passenger's phone number. */
  async listOperatorSos(operatorIds: readonly string[]): Promise<Array<Record<string, unknown>>> {
    const ids = operatorIds.filter((id) => Types.ObjectId.isValid(id)).map((id) => new Types.ObjectId(id));
    if (ids.length === 0) return [];
    const alerts = await this.sosAlerts
      .find({ operatorId: { $in: ids } })
      .sort({ createdAt: -1 })
      .limit(50)
      .lean<SosAlert[]>()
      .exec();
    return (await withSosDetails(this.trips.db, alerts)).map((a) => ({
      id: a.id,
      alertNumber: a.alertNumber,
      status: a.status,
      severity: a.severity,
      raisedBy: a.raisedBy,
      customer: a.raisedByName,
      trip: a.busRegistration,
      route: a.route,
      note: a.reason,
      at: a.createdAt ? new Date(a.createdAt).toISOString() : undefined,
      latitude: a.latitude ?? a.busLatitude,
      longitude: a.longitude ?? a.busLongitude,
      driverName: a.driverName,
      driverPhone: a.driverPhone,
    }));
  }

  // ===== CUSTOMER SOS =====

  async raiseCustomerSos(
    actor: AuthenticatedUserActor,
    input: RaiseCustomerSosInput,
  ): Promise<SosAlert> {
    const customerId = new Types.ObjectId(actor.userId);
    let tripObjectId: Types.ObjectId | undefined;
    let bookingObjectId: Types.ObjectId | undefined;
    let pnr: string | undefined;
    let operatorId: Types.ObjectId | undefined;
    let busReg: string | undefined;
    // The number typed for this trip's booking, for a customer with no phone on the profile
    let bookingPhone = '';

    if (input.bookingId && Types.ObjectId.isValid(input.bookingId)) {
      bookingObjectId = new Types.ObjectId(input.bookingId);
      const booking = await this.readBooking(() =>
        this.bookings.findById(bookingObjectId).lean<BookingRow>().exec(),
      );
      if (booking === null) {
        throw new ApiException('RESOURCE_NOT_FOUND', 'Booking not found.');
      }
      if (booking) {
        if (actor.userType !== 'STAFF' && booking.customerId.toHexString() !== actor.userId) {
          throw new ApiException('PERMISSION_DENIED', 'This booking does not belong to you.');
        }
        tripObjectId = booking.tripId;
        pnr = booking.pnr;
        bookingPhone = bookingMobile(booking);
      } else {
        // Not checked to be this customer's booking, so it is not put on the alert
        bookingObjectId = undefined;
      }
    }

    if (!tripObjectId && input.tripId && Types.ObjectId.isValid(input.tripId)) {
      tripObjectId = new Types.ObjectId(input.tripId);
      if (actor.userType !== 'STAFF') {
        const customerBooking = await this.readBooking(() =>
          this.bookings
            .findOne({
              customerId,
              tripId: tripObjectId,
              status: { $in: ['CONFIRMED', 'PARTIALLY_CANCELLED'] },
            })
            .lean<BookingRow & { _id: Types.ObjectId }>()
            .exec(),
        );
        if (customerBooking) {
          bookingObjectId = customerBooking._id;
          pnr = customerBooking.pnr;
          bookingPhone = bookingMobile(customerBooking);
        } else if (customerBooking === undefined) {
          tripObjectId = undefined;
        } else {
          throw new ApiException('PERMISSION_DENIED', 'You do not have an active booking on this trip.');
        }
      }
    }

    if (tripObjectId) {
      const trip = await this.trips.findById(tripObjectId).lean<Trip>().exec();
      if (trip) {
        operatorId = trip.operatorId;
        busReg = trip.bus?.registrationNumber;
      }
    }

    const raiser = await this.raiserOf(customerId, 'Customer');
    const alertNumber = this.generateAlertNumber();
    const alert = await this.sosAlerts.create({
      alertNumber,
      tripId: tripObjectId,
      bookingId: bookingObjectId,
      pnr,
      operatorId,
      busRegistration: busReg,
      raisedBy: 'CUSTOMER',
      raisedById: customerId,
      raisedByName: raiser.raisedByName,
      contactPhone: raiser.contactPhone.trim() || bookingPhone,
      latitude: input.latitude,
      longitude: input.longitude,
      address: input.address,
      reason: input.reason ?? 'Emergency SOS raised by passenger',
      severity: input.severity ?? 'CRITICAL',
      status: 'TRIGGERED',
    });

    // Realtime live notify staff and operator
    const payload = {
      alertId: alert._id.toHexString(),
      alertNumber,
      tripId: tripObjectId?.toHexString(),
      raisedBy: 'CUSTOMER',
      severity: alert.severity,
      status: 'TRIGGERED',
      createdAt: alert.createdAt?.toISOString(),
    };
    this.livePublisher.toStaff('sos.triggered', payload);
    if (operatorId) {
      this.livePublisher.toOperator(operatorId.toHexString(), 'sos.triggered', payload);
    }

    // One alert, one notice for staff, owner and driver; one message for each saved contact
    const findContacts = this.contacts.find({ customerId });
    const allContacts: EmergencyContact[] = findContacts?.lean
      ? await findContacts.lean<EmergencyContact[]>().exec()
      : ((await findContacts) ?? []);
    const raised = {
      ...(await this.eventDetails(alert)),
      customerId: actor.userId,
      ...(await this.startLevels(alert._id)),
    };
    (allContacts.length > 0 ? allContacts : [undefined]).forEach((contact, index) => {
      this.routeDomainEvent('sos.raised', {
        ...raised,
        ...(contact ? { emergencyContactName: contact.name, emergencyContactPhone: contact.phone } : {}),
        ...(index > 0 ? { extraContact: true } : {}),
      });
    });

    await this.tellSafetyTeam(raised);

    if (this.auditedChanges) {
      void this.auditedChanges
        .recordAudit({
          actor,
          action: 'safety.sos.raised',
          entityType: 'sos_alert',
          entityId: alert._id,
          operatorId,
          before: {},
          after: {
            alertId: alert._id.toHexString(),
            alertNumber,
            tripId: tripObjectId?.toHexString(),
            raisedBy: 'CUSTOMER',
            severity: alert.severity,
            status: 'TRIGGERED',
          },
        })
        .catch(() => {});
    }

    const docObj = (alert as any).toObject ? (alert as any).toObject() : alert;
    return {
      ...docObj,
      id: alert._id.toHexString(),
      alertId: alert._id.toHexString(),
      // Saved contacts a message was asked for above. Not proof that it arrived.
      emergencyContactCount: allContacts?.length ?? 0,
    } as any;
  }

  // ===== DRIVER SOS =====

  async raiseDriverSos(
    actor: AuthenticatedUserActor,
    input: RaiseDriverSosInput,
  ): Promise<SosAlert> {
    if (!Types.ObjectId.isValid(input.tripId)) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Trip not found.');
    }
    const tripObjectId = new Types.ObjectId(input.tripId);
    const trip = await this.trips.findById(tripObjectId).lean<Trip>().exec();
    if (!trip) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Trip not found.');
    }

    const alertNumber = this.generateAlertNumber();
    const alert = await this.sosAlerts.create({
      alertNumber,
      tripId: tripObjectId,
      operatorId: trip.operatorId,
      busRegistration: trip.bus?.registrationNumber ?? 'Bus',
      raisedBy: 'DRIVER',
      raisedById: new Types.ObjectId(actor.userId),
      ...(await this.raiserOf(new Types.ObjectId(actor.userId), trip.driverName ?? 'Driver')),
      latitude: input.latitude,
      longitude: input.longitude,
      address: input.address,
      reason: input.reason,
      severity: input.severity ?? 'CRITICAL',
      status: 'TRIGGERED',
    });

    const payload = {
      alertId: alert._id.toHexString(),
      alertNumber,
      tripId: input.tripId,
      raisedBy: 'DRIVER',
      severity: alert.severity,
      status: 'TRIGGERED',
      createdAt: alert.createdAt?.toISOString(),
    };
    this.livePublisher.toStaff('sos.triggered', payload);
    if (trip.operatorId) {
      this.livePublisher.toOperator(trip.operatorId.toHexString(), 'sos.triggered', payload);
    }

    const driverRaised = {
      ...(await this.eventDetails(alert)),
      ...(await this.startLevels(alert._id)),
    };
    this.routeDomainEvent('sos.raised', driverRaised);
    await this.tellSafetyTeam(driverRaised);

    if (this.auditedChanges) {
      void this.auditedChanges
        .recordAudit({
          actor,
          action: 'safety.sos.raised',
          entityType: 'sos_alert',
          entityId: alert._id,
          operatorId: trip.operatorId,
          before: {},
          after: {
            alertId: alert._id.toHexString(),
            alertNumber,
            tripId: input.tripId,
            raisedBy: 'DRIVER',
            severity: alert.severity,
            status: 'TRIGGERED',
          },
        })
        .catch(() => {});
    }

    const docObj = (alert as any).toObject ? (alert as any).toObject() : alert;
    return {
      ...docObj,
      id: alert._id.toHexString(),
      alertId: alert._id.toHexString(),
    } as any;
  }

  // ===== "I AM SAFE" / CANCEL SOS =====

  async cancelSos(sosId: string, actor: AuthenticatedUserActor): Promise<SosAlert> {
    if (!Types.ObjectId.isValid(sosId)) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'SOS alert not found.');
    }
    const alert = await this.sosAlerts.findById(new Types.ObjectId(sosId)).exec();
    if (!alert) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'SOS alert not found.');
    }

    if (actor.userType !== 'STAFF' && alert.raisedById.toHexString() !== actor.userId) {
      throw new ApiException('PERMISSION_DENIED', 'Only the user who raised the SOS can cancel it.');
    }

    const prevStatus = alert.status;
    alert.status = 'CANCELLED';
    alert.resolvedAt = new Date();
    alert.resolutionReason = 'Marked safe by user';
    await alert.save();

    this.livePublisher.toStaff('sos.updated', {
      alertId: sosId,
      status: 'CANCELLED',
    });

    if (this.auditedChanges) {
      void this.auditedChanges
        .recordAudit({
          actor,
          action: 'safety.sos.safe',
          entityType: 'sos_alert',
          entityId: alert._id,
          operatorId: alert.operatorId,
          before: { status: prevStatus },
          after: { status: 'CANCELLED', resolutionReason: 'Marked safe by user' },
        })
        .catch(() => {});
    }

    const docObj = (alert as any).toObject ? (alert as any).toObject() : alert;
    return {
      ...docObj,
      id: alert._id.toHexString(),
      alertId: alert._id.toHexString(),
    } as any;
  }

  // ===== ADMIN SOS ACTIONS (AUDITED) =====

  async acknowledgeSos(
    sosId: string,
    actor: AuthenticatedUserActor,
    client?: ClientRequestInfo,
  ): Promise<SosAlert> {
    if (!Types.ObjectId.isValid(sosId)) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'SOS alert not found.');
    }
    const id = new Types.ObjectId(sosId);
    const existing = await this.getSosById(sosId);

    const now = new Date();
    // An alert that was escalated before anyone saw it can still be acknowledged; it stays
    // escalated, and the next levels are no longer told
    const unseen = existing.status === 'ESCALATED' && !existing.acknowledgedAt;
    const status: SosStatus = unseen ? 'ESCALATED' : 'ACKNOWLEDGED';
    const updated = await this.auditedChanges.run<SosAlert & { _id: Types.ObjectId }>({
      actor,
      client: client ?? { ip: '127.0.0.1', userAgent: '' },
      action: 'safety.sos.acknowledged',
      entityType: 'sos_alert',
      operatorIdOf: (r) => existing.operatorId,
      before: { status: existing.status },
      describe: () => ({ status, acknowledgedAt: now.toISOString() }),
      apply: async (session) => {
        const doc = await this.sosAlerts.findOneAndUpdate(
          unseen
            ? { _id: id, status: 'ESCALATED', acknowledgedAt: { $exists: false } }
            : { _id: id, status: 'TRIGGERED' },
          {
            $set: {
              status,
              acknowledgedAt: now,
              acknowledgedBy: new Types.ObjectId(actor.userId),
              acknowledgedByName: 'Staff Member',
            },
          },
          { new: true, session },
        ).exec();
        if (!doc) {
          throw new ApiException('INVALID_STATE_TRANSITION', 'This SOS alert was already closed or not found.');
        }
        return doc as any;
      },
    });

    this.livePublisher.toStaff('sos.updated', {
      alertId: sosId,
      status,
      acknowledgedAt: now.toISOString(),
    });

    await this.tellRaiser(updated, 'ACKNOWLEDGED');

    return updated;
  }

  async escalateSos(
    sosId: string,
    actor: AuthenticatedUserActor,
    clientOrTarget: any,
    targetOrClient?: any,
  ): Promise<SosAlert> {
    if (!Types.ObjectId.isValid(sosId)) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'SOS alert not found.');
    }
    const id = new Types.ObjectId(sosId);
    const existing = await this.getSosById(sosId);

    const escalatedTo: string = typeof clientOrTarget === 'string' ? clientOrTarget : (targetOrClient ?? 'Safety Team');
    const client: ClientRequestInfo = typeof clientOrTarget === 'object' ? clientOrTarget : (targetOrClient ?? { ip: '127.0.0.1', userAgent: '' });

    const now = new Date();
    const updated = await this.auditedChanges.run<SosAlert & { _id: Types.ObjectId }>({
      actor,
      client,
      action: 'safety.sos.escalated',
      entityType: 'sos_alert',
      operatorIdOf: () => existing.operatorId,
      before: { status: existing.status },
      describe: () => ({ status: 'ESCALATED', escalatedTo, escalatedAt: now.toISOString() }),
      apply: async (session) => {
        const doc = await this.sosAlerts.findOneAndUpdate(
          { _id: id, status: { $in: ['TRIGGERED', 'ACKNOWLEDGED'] } },
          {
            $set: {
              status: 'ESCALATED',
              escalatedAt: now,
              escalatedTo: escalatedTo.trim(),
            },
          },
          { new: true, session },
        ).exec();
        if (!doc) {
          throw new ApiException('INVALID_STATE_TRANSITION', 'This SOS alert was already closed or not found.');
        }
        return doc as any;
      },
    });
    await this.tellRaiser(updated, 'ESCALATED');
    return updated;
  }

  async resolveSos(
    sosId: string,
    actor: AuthenticatedUserActor,
    input: ResolveSosInput,
    client: ClientRequestInfo,
  ): Promise<SosAlert> {
    if (!Types.ObjectId.isValid(sosId)) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'SOS alert not found.');
    }
    const id = new Types.ObjectId(sosId);
    const existing = await this.getSosById(sosId);

    const now = new Date();
    const updated = await this.auditedChanges.run<SosAlert & { _id: Types.ObjectId }>({
      actor,
      client,
      action: 'safety.sos.resolved',
      entityType: 'sos_alert',
      operatorIdOf: () => existing.operatorId,
      before: { status: existing.status },
      describe: () => ({ status: 'RESOLVED', resolutionReason: (input.reason ?? '').trim(), resolvedAt: now.toISOString() }),
      apply: async (session) => {
        if (input.proofFileIds && input.proofFileIds.length > 0) {
          await this.proofFiles.attach(
            input.proofFileIds,
            {
              type: 'sos-resolve',
              id,
              operatorId: existing.operatorId,
            },
            session,
          );
        }

        const doc = await this.sosAlerts.findOneAndUpdate(
          { _id: id, status: { $in: ['TRIGGERED', 'ACKNOWLEDGED', 'ESCALATED'] } },
          {
            $set: {
              status: 'RESOLVED',
              resolvedAt: now,
              resolvedById: new Types.ObjectId(actor.userId),
              resolutionReason: (input.reason ?? '').trim(),
              proofFileIds: input.proofFileIds ?? [],
            },
          },
          { new: true, session },
        ).exec();
        if (!doc) {
          throw new ApiException('INVALID_STATE_TRANSITION', 'This SOS alert was already closed or not found.');
        }
        return doc as any;
      },
    });

    this.livePublisher.toStaff('sos.updated', {
      alertId: sosId,
      status: 'RESOLVED',
      resolvedAt: now.toISOString(),
    });

    await this.tellRaiser(updated, 'RESOLVED');

    return updated;
  }

  async markFalseAlarm(
    sosId: string,
    actor: AuthenticatedUserActor,
    input: ResolveSosInput,
    client: ClientRequestInfo,
  ): Promise<SosAlert> {
    if (!Types.ObjectId.isValid(sosId)) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'SOS alert not found.');
    }
    const id = new Types.ObjectId(sosId);
    const existing = await this.getSosById(sosId);

    const now = new Date();
    const updated = await this.auditedChanges.run<SosAlert & { _id: Types.ObjectId }>({
      actor,
      client,
      action: 'safety.sos.false-alarm',
      entityType: 'sos_alert',
      operatorIdOf: () => existing.operatorId,
      before: { status: existing.status },
      describe: () => ({ status: 'FALSE_ALARM', resolutionReason: (input.reason ?? '').trim(), resolvedAt: now.toISOString() }),
      apply: async (session) => {
        if (input.proofFileIds && input.proofFileIds.length > 0) {
          await this.proofFiles.attach(
            input.proofFileIds,
            {
              type: 'sos-false-alarm',
              id,
              operatorId: existing.operatorId,
            },
            session,
          );
        }

        const doc = await this.sosAlerts.findOneAndUpdate(
          { _id: id, status: { $in: ['TRIGGERED', 'ACKNOWLEDGED', 'ESCALATED'] } },
          {
            $set: {
              status: 'FALSE_ALARM',
              resolvedAt: now,
              resolvedById: new Types.ObjectId(actor.userId),
              resolutionReason: (input.reason ?? '').trim(),
              proofFileIds: input.proofFileIds ?? [],
            },
          },
          { new: true, session },
        ).exec();
        if (!doc) {
          throw new ApiException('INVALID_STATE_TRANSITION', 'This SOS alert was already closed or not found.');
        }
        return doc as any;
      },
    });

    this.livePublisher.toStaff('sos.updated', {
      alertId: sosId,
      status: 'FALSE_ALARM',
    });

    await this.tellRaiser(updated, 'FALSE_ALARM');

    return updated;
  }

  async addNote(
    sosId: string,
    actor: AuthenticatedUserActor,
    client: ClientRequestInfo,
    noteText: string,
  ): Promise<SosAlert> {
    if (!Types.ObjectId.isValid(sosId)) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'SOS alert not found.');
    }
    const id = new Types.ObjectId(sosId);
    const existing = await this.getSosById(sosId);

    const newNote = {
      id: new Types.ObjectId().toHexString(),
      authorId: new Types.ObjectId(actor.userId),
      authorName: 'Safety Officer',
      note: noteText.trim(),
      createdAt: new Date(),
    };

    return this.auditedChanges.run<SosAlert & { _id: Types.ObjectId }>({
      actor,
      client,
      action: 'safety.sos.note',
      entityType: 'sos_alert',
      operatorIdOf: () => existing.operatorId,
      before: { notesCount: existing.notes?.length ?? 0 },
      describe: () => ({ notesCount: (existing.notes?.length ?? 0) + 1, note: noteText.trim() }),
      apply: async () => {
        const doc = await this.sosAlerts.findByIdAndUpdate(
          id,
          {
            $push: { notes: newNote },
          },
          { new: true },
        ).exec();
        if (!doc) throw new ApiException('RESOURCE_NOT_FOUND', 'SOS alert not found.');
        return doc as any;
      },
    });
  }

  async listSos(filters?: {
    status?: SosStatus | string;
    severity?: SosSeverity;
    search?: string;
  }): Promise<SosAlert[]> {
    return this.listAdminSos(filters as any);
  }

  async addSosNote(
    sosId: string,
    actor: AuthenticatedUserActor,
    noteText: string,
    client: ClientRequestInfo,
  ): Promise<SosAlert> {
    return this.addNote(sosId, actor, client, noteText);
  }

  async falseAlarmSos(
    sosId: string,
    actor: AuthenticatedUserActor,
    body: { reason: string; proofFileIds?: string[] },
    client: ClientRequestInfo,
  ): Promise<SosAlert> {
    return this.markFalseAlarm(sosId, actor, body, client);
  }

  async listAdminSos(filters?: {
    status?: SosStatus;
    severity?: SosSeverity;
    search?: string;
  }): Promise<SosAlert[]> {
    const query: Record<string, unknown> = {};
    if (filters?.status) {
      query.status = filters.status;
    }
    if (filters?.severity) {
      query.severity = filters.severity;
    }
    if (filters?.search) {
      query.$or = [
        { alertNumber: { $regex: filters.search, $options: 'i' } },
        { busRegistration: { $regex: filters.search, $options: 'i' } },
        { pnr: { $regex: filters.search, $options: 'i' } },
        { raisedByName: { $regex: filters.search, $options: 'i' } },
      ];
    }
    return this.sosAlerts.find(query).sort({ createdAt: -1 }).limit(100).lean<SosAlert[]>().exec();
  }

  async getSosById(sosId: string): Promise<SosAlert> {
    if (!Types.ObjectId.isValid(sosId)) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'SOS alert not found.');
    }
    const alert = await this.sosAlerts.findById(new Types.ObjectId(sosId)).exec();
    if (!alert) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'SOS alert not found.');
    }
    if ((alert as any)._id) {
      (alert as any).id = typeof (alert as any)._id.toHexString === 'function' ? (alert as any)._id.toHexString() : (alert as any)._id;
      (alert as any).alertId = typeof (alert as any)._id.toHexString === 'function' ? (alert as any)._id.toHexString() : (alert as any)._id;
    }
    return alert as any;
  }

  // ===== APPROVER LEVELS L1, L2, L3 =====

  /**
   * Marks a new alert as following the levels and says who L1 is. Returns nothing when no levels
   * are set up, or L1 is empty, so that everybody who can see SOS is told, as without levels.
   * Never fails: an SOS is told even when the choice cannot be read.
   */
  private async startLevels(alertId: Types.ObjectId): Promise<{ sosStaffIds?: string[] }> {
    if (!this.approvers) return {};
    try {
      const [first, second, third] = await Promise.all([
        this.approvers.chosen('sosL1'),
        this.approvers.chosen('sosL2'),
        this.approvers.chosen('sosL3'),
      ]);
      if (first.length + second.length + third.length === 0) return {};
      await this.sosAlerts.updateOne({ _id: alertId }, { $addToSet: { notifiedLevels: 1 } });
      return first.length > 0 ? { sosStaffIds: first.map((p) => p._id.toHexString()) } : {};
    } catch (error) {
      this.logger.warn(`SOS levels could not be read: ${error instanceof Error ? error.message : 'error'}`);
      return {};
    }
  }

  /** Tells L2 and then L3 about alerts that still nobody acknowledged. Each level once. */
  async tellNextLevels(
    now = new Date(),
    minutes?: { acknowledgeMinutes: number; escalateMinutes: number },
  ): Promise<number> {
    if (!this.approvers) return 0;
    const timing = minutes ?? (await this.levelMinutes());
    const unanswered = {
      // An alert nobody acknowledged is also moved to ESCALATED by the check below
      status: { $in: ['TRIGGERED', 'ESCALATED'] as SosStatus[] },
      acknowledgedAt: { $exists: false },
    };
    let told = 0;
    for (const { level, kind, minutes } of sosLaterLevels(timing.acknowledgeMinutes, timing.escalateMinutes)) {
      const due = await this.sosAlerts
        .find({
          ...unanswered,
          notifiedLevels: { $eq: 1, $ne: level },
          createdAt: { $lte: new Date(now.getTime() - minutes * 60_000) },
        })
        .exec();
      for (const alert of due) {
        // Claimed first, so two workers never tell the same level twice
        const claimed = await this.sosAlerts.findOneAndUpdate(
          { _id: alert._id, ...unanswered, notifiedLevels: { $ne: level } },
          { $addToSet: { notifiedLevels: level } },
          { new: true },
        ).exec();
        if (!claimed) continue;
        const people = await this.approvers.chosen(kind);
        if (people.length === 0) continue;
        this.routeDomainEvent('sos.level-alert', {
          ...(await this.eventDetails(claimed)),
          level,
          minutes,
          sosStaffIds: people.map((p) => p._id.toHexString()),
        });
        told += 1;
      }
    }
    return told;
  }

  /** The acknowledge and escalate times from Safety settings, or the defaults. */
  private async levelMinutes(): Promise<{ acknowledgeMinutes: number; escalateMinutes: number }> {
    const doc = this.safetySettings
      ? await this.safetySettings.findOne({ key: 'global_safety_settings' }).lean<SafetySettings>().exec()
      : null;
    return {
      acknowledgeMinutes: doc?.acknowledgeWithinMinutes ?? DEFAULT_ACKNOWLEDGE_MINUTES,
      escalateMinutes: doc?.escalateAfterMinutes ?? DEFAULT_ESCALATE_MINUTES,
    };
  }

  // ===== BACKGROUND OVERDUE & ESCALATION WORKER CHECK (Item 19) =====

  async escalateOverdueSos(now = new Date()): Promise<{ checked: number; overdue: number; escalated: number }> {
    let acknowledgeMinutes = DEFAULT_ACKNOWLEDGE_MINUTES;
    let escalateMinutes = DEFAULT_ESCALATE_MINUTES;
    let policeNum = '112';
    let safetyTeamContacts: string[] = [];

    if (this.safetySettings) {
      const doc = await this.safetySettings.findOne({ key: 'global_safety_settings' }).lean<SafetySettings>().exec();
      if (doc) {
        acknowledgeMinutes = doc.acknowledgeWithinMinutes ?? DEFAULT_ACKNOWLEDGE_MINUTES;
        escalateMinutes = doc.escalateAfterMinutes ?? DEFAULT_ESCALATE_MINUTES;
        policeNum = doc.policeNumber ?? '112';
        safetyTeamContacts = (doc.safetyTeam ?? []).filter((m) => m.active).map((m) => m.phone);
      }
    }

    try {
      await this.tellNextLevels(now, { acknowledgeMinutes, escalateMinutes });
    } catch (error) {
      // The escalation below still runs
      this.logger.error(`SOS levels check failed: ${error instanceof Error ? error.message : 'error'}`);
    }

    const ackDeadline = new Date(now.getTime() - acknowledgeMinutes * 60 * 1000);
    const escDeadline = new Date(now.getTime() - escalateMinutes * 60 * 1000);

    const toEscalate = await this.sosAlerts.find({
      status: { $in: ['TRIGGERED', 'ACKNOWLEDGED'] },
      createdAt: { $lte: escDeadline },
    }).exec();

    let escalatedCount = 0;
    for (const alert of toEscalate) {
      if (alert.status !== 'ESCALATED') {
        alert.status = 'ESCALATED';
        alert.escalatedAt = now;
        alert.escalatedTo = `Police (${policeNum}) & Safety Team`;
        await alert.save();
        escalatedCount++;

        const payload = {
          alertId: alert._id.toHexString(),
          alertNumber: alert.alertNumber,
          status: 'ESCALATED',
          policeNumber: policeNum,
          safetyTeamContacts,
        };
        this.livePublisher.toStaff('sos.updated', payload);
        const escalated = { ...(await this.eventDetails(alert)), ...payload };
        this.routeDomainEvent('sos.escalated', escalated);
        await this.tellSafetyTeam(escalated);
      }
    }

    const toOverdue = await this.sosAlerts.find({
      status: 'TRIGGERED',
      createdAt: { $lte: ackDeadline },
    }).exec();

    let overdueCount = 0;
    for (const alert of toOverdue) {
      overdueCount++;
      this.livePublisher.toStaff('sos.overdue', {
        alertId: alert._id.toHexString(),
        alertNumber: alert.alertNumber,
      });
    }

    return {
      checked: toEscalate.length + toOverdue.length,
      overdue: overdueCount,
      escalated: escalatedCount,
    };
  }

  // ===== EMERGENCY CONTACTS =====

  async getContacts(customerId: string): Promise<EmergencyContact[]> {
    if (!Types.ObjectId.isValid(customerId)) return [];
    return this.contacts.find({ customerId: new Types.ObjectId(customerId) }).lean<EmergencyContact[]>().exec();
  }

  async addContact(
    customerId: string,
    input: EmergencyContactInput,
    actor?: AuthenticatedUserActor,
  ): Promise<EmergencyContact> {
    const cOid = new Types.ObjectId(customerId);
    const count = await this.contacts.countDocuments({ customerId: cOid });
    if (count >= 5) {
      throw new ApiException('VALIDATION_FAILED', 'You can save at most 5 emergency contacts.');
    }

    const contact = await this.contacts.create({
      customerId: cOid,
      name: input.name.trim(),
      phone: input.phone.trim(),
      relationship: input.relationship.trim(),
      isPrimary: input.isPrimary ?? (count === 0),
    });

    if (this.auditedChanges && actor) {
      void this.auditedChanges
        .recordAudit({
          actor,
          action: 'safety.contact.added',
          entityType: 'emergency_contact',
          entityId: contact._id,
          before: {},
          after: {
            customerId,
            contactName: contact.name,
            contactPhone: contact.phone,
          },
        })
        .catch(() => {});
    }

    return contact;
  }

  async deleteContact(
    customerId: string,
    contactId: string,
    actor?: AuthenticatedUserActor,
  ): Promise<{ success: boolean }> {
    if (!Types.ObjectId.isValid(contactId)) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Contact not found.');
    }
    const cId = new Types.ObjectId(contactId);
    const existing = await this.contacts
      .findOne({
        _id: cId,
        customerId: new Types.ObjectId(customerId),
      })
      .lean<EmergencyContact>()
      .exec();
    if (!existing) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Contact not found.');
    }

    await this.contacts.deleteOne({ _id: cId });

    if (this.auditedChanges && actor) {
      void this.auditedChanges
        .recordAudit({
          actor,
          action: 'safety.contact.deleted',
          entityType: 'emergency_contact',
          entityId: cId,
          before: { name: existing.name, phone: existing.phone },
          after: {},
        })
        .catch(() => {});
    }

    return { success: true };
  }

  /**
   * The bus's last position on this trip, for an alert whose phone reported none. Always says that
   * it is the bus and how old it is, so nobody takes it for where the person is now.
   */
  private async busLocation(tripId: Types.ObjectId | undefined, now = new Date()): Promise<string | undefined> {
    if (!tripId) return undefined;
    try {
      const position = await this.trips.db
        .collection<{ tripId: Types.ObjectId; latitude?: number; longitude?: number; recordedAt?: Date }>('live_tracking')
        .findOne({ tripId }, { projection: { latitude: 1, longitude: 1, recordedAt: 1 } });
      if (!position || !Number.isFinite(position.latitude) || !Number.isFinite(position.longitude)) return undefined;
      const recordedAt = position.recordedAt ? new Date(position.recordedAt) : undefined;
      if (!recordedAt || Number.isNaN(recordedAt.getTime())) return undefined;
      const link = `https://maps.google.com/?q=${position.latitude},${position.longitude}`;
      return `${link} (bus location, ${ageInWords(recordedAt, now)})`;
    } catch (error) {
      this.logger.warn(`Could not read the bus position: ${error instanceof Error ? error.message : 'error'}`);
      return undefined;
    }
  }

  /** What the notification rules read. Never fails: an SOS is told even with parts missing. */
  private async eventDetails(alert: SosAlert & { _id?: Types.ObjectId }): Promise<Record<string, unknown>> {
    let route = '';
    // The driver's sign-in account (the trip holds the crew record's id), name and phone
    let driver: Record<string, string> = {};
    try {
      const trip = alert.tripId ? await this.trips.findById(alert.tripId).lean<Trip>().exec() : null;
      route = trip?.route ?? '';
      driver = await driverFactsOfTrip(this.trips.db, trip);
    } catch (error) {
      this.logger.warn(`Could not read the SOS trip: ${error instanceof Error ? error.message : 'error'}`);
    }
    const located = alert.latitude !== undefined && alert.longitude !== undefined;
    const id = alert._id?.toString();
    return {
      sosId: id,
      alertNumber: alert.alertNumber,
      raisedBy: alert.raisedBy,
      raisedById: alert.raisedById?.toString(),
      raisedByName: alert.raisedByName,
      customerName: alert.raisedByName,
      contactName: alert.raisedByName,
      contactPhone: alert.contactPhone,
      operatorId: alert.operatorId?.toString(),
      ...driver,
      tripId: alert.tripId?.toString(),
      ...(alert.pnr ? { pnr: alert.pnr } : {}),
      route,
      busRegistration: alert.busRegistration ?? '',
      note: alert.reason ?? '',
      // The place the phone reported, else where the bus last was; never a made-up place
      trackingUrl: located
        ? `https://maps.google.com/?q=${alert.latitude},${alert.longitude}`
        : ((await this.busLocation(alert.tripId)) ?? 'not available'),
    };
  }

  /**
   * The safety team's own phones (and emails) get the alert, one event per member so each is sent
   * and retried on its own. Never fails: an SOS is told even when the settings cannot be read.
   */
  private async tellSafetyTeam(details: Record<string, unknown>): Promise<void> {
    if (!this.safetySettings) return;
    try {
      const doc = await this.safetySettings
        .findOne({ key: 'global_safety_settings' })
        .lean<SafetySettings>()
        .exec();
      for (const member of (doc?.safetyTeam ?? []).filter((m) => m.active && m.phone)) {
        const digits = member.phone.replace(/\D/g, '');
        this.routeDomainEvent('sos.team-alert', {
          ...details,
          safetyMemberName: member.name,
          safetyMemberPhone: member.phone.trim().startsWith('+') ? member.phone.trim() : `+91${digits}`,
          ...(member.email ? { safetyMemberEmail: member.email } : {}),
        });
      }
    } catch (error) {
      this.logger.warn(`The safety team could not be told: ${error instanceof Error ? error.message : 'error'}`);
    }
  }

  private async tellRaiser(alert: SosAlert & { _id?: Types.ObjectId }, status: SosStatus): Promise<void> {
    const labels: Partial<Record<SosStatus, string>> = {
      ACKNOWLEDGED: 'acknowledged',
      ESCALATED: 'escalated',
      RESOLVED: 'resolved',
      FALSE_ALARM: 'closed as a false alarm',
    };
    // An older alert may be saved without the customer's phone
    const phones = await missingCustomerPhones(this.trips.db, [alert]);
    const phone = phones.get(String(alert._id));
    this.routeDomainEvent('sos.updated', {
      ...(await this.eventDetails(alert)),
      ...(phone ? { contactPhone: phone } : {}),
      status,
      statusLabel: labels[status] ?? status.toLowerCase(),
    });
  }

  /**
   * Hands the event to the router. An SOS is not on the outbox, so a failed delivery is tried again
   * here (after 15 seconds and 2 minutes) with the same event id: what already went out is not sent
   * twice.
   */
  private routeDomainEvent(eventType: string, payload: Record<string, unknown>) {
    if (!this.eventRouter) {
      this.logger.error(`No event router: nobody was told about ${eventType}`);
      return;
    }
    const router = this.eventRouter;
    const message = {
      eventId: new Types.ObjectId().toHexString(),
      type: eventType,
      occurredAt: new Date().toISOString(),
      payload,
      aggregateType: 'sos',
      aggregateId: (payload.sosId as string) ?? '',
    };
    const delays = [15_000, 120_000];
    const attempt = (number: number): void => {
      const failed = (err: unknown) => {
        this.logger.warn(`Failed to dispatch router event ${eventType} (try ${number + 1}): ${String(err)}`);
        const delay = delays[number];
        if (delay === undefined) return;
        setTimeout(() => attempt(number + 1), delay).unref();
      };
      try {
        void Promise.resolve(router.handle(message)).catch(failed);
      } catch (err) {
        failed(err);
      }
    };
    attempt(0);
  }
}
