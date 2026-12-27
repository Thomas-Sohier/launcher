import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Garde-fou du sens des dépendances : les couches basses ne connaissent ni les
/// fonctionnalités, ni l'application, ni l'injection. Un type partagé va dans
/// `lib/src/domain/`.
void main() {
  test('aucun import montant depuis les couches basses', () {
    final violations = <String>[];
    for (final layer in _lower) {
      for (final file in Directory(
        'lib/src/$layer',
      ).listSync(recursive: true)) {
        if (file is! File || !file.path.endsWith('.dart')) continue;
        final path = file.path.replaceAll(r'\', '/');
        for (final target in _imports(path, file.readAsStringSync())) {
          if (_upper.any((up) => target.startsWith('lib/src/$up/'))) {
            violations.add('$path → $target');
          }
        }
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('les actions des Settings et de la configuration des jeux ne '
      's’importent pas mutuellement', () {
    const settings =
        'lib/src/features/settings/application/settings_actions.dart';
    const gameConfig =
        'lib/src/features/game_config/application/game_config_actions.dart';
    bool imports(String from, String to) =>
        _imports(from, File(from).readAsStringSync()).contains(to);
    expect(
      imports(settings, gameConfig) && imports(gameConfig, settings),
      isFalse,
    );
    expect(imports(gameConfig, settings), isFalse);
  });

  test('les formes relative, conditionnelle et package sont résolues', () {
    expect(
      _imports('lib/src/shared/a/b.dart', '''
import '../../features/x.dart';
import 'package:switch_launcher/src/app/y.dart' show Y;
export 'stub.dart'
    if (dart.library.io) '../../providers/z.dart';
import 'package:flutter/widgets.dart';
'''),
      [
        'lib/src/features/x.dart',
        'lib/src/app/y.dart',
        'lib/src/shared/a/stub.dart',
        'lib/src/providers/z.dart',
      ],
    );
  });
}

const _lower = [
  'config',
  'domain',
  'gamescope',
  'i18n',
  'lifecycle',
  'shared',
  'sway',
];
const _upper = ['app', 'features', 'providers'];

final _directive = RegExp(r'^\s*(import|export)\s[^;]*;', multiLine: true);
final _uri = RegExp('''['"]([^'"]+\\.dart)['"]''');

/// Les fichiers du projet que [source], lu en [path], importe ou exporte.
List<String> _imports(String path, String source) => [
  for (final directive in _directive.allMatches(source))
    for (final uri in _uri.allMatches(directive[0]!).map((m) => m[1]!))
      if (uri.startsWith('package:switch_launcher/'))
        uri.replaceFirst('package:switch_launcher/', 'lib/')
      else if (!uri.contains(':'))
        p.posix.normalize(p.posix.join(p.posix.dirname(path), uri)),
];
