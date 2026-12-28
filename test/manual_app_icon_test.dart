import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/manual_application.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/source_environment.dart';
import 'package:switch_launcher/src/providers/app_source_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

const _pngBytes = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

class _ManualConfig extends ConfigNotifier {
  @override
  Future<LauncherConfig> build() async => LauncherConfig(
    settings: const Settings(),
    sections: const [
      MenuSection(
        name: 'Apps',
        entries: [
          MenuEntry(
            id: 'cool',
            title: 'Cool Tool',
            exec: '/opt/cool/bin/cool-tool',
          ),
          MenuEntry(
            id: 'explicit',
            title: 'Explicit Icon',
            exec: '/opt/cool/bin/cool-tool',
            icon: '/custom/explicit.png',
          ),
        ],
      ),
    ],
  );
}

void main() {
  late Directory root;
  late SourceEnvironment env;

  setUp(() {
    root = Directory.systemTemp.createTempSync('manual_app_icon_test');
    addTearDown(() => root.deleteSync(recursive: true));
    env = SourceEnvironment(
      home: '${root.path}/home',
      dataHome: '${root.path}/data_home',
      dataDirs: ['${root.path}/data_sys'],
    );
  });

  String writeIcon(String base, String name, {int size = 128}) {
    final dir = Directory('$base/icons/hicolor/${size}x$size/apps')
      ..createSync(recursive: true);
    final file = File('${dir.path}/$name.png')..writeAsBytesSync(_pngBytes);
    return file.path;
  }

  void writeDesktop(String base, String fileName, String content) {
    final dir = Directory('$base/applications')..createSync(recursive: true);
    File('${dir.path}/$fileName').writeAsStringSync(content);
  }

  test('resolves icon by matching executable basename', () async {
    final iconPath = writeIcon('${root.path}/data_sys', 'cool-tool');
    writeDesktop(
      '${root.path}/data_sys',
      'org.example.CoolTool.desktop',
      '[Desktop Entry]\nType=Application\nName=Cool Tool\n'
          'Exec=/usr/bin/cool-tool --flag %U\nIcon=cool-tool\n',
    );

    final found = await resolveAutomaticAppIcon(
      '/opt/custom/cool-tool',
      environment: env,
    );
    expect(found, iconPath);
  });

  test(
    'prefers user XDG_DATA_HOME entry over system entry of same id',
    () async {
      writeIcon('${root.path}/data_sys', 'sys-icon');
      final userIcon = writeIcon('${root.path}/data_home', 'user-icon');
      writeDesktop(
        '${root.path}/data_sys',
        'app.desktop',
        '[Desktop Entry]\nType=Application\nName=App\n'
            'Exec=my-app\nIcon=sys-icon\n',
      );
      writeDesktop(
        '${root.path}/data_home',
        'app.desktop',
        '[Desktop Entry]\nType=Application\nName=App\n'
            'Exec=my-app\nIcon=user-icon\n',
      );

      final found = await resolveAutomaticAppIcon('my-app', environment: env);
      expect(found, userIcon);
    },
  );

  test('ignores generic wrapper/interpreter executables', () async {
    writeIcon('${root.path}/data_sys', 'bash-icon');
    writeDesktop(
      '${root.path}/data_sys',
      'bash.desktop',
      '[Desktop Entry]\nType=Application\nName=Bash\n'
          'Exec=/bin/bash\nIcon=bash-icon\n',
    );

    expect(
      await resolveAutomaticAppIcon('/bin/bash', environment: env),
      isNull,
    );
    expect(await resolveAutomaticAppIcon('umu-run', environment: env), isNull);
  });

  test('returns null cleanly when non-Linux without environment', () async {
    expect(await resolveAutomaticAppIcon('my-app', isLinux: false), isNull);
  });

  test('returns null cleanly for missing dirs or unreadable entries', () async {
    final missingEnv = SourceEnvironment(
      home: '${root.path}/missing',
      dataHome: '${root.path}/missing_home',
      dataDirs: ['${root.path}/missing_sys'],
    );
    expect(
      await resolveAutomaticAppIcon('ghost', environment: missingEnv),
      isNull,
    );
  });

  test(
    'AutomaticAppIconResolver caches lookups by executable basename',
    () async {
      final iconPath = writeIcon('${root.path}/data_sys', 'cached-icon');
      writeDesktop(
        '${root.path}/data_sys',
        'cached.desktop',
        '[Desktop Entry]\nType=Application\nName=Cached\n'
            'Exec=cached-app\nIcon=cached-icon\n',
      );
      final resolver = AutomaticAppIconResolver(environment: env);
      expect(await resolver.resolve('/a/cached-app'), iconPath);

      // Delete the .desktop file: cached result must still be returned.
      File('${root.path}/data_sys/applications/cached.desktop').deleteSync();
      expect(await resolver.resolve('/b/cached-app'), iconPath);
    },
  );

  test('catalog attaches resolved icon only when entry.icon is null', () async {
    final iconPath = writeIcon('${root.path}/data_sys', 'cool-tool');
    writeDesktop(
      '${root.path}/data_sys',
      'cool.desktop',
      '[Desktop Entry]\nType=Application\nName=Cool\n'
          'Exec=cool-tool\nIcon=cool-tool\n',
    );
    final container = ProviderContainer(
      overrides: [
        configProvider.overrideWith(_ManualConfig.new),
        automaticAppIconResolverProvider.overrideWithValue(
          AutomaticAppIconResolver(environment: env),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(configProvider.future);
    await container.read(
      automaticAppIconProvider('/opt/cool/bin/cool-tool').future,
    );

    final apps = container.read(catalogApplicationsProvider);
    final cool = apps.singleWhere((a) => a.id == 'local:cool');
    final explicit = apps.singleWhere((a) => a.id == 'local:explicit');
    expect(cool.artwork, Uri.file(iconPath));
    expect(explicit.artwork, Uri.file('/custom/explicit.png'));
  });
}
