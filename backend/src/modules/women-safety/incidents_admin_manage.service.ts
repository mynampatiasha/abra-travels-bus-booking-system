import { Injectable } from '@nestjs/common';
import { InjectModel } from '@nestjs/mongoose';
import { type Model, Types } from 'mongoose';
import { ApiException } from '../../common/errors/api-exception';
import { type ClientRequestInfo } from '../../common/http/client-request-info';
import { type AuthenticatedUserActor } from '../../common/request-context/request-actor';
import { ProofFilesService } from '../files/files_core.service';
import { AuditedChangeRunner } from '../rbac/services/audited-change.service';
import { TRIP_MODEL, type Trip } from '../trips/schemas/trip.schema';
import { findTripIdByCodeOrId, tripLabels } from '../trips/trip_labels';
import {
  INCIDENT_MODEL,
  type Incident,
  type IncidentAbout,
  type IncidentCategory,
  type IncidentReporterType,
  type IncidentSeverity,
  type IncidentStatus,
} from './schemas/incident.schema';

export interface CreateIncidentInput {
  tripId?: string;
  bookingId?: string;
  busRegistration?: string;
  reporterType: IncidentReporterType;
  reporterName: string;
  reporterPhone?: string;
  about?: IncidentAbout;
  category: IncidentCategory;
  severity?: IncidentSeverity;
  title: string;
  description: string;
  proofFileIds?: string[];
}

export interface UpdateIncidentInput {
  category?: IncidentCategory;
  severity?: IncidentSeverity;
  status?: IncidentStatus;
  title?: string;
  description?: string;
  resolutionNotes?: string;
  proofFileIds?: string[];
}

@Injectable()
export class IncidentsAdminManageService {
  constructor(
    @InjectModel(INCIDENT_MODEL) private readonly incidents: Model<Incident>,
    private readonly auditedChanges: AuditedChangeRunner,
    private readonly proofFiles: ProofFilesService,
    @InjectModel(TRIP_MODEL) private readonly trips: Model<Trip>,
  ) {}

  /** Adds the trip code and route people read, so screens never fall back to the trip id. */
  private async withTripLabels<T extends { tripId?: unknown }>(rows: T[]): Promise<Array<T & { tripLabel: string | null }>> {
    const labels = await tripLabels(this.trips, rows.map((r) => (r.tripId ? String(r.tripId) : null)));
    return rows.map((r) => ({ ...r, tripLabel: r.tripId ? (labels.get(String(r.tripId))?.label ?? null) : null }));
  }

  private generateIncidentNumber(): string {
    const year = new Date().getFullYear();
    const rand = Math.floor(1000 + Math.random() * 9000);
    return `INC-${year}-${rand}`;
  }

  async list(filters?: { status?: string; severity?: string; search?: string }, limit = 100): Promise<Incident[]> {
    const query: Record<string, unknown> = {};
    if (filters?.status) query.status = filters.status.toUpperCase();
    if (filters?.severity) query.severity = filters.severity.toUpperCase();
    if (filters?.search) {
      query.$or = [
        { incidentNumber: { $regex: filters.search, $options: 'i' } },
        { title: { $regex: filters.search, $options: 'i' } },
        { reporterName: { $regex: filters.search, $options: 'i' } },
        { busRegistration: { $regex: filters.search, $options: 'i' } },
      ];
    }
    const rows = await this.incidents.find(query).sort({ createdAt: -1 }).limit(limit).lean<Incident[]>().exec();
    return this.withTripLabels(rows);
  }

