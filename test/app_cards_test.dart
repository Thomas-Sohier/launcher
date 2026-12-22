import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/widgets/app_artwork.dart';

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(
    body: LauncherScope(
      theme: LauncherTheme(accent: Colors.cyan),
      strings: const AppStrings('en'),
      assetsRoot: '/unused',
      child: LauncherStyleScope(
        unit: ResponsiveMetrics.of(const Size(1920, 1080)).scale,
        child: Center(child: child),
      ),
    ),
  ),
);

void main() {
  const fallback = SizedBox(key: ValueKey('fallback'));

  for (final uri in [
    null,
    Uri.parse('file:///nonexistent/a.png'),
    Uri.parse('icons/missing.png'),
  ]) {
    testWidgets('AppArtwork falls back for $uri', (tester) async {
      await tester.pumpWidget(
        _host(
          AppArtwork(artwork: uri, width: 100, height: 100, fallback: fallback),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('fallback')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('a configured image keeps every character of its path', () {
    String? resolved(String icon) => AppArtwork.resolve(
      '/config',
      MenuEntry(id: 'a', title: 'A', exec: 'a', icon: icon).artwork,
    );
    expect(resolved('/art/Hades II #1 100%.png'), '/art/Hades II #1 100%.png');
    expect(resolved('icons/my é app?.png'), '/config/icons/my é app?.png');
    expect(resolved('icons/a%20b.png'), '/config/icons/a%20b.png');
    expect(resolved('file:///art/a%20b.png'), '/art/a b.png');
    expect(resolved(''), isNull);
  }, skip: Platform.isWindows ? 'POSIX paths' : false);

  for (final size in const [Size(200, 200), Size(240, 180), Size(320, 180)]) {
    for (final title in ['Go', 'A very long application title ' * 4]) {
      testWidgets('AppPlaceholderCover $size / ${title.length}', (
        tester,
      ) async {
        await tester.pumpWidget(
          _host(
            SizedBox.fromSize(
              size: size,
              child: AppPlaceholderCover(title: title, height: size.height),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text(title), findsOneWidget);
      });
    }
  }
}
