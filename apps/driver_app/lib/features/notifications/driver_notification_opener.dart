import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_notifications/shared_notifications.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/l10n/driver_strings.dart';

import '../../app/providers.dart';
import '../../routing/driver_routes.dart';

/// Single unified helper for opening notifications across the driver app.
/// Used by the notifications list screen, toasts, and tapped push notifications.
abstract final class DriverNotificationOpener {
  /// Opens a [NotificationItem], marking it read and navigating to its destination.
  static Future<void> open(
    BuildContext context,
    NotificationItem item,
  ) async {
    final container = ProviderScope.containerOf(context, listen: false);
    // The live center marks it read on the server and updates the list and badge.
    if (!item.read) {
      unawaited(
        container.read(driverNotificationCenterProvider).markRead(item).catchError((_) {}),
      );
    }

    if (!context.mounted) return;

    final dest = NotificationDestination.fromItem(item);
    await _navigate(context, container, dest, item);
  }

  /// Opens a raw route (e.g. from a push notification).
  static Future<void> openRoute(
    BuildContext context,
    String route,
  ) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final dest = NotificationDestination.fromData(route: route);
    await _navigate(context, container, dest, null);
  }

  static Future<void> _navigate(
    BuildContext context,
    ProviderContainer container,
    NotificationDestination dest,
    NotificationItem? item,
  ) async {
    final l10n = AbraLocalizations.of(context);
    // An SOS on the driver's bus opens what happened and what to do, not just the trip
    if (item != null && item.type.toLowerCase().contains('sos')) {
      await _showSos(context, item);
      return;
    }
    String targetPath = dest.path;

    // Disallow staff / admin / operator-only paths in driver app
    if (targetPath.startsWith('/operators') ||
        targetPath.startsWith('/onboarding') ||
        targetPath.startsWith('/reviews') ||
        targetPath.startsWith('/settlements') ||
        targetPath.startsWith('/staff') ||
        targetPath.startsWith('/refunds') ||
        targetPath.startsWith('/bookings')) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.text(AbraStrings.stateNoPermission)),
        ),
      );
      return;
    }

    // Map destination path for driver app
    if (targetPath.startsWith('/trips/') ||
        targetPath.startsWith('/trip/') ||
        targetPath == '/trips' ||
        targetPath == '/trip') {
      targetPath = DriverRoutes.trip;
    } else if (targetPath.startsWith('/driver-reports') ||
               targetPath.startsWith('/reports') ||
               targetPath == '/reports') {
      targetPath = DriverRoutes.reports;
    } else if (targetPath == '/alerts' ||
        targetPath == '/notifications' ||
        targetPath == '/sos' ||
        targetPath.startsWith('/sos/') ||
        targetPath.startsWith('/my-trips')) {
      targetPath = DriverRoutes.alerts;
    } else if (targetPath == '/dashboard' || targetPath == '/home') {
      targetPath = DriverRoutes.home;
    }

    // Check if the trip or record was deleted / missing
    final tripId = dest.recordId ?? item?.data['tripId'];
    if (tripId != null && tripId.isNotEmpty && tripId.startsWith('missing-')) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.text(AbraStrings.stateNoLongerAvailable)),
        ),
      );
      return;
    }

    if (!context.mounted) return;

    context.go(targetPath);
  }

  static Future<void> _showSos(BuildContext context, NotificationItem item) {
    final l10n = AbraLocalizations.of(context);
    final raised = TimeOfDay.fromDateTime(toIndiaTime(item.createdAt));
    final time = MaterialLocalizations.of(context).formatTimeOfDay(raised);
    const red = Color(0xFFA32D2D);
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: const BoxDecoration(
                  color: red,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: Column(
                  children: [
                    const Icon(Icons.warning_amber_rounded, color: Colors.white, size: 36),
                    const SizedBox(height: 6),
                    Text(
                      l10n.text(DriverStrings.sosAlertTitle),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      l10n.text(DriverStrings.sosAlertSub),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.text(DriverStrings.sosAlertTime, <String, Object?>{'time': time}),
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFAEEDA),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.text(DriverStrings.sosAlertWhatNow),
                            style: const TextStyle(color: Color(0xFF633806), fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          for (final key in const [
                            DriverStrings.sosAlertStep1,
                            DriverStrings.sosAlertStep2,
                            DriverStrings.sosAlertStep3,
                          ])
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(l10n.text(key), style: const TextStyle(color: Color(0xFF633806))),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      l10n.text(DriverStrings.sosAlertTeamAlerted),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFF5F5E5A)),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: red,
                        minimumSize: const Size.fromHeight(52),
                      ),
                      icon: const Icon(Icons.phone_rounded),
                      label: Text(l10n.text(DriverStrings.sosCall112)),
                      onPressed: () => unawaited(launchUrl(Uri(scheme: 'tel', path: '112'))),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                      onPressed: () {
                        Navigator.of(sheet).pop();
                        if (context.mounted) context.go(DriverRoutes.trip);
                      },
                      child: Text(l10n.text(DriverStrings.openTrip)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
