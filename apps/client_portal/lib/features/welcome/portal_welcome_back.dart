import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_models/shared_models.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../app/providers.dart';
import '../../l10n/portal_strings.dart';
import '../../routing/portal_router.dart';
import '../../routing/portal_routes.dart';
import 'portal_welcome_stats.dart';

/// The "My Fleet" screen right after an operator signs in: the next trip, the
/// operator's own numbers and a way to the trips. Anything the server cannot
/// answer is left out, never guessed.
class PortalWelcomeBack extends ConsumerStatefulWidget {
  const PortalWelcomeBack({
    required this.loadStats,
    required this.onDone,
    this.name,
    super.key,
  });

  final String? name;
  final AbraWelcomeStatsLoader loadStats;
  final VoidCallback onDone;

  @override
  ConsumerState<PortalWelcomeBack> createState() => _PortalWelcomeBackState();
}

class _PortalWelcomeBackState extends ConsumerState<PortalWelcomeBack> {
  List<AbraWelcomeStat> _stats = const <AbraWelcomeStat>[];
  JsonMap? _trip;
  bool _loading = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading) return;
    _loading = true;
    unawaited(_loadNumbers(AbraLocalizations.of(context)));
    unawaited(_loadTrip());
  }

  Future<void> _loadNumbers(AbraLocalizations l10n) async {
    try {
      final stats = await widget.loadStats(l10n);
      if (mounted) setState(() => _stats = stats.take(3).toList());
    } on Object {
      // The greeting alone.
    }
  }

  Future<void> _loadTrip() async {
    final trip = await portalNextTrip(
      ref.read(appDependenciesProvider).apiClient,
    );
    if (mounted && trip != null) setState(() => _trip = trip);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final trip = _trip;
    final departure = parseIndiaTime(trip?['departureAt']);
    final booked = trip?['bookedSeats'];
    final total = trip?['totalSeats'];

    return AbraWorkspaceWelcome(
      role: l10n.text(PortalStrings.welcomeRole),
      greeting: abraDayGreeting(
        l10n,
        morning: PortalStrings.welcomeGreetMorning,
        afternoon: PortalStrings.welcomeGreetAfternoon,
        evening: PortalStrings.welcomeGreetEvening,
        name: widget.name,
      ),
      actionLabel: l10n.text(PortalStrings.welcomeGoToTrips),
      onAction: () => ref.read(portalRouterProvider).go(PortalRoutes.trips),
      onDone: widget.onDone,
      children: <Widget>[
        if (trip != null && departure != null) ...<Widget>[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[AbraColors.navy, AbraColors.blue],
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l10n.text(PortalStrings.welcomeNextTrip),
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                const SizedBox(height: 3),
                Text(
                  '${trip['route'] ?? ''}',
                  style: const TextStyle(
                    color: AbraColors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  <String>[
                    l10n.formatters.dateTime(departure),
                    if (booked is num && total is num)
                      l10n.text(
                        PortalStrings.welcomeSeatsBooked,
                        <String, Object?>{'booked': booked, 'total': total},
                      ),
                  ].join(' · '),
                  style: const TextStyle(color: AbraColors.white, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
        if (_stats.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (var i = 0; i < _stats.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        border: Border.all(color: const Color(0xFFDBE4EE)),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        children: <Widget>[
                          Text(
                            l10n.formatters.number(_stats[i].value),
                            style: const TextStyle(
                              color: AbraColors.navy,
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            _stats[i].label,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Color(0xFF475569),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}
