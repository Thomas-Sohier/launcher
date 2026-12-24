import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_daemon_client/launcher_daemon_client.dart';
import 'package:switch_launcher/src/app/launcher_views.dart';
import 'package:switch_launcher/src/app/low_battery_alerts.dart';
import 'package:switch_launcher/src/features/battery/application/battery_port.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_battery_port.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/providers/level_osd_provider.dart';
import 'package:switch_launcher/src/providers/osd_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/level_osd.dart';
import 'package:switch_launcher/src/shared/notifications/native_osd_port.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// In-memory [DaemonTransport] (zero `AF_UNIX` sockets).
class _MemoryDaemonTransport implements DaemonTransport {
  _MemoryDaemonTransport() : _doneCompleter = Completer<void>();

  final StreamController<Uint8List> _incoming =
      StreamController<Uint8List>.broadcast();
  final FrameDecoder _sentDecoder = FrameDecoder();
  final List<Map<String, Object?>> sentMessages = <Map<String, Object?>>[];
  final Completer<void> _doneCompleter;
  void Function(Map<String, Object?> message)? onRequest;
  bool closed = false;

  @override
  Stream<Uint8List> get incoming => _incoming.stream;

  @override
  void send(Uint8List bytes) {
    if (closed) throw StateError('transport closed');
    for (final message in _sentDecoder.add(bytes)) {
      sentMessages.add(message);
      onRequest?.call(message);
    }
  }

  void receiveJson(Map<String, Object?> message) {
    if (closed || _incoming.isClosed) return;
    _incoming.add(const FrameEncoder().encodeJson(message));
  }

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    await _incoming.close();
    if (!_doneCompleter.isCompleted) {
      _doneCompleter.complete();
    }
  }

  @override
  Future<void> get done => _doneCompleter.future;
}

class _FakeNativeOsd implements NativeOsdPort {
  _FakeNativeOsd();

  final List<({LevelKind kind, double value, Duration duration})> levelCalls =
      [];
  final List<({String message, int percent, bool critical, Duration duration})>
  batteryCalls = [];

  Future<bool> Function(LevelKind kind, double value, Duration duration)?
  onShowLevel;
  Future<bool> Function({
    required String message,
    required int percent,
    required bool critical,
    required Duration duration,
  })?
  onShowBattery;

  @override
  bool get isAvailable => true;

  @override
  Future<bool> showLevel(
    LevelKind kind,
    double value, {
    Duration duration = kDefaultLevelOsdDuration,
  }) {
    levelCalls.add((kind: kind, value: value, duration: duration));
    return onShowLevel?.call(kind, value, duration) ?? Future<bool>.value(true);
  }

  @override
  Future<bool> showBatteryAlert(
    String message, {
    required int percent,
    required bool critical,
    Duration duration = kDefaultBatteryAlertDuration,
  }) {
    batteryCalls.add((
      message: message,
      percent: percent,
      critical: critical,
      duration: duration,
    ));
    return onShowBattery?.call(
          message: message,
          percent: percent,
          critical: critical,
          duration: duration,
        ) ??
        Future<bool>.value(true);
  }
}

class _FakeBattery implements BatteryPort {
  final events = StreamController<BatteryStatus?>.broadcast(sync: true);

  @override
  Stream<BatteryStatus?> watch() => events.stream;

  @override
  Future<void> dispose() => events.close();
}

class _FakeControllers implements ControllerBatteryPort {
  _FakeControllers() {
    addTearDown(closeSinks);
  }

  final events = StreamController<List<ControllerBattery>>.broadcast(
    sync: true,
  );

  Future<void> closeSinks() => events.close();

  @override
  Stream<List<ControllerBattery>> watch({bool periodic = true}) =>
      events.stream;
}

class _FakeWindow implements GuideWindowPlatform {
  final calls = <String>[];

  @override
  Future<bool> aboveApplicationsOnly() async => false;

  @override
  Future<int> create() async {
    calls.add('create');
    return 7;
  }

  @override
  Future<void> show() async => calls.add('show');

  @override
  Future<void> showNotice() async => calls.add('notice');

