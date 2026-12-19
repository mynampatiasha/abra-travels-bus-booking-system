import { Injectable, Logger } from '@nestjs/common';
import { InjectConnection } from '@nestjs/mongoose';
import { type Connection, type Model, Types } from 'mongoose';
import { type AuthenticatedUserActor } from '../../common/request-context/request-actor';
import { FieldEncryptionService } from '../../common/crypto/field-encryption.service';
import { TransactionRunner } from '../../database/transaction-runner.service';
import { OutboxService } from '../../events/outbox.service';
import { AuditLogService } from '../audit-logs/services/audit-log.service';
import { LivePublisher } from '../realtime/live_updates_channel.service';
import { BankAccountCheckService } from './bank_account_check.service';
import { OPERATOR_MODEL, type Operator } from './schemas/operator.schema';

/**
 * Runs the Razorpay penny drop as soon as an operator saves a bank account, and verifies it
 * without a person when Razorpay says the account is active AND the bank holds the same name.
 * Anything else (no automatic check on this server, still running, inactive, another name, an
 * error) leaves the account PENDING for the bank approver. The payout mode is never changed.
 */

type StoredOperator = Operator & { _id: Types.ObjectId };

const NOTE = 'Verified automatically: Razorpay confirmed the account and the account holder name.';

/** Names as banks write them: upper case, no punctuation, no "M/S" or "Mr" in front. */
export function sameHolderName(typed: string, registered: string | null | undefined): boolean {
  const plain = (name: string) =>
    name
      .toUpperCase()
      .trim()
      .replace(/^(M\/S\.?|MR\.?|MRS\.?|MS\.)\s+/, '')
      .replace(/[^A-Z0-9]/g, '');
  const a = plain(typed);
  return a.length > 0 && a === plain(registered ?? '');
}

@Injectable()
export class BankAutoVerifyService {
  private readonly logger = new Logger(BankAutoVerifyService.name);

  constructor(
    @InjectConnection() private readonly connection: Connection,
    private readonly checks: BankAccountCheckService,
    private readonly encryption: FieldEncryptionService,
    private readonly transactions: TransactionRunner,
    private readonly audit: AuditLogService,
    private readonly outbox: OutboxService,
    private readonly live: LivePublisher,
  ) {}

  private get operators(): Model<Operator> {
    return this.connection.model<Operator>(OPERATOR_MODEL);
  }

  /**
   * @param changedById who saved the account; the audit entry is written against them.
   * @returns true when the account is verified, so no approver needs telling. Never throws: a
   * check that cannot run is a job for a person.
   */
  async tryVerify(operatorId: string, changedById: string | undefined): Promise<boolean> {
    try {
      return await this.verify(operatorId, changedById);
    } catch (error) {
      this.logger.warn(
        { operatorId },
        `Automatic bank check not completed: ${error instanceof Error ? error.message : 'error'}`,
      );
      return false;
    }
  }

  private async verify(operatorId: string, changedById: string | undefined): Promise<boolean> {
    const operator = await this.operators
      .findById(new Types.ObjectId(operatorId))
      .lean<StoredOperator>()
      .exec();
    const bank = operator?.bank;
    if (!operator || !bank) return false;
    if (bank.status !== 'PENDING') return bank.status === 'VERIFIED';
    // The development gateway and an unfinished Razorpay set-up never verify anything
    if (!(await this.checks.availability()).available) return false;

    const sameAccount = {
      _id: operator._id,
      'bank.status': 'PENDING' as const,
      'bank.accountNumberEncrypted': bank.accountNumberEncrypted,
    };
    // A repeat of the same event asks again about the same check: no second Re 1
    let check = bank.gatewayCheck;
    if (!check || check.status === 'PENDING') {
      check = check
        ? await this.checks.refresh(check.validationId)
        : await this.checks.start({
            holderName: bank.holderName,
            accountNumber: this.encryption.decrypt(bank.accountNumberEncrypted),
            ifsc: bank.ifsc,
            contactName: operator.displayName || operator.companyName,
            operatorId,
          });
      await this.operators
        .updateOne(sameAccount, { $set: { 'bank.gatewayCheck': check } })
        .exec();
    }
    if (check.status !== 'ACTIVE' || !sameHolderName(bank.holderName, check.registeredName)) {
      return false;
    }
    if (!changedById) return false;

    const verified = await this.transactions.run(async (session) => {
      const saved = await this.operators
        .findOneAndUpdate(
          sameAccount,
          {
            $set: {
              'bank.status': 'VERIFIED',
              'bank.method': 'PENNY_DROP',
              'bank.verificationNote': NOTE,
              'bank.verifiedAt': new Date(),
            },
          },
          { returnDocument: 'after', session },
        )
        .lean<StoredOperator>()
        .exec();
      if (!saved) return null;
      await this.outbox.record(
        {
          type: 'operator.bank-verified',
          aggregateType: 'operator',
          aggregateId: operatorId,
          payload: { operatorId, companyName: saved.displayName || saved.companyName },
        },
        session,
      );
      await this.audit.record(
        {
          actor: {
            userId: changedById,
            userType: 'OPERATOR_STAFF',
          } as AuthenticatedUserActor,
          actorRoleKeys: [],
          action: 'operator.bank-auto-verified',
          entityType: 'operator',
          entityId: saved._id,
          operatorId: saved._id,
          before: { bankStatus: 'PENDING' },
          after: {
            bankStatus: 'VERIFIED',
            method: 'PENNY_DROP',
            registeredName: check.registeredName,
          },
          reason: NOTE,
        },
        session,
      );
      return saved;
    });
    // Changed again meanwhile: the new account has its own event and its own check
    if (!verified) return false;
    const payload = {
      operatorId,
      bankStatus: 'VERIFIED',
      payoutMode: verified.payoutMode ?? 'MANUAL',
    };
    this.live.toStaff('operator.bank-verified', payload);
    this.live.toOperator(operatorId, 'operator.bank-verified', payload);
    return true;
  }
}
