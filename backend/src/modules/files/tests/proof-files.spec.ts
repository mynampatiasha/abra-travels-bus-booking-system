import { Readable } from 'node:stream';
import { type Model, Types } from 'mongoose';
import { ApiException } from '../../../common/errors/api-exception';
import { type AuthenticatedUserActor } from '../../../common/request-context/request-actor';
import { RequestContextService } from '../../../common/request-context/request-context.service';
import {
  MAX_PROOF_BYTES,
  MAX_PROOFS_PER_SUBJECT,
  type ProofFile,
  type ProofFileRecord,
  ProofFileRepository,
  ProofFilesService,
  looksLikeText,
} from '../files_core.service';
import { type FileStorage } from '../storage/file-storage';

function makeActor(overrides: Partial<AuthenticatedUserActor> = {}): AuthenticatedUserActor {
  return {
    actorType: 'USER',
    userId: new Types.ObjectId().toHexString(),
    dataScope: { type: 'ASSIGNED_RECORDS', operatorIds: [] },
    userType: 'DRIVER',
    sessionId: new Types.ObjectId().toHexString(),
    permissionVersion: 1,
    roleIds: [],
    mfaEnrollmentPending: false,
    ...overrides,
  };
}

function idString(value: unknown): string | undefined {
  if (typeof value === 'string') return value;
  if (value instanceof Types.ObjectId) return value.toHexString();
  if (typeof value === 'object' && value !== null && 'toHexString' in value) {
    const fn = (value as { toHexString?: unknown }).toHexString;
    if (typeof fn === 'function') return String(fn.call(value));
  }
  return undefined;
}

function matchesFilter(doc: ProofFileRecord, filter: Record<string, unknown>): boolean {
  for (const [key, condition] of Object.entries(filter)) {
    if (key === '$and' && Array.isArray(condition)) {
      if (!condition.every((sub) => matchesFilter(doc, sub as Record<string, unknown>))) {
        return false;
      }
      continue;
    }

    const fieldValue = (doc as unknown as Record<string, unknown>)[key];

    if (key === 'sharedWith' && Array.isArray(fieldValue)) {
      const target = idString(condition);
      if (!target || !fieldValue.some((entry) => idString(entry) === target)) return false;
      continue;
    }

    if (
      typeof condition === 'object' &&
      condition !== null &&
      '$in' in condition &&
      Array.isArray((condition as { $in: unknown[] }).$in)
    ) {
      const allowed = (condition as { $in: unknown[] }).$in.map(idString);
      const actual = idString(fieldValue);
      if (!actual || !allowed.includes(actual)) return false;
      continue;
    }

    const expected = idString(condition);
    const actual = idString(fieldValue);
    if (expected !== undefined || actual !== undefined) {
      if (expected !== actual) return false;
    } else if (fieldValue !== condition) {
      return false;
    }
  }
  return true;
}

function createMockProofModel(store: ProofFileRecord[]): Model<ProofFile> {
  function MockModel(this: Record<string, unknown>, data: Partial<ProofFile>) {
    const record: ProofFileRecord = {
      _id: new Types.ObjectId(),
      createdAt: new Date(),
      updatedAt: new Date(),
      ...(data as ProofFile),
      sharedWith: data.sharedWith ?? [],
    };
    this.save = jest.fn(async () => {
      store.push(record);
      return this;
    });
    this.toObject = jest.fn(() => record);
  }

  MockModel.findOne = jest.fn((filter: Record<string, unknown>) => ({
    lean: () => ({
      exec: async () => store.find((doc) => matchesFilter(doc, filter)) ?? null,
    }),
  }));

  MockModel.find = jest.fn((filter: Record<string, unknown>) => ({
    sort: () => ({
      lean: () => ({
        exec: async () => store.filter((doc) => matchesFilter(doc, filter)),
      }),
    }),
    lean: () => ({
      exec: async () => store.filter((doc) => matchesFilter(doc, filter)),
    }),
  }));

  return MockModel as unknown as Model<ProofFile>;
}

