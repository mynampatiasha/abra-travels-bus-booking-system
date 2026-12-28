import { Module } from '@nestjs/common';
import { MongooseModule } from '@nestjs/mongoose';
import { RateLimitModule } from '../../common/rate-limit/rate-limit.module';
import { BOOKING_MODEL, bookingSchema } from '../bookings/bookings_customer.service';
import { RbacModule } from '../rbac/rbac.module';
import { TRIP_MODEL, tripSchema } from '../trips/schemas/trip.schema';
import {
  RATING_LINK_MODEL,
  RATING_MODEL,
  bookingRatingSchema,
  ratingLinkSchema,
} from './rating.schema';
import {
  BookingsRatingCustomerController,
  RatingsAdminController,
  RatingsClientController,
  RatingsPublicController,
} from './ratings.controllers';
import { RatingsService } from './ratings.service';

@Module({
  imports: [
    MongooseModule.forFeature([
      { name: RATING_MODEL, schema: bookingRatingSchema },
      { name: RATING_LINK_MODEL, schema: ratingLinkSchema },
      { name: BOOKING_MODEL, schema: bookingSchema },
      { name: TRIP_MODEL, schema: tripSchema },
    ]),
    RbacModule,
    RateLimitModule,
  ],
  controllers: [
    BookingsRatingCustomerController,
    RatingsPublicController,
    RatingsClientController,
    RatingsAdminController,
  ],
  providers: [RatingsService],
  exports: [RatingsService],
})
export class RatingsModule {}
