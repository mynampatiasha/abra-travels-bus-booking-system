import {
  type BeforeApplicationShutdown,
  Injectable,
  Logger,
  type OnApplicationBootstrap,
} from '@nestjs/common';
import { InjectConnection } from '@nestjs/mongoose';
import { type Connection, type Types } from 'mongoose';
import { TransactionRunner } from '../database/transaction-runner.service';
import { OutboxService } from '../events/outbox.service';
import { recordReminderMessages } from '../modules/partner-webhooks/trip_webhook_events';

const FIRST_CHECK_DELAY_MS = 30_000;
const CHECK_EVERY_MS = 5 * 60_000;
const HOUR_MS = 3_600_000;

/**
 * Each reminder and the hours before departure in which it is due. A booking made later than the
 * window gets no late reminder (the 24-hour one is not sent two hours before the bus leaves).
 */
const WINDOWS = [
  { reminder: '24H', from: 23, to: 24 },
  { reminder: '2H', from: 1, to: 2 },
] as const;

/** Sends the 24-hour and the 2-hour travel reminders (`booking.reminder`, once per booking). */
@Injectable()
export class TripReminderWorker implements OnApplicationBootstrap, BeforeApplicationShutdown {
  private readonly logger = new Logger(TripReminderWorker.name);
  private first: NodeJS.Timeout | undefined;
  private every: NodeJS.Timeout | undefined;

  constructor(
    @InjectConnection() private readonly connection: Connection,
    private readonly transactions: TransactionRunner,
    private readonly outbox: OutboxService,
  ) {}

  onApplicationBootstrap(): void {
    this.first = setTimeout(() => void this.check(), FIRST_CHECK_DELAY_MS);
    this.every = setInterval(() => void this.check(), CHECK_EVERY_MS);
    this.first.unref();
    this.every.unref();
  }

  beforeApplicationShutdown(): void {
    if (this.first) clearTimeout(this.first);
    if (this.every) clearInterval(this.every);
  }

  async check(now = new Date()): Promise<{ recorded: number }> {
    let recorded = 0;
    for (const { reminder, from, to } of WINDOWS) {
      try {
        const trips = await this.connection
          .collection<{ _id: Types.ObjectId }>('trips')
          .find(
            {
              status: { $in: ['SCHEDULED', 'DELAYED', 'BOARDING'] },
              departureAt: {
                $gt: new Date(now.getTime() + from * HOUR_MS),
                $lte: new Date(now.getTime() + to * HOUR_MS),
              },
            },
            { projection: { _id: 1 } },
          )
          .toArray();
        for (const trip of trips) {
          recorded += await this.transactions.run((session) =>
            recordReminderMessages(this.outbox, this.connection, trip._id, reminder, session),
          );
        }
      } catch (error) {
        this.logger.error(
          { reminder, message: error instanceof Error ? error.message : 'unknown' },
          'The travel reminder check failed',
        );
      }
    }
    if (recorded > 0) this.logger.log(`Travel reminders queued: ${recorded}`);
    return { recorded };
  }
}
