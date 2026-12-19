import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ui/shared_ui.dart';

/// An app with one button that runs [onTap] with a context below the
/// navigator, as a screen would.
Widget _app(void Function(BuildContext context) onTap, {ThemeData? theme}) =>
    MaterialApp(
      theme: theme,
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => onTap(context),
              child: const Text('Go'),
            ),
          ),
        ),
      ),
    );

Future<void> _go(WidgetTester tester) async {
  await tester.tap(find.text('Go'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Color? _iconColor(WidgetTester tester) => tester
    .widget<Icon>(
      find.descendant(
        of: find.byType(AbraToastCard),
        matching: find.byWidgetPredicate(
          (w) => w is Icon && w.icon != Icons.close_rounded,
        ),
      ),
    )
    .color;

void main() {
  group('each kind', () {
    final cases = <AbraToastKind, (Color, Duration)>{
      AbraToastKind.success: (
        const Color(0xFF16A34A),
        const Duration(seconds: 4),
      ),
      AbraToastKind.error: (
        const Color(0xFFDC2626),
        const Duration(seconds: 7),
      ),
      AbraToastKind.warning: (
        const Color(0xFFD97706),
        const Duration(seconds: 5),
      ),
      AbraToastKind.info: (const Color(0xFF1D63D8), const Duration(seconds: 4)),
    };
    for (final entry in cases.entries) {
      testWidgets('${entry.key.name} shows its title, message and colour', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await tester.pumpWidget(
          _app(
            (context) => switch (entry.key) {
              AbraToastKind.success => AbraToast.success(
                context,
                'Title ${entry.key.name}',
                message: 'More words',
              ),
              AbraToastKind.error => AbraToast.error(
                context,
                'Title ${entry.key.name}',
                message: 'More words',
              ),
              AbraToastKind.warning => AbraToast.warning(
                context,
                'Title ${entry.key.name}',
                message: 'More words',
              ),
              AbraToastKind.info => AbraToast.info(
                context,
                'Title ${entry.key.name}',
                message: 'More words',
              ),
            },
          ),
        );
        await _go(tester);

        expect(find.byType(AbraToastCard), findsOneWidget);
        expect(find.text('Title ${entry.key.name}'), findsOneWidget);
        expect(find.text('More words'), findsOneWidget);
        expect(_iconColor(tester), entry.value.$1);
        expect(
          tester.widget<AbraToastCard>(find.byType(AbraToastCard)).duration,
          entry.value.$2,
        );
        expect(find.bySemanticsLabel('Close notification'), findsOneWidget);
        // No SnackBar is used
        expect(find.byType(SnackBar), findsNothing);
        semantics.dispose();
      });
    }
  });

  testWidgets('without a message only the title shows', (tester) async {
    await tester.pumpWidget(_app((context) => AbraToast.info(context, 'Only')));
    await _go(tester);
    final texts = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(AbraToastCard),
            matching: find.byType(Text),
          ),
        )
        .map((t) => t.data)
        .toList();
    expect(texts, <String?>['Only']);
  });

  testWidgets('the card sits at the top right, 380 wide', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app((context) => AbraToast.info(context, 'Here')));
    await _go(tester);
    final rect = tester.getRect(find.byType(AbraToastCard));
    expect(rect.width, 380);
    expect(rect.right, 1280 - 24);
    expect(rect.top, 84);
  });

  testWidgets('on a phone the card spans the top with 12 px margins', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app((context) => AbraToast.info(context, 'Here')));
    await _go(tester);
    final rect = tester.getRect(find.byType(AbraToastCard));
    expect(rect.left, 12);
    expect(rect.right, 400 - 12);
  });

  testWidgets('the dark theme gives a dark card', (tester) async {
    await tester.pumpWidget(
      _app(
        (context) => AbraToast.success(context, 'Dark'),
        theme: ThemeData(brightness: Brightness.dark),
      ),
    );
    await _go(tester);
    final box = tester.widget<Container>(
      find
          .descendant(
            of: find.byType(AbraToastCard),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Container &&
                  w.decoration is BoxDecoration &&
                  (w.decoration! as BoxDecoration).borderRadius != null,
            ),
          )
          .first,
    );
    expect((box.decoration! as BoxDecoration).color, const Color(0xFF1E293B));
  });

  testWidgets('the close button closes it', (tester) async {
    await tester.pumpWidget(_app((context) => AbraToast.info(context, 'Bye')));
    await _go(tester);
    expect(find.text('Bye'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Bye'), findsNothing);
    expect(find.byType(AbraToastCard), findsNothing);
  });

  testWidgets('it closes by itself after its time', (tester) async {
    await tester.pumpWidget(
      _app((context) => AbraToast.success(context, 'Saved')),
    );
    await _go(tester);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Saved'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsNothing);
  });

  testWidgets('an error stays 7 seconds', (tester) async {
    await tester.pumpWidget(
      _app((context) => AbraToast.error(context, 'Broke')),
    );
    await _go(tester);
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Broke'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Broke'), findsNothing);
  });

  testWidgets('pumpAndSettle does not run the time out', (tester) async {
    await tester.pumpWidget(_app((context) => AbraToast.info(context, 'Stay')));
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    expect(find.text('Stay'), findsOneWidget);
  });

  testWidgets('a duration given by the caller is kept', (tester) async {
    await tester.pumpWidget(
      _app(
        (context) => AbraToast.info(
          context,
          'Long',
          duration: const Duration(seconds: 8),
        ),
      ),
    );
    await _go(tester);
    await tester.pump(const Duration(seconds: 7));
    expect(find.text('Long'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Long'), findsNothing);
  });

  testWidgets('pointing at the card pauses its time', (tester) async {
    await tester.pumpWidget(
      _app((context) => AbraToast.success(context, 'Hold')),
    );
    await _go(tester);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text('Hold')));
    await tester.pump();

    await tester.pump(const Duration(seconds: 10));
    expect(find.text('Hold'), findsOneWidget);

    // Moving away lets the rest of the time run
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Hold'), findsNothing);
  });

  testWidgets('at most three show; the oldest goes', (tester) async {
    var n = 0;
    await tester.pumpWidget(
      _app((context) => AbraToast.info(context, 'Note ${++n}')),
    );
    for (var i = 0; i < 4; i++) {
      await _go(tester);
    }
    expect(find.byType(AbraToastCard), findsNWidgets(3));
    expect(find.text('Note 1'), findsNothing);
    expect(find.text('Note 2'), findsOneWidget);
    expect(find.text('Note 4'), findsOneWidget);
  });

  testWidgets('the action button runs its callback and closes the card', (
    tester,
  ) async {
    var undone = 0;
    await tester.pumpWidget(
      _app(
        (context) => AbraToast.success(
          context,
          'Deleted',
          action: AbraToastAction(label: 'Undo', onPressed: () => undone++),
        ),
      ),
    );
    await _go(tester);
    expect(
      tester.widget<AbraToastCard>(find.byType(AbraToastCard)).duration,
      const Duration(seconds: 6),
    );

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(undone, 1);
    expect(find.text('Deleted'), findsNothing);
  });

  testWidgets('called from a dialog it shows above the dialog', (tester) async {
    await tester.pumpWidget(
      _app(
        (context) => showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            content: TextButton(
              onPressed: () => AbraToast.warning(dialogContext, 'Over'),
              child: const Text('In dialog'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('In dialog'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Over'), findsOneWidget);
    // The card takes the tap, not the dialog's barrier: the dialog stays
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Over'), findsNothing);
    expect(find.text('In dialog'), findsOneWidget);
  });

  testWidgets('a card shown before a dialog comes back on top with the next', (
    tester,
  ) async {
    late BuildContext screen;
    await tester.pumpWidget(
      _app((context) {
        screen = context;
        AbraToast.info(context, 'First');
      }),
    );
    await _go(tester);
    unawaited(
      showDialog<void>(
        context: screen,
        builder: (_) => const AlertDialog(content: Text('Dialog')),
      ),
    );
    await tester.pumpAndSettle();
    AbraToast.info(screen, 'Second');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('First'), findsOneWidget);
    expect(find.text('Second'), findsOneWidget);
    // Both are hit-testable above the barrier
    await tester.tap(find.byIcon(Icons.close_rounded).first);
    await tester.pumpAndSettle();
    expect(find.text('First'), findsNothing);
    expect(find.text('Dialog'), findsOneWidget);
  });

  testWidgets('the handle still works after its screen is gone', (
    tester,
  ) async {
    late AbraToaster toast;
    await tester.pumpWidget(
      _app(
        (context) => showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            content: TextButton(
              onPressed: () {
                toast = AbraToast.of(dialogContext);
                Navigator.of(dialogContext).pop();
              },
              child: const Text('Close dialog'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close dialog'));
    await tester.pumpAndSettle();

    toast.success('After');
    await tester.pump();
    expect(find.text('After'), findsOneWidget);
  });

  testWidgets('dismissAll closes every card', (tester) async {
    late BuildContext screen;
    await tester.pumpWidget(
      _app((context) {
        screen = context;
        AbraToast.info(context, 'A');
        AbraToast.error(context, 'B');
      }),
    );
    await _go(tester);
    expect(find.byType(AbraToastCard), findsNWidgets(2));
    AbraToast.dismissAll(screen);
    await tester.pump();
    expect(find.byType(AbraToastCard), findsNothing);
  });

  testWidgets('cards are announced to screen readers', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _app((context) => AbraToast.error(context, 'Oops')),
    );
    await _go(tester);
    expect(
      tester.getSemantics(find.byType(AbraToastCard)),
      containsSemantics(isLiveRegion: true),
    );
    semantics.dispose();
  });

  testWidgets('with reduced motion the card shows at once', (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: _app((context) => AbraToast.info(context, 'Still')),
      ),
    );
    await tester.tap(find.text('Go'));
    await tester.pump();
    final fade = tester.widget<FadeTransition>(
      find
          .descendant(
            of: find.byType(AbraToastCard),
            matching: find.byType(FadeTransition),
          )
          .first,
    );
    expect(fade.opacity.value, 1);
  });
}
