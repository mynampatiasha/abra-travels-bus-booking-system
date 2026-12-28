import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_permissions/shared_permissions.dart';

import '../app/providers.dart';
import '../routing/portal_routes.dart';

/// How urgent a number on the side menu is: red needs action now, orange
/// soon, blue is for information (unread notifications).
enum SidebarBadgeSeverity { red, orange, blue }

/// A number shown next to an item of the side menu.
@immutable
class SidebarCountBadge {
  const SidebarCountBadge({required this.count, required this.severity});

  final int count;
  final SidebarBadgeSeverity severity;

  Color get color => switch (severity) {
    SidebarBadgeSeverity.red => const Color(0xFFE5484D),
    SidebarBadgeSeverity.orange => const Color(0xFFF59E0B),
    SidebarBadgeSeverity.blue => const Color(0xFF36BDF5),
  };

  @override
  bool operator ==(Object other) =>
      other is SidebarCountBadge &&
      other.count == count &&
      other.severity == severity;

  @override
  int get hashCode => Object.hash(count, severity);
}

/// Where each number comes from: an "attention" item of GET /client/dashboard,
/// counted by the backend, shown on the menu item with the same badge key.
/// KYC and crew have no count on the server, so they show no number rather
/// than a made-up one.
const Map<String, ({String attention, SidebarBadgeSeverity severity})>
_sources = <String, ({String attention, SidebarBadgeSeverity severity})>{
  // Trips in the next 48 hours without a driver
  'trips': (attention: 'noDriver', severity: SidebarBadgeSeverity.red),
  // Bus documents expiring in 14 days (or expired)
  'buses': (attention: 'papers', severity: SidebarBadgeSeverity.orange),
  // Driver reports waiting for review
  'driverReports': (
    attention: 'reports',
    severity: SidebarBadgeSeverity.orange,
  ),
  // 1-3 star ratings needing follow-up
  'ratings': (attention: 'lowRatings', severity: SidebarBadgeSeverity.orange),
};

/// The page of each badge key, to know which number a visit has seen.
const Map<String, String> _routeOfKey = <String, String>{
  'trips': PortalRoutes.trips,
  'buses': PortalRoutes.buses,
  'driverReports': PortalRoutes.driverReports,
  'bookings': PortalRoutes.bookings,
};

/// The count of each badge key when its page was last opened. A badge is
/// shown again only once the server counts more than that.
final portalSeenBadgeCountsProvider =
    NotifierProvider<PortalSeenBadgeCounts, Map<String, int>>(
      PortalSeenBadgeCounts.new,
    );

class PortalSeenBadgeCounts extends Notifier<Map<String, int>> {
  /// The counts of the last answer from the server, before "seen" is applied.
  Map<String, int> latest = const <String, int>{};

  @override
  Map<String, int> build() => const <String, int>{};

  void markSeen(String key) {
    final count = latest[key];
    if (count == null || state[key] == count) return;
    state = <String, int>{...state, key: count};
  }
}

/// The numbers on the side menu, keyed by badge key. Read again when a
/// notification arrives (the shell invalidates it) and after an action is
/// completed. Counts stay visible until the underlying work is actually done.
/// A dashboard that cannot be read (no permission, before KYC approval,
/// offline) shows no numbers.
final portalSidebarBadgesProvider =
    FutureProvider.autoDispose<Map<String, SidebarCountBadge>>((ref) async {
      final seenNotifier = ref.read(portalSeenBadgeCountsProvider.notifier);
      final access = ref.watch(accessProvider);
      final client = ref.watch(appDependenciesProvider).apiClient;

      final attentionCounts = <String, int>{};
      try {
        final data = (await client.get('client/dashboard')).data;
        final attention = data is Map ? data['attention'] : null;
        if (attention is List) {
          for (final item in attention.whereType<Map<Object?, Object?>>()) {
            final key = item['key'];
            final count = item['count'];
            if (key is String && count is num) {
              attentionCounts[key] = count.toInt();
            }
          }
        }
      } on Object {
        // No number rather than a wrong one.
        return const <String, SidebarCountBadge>{};
      }

      final counts = <String, int>{};
      final result = <String, SidebarCountBadge>{};
      for (final entry in _sources.entries) {
        if (entry.key == 'buses') {
          final expired = attentionCounts['expiredPapers'] ?? 0;
          final expiring = attentionCounts['papers'] ?? 0;
          final total = expired + expiring;
          counts[entry.key] = total;
          if (total > 0) {
            result[entry.key] = SidebarCountBadge(
              count: total,
              severity: expired > 0
                  ? SidebarBadgeSeverity.red
                  : SidebarBadgeSeverity.orange,
            );
          }
          continue;
        }
        if (entry.key == 'ratings' && !access.can(PermissionKeys.ratingsRead)) {
          continue;
        }
        final count = attentionCounts[entry.value.attention] ?? 0;
        counts[entry.key] = count;
        if (count > 0) {
          result[entry.key] = SidebarCountBadge(
            count: count,
            severity: entry.value.severity,
          );
        }
      }
      seenNotifier.latest = counts;
      return result;
    });

/// Kept for compatibility; menu numbers now stay visible until the underlying
/// work is actually completed rather than hiding when a page is opened.
void markClientSectionSeen(WidgetRef ref, String path) {}

/// The pill with the number, in the colour of its urgency.
class SidebarBadgeWidget extends StatelessWidget {
  const SidebarBadgeWidget({required this.badge, super.key});

  final SidebarCountBadge badge;

  @override
  Widget build(BuildContext context) {
    final text = badge.count > 99 ? '99+' : '${badge.count}';
    return Semantics(
      label: '${badge.count}',
      child: ExcludeSemantics(
        child: Container(
          constraints: const BoxConstraints(minWidth: 20),
          height: 20,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: badge.color,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            text,
            maxLines: 1,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              height: 1.1,
            ),
          ),
        ),
      ),
    );
  }
}
