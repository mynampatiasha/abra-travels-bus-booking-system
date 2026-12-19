import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_permissions/shared_permissions.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../app/providers.dart';
import '../../l10n/admin_strings.dart';
import '../../routing/admin_router.dart';
import '../../routing/admin_routes.dart';

/// The "Control Room" screen right after an admin signs in: what needs
/// attention first (SOS, then KYC), today's bookings and a way to the
/// dashboard. A number the server does not give is left out, never guessed.
class AdminWelcomeBack extends ConsumerStatefulWidget {
  const AdminWelcomeBack({
    required this.loadStats,
    required this.onDone,
    this.name,
    super.key,
  });

  final String? name;
  final AbraWelcomeStatsLoader loadStats;
  final VoidCallback onDone;

  @override
  ConsumerState<AdminWelcomeBack> createState() => _AdminWelcomeBackState();
}

class _AdminWelcomeBackState extends ConsumerState<AdminWelcomeBack> {
  Map<String, num> _numbers = const <String, num>{};
  bool _loading = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading) return;
    _loading = true;
    unawaited(_load(AbraLocalizations.of(context)));
  }

  Future<void> _load(AbraLocalizations l10n) async {
    try {
      final stats = await widget.loadStats(l10n);
      if (!mounted) return;
      setState(
        () => _numbers = <String, num>{
          for (final stat in stats)
            if (stat.id != null) stat.id!: stat.value,
        },
      );
    } on Object {
      // The greeting alone.
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final canReadDashboard = ref
        .watch(accessProvider)
        .can(PermissionKeys.bookingsRead);
    final sos = _numbers['sos'];
    final kyc = _numbers['kyc'];
    final bookings = _numbers['bookings'];
    final allClear = sos == 0 && kyc == 0;

    return AbraWorkspaceWelcome(
      role: l10n.text(AdminStrings.welcomeRole),
      greeting: abraDayGreeting(
        l10n,
        morning: AdminStrings.welcomeGreetMorning,
        afternoon: AdminStrings.welcomeGreetAfternoon,
        evening: AdminStrings.welcomeGreetEvening,
        name: widget.name,
      ),
      actionLabel: l10n.text(
        canReadDashboard
            ? AdminStrings.welcomeOpenDashboard
            : AbraStrings.commonContinue,
      ),
      onAction: () {
        if (canReadDashboard) {
          ref.read(adminRouterProvider).go(AdminRoutes.dashboard);
        }
      },
      onDone: widget.onDone,
      children: <Widget>[
        if ((sos ?? 0) > 0 || (kyc ?? 0) > 0) ...<Widget>[
          const SizedBox(height: 14),
          Text(
            l10n.text(AdminStrings.welcomeNeedsAttention),
            style: const TextStyle(
              color: Color(0xFF475569),
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        if ((sos ?? 0) > 0)
          _Notice(
            mark: l10n.formatters.number(sos!),
            title: l10n.text(AdminStrings.welcomeStatSos),
            hint: l10n.text(AdminStrings.welcomeSosHint),
            background: const Color(0xFFC81E1E),
            border: const Color(0xFFC81E1E),
            foreground: AbraColors.white,
          ),
        if ((kyc ?? 0) > 0)
          _Notice(
            mark: l10n.formatters.number(kyc!),
            title: l10n.text(AdminStrings.welcomeStatKyc),
            hint: l10n.text(AdminStrings.welcomeKycHint),
            background: const Color(0xFFFFF7E6),
            border: const Color(0xFFF5C76B),
            foreground: const Color(0xFF8A5200),
          ),
        if (allClear)
          _Notice(
            mark: '✓',
            title: l10n.text(AdminStrings.welcomeAllClear),
            hint: l10n.text(AdminStrings.welcomeAllClearHint),
            background: const Color(0xFFECFDF3),
            border: const Color(0xFFA7E3BD),
            foreground: const Color(0xFF146C36),
          ),
        if (bookings != null) ...<Widget>[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[AbraColors.navy, AbraColors.blue],
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    l10n.text(AdminStrings.welcomeStatBookingsToday),
                    style: const TextStyle(color: Colors.white70),
                  ),
                ),
                Text(
                  l10n.formatters.number(bookings),
                  style: const TextStyle(
                    color: AbraColors.white,
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.mark,
    required this.title,
    required this.hint,
    required this.background,
    required this.border,
    required this.foreground,
  });

  final String mark;
  final String title;
  final String hint;
  final Color background;
  final Color border;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: background,
      border: Border.all(color: border),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      children: <Widget>[
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 36),
          child: Text(
            mark,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: foreground,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: TextStyle(
                  color: foreground,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(hint, style: TextStyle(color: foreground, fontSize: 12)),
            ],
          ),
        ),
      ],
    ),
  );
}
