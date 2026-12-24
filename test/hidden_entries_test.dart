import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

/// Config that already carries the removal, as `Options › Remove from the list`
/// would have persisted it.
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
          MenuEntry(id: 'three', title: 'Three', exec: 'three'),
        ],
      ),
    ],
  );
}

ProviderContainer _container(Settings settings) {
  final container = ProviderContainer(
    overrides: [configProvider.overrideWith(() => _Config(settings))],
  );
  addTearDown(container.dispose);
  return container;
}

List<String> _ids(List<CatalogSection> sections) => [
  for (final section in sections)
    for (final node in section.entries) node.id,
];

void main() {
  test('hidden entries keep their flat order minus the removed tile', () async {
    final container = _container(
      const Settings(home: HomeSettings(hiddenEntryIds: {'local:two'})),
    );
    await container.read(configProvider.future);

    expect(_ids(container.read(sectionsProvider)), [
      'local:one',
      'local:three',
    ]);
  });

  test('a folder is rebuilt without the hidden child', () async {
    final container = _container(
      const Settings(
        home: HomeSettings(
          folderSources: {'local'},
          hiddenEntryIds: {'local:one', 'local:two'},
        ),
      ),
    );
    await container.read(configProvider.future);

    final entries = container.read(sectionsProvider).single.entries;
    final folder = entries.single;
    expect(folder, isA<CatalogFolder>());
    expect((folder as CatalogFolder).children.map((child) => child.id), [
      'local:three',
    ]);
    expect(folder.badge, '1');
  });

  test('hiding every child removes the folder itself', () async {
    final container = _container(
      const Settings(
        home: HomeSettings(
          folderSources: {'local'},
          hiddenEntryIds: {'local:one', 'local:two', 'local:three'},
        ),
      ),
    );
    await container.read(configProvider.future);

    expect(
      container.read(sectionsProvider).expand((section) => section.entries),
      isEmpty,
    );
  });
}
