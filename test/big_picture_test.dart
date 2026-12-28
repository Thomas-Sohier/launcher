// The dock's Steam button: only where Steam is installed, an account signed in
// and its games are shown; what it opens is left as it is at launch.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/big_picture/application/big_picture_port.dart';
import 'package:switch_launcher/src/features/big_picture/application/linux_big_picture.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/source_environment.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/dock_action.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/providers/big_picture_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

const _steam = CatalogApplicationAdapter(
  namespace: 'steam-client',
  sourceId: 'big-picture',
  title: 'Steam',
  launchSpec: ApplicationLaunchSpec(executable: 'steam', steamClient: true),
);

class _BigPicture implements BigPicturePort {
  const _BigPicture(this.found);
  final CatalogApplication? found;

  @override
  Future<CatalogApplication?> application() async => found;
}

void main() {
  group('LinuxBigPicture', () {
    late Directory home;
    setUp(() => home = Directory.systemTemp.createTempSync('big_picture'));
    tearDown(() => home.deleteSync(recursive: true));

    void file(String path, String content) => (File(
      p.join(home.path, path),
    )..createSync(recursive: true)).writeAsStringSync(content);

    Future<CatalogApplication?> found() => LinuxBigPicture(
      SourceEnvironment(
        home: home.path,
        dataHome: p.join(home.path, '.local/share'),
        dataDirs: const [],
        executableDirs: [p.join(home.path, 'bin')],
      ),
    ).application();

    const users = '.local/share/Steam/config/loginusers.vdf';
    const account = '"users"\n{\n"1"\n{\n"RememberPassword" "1"\n}\n}\n';

    test('needs both the program and an account', () async {
      expect(await found(), isNull);
      file('bin/steam', '');
      expect(await found(), isNull);
      file(users, '"users"\n{\n}\n');
      expect(await found(), isNull);
      file(users, account);
      final spec = (await found())!.launchSpec;
      expect(spec.steamClient, isTrue);
      expect(spec.profile, AppProfile.background);
      expect(spec.guideAction, GuideAction.openMenu);

      File(p.join(home.path, 'bin/steam')).deleteSync();
      expect(await found(), isNull);
    });

    test('a damaged account file is no account', () async {
      file('bin/steam', '');
      file(users, '"users" { "1" {');
      expect(await found(), isNull);
    });
  });

  Future<List<DockAction>> dock({
    CatalogApplication? found,
    bool source = true,
  }) async {
    final container = ProviderContainer(
      overrides: [
        bigPicturePortProvider.overrideWithValue(_BigPicture(found)),
        settingsProvider.overrideWithValue(
          Settings(sources: SourcesSettings(steam: source)),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(dockProvider, (_, _) {});
    await container.read(bigPictureProvider.future);
    return container.read(dockProvider);
  }

  test('the button shows only when Steam is found and its source on', () async {
    expect(await dock(found: _steam), [
      DockAction.library,
      DockAction.controllers,
      DockAction.settings,
      DockAction.bigPicture,
      DockAction.power,
    ]);
    expect(await dock(), kDefaultDock);
    expect(await dock(found: _steam, source: false), kDefaultDock);
  });

  test('no enhancement, scale nor affinity reaches the client', () async {
    final launched = await applyLaunchConfig(
      _steam,
      prepareEnhancements: (_) => throw StateError('not for the client'),
      config: const GamePerfProfile(displayScalePercent: 150),
      readCpuTopology: () => throw StateError('not for the client'),
      exeRunner: '',
    );
    expect(launched, same(_steam));
  });
}
