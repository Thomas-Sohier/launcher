import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:switch_launcher/src/features/system_toggles/application/linux_system_toggles.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_provider.dart';
import 'package:switch_launcher/src/providers/system_toggles_providers.dart';

class _X11 implements X11Session {
  final props = <String, List<int>>{};
  bool fail = false;
  bool closed = false;

  @override
  int get rootWindow => 42;
  @override
  Stream<X11Event> get events => const Stream.empty();
  @override
  Future<List<X11Window>> listWindows() async => const [];
  @override
  Future<List<int>?> readCardinals(int window, String property) async {
    expect(window, 42);
    if (fail) throw const X11Exception('boom');
    return props[property];
  }

  @override
  Future<void> writeCardinals(int window, String property, List<int> v) async {
    expect(window, 42);
    if (fail) throw const X11Exception('boom');
    props[property] = v;
  }

  @override
  Future<bool> supportsKeyInjection() async => true;

  @override
  Future<void> sendKeysym(int keysym) async {}

  @override
  Future<void> close() async => closed = true;
}

/// Remembers the values, refuses on demand, and answers when told to.
class _Port implements SystemTogglesPort {
  final values = {for (final t in SystemToggle.values) t: false};
  final writes = <(SystemToggle, bool)>[];
  Exception? failure;
  Completer<void>? gate;

  @override
  Future<SystemToggleState> read(SystemToggle toggle) async =>
      ToggleReady(on: values[toggle]!);

  @override
  Future<void> write(SystemToggle toggle, {required bool on}) async {
    await gate?.future;
    if (failure case final failure?) throw failure;
    writes.add((toggle, on));
    values[toggle] = on;
  }
}

