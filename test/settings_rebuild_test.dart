import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_container.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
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
    nav.down();
    nav.down();
    nav.down();
    nav.down();
    nav.intoContent();
    nav.down();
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
    expect(rebuilt['_SettingsSidebar'], isNull);
    expect(rebuilt['_SettingsContentPane'], isNull);
    expect(rebuilt['SettingRowTile'], 1);
  });
}
