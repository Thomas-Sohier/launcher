import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/routes/route_containers.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/catalog_tile.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/status_bar.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_row.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/presentation/overlay_menu.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

void main() {
  testWidgets('navigation preserves unrelated home subtrees', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // The focus frame pulses forever; the accessibility setting freezes it
    // so pumpAndSettle can settle.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWithValue(
          const Settings(statusBar: StatusBarSettings(showClock: false)),
        ),
        sectionsProvider.overrideWithValue([
          CatalogApplicationSection(
            name: 'Apps',
            entries: [
              const MenuEntry(
                id: 'one',
                title: 'Same title',
                exec: 'one',
              ).toCatalogApplication(),
              const MenuEntry(
                id: 'two',
                title: 'Same title',
                exec: 'two',
              ).toCatalogApplication(),
              const MenuEntry(
                id: 'three',
                title: 'Third',
                exec: 'three',
              ).toCatalogApplication(),
              const MenuEntry(
                id: 'four',
                title: 'Fourth',
                exec: 'four',
              ).toCatalogApplication(),
            ],
          ),
        ]),
        assetsRootProvider.overrideWithValue('/unused'),
        appControllerProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: HomeContainer()),
      ),
    );
    final status = tester.widget<StatusBar>(find.byType(StatusBar));
    final focus = container.read(focusProvider.notifier);
    final rebuilt = <String>[];
    debugOnRebuildDirtyWidget = (element, _) {
      final type = element.widget.runtimeType.toString();
      if (type == 'CatalogTile' || type == 'Dock' || type == 'FocusFrame') {
        rebuilt.add(type);
      }
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    focus.right();
    await tester.pumpAndSettle();
    debugOnRebuildDirtyWidget = null;
    // Moving the cursor never rebuilds a tile or the dock: only the frame it
    // leaves and the one it reaches.
    expect(rebuilt, ['FocusFrame', 'FocusFrame']);
    expect(find.byType(CatalogTile), findsWidgets);
    expect(tester.widget<TileRow>(find.byType(TileRow)).selectedIndex, 1);
    expect(identical(status, tester.widget(find.byType(StatusBar))), isTrue);

    focus.down();
    await tester.pumpAndSettle();
    final tiles = tester.widget<TileRow>(find.byType(TileRow));
    focus.right();
    await tester.pumpAndSettle();
    expect(identical(tiles, tester.widget(find.byType(TileRow))), isTrue);

    container.read(overlayProvider.notifier).show();
    await tester.pumpAndSettle();
    final overlay = tester.widget<OverlayMenu>(find.byType(OverlayMenu));
    container.read(overlayProvider.notifier).move(1);
    await tester.pumpAndSettle();
    expect(identical(overlay, tester.widget(find.byType(OverlayMenu))), isTrue);
    expect(identical(tiles, tester.widget(find.byType(TileRow))), isTrue);
    expect(identical(status, tester.widget(find.byType(StatusBar))), isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
