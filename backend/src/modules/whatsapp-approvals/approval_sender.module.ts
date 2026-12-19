import { Module } from '@nestjs/common';
import { MongooseModule } from '@nestjs/mongoose';
import { WhatsAppModule } from '../../integrations/whatsapp/whatsapp.module';
import { WhatsAppApprovalSender } from './approval_sender.service';
import { WHATSAPP_APPROVAL_MODEL, whatsAppApprovalSchema } from './approval_store';

/** Sending only: no feature modules here, so the features that notify can import it. */
@Module({
  imports: [
    MongooseModule.forFeature([{ name: WHATSAPP_APPROVAL_MODEL, schema: whatsAppApprovalSchema }]),
    WhatsAppModule,
  ],
  providers: [WhatsAppApprovalSender],
  exports: [WhatsAppApprovalSender, MongooseModule],
})
export class WhatsAppApprovalSenderModule {}
