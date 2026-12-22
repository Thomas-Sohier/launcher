import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Garde-fou « toute animation suit le réglage » : un widget prend ses durées
/// dans `context.motion` (launcher_ui/lib/src/theme/launcher_motion.dart), qui
/// vaut zéro quand les animations sont désactivées. Une durée écrite en dur
/// échapperait au réglage ; `animateTo` avec une durée nulle lève une
/// assertion, d'où `ScrollController.scrollTo`.
void main() {
  test('aucune durée d’animation hors des rôles de mouvement', () {
    final violations = <String>[];
    final files = [
      for (final root in ['lib', 'packages/launcher_ui/lib'])
        ...Directory(root).listSync(recursive: true),
    ];
    for (final file in files) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final path = file.path.replaceAll(r'\', '/');
      if (_exceptions.any((e) => path.endsWith(e.file))) continue;
      final source = file.readAsStringSync();
      final widgets = _widgetImport.hasMatch(source);
      final lines = source.split('\n');
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        final literal = widgets && _literal.hasMatch(line);
        if (literal || _direct.hasMatch(line)) {
          violations.add('$path:${i + 1} ${line.trim()}');
        }
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });
}

final _widgetImport = RegExp(
  r"import 'package:(material_ui/material_ui|flutter/(widgets|material|rendering))\.dart'|theme/launcher_",
);

/// A written duration under a second: an animation, not a poll or a timeout.
final _literal = RegExp(r'Duration\(\s*(milli|micro)seconds:\s*\d');

final _direct = RegExp(r'\.animateTo\(|duration:\s*(const\s+)?Duration\(');

const _exceptions = <({String file, String reason})>[
  (
    file: 'theme/launcher_motion.dart',
    reason: 'les rôles eux-mêmes, et `scrollTo`',
  ),
  (
    file: 'theme/launcher_focus.dart',
    reason: 'pouls et « pop » du cadre, que FocusFrame coupe avec le réglage',
  ),
  (
    file: 'theme/launch_style.dart',
    reason: 'période de la barre de lancement, figée par LaunchProgressBar',
  ),
  (
    file: 'theme/settings_style.dart',
    reason: 'scrollAnimation : 1 µs quand les animations sont coupées',
  ),
  (
    file: 'widgets/focus_frame.dart',
    reason: '`_lift.animateTo` : AnimationController, qui accepte zéro',
  ),
  (
    file: 'features/settings/presentation/settings_page.dart',
    reason:
        'son `animateTo` reçoit `scrollAnimation`, jamais nulle ; à passer à '
        '`scrollTo`',
  ),
];
