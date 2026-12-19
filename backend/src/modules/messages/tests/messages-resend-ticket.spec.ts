import { Types } from 'mongoose';
import { MessagesAdminManageService } from '../messages_admin_manage.service';

/* "Send again" of a message with a ticket: the PDF is not stored, so it must be made again. */
async function resend(templateKey: string) {
  const message = {
    _id: new Types.ObjectId(),
    channel: 'WHATSAPP',
    templateKey,
    bookingId: new Types.ObjectId(),
    status: 'SENT',
    attempts: 1,
  };
  const model = { findById: () => ({ lean: () => ({ exec: () => Promise.resolve(message) }) }) };
  let extras: { attachment?: { filename: string } } | undefined;
  const sender = {
    attempt: (_: unknown, given: typeof extras) => {
      extras = given;
      return Promise.resolve({ status: 'SENT', attempts: 2 });
    },
  };
  const changes = { run: () => Promise.resolve() };
  const modules = {
    get: () => ({
      pdfForBooking: () => Promise.resolve({ fileName: 'ticket.pdf', body: Buffer.from('x') }),
    }),
  };
  const service = new MessagesAdminManageService(
    model as never,
    sender as never,
    changes as never,
    modules as never,
  );
  await service.resend({} as never, message._id.toHexString(), {} as never);
  return extras;
}

describe('resending a message', () => {
  it('makes the ticket PDF again for a booking confirmation', async () => {
    expect((await resend('booking_confirmed'))?.attachment?.filename).toBe('ticket.pdf');
  });

  it('adds no file to a message that never had one', async () => {
    expect(await resend('booking_cancelled')).toEqual({});
  });
});
