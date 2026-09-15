import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/catalog/catalog_provider.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

class _LocalConfig extends ConfigNotifier {
  @override
  Future<LauncherConfig> build() async => LauncherConfig(
        settings: const Settings(),
        sections: const [
          MenuSection(name: 'Local', entries: [
            MenuEntry(
              id: 'local-app',
              title: 'Local App',
              exec: '/usr/bin/local-app',
              args: ['--fullscreen'],
            ),
          ]),
        ],
      );
}

void main() {
  test('catalog merges local and Moonlight sources behind one contract',
      () async {
    const remote = CatalogApplicationAdapter(
      namespace: 'moonlight',
      sourceId: 'gaming-pc:42',
      source: CatalogSource(
        kind: CatalogSourceKind.moonlight,
        groupId: 'gaming-pc',
      ),
      title: 'Remote App',
      subtitle: 'Gaming PC',
      badge: 'STREAM',
      launchSpec: ApplicationLaunchSpec(
        executable: 'moonlight',
        arguments: ['stream', '-app', 'Remote App', '192.168.1.20'],
        profile: AppProfile.realtime,
        guideAction: GuideAction.close,
      ),
    );
    final container = ProviderContainer(overrides: [
      configProvider.overrideWith(_LocalConfig.new),
      moonlightCatalogProvider.overrideWith((ref) async => const [remote]),
    ]);
    addTearDown(container.dispose);

    await container.read(configProvider.future);
    await container.read(moonlightCatalogProvider.future);
    await container.pump();
    final sections = container.read(sectionsProvider);
    final applications = sections.expand((section) => section.entries).toList();

    expect(applications.map((app) => app.id),
        ['local:local-app', 'moonlight:gaming-pc:42']);
    expect(applications[0].launchSpec.executable, '/usr/bin/local-app');
    expect(applications[1].launchSpec.profile, AppProfile.realtime);
    expect(applications[1].launchSpec.arguments,
        ['stream', '-app', 'Remote App', '192.168.1.20']);
  });
}
