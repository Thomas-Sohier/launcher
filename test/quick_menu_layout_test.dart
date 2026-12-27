// The quick menu never overflows; it scrolls like its mock-up, and the focused
// row is always on screen.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_menu.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class _Settings extends QuickSettingsNotifier {
  @override
  QuickSettings build() => const QuickSettings(
    brightness: .5,
    volume: .5,
    profiles: ['low-power', 'balanced', 'performance', 'custom'],
    profile: 'balanced',
    gpuClock: GpuClockRange(min: 800, max: 2700, current: 800, manual: false),
    cpuCores: CpuCoresRange(min: 2, max: 16, current: 16),
  );
}

class _Radios extends ConnectivityNotifier {
  @override
  ConnectivityStatus build() =>
      const ConnectivityStatus(wifi: true, bluetooth: true);
}

class _Sensors extends PadSensorsNotifier {
  @override
  PadSensors build() => const PadSensors(touchpad: true, gyroscope: false);
}

class _Perf extends PerfMenuNotifier {
  @override
  PerfMenuState build() => const PerfMenuState(
    display: DisplayPerfState(
      fpsLimit: 0,
      scalingFilter: ScalingFilter.fsr,
      sharpness: 5,
    ),
    overlay: PerfOverlayLevel.off,
    overlayAvailable: true,
    appId: 'a',
    appTitle: 'A game with a very long title that cannot fit on one line',
    hasOverride: true,
  );
}

