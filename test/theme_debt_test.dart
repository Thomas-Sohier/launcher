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
      final source = file.readAsStringSync();
      final lines = source.split('\n');
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        for (final rule in _forbidden) {
          if (!rule.pattern.hasMatch(line)) continue;
          if (_isExempt(path, rule.name)) continue;
          violations.add('$path:${i + 1} [${rule.name}] ${line.trim()}');
        }
      }
      for (final match in _nonColorStyleCopyWith(source, lines)) {
        if (_isExempt(path, 'copyWith')) continue;
        violations.add('$path:${match.line} [copyWith] ${match.snippet}');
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

  test('aucun Color(0x...) hors de launcher_colors.dart dans le thème', () {
    final violations = <String>[];
    final dir = Directory('packages/launcher_ui/lib/src/theme');
    for (final file in dir.listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final path = file.path.replaceAll(r'\', '/');
      if (path.endsWith('launcher_colors.dart')) continue;
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        if (!_themeHexColor.hasMatch(line)) continue;
        if (_isExempt(path, 'themeColor')) continue;
        violations.add('$path:${i + 1} [themeColor] ${line.trim()}');
      }
    }
    expect(
      violations,
      isEmpty,
      reason:
          '${violations.length} couleur(s) en dur dans theme/ :\n'
          '${violations.join('\n')}',
    );
  });
}

bool _isExempt(String path, String rule) =>
    _exceptions.any((e) => path.endsWith(e.file) && e.rules.contains(rule));

final _themeHexColor = RegExp(r'\bColor\(0x|\bColor\.from(ARGB|RGBO)\(');

final _forbidden = [
  (name: 'fontSize', pattern: RegExp(r'\bfontSize\s*:')),
  (name: 'fontWeight', pattern: RegExp(r'\bfontWeight\s*:')),
  (name: 'fontFamily', pattern: RegExp(r'\bfontFamily\s*:')),
  (name: 'letterSpacing', pattern: RegExp(r'\bletterSpacing\s*:')),
  (name: 'TextStyle', pattern: RegExp(r'\bTextStyle\(')),
  (
    name: 'couleur',
    pattern: RegExp(
      r'\bColor\(0x|\bColor\.from(ARGB|RGBO)\(|\bColors\.(?!transparent)',
    ),
  ),
  (
    name: 'opacité',
    pattern: RegExp(
      r'\.(withValues\(|withOpacity\(|withAlpha\()'
      r'|\bopacity\s*:\s*[^,);\n]*(?<!\w)(?:0?\.\d+)\b',
    ),
  ),
  (name: 'BoxDecoration', pattern: RegExp(r'\bBoxDecoration\(')),
  (name: 'BoxShadow', pattern: RegExp(r'\bBoxShadow\(')),
  (name: 'rayon', pattern: RegExp(r'\bBorderRadius\.circular\(')),
  // Une longueur multipliée par l'unité responsive : le thème la livre
  // déjà multipliée.
  (name: 'unité', pattern: RegExp(r'\*\s*(unit|scale|metrics\.scale)\b')),
];

final _styleCopyWith = RegExp(
  r'(?:\b(?:text|surfaces|connections|controllers|launch|modal|quick|radii)\.\w+'
  r'|\bstyle\.(?:text|surfaces|home|settings|connections|controllers|launch|modal|quick|radii)\.\w+'
  r'|\b(?:text|textStyle|decoration|style))\s*\.copyWith\(',
);
final _namedArg = RegExp(r'(?:^|,)\s*(\w+)\s*:');

Iterable<({int line, String snippet})> _nonColorStyleCopyWith(
  String source,
  List<String> lines,
) sync* {
  for (final match in _styleCopyWith.allMatches(source)) {
    final open = match.end - 1;
    var depth = 1;
    var close = open + 1;
    while (close < source.length && depth > 0) {
      final ch = source[close];
      if (ch == '(') depth++;
      if (ch == ')') depth--;
      close++;
    }
    if (depth != 0) continue;
    final args = source.substring(open + 1, close - 1);
    final lineNumber = '\n'.allMatches(source.substring(0, match.start)).length;
    if (lines[lineNumber].trimLeft().startsWith('//')) continue;
    final topLevelArgs = _topLevel(args);
    final names = [
      for (final m in _namedArg.allMatches(topLevelArgs)) m.group(1)!,
    ];
    if (names.any((name) => name != 'color')) {
      yield (line: lineNumber + 1, snippet: lines[lineNumber].trim());
    }
  }
}

/// Keeps only depth-0 characters of an argument list so nested calls' named
/// arguments do not trigger false positives.
String _topLevel(String args) {
  final buffer = StringBuffer();
  var depth = 0;
  for (var i = 0; i < args.length; i++) {
    final ch = args[i];
    if (ch == '(' || ch == '[' || ch == '{') {
      depth++;
    } else if (ch == ')' || ch == ']' || ch == '}') {
      depth--;
    } else if (depth == 0) {
      buffer.write(ch);
    }
  }
  return buffer.toString();
}

/// Exemptions ciblées : chaque entrée ne désactive que les règles qu'elle
/// justifie (géométrie de mise en page, données de réglage, fuites P1 connues).
const _exceptions = <({String file, Set<String> rules, String reason})>[
  (
    file: 'lib/src/shared/layout/responsive_metrics.dart',
    rules: {'unité'},
    reason:
        'calcule la géométrie de mise en page (tuiles, bandes) depuis '
        "l'unité : c'est de la mise en page, pas du style",
  ),
  (
    file: 'lib/src/features/settings/models/settings_schema.dart',
    rules: {'couleur'},
    reason:
        "palette d'accents proposée à l'utilisateur : une donnée de "
        'réglage (graines au choix), pas un style de widget',
  ),
  (
    file: 'lib/src/features/profile/models/profile_avatar.dart',
    rules: {'couleur'},
    reason:
        "couleurs d'image de profil proposées à l'utilisateur : une donnée "
        'de profil, pas un style de widget',
  ),
  (
    file: 'lib/src/config/settings.dart',
    rules: {'couleur'},
    reason:
        "accent par défaut de la configuration : une valeur de réglage, lue "
        'par LauncherTheme(accent:), pas un style de widget',
  ),
  (
    file: 'lib/src/features/network/application/phone_import_page.dart',
    rules: {'opacité'},
    reason:
        "CSS embarqué de la page web d'import téléphone, pas un widget Flutter",
  ),
  (
    file: 'lib/main.dart',
    rules: {'fontSize', 'fontFamily', 'TextStyle', 'couleur'},
    reason:
        'écran de secours (_DiagnosticApp) affiché avant tout thème ou '
        'configuration : volontairement autonome',
  ),
];
