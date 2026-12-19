import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_ui/shared_ui.dart';

void main() {
  testWidgets('the logo is eight arrows that drift', (tester) async {
    AbraLogo.moving = true;
    addTearDown(() => AbraLogo.moving = false);
    await tester.pumpWidget(const MaterialApp(home: Center(child: AbraLogo(size: 100))));

    final arrows = find.descendant(of: find.byType(AbraLogo), matching: find.byType(FractionalTranslation));
    expect(arrows, findsNWidgets(8));
    final before = tester.widget<FractionalTranslation>(arrows.first).translation;
    await tester.pump(const Duration(milliseconds: 800));
    expect(tester.widget<FractionalTranslation>(arrows.first).translation, isNot(before));
    // Taken away before the test ends, so its ticker stops
    await tester.pumpWidget(const SizedBox());
  });
}
