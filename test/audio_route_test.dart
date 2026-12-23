import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/audio/application/audio_route_port.dart';
import 'package:switch_launcher/src/features/audio/application/linux_audio_route.dart';
import 'package:switch_launcher/src/providers/audio_route_providers.dart';

const _legionGoWpctlStatus = '''
PipeWire 'pipewire-0' [1.2.7, thomas@bazzite]

Audio
 ├─ Devices:
 │      50. Ryzen HD Audio Controller           [alsa]
 │
 ├─ Sinks:
 │      63. Ryzen HD Audio Controller Stéréo analogique [vol: 1.00]
 │
 ├─ Sources:
 │      64. Ryzen HD Audio Controller Stéréo analogique [vol: 1.00]
 │
 ├─ Filters:
 │  *   36. Legion GO                           [Audio/Sink]
 │      37. Noise Suppression Source            [Audio/Source]
 │
 └─ Streams:
        70. game                                [vol: 1.00]

Video
 ├─ Sinks:
 │      99. Should be ignored
''';

void main() {
  group('LinuxAudioRoute', () {
    test('parses Sinks and Audio/Sink Filters while preserving default', () {
      final routes = LinuxAudioRoute.parseStatus(_legionGoWpctlStatus);
      expect(routes, const [
        AudioRoute(
          id: '63',
          name: 'Ryzen HD Audio Controller Stéréo analogique',
          isDefault: false,
        ),
        AudioRoute(id: '36', name: 'Legion GO', isDefault: true),
      ]);
    });

    test('setDefault passes fixed wpctl argv and wraps failures', () async {
      final calls = <List<String>>[];
      final route = LinuxAudioRoute(
        runner: (exe, args) async {
          calls.add([exe, ...args]);
          return ProcessResult(0, 0, '', '');
        },
      );
      await route.setDefault('36');
      expect(calls, [
        ['wpctl', 'set-default', '36'],
      ]);

      final failing = LinuxAudioRoute(
        runner: (_, _) async => ProcessResult(0, 1, '', 'node not found'),
      );
      await expectLater(
        failing.setDefault('999'),
        throwsA(isA<AudioRouteException>()),
      );
    });
  });

  group('AudioRoutesNotifier', () {
    test('step cycles default route and persists via port', () async {
      final fake = _FakeAudioRoutePort([
        const AudioRoute(id: '36', name: 'Legion GO', isDefault: true),
        const AudioRoute(id: '63', name: 'Speakers', isDefault: false),
      ]);
      final container = ProviderContainer(
        overrides: [audioRoutePortProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);

      await container.read(audioRoutesProvider.notifier).refresh();
      await container.read(audioRoutesProvider.notifier).step(1);

      expect(fake.lastSetDefault, '63');
      expect(
        container.read(audioRoutesProvider).firstWhere((r) => r.isDefault).id,
        '63',
      );
    });
  });
}

class _FakeAudioRoutePort implements AudioRoutePort {
  _FakeAudioRoutePort(this._routes);

  List<AudioRoute> _routes;
  String? lastSetDefault;

  @override
  Future<List<AudioRoute>> listRoutes() async => _routes;

  @override
  Future<void> setDefault(String id) async {
    lastSetDefault = id;
    _routes = [
      for (final r in _routes)
        AudioRoute(id: r.id, name: r.name, isDefault: r.id == id),
    ];
  }
}