void main() {
  for (final size in const [Size(1280, 720), Size(2560, 1600)]) {
    for (final scale in const [1.0, 1.25, 1.5]) {
      testWidgets('$size x$scale controls tab', (tester) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = size;
        addTearDown(tester.view.reset);
        const menu = QuickMenuState();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              quickMenuStateProvider.overrideWithValue(menu),
              quickSettingsProvider.overrideWith(_Settings.new),
              connectivityProvider.overrideWith(_Radios.new),
              padSensorsProvider.overrideWith(_Sensors.new),
              perfMenuProvider.overrideWith(_Perf.new),
            ],
            child: MaterialApp(
              home: LauncherScope(
                theme: LauncherTheme(accent: const Color(0xFF38BDF8)),
                strings: const AppStrings('fr'),
                assetsRoot: '',
                uiScale: scale,
                child: const Scaffold(body: QuickMenu()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final label in const [
          'Luminosité',
          'Volume',
          'Wi-Fi',
          'WireGuard',
          'Mode nuit',
          'Microphone',
        ]) {
          expect(find.text(label), findsOneWidget);
        }
        final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
        final view = tester.getRect(find.byType(Scrollable));
        expect(
          view.contains(tester.getCenter(find.text('Luminosité'))),
          isTrue,
        );
        // On the first row the header is back in view.
        expect(scroll.position.pixels, 0);
        await tester.pumpWidget(const SizedBox());
      });

      for (final (tab, selected, expectedLabel) in const [
        (QuickMenuTab.graphics, QuickRow.sharpness, 'Netteté FSR'),
        (QuickMenuTab.performance, QuickRow.tdp, 'Avancé (CPU & GPU)'),
      ]) {
        testWidgets('$size x$scale ${tab.name} tab', (tester) async {
          tester.view
            ..devicePixelRatio = 1
            ..physicalSize = size;
          addTearDown(tester.view.reset);
          final menu = QuickMenuState(
            tab: tab,
            selected: selected,
            advancedOpen: tab == QuickMenuTab.performance,
          );
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                quickMenuStateProvider.overrideWithValue(menu),
                quickSettingsProvider.overrideWith(_Settings.new),
                connectivityProvider.overrideWith(_Radios.new),
                padSensorsProvider.overrideWith(_Sensors.new),
                perfMenuProvider.overrideWith(_Perf.new),
              ],
              child: MaterialApp(
                home: LauncherScope(
                  theme: LauncherTheme(accent: const Color(0xFF38BDF8)),
                  strings: const AppStrings('fr'),
                  assetsRoot: '',
                  uiScale: scale,
                  child: const Scaffold(body: QuickMenu()),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text(expectedLabel), findsOneWidget);
          await tester.pumpWidget(const SizedBox());
        });
      }
    }
  }

  testWidgets('Brightness focus frame keeps clearance below the header rule', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(2560, 1600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          quickMenuStateProvider.overrideWithValue(const QuickMenuState()),
          quickSettingsProvider.overrideWith(_Settings.new),
          connectivityProvider.overrideWith(_Radios.new),
          padSensorsProvider.overrideWith(_Sensors.new),
          perfMenuProvider.overrideWith(_Perf.new),
        ],
        child: MaterialApp(
          home: LauncherScope(
            theme: LauncherTheme(accent: const Color(0xFF38BDF8)),
            strings: const AppStrings('fr'),
            assetsRoot: '',
            child: const Scaffold(body: QuickMenu()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scrollRect = tester.getRect(find.byType(Scrollable));
    final barRect = tester.getRect(find.byType(ConsoleSliderCard).first);
    final unit = screenUnit(const Size(2560, 1600), 1);
    // FocusFrame draws ~12.5 * unit outside its child: keep clear of header.
    expect(barRect.top - scrollRect.top, greaterThanOrEqualTo(16 * unit));
    await tester.pumpWidget(const SizedBox());
  });

  /// What is drawn as a focus stop, top to bottom then left to right.
  List<QuickItem> drawn(WidgetTester tester) {
    final found = <(QuickItem, Offset)>[
      for (final element in find.byType(Touchable).evaluate())
        if ((element.widget as Touchable).target case TouchItem(
          area: TouchArea.choice,
          value: final QuickItem item,
        ))
          (
            item,
            (element.renderObject! as RenderBox).localToGlobal(Offset.zero),
          ),
    ];
    found.sort(
      (a, b) => a.$2.dy == b.$2.dy
          ? a.$2.dx.compareTo(b.$2.dx)
          : a.$2.dy.compareTo(b.$2.dy),
    );
    return [for (final (item, _) in found) item];
  }

  for (final missing in const [
    <String, EnhancementStatus>{},
    {'mako': EnhancementStatus.notInstalled},
    {
      'mako': EnhancementStatus.notInstalled,
      'optiscaler': EnhancementStatus.notInstalled,
    },
  ]) {
    for (final open in const [false, true]) {
      testWidgets('drawn rows are the ones the keys walk, in order '
          '(${missing.length} missing, folds open: $open)', (tester) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(1280, 720);
        addTearDown(tester.view.reset);
        for (final tab in QuickMenuTab.values) {
          for (final engine in [null, ...QuickSubMenu.values]) {
            final menu = QuickMenuState(
              tab: tab,
              advancedOpen: open,
              graphicsExpertsOpen: open,
              expandedGraphics: engine,
            );
            final container = ProviderContainer(
              overrides: [
                quickMenuStateProvider.overrideWithValue(menu),
                quickSettingsProvider.overrideWith(_Settings.new),
                connectivityProvider.overrideWith(_Radios.new),
                padSensorsProvider.overrideWith(_Sensors.new),
                perfMenuProvider.overrideWith(_Perf.new),
                quickPinsProvider.overrideWithValue(
                  ValueList(const [QuickPin(makoOutput)]),
                ),
                missingEnhancementsProvider.overrideWith(
                  () => _Missing(missing),
                ),
              ],
            );
            await tester.pumpWidget(
              UncontrolledProviderScope(
                key: UniqueKey(),
                container: container,
                child: MaterialApp(
                  home: LauncherScope(
                    theme: LauncherTheme(accent: const Color(0xFF38BDF8)),
                    strings: const AppStrings('fr'),
                    assetsRoot: '',
                    child: const Scaffold(body: QuickMenu()),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            final walked = quickTabLines(
              container.read(quickSectionsProvider).sections,
            ).expand((line) => line).toList();
            expect(drawn(tester), walked, reason: '$tab $engine');
            await tester.pumpWidget(const SizedBox());
            container.dispose();
          }
        }
      });
    }
  }
}

class _Missing extends MissingEnhancementsNotifier {
  _Missing(this._missing);
  final Map<String, EnhancementStatus> _missing;

  @override
  ValueMap<String, EnhancementStatus> build() => ValueMap(_missing);
}
