import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The package stays presentational: no state management, no system access,
/// nothing of the application.
void main() {
  test('lib/ imports no state management, system access or application code', () {
    final forbidden = RegExp(
      r'''^\s*(import|export)\s+['"]'''
      r'''(package:(flutter_riverpod|hooks_riverpod|riverpod|go_router|dbus|switch_launcher)/'''
      r'''|dart:(io|ffi)['"]'''
      r'''|(\.\./){3,})''',
    );
    final violations = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      for (final line in file.readAsLinesSync()) {
        if (forbidden.hasMatch(line)) violations.add('${file.path}: $line');
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });
}
