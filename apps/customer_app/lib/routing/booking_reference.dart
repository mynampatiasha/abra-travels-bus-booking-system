import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/my_trips/controllers/trips_controller.dart';

/// Whether [text] is a database id (24 hex characters) and not a PNR.
bool isBookingDatabaseId(String text) => RegExp(r'^[a-f0-9]{24}$', caseSensitive: false).hasMatch(text);

/// What to put in a booking address: the PNR people know, never the database id.
/// Falls back to [bookingId] only when no PNR is known.
String bookingAddressPart({String? pnr, required String bookingId}) {
  final reference = pnr?.trim() ?? '';
  return reference.isNotEmpty ? reference : bookingId;
}

/// The booking part of the address this page was opened at (a PNR on current links), or
/// [bookingId] when the page was not opened from a booking address. Pages use it to open the next
/// page of the same booking, so the address keeps the PNR.
String currentBookingAddressPart(BuildContext context, String bookingId) {
  try {
    final fromAddress = GoRouterState.of(context).pathParameters['id']?.trim() ?? '';
    if (fromAddress.isNotEmpty) return fromAddress;
  } catch (_) {
    // Not inside a route (tests that pump the page alone)
  }
  return bookingId;
}

/// Opens a booking page from its address: a PNR is looked up once and the page gets the
/// booking's id for its own API calls. An id (older links) is used as it is.
class BookingReferencePage extends ConsumerWidget {
  const BookingReferencePage({required this.reference, required this.builder, super.key});

  final String reference;
  final Widget Function(String bookingId) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = reference.trim();
    if (text.isEmpty || isBookingDatabaseId(text)) return builder(text);
    return ref.watch(bookingProvider(text.toUpperCase())).when(
          data: (booking) => builder(booking.id),
          loading: () => const Center(child: CircularProgressIndicator()),
          // The page shows its own "not found" for a reference that matches no booking
          error: (_, _) => builder(text),
        );
  }
}
