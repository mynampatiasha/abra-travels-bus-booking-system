import { type mongo } from 'mongoose';
import {
  IDENTITY_HOLDING_STATUSES,
  LEGACY_USER_IDENTITY_INDEX_NAMES,
  USER_IDENTITY_INDEXES,
  type UserIdentityIndex,
} from '../../modules/users/schemas/user.schema';

/*
 * Migration: one email / phone / Google or Apple sign-in per account kind (2026-12).
 *
 * Before: users had unique indexes email_1, phone_1, firebaseUid_1, googleFirebaseUid_1 and
 * appleFirebaseUid_1 across every kind and status, so a phone used by a driver could not be a
 * customer, and a deleted account kept its email and phone blocked.
 * After: <field>_1_userType_1, unique per userType, only for accounts that are not deleted
 * (status ACTIVE, INVITED or SUSPENDED), see USER_IDENTITY_INDEXES.
 *
 * Safe to run any number of times:
 *  1. Checks MongoDB is 6.0 or newer (needed for `$in` in a partial index).
 *  2. Checks that no index with a new name or key exists with other settings.
 *  3. Checks the data: two accounts of the same kind (not deleted) with the same value would
 *     break a new index. If there is any, it stops and lists them; nothing is changed.
 *  4. Only with apply: creates the new indexes first (the old ones stay until then, so there is
 *     never a moment without a uniqueness rule), then drops the old ones.
 * No document is changed, ever: only index definitions.
 */

export interface IdentityDuplicate {
  field: string;
  value: string;
  userType: string;
  accountIds: string[];
}

export type UserIdentityMigrationStatus =
  /** Nothing to do: the new indexes are there and the old ones are gone. */
  | 'ALREADY_DONE'
  /** apply: the indexes were changed. */
  | 'DONE'
  /** Dry run: this is what apply would change. */
  | 'READY'
  /** Stopped before changing anything: see duplicates / problems. */
  | 'BLOCKED';

export interface UserIdentityMigrationReport {
  database: string;
  status: UserIdentityMigrationStatus;
  /** New indexes that are missing (dry run) or were created (apply). */
  toCreate: string[];
  /** Old indexes that are present (dry run) or were dropped (apply). */
  toDrop: string[];
  duplicates: IdentityDuplicate[];
  problems: string[];
}

interface ExistingIndex {
  name?: string;
  key?: Record<string, unknown>;
  unique?: boolean;
  partialFilterExpression?: Record<string, unknown>;
}

const sameJson = (a: unknown, b: unknown): boolean => JSON.stringify(a) === JSON.stringify(b);

async function existingIndexes(collection: mongo.Collection): Promise<ExistingIndex[]> {
  try {
    return (await collection.indexes()) as ExistingIndex[];
  } catch (error) {
    if ((error as { code?: number }).code === 26) return []; // no collection yet
    throw error;
  }
}

function majorVersion(version: string): number {
  return Number.parseInt(version.split('.')[0] ?? '0', 10);
}

async function duplicatesFor(
  collection: mongo.Collection,
  index: UserIdentityIndex,
): Promise<IdentityDuplicate[]> {
  const rows = await collection
    .aggregate<{ _id: { value: string; userType: string }; ids: unknown[] }>([
      {
        $match: {
          [index.field]: { $type: 'string' },
          status: { $in: [...IDENTITY_HOLDING_STATUSES] },
        },
      },
      {
        $group: {
          _id: { value: `$${index.field}`, userType: '$userType' },
          ids: { $push: '$_id' },
          count: { $sum: 1 },
        },
      },
      { $match: { count: { $gt: 1 } } },
      { $sort: { '_id.userType': 1, '_id.value': 1 } },
    ])
    .toArray();
  return rows.map((row) => ({
    field: index.field,
    value: row._id.value,
    userType: row._id.userType,
    accountIds: row.ids.map(String),
  }));
}

export async function migrateUserIdentityIndexes(
  db: mongo.Db,
  options: { apply: boolean },
): Promise<UserIdentityMigrationReport> {
  const report: UserIdentityMigrationReport = {
    database: db.databaseName,
    status: 'READY',
    toCreate: [],
    toDrop: [],
    duplicates: [],
    problems: [],
  };

  const info = (await db.admin().serverInfo()) as { version?: string };
  if (majorVersion(info.version ?? '0') < 6) {
    report.problems.push(
      `MongoDB ${info.version ?? 'unknown'} is too old: version 6.0 or newer is needed.`,
    );
    report.status = 'BLOCKED';
    return report;
  }

  const collection = db.collection('users');
  const indexes = await existingIndexes(collection);

  for (const wanted of USER_IDENTITY_INDEXES) {
    const byName = indexes.find((index) => index.name === wanted.name);
    const byKey = indexes.find((index) => sameJson(index.key, wanted.key));
    if (byName) {
      const matches =
        byName.unique === true &&
        sameJson(byName.key, wanted.key) &&
        sameJson(byName.partialFilterExpression, wanted.partialFilterExpression);
      if (!matches) {
        report.problems.push(
          `Index ${wanted.name} exists with other settings; it must be checked by hand.`,
        );
      }
      continue;
    }
    if (byKey) {
      report.problems.push(
        `Index ${String(byKey.name)} has the key of ${wanted.name} with other settings; it must be checked by hand.`,
      );
      continue;
    }
    report.toCreate.push(wanted.name);
  }
  report.toDrop = LEGACY_USER_IDENTITY_INDEX_NAMES.filter((name) =>
    indexes.some((index) => index.name === name),
  );

  for (const wanted of USER_IDENTITY_INDEXES) {
    if (!report.toCreate.includes(wanted.name)) continue;
    report.duplicates.push(...(await duplicatesFor(collection, wanted)));
  }

  if (report.problems.length > 0 || report.duplicates.length > 0) {
    report.status = 'BLOCKED';
    return report;
  }
  if (report.toCreate.length === 0 && report.toDrop.length === 0) {
    report.status = 'ALREADY_DONE';
    return report;
  }
  if (!options.apply) return report;

  // New first, old after: uniqueness is enforced at every moment
  for (const wanted of USER_IDENTITY_INDEXES) {
    if (!report.toCreate.includes(wanted.name)) continue;
    await collection.createIndex(wanted.key, {
      name: wanted.name,
      unique: true,
      partialFilterExpression: wanted.partialFilterExpression,
    });
  }
  for (const name of report.toDrop) {
    await collection.dropIndex(name);
  }
  report.status = 'DONE';
  return report;
}
