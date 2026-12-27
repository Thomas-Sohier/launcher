// Settings rows with several values: one way of editing them, A to enter,
// ←/→ to change, A to save, B to cancel.

import 'dart:ui' show Color;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

void main() {
  RowDef row(String label) => [
    for (final category in kSettingsSchema)
      for (final r in category.rows) ...[r, ...r.subRows],
  ].firstWhere((r) => r.label == label);

  /// Settings open with the cursor on the row [label].
  Future<(ProviderContainer, _Config, void Function(NavKey))> open(
    String label, [
    Settings settings = const Settings(),
  ]) async {
    final config = _Config(settings);
    final container = ProviderContainer(
      overrides: [
        configProvider.overrideWith(() => config),
        assetsRootProvider.overrideWithValue('/unused'),
      ],
    );
    addTearDown(container.dispose);
    await container.read(configProvider.future);
    container.read(shellControllerProvider.notifier).openSettings();
    final nav = container.read(settingsNavProvider.notifier);
    var found = false;
    for (var cat = 0; cat < kSettingsSchema.length && !found; cat++) {
      final rows = kSettingsSchema[cat].rows;
      for (var r = 0; r < rows.length && !found; r++) {
        if (rows[r].label == label && !rows[r].isSubMenu) {
          nav.selectCategory(cat);
          nav.intoContent();
          if (container.read(settingsNavProvider).rowIndex != r) {
            expect(nav.selectRow(r), isTrue, reason: label);
          }
          found = true;
        } else if (rows[r].isSubMenu) {
          final subIndex = rows[r].subRows.indexWhere((s) => s.label == label);
          if (subIndex >= 0) {
            nav.selectCategory(cat);
            nav.intoContent();
            nav.selectRow(r);
            expect(nav.openSubMenu(), isTrue, reason: label);
            if (container.read(settingsNavProvider).rowIndex != subIndex) {
              expect(nav.selectRow(subIndex), isTrue, reason: label);
            }
            found = true;
          }
        }
      }
    }
    expect(found, isTrue, reason: 'Row not found: $label');
    return (
      container,
      config,
      container.read(shellControllerProvider.notifier).navigate,
    );
  }

  int? edited(ProviderContainer c) => c.read(settingsNavProvider).editValue;

  test(
    'a list is entered, walked, clamped, cancelled and saved once',
    () async {
      final (container, config, press) = await open('Accent colour');

      press(NavKey.a);
      expect(edited(container), 0);
      press(NavKey.left);
      press(NavKey.l);
      press(NavKey.r);
      expect(edited(container), 0);
      for (var i = 0; i < 20; i++) {
        press(NavKey.right);
      }
      expect(edited(container), settingsAccentChoices.length - 1);
      press(NavKey.b);
      await pumpEventQueue();
      expect(edited(container), isNull);
      expect(config.saved, isEmpty);

      press(NavKey.a);
      expect(edited(container), 0);
      press(NavKey.right);
      expect(config.saved, isEmpty);
      press(NavKey.a);
      await pumpEventQueue();
      expect(edited(container), isNull);
      expect(config.saved.single.accent, settingsAccentChoices[1].color);
    },
  );

  test('the accents are walked in both directions of their grid', () async {
    final (container, config, press) = await open('Accent colour');
    final row = container.read(settingsNavProvider).rowIndex;

    press(NavKey.a);
    press(NavKey.up);
    expect(edited(container), 0);
    press(NavKey.right);
    press(NavKey.down);
    expect(edited(container), 4);
    press(NavKey.down);
    expect(edited(container), 4);
    press(NavKey.up);
    expect(edited(container), 1);
    press(NavKey.down);
    press(NavKey.a);
    await pumpEventQueue();
    expect(config.saved.single.accent, settingsAccentChoices[4].color);
    expect(container.read(settingsNavProvider).rowIndex, row);

    // Out of the block, the arrows leave it.
    press(NavKey.down);
    expect(container.read(settingsNavProvider).rowIndex, isNot(row));
  });

  test('a custom accent takes the first place of the grid', () async {
    final (container, _, press) = await open(
      'Accent colour',
      const Settings(accent: Color(0xFFE60012)),
    );
    press(NavKey.a);
    expect(edited(container), -1);
    press(NavKey.down);
    expect(edited(container), 2);
    press(NavKey.right);
    // The last line only has one colour.
    press(NavKey.down);
    expect(edited(container), 5);
    // Back to the column it was left from.
    press(NavKey.up);
    expect(edited(container), 3);
  });

  test('up and down do nothing while another list is being set', () async {
    final (container, _, press) = await open('Tile shape');
    press(NavKey.a);
    final value = edited(container);
    press(NavKey.down);
    press(NavKey.up);
    expect(edited(container), value);
  });

  test('a custom value is shown, kept, and only replaced on purpose', () async {
    const custom = Settings(
      home: HomeSettings(folderSources: {'steam', 'from-a-newer-version'}),
      user: UserSettings(avatar: 'photos/me.png'),
    );
    const strings = AppStrings('en');
    final picture = row('Picture').editor!;
    expect(picture.position(custom), -1);
    expect(picture.label(custom, -1, strings), 'me.png');

    final (container, config, press) = await open(
      'Folder organisation',
      custom,
    );
    press(NavKey.a);
    expect(edited(container), -1);
    press(NavKey.a);
    await pumpEventQueue();
    expect(config.saved, isEmpty);

    // Away and back to the custom value: still nothing to write.
    press(NavKey.a);
    press(NavKey.right);
    press(NavKey.left);
    press(NavKey.left);
    expect(edited(container), -1);
    press(NavKey.a);
    await pumpEventQueue();
    expect(config.saved, isEmpty);

    press(NavKey.a);
    press(NavKey.right);
    press(NavKey.a);
    await pumpEventQueue();
    // "None" keeps the names this version does not know.
    expect(config.saved.single.home.folderSources, {'from-a-newer-version'});
  });

  test('the effect volume is a number, 5 to 100 %, by 5 or 20', () async {
    final (container, config, press) = await open(
      'Effect volume',
      const Settings(sound: SoundSettings(volume: .73)),
    );
    press(NavKey.a);
    expect(edited(container), 73);
    press(NavKey.right);
    expect(edited(container), 78);
    press(NavKey.r);
    press(NavKey.r);
    expect(edited(container), 100);
    for (var i = 0; i < 6; i++) {
      press(NavKey.l);
    }
    expect(edited(container), 5);
    press(NavKey.a);
    await pumpEventQueue();
    expect(config.saved.single.sound.volume, .05);
  });

  test('no multi-value row changes on a single A', () async {
    var checked = 0;
    for (final category in kSettingsSchema) {
      for (final def in [
        for (final r in category.rows) ...[r, ...r.subRows],
      ]) {
        if (def.editor != null) {
          expect(def.action, isNull, reason: def.label);
          expect(def.toggle, isNull, reason: def.label);
          if (def.needs != null) continue;
          final (container, config, press) = await open(def.label);
          press(NavKey.a);
          await pumpEventQueue();
          expect(edited(container), isNotNull, reason: def.label);
          expect(config.saved, isEmpty, reason: def.label);
          checked++;
        } else if (def.action != null && def.value != null) {
          // What still acts at once shows no list: it opens, runs, types or
          // learns.
          expect(
            def.navigates ||
                def.isCommand ||
                def.opensKeyboard ||
                // A switch; its value only says there is no radio.
                def.action == SettingsRowAction.toggleWifi ||
                def.action == SettingsRowAction.toggleBluetooth ||
                def.action == SettingsRowAction.reassignGuide,
            isTrue,
            reason: def.label,
          );
        }
      }
    }
    expect(checked, greaterThanOrEqualTo(11));
  });
}

class _Config extends ConfigNotifier {
  _Config(this.initial);

  final Settings initial;
  final saved = <Settings>[];

  @override
  Future<LauncherConfig> build() async =>
      LauncherConfig(settings: initial, sections: const []);

  @override
  Future<void> saveSettings(Settings settings) async {
    saved.add(settings);
    state = AsyncData(LauncherConfig(settings: settings, sections: const []));
  }
}
