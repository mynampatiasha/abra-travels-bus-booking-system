import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the refresh button reloads every provider of server data', () {
    final declaration = RegExp(
      r'^final\s+(?:[\w<>, ()?]+\s+)?([a-zA-Z]\w*)\s*=\s*'
      r'(?:FutureProvider|StreamProvider|AsyncNotifierProvider)',
      multiLine: true,
    );
    final refresh = File('lib/shell/admin_refresh_provider.dart')
        .readAsStringSync();
    final missing = <String>[
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          for (final match in declaration.allMatches(file.readAsStringSync()))
            if (!refresh.contains('  ${match[1]},')) match[1]!,
    ];
    expect(missing, isEmpty);
  });
}
