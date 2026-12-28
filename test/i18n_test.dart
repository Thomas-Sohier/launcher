import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/i18n/strings.dart';

import 'support/dart_literals.dart';

void main() {
  test(
    'translations are immutable and language instances stay independent',
    () {
      const french = AppStrings('fr');
      const english = AppStrings('en');

      expect(french.text('Resume'), 'Reprendre');
      expect(english.text('Resume'), 'Resume');
      expect(french.applicationCount(2), '2 applications');
      expect(french.labelled('Volume', '80 %'), 'Volume : 80 %');
      expect(english.labelled('Volume', '80 %'), 'Volume: 80 %');
    },
  );

  test('unknown translation falls back to its source text', () {
    expect(
      const AppStrings('fr').text('Application title'),
      'Application title',
    );
  });

  test('every translation key is still written somewhere in the code', () {
    final written = <String>{};
    for (final root in ['lib', 'packages']) {
      for (final file in Directory(root).listSync(recursive: true)) {
        final parts = p.split(file.path);
        if (file is! File ||
            !file.path.endsWith('.dart') ||
            parts.contains('test') ||
            parts.contains('.dart_tool')) {
          continue;
        }
        var source = file.readAsStringSync();
        final name = p.basename(file.path);
        // The translation table itself does not count, the methods above it do.
        if (name.startsWith('strings_fr_')) {
          continue;
        }
        if (name == 'strings.dart') {
          source = source.substring(0, source.indexOf('const _fr = '));
        }
        written.addAll(dartLiterals(source));
      }
    }

    expect(
      AppStrings.translationKeys.where((key) => !written.contains(key)),
      isEmpty,
      reason: 'remove these keys from strings.dart',
    );
  });

  test('literals are read as the compiler joins them', () {
    expect(
      dartLiterals(r'''
        // 'commented out'
        /* 'also' */
        a('Two ' 'halves',
          "it\'s\n" r'\n');
        b('${c('inside')} tail');
      '''),
      unorderedEquals(['Two halves', "it's\n\\n", 'inside']),
    );
  });
}
