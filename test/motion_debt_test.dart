import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Garde-fou « toute animation suit le réglage » : un widget prend ses durées
/// et courbes dans `context.motion` (launcher_ui/lib/src/theme/launcher_motion.dart),
/// dont les durées valent zéro quand les animations sont désactivées. Une durée
/// écrite en dur échapperait au réglage ; `animateTo` avec une durée nulle lève
/// une assertion, d'où `ScrollController.scrollTo`.
void main() {
  test('aucune durée ni courbe d’animation hors des rôles de mouvement', () {
    final violations = <String>[];
    final files = [
      for (final root in ['lib', 'packages/launcher_ui/lib'])
        ...Directory(root).listSync(recursive: true),
    ];
    for (final file in files) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final path = file.path.replaceAll(r'\', '/');
      final source = file.readAsStringSync();
      final widgets = _widgetImport.hasMatch(source);
      final lines = source.split('\n');
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        if (widgets && _literal.hasMatch(line) && !_isExempt(path, 'literal')) {
          violations.add('$path:${i + 1} [literal] ${line.trim()}');
        }
        if (_direct.hasMatch(line) && !_isExempt(path, 'direct')) {
          violations.add('$path:${i + 1} [direct] ${line.trim()}');
        }
        if (_curve.hasMatch(line) && !_isExempt(path, 'curve')) {
          violations.add('$path:${i + 1} [curve] ${line.trim()}');
        }
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });
}

bool _isExempt(String path, String rule) =>
    _exceptions.any((e) => path.endsWith(e.file) && e.rules.contains(rule));

final _widgetImport = RegExp(
  r"import 'package:(material_ui/material_ui|flutter/(widgets|material|rendering))\.dart'|theme/launcher_",
);

/// A written duration under a second: an animation, not a poll or a timeout.
final _literal = RegExp(r'Duration\(\s*(milli|micro)seconds:\s*\d');

final _direct = RegExp(r'\.animateTo\(|duration:\s*(const\s+)?Duration\(');

final _curve = RegExp(r'\bCurves\.');

const _exceptions = <({String file, Set<String> rules, String reason})>[
  (
    file: 'theme/launcher_motion.dart',
    rules: {'literal', 'direct', 'curve'},
    reason: 'les rôles eux-mêmes, et `scrollTo`',
  ),
  (
    file: 'theme/launcher_focus.dart',
    rules: {'literal', 'direct'},
    reason: 'pouls et « pop » du cadre, que FocusFrame coupe avec le réglage',
  ),
  (
    file: 'theme/launch_style.dart',
    rules: {'literal', 'direct'},
    reason: 'période de la barre de lancement, figée par LaunchProgressBar',
  ),
  (
    file: 'widgets/focus_frame.dart',
    rules: {'direct'},
    reason: '`_lift.animateTo` : AnimationController, qui accepte zéro',
  ),
];
