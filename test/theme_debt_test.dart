import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Garde-fou « tout passe par le thème » : aucun widget ne compose son style à
/// la main, dans l'application comme dans `packages/launcher_ui`. Tailles de
/// police, couleurs, opacités, décorations, rayons, ombres et multiplications
/// par l'unité responsive vivent dans `packages/launcher_ui/lib/src/theme/`
/// (voir docs/ui-architecture.md, « Thème »). Les widgets lisent
/// `context.style` (`colors`, `text`, `surfaces`, `space`, `radii`, et les
/// métriques de leur écran) et ne changent au plus que la couleur d'un rôle
/// de texte (`copyWith(color: …)`).
void main() {
  test('aucun style composé à la main hors du thème de launcher_ui', () {
    final violations = <String>[];
    final files = [
      for (final root in ['lib', 'packages/launcher_ui/lib'])
        ...Directory(root).listSync(recursive: true),
    ];
    for (final file in files) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final path = file.path.replaceAll(r'\', '/');
      if (path.startsWith('packages/launcher_ui/lib/src/theme/')) continue;
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        for (final rule in _forbidden) {
          if (!rule.pattern.hasMatch(line)) continue;
          if (_exceptions.any((e) => path.endsWith(e.file))) continue;
          violations.add('$path:${i + 1} [${rule.name}] ${line.trim()}');
        }
      }
    }
    expect(
      violations,
      isEmpty,
      reason:
          '${violations.length} style(s) composé(s) à la main :\n'
          '${violations.join('\n')}',
    );
  });
}

final _forbidden = [
  (name: 'fontSize', pattern: RegExp(r'\bfontSize\s*:')),
  (name: 'TextStyle', pattern: RegExp(r'\bTextStyle\(')),
  (name: 'couleur', pattern: RegExp(r'\bColor\(0x|\bColors\.(?!transparent)')),
  (
    name: 'opacité',
    pattern: RegExp(r'\.(withValues\(|withOpacity\(|withAlpha\()'),
  ),
  (name: 'BoxDecoration', pattern: RegExp(r'\bBoxDecoration\(')),
  (name: 'BoxShadow', pattern: RegExp(r'\bBoxShadow\(')),
  (name: 'rayon', pattern: RegExp(r'\bBorderRadius\.circular\(')),
  // Une longueur multipliée par l'unité responsive : le thème la livre
  // déjà multipliée.
  (name: 'unité', pattern: RegExp(r'\*\s*(unit|scale|metrics\.scale)\b')),
];

/// Fichiers où une règle ne s'applique pas, avec la raison. Liste vide par
/// défaut : toute entrée doit se justifier (géométrie de mise en page, peinture
/// d'un `CustomPainter`).
const _exceptions = <({String file, String reason})>[
  (
    file: 'lib/src/shared/layout/responsive_metrics.dart',
    reason:
        'calcule la géométrie de mise en page (tuiles, bandes) depuis '
        "l'unité : c'est de la mise en page, pas du style",
  ),
  (
    file: 'lib/src/features/settings/models/settings_schema.dart',
    reason:
        "palette d'accents proposée à l'utilisateur : une donnée de "
        'réglage (graines au choix), pas un style de widget',
  ),
  (
    file: 'lib/src/features/profile/models/profile_avatar.dart',
    reason:
        "couleurs d'image de profil proposées à l'utilisateur : une donnée "
        'de profil, pas un style de widget',
  ),
  (
    file: 'lib/src/config/config_model.dart',
    reason:
        "accent par défaut de la configuration : une valeur de réglage, lue "
        'par LauncherTheme(accent:), pas un style de widget',
  ),
  (
    file: 'lib/main.dart',
    reason:
        'écran de secours (_DiagnosticApp) affiché avant tout thème ou '
        'configuration : volontairement autonome',
  ),
];
