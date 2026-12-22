import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_daemon_client/launcher_daemon_client.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/lifecycle/daemon_lifecycle_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_events.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';

import 'support/lifecycle_fakes.dart';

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
    if (closed) return;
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

Map<String, Object?> _defaultHelloResult([Map<String, Object?>? snapshot]) =>
    <String, Object?>{
      'protocolVersion': kDaemonProtocolVersion,
      'snapshot':
          snapshot ??
          const <String, Object?>{
            'state': 'stopped',
            'applicationId': '',
            'title': '',
            'guideState': 'closed',
            'inputIsolationState': 'released',
            'inputIsolationGeneration': 0,
            'launching': false,
            'applicationInFront': false,
            'quickMenuOpen': false,
          },
    };

DaemonClient _autoReplyClient(
  _MemoryDaemonTransport transport, {
  Map<String, Object?> Function(String cmd, Map<String, Object?> params)?
  responder,
}) {
  transport.onRequest = (message) {
    final id = message['id']! as int;
    final cmd = message['cmd']! as String;
    final rawParams = message['params'];
    final params = rawParams is Map<String, Object?>
        ? rawParams
        : const <String, Object?>{};
    final result = responder != null
        ? responder(cmd, params)
        : cmd == DaemonCommands.hello
        ? _defaultHelloResult()
        : const <String, Object?>{};
    transport.receiveJson(<String, Object?>{
      'id': id,
      'ok': true,
      'result': result,
    });
  };
  return DaemonClient(connector: () async => transport, autoReconnect: false);
}

const _sampleApp = CatalogApplicationAdapter(
  namespace: 'steam',
  sourceId: '480430',
  title: 'Prey',
  launchSpec: ApplicationLaunchSpec(
    executable: '/usr/bin/retroarch',
    arguments: ['-f'],
    cwd: '/home/player',
    steamAppId: 480430,
    environment: {'MANGOHUD': '1'},
    wrapper: ['/usr/bin/steam-run', '480430'],
    processTree: true,
  ),
);

