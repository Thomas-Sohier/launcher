import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/launcher_scope_host.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_menu.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

class _Settings extends QuickSettingsNotifier {
  @override
  QuickSettings build() => const QuickSettings(
    brightness: 0.5,
    volume: 0.4,
    profiles: ['balanced', 'performance'],
    profile: 'balanced',
  );

  void volume(double v) => state = state.copyWith(volume: v);
}

class _Radios extends ConnectivityNotifier {
  @override
  ConnectivityStatus build() =>
      const ConnectivityStatus(wifi: true, bluetooth: false);
}

void main() {
  testWidgets('a volume step rebuilds only the volume row', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        assetsRootProvider.overrideWithValue('/unused'),
        quickMenuStateProvider.overrideWithValue(const QuickMenuState()),
        quickSettingsProvider.overrideWith(_Settings.new),
        connectivityProvider.overrideWith(_Radios.new),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: LauncherScopeHost(child: QuickMenu())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('40 %'), findsOneWidget);

    final rebuilt = <String, int>{};
    debugOnRebuildDirtyWidget = (element, _) {
      final type = element.widget.runtimeType.toString();
      rebuilt[type] = (rebuilt[type] ?? 0) + 1;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    (container.read(quickSettingsProvider.notifier) as _Settings).volume(0.45);
    await tester.pump();
    debugOnRebuildDirtyWidget = null;

    expect(find.text('45 %'), findsOneWidget);
    expect(find.text('40 %'), findsNothing);
    expect(rebuilt['QuickMenu'], isNull);
    expect(rebuilt['ModalPanel'], isNull);
    expect(rebuilt['QuickRadioTiles'], isNull);
    expect(rebuilt['_Tile'], isNull);
    expect(rebuilt['_Segments'], isNull);
    expect(rebuilt['QuickRowItem'], 1);
  });

  testWidgets('leaving a tile for a row rebuilds the hints, not the panel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        assetsRootProvider.overrideWithValue('/unused'),
        quickSettingsProvider.overrideWith(_Settings.new),
        connectivityProvider.overrideWith(_Radios.new),
      ],
    );
    addTearDown(container.dispose);
    final modal = container.read(modalProvider.notifier);
    modal.show(const QuickMenuState(selected: QuickRow.wifi));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: LauncherScopeHost(child: QuickMenu())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Help'), findsNothing);

    final rebuilt = <String, int>{};
    debugOnRebuildDirtyWidget = (element, _) {
      final type = element.widget.runtimeType.toString();
      rebuilt[type] = (rebuilt[type] ?? 0) + 1;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    // A row with a help bubble.
    modal.show(const QuickMenuState(selected: QuickRow.tdp));
    await tester.pump();
    debugOnRebuildDirtyWidget = null;

    expect(find.text('Help'), findsOneWidget);
    expect(rebuilt['QuickMenu'], isNull);
    expect(rebuilt['ModalPanel'], isNull);
    expect(rebuilt['QuickToggleTiles'], isNull);
    // Only the tile left behind.
    expect(rebuilt['_Tile'], 1);
    expect(rebuilt['_HintFooter'], 1);
  });

  test('quick settings compare by value', () {
    QuickSettings make([String second = 'b']) =>
        QuickSettings(volume: .4, profiles: ['a', second], profile: 'a');
    expect(make(), make());
    expect(make().hashCode, make().hashCode);
    expect(make('c'), isNot(make()));
  });

  test('display and perf menu states compare by value', () {
    PerfMenuState make([int fps = 30]) => PerfMenuState(
      display: DisplayPerfState(fpsLimit: fps, vrs: VrsMode.off),
      appId: 'x',
    );
    expect(make(), make());
    expect(make().hashCode, make().hashCode);
    expect(make().display, make().display);
    expect(make(60), isNot(make()));
    expect(make().copyWith(hasOverride: true), isNot(make()));
  });
}