  @override
  Future<void> hide() async => calls.add('hide');
}

void main() {
  group('DaemonNativeOsd', () {
    test(
      'lazily sends hello once and dispatches volume, brightness, battery',
      () async {
        var connections = 0;
        final transport = _MemoryDaemonTransport();
        transport.onRequest = (message) {
          final id = message['id']! as int;
          final cmd = message['cmd']! as String;
          if (cmd == DaemonCommands.hello) {
            transport.receiveJson(<String, Object?>{
              'id': id,
              'ok': true,
              'result': const <String, Object?>{
                'protocolVersion': kDaemonProtocolVersion,
              },
            });
          } else if (cmd == DaemonCommands.showOsd) {
            transport.receiveJson(<String, Object?>{
              'id': id,
              'ok': true,
              'result': const <String, Object?>{'shown': true},
            });
          }
        };

        final osd = DaemonNativeOsd(
          socketPath: '/nonexistent/test-osd.sock',
          clientFactory: (_) async {
            connections++;
            return DaemonClient(connector: () async => transport);
          },
        );
        addTearDown(osd.dispose);

        expect(osd.isAvailable, isTrue);
        expect(connections, 0);

        expect(
          await osd.showLevel(
            LevelKind.volume,
            0.45,
            duration: const Duration(milliseconds: 1200),
          ),
          isTrue,
        );
        expect(await osd.showLevel(LevelKind.brightness, 0.75), isTrue);
        expect(
          await osd.showBatteryAlert(
            'Battery critical: 5 %',
            percent: 5,
            critical: true,
          ),
          isTrue,
        );

        expect(connections, 1);
        expect(transport.sentMessages.length, 4);
        expect(transport.sentMessages[0]['cmd'], DaemonCommands.hello);
        expect(transport.sentMessages[1]['cmd'], DaemonCommands.showOsd);
        expect(transport.sentMessages[1]['params'], const <String, Object?>{
          'kind': 'volume',
          'level': 45,
          'durationMs': 1200,
        });
        expect(transport.sentMessages[2]['params'], const <String, Object?>{
          'kind': 'brightness',
          'level': 75,
          'durationMs': 1500,
        });
        expect(transport.sentMessages[3]['params'], const <String, Object?>{
          'kind': 'battery',
          'level': 5,
          'text': 'Battery critical: 5 %',
          'severity': 'critical',
          'durationMs': 4000,
        });
      },
    );

    // Front and binary are deployed separately: these bytes must not drift. The
    // binary's side is pinned by native/daemon/tests/protocol_test.cc.
    test('writes the exact hello and showOsd JSON', () async {
      final transport = _MemoryDaemonTransport();
      transport.onRequest = (message) =>
          transport.receiveJson(<String, Object?>{
            'id': message['id'],
            'ok': true,
            'result': const <String, Object?>{'shown': true},
          });
      final osd = DaemonNativeOsd(
        socketPath: '/nonexistent/test-osd.sock',
        clientFactory: (_) async =>
            DaemonClient(connector: () async => transport),
      );
      addTearDown(osd.dispose);

      await osd.showLevel(
        LevelKind.volume,
        0.45,
        duration: const Duration(milliseconds: 1200),
      );
      await osd.showBatteryAlert('Low', percent: 5, critical: true);

      final sent = transport.sentMessages.map(jsonEncode).toList();
      expect(sent, hasLength(3));
      expect(
        sent[0],
        '{"id":1,"cmd":"hello","params":{"protocolVersion":1,'
        '"clientName":"switch_launcher_osd"}}',
      );
      expect(
        sent[1],
        '{"id":2,"cmd":"showOsd","params":{"kind":"volume","level":45,'
        '"durationMs":1200}}',
      );
      expect(
        sent[2],
        '{"id":3,"cmd":"showOsd","params":{"kind":"battery","level":5,'
        '"text":"Low","severity":"critical","durationMs":4000}}',
      );
    });

    test('returns false when daemon replies with shown: false', () async {
      final transport = _MemoryDaemonTransport();
      transport.onRequest = (message) {
        final id = message['id']! as int;
        final cmd = message['cmd']! as String;
        transport.receiveJson(<String, Object?>{
          'id': id,
          'ok': true,
          'result': cmd == DaemonCommands.showOsd
              ? const <String, Object?>{'shown': false}
              : const <String, Object?>{
                  'protocolVersion': kDaemonProtocolVersion,
                },
        });
      };

      final osd = DaemonNativeOsd(
        socketPath: '/nonexistent/test-osd.sock',
        clientFactory: (_) async =>
            DaemonClient(connector: () async => transport),
      );
      addTearDown(osd.dispose);

      expect(await osd.showLevel(LevelKind.volume, 0.5), isFalse);
    });

    test(
      'resets cached client on error and reconnects cleanly next call',
      () async {
        var attempt = 0;
        final osd = DaemonNativeOsd(
          socketPath: '/nonexistent/test-osd.sock',
          clientFactory: (_) async {
            attempt++;
            final currentAttempt = attempt;
            final transport = _MemoryDaemonTransport();
            transport.onRequest = (message) {
              final id = message['id']! as int;
              final cmd = message['cmd']! as String;
              if (cmd == DaemonCommands.hello) {
                transport.receiveJson(<String, Object?>{
                  'id': id,
                  'ok': true,
                  'result': const <String, Object?>{
                    'protocolVersion': kDaemonProtocolVersion,
                  },
                });
              } else if (cmd == DaemonCommands.showOsd) {
                if (currentAttempt == 1) {
                  transport.receiveJson(<String, Object?>{
                    'id': id,
                    'ok': false,
                    'error': const <String, Object?>{
                      'code': 'internal_error',
                      'message': 'boom',
                    },
                  });
                } else {
                  transport.receiveJson(<String, Object?>{
                    'id': id,
                    'ok': true,
                    'result': const <String, Object?>{'shown': true},
                  });
                }
              }
            };
            return DaemonClient(connector: () async => transport);
          },
        );
        addTearDown(osd.dispose);

        expect(await osd.showLevel(LevelKind.volume, 0.3), isFalse);
        expect(await osd.showLevel(LevelKind.volume, 0.3), isTrue);
        expect(attempt, 2);
      },
    );

    test('returns false on disconnect and connect failure', () async {
      final osd = DaemonNativeOsd(
        socketPath: '/nonexistent/test-osd.sock',
        clientFactory: (_) async => throw StateError('connection refused'),
      );
      addTearDown(osd.dispose);

      expect(
        await osd.showBatteryAlert('Low', percent: 10, critical: false),
        isFalse,
      );

      final transport = _MemoryDaemonTransport();
      transport.onRequest = (message) {
        final id = message['id']! as int;
        final cmd = message['cmd']! as String;
        if (cmd == DaemonCommands.hello) {
          transport.receiveJson(<String, Object?>{
            'id': id,
            'ok': true,
            'result': const <String, Object?>{
              'protocolVersion': kDaemonProtocolVersion,
            },
          });
        } else {
          unawaited(transport.close());
        }
      };

      final disconnectingOsd = DaemonNativeOsd(
        socketPath: '/nonexistent/test-osd.sock',
        clientFactory: (_) async =>
            DaemonClient(connector: () async => transport),
      );
      addTearDown(disconnectingOsd.dispose);

      expect(
        await disconnectingOsd.showLevel(LevelKind.brightness, 0.2),
        isFalse,
      );
    });

    test('dispose closes cached client and marks unavailable', () async {
      final transport = _MemoryDaemonTransport();
      transport.onRequest = (message) {
        final id = message['id']! as int;
        transport.receiveJson(<String, Object?>{
          'id': id,
          'ok': true,
          'result': const <String, Object?>{'shown': true},
        });
      };

      final osd = DaemonNativeOsd(
        socketPath: '/nonexistent/test-osd.sock',
        clientFactory: (_) async =>
            DaemonClient(connector: () async => transport),
      );

      expect(await osd.showLevel(LevelKind.volume, 0.6), isTrue);
      await osd.dispose();
      expect(osd.isAvailable, isFalse);
      expect(transport.closed, isTrue);
      expect(await osd.showLevel(LevelKind.volume, 0.6), isFalse);
    });

    test(
      'UnsupportedNativeOsd reports unavailable and returns false',
      () async {
        const osd = UnsupportedNativeOsd();
        expect(osd.isAvailable, isFalse);
        expect(await osd.showLevel(LevelKind.volume, 0.5), isFalse);
        expect(
          await osd.showBatteryAlert('Low', percent: 12, critical: false),
          isFalse,
        );
      },
    );
  });

  group('osd providers', () {
    test('osdSocketPathProvider reads only the OSD env var', () {
      final c1 = ProviderContainer(
        overrides: [
          compositorEnvironmentProvider.overrideWithValue(const {
            kOsdSocketEnvVar: '/tmp/osd.sock',
          }),
        ],
      );
      addTearDown(c1.dispose);
      expect(c1.read(osdSocketPathProvider), '/tmp/osd.sock');

      final c2 = ProviderContainer(
        overrides: [compositorEnvironmentProvider.overrideWithValue(const {})],
      );
      addTearDown(c2.dispose);
      expect(c2.read(osdSocketPathProvider), isNull);
    });

    test(
      'nativeOsdPortProvider selects DaemonNativeOsd only when configured',
      () {
        final empty = ProviderContainer(
          overrides: [
            compositorEnvironmentProvider.overrideWithValue(const {}),
          ],
        );
        addTearDown(empty.dispose);
        expect(empty.read(nativeOsdPortProvider), isA<UnsupportedNativeOsd>());

        final configured = ProviderContainer(
          overrides: [
            compositorEnvironmentProvider.overrideWithValue(const {
              kOsdSocketEnvVar: '/tmp/osd.sock',
            }),
          ],
        );
        addTearDown(configured.dispose);
        if (io.Platform.isLinux) {
          expect(
            configured.read(nativeOsdPortProvider),
            isA<DaemonNativeOsd>(),
          );
        } else {
          expect(
            configured.read(nativeOsdPortProvider),
            isA<UnsupportedNativeOsd>(),
          );
        }
      },
    );
  });

  group('LevelOsdNotifier', () {
    test(
      'delegates to native OSD without setting Flutter state on success',
      () {
        fakeAsync((async) {
          final fakeOsd = _FakeNativeOsd();
          final container = ProviderContainer(
            overrides: [nativeOsdPortProvider.overrideWithValue(fakeOsd)],
          );
          addTearDown(container.dispose);

          container.read(levelOsdProvider.notifier).show(LevelKind.volume, 1.4);
          async.flushMicrotasks();

          expect(fakeOsd.levelCalls, hasLength(1));
          expect(fakeOsd.levelCalls.single.kind, LevelKind.volume);
          expect(fakeOsd.levelCalls.single.value, 1.0);
          expect(container.read(levelOsdProvider), isNull);
        });
      },
    );

    test('falls back to Flutter state when native OSD returns false', () {
      fakeAsync((async) {
        final fakeOsd = _FakeNativeOsd()
          ..onShowLevel = (_, _, _) async => false;
        final container = ProviderContainer(
          overrides: [nativeOsdPortProvider.overrideWithValue(fakeOsd)],
        );
        addTearDown(container.dispose);

        container
            .read(levelOsdProvider.notifier)
            .show(LevelKind.brightness, 0.35);
        expect(container.read(levelOsdProvider), isNull);
        async.flushMicrotasks();

        expect(
          container.read(levelOsdProvider),
          const LevelOsd(LevelKind.brightness, 0.35),
        );
        async.elapse(const Duration(milliseconds: 1600));
        expect(container.read(levelOsdProvider), isNull);
      });
    });

    test('ignores stale native failure after a newer call succeeds', () {
      fakeAsync((async) {
        final first = Completer<bool>();
        final second = Completer<bool>();
        var call = 0;
        final fakeOsd = _FakeNativeOsd()
          ..onShowLevel = (_, _, _) =>
              ++call == 1 ? first.future : second.future;
        final container = ProviderContainer(
          overrides: [nativeOsdPortProvider.overrideWithValue(fakeOsd)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(levelOsdProvider.notifier);
        notifier.show(LevelKind.volume, 0.2);
        notifier.show(LevelKind.volume, 0.8);

        second.complete(true);
        async.flushMicrotasks();
        first.complete(false);
        async.flushMicrotasks();

        expect(container.read(levelOsdProvider), isNull);
      });
    });
  });

  group('lowBatteryAlertsProvider', () {
    const duration = Duration(seconds: 4);

    Future<
      ({
        _FakeBattery battery,
        _FakeWindow window,
        _FakeNativeOsd osd,
        ProviderContainer container,
      })
    >
    start({required bool inGame, required _FakeNativeOsd osd}) async {
      final battery = _FakeBattery();
      final controllers = _FakeControllers();
      final window = _FakeWindow();
      addTearDown(battery.dispose);

      final container = ProviderContainer(
        overrides: [
          batteryPortProvider.overrideWithValue(battery),
          controllerBatteryPortProvider.overrideWithValue(controllers),
          guideWindowPlatformProvider.overrideWithValue(window),
          nativeOsdPortProvider.overrideWithValue(osd),
          applicationOnScreenProvider.overrideWithValue(inGame),
          stringsProvider.overrideWithValue(const AppStrings('en')),
          batteryAlertDurationProvider.overrideWithValue(duration),
        ],
      );
      addTearDown(container.dispose);
      container.listen(lowBatteryAlertsProvider, (_, _) {});
      container.listen(toastProvider, (_, _) {});
      return (battery: battery, window: window, osd: osd, container: container);
    }

    testWidgets('in game: delegates to native OSD without showNotice', (
      tester,
    ) async {
      final env = await start(inGame: true, osd: _FakeNativeOsd());
      env.battery.events.add(const BatteryStatus(percent: 5));
      await tester.pump();

      expect(env.osd.batteryCalls, hasLength(1));
      expect(env.osd.batteryCalls.single.percent, 5);
      expect(env.osd.batteryCalls.single.critical, isTrue);
      expect(env.osd.batteryCalls.single.duration, duration);
      expect(env.window.calls, isEmpty);
      expect(env.container.read(toastProvider), isNull);

      await tester.pump(duration);
      expect(env.window.calls, isEmpty);
    });

    testWidgets('in game: falls back to Flutter notice when native fails', (
      tester,
    ) async {
      final osd = _FakeNativeOsd()
        ..onShowBattery =
            ({
              required message,
              required percent,
              required critical,
              required duration,
            }) async => false;
      final env = await start(inGame: true, osd: osd);
      env.battery.events.add(const BatteryStatus(percent: 14));
      await tester.pump(const Duration(milliseconds: 1));

      expect(env.osd.batteryCalls, hasLength(1));
      expect(env.container.read(toastProvider)?.message, 'Battery low: 14 %');
      expect(env.window.calls, ['create', 'notice']);

      await tester.pump(duration);
      await tester.pump();
      expect(env.window.calls, ['create', 'notice', 'hide']);
    });

    testWidgets('outside game: keeps normal Flutter toast, skips native OSD', (
      tester,
    ) async {
      final env = await start(inGame: false, osd: _FakeNativeOsd());
      env.battery.events.add(const BatteryStatus(percent: 14));
      await tester.pump();

      expect(env.osd.batteryCalls, isEmpty);
      expect(env.window.calls, isEmpty);
      expect(env.container.read(toastProvider)?.message, 'Battery low: 14 %');

      await tester.pump(duration);
      await tester.pump();
      env.container.dispose();
    });

    testWidgets(
      'quick menu open in game: keeps Flutter toast, skips native OSD',
      (tester) async {
        final env = await start(inGame: true, osd: _FakeNativeOsd());
        env.container
            .read(modalProvider.notifier)
            .show(const QuickMenuState(selected: QuickRow.volume));
        env.battery.events.add(const BatteryStatus(percent: 14));
        await tester.pump();

        expect(env.osd.batteryCalls, isEmpty);
        expect(env.window.calls, isEmpty);
        expect(env.container.read(toastProvider)?.message, 'Battery low: 14 %');

        await tester.pump(duration);
        await tester.pump();
        env.container.dispose();
      },
    );
  });
}
