import { Logger } from '@nestjs/common';
import mongoose, { type Connection, Types } from 'mongoose';
import { USER_MODEL, userSchema } from '../../modules/users/schemas/user.schema';
import { IndexBootstrapService } from '../index-bootstrap.service';
import { migrateUserIdentityIndexes } from '../migrations/user-identity-indexes.migration';

/*
 * The users identity index migration on a scratch database with existing data, built the way
 * databases were before it (single-field unique indexes). Only ever a database whose name ends
 * in _test; it is dropped at the end.
 */
const BASE_URI = process.env.MONGODB_URI ?? 'mongodb://localhost:27017/abra_travels_test?directConnection=true';
const SCRATCH = `abra_identity_migration_${new Types.ObjectId().toHexString().slice(-6)}_test`;

function scratchUri(): string {
  const url = new URL(BASE_URI);
  url.pathname = `/${SCRATCH}`;
  return url.toString();
}

const LEGACY = ['email', 'phone', 'firebaseUid', 'googleFirebaseUid', 'appleFirebaseUid'];

function account(fields: Record<string, unknown>) {
  return {
    userType: 'CUSTOMER',
    status: 'ACTIVE',
    roleIds: [],
    dataScope: { type: 'OWN_RECORDS', operatorIds: [] },
    permissionVersion: 1,
    mfa: { enabled: false, recoveryCodeHashes: [] },
    preferredLanguage: 'en',
    ...fields,
  };
}

describe('Migration e2e: users identity indexes per account kind', () => {
  let connection: Connection;

  beforeAll(async () => {
    Logger.overrideLogger(false);
    if (!/_test$/.test(SCRATCH)) throw new Error('Scratch database must end in _test');
    connection = await mongoose.createConnection(scratchUri(), { autoIndex: false }).asPromise();
    const users = connection.db!.collection('users');
    // The database as it was before: the old indexes and data they allowed
    for (const field of LEGACY) {
      await users.createIndex(
        { [field]: 1 },
        { unique: true, partialFilterExpression: { [field]: { $type: 'string' } } },
      );
    }
    await users.insertMany([
      account({ phone: '+919800000001', email: 'a@example.test', userType: 'CUSTOMER' }),
      account({ phone: '+919800000002', email: 'b@example.test', userType: 'DRIVER' }),
      account({ phone: '+919800000003', email: 'c@example.test', userType: 'STAFF' }),
      account({ phone: '+919800000004', userType: 'CUSTOMER', status: 'DEACTIVATED' }),
      account({ googleFirebaseUid: 'g-1', firebaseUid: 'g-1', email: 'g@example.test' }),
    ]);
  }, 60_000);

  afterAll(async () => {
    if (connection) {
      if (/_test$/.test(connection.name)) await connection.dropDatabase();
      await connection.close();
    }
  }, 60_000);

  async function indexNames(): Promise<string[]> {
    return (await connection.db!.collection('users').indexes()).map((index) => String(index.name));
  }

  it('start-up does not create the new indexes while the old ones exist', async () => {
    connection.model(USER_MODEL, userSchema);
    await new IndexBootstrapService(connection).ensureIndexes();
    const names = await indexNames();
    expect(names).toEqual(expect.arrayContaining(['email_1', 'phone_1', 'operatorId_1_status_1']));
    expect(names).not.toContain('email_1_userType_1');
    expect(names).not.toContain('phone_1_userType_1');
  });

  it('a dry run reports and changes nothing', async () => {
    const before = await indexNames();
    const report = await migrateUserIdentityIndexes(connection.db!, { apply: false });
    expect(report.status).toBe('READY');
    expect(report.toCreate).toHaveLength(5);
    expect(report.toDrop).toEqual(LEGACY.map((field) => `${field}_1`));
    expect(await indexNames()).toEqual(before);
  });

  it('stops with a clear report when existing data would break a new index', async () => {
    const users = connection.db!.collection('users');
    // A duplicate the new rule forbids: only possible where the old index is missing
    await users.dropIndex('email_1');
    const dupes = await users.insertMany([
      account({ email: 'dup@example.test', userType: 'OPERATOR_STAFF' }),
      account({ email: 'dup@example.test', userType: 'OPERATOR_STAFF' }),
    ]);
    const before = await indexNames();

    const report = await migrateUserIdentityIndexes(connection.db!, { apply: true });

    expect(report.status).toBe('BLOCKED');
    expect(report.duplicates).toEqual([
      {
        field: 'email',
        value: 'dup@example.test',
        userType: 'OPERATOR_STAFF',
        accountIds: Object.values(dupes.insertedIds).map(String),
      },
    ]);
    // Nothing was changed
    expect(await indexNames()).toEqual(before);

    // The owner fixes the data (here: one of the two is deleted), then runs it again
    await users.updateOne({ _id: dupes.insertedIds[1] }, { $set: { status: 'DEACTIVATED' } });
  });

  it('applies: new per-kind indexes created, old ones dropped, data untouched', async () => {
    const users = connection.db!.collection('users');
    const countBefore = await users.countDocuments();

    const report = await migrateUserIdentityIndexes(connection.db!, { apply: true });

    expect(report.status).toBe('DONE');
    const indexes = await users.indexes();
    const names = indexes.map((index) => String(index.name));
    for (const field of LEGACY) {
      expect(names).not.toContain(`${field}_1`);
      const created = indexes.find((index) => index.name === `${field}_1_userType_1`);
      expect(created).toMatchObject({
        key: { [field]: 1, userType: 1 },
        unique: true,
        partialFilterExpression: {
          [field]: { $type: 'string' },
          status: { $in: ['ACTIVE', 'INVITED', 'SUSPENDED'] },
        },
      });
    }
    expect(await users.countDocuments()).toBe(countBefore);
  });

  it('is idempotent and start-up then has nothing to add', async () => {
    const again = await migrateUserIdentityIndexes(connection.db!, { apply: true });
    expect(again.status).toBe('ALREADY_DONE');
    const report = await new IndexBootstrapService(connection).ensureIndexes();
    expect(report.undeclaredIndexes).toEqual({});
  });

  it('after it, the rules are per kind and ignore deleted accounts', async () => {
    const users = connection.db!.collection('users');
    // Same phone as the customer, as a driver: allowed
    await users.insertOne(account({ phone: '+919800000001', userType: 'DRIVER' }));
    // Same phone as the customer, as a customer: refused
    await expect(
      users.insertOne(account({ phone: '+919800000001', userType: 'CUSTOMER' })),
    ).rejects.toMatchObject({ code: 11000 });
    // The deleted customer's phone is free for a new customer
    await users.insertOne(account({ phone: '+919800000004', userType: 'CUSTOMER' }));
    // The same Google login for an operator account: allowed
    await users.insertOne(
      account({ googleFirebaseUid: 'g-1', firebaseUid: 'g-1', userType: 'OPERATOR_STAFF' }),
    );
  });
});