  async getById(id: string): Promise<Incident> {
    if (!Types.ObjectId.isValid(id)) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Incident not found.');
    }
    const doc = await this.incidents.findById(new Types.ObjectId(id)).lean<Incident>().exec();
    if (!doc) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Incident not found.');
    }
    const [labelled] = await this.withTripLabels([doc]);
    return labelled ?? doc;
  }

  async create(
    actor: AuthenticatedUserActor,
    input: CreateIncidentInput,
    client: ClientRequestInfo,
  ): Promise<Incident> {
    const incidentNumber = this.generateIncidentNumber();
    // People type the trip code they see (TRP-1001); an id still works. A code that matches no trip
    // is refused instead of being dropped without a word.
    const tripId = await findTripIdByCodeOrId(this.trips, input.tripId);
    if (input.tripId?.trim() && !tripId) {
      throw new ApiException('VALIDATION_FAILED', `No trip found with the code ${input.tripId.trim()}.`);
    }

    return this.auditedChanges.run<Incident & { _id: Types.ObjectId }>({
      actor,
      client,
      action: 'safety.incident.created',
      entityType: 'incident',
      before: {},
      apply: async (session) => {
        const created = await this.incidents.create({
          incidentNumber,
          tripId: tripId ?? undefined,
          bookingId: input.bookingId && Types.ObjectId.isValid(input.bookingId) ? new Types.ObjectId(input.bookingId) : undefined,
          busRegistration: input.busRegistration?.trim(),
          reporterType: input.reporterType,
          reporterName: input.reporterName.trim(),
          reporterPhone: input.reporterPhone?.trim() || undefined,
          about: input.about,
          category: input.category,
          severity: input.severity ?? 'MEDIUM',
          status: 'OPEN',
          title: input.title.trim(),
          description: input.description.trim(),
          proofFileIds: input.proofFileIds,
        });

        if (input.proofFileIds && input.proofFileIds.length > 0) {
          await this.proofFiles.attach(
            input.proofFileIds,
            {
              type: 'incident',
              id: created._id,
            },
            session,
          );
        }

        return created as any;
      },
      describe: (rec) => ({ incidentNumber: rec.incidentNumber, category: rec.category, severity: rec.severity }),
    });
  }

  async update(
    actor: AuthenticatedUserActor,
    id: string,
    input: UpdateIncidentInput,
    client: ClientRequestInfo,
  ): Promise<Incident> {
    if (!Types.ObjectId.isValid(id)) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Incident not found.');
    }
    const incidentOid = new Types.ObjectId(id);
    const existing = await this.incidents.findById(incidentOid).lean<Incident & { _id: Types.ObjectId }>().exec();
    if (!existing) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Incident not found.');
    }

    return this.auditedChanges.run<Incident & { _id: Types.ObjectId }>({
      actor,
      client,
      action: 'safety.incident.updated',
      entityType: 'incident',
      before: { status: existing.status, severity: existing.severity },
      apply: async (session) => {
        if (input.proofFileIds && input.proofFileIds.length > 0) {
          await this.proofFiles.attach(
            input.proofFileIds,
            {
              type: 'incident',
              id: incidentOid,
            },
            session,
          );
        }

        const doc = await this.incidents.findById(incidentOid).exec();
        if (!doc) throw new ApiException('RESOURCE_NOT_FOUND', 'Incident not found.');
        if (input.category) doc.category = input.category;
        if (input.severity) doc.severity = input.severity;
        if (input.status) {
          doc.status = input.status;
          if (input.status === 'RESOLVED' || input.status === 'CLOSED') {
            doc.resolvedAt = new Date();
            doc.resolvedBy = new Types.ObjectId(actor.userId);
            doc.resolvedByName = 'Staff';
          }
        }
        if (input.title) doc.title = input.title.trim();
        if (input.description) doc.description = input.description.trim();
        if (input.resolutionNotes) doc.resolutionNotes = input.resolutionNotes.trim();
        if (input.proofFileIds) doc.proofFileIds = input.proofFileIds;
        await doc.save();
        return doc as any;
      },
      describe: (rec) => ({ incidentNumber: rec.incidentNumber, status: rec.status, severity: rec.severity }),
    });
  }

  async delete(
    actor: AuthenticatedUserActor,
    id: string,
    client: ClientRequestInfo,
  ): Promise<{ success: boolean }> {
    if (!Types.ObjectId.isValid(id)) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Incident not found.');
    }
    const incidentOid = new Types.ObjectId(id);
    const existing = await this.incidents.findById(incidentOid).lean<Incident & { _id: Types.ObjectId }>().exec();
    if (!existing) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Incident not found.');
    }

    await this.auditedChanges.run<Incident & { _id: Types.ObjectId }>({
      actor,
      client,
      action: 'safety.incident.deleted',
      entityType: 'incident',
      before: { incidentNumber: existing.incidentNumber },
      apply: async () => {
        const doc = await this.incidents.findById(incidentOid).exec();
        if (!doc) throw new ApiException('RESOURCE_NOT_FOUND', 'Incident not found.');
        doc.isDeleted = true;
        await doc.save();
        return doc as any;
      },
      describe: (rec) => ({ incidentNumber: rec.incidentNumber, isDeleted: true }),
    });

    return { success: true };
  }

  async restore(
    actor: AuthenticatedUserActor,
    id: string,
    client: ClientRequestInfo,
  ): Promise<Incident> {
    if (!Types.ObjectId.isValid(id)) {
      throw new ApiException('RESOURCE_NOT_FOUND', 'Incident not found.');
    }
    const incidentOid = new Types.ObjectId(id);

    return this.auditedChanges.run<Incident & { _id: Types.ObjectId }>({
      actor,
      client,
      action: 'safety.incident.restored',
      entityType: 'incident',
      before: { isDeleted: true },
      apply: async () => {
        const doc = await this.incidents.findById(incidentOid).exec();
        if (!doc) throw new ApiException('RESOURCE_NOT_FOUND', 'Incident not found.');
        doc.isDeleted = false;
        await doc.save();
        return doc as any;
      },
      describe: (rec) => ({ incidentNumber: rec.incidentNumber, isDeleted: false }),
    });
  }

  async exportIncidents(filters?: { status?: string; severity?: string; search?: string }): Promise<{
    exportedAt: string;
    count: number;
    incidents: Incident[];
  }> {
    const list = await this.list(filters, 20_000);
    return {
      exportedAt: new Date().toISOString(),
      count: list.length,
      incidents: list,
    };
  }
}
