import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/audio/application/audio_route_port.dart';
import 'package:switch_launcher/src/features/dock/application/external_display_port.dart';
import 'package:switch_launcher/src/features/dock/application/linux_external_display.dart';
import 'package:switch_launcher/src/features/idle/application/linux_screen_power.dart';
import 'package:switch_launcher/src/features/idle/application/screen_power_port.dart';
import 'package:switch_launcher/src/providers/audio_route_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/dock_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';

class _FakeResumeSource implements ResumeSource {
  @override
  Stream<void> get resumed => const Stream.empty();

  @override
  Future<void> close() async {}
}

class _FakeScreenPower implements ScreenPowerPort {
  final List<bool> internalCalls = [];
  bool failRestore = false;

  /// Holds the switch-off back until completed.
  Completer<void>? holdOff;

  @override
  bool get isSupported => true;

  @override
  Stream<void> get onResume => const Stream.empty();

  @override
  Future<void> setOn(ScreenPanel panel, {required bool on}) async {
    if (panel != ScreenPanel.internal) return;
    internalCalls.add(on);
    if (!on) await holdOff?.future;
    if (on && failRestore) {
      throw const ScreenPowerException('gamescopectl failed');
    }
  }

  @override
  Future<void> dispose() async {}
}

class _FakeAudioRoutePort implements AudioRoutePort {
  _FakeAudioRoutePort({List<AudioRoute>? initialRoutes})
    : routes = List.of(initialRoutes ?? const []);

  List<AudioRoute> routes;
  final List<String> setDefaultCalls = [];
  bool failSetDefault = false;
  Object? listError;

  /// Holds the route listing back until completed.
  Completer<void>? holdList;

  @override
  Future<List<AudioRoute>> listRoutes() async {
    await holdList?.future;
    final error = listError;
    if (error != null) Error.throwWithStackTrace(error, StackTrace.current);
    return List.unmodifiable(routes);
  }

  @override
  Future<void> setDefault(String id) async {
    if (failSetDefault) {
      throw const AudioRouteException('failed to switch');
    }
    setDefaultCalls.add(id);
    routes = [for (final r in routes) r.copyWith(isDefault: r.id == id)];
  }
}

class _FakeExternalDisplay implements ExternalDisplayPort {
  bool connected = false;
  final _changes = StreamController<bool>.broadcast();

  /// Streams being listened to.
  int watchers = 0;

  void emit({required bool connected}) {
    this.connected = connected;
    _changes.add(connected);
  }

  @override
  Stream<bool> watchExternalConnected() {
    late final StreamController<bool> watch;
    StreamSubscription<bool>? changes;
    watch = StreamController<bool>(
      onListen: () {
        watchers++;
        watch.add(connected);
        changes = _changes.stream.listen(watch.add);
      },
      onCancel: () {
        watchers--;
        unawaited(watch.close());
        return changes?.cancel();
      },
    );
    return watch.stream;
  }
}

/// The Linux backend with its sysfs reading replaced: real files do not
/// complete under virtual time.
class _ProbedDisplay extends LinuxExternalDisplay {
  _ProbedDisplay(StreamController<void> changes)
    : super(changes: () => changes.stream);

  bool connected = false;
  int reads = 0;

  @override
  Future<bool> isExternalConnected() async {
    reads++;
    return connected;
  }
}

final _smartDockEnabledProvider =
    NotifierProvider<_SmartDockEnabledNotifier, bool>(
      _SmartDockEnabledNotifier.new,
    );

class _SmartDockEnabledNotifier extends Notifier<bool> {
  _SmartDockEnabledNotifier({this.initial = true});

  final bool initial;

  @override
  bool build() => initial;

  void enable() => state = true;