void main() {
  late _X11 x11;
  late List<String> commands;
  late ProcessResult Function() answer;

  setUp(() {
    x11 = _X11();
    commands = [];
    answer = () => ProcessResult(0, 0, 'Volume: 0.45', '');
  });

  LinuxSystemToggles make({bool gamescope = true}) => LinuxSystemToggles(
    openSession: gamescope ? () async => x11 : null,
    runner: (executable, arguments) async {
      commands.add([executable, ...arguments].join(' '));
      return answer();
    },
  );

  group('microphone', () {
    test('reads the default source, on = not muted', () async {
      expect(
        await make().read(SystemToggle.microphone),
        const ToggleReady(on: true),
      );
      answer = () => ProcessResult(0, 0, 'Volume: 0.45 [MUTED]', '');
      expect(
        await make().read(SystemToggle.microphone),
        const ToggleReady(on: false),
      );
      expect(commands.toSet(), {'wpctl get-volume @DEFAULT_AUDIO_SOURCE@'});
    });

    test('mutes and unmutes with a fixed argv', () async {
      final toggles = make();
      await toggles.write(SystemToggle.microphone, on: false);
      await toggles.write(SystemToggle.microphone, on: true);
      expect(commands, [
        'wpctl set-mute @DEFAULT_AUDIO_SOURCE@ 1',
        'wpctl set-mute @DEFAULT_AUDIO_SOURCE@ 0',
      ]);
    });

    test('no source: unavailable, and a typed error on write', () async {
      answer = () => ProcessResult(0, 3, '', 'no default source');
      expect(
        await make().read(SystemToggle.microphone),
        isA<ToggleUnavailable>(),
      );
      await expectLater(
        make().write(SystemToggle.microphone, on: true),
        throwsA(
          isA<SystemToggleException>()
              .having((e) => e.toggle, 'toggle', SystemToggle.microphone)
              .having((e) => e.message, 'message', 'no default source'),
        ),
      );
    });
  });

  group('night mode', () {
    test('writes three floats as CARDINAL bits, zeros to stop', () async {
      final toggles = make();
      expect(
        await toggles.read(SystemToggle.nightMode),
        const ToggleReady(on: false),
        reason: 'never written: gamescope applies no tint',
      );
      await toggles.write(SystemToggle.nightMode, on: true);
      final bits = x11.props['GAMESCOPE_COLOR_NIGHT_MODE']!;
      expect(bits, hasLength(3));
      expect(bits.first, 0x3F800000, reason: '1.0 as IEEE 754');
      expect(bits.map(LinuxSystemToggles.floatFromBits), [
        1.0,
        closeTo(.08, 1e-6),
        closeTo(.4, 1e-6),
      ]);
      expect(
        await toggles.read(SystemToggle.nightMode),
        const ToggleReady(on: true),
      );
      await toggles.write(SystemToggle.nightMode, on: false);
      expect(x11.props['GAMESCOPE_COLOR_NIGHT_MODE'], [0, 0, 0]);
      expect(
        await toggles.read(SystemToggle.nightMode),
        const ToggleReady(on: false),
      );
    });
  });

  group('HDR', () {
    test('unavailable unless the display supports it', () async {
      expect(await make().read(SystemToggle.hdr), isA<ToggleUnavailable>());
      x11.props['GAMESCOPE_DISPLAY_SUPPORTS_HDR'] = [0];
      expect(await make().read(SystemToggle.hdr), isA<ToggleUnavailable>());
      await expectLater(
        make().write(SystemToggle.hdr, on: true),
        throwsA(isA<SystemToggleException>()),
      );
      expect(x11.props, isNot(contains('GAMESCOPE_DISPLAY_HDR_ENABLED')));
    });

    test('writes 0 or 1 and reads it back', () async {
      x11.props['GAMESCOPE_DISPLAY_SUPPORTS_HDR'] = [1];
      final toggles = make();
      expect(
        await toggles.read(SystemToggle.hdr),
        const ToggleReady(on: false),
      );
      await toggles.write(SystemToggle.hdr, on: true);
      expect(x11.props['GAMESCOPE_DISPLAY_HDR_ENABLED'], [1]);
      expect(await toggles.read(SystemToggle.hdr), const ToggleReady(on: true));
      await toggles.write(SystemToggle.hdr, on: false);
      expect(x11.props['GAMESCOPE_DISPLAY_HDR_ENABLED'], [0]);
    });

    test('gamescope started with HDR on, nothing written yet', () async {
      x11.props['GAMESCOPE_DISPLAY_SUPPORTS_HDR'] = [1];
      x11.props['GAMESCOPE_HDR_OUTPUT_FEEDBACK'] = [1];
      expect(await make().read(SystemToggle.hdr), const ToggleReady(on: true));
    });
  });

  test('outside gamescope only the microphone can be driven', () async {
    final toggles = make(gamescope: false);
    expect(
      await toggles.read(SystemToggle.nightMode),
      isA<ToggleUnavailable>(),
    );
    expect(await toggles.read(SystemToggle.hdr), isA<ToggleUnavailable>());
    expect(await toggles.read(SystemToggle.microphone), isA<ToggleReady>());
    await expectLater(
      toggles.write(SystemToggle.nightMode, on: true),
      throwsA(isA<SystemToggleException>()),
    );
  });

  test('a lost X11 session is unavailable, then a typed error', () async {
    x11.fail = true;
    final toggles = make();
    expect(
      await toggles.read(SystemToggle.nightMode),
      isA<ToggleUnavailable>(),
    );
    await expectLater(
      toggles.write(SystemToggle.nightMode, on: true),
      throwsA(isA<SystemToggleException>()),
    );
    await toggles.dispose();
    expect(x11.closed, isTrue);
  });

  group('SystemTogglesNotifier', () {
    late _Port port;
    late ProviderContainer container;

    setUp(() {
      port = _Port();
      container = ProviderContainer(
        overrides: [systemTogglesPortProvider.overrideWithValue(port)],
      );
      addTearDown(container.dispose);
    });

    test('an unread toggle is not flipped', () async {
      await container
          .read(systemTogglesProvider.notifier)
          .flip(SystemToggle.nightMode);
      expect(port.writes, isEmpty);
    });

    test('two quick presses reach the system in order', () async {
      final notifier = container.read(systemTogglesProvider.notifier);
      await notifier.refresh();
      port.gate = Completer();
      final first = notifier.flip(SystemToggle.nightMode);
      final second = notifier.flip(SystemToggle.nightMode);
      port.gate!.complete();
      await Future.wait([first, second]);
      expect(port.writes, [
        (SystemToggle.nightMode, true),
        (SystemToggle.nightMode, false),
      ]);
      expect(
        container.read(systemTogglesProvider).nightMode,
        const ToggleReady(on: false),
      );
    });

    test('a refusal puts the real value back and is rethrown', () async {
      final notifier = container.read(systemTogglesProvider.notifier);
      await notifier.refresh();
      port.failure = const SystemToggleException(SystemToggle.microphone, 'no');
      await expectLater(
        notifier.flip(SystemToggle.microphone),
        throwsA(isA<SystemToggleException>()),
      );
      expect(
        container.read(systemTogglesProvider).microphone,
        const ToggleReady(on: false),
      );
    });
  });
}
