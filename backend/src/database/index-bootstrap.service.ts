import { Injectable, Logger } from '@nestjs/common';
import { InjectConnection } from '@nestjs/mongoose';
import { type Connection, type Model } from 'mongoose';
import {
  LEGACY_USER_IDENTITY_INDEX_NAMES,
  USER_IDENTITY_INDEXES,
  USER_MODEL,
} from '../modules/users/schemas/user.schema';

export interface IndexBootstrapReport {
  models: string[];
  /** Indexes present in MongoDB but not declared in a schema. Reported, never dropped. */
  undeclaredIndexes: Record<string, string[]>;
}

/**
 * Creates every index declared on the registered Mongoose schemas at start-up
 * (database-architecture.md). Mongoose `autoIndex` is off so this is the single, awaited place
 * where indexes are built.
 *
 * Fail safe: unique indexes are part of the double-booking defence (trip_seat_inventory
 * tripId+seatKey, booking_seats partial tripId+seatKey), so if any index cannot be created —
 * for example existing duplicate data blocks a unique index — start-up fails instead of serving
 * traffic without the guarantee. Indexes are never dropped automatically.
 */
@Injectable()
export class IndexBootstrapService {
  private readonly logger = new Logger(IndexBootstrapService.name);

  constructor(@InjectConnection() private readonly connection: Connection) {}

  async ensureIndexes(): Promise<IndexBootstrapReport> {
    const report: IndexBootstrapReport = { models: [], undeclaredIndexes: {} };

    for (const model of Object.values(this.connection.models)) {
      try {
        const deferred = await this.deferredIndexNames(model);
        if (deferred.length === 0) {
          await model.createIndexes();
        } else {
          // A fresh array: Mongoose consumes the list it is given
          const toCreate = model.schema
            .indexes()
            .filter(([, options]) => !deferred.includes(String(options.name ?? '')));
          if (toCreate.length > 0) {
            // Mongoose's own option (Model.createIndexes → ensureIndexes); not in its typings
            await model.createIndexes({ toCreate } as unknown as Parameters<
              typeof model.createIndexes
            >[0]);
          }
          this.logger.warn(
            { model: model.modelName, indexes: deferred },
            'Indexes waiting for their migration (npm run migrate:user-identity-indexes); not created at start-up',
          );
        }
      } catch (error) {
        const reason = error instanceof Error ? error.message : String(error);
        throw new Error(`Index creation failed for model ${model.modelName}: ${reason}`, {
          cause: error,
        });
      }

      const diff = await model.diffIndexes();
      const toDrop = (diff.toDrop as unknown[]).filter(
        (name): name is string => typeof name === 'string',
      );
      if (toDrop.length > 0) {
        report.undeclaredIndexes[model.modelName] = toDrop;
        this.logger.warn(
          { model: model.modelName, indexes: toDrop },
          'Indexes exist in MongoDB but are not declared in the schema (left in place)',
        );
      }
      report.models.push(model.modelName);
    }

    this.logger.log({ models: report.models.length }, 'MongoDB indexes ensured');
    return report;
  }

  /**
   * Indexes that only their migration may create. The per-account-kind identity indexes of
   * `users` replace older, stricter ones: while an old one is still in the database, the new ones
   * are left to the migration, which checks the data first and swaps them in one go. A new,
   * empty database has no old index and gets the new ones at once.
   */
  private async deferredIndexNames(model: Model<unknown>): Promise<string[]> {
    if (model.modelName !== USER_MODEL) return [];
    let existing: string[];
    try {
      const indexes = (await model.collection.indexes()) as Array<{ name?: string }>;
      existing = indexes.map((index) => String(index.name));
    } catch (error) {
      // The collection does not exist yet: nothing old to replace
      if ((error as { codeName?: string; code?: number }).code === 26) return [];
      if ((error as { codeName?: string }).codeName === 'NamespaceNotFound') return [];
      throw error;
    }
    const legacyPresent = LEGACY_USER_IDENTITY_INDEX_NAMES.some((name) => existing.includes(name));
    return legacyPresent ? USER_IDENTITY_INDEXES.map((index) => index.name) : [];
  }
}
