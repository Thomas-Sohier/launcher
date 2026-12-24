// Fine-grained recomputation of `sectionsProvider` (docs/archive/arch/08, R3).

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/home_order.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

class _Config extends ConfigNotifier {
  _Config(this.settings);

  final Settings settings;

  @override
  Future<LauncherConfig> build() async => LauncherConfig(
    settings: settings,
    sections: const [
      MenuSection(
        name: 'Apps',
        entries: [
          MenuEntry(id: 'one', title: 'One', exec: 'one'),
          MenuEntry(id: 'two', title: 'Two', exec: 'two'),
        ],
      ),
      MenuSection(
        name: 'Tools',
        entries: [MenuEntry(id: 'three', title: 'Three', exec: 'three')],
      ),
    ],
  );

  @override
  Future<void> saveSettings(Settings newSettings) async {
    state = AsyncData(state.requireValue.withSettings(newSettings));
  }
}

Future<ProviderContainer> _setUp(Settings settings) async {
  final container = ProviderContainer(
    overrides: [
      configProvider.overrideWith(() => _Config(settings)),
      launchHistoryStoreProvider.overrideWithValue(MemoryLaunchHistoryStore()),
    ],
  );
  addTearDown(container.dispose);
  await container.read(configProvider.future);
  await container.read(launchHistoryProvider.future);
  container.listen(sectionsProvider, (_, _) {});
  await pumpEventQueue();
  return container;
}

void main() {
  test('a new history does not recompute sections in config order', () async {
    final container = await _setUp(
      const Settings(home: HomeSettings(order: HomeOrder.config)),
    );
    var computed = 0;
    container.listen(sectionsProvider, (_, _) => computed++);
    final before = container.read(sectionsProvider);

    await container.read(launchHistoryProvider.notifier).record('local:two');

    expect(computed, 0);
    expect(identical(container.read(sectionsProvider), before), isTrue);
  });

  test('a new history recomputes sections in recent order', () async {
    final container = await _setUp(const Settings());
    final before = container.read(sectionsProvider);

    await container.read(launchHistoryProvider.notifier).record('local:two');

    expect(identical(container.read(sectionsProvider), before), isFalse);
  });

  test('relaunching the most recent application recomputes nothing', () async {
    final container = await _setUp(const Settings());
    final history = container.read(launchHistoryProvider.notifier);
    await history.record('local:two');
    await pumpEventQueue();
    var orders = 0;
    var computed = 0;
    container.listen(launchOrderProvider, (_, _) => orders++);
    container.listen(sectionsProvider, (_, _) => computed++);
    final before = container.read(sectionsProvider);

    await history.record('local:two');
    await pumpEventQueue();

    expect(orders, 0);
    expect(computed, 0);
    expect(identical(container.read(sectionsProvider), before), isTrue);
  });

  test('pinning a favourite keeps the other rows as they were', () async {
    final container = await _setUp(
      const Settings(home: HomeSettings(filters: true)),
    );
    final before = container.read(sectionsProvider);
    // "All", then the two configured rows.
    expect(before, hasLength(3));

    final settings = container.read(settingsProvider);
    await container
        .read(configProvider.notifier)
        .saveSettings(
          settings.copyWith(
            home: settings.home.copyWith(favoriteEntries: ['local:one']),
          ),
        );
    final after = container.read(sectionsProvider);

    // The favourites come right after "All", the default view.
    expect(after, hasLength(4));
    expect(after[1].entries.single.id, 'local:one');
    expect(identical(after[0], before[0]), isTrue);
    expect(identical(after[2], before[1]), isTrue);
    expect(identical(after[3], before[2]), isTrue);
    expect(() => after.add(after.first), throwsUnsupportedError);
  });
}
