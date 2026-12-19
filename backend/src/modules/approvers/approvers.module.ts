import { Module } from '@nestjs/common';
import { MongooseModule } from '@nestjs/mongoose';
import { RbacModule } from '../rbac/rbac.module';
import { UsersModule } from '../users/users.module';
import {
  ApproverDirectory,
  NOTIFICATION_APPROVERS_MODEL,
  notificationApproversSchema,
} from './approver_directory.service';

/** Read by the notification handlers and the SOS service to know who to tell. */
@Module({
  imports: [
    MongooseModule.forFeature([
      { name: NOTIFICATION_APPROVERS_MODEL, schema: notificationApproversSchema },
    ]),
    RbacModule,
    UsersModule,
  ],
  providers: [ApproverDirectory],
  exports: [ApproverDirectory, MongooseModule],
})
export class ApproversModule {}
