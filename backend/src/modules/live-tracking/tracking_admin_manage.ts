import { Controller, Get, Param, Query } from '@nestjs/common';
import { ApiOperation, ApiTags } from '@nestjs/swagger';
import { RequireFeature } from '../feature-flags/flags_admin_manage.service';
import { RequirePermission } from '../rbac/decorators/require-permission.decorator';
import { LiveTrackingCoreService } from './live_tracking_core.service';

@ApiTags('Admin Live Tracking')
@RequireFeature('live_tracking')
@Controller('admin/tracking')
export class TrackingAdminManageController {
  constructor(private readonly trackingService: LiveTrackingCoreService) {}

  @Get('trips')
  @RequirePermission('safety.read')
  @ApiOperation({ summary: 'List live and recent trips for tracking dashboard' })
  async listTrips(
    @Query('status') status?: string,
    @Query('search') search?: string,
    @Query('operatorId') operatorId?: string,
    @Query('routeId') routeId?: string,
    @Query('busType') busType?: string,
  ) {
    return this.trackingService.getAdminTrackingTrips({ status, search, operatorId, routeId, busType });
  }

  @Get('trips/:id')
  @RequirePermission('safety.read')
  @ApiOperation({ summary: 'Get live tracking details for a trip' })
  async getTrip(@Param('id') id: string) {
    return this.trackingService.getTripTracking(id);
  }

  @Get('trips/:id/history')
  @RequirePermission('safety.read')
  @ApiOperation({ summary: 'Get GPS breadcrumb history for trip replay' })
  async getTripHistory(@Param('id') id: string) {
    return this.trackingService.getTripReplay(id);
  }

  @Get('export')
  @RequirePermission('safety.export')
  @ApiOperation({ summary: 'Export live tracking snapshot' })
  async exportTracking(
    @Query('status') status?: string,
    @Query('search') search?: string,
    @Query('operatorId') operatorId?: string,
    @Query('routeId') routeId?: string,
    @Query('busType') busType?: string,
  ) {
    const data = await this.trackingService.getAdminTrackingTrips({ status, search, operatorId, routeId, busType });
    return {
      exportedAt: new Date().toISOString(),
      count: data.length,
      trips: data,
    };
  }
}
