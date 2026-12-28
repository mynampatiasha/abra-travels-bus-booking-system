import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';

/// The systems one admin sign-in can open.
enum PortalSystem { abraTravels, fleet }

/// A short-lived, single-use server ticket for an admin who exists only in
/// Corporate travels (Fleet). Held in memory only while the select page is open;
/// exchanged for a one-minute launch URL on click or cancelled on sign-out.
class FleetOnlyTicket {
  const FleetOnlyTicket({required this.ticket, required this.email});

  final String ticket;
  final String email;
}

final fleetOnlyTicketProvider =
    NotifierProvider<FleetOnlyTicketNotifier, FleetOnlyTicket?>(
      FleetOnlyTicketNotifier.new,
    );

class FleetOnlyTicketNotifier extends Notifier<FleetOnlyTicket?> {
  @override
  FleetOnlyTicket? build() => null;

  void set(FleetOnlyTicket? value) => state = value;
}

/// True from the moment an admin signs in until they have chosen a system,
/// so the choice is asked once per sign-in (not on every page reload).
/// Only matters when the server offers more than one system.
final portalChoicePendingProvider =
    NotifierProvider<PortalChoicePending, bool>(PortalChoicePending.new);

class PortalChoicePending extends Notifier<bool> {
  @override
  bool build() => false;

  // Not `state=` from outside: a named method keeps the intent readable.
  void set(bool value) => state = value;
}

/// Holds the "Control Room" greeting after a sign-in until the admin has chosen Abra Travels,
/// so the account choice comes first and the greeting follows the choice.
class PendingWelcome {
  void Function()? _show;

  void hold(void Function() show) => _show = show;

  /// Shows the held greeting, once.
  void release() {
    final show = _show;
    _show = null;
    show?.call();
  }

  void discard() => _show = null;
}

final pendingWelcomeProvider = Provider<PendingWelcome>((ref) => PendingWelcome());

/// The systems this admin may open. Abra Travels is always first; Corporate
/// travels (Fleet) is there only when the server says the same email and
/// password are an active admin there too. Any problem reading it means
/// "Abra Travels only", so signing in never depends on it.
final portalSystemsProvider = FutureProvider.autoDispose<List<PortalSystem>>((
  ref,
) async {
  try {
    final client = ref.read(appDependenciesProvider).apiClient;
    final response = await client.get('portal/systems');
    final data = response.data;
    final list = data is Map ? data['systems'] : null;
    final keys = <String>{
      if (list is List)
        for (final entry in list)
          if (entry is Map && entry['key'] is String) entry['key'] as String,
    };
    return <PortalSystem>[
      PortalSystem.abraTravels,
      if (keys.contains('FLEET')) PortalSystem.fleet,
    ];
  } on Object {
    return const <PortalSystem>[PortalSystem.abraTravels];
  }
});

/// Opens an address in this same browser tab. Replaced in tests.
final portalUrlOpenerProvider = Provider<Future<bool> Function(Uri)>(
  (ref) =>
      (uri) => launchUrl(uri, webOnlyWindowName: '_self'),
);

/// Asks the server for the one-minute address that signs this admin in to
/// Corporate travels, and opens it. False when it could not be done.
Future<bool> openFleet(WidgetRef ref) async {
  try {
    final client = ref.read(appDependenciesProvider).apiClient;
    final response = await client.post(
      'portal/launch',
      body: <String, Object?>{'system': 'FLEET'},
    );
    final data = response.data;
    final url = data is Map ? data['url'] : null;
    final uri = url is String ? Uri.tryParse(url) : null;
    if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
      return false;
    }
    return await ref.read(portalUrlOpenerProvider)(uri);
  } on Object {
    return false;
  }
}

/// Exchanges a Fleet-only [ticket] for a one-minute launch address and opens it.
/// The ticket is single-use, so it is always cleared regardless of outcome.
Future<bool> openFleetWithTicket(WidgetRef ref, String ticket) async {
  try {
    final client = ref.read(appDependenciesProvider).apiClient;
    final response = await client.post(
      'auth/portal/fleet-launch',
      body: <String, Object?>{'ticket': ticket},
      authenticated: false,
    );
    final data = response.data;
    final url = data is Map ? data['url'] : null;
    final uri = url is String ? Uri.tryParse(url) : null;
    if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
      return false;
    }
    return await ref.read(portalUrlOpenerProvider)(uri);
  } on Object {
    return false;
  } finally {
    ref.read(fleetOnlyTicketProvider.notifier).set(null);
  }
}

/// Cancels a pending Fleet-only [ticket] on the server and clears local state.
Future<void> cancelFleetTicket(WidgetRef ref, String ticket) async {
  ref.read(fleetOnlyTicketProvider.notifier).set(null);
  try {
    final client = ref.read(appDependenciesProvider).apiClient;
    await client.post(
      'auth/portal/fleet-cancel',
      body: <String, Object?>{'ticket': ticket},
      authenticated: false,
    );
  } on Object {
    // Best-effort cancellation on sign-out.
  }
}
