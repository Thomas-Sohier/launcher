import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:switch_launcher/src/features/game_resolution/game_resolution_port.dart';
import 'package:switch_launcher/src/features/game_resolution/game_resolution_session.dart';
import 'package:switch_launcher/src/features/game_resolution/gamescope_game_resolution.dart';

class _X11 implements X11Session {
  final written = <(int, String, List<int>)>[];
  bool fails = false;
  int closed = 0;

  @override
  int get rootWindow => 7;

  @override
  Future<void> writeCardinals(int window, String property, List<int> v) async {
    if (fails) throw StateError('gone');
    written.add((window, property, v));
  }

  @override
  Future<void> close() async => closed++;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

class _Port implements GameResolutionPort {
  final sizes = <PixelSize?>[];
  bool fails = false;

  @override
  bool get isSupported => true;

  @override
  Future<void> setSize(PixelSize? size) async {
    if (fails) throw const GameResolutionException('refused');
    sizes.add(size);
  }

  @override
  Future<void> dispose() async {}
}

const PixelSize _panel = (width: 2560, height: 1600);

void main() {
  test('shares of the screen, clamped to the offered ones', () {
    expect(renderSize(_panel, 100), _panel);
    expect(renderSize(_panel, 75), (width: 1920, height: 1200));
    expect(renderSize(_panel, 50), (width: 1280, height: 800));
    expect(renderSize(_panel, 5), (width: 1280, height: 800));
    expect(renderSize(_panel, 400), _panel);
    expect(renderSize((width: 1366, height: 768), 75), (
      width: 1024,
      height: 576,
    ));
  });

  test(
    'gamescope resizes the display of the games, not the launcher',
    () async {
      final x11 = _X11();
      final port = GamescopeGameResolution(openSession: () async => x11);
      await port.setSize((width: 1920, height: 1200));
      await port.setSize(null);
      expect(x11.written.map((w) => w.$1), [7, 7]);
      expect(x11.written.map((w) => w.$2).toSet(), {
        'GAMESCOPE_XWAYLAND_MODE_CONTROL',
      });
      expect(x11.written.map((w) => w.$3), [
        [1, 1920, 1200, 0],
        [1, 16384, 16384, 0],
      ]);
      x11.fails = true;
      await expectLater(
        port.setSize(null),
        throwsA(isA<GameResolutionException>()),
      );
    },
  );

  group('session', () {
    late _Port port;
    late GameResolutionSession session;
    setUp(() {
      port = _Port();
      session = GameResolutionSession(port, screen: () => _panel);
    });

    test('writes nothing while nobody asks for less', () async {
      await session.begin(null);
      await session.begin(100);
      await session.end();
      expect(port.sizes, isEmpty);
    });

    test('gives the screen back when the game ends', () async {
      await session.begin(75);
      await session.end();
      await session.end();
      expect(port.sizes, [(width: 1920, height: 1200), null]);
    });

    test('the next game does not inherit it', () async {
      await session.begin(50);
      await session.begin(null);
      expect(port.sizes, [(width: 1280, height: 800), null]);
    });

    test('written again, once, after the Steam client wrote its own', () async {
      await session.gameStarted();
      expect(port.sizes, isEmpty);
      await session.begin(50);
      await session.gameStarted();
      await session.gameStarted();
      const half = (width: 1280, height: 800);
      expect(port.sizes, [half, half]);
      await session.end();
      await session.gameStarted();
      expect(port.sizes, [half, half, null]);
    });

    test('a refusal never stops the launch', () async {
      port.fails = true;
      await session.begin(50);
      await session.end();
      expect(port.sizes, isEmpty);
    });
  });
}
