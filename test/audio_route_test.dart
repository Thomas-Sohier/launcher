import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_audio/launcher_audio.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:switch_launcher/src/features/audio/models/audio_route_label.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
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

/// What `pw-dump` answers on a Legion Go plugged into a television, cut down
/// to the sinks and their cards.
String _dump({String screen = 'HDMI'}) => jsonEncode([
  _node(36, {
    'node.description': 'Legion GO',
    'node.virtual': true,
    'node.driver-id': 71,
  }),
  _node(71, {
    'node.description': 'Ryzen HD Audio Controller Stéréo analogique',
    'device.id': 52,
    'card.profile.device': 3,
    'device.api': 'alsa',
    'device.bus': 'pci',
  }),
  _node(86, {
    'node.description': 'Radeon High Definition Audio Controller (HDMI)',
    'device.id': 56,
    'card.profile.device': 2,
    'device.api': 'alsa',
    'device.bus': 'pci',
  }),
  _node(90, {'node.description': 'WH-1000XM5', 'device.api': 'bluez5'}),
  _node(91, {
    'node.description': 'DAC Pro',
    'device.id': 57,
    'card.profile.device': 0,
    'device.bus': 'usb',
  }),
  _card(52, [('Input', 0, 'mic', null), ('Output', 3, 'speaker', null)]),
  _card(56, [('Output', 2, 'hdmi', screen)]),
  _card(57, [('Output', 0, 'analog', null)]),
]);

Map<String, Object?> _node(int id, Map<String, Object?> props) => {
  'id': id,
  'info': {
    'props': {'media.class': 'Audio/Sink', ...props},
  },
};

Map<String, Object?> _card(
  int id,
  List<(String, int, String, String?)> ports,
) => {
  'id': id,
  'info': {
    'params': {
      'Route': [
        for (final (direction, device, type, product) in ports)
          {
            'direction': direction,
            'device': device,
            'info': [
              if (product == null) 1 else 2,
              'port.type',
              type,
              if (product != null) ...['device.product.name', product],
            ],
          },
      ],
    },
  },
};

AudioRoute _raw(String id) =>
    AudioRoute(id: id, name: 'node $id', isDefault: id == '86');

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

    test('pw-dump tells what each output is', () {
      final routes = LinuxAudioRoute.describe([
        for (final id in ['71', '36', '86', '90', '91', '99']) _raw(id),
      ], _dump());
      expect(
        [for (final r in routes) (r.id, r.kind, r.name)],
        [
          ('71', AudioRouteKind.speakers, ''),
          // The equaliser plays through the speakers.
          ('36', AudioRouteKind.speakers, 'Legion GO'),
          // "HDMI" is no name for a screen.
          ('86', AudioRouteKind.display, ''),
          ('90', AudioRouteKind.bluetooth, 'WH-1000XM5'),
          ('91', AudioRouteKind.usb, 'DAC Pro'),
          // Unknown to pw-dump: left as wpctl names it.
          ('99', AudioRouteKind.other, 'node 99'),
        ],
      );
      expect(routes.singleWhere((r) => r.isDefault).id, '86');

      final named = LinuxAudioRoute.describe([_raw('86')], _dump(screen: 'LG'));
      expect(named.single.name, 'LG');
    });

    test('without a usable pw-dump, the name decides', () async {
      for (final dump in [
        ProcessResult(0, 1, '', 'no pipewire'),
        ProcessResult(0, 0, 'not json', ''),
      ]) {
        final routes = await LinuxAudioRoute(
          runner: (exe, _) async => exe == 'wpctl'
              ? ProcessResult(
                  0,
                  0,
                  _legionGoWpctlStatus.replaceFirst(
                    'Legion GO',
                    'Rembrandt HDMI',
                  ),
                  '',
                )
              : dump,
        ).listRoutes();
        expect(
          [for (final r in routes) r.kind],
          [AudioRouteKind.other, AudioRouteKind.display],
        );
      }
    });

    test('labels name the kind, and the device only to tell two apart', () {
      const strings = AppStrings('fr');
      final routes = LinuxAudioRoute.describe([
        for (final id in ['71', '36', '86', '90']) _raw(id),
      ], _dump(screen: 'LG'));
      expect(audioRouteLabels(routes, strings), [
        'Haut-parleurs',
        'Haut-parleurs · Legion GO',
        'HDMI / DisplayPort',
        'Bluetooth',
      ]);
      expect(
        [for (final r in routes) audioRouteDetail(r)],
        [null, 'Legion GO', 'LG', 'WH-1000XM5'],
      );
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

    test('degrades cleanly without spawning when wpctl is missing', () async {
      var ran = false;
      final route = LinuxAudioRoute(
        probe: ProgramProbe(
          environment: const {'PATH': '/usr/bin'},
          exists: (_) async => false,
        ),
        runner: (_, _) async {
          ran = true;
          return ProcessResult(0, 0, '', '');
        },
      );
      expect(await route.listRoutes(), isEmpty);
      await expectLater(
        route.setDefault('36'),
        throwsA(isA<AudioRouteException>()),
      );
      expect(ran, isFalse);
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
