import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:switch_launcher/src/features/text_entry/application/key_injector_port.dart';
import 'package:switch_launcher/src/features/text_entry/application/linux_x11_key_injector.dart';
import 'package:switch_launcher/src/gamescope/gamescope_compositor.dart';
import 'package:switch_launcher/src/gamescope/x11_session_group.dart';

class _FakeX11 implements X11Session {
  final List<int> sentKeysyms = [];
  final List<X11Window> windows = [];
  final Map<(int, String), List<int>> properties = {};
  X11Exception? failure;
  bool keyInjectionSupported = true;

  @override
  int get rootWindow => 1;

  @override
  Stream<X11Event> get events => const Stream.empty();

  @override
  Future<List<X11Window>> listWindows() async => List.of(windows);

  @override
  Future<List<int>?> readCardinals(int window, String property) async =>
      properties[(window, property)];

  @override
  Future<void> writeCardinals(
    int window,
    String property,
    List<int> values,
  ) async {
    properties[(window, property)] = values;
  }

  @override
  Future<bool> supportsKeyInjection() async => keyInjectionSupported;

  @override
  Future<void> sendKeysym(int keysym) async {
    if (failure case final error?) throw error;
    sentKeysyms.add(keysym);
  }

  @override
  Future<void> close() async {}
}

void main() {
  group('keysymForCharacter', () {
    test('maps printable ASCII 1:1', () {
      expect(keysymForCharacter(' '), 0x0020);
      expect(keysymForCharacter('A'), 0x0041);
      expect(keysymForCharacter('z'), 0x007A);
      expect(keysymForCharacter('~'), 0x007E);
    });

    test('maps French Latin-1 accented characters 1:1', () {
      expect(keysymForCharacter('é'), 0x00E9);
      expect(keysymForCharacter('à'), 0x00E0);
      expect(keysymForCharacter('ç'), 0x00E7);
      expect(keysymForCharacter('ù'), 0x00F9);
      expect(keysymForCharacter('è'), 0x00E8);
      expect(keysymForCharacter('É'), 0x00C9);
    });

    test('maps codepoints >= 0x0100 with Unicode X11 prefix', () {
      expect(keysymForCharacter('€'), 0x010020AC);
      expect(keysymForCharacter('œ'), 0x01000153);
    });

    test('returns null for empty, multi-rune, or control characters', () {
      expect(keysymForCharacter(''), isNull);
      expect(keysymForCharacter('ab'), isNull);
      expect(keysymForCharacter('\n'), isNull);
      expect(keysymForCharacter('\x7f'), isNull);
      expect(keysymForCharacter('\u0085'), isNull);
    });
  });

  group('keysymForSpecialKey', () {
    test('maps all SpecialKey values to standard X11 keysyms', () {
      expect(keysymForSpecialKey(SpecialKey.backspace), 0xff08);
      expect(keysymForSpecialKey(SpecialKey.enter), 0xff0d);
      expect(keysymForSpecialKey(SpecialKey.space), 0x0020);
      expect(keysymForSpecialKey(SpecialKey.left), 0xff51);
      expect(keysymForSpecialKey(SpecialKey.right), 0xff53);
      expect(keysymForSpecialKey(SpecialKey.escape), 0xff1b);
      expect(keysymForSpecialKey(SpecialKey.tab), 0xff09);
    });
  });

  group('LinuxX11KeyInjector', () {
    test('sends characters and special keys via callback', () async {
      final sent = <int>[];
      final injector = LinuxX11KeyInjector(
        sendKeysym: (keysym) async => sent.add(keysym),
      );

      expect(await injector.isAvailable(), isTrue);
      await injector.typeCharacter('a');
      await injector.typeCharacter('é');
      await injector.typeCharacter('€');
      await injector.pressKey(SpecialKey.enter);
      await injector.pressKey(SpecialKey.backspace);

      expect(sent, [0x0061, 0x00E9, 0x010020AC, 0xff0d, 0xff08]);
    });

    test(
      'reports unavailable when no sender or compositor is available',
      () async {
        final injector = LinuxX11KeyInjector();
        expect(await injector.isAvailable(), isFalse);
        await expectLater(
          injector.typeCharacter('a'),
          throwsA(isA<KeyInjectionException>()),
        );
        await expectLater(
          injector.pressKey(SpecialKey.escape),
          throwsA(isA<KeyInjectionException>()),
        );
      },
    );

    test('throws KeyInjectionException on unsupported character', () async {
      final injector = LinuxX11KeyInjector(sendKeysym: (_) async {});
      await expectLater(
        injector.typeCharacter(''),
        throwsA(isA<KeyInjectionException>()),
      );
      await expectLater(
        injector.typeCharacter('ab'),
        throwsA(isA<KeyInjectionException>()),
      );
    });

    test('wraps backend errors in KeyInjectionException', () async {
      final injector = LinuxX11KeyInjector(
        sendKeysym: (_) async => throw const X11Exception('XTest unavailable'),
      );
      await expectLater(
        injector.pressKey(SpecialKey.tab),
        throwsA(
          isA<KeyInjectionException>().having(
            (e) => e.message,
            'message',
            contains('XTest unavailable'),
          ),
        ),
      );
    });

    test('becomes unavailable after close', () async {
      final injector = LinuxX11KeyInjector(sendKeysym: (_) async {});
      expect(await injector.isAvailable(), isTrue);
      await injector.close();
      expect(await injector.isAvailable(), isFalse);
      await expectLater(
        injector.typeCharacter('a'),
        throwsA(isA<KeyInjectionException>()),
      );
    });

    test('routes through GamescopeCompositor to active app session', () async {
      final primary = _FakeX11();
      final secondary = _FakeX11();
      final compositor = GamescopeCompositor(
        x11: primary,
        applicationSessions: [secondary],
        launcherPid: 100,
      );
      final injector = LinuxX11KeyInjector(resolveCompositor: () => compositor);

      // No app window yet -> targets primary session (0).
      await injector.typeCharacter('a');
      expect(primary.sentKeysyms, [0x0061]);
      expect(secondary.sentKeysyms, isEmpty);

      // Present an app window on secondary session (1) -> targets secondary.
      final appWindow = X11SessionGroup.qualify(1, 42);
      await compositor.presentApplication(appWindow, fullscreen: true);
      await injector.typeCharacter('é');
      await injector.pressKey(SpecialKey.enter);

      expect(primary.sentKeysyms, [0x0061]);
      expect(secondary.sentKeysyms, [0x00E9, 0xff0d]);

      await compositor.close();
    });

    test('isAvailable delegates to compositor.supportsKeyInjection', () async {
      final primary = _FakeX11()..keyInjectionSupported = false;
      final secondary = _FakeX11()..keyInjectionSupported = true;
      final compositor = GamescopeCompositor(
        x11: primary,
        applicationSessions: [secondary],
        launcherPid: 100,
      );
      final injector = LinuxX11KeyInjector(resolveCompositor: () => compositor);

      expect(await injector.isAvailable(), isFalse);

      final appWindow = X11SessionGroup.qualify(1, 42);
      await compositor.presentApplication(appWindow, fullscreen: true);
      expect(await injector.isAvailable(), isTrue);

      await compositor.close();
    });
  });

  group('UnavailableKeyInjector', () {
    test('is unavailable and methods are no-ops', () async {
      const injector = UnavailableKeyInjector();
      expect(await injector.isAvailable(), isFalse);
      await injector.typeCharacter('a');
      await injector.pressKey(SpecialKey.enter);
      await injector.close();
    });
  });
}