function createMockStorage(): FileStorage {
  const blobs = new Map<string, Buffer>();
  return {
    put: jest.fn(async (key: string, body: Buffer) => {
      blobs.set(key, body);
    }),
    open: jest.fn(async (key: string) => {
      const data = blobs.get(key);
      if (!data) throw new Error(`Missing blob ${key}`);
      return Readable.from([data]);
    }),
    remove: jest.fn(async (key: string) => {
      blobs.delete(key);
    }),
  };
}

const JPEG_SAMPLE = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46]);

function makeJpegFile(originalname = 'odometer.jpg') {
  return {
    originalname,
    mimetype: 'image/jpeg',
    size: JPEG_SAMPLE.length,
    buffer: JPEG_SAMPLE,
  };
}

function runAs<T>(actor: AuthenticatedUserActor, fn: () => Promise<T>): Promise<T> {
  return RequestContextService.runWithActor(actor, fn, 'test-req');
}

describe('Proof file rules', () => {
  it('are the ones of the demos: 5 files, 600 KB each', () => {
    expect(MAX_PROOFS_PER_SUBJECT).toBe(5);
    expect(MAX_PROOF_BYTES).toBe(600 * 1024);
  });

  describe('a text file', () => {
    it('is plain readable text, including Telugu, Hindi and line breaks', () => {
      expect(looksLikeText(Buffer.from('Bus broke down.\r\nరెండు గంటలు ఆలస్యం\tOK', 'utf8'))).toBe(
        true,
      );
      expect(looksLikeText(Buffer.from('नमस्ते', 'utf8'))).toBe(true);
    });

    it('is not binary: a zero byte, bad UTF-8 or control characters', () => {
      expect(looksLikeText(Buffer.from([0x68, 0x00, 0x69]))).toBe(false);
      expect(looksLikeText(Buffer.from([0xff, 0xfe, 0xfd]))).toBe(false);
      expect(looksLikeText(Buffer.from('abc\u0007def', 'utf8'))).toBe(false);
    });
  });
});

