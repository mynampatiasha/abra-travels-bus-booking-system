import mongoose from 'mongoose';
import {
  migrateUserIdentityIndexes,
  type UserIdentityMigrationReport,
} from './database/migrations/user-identity-indexes.migration';

/**
 * One email / phone / Google or Apple sign-in per account kind: swaps the unique indexes of
 * `users` (see database/migrations/user-identity-indexes.migration.ts).
 *
 *   node dist/migrate-user-identity-indexes --uri "<MongoDB connection string with database>"
 *   node dist/migrate-user-identity-indexes --uri "<...>" --apply
 *
 * Without --apply it only reports what it would do (nothing is changed). The database is only
 * the one named in --uri: no .env file is read, so it cannot pick another database by accident.
 * Exit code 0: done, already done or ready; 2: stopped (duplicates or other problems, nothing
 * changed); 1: failed.
 */

function argument(name: string): string | undefined {
  const index = process.argv.indexOf(name);
  return index >= 0 ? process.argv[index + 1] : undefined;
}

/** Host and database only: never the user name or password of the connection string. */
function describeTarget(uri: string, database: string): string {
  const hosts = uri.replace(/^mongodb(\+srv)?:\/\//, '').replace(/^[^@/]*@/, '').split('/')[0];
  return `${database} on ${hosts}`;
}

function print(report: UserIdentityMigrationReport, apply: boolean): void {
  const lines: string[] = [`Status: ${report.status}`];
  if (report.toCreate.length > 0) {
    lines.push(`${apply ? 'Created' : 'Would create'}: ${report.toCreate.join(', ')}`);
  }
  if (report.toDrop.length > 0) {
    lines.push(`${apply ? 'Dropped' : 'Would drop'}: ${report.toDrop.join(', ')}`);
  }
  for (const problem of report.problems) lines.push(`Problem: ${problem}`);
  if (report.duplicates.length > 0) {
    lines.push('Accounts of the same kind sharing a value (fix or delete one, then run again):');
    for (const duplicate of report.duplicates) {
      lines.push(
        `  ${duplicate.userType} ${duplicate.field} "${duplicate.value}": ${duplicate.accountIds.join(', ')}`,
      );
    }
  }
  if (report.status === 'READY') lines.push('Nothing was changed. Run again with --apply to apply.');
  if (report.status === 'BLOCKED') lines.push('Nothing was changed.');
  console.log(lines.join('\n'));
}

async function main(): Promise<number> {
  const uri = argument('--uri');
  const apply = process.argv.includes('--apply');
  if (!uri || !/^mongodb(\+srv)?:\/\//.test(uri)) {
    console.error('Give the database: --uri "mongodb://host:27017/<database>?..." [--apply]');
    return 1;
  }
  const connection = await mongoose
    .createConnection(uri, { serverSelectionTimeoutMS: 10_000, autoIndex: false })
    .asPromise();
  try {
    if (!connection.db) throw new Error('No database connection');
    console.log(
      `${apply ? 'APPLY' : 'DRY RUN'}: users identity indexes in ${describeTarget(uri, connection.name)}`,
    );
    const report = await migrateUserIdentityIndexes(connection.db, { apply });
    print(report, apply);
    return report.status === 'BLOCKED' ? 2 : 0;
  } finally {
    await connection.close();
  }
}

main().then(
  (code) => process.exit(code),
  (error: unknown) => {
    console.error(`Migration failed: ${error instanceof Error ? error.message : String(error)}`);
    process.exit(1);
  },
);