void main() {
  group('DaemonLifecycleController', () {
    test('connect sends hello and synchronizes initial snapshot', () async {
      final transport = _MemoryDaemonTransport();
      final client = _autoReplyClient(
        transport,
        responder: (cmd, params) {
          expect(cmd, DaemonCommands.hello);
          expect(params['protocolVersion'], kDaemonProtocolVersion);
          return _defaultHelloResult(const <String, Object?>{
            'state': 'paused',
            'applicationId': 'steam:480430',
            'title': 'Prey',
            'guideState': 'open',
            'inputIsolationState': 'acquired',
            'inputIsolationGeneration': 4,
            'launching': false,
            'applicationInFront': true,
            'quickMenuOpen': true,
          });
        },
      );
      final controller = DaemonLifecycleController(client: client);
      addTearDown(controller.dispose);

      await controller.connect();

      expect(controller.active, isNull);
      expect(controller.hasActive, isTrue);
      expect(controller.state, LifecycleState.paused);
      expect(controller.guideState, GuideSessionState.open);
      expect(controller.guideIsOpen, isTrue);
      expect(controller.guideSessionActive, isTrue);
      expect(controller.quickMenuOpen, isTrue);
      expect(controller.inputIsolationHeld, isTrue);
      expect(controller.hasPendingLaunch, isFalse);
      expect(controller.snapshot.applicationId, 'steam:480430');
      expect(controller.snapshot.title, 'Prey');
      expect(
        controller.snapshot.inputIsolationState,
        InputIsolationState.acquired,
      );
      expect(controller.snapshot.inputIsolationGeneration, 4);
      expect(controller.snapshot.applicationInFront, isTrue);
    });

    test(
      'runs launch -> snapshot -> signal -> retain -> return -> closeActive',
      () async {
        final transport = _MemoryDaemonTransport();
        final client = _autoReplyClient(transport);
        final controller = DaemonLifecycleController(client: client);
        addTearDown(controller.dispose);

        final states = <LifecycleState>[];
        final signals = <ControllerSignal>[];
        final stateSub = controller.onState.listen(states.add);
        final signalSub = controller.onSignal.listen(signals.add);
        addTearDown(() async {
          await stateSub.cancel();
          await signalSub.cancel();
        });

        await controller.connect();

        await controller.launch(_sampleApp);
        final launchMsg = transport.sentMessages.last;
        expect(launchMsg['cmd'], DaemonCommands.launch);
        final launchParams = launchMsg['params']! as Map<String, Object?>;
        expect(launchParams['id'], 'steam:480430');
        expect(launchParams['title'], 'Prey');
        final spec = launchParams['spec']! as Map<String, Object?>;
        expect(spec['executable'], '/usr/bin/retroarch');
        expect(spec['arguments'], ['-f']);
        expect(spec['cwd'], '/home/player');
        expect(spec['steamAppId'], 480430);
        expect(spec['environment'], {'MANGOHUD': '1'});
        expect(spec['wrapper'], ['/usr/bin/steam-run', '480430']);
        expect(spec['processTree'], isTrue);

        // Daemon reports pending launch veil.
        transport.receiveJson(const <String, Object?>{
          'event': DaemonEvents.snapshot,
          'data': <String, Object?>{
            'state': 'stopped',
            'applicationId': 'steam:480430',
            'title': 'Prey',
            'launching': true,
          },
        });
        await pumpEventQueue();
        expect(controller.hasPendingLaunch, isTrue);
        expect(controller.snapshot.launching, isTrue);

        // Daemon reports app running + guideMenu signal.
        transport.receiveJson(const <String, Object?>{
          'event': DaemonEvents.snapshot,
          'data': <String, Object?>{
            'state': 'running',
            'applicationId': 'steam:480430',
            'title': 'Prey',
            'guideState': 'closed',
            'applicationInFront': true,
          },
        });
        transport.receiveJson(const <String, Object?>{
          'event': DaemonEvents.signal,
          'data': <String, Object?>{'signal': 'guideMenu'},
        });
        await pumpEventQueue();
        expect(controller.state, LifecycleState.running);
        expect(controller.hasActive, isTrue);
        expect(controller.hasPendingLaunch, isFalse);
        expect(signals, [ControllerSignal.guideMenu]);
        expect(states, contains(LifecycleState.running));

        await controller.retainSessionAtLauncher();
        expect(
          transport.sentMessages.last['cmd'],
          DaemonCommands.retainAtLauncher,
        );

        await controller.returnToSession();
        expect(
          transport.sentMessages.last['cmd'],
          DaemonCommands.returnToSession,
        );

        await controller.closeActive();
        expect(transport.sentMessages.last['cmd'], DaemonCommands.closeActive);
      },
    );

    test('forwards showOsd for volume and battery', () async {
      final transport = _MemoryDaemonTransport();
      final client = _autoReplyClient(transport);
      final controller = DaemonLifecycleController(client: client);
      addTearDown(controller.dispose);

      await controller.connect();

      await controller.showOsd(
        const DaemonOsdRequest(kind: DaemonOsdKind.volume, level: 45),
      );
      expect(transport.sentMessages.last['cmd'], DaemonCommands.showOsd);
      expect(transport.sentMessages.last['params'], {
        'kind': 'volume',
        'level': 45,
      });

      await controller.showOsd(
        const DaemonOsdRequest(
          kind: DaemonOsdKind.battery,
          level: 10,
          text: 'Low battery',
          severity: 'warning',
          durationMs: 4000,
        ),
      );
      expect(transport.sentMessages.last['cmd'], DaemonCommands.showOsd);
      expect(transport.sentMessages.last['params'], {
        'kind': 'battery',
        'level': 10,
        'text': 'Low battery',
        'severity': 'warning',
        'durationMs': 4000,
      });
    });

    test('forwards remaining LifecycleControllerPort commands', () async {
      final transport = _MemoryDaemonTransport();
      final client = _autoReplyClient(transport);
      final controller = DaemonLifecycleController(client: client);
      addTearDown(controller.dispose);

      await controller.connect();
      controller.updateOptions(
        const LifecycleOptions(
          launchTimeout: Duration(seconds: 20),
          closeTimeout: Duration(seconds: 5),
        ),
      );
      controller.cancelPendingLaunch();
      await controller.handleGuide();
      await controller.openGuideMenu();
      expect(await controller.openQuickMenu(), isTrue);
      await controller.closeQuickMenu();
      await controller.pause();
      await controller.resume();
      await controller.wakeDisplay();
      await controller.presentLauncher();
      await controller.recoverOrphans();
      await pumpEventQueue();

      final cmds = transport.sentMessages.map((m) => m['cmd']).toList();
      expect(
        cmds,
        containsAllInOrder([
          DaemonCommands.hello,
          DaemonCommands.updateOptions,
          DaemonCommands.cancelPendingLaunch,
          DaemonCommands.guide,
          DaemonCommands.openGuideMenu,
          DaemonCommands.openQuickMenu,
          DaemonCommands.closeQuickMenu,
          DaemonCommands.openGuideMenu,
          DaemonCommands.returnToSession,
          DaemonCommands.wakeDisplay,
          DaemonCommands.presentLauncher,
        ]),
      );
    });

    test('translates daemon error events onto onError', () async {
      final transport = _MemoryDaemonTransport();
      final client = _autoReplyClient(transport);
      final controller = DaemonLifecycleController(client: client);
      addTearDown(controller.dispose);

      final errors = <LifecycleError>[];
      final sub = controller.onError.listen(errors.add);
      addTearDown(sub.cancel);

      await controller.connect();
      transport.receiveJson(const <String, Object?>{
        'event': DaemonEvents.error,
        'data': <String, Object?>{
          'kind': 'pauseFailed',
          'title': 'Prey',
          'detail': 'cgroup.freeze permission denied',
        },
      });
      await pumpEventQueue();

      expect(errors, [
        const LifecycleError(LifecycleErrorKind.pauseFailed, title: 'Prey'),
      ]);
    });
  });

  group('compositorBootProvider daemon selection', () {
    test(
      'uses DaemonLifecycleController when daemon socket is configured',
      () async {
        final transport = _MemoryDaemonTransport();
        final client = _autoReplyClient(transport);
        String? requestedPath;

        final container = ProviderContainer(
          retry: (_, __) => null,
          overrides: [
            compositorEnvironmentProvider.overrideWithValue(const {
              kDaemonSocketEnvVar: '/tmp/fake-daemon.sock',
            }),
            daemonClientFactoryProvider.overrideWithValue((path) async {
              requestedPath = path;
              return client;
            }),
          ],
        );
        addTearDown(container.dispose);

        final boot = await container.read(compositorBootProvider.future);
        expect(requestedPath, '/tmp/fake-daemon.sock');
        expect(boot, isA<CompositorBootSuccess>());
        expect(boot.controller, isA<DaemonLifecycleController>());
        expect(container.read(appControllerProvider), same(boot.controller));
      },
    );

    test(
      'falls back to local compositor when daemon connection fails',
      () async {
        final localCompositor = _StubConnector();
        final container = ProviderContainer(
          retry: (_, __) => null,
          overrides: [
            compositorEnvironmentProvider.overrideWithValue(const {
              kDaemonSocketEnvVar: '/tmp/missing-daemon.sock',
            }),
            daemonClientFactoryProvider.overrideWithValue(
              (_) async => throw StateError('daemon down'),
            ),
            compositorConnectorProvider.overrideWithValue(localCompositor),
            processPortProvider.overrideWithValue(NoProcessPort()),
            pausedSessionStoreProvider.overrideWithValue(
              MemoryPausedSessionStore(),
            ),
          ],
        );
        addTearDown(container.dispose);

        final boot = await container.read(compositorBootProvider.future);
        expect(localCompositor.connects, 1);
        expect(boot, isA<CompositorBootSuccess>());
        expect(boot.controller, isNot(isA<DaemonLifecycleController>()));
      },
    );

    test('returns null daemonSocketPathProvider when env var is absent', () {
      final container = ProviderContainer(
        overrides: [compositorEnvironmentProvider.overrideWithValue(const {})],
      );
      addTearDown(container.dispose);

      expect(container.read(daemonSocketPathProvider), isNull);
    });
  });
}

class _StubConnector implements CompositorConnector {
  int connects = 0;

  @override
  Future<CompositorPort> connect() async {
    connects++;
    return NoopCompositor();
  }
}
