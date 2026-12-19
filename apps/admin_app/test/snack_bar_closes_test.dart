import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  // A SnackBar with an action never closes by itself unless persist is false.
  test('every message with a button closes by itself', () {
    final forever = <String>[
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          if (file.readAsStringSync() case final source
              when source.contains('SnackBarAction') &&
                  !source.contains('persist: false'))
            file.path,
    ];
    expect(forever, isEmpty);
  });
}
