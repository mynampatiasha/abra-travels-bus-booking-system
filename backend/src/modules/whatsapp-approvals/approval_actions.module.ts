import { Module } from '@nestjs/common';
import { ApproversModule } from '../approvers/approvers.module';
import { MessagesModule } from '../messages/messages_admin_manage';
import { OnboardingModule } from '../onboarding/onboarding.module';
import { OperatorsAdminModule } from '../operators/operators_admin_manage';
import { RbacModule } from '../rbac/rbac.module';
import { UsersModule } from '../users/users.module';
import { WomenSafetyModule } from '../women-safety/women-safety.module';
import { ApprovalActionsService } from './approval_actions.service';
import { WhatsAppApprovalSenderModule } from './approval_sender.module';

/** Acting on the buttons. Used only by the inbound WhatsApp webhook. */
@Module({
  imports: [
    WhatsAppApprovalSenderModule,
    ApproversModule,
    MessagesModule,
    OnboardingModule,
    OperatorsAdminModule,
    RbacModule,
    UsersModule,
    WomenSafetyModule,
  ],
  providers: [ApprovalActionsService],
  exports: [ApprovalActionsService],
})
export class WhatsAppApprovalActionsModule {}