describe('ProofFileRepository & ProofFilesService data scope', () => {
  let store: ProofFileRecord[];
  let repository: ProofFileRepository;
  let service: ProofFilesService;

  beforeEach(() => {
    store = [];
    repository = new ProofFileRepository(createMockProofModel(store));
    service = new ProofFilesService(repository, createMockStorage());
  });

  it('allows a driver to upload and open their own photo', async () => {
    const operatorId = new Types.ObjectId().toHexString();
    const driver = makeActor({
      userType: 'DRIVER',
      dataScope: { type: 'ASSIGNED_RECORDS', operatorIds: [] },
      operatorId,
    });

    const uploaded = await runAs(driver, () => service.upload(driver, makeJpegFile()));
    expect(uploaded.originalName).toBe('odometer.jpg');
    expect(store).toHaveLength(1);
    expect(store[0]!.uploadedBy.toHexString()).toBe(driver.userId);
    expect(store[0]!.operatorId?.toHexString()).toBe(operatorId);

    const opened = await runAs(driver, () => service.open(driver, uploaded.id));
    expect(opened.file._id.toHexString()).toBe(uploaded.id);
  });

  it('allows a conductor (ASSIGNED_RECORDS) to upload and open their own photo', async () => {
    const conductor = makeActor({
      userType: 'DRIVER',
      dataScope: { type: 'ASSIGNED_RECORDS', operatorIds: [] },
      operatorId: new Types.ObjectId().toHexString(),
    });

    const uploaded = await runAs(conductor, () => service.upload(conductor, makeJpegFile('check.jpg')));
    const opened = await runAs(conductor, () => service.open(conductor, uploaded.id));
    expect(opened.file._id.toHexString()).toBe(uploaded.id);
  });

  it("prevents a driver from opening another driver's photo unless shared", async () => {
    const operatorId = new Types.ObjectId().toHexString();
    const driverA = makeActor({
      userType: 'DRIVER',
      dataScope: { type: 'ASSIGNED_RECORDS', operatorIds: [] },
      operatorId,
    });
    const driverB = makeActor({
      userType: 'DRIVER',
      dataScope: { type: 'ASSIGNED_RECORDS', operatorIds: [] },
      operatorId,
    });

    const uploaded = await runAs(driverA, () => service.upload(driverA, makeJpegFile()));

    await expect(runAs(driverB, () => service.open(driverB, uploaded.id))).rejects.toThrow(
      ApiException,
    );

    // Sharing with driverB lets them open it via findShared()
    store[0]!.sharedWith.push(new Types.ObjectId(driverB.userId));
    const sharedOpen = await runAs(driverB, () => service.open(driverB, uploaded.id));
    expect(sharedOpen.file._id.toHexString()).toBe(uploaded.id);
  });

  it('prevents a driver from saving a file with someone else as uploadedBy', async () => {
    const driver = makeActor({
      userType: 'DRIVER',
      dataScope: { type: 'ASSIGNED_RECORDS', operatorIds: [] },
    });
    const someoneElse = new Types.ObjectId();

    await expect(
      runAs(driver, () =>
        repository.insertOne({
          uploadedBy: someoneElse,
          originalName: 'fake.jpg',
          mimeType: 'image/jpeg',
          sizeBytes: 10,
          sha256: '0'.repeat(64),
          storageKey: 'proofs/fake.jpg',
          sharedWith: [],
        }),
      ),
    ).rejects.toMatchObject({
      code: 'PERMISSION_DENIED',
    });
    expect(store).toHaveLength(0);
  });

  it('keeps existing behavior for staff, operator, and customer', async () => {
    const operatorAId = new Types.ObjectId().toHexString();
    const operatorBId = new Types.ObjectId().toHexString();

    const driverA = makeActor({
      userType: 'DRIVER',
      dataScope: { type: 'ASSIGNED_RECORDS', operatorIds: [] },
      operatorId: operatorAId,
    });
    const staff = makeActor({
      userType: 'STAFF',
      dataScope: { type: 'ALL', operatorIds: [] },
    });
    const operatorA = makeActor({
      userType: 'OPERATOR_STAFF',
      dataScope: { type: 'OWN_OPERATOR', operatorIds: [operatorAId] },
      operatorId: operatorAId,
    });
    const operatorB = makeActor({
      userType: 'OPERATOR_STAFF',
      dataScope: { type: 'OWN_OPERATOR', operatorIds: [operatorBId] },
      operatorId: operatorBId,
    });
    const customerA = makeActor({
      userType: 'CUSTOMER',
      dataScope: { type: 'OWN_RECORDS', operatorIds: [] },
    });
    const customerB = makeActor({
      userType: 'CUSTOMER',
      dataScope: { type: 'OWN_RECORDS', operatorIds: [] },
    });

    const driverPhoto = await runAs(driverA, () => service.upload(driverA, makeJpegFile()));
    const customerPhoto = await runAs(customerA, () =>
      service.upload(customerA, makeJpegFile('ticket.jpg')),
    );

    // Staff can open all
    expect((await runAs(staff, () => service.open(staff, driverPhoto.id))).file._id.toHexString()).toBe(
      driverPhoto.id,
    );
    expect((await runAs(staff, () => service.open(staff, customerPhoto.id))).file._id.toHexString()).toBe(
      customerPhoto.id,
    );

    // Operator A can open driver A's photo (same operatorId), Operator B cannot
    expect(
      (await runAs(operatorA, () => service.open(operatorA, driverPhoto.id))).file._id.toHexString(),
    ).toBe(driverPhoto.id);
    await expect(runAs(operatorB, () => service.open(operatorB, driverPhoto.id))).rejects.toThrow(
      ApiException,
    );

    // Operator B cannot insert a proof for Operator A
    await expect(
      runAs(operatorB, () =>
        repository.insertOne({
          uploadedBy: new Types.ObjectId(operatorB.userId),
          operatorId: new Types.ObjectId(operatorAId),
          originalName: 'wrong-op.jpg',
          mimeType: 'image/jpeg',
          sizeBytes: 10,
          sha256: '0'.repeat(64),
          storageKey: 'proofs/wrong-op.jpg',
          sharedWith: [],
        }),
      ),
    ).rejects.toMatchObject({ code: 'PERMISSION_DENIED' });

    // Customer A can open their own, Customer B cannot
    expect(
      (await runAs(customerA, () => service.open(customerA, customerPhoto.id))).file._id.toHexString(),
    ).toBe(customerPhoto.id);
    await expect(runAs(customerB, () => service.open(customerB, customerPhoto.id))).rejects.toThrow(
      ApiException,
    );
  });
});
