import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/launcher_scope_host.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/options/application/options_menu_provider.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/features/options/presentation/options_menu.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

CatalogApplicationAdapter _app({String id = 'one', String title = 'One'}) =>
    CatalogApplicationAdapter(
      namespace: 'local',
      sourceId: id,
      title: title,
      source: const CatalogSource(kind: CatalogSourceKind.manual),
      launchSpec: ApplicationLaunchSpec(
        executable: '/usr/bin/$id',
        arguments: const ['--fullscreen'],
      ),
    );

OptionsMenuState _state({bool canClose = false}) =>
    OptionsMenuState(node: _app(), canClose: canClose);

void main() {
  test('the menu opens on Play and hides Close while idle', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final modal = container.read(modalProvider.notifier);

    expect(container.read(optionsMenuProvider), isNull);
    modal.show(_state());
    final state = container.read(optionsMenuProvider);
    expect(state?.selected, OptionsRow.play);
    expect(state?.rows, [
      OptionsRow.play,
      OptionsRow.configure,
      OptionsRow.favorite,
      OptionsRow.details,
      OptionsRow.remove,
    ]);

    modal.hide();
    expect(container.read(optionsMenuProvider), isNull);
  });

  test('the highlight wraps around the visible rows', () {
    final menu = _state();
    expect(menu.moved(-1).selected, OptionsRow.remove);
    expect(menu.moved(-1).moved(1).selected, OptionsRow.play);
  });

  test('Close software is only offered for the running application', () {
    final menu = _state(canClose: true);
    expect(menu.rows, [
      OptionsRow.play,
      OptionsRow.configure,
      OptionsRow.favorite,
      OptionsRow.details,
      OptionsRow.remove,
      OptionsRow.close,
    ]);
    expect(menu.moved(-1).selected, OptionsRow.close);
  });

  test('the details panel has no selection to move', () {
    final details = _state().copyWith(detailsVisible: true);
    expect(details.moved(1), same(details));
    expect(details.copyWith(detailsVisible: false).detailsVisible, isFalse);
  });

  testWidgets('the menu lists its rows with button hints', (tester) async {
    await tester.pumpWidget(_menu(canClose: true));

    expect(find.text('One'), findsOneWidget);
    expect(find.text('Play'), findsOneWidget);
    expect(find.text('Game profile (performance & graphics)'), findsOneWidget);
    expect(find.text('Add to favourites'), findsOneWidget);
    expect(find.text('Technical details'), findsOneWidget);
    expect(find.text('Remove from the list'), findsOneWidget);
    expect(find.text('Close software'), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
    expect(find.text('B'), findsOneWidget);
  });

  testWidgets('the details panel shows the launch description', (tester) async {
    await tester.pumpWidget(_menu(details: true));

    expect(find.text('Source'), findsOneWidget);
    // Under the name, and on the Source line.
    expect(find.text('Local'), findsNWidgets(2));
    expect(find.text('/usr/bin/one --fullscreen'), findsOneWidget);
    expect(find.text('local:one'), findsOneWidget);
    expect(find.text('Remove from the list'), findsNothing);
    // The panel is read-only: only the way back is hinted.
    expect(find.text('A'), findsNothing);
  });

  testWidgets('the menu renders nothing while closed', (tester) async {
    await tester.pumpWidget(_menu(closed: true));

    expect(find.text('One'), findsNothing);
  });
}

Widget _menu({
  bool canClose = false,
  bool details = false,
  bool closed = false,
}) => MaterialApp(
  theme: LauncherTheme(accent: Colors.cyan).material,
  home: ProviderScope(
    overrides: [
      settingsProvider.overrideWithValue(
        const Settings(statusBar: StatusBarSettings(showClock: false)),
      ),
      optionsMenuProvider.overrideWithValue(
        closed
            ? null
            : _state(canClose: canClose).copyWith(detailsVisible: details),
      ),
    ],
    child: const LauncherScopeHost(child: OptionsMenu()),
  ),
);
