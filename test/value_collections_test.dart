import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';

/// Config whose settings the test swaps in memory, without touching disk.
class _Config extends ConfigNotifier {
  _Config(this._initial);

  final Settings _initial;

  @override
  Future<LauncherConfig> build() async =>
      LauncherConfig(settings: _initial, sections: const []);

  void replace(Settings settings) =>
      state = AsyncData(LauncherConfig(settings: settings, sections: const []));
}

void main() {
  group('ValueSet', () {
    test('equal by content, whatever the order', () {
      expect(ValueSet(const ['a', 'b']), ValueSet(const ['b', 'a']));
      expect(
        ValueSet(const ['a', 'b']).hashCode,
        ValueSet(const ['b', 'a']).hashCode,
      );
      expect(ValueSet(const ['a']), isNot(ValueSet(const ['a', 'b'])));
    });

    test('is unmodifiable', () {
      expect(() => ValueSet(const ['a']).add('b'), throwsUnsupportedError);
    });
  });

  group('ValueList', () {
    test('equal by content and order', () {
      expect(ValueList(const ['a', 'b']), ValueList(const ['a', 'b']));
      expect(
        ValueList(const ['a', 'b']).hashCode,
        ValueList(const ['a', 'b']).hashCode,
      );
      expect(ValueList(const ['a', 'b']), isNot(ValueList(const ['b', 'a'])));
    });

    test('is unmodifiable', () {
      expect(() => ValueList(const ['a']).add('b'), throwsUnsupportedError);
    });
  });

  test('set-valued settings notify only when their content changes', () async {
    late _Config config;
    final container = ProviderContainer(
      overrides: [
        configProvider.overrideWith(
          () => config = _Config(
            const Settings(
              home: HomeSettings(
                hiddenEntryIds: {'local:a'},
                favoriteEntries: ['local:b', 'local:c'],
                folderSources: {'local'},
              ),
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(configProvider.future);

    var hidden = 0, favorites = 0, folders = 0, bindings = 0;
    container
      ..listen(hiddenEntryIdsProvider, (_, __) => hidden++)
      ..listen(favoriteEntriesProvider, (_, __) => favorites++)
      ..listen(folderSourcesProvider, (_, __) => folders++)
      ..listen(inputBindingsProvider, (_, __) => bindings++);

    // An unrelated setting: fresh Set/List instances, same content.
    config.replace(
      const Settings(
        home: HomeSettings(
          hiddenEntryIds: {'local:a'},
          favoriteEntries: ['local:b', 'local:c'],
          folderSources: {'local'},
        ),
        user: UserSettings(name: 'Autre'),
      ),
    );
    container.read(settingsProvider);
    expect((hidden, favorites, folders, bindings), (0, 0, 0, 0));

    // Favourites reordered: the row order changed, the list must notify.
    config.replace(
      const Settings(
        home: HomeSettings(
          hiddenEntryIds: {'local:a'},
          favoriteEntries: ['local:c', 'local:b'],
          folderSources: {'local'},
        ),
        user: UserSettings(name: 'Autre'),
      ),
    );
    container.read(favoriteEntriesProvider);
    expect((hidden, favorites, folders, bindings), (0, 1, 0, 0));
  });
}
