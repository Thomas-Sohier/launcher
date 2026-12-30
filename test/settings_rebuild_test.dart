import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/settings/application/settings_hints.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_container.dart';
import 'package:switch_launcher/src/features/system/models/system_info.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/system_providers.dart';
import 'package:switch_launcher/src/shared/diagnostics/build_counter.dart';

void main() {
  testWidgets('adjusting a stepper rebuilds only its own row', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final container = ProviderContainer(
      overrides: [assetsRootProvider.overrideWithValue('/unused')],
    );
    addTearDown(container.dispose);
    final page = BuildCounter();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: SettingsContainer(buildCounter: page)),
      ),
    );
    final nav = container.read(settingsNavProvider.notifier);
    final appearance = kSettingsSchema.indexWhere(
      (c) => c.title == 'Appearance',
    );
    nav.selectCategory(appearance);
    nav.intoContent();
    nav.down(); // "Interface size" stepper row
    expect(nav.startEditing(100), isTrue);
    await tester.pumpAndSettle();

    final rebuilt = <String, int>{};
    debugOnRebuildDirtyWidget = (element, _) {
      final type = element.widget.runtimeType.toString();
      rebuilt[type] = (rebuilt[type] ?? 0) + 1;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    final builds = page.builds;
    expect(nav.adjust(1), isTrue);
    await tester.pump(const Duration(milliseconds: 50));
    debugOnRebuildDirtyWidget = null;

    expect(page.builds, builds);
    expect(rebuilt['SettingsSidebar'], isNull);
    expect(rebuilt['SettingsContentPane'], isNull);
    expect(rebuilt['SettingRowTile'], 1);
  });

  testWidgets('changing category rebuilds the two entries concerned', (
    tester,
  ) async {
    final container = await _open(tester);
    final nav = container.read(settingsNavProvider.notifier);
    final rebuilt = await _rebuiltBy(tester, nav.down);
    expect(rebuilt['SettingsSidebar'], isNull);
    expect(rebuilt['SidebarItem'], 2);
    // Same hints for both categories.
    expect(rebuilt['_SettingsHintHost'], isNull);
    expect(rebuilt['ControllerHint'], isNull);

    final entered = await _rebuiltBy(tester, nav.intoContent);
    expect(entered['SidebarItem'], 1);
    expect(find.text('Back'), findsOneWidget);
  });

  testWidgets('a move between two like rows leaves the hints alone', (
    tester,
  ) async {
    final container = await _open(tester);
    final nav = container.read(settingsNavProvider.notifier);
    // "Appearance": after the block of colours and the stepper, two switches
    // one under the other share the same hint.
    final appearance = kSettingsSchema.indexWhere(
      (c) => c.title == 'Appearance',
    );
    nav.selectCategory(appearance);
    nav.intoContent();
    nav.down(); // Interface size (stepper)
    nav.down(); // Interface animations (switch)
    await tester.pumpAndSettle();
    final hints = container.read(settingsHintsProvider);
    final rebuilt = await _rebuiltBy(tester, nav.down);
    expect(container.read(settingsHintsProvider), hints);
    expect(rebuilt['SettingRowTile'], 2);
    expect(rebuilt['_SettingsHintHost'], isNull);
    expect(rebuilt['ControllerHint'], isNull);
  });

  testWidgets('a late machine reading rebuilds only the rows showing it', (
    tester,
  ) async {
    final reading = Completer<SystemInfo>();
    final container = await _open(tester, system: reading.future);
    final rebuilt = await _rebuiltBy(
      tester,
      () => reading.complete(const SystemInfo(machine: 'console-test')),
    );
    expect(rebuilt['SettingsPage'], isNull);
    expect(rebuilt['SettingsContentPane'], isNull);
    expect(rebuilt['SettingRowTile'], isNull);
    expect(rebuilt['ControllerHint'], isNull);

    // The System information sub-menu still shows it.
    final nav = container.read(settingsNavProvider.notifier);
    final system = kSettingsSchema.indexWhere((c) => c.title == 'System');
    final info = kSettingsSchema[system].rows.indexWhere(
      (r) => r.label == 'System information',
    );
    nav.selectCategory(system);
    nav.intoContent();
    nav.selectRow(info);
    expect(nav.openSubMenu(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('console-test'), findsOneWidget);
  });
}

Future<ProviderContainer> _open(
  WidgetTester tester, {
  Future<SystemInfo>? system,
}) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  final container = ProviderContainer(
    overrides: [
      assetsRootProvider.overrideWithValue('/unused'),
      systemInfoProvider.overrideWith(
        (ref) => system ?? Future.value(const SystemInfo()),
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: SettingsContainer()),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<Map<String, int>> _rebuiltBy(
  WidgetTester tester,
  void Function() change,
) async {
  final rebuilt = <String, int>{};
  debugOnRebuildDirtyWidget = (element, _) {
    final type = element.widget.runtimeType.toString();
    rebuilt[type] = (rebuilt[type] ?? 0) + 1;
  };
  addTearDown(() => debugOnRebuildDirtyWidget = null);
  change();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  debugOnRebuildDirtyWidget = null;
  return rebuilt;
}