  void disable() => state = false;
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  group('LinuxExternalDisplay', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('drm_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<void> writeConnector(String name, String status) async {
      final dir = Directory(p.join(tempDir.path, name));
      await dir.create(recursive: true);
      await File(p.join(dir.path, 'status')).writeAsString('$status\n');
    }

    test('ignores eDP and Writeback, detects DP and HDMI', () async {
      await writeConnector('card1-eDP-1', 'connected');
      await writeConnector('card1-Writeback-1', 'connected');
      await writeConnector('card1-HDMI-A-1', 'disconnected');

      final display = LinuxExternalDisplay(drmPath: tempDir.path);

      expect(await display.isExternalConnected(), isFalse);

      await writeConnector('card1-DP-1', 'connected');
      expect(await display.isExternalConnected(), isTrue);

      await writeConnector('card1-DP-1', 'disconnected');
      expect(await display.isExternalConnected(), isFalse);
    });

    test('returns false when drm directory does not exist', () async {
      final display = LinuxExternalDisplay(
        drmPath: p.join(tempDir.path, 'missing'),
      );

      expect(await display.isExternalConnected(), isFalse);
    });

    test('reads once, then only on a kernel event, distinct values', () {
      fakeAsync((async) {
        final changes = StreamController<void>();
        final display = _ProbedDisplay(changes);
        final events = <bool>[];
        final sub = display.watchExternalConnected().listen(events.add);

        async.elapse(const Duration(hours: 1));
        expect(display.reads, 1);
        expect(events, [false]);

        display.connected = true;
        changes.add(null);
        async.elapse(const Duration(seconds: 1));
        changes.add(null);
        async.elapse(const Duration(seconds: 1));
        expect(display.reads, 3);
        expect(events, [false, true]);

        unawaited(sub.cancel());
        unawaited(changes.close());
        async.flushMicrotasks();
        expect(changes.hasListener, isFalse);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('without kernel events, polls slowly and says so', () {
      final records = <LogRecord>[];
      final logs = Logger.root.onRecord.listen(records.add);
      addTearDown(logs.cancel);

      fakeAsync((async) {
        final changes = StreamController<void>();
        final display = _ProbedDisplay(changes);
        final events = <bool>[];
        final sub = display.watchExternalConnected().listen(events.add);
        changes.addError(UnsupportedError('no netlink'));
        async.flushMicrotasks();
        expect(
          records.map((r) => r.message),
          contains(contains('polling every 15 s')),
        );

        display.connected = true;
        async.elapse(
          externalDisplayFallbackPollInterval - const Duration(seconds: 1),
        );
        expect(events, [false]);
        async.elapse(const Duration(seconds: 1));
        expect(events, [false, true]);

        unawaited(sub.cancel());
        unawaited(changes.close());
        async.flushMicrotasks();
        expect(async.pendingTimers, isEmpty);
      });
    });
  });

  group('LinuxScreenPower internal screen', () {
    test('runs gamescopectl drm_sleep_internal_screen with 1 and 0', () async {
      final commands = <List<String>>[];
      final power = LinuxScreenPower(
        runner: (exe, args) async {
          commands.add([exe, ...args]);
          return ProcessResult(0, 0, '', '');
        },
        resume: _FakeResumeSource(),
      );
      addTearDown(power.dispose);

      await power.setOn(ScreenPanel.internal, on: false);
      await power.setOn(ScreenPanel.internal, on: true);

      expect(commands, [
        ['gamescopectl', 'drm_sleep_internal_screen', '1'],
        ['gamescopectl', 'drm_sleep_internal_screen', '0'],
      ]);
    });

    test('throws ScreenPowerException on command failure', () async {
      final power = LinuxScreenPower(
        runner: (exe, args) async => ProcessResult(0, 1, '', 'convar failed'),
        resume: _FakeResumeSource(),
      );
      addTearDown(power.dispose);

      expect(
        () => power.setOn(ScreenPanel.internal, on: false),
        throwsA(
          isA<ScreenPowerException>().having(
            (e) => e.message,
            'message',
            'convar failed',
          ),
        ),
      );
    });
  });

  group('AudioRoutesNotifier.setRoute', () {
    test('switches route and refreshes state', () async {
      final port = _FakeAudioRoutePort(
        initialRoutes: const [
          AudioRoute(id: '1', name: 'Legion GO', isDefault: true),
          AudioRoute(id: '2', name: 'HDMI 1', isDefault: false),
        ],
      );
      final container = ProviderContainer(
        overrides: [audioRoutePortProvider.overrideWithValue(port)],
      );
      addTearDown(container.dispose);

      final ok = await container
          .read(audioRoutesProvider.notifier)
          .setRoute('2');
      expect(ok, isTrue);
      expect(port.setDefaultCalls, ['2']);
      expect(
        container.read(audioRoutesProvider).firstWhere((r) => r.isDefault).id,
        '2',
      );
    });

    test('returns false when backend throws AudioRouteException', () async {
      final port = _FakeAudioRoutePort(
        initialRoutes: const [
          AudioRoute(id: '1', name: 'Legion GO', isDefault: true),
        ],
      )..failSetDefault = true;
      final container = ProviderContainer(
        overrides: [audioRoutePortProvider.overrideWithValue(port)],
      );
      addTearDown(container.dispose);

      final ok = await container
          .read(audioRoutesProvider.notifier)
          .setRoute('2');
      expect(ok, isFalse);
    });
  });

  group('DockSyncNotifier', () {
    late _FakeScreenPower screen;
    late _FakeAudioRoutePort audio;
    late _FakeExternalDisplay display;

    ProviderContainer makeContainer({required bool smartDockEnabled}) {
      screen = _FakeScreenPower();
      audio = _FakeAudioRoutePort(
        initialRoutes: const [
          AudioRoute(id: 'eq-legion', name: 'Legion GO', isDefault: true),
          AudioRoute(
            id: 'hdmi-0',
            name: '',
            isDefault: false,
            kind: AudioRouteKind.display,
          ),
        ],
      );
      display = _FakeExternalDisplay();
      return ProviderContainer(
        overrides: [
          screenPowerPortProvider.overrideWithValue(screen),
          audioRoutePortProvider.overrideWithValue(audio),
          externalDisplayPortProvider.overrideWithValue(display),
          _smartDockEnabledProvider.overrideWith(
            () => _SmartDockEnabledNotifier(initial: smartDockEnabled),
          ),
          settingsProvider.overrideWith(
            (ref) => Settings(
              energy: EnergySettings(
                smartDock: ref.watch(_smartDockEnabledProvider),
              ),
            ),
          ),
        ],
      );
    }

    test('docks and undocks when smartDockEnabled is true', () async {
      final container = makeContainer(smartDockEnabled: true);
      addTearDown(container.dispose);

      final sub = container.listen(dockSyncProvider, (_, __) {});
      addTearDown(sub.close);
      await _settle();

      expect(container.read(dockSyncProvider), isA<Undocked>());
      expect(screen.internalCalls, [true]);
      screen.internalCalls.clear();

      display.emit(connected: true);
      await _settle();
      await _settle();

      expect(
        container.read(dockSyncProvider),
        const Docked(savedAudioRouteId: 'eq-legion'),
      );
      expect(screen.internalCalls, [false]);
      expect(audio.setDefaultCalls, ['hdmi-0']);

      display.emit(connected: false);
      await _settle();
      await _settle();

      expect(container.read(dockSyncProvider), const Undocked());
      expect(screen.internalCalls, [false, true]);
      expect(audio.setDefaultCalls, ['hdmi-0', 'eq-legion']);
    });

    test('is a no-op when smartDockEnabled is false', () async {
      final container = makeContainer(smartDockEnabled: false);
      addTearDown(container.dispose);

      final sub = container.listen(dockSyncProvider, (_, __) {});
      addTearDown(sub.close);
      await _settle();

      display.emit(connected: true);
      await _settle();
      await _settle();

      expect(container.read(dockSyncProvider), const Undocked());
      // Only the write of every screen made at creation.
      expect(screen.internalCalls, [true]);
      expect(audio.setDefaultCalls, isEmpty);
    });

    test('restores screen and audio when disabled while docked', () async {
      final container = makeContainer(smartDockEnabled: true);
      addTearDown(container.dispose);

      final sub = container.listen(dockSyncProvider, (_, __) {});
      addTearDown(sub.close);
      await _settle();

      screen.internalCalls.clear();

      display.emit(connected: true);
      await _settle();
      await _settle();
      expect(container.read(dockSyncProvider), isA<Docked>());

      container.read(_smartDockEnabledProvider.notifier).disable();
      await _settle();
      await _settle();

      expect(container.read(dockSyncProvider), const Undocked());
      expect(screen.internalCalls, [false, true]);
      expect(audio.setDefaultCalls, ['hdmi-0', 'eq-legion']);
    });

    Future<void> plug(ProviderContainer container, {required bool into}) async {
      display.emit(connected: into);
      await _settle();
      await _settle();
    }

    Future<ProviderContainer> start() async {
      final container = makeContainer(smartDockEnabled: true);
      addTearDown(container.dispose);
      container.listen(dockSyncProvider, (_, __) {});
      await _settle();
      // The write of every screen made at creation.
      expect(screen.internalCalls, [true]);
      screen.internalCalls.clear();
      return container;
    }

    test('disposed while the screen is being switched off', () async {
      final container = await start();
      screen.holdOff = Completer<void>();
      await plug(container, into: true);
      container.dispose();
      screen.holdOff!.complete();
      await _settle();
      expect(screen.internalCalls, [false, true]);
    });

    test('disposed while the audio route is being switched', () async {
      final container = await start();
      audio.holdList = Completer<void>();
      await plug(container, into: true);
      container.dispose();
      await _settle();
      expect(screen.internalCalls, [false, true]);
      audio.holdList!.complete();
      await _settle();
      expect(screen.internalCalls, [false, true]);
    });

    test('unplugging relights even after an unexpected audio error', () async {
      final container = await start();
      audio.listError = StateError('broken backend');
      await plug(container, into: true);
      await plug(container, into: false);
      expect(screen.internalCalls, [false, true]);
    });

    test('a failed switch-on is tried again at the next change', () async {
      final container = await start();
      await plug(container, into: true);
      screen.failRestore = true;
      await plug(container, into: false);
      expect(screen.internalCalls, [false, true]);

      screen.failRestore = false;
      container.read(_smartDockEnabledProvider.notifier).disable();
      await _settle();
      await _settle();
      expect(screen.internalCalls, [false, true, true]);
    });

    test('a failed switch-on is tried again on dispose', () async {
      final container = await start();
      await plug(container, into: true);
      screen.failRestore = true;
      await plug(container, into: false);

      screen.failRestore = false;
      container.dispose();
      await _settle();
      expect(screen.internalCalls, [false, true, true]);
    });

    test('follows nothing while off, reads at once when enabled', () async {
      final container = makeContainer(smartDockEnabled: false);
      addTearDown(container.dispose);
      display.connected = true;
      container.listen(dockSyncProvider, (_, __) {});
      await _settle();
      expect(display.watchers, 0);

      container.read(_smartDockEnabledProvider.notifier).enable();
      await _settle();
      await _settle();
      expect(display.watchers, 1);
      expect(container.read(dockSyncProvider), isA<Docked>());

      container.read(_smartDockEnabledProvider.notifier).disable();
      await _settle();
      await _settle();
      expect(display.watchers, 0);
      expect(container.read(dockSyncProvider), const Undocked());
    });
  });
}
