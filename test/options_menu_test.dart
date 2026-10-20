import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/options/application/options_menu_provider.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/features/options/presentation/options_menu.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

CatalogApplicationAdapter _app({String id = 'one', String title = 'One'}) =>
    CatalogApplicationAdapter(
      namespace: 'local',
      sourceId: id,
      title: title,
      source: const CatalogSource(kind: CatalogSourceKind.local),
      launchSpec: ApplicationLaunchSpec(
        executable: '/usr/bin/$id',
        arguments: const ['--fullscreen'],
        profile: AppProfile.pausable,
      ),
    );

OptionsMenuState _state({bool canClose = false}) =>
    OptionsMenuState(node: _app(), canClose: canClose);

void main() {
  test('the menu opens on Informations and hides Close while idle', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final menu = container.read(optionsMenuProvider.notifier);

    expect(container.read(optionsMenuProvider), isNull);
    menu.show(_app());
    final state = container.read(optionsMenuProvider);
    expect(state?.selected, OptionsRow.details);
    expect(state?.rows, [OptionsRow.details, OptionsRow.remove]);

    menu.hide();
    expect(container.read(optionsMenuProvider), isNull);
  });

  test('the highlight wraps around the visible rows', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final menu = container.read(optionsMenuProvider.notifier);
    menu.show(_app());

    menu.move(-1);
    expect(container.read(optionsMenuProvider)?.selected, OptionsRow.remove);
    menu.move(1);
    expect(container.read(optionsMenuProvider)?.selected, OptionsRow.details);
  });

  test('Close software is only offered for the running application', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final menu = container.read(optionsMenuProvider.notifier);
    menu.show(_app(), canClose: true);

    expect(container.read(optionsMenuProvider)?.rows, [
      OptionsRow.details,
      OptionsRow.remove,
      OptionsRow.close,
    ]);
    menu.move(-1);
    expect(container.read(optionsMenuProvider)?.selected, OptionsRow.close);
  });

  test('the details panel replaces the list and B brings it back', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final menu = container.read(optionsMenuProvider.notifier);
    menu.show(_app());

    expect(menu.back(), isFalse); // nothing to leave yet
    menu.showDetails();
    expect(container.read(optionsMenuProvider)?.detailsVisible, isTrue);
    // The panel has no selection to move.
    menu.move(1);
    expect(container.read(optionsMenuProvider)?.selected, OptionsRow.details);

    expect(menu.back(), isTrue);
    expect(container.read(optionsMenuProvider)?.detailsVisible, isFalse);
    expect(menu.back(), isFalse);
  });

  testWidgets('the menu lists its rows with button hints', (tester) async {
    await tester.pumpWidget(_menu(canClose: true));

    expect(find.text('Options'), findsOneWidget);
    expect(find.text('One'), findsOneWidget);
    expect(find.text('Informations'), findsOneWidget);
    expect(find.text('Remove from the list'), findsOneWidget);
    expect(find.text('Close software'), findsOneWidget);
    expect(find.text('A'), findsOneWidget);
    expect(find.text('B'), findsOneWidget);
  });

  testWidgets('the details panel shows the launch description', (tester) async {
    await tester.pumpWidget(_menu(details: true));

    expect(find.text('Source'), findsOneWidget);
    expect(find.text('Local'), findsOneWidget);
    expect(find.text('/usr/bin/one --fullscreen'), findsOneWidget);
    expect(find.text('local:one'), findsOneWidget);
    expect(find.text('Remove from the list'), findsNothing);
    // The panel is read-only: only Back is hinted.
    expect(find.text('A'), findsNothing);
  });

  testWidgets('the menu renders nothing while closed', (tester) async {
    await tester.pumpWidget(_menu(closed: true));

    expect(find.text('Options'), findsNothing);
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
      settingsProvider.overrideWithValue(const Settings(showClock: false)),
      optionsMenuProvider.overrideWith(
        () => _OptionsPreview(
          closed
              ? null
              : _state(canClose: canClose).copyWith(detailsVisible: details),
        ),
      ),
    ],
    child: const OptionsMenu(),
  ),
);

class _OptionsPreview extends OptionsMenuNotifier {
  _OptionsPreview(this.initial);

  final OptionsMenuState? initial;

  @override
  OptionsMenuState? build() => initial;
}
