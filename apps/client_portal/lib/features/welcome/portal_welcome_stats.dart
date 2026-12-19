import 'package:flutter/material.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_models/shared_models.dart';
import 'package:shared_network/shared_network.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../l10n/portal_strings.dart';

/// The operator's own numbers for the "welcome back" screen, from the
/// dashboard the portal already reads (`GET /client/dashboard`): bookings
/// today, upcoming trips and active buses. A card the server does not send
/// (or a dashboard that cannot be read, for example before KYC approval)
/// is left out.
Future<List<AbraWelcomeStat>> portalWelcomeStats(
  ApiClient client,
  AbraLocalizations l10n,
) async {
  final JsonMap dashboard;
  try {
    final data = (await client.get('client/dashboard')).data;
    if (data is! Map) return const <AbraWelcomeStat>[];
    dashboard = asJsonMap(data);
  } on Object {
    return const <AbraWelcomeStat>[];
  }
  final cards = <String, num>{
    for (final card
        in dashboard['cards'] is List
            ? dashboard['cards']! as List
            : const <Object?>[])
      if (card is Map && card['key'] is String && card['value'] is num)
        card['key']! as String: card['value']! as num,
  };
  AbraWelcomeStat? stat(String key, String label, IconData icon) {
    final value = cards[key];
    return value == null
        ? null
        : AbraWelcomeStat(label: l10n.text(label), value: value, icon: icon);
  }

  return <AbraWelcomeStat>[
    ?stat(
      'bookingsToday',
      PortalStrings.welcomeStatBookingsToday,
      Icons.confirmation_number_rounded,
    ),
    ?stat(
      'upcomingTrips',
      PortalStrings.welcomeStatUpcomingTrips,
      Icons.event_rounded,
    ),
    ?stat(
      'activeBuses',
      PortalStrings.welcomeStatActiveBuses,
      Icons.directions_bus_rounded,
    ),
  ];
}

/// The operator's next trip still to leave (`GET /client/trips`, soonest
/// first), or null when there is none or it cannot be read.
Future<JsonMap?> portalNextTrip(ApiClient client) async {
  try {
    final data = (await client.get(
      'client/trips',
      query: <String, Object?>{
        'when': 'up',
        'status': 'SCHEDULED',
        'pageSize': 1,
      },
    )).data;
    final items = data is Map ? data['items'] : null;
    if (items is! List || items.isEmpty) return null;
    final first = items.first;
    return first is Map ? asJsonMap(first) : null;
  } on Object {
    return null;
  }
}
