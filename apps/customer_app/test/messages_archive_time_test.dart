// "Messages sent to me" shows how long ago, the address and the booking (the numbers were missing).
import 'package:customer_app/features/profile/messages_archive_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_localization/shared_localization.dart';

import 'support/test_app.dart' show englishTranslations;

CustomerMessage _message(String id, Duration ago) => CustomerMessage(
  id: id,
  at: DateTime.now().toUtc().subtract(ago),
  channel: 'EMAIL',
  kind: 'BOOKING_CONFIRMED',
  subject: 'Booking $id',
  body: 'Your ticket',
  address: 'test@example.com',
);

void main() {
  testWidgets('says 5m, 3h and 2d ago, with the numbers', (tester) async {
    final config = AbraLocaleConfig();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          customerMessagesProvider.overrideWith(
            (ref) async => <CustomerMessage>[
              _message('a', const Duration(minutes: 5, seconds: 20)),
              _message('b', const Duration(hours: 3, minutes: 5)),
              _message('c', const Duration(days: 2, hours: 1)),
            ],
          ),
        ],
        child: MaterialApp(
          supportedLocales: config.supportedLocales,
          localizationsDelegates: <LocalizationsDelegate<Object?>>[
            AbraLocalizationsDelegate(
              config: config,
              source: englishTranslations,
            ),
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: const MessagesArchiveScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('5m ago'), findsOneWidget);
    expect(find.text('3h ago'), findsOneWidget);
    expect(find.text('2d ago'), findsOneWidget);
  });
}
