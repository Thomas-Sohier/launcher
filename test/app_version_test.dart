import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/app/app_version.dart';

void main() {
  test('About version matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version:\s*([^\s+]+)',
      multiLine: true,
    ).firstMatch(pubspec)?.group(1);
    expect(kAppVersion, version);
  });
}
