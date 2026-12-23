import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_profile_store.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';

class _Config extends ConfigNotifier {
  _Config(this.initial);

  final Settings initial;

  @override
  Future<LauncherConfig> build() async =>
      LauncherConfig(settings: initial, sections: const []);
}

void main() {
  group('GamePerfProfile inheritance & cpuAffinityCores', () {
    test(
      'override.over(global) inherits null fields and merges enhancements',
      () {
        const global = GamePerfProfile(
          fpsLimit: 60,
          tdpWatts: 15,
          scalingFilter: ScalingFilter.fsr,
          cpuAffinityCores: 4,
          enhancements: {'mako': 'on', 'mako_output': 'x2'},
        );
        const override = GamePerfProfile(
          fpsLimit: 40,
          enhancements: {'mako_output': 'x3'},
        );

        final resolved = override.over(global);
        expect(resolved.fpsLimit, 40);
        expect(resolved.tdpWatts, 15);
        expect(resolved.scalingFilter, ScalingFilter.fsr);
        expect(resolved.cpuAffinityCores, 4);
        expect(resolved.enhancements, {'mako': 'on', 'mako_output': 'x3'});
      },
    );

    test('cpuAffinityCores: null inherits, 0 overrides to all cores, '
        'positive overrides', () {
      const global = GamePerfProfile(cpuAffinityCores: 4);

      expect(GamePerfProfile.empty.over(global).cpuAffinityCores, 4);
      expect(
        const GamePerfProfile(
          cpuAffinityCores: 0,
        ).over(global).cpuAffinityCores,
        0,
      );
      expect(
        const GamePerfProfile(
          cpuAffinityCores: 6,
        ).over(global).cpuAffinityCores,
        6,
      );
    });

    test('withoutField resets only the specified field', () {
      const profile = GamePerfProfile(
        fpsLimit: 30,
        tdpWatts: 12,
        cpuAffinityCores: 4,
        enhancements: {'mako': 'on'},
      );
      final updated = profile.withoutField(PerfField.cpuAffinityCores);
      expect(updated.cpuAffinityCores, isNull);
      expect(updated.fpsLimit, 30);
      expect(updated.tdpWatts, 12);
      expect(updated.enhancements, {'mako': 'on'});
    });

    test('withoutEnhancement removes only the specified enhancement key', () {
      const profile = GamePerfProfile(
        fpsLimit: 45,
        enhancements: {'mako': 'on', 'mako_output': 'x3'},
      );
      final updated = profile.withoutEnhancement('mako_output');
      expect(updated.fpsLimit, 45);
      expect(updated.enhancements, {'mako': 'on'});
      expect(() => updated.enhancements['x'] = 'y', throwsUnsupportedError);
    });
  });

  group('PerfProfiles unified helpers', () {
    test('resolveConfigForGame delegates to effectiveFor', () {
      const profiles = PerfProfiles(
        global: GamePerfProfile(fpsLimit: 60, cpuAffinityCores: 4),
        apps: {'game:1': GamePerfProfile(tdpWatts: 18, cpuAffinityCores: 0)},
      );
      final resolved = profiles.resolveConfigForGame('game:1');
      expect(resolved, profiles.effectiveFor('game:1'));
      expect(resolved.fpsLimit, 60);
      expect(resolved.tdpWatts, 18);
      expect(resolved.cpuAffinityCores, 0);
    });

    test('field and enhancement helpers update immutably', () {
      var profiles = PerfProfiles.empty
          .withGlobalField(PerfField.fpsLimit, 60)
          .withGlobalField(PerfField.cpuAffinityCores, 4)
          .withGlobalEnhancement('mako', 'on')
          .withGameField('g', PerfField.tdpWatts, 20)
          .withGameEnhancement('g', 'mako_output', 'x3');

      final before = profiles.resolveConfigForGame('g');
      expect(before.fpsLimit, 60);
      expect(before.tdpWatts, 20);
      expect(before.cpuAffinityCores, 4);
      expect(before.enhancements, {'mako': 'on', 'mako_output': 'x3'});

      profiles = profiles
          .withoutGameField('g', PerfField.tdpWatts)
          .withoutGameEnhancement('g', 'mako_output');
      final after = profiles.resolveConfigForGame('g');
      expect(after.tdpWatts, isNull);
      expect(after.fpsLimit, 60);
      expect(after.enhancements, {'mako': 'on'});
    });

    test('withoutApp / resetApp drops game override', () {
      final store = MemoryPerfProfileStore(
        const PerfProfiles(
          global: GamePerfProfile(fpsLimit: 60, cpuAffinityCores: 4),
          apps: {'g': GamePerfProfile(fpsLimit: 30, cpuAffinityCores: 2)},
        ),
      );
      expect(store.profiles.withoutApp('g').apps, isEmpty);
      expect(store.profiles.withoutApp('g').global.fpsLimit, 60);
    });
  });

  group('FilePerfProfileStore v1/v2 compatibility', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('perf_v2'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('reads v1 file without version or cpuAffinityCores', () async {
      final file = File('${dir.path}/perf_profiles.json');
      file.writeAsStringSync(
        jsonEncode({
          'global': {
            'enabled': true,
            'fpsLimit': 60,
            'enhancements': {'mako': 'on'},
          },
          'apps': {
            'steam:42': {'enabled': true, 'tdpWatts': 15},
          },
        }),
      );
      final store = FilePerfProfileStore(path: file.path);
      final loaded = await store.read();
      expect(loaded.global.fpsLimit, 60);
      expect(loaded.global.cpuAffinityCores, isNull);
      expect(loaded.global.enhancements, {'mako': 'on'});
      expect(loaded.apps['steam:42']?.tdpWatts, 15);
      expect(loaded.apps['steam:42']?.cpuAffinityCores, isNull);
    });

    test(
      'writes version 2 and round-trips cpuAffinityCores including 0',
      () async {
        final file = File('${dir.path}/perf_profiles.json');
        final store = FilePerfProfileStore(path: file.path);
        const profiles = PerfProfiles(
          global: GamePerfProfile(
            fpsLimit: 60,
            cpuAffinityCores: 4,
            enhancements: {'mako': 'on'},
          ),
          apps: {
            'g:all': GamePerfProfile(cpuAffinityCores: 0),
            'g:two': GamePerfProfile(cpuAffinityCores: 2),
          },
        );
        await store.write(profiles);
        final raw = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
        expect(raw['version'], 2);

        final back = await store.read();
        expect(back, profiles);
        expect(back.global.cpuAffinityCores, 4);
        expect(back.apps['g:all']?.cpuAffinityCores, 0);
        expect(back.apps['g:two']?.cpuAffinityCores, 2);
      },
    );
  });

  group('PerfProfilesNotifier migration & helpers', () {
    test(
      'migrates Settings.enhancements into global when empty and persists',
      () async {
        final store = MemoryPerfProfileStore(
          const PerfProfiles(global: GamePerfProfile(fpsLimit: 60)),
        );
        final container = ProviderContainer(
          overrides: [
            configProvider.overrideWith(
              () => _Config(
                const Settings(
                  enhancements: {'mako': 'on', 'mako_output': 'x2'},
                ),
              ),
            ),
            perfProfileStoreProvider.overrideWithValue(store),
          ],
        );
        addTearDown(container.dispose);

        await container.read(configProvider.future);
        final loaded = await container.read(perfProfilesProvider.future);
        await pumpEventQueue();

        expect(loaded.global.fpsLimit, 60);
        expect(loaded.global.enhancements, {'mako': 'on', 'mako_output': 'x2'});
        expect(store.profiles.global.enhancements, {
          'mako': 'on',
          'mako_output': 'x2',
        });
      },
    );

    test('does not overwrite non-empty global.enhancements on build', () async {
      final store = MemoryPerfProfileStore(
        const PerfProfiles(
          global: GamePerfProfile(enhancements: {'mako': 'off'}),
        ),
      );
      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith(
            () => _Config(const Settings(enhancements: {'mako': 'on'})),
          ),
          perfProfileStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(container.dispose);

      await container.read(configProvider.future);
      final loaded = await container.read(perfProfilesProvider.future);
      expect(loaded.global.enhancements, {'mako': 'off'});
    });

    test(
      'notifier helpers update state and resetApp removes override',
      () async {
        final store = MemoryPerfProfileStore();
        final container = ProviderContainer(
          overrides: [
            configProvider.overrideWith(() => _Config(const Settings())),
            perfProfileStoreProvider.overrideWithValue(store),
          ],
        );
        addTearDown(container.dispose);

        await container.read(configProvider.future);
        await container.read(perfProfilesProvider.future);
        final notifier = container.read(perfProfilesProvider.notifier);

        await notifier.setGlobalField(PerfField.cpuAffinityCores, 4);
        await notifier.setGlobalEnhancement('mako', 'on');
        await notifier.setGameField('g', PerfField.cpuAffinityCores, 0);
        await notifier.setGameEnhancement('g', 'mako_output', 'x3');

        final resolved = notifier.resolveConfigForGame('g');
        expect(resolved.cpuAffinityCores, 0);
        expect(resolved.enhancements, {'mako': 'on', 'mako_output': 'x3'});

        await notifier.clearGameField('g', PerfField.cpuAffinityCores);
        await notifier.clearGameEnhancement('g', 'mako_output');
        expect(notifier.resolveConfigForGame('g').cpuAffinityCores, 4);
        expect(notifier.resolveConfigForGame('g').enhancements, {'mako': 'on'});

        await notifier.resetApp('g');
        expect(store.profiles.apps, isEmpty);
      },
    );
  });
}
