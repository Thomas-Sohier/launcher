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

  test('aucune longueur chiffrée à la main dans un widget', () {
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
      for (final (:line, :rule, :snippet) in _handMadeLengths(source)) {
        if (_isExempt(path, rule)) continue;
        violations.add('$path:$line [$rule] $snippet');
      }
    }
    expect(
      violations,
      isEmpty,
      reason:
          '${violations.length} longueur(s) chiffrée(s) à la main :\n'
          '${violations.join('\n')}',
    );
  });

  test('les longueurs chiffrées à la main sont bien reconnues', () {
    List<String> rules(String source) => [
      for (final found in _handMadeLengths(source)) found.rule,
    ];
    expect(rules('Radius.circular(8)'), ['rayonLittéral']);
    expect(rules('Radius.circular(size.height * .22)'), ['rayonLittéral']);
    expect(rules('EdgeInsets.all(8)'), ['longueur']);
    expect(rules('EdgeInsets.symmetric(\n  horizontal: 2.5,\n)'), ['longueur']);
    expect(rules('const SizedBox(height: 28)'), ['longueur']);
    expect(rules('SizedBox(width: surfaces.gap * 1.5)'), ['roleCalculé']);
    expect(rules('left: metrics.dockGap / 2,'), ['roleCalculé']);
    expect(rules('left: .5 * context.style.home.gap,'), ['roleCalculé']);
    // A circle, nothing, a role and a comment.
    expect(rules('Radius.circular(size.height / 2)'), isEmpty);
    expect(rules('EdgeInsets.fromLTRB(side, 0, side, 0)'), isEmpty);
    expect(rules('SizedBox(height: surfaces.gap2)'), isEmpty);
    expect(rules('// SizedBox(height: 28)'), isEmpty);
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

/// Arguments of the calls [_lengthCall] names, parentheses included.
final _lengthCall = RegExp(
  r'\b(Radius\.(?:circular|elliptical)|EdgeInsets(?:Directional)?\.\w+'
  r'|SizedBox(?:\.\w+)?)\(',
);

/// A number that stands alone: not a part of a name, and not zero.
final _number = RegExp(r'(?<![\w.])(?!0(?:\.0+)?(?![\d.]))(?:\d*\.)?\d+\b');

/// Half of a side: the radius of a circle or of a pill.
final _half = RegExp(r'/\s*2(?![\d.])');

const _role =
    r'(?:context\.style|style|surfaces|metrics|home|settings|connections'
    r'|controllers|keyboard|modal|quick|space|radii|focus|launch|gameConfig)'
    r'(?:\.\w+)+(?:\([^()\n]*\))?';

/// A role of the theme times or over a number, or a fraction times a role.
final _computedRole = RegExp(
  '\\b$_role\\s*[*/]\\s*-?\\.?\\d[\\d.]*'
  '|(?<![\\w.])\\d*\\.\\d+\\s*\\*\\s*$_role',
);

List<({int line, String rule, String snippet})> _handMadeLengths(String text) {
  // Comments out, lines kept.
  final source = text.replaceAll(RegExp(r'^[ \t]*//.*$', multiLine: true), '');
  final lines = source.split('\n');
  ({int line, String rule, String snippet}) at(int offset, String rule) {
    final line = '\n'.allMatches(source.substring(0, offset)).length;
    return (line: line + 1, rule: rule, snippet: lines[line].trim());
  }

  final found = <({int line, String rule, String snippet})>[];
  for (final match in _lengthCall.allMatches(source)) {
    var depth = 1;
    var close = match.end;
    while (close < source.length && depth > 0) {
      final ch = source[close];
      if (ch == '(') depth++;
      if (ch == ')') depth--;
      close++;
    }
    if (depth != 0) continue;
    // A computed role is found on its own below.
    var args = source
        .substring(match.end, close - 1)
        .replaceAll(_computedRole, '');
    final radius = match.group(1)!.startsWith('Radius');
    if (radius) {
      args = args.replaceAll(_half, '');
    } else if (match.group(1)!.startsWith('SizedBox')) {
      // Only its own sizes, not what its child is made of.
      final child = args.indexOf(RegExp(r'\bchild\s*:'));
      if (child >= 0) args = args.substring(0, child);
    }
    if (_number.hasMatch(args)) {
      found.add(at(match.start, radius ? 'rayonLittéral' : 'longueur'));
    }
  }
  for (final match in _computedRole.allMatches(source)) {
    found.add(at(match.start, 'roleCalculé'));
  }
  return found;
}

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
    file: 'packages/launcher_ui/lib/src/widgets/focus_frame.dart',
    rules: {'roleCalculé'},
    reason:
        'trait peint à cheval sur son contour : la moitié de son épaisseur '
        'est de la géométrie',
  ),
  (
    file: 'lib/main.dart',
    rules: {
      'fontSize',
      'fontFamily',
      'TextStyle',
      'couleur',
      'longueur',
      'rayonLittéral',
    },
    reason:
        'écran de secours (_DiagnosticApp) affiché avant tout thème ou '
        'configuration : volontairement autonome',
  ),
];
