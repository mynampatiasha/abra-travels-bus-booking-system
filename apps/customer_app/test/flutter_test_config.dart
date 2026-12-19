import 'dart:async';

import 'package:shared_ui/shared_ui.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // A logo that never stops moving would stop pumpAndSettle from finishing
  AbraLogo.moving = false;
  await testMain();
}
