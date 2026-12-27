import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/shell/input/press_again.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_rows.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_sections.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

void main() {
  final rows = [for (final category in kSettingsSchema) ...category.rows];

  test('every category and row identifier names exactly one of them', () {
    expect([
      for (final category in kSettingsSchema) category.id,
    ], unorderedEquals(SettingsCategoryId.values));
    expect([
      for (final row in rows) ?row.id,
    ], unorderedEquals(SettingsRowId.values));
  });

  testWidgets('the heading of a category comes from the schema', (
    tester,
  ) async {
    const strings = AppStrings('en');
    for (final category in kSettingsSchema) {
      await tester.pumpWidget(
        MaterialApp(
          home: LauncherScope(
            theme: LauncherTheme(accent: Colors.cyan),
            strings: strings,
            assetsRoot: '',
            child: LauncherStyleScope.settings(
              child: SettingsCategoryHeading(category.id),
            ),
          ),
        ),
      );
      final heading = tester.widget<ConsoleCategoryHeading>(
        find.byType(ConsoleCategoryHeading),
      );
      expect(heading.icon, category.icon);
      expect(heading.title, strings.text(category.label));
      expect(heading.subtitle, category.subtitle);
    }
  });

  testWidgets('a key that aims at no row of the pane is not silent', (
    tester,
  ) async {
    await tester.pumpWidget(
      SettingsRowsScope(
        rows: kSettingsSchema
            .firstWhere((c) => c.id == SettingsCategoryId.audio)
            .rows,
        rowKeys: const [],
        structure: const SettingsStructure(),
        settings: const Settings(),
        preview: null,
        child: const SettingsRows(
          before: {SettingsRowId.wifi: SizedBox.shrink()},
        ),
      ),
    );
    expect(tester.takeException(), isA<AssertionError>());
  });

  test('the global game configuration counts what its profile holds', () {
    final row = rows.lastWhere(
      (row) => row.label == 'Global game configuration',
    );
    String value(int count) => row.value!(
      SettingsView(
        guideBinding: Binding.guideButton(),
        gamepadCount: 0,
        globalProfileSettings: count,
      ),
      const Settings(),
      const AppStrings('fr'),
    );
    expect(value(0), isEmpty);
    expect(value(1), '1 réglage');
    expect(value(3), '3 réglages');
  });

  test('the brightness is greyed on an external screen', () {
    final row = rows.firstWhere(
      (row) => row.machine == MachineSetting.brightness,
    );
    String? reason({required bool external}) => row.unavailable!(
      SettingsView(
        guideBinding: Binding.guideButton(),
        gamepadCount: 0,
        machine: MachineValues(
          loaded: true,
          brightness: .5,
          externalScreen: external,
        ),
      ),
    );
    expect(reason(external: false), isNull);
    expect(reason(external: true), 'Not available on this screen');
  });

  test('a second press confirms within the window only', () {
    final press = PressAgain();
    Duration at(int seconds) => Duration(seconds: seconds);
    expect(press.press(at(0)), isFalse);
    expect(press.press(at(3)), isTrue);
    expect(press.press(at(4)), isFalse);
    expect(press.press(at(8)), isFalse);
    press.disarm();
    expect(press.press(at(9)), isFalse);
  });
}
