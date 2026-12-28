import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/home/models/home_layout.dart';
import 'package:switch_launcher/src/features/home/presentation/home_screen.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

void main() {
  group('HomeSettings wallpaper dim & blur', () {
    test('defaults to 0.0 and omits keys from Settings.toMap()', () {
      const settings = Settings();
      expect(settings.home.wallpaperDim, 0.0);
      expect(settings.home.wallpaperBlur, 0.0);

      final map = settings.toMap();
      expect(map.containsKey('wallpaper_dim'), isFalse);
      expect(map.containsKey('wallpaper_blur'), isFalse);
    });

    test('parses valid values and round-trips through Settings.toMap()', () {
      final parsed = Settings.fromMap(const {
        'wallpaper_dim': 0.35,
        'wallpaper_blur': 12.5,
      });
      expect(parsed.home.wallpaperDim, 0.35);
      expect(parsed.home.wallpaperBlur, 12.5);

      final map = parsed.toMap();
      expect(map['wallpaper_dim'], 0.35);
      expect(map['wallpaper_blur'], 12.5);
      expect(Settings.fromMap(map), parsed);
    });

    test('clamps out-of-range values on parse', () {
      final low = Settings.fromMap(const {
        'wallpaper_dim': -0.25,
        'wallpaper_blur': -10,
      });
      expect(low.home.wallpaperDim, HomeSettings.minWallpaperDim);
      expect(low.home.wallpaperBlur, HomeSettings.minWallpaperBlur);

      final high = Settings.fromMap(const {
        'wallpaper_dim': 1.5,
        'wallpaper_blur': 48,
      });
      expect(high.home.wallpaperDim, HomeSettings.maxWallpaperDim);
      expect(high.home.wallpaperBlur, HomeSettings.maxWallpaperBlur);
    });

    test(
      'copyWith, equality and HomeLayout.fromSettings carry both values',
      () {
        final settings = const Settings().copyWith(
          home: const HomeSettings(
            background: 'bg.png',
            wallpaperDim: 0.4,
            wallpaperBlur: 8.0,
          ),
        );
        final layout = HomeLayout.fromSettings(settings);
        expect(layout.wallpaperDim, 0.4);
        expect(layout.wallpaperBlur, 8.0);
        expect(
          layout,
          const HomeLayout(
            background: 'bg.png',
            wallpaperDim: 0.4,
            wallpaperBlur: 8.0,
          ),
        );
        expect(
          layout.hashCode,
          const HomeLayout(
            background: 'bg.png',
            wallpaperDim: 0.4,
            wallpaperBlur: 8.0,
          ).hashCode,
        );
        expect(
          layout ==
              const HomeLayout(
                background: 'bg.png',
                wallpaperDim: 0.2,
                wallpaperBlur: 8.0,
              ),
          isFalse,
        );
      },
    );
  });

  group('HomeScreen wallpaper layer', () {
    final theme = LauncherTheme(accent: const Settings().accent);

    Widget host(HomeLayout layout) => MaterialApp(
      theme: theme.material,
      home: LauncherScope(
        theme: theme,
        strings: const AppStrings('en'),
        assetsRoot: '',
        child: Scaffold(
          body: SizedBox(
            width: 1280,
            height: 720,
            child: HomeScreen(
              layout: layout,
              tilesBuilder: (_) => const SizedBox.shrink(),
              dockBuilder: (_) => const SizedBox.shrink(),
              footerBuilder: (_) => const SizedBox.shrink(),
              statusBuilder: (_) => const SizedBox.shrink(),
              bandBuilder: (_) => const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );

    testWidgets('does not insert blur or dim layers at defaults', (
      tester,
    ) async {
      await tester.pumpWidget(host(const HomeLayout(background: 'bg.png')));
      expect(find.byType(ImageFiltered), findsNothing);
      expect(find.byType(Opacity), findsNothing);
    });

    testWidgets('inserts dim scrim only when wallpaperDim > 0', (tester) async {
      await tester.pumpWidget(
        host(const HomeLayout(background: 'bg.png', wallpaperDim: 0.5)),
      );
      expect(find.byType(ImageFiltered), findsNothing);
      final opacity = tester.widget<Opacity>(find.byType(Opacity));
      expect(opacity.opacity, 0.5);
    });

    testWidgets('inserts blur only when wallpaperBlur > 0 with background', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(const HomeLayout(background: 'bg.png', wallpaperBlur: 6.0)),
      );
      expect(find.byType(ImageFiltered), findsOneWidget);
      expect(find.byType(Opacity), findsNothing);
    });

    testWidgets('skips blur when no background image is configured', (
      tester,
    ) async {
      await tester.pumpWidget(host(const HomeLayout(wallpaperBlur: 6.0)));
      expect(find.byType(ImageFiltered), findsNothing);
    });
  });
}
