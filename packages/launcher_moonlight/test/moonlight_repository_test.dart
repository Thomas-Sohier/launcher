import 'dart:io';

import 'package:launcher_moonlight/launcher_moonlight.dart';
import 'package:test/test.dart';

void main() {
  late Directory temporaryDirectory;
  late MoonlightRepository repository;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp('moonlight_');
    repository = MoonlightRepository(
      path: '${temporaryDirectory.path}/moonlight.toml',
    );
  });

  tearDown(() => temporaryDirectory.delete(recursive: true));

  test('missing configuration starts with safe defaults', () async {
    final config = await repository.load();

    expect(config.hosts, isEmpty);
    expect(config.selectedProfile.id, '1080p60');
    expect(config.selectedApplication, 'Desktop');
  });

  test('configuration survives an atomic TOML round trip', () async {
    final original = MoonlightConfig(
      selectedHostId: 'gaming-pc',
      selectedProfileId: '1440p120',
      selectedApplication: 'Steam Big Picture',
      hosts: const [
        MoonlightHost(
          id: 'gaming-pc',
          name: 'Gaming PC',
          address: '192.168.1.20',
        ),
      ],
    );

    await repository.save(original);
    final loaded = await repository.load();

    expect(loaded.selectedHost, original.hosts.first);
    expect(loaded.selectedProfile.id, '1440p120');
    expect(loaded.selectedApplication, 'Steam Big Picture');
    expect(await File(repository.path).readAsString(), contains('[[host]]'));
  });

  test('duplicate host ids are rejected', () {
    expect(
      () => MoonlightConfig(hosts: const [
        MoonlightHost(id: 'pc', name: 'One', address: 'one.local'),
        MoonlightHost(id: 'pc', name: 'Two', address: 'two.local'),
      ]),
      throwsFormatException,
    );
  });
}
