import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

class _LocalConfig extends ConfigNotifier {
  @override
  Future<LauncherConfig> build() async => LauncherConfig(
    settings: const Settings(),
    sections: const [
      MenuSection(
        name: 'Local',
        entries: [
          MenuEntry(
            id: 'local-app',
            title: 'Local App',
            exec: '/usr/bin/local-app',
            args: ['--fullscreen'],
          ),
        ],
      ),
    ],
  );
}

class _EmptyLocalConfig extends ConfigNotifier {
  @override
  Future<LauncherConfig> build() async => LauncherConfig(
    settings: const Settings(),
    sections: const [MenuSection(name: 'Apps', entries: [])],
  );
}

void main() {
  test('catalog keeps the empty seeded section when nothing else exists', () {
    final container = ProviderContainer(
      overrides: [configProvider.overrideWith(_EmptyLocalConfig.new)],
    );
    addTearDown(container.dispose);

    return container.read(configProvider.future).then((_) async {
      await container.pump();
      final sections = container.read(sectionsProvider);

      expect(sections, hasLength(1));
      expect(sections.single.name, 'Apps');
      expect(sections.single.entries, isEmpty);
    });
  });

  test('catalog exposes local entries behind the catalog contract', () async {
    final container = ProviderContainer(
      overrides: [configProvider.overrideWith(_LocalConfig.new)],
    );
    addTearDown(container.dispose);

    await container.read(configProvider.future);
    await container.pump();
    final applications = container
        .read(sectionsProvider)
        .expand((section) => section.entries)
        .whereType<CatalogApplication>()
        .toList();

    expect(applications.map((app) => app.id), ['local:local-app']);
    expect(applications.single.launchSpec.executable, '/usr/bin/local-app');
    expect(applications.single.launchSpec.arguments, ['--fullscreen']);
  });
}
