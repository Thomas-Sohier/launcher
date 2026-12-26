// The quick menu fits every target screen without scrolling, the status strip's
// room included; at large interface sizes it scrolls and never overflows.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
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
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class _Settings extends QuickSettingsNotifier {
  @override
  QuickSettings build() => const QuickSettings(
    brightness: .5,
    volume: .5,
    profiles: ['low-power', 'balanced', 'performance', 'custom'],
    profile: 'balanced',
    gpuClock: GpuClockRange(min: 800, max: 2700, current: 800, manual: false),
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
        if (scale == 1) {
          expect(scroll.position.maxScrollExtent, 0);
        } else {
          // The focused row is on screen.
          final view = tester.getRect(find.byType(Scrollable));
          expect(
            view.contains(tester.getCenter(find.text('Luminosité'))),
            isTrue,
          );
        }
        await tester.pumpWidget(const SizedBox());
      });

      for (final (tab, selected, expectedLabel) in const [
        (QuickMenuTab.graphics, QuickRow.sharpness, 'Netteté'),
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
    final unit = ModalStyle.unitFor(1600, 1);
    // FocusFrame draws ~12.5 * unit outside its child: keep clear of header.
    expect(barRect.top - scrollRect.top, greaterThanOrEqualTo(16 * unit));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a graphics tab without rows hints at no action on a row', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1920, 1080);
    addTearDown(tester.view.reset);
    const strings = AppStrings('en');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // TDP, a row of the controls tab with a help bubble.
          quickMenuStateProvider.overrideWithValue(
            const QuickMenuState(
              tab: QuickMenuTab.graphics,
              selected: QuickRow.tdp,
            ),
          ),
          quickSettingsProvider.overrideWith(_Settings.new),
          perfMenuProvider.overrideWith(_Perf.new),
        ],
        child: MaterialApp(
          home: LauncherScope(
            theme: LauncherTheme(accent: const Color(0xFF38BDF8)),
            strings: strings,
            assetsRoot: '',
            child: const Scaffold(body: QuickMenu()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No graphics enhancements detected'), findsOneWidget);
    expect(find.text(strings.text('Adjust')), findsNothing);
    expect(find.text(strings.text('Help')), findsNothing);
    expect(find.text(strings.text('Reset')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
