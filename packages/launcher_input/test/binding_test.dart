import 'package:launcher_input/launcher_input.dart';
import 'package:test/test.dart';

InputEvent press(int code) => InputEvent(evKey, code, 1);
InputEvent release(int code) => InputEvent(evKey, code, 0);

void main() {
  group('Binding encode/decode', () {
    test('round-trips all kinds', () {
      for (final b in [
        Binding.guideButton(),
        Binding.startSelectCombo(),
        Binding(
            kind: BindingKind.longPress,
            codes: const [GamepadCode.btnMode],
            longPress: const Duration(milliseconds: 800)),
      ]) {
        expect(Binding.decode(b.encode()).encode(), b.encode());
      }
    });

    test('accepts legacy GAMEPAD_BTN_MODE token', () {
      final b = Binding.decode('GAMEPAD_BTN_MODE');
      expect(b.kind, BindingKind.simple);
      expect(b.codes, [GamepadCode.btnMode]);
    });
  });

  group('BindingDetector', () {
    test('simple fires on press edge only', () {
      final d = BindingDetector([Binding.guideButton()]);
      expect(d.feed(press(GamepadCode.btnMode)), isNotNull);
      // Autorepeat / re-press without release does not re-fire.
      expect(d.feed(const InputEvent(evKey, GamepadCode.btnMode, 2)), isNull);
      expect(d.feed(release(GamepadCode.btnMode)), isNull);
    });

    test('combo fires only when all keys held', () {
      final d = BindingDetector([Binding.startSelectCombo()]);
      expect(d.feed(press(GamepadCode.btnSelect)), isNull);
      final fired = d.feed(press(GamepadCode.btnStart));
      expect(fired, isNotNull);
      expect(fired!.kind, BindingKind.combo);
    });

    test('long-press fires via tick after threshold', () {
      var now = 0;
      final d = BindingDetector(
        [
          Binding(
              kind: BindingKind.longPress,
              codes: const [GamepadCode.btnMode],
              longPress: const Duration(milliseconds: 600))
        ],
        nowMs: () => now,
      );
      d.feed(press(GamepadCode.btnMode));
      now = 300;
      expect(d.feedTick(), isNull);
      now = 650;
      expect(d.feedTick(), isNotNull);
      // Does not re-fire while still held.
      now = 900;
      expect(d.feedTick(), isNull);
    });
  });

  group('BindingLearner', () {
    test('single quick press -> simple', () {
      var now = 0;
      final l = BindingLearner(nowMs: () => now);
      l.feed(press(GamepadCode.btnSouth));
      now = 100;
      final b = l.feed(release(GamepadCode.btnSouth));
      expect(b!.kind, BindingKind.simple);
      expect(b.codes, [GamepadCode.btnSouth]);
    });

    test('two simultaneous keys -> combo', () {
      final l = BindingLearner();
      l.feed(press(GamepadCode.btnSelect));
      l.feed(press(GamepadCode.btnStart));
      final b = l.feed(release(GamepadCode.btnStart));
      expect(b!.kind, BindingKind.combo);
      expect(b.codes.toSet(), {GamepadCode.btnSelect, GamepadCode.btnStart});
    });

    test('long hold -> longPress', () {
      var now = 0;
      final l = BindingLearner(nowMs: () => now);
      l.feed(press(GamepadCode.btnMode));
      now = 700;
      final b = l.feed(release(GamepadCode.btnMode));
      expect(b!.kind, BindingKind.longPress);
    });
  });

  test('the time left before a long press lets the event loop sleep', () {
    var now = 0;
    final binding = Binding(
      kind: BindingKind.longPress,
      codes: const [GamepadCode.btnMode],
      longPress: const Duration(milliseconds: 600),
    );
    final detector = BindingDetector([binding], nowMs: () => now);
    expect(detector.untilTick, isNull);
    detector.feed(const InputEvent(1, GamepadCode.btnSouth, 1));
    expect(detector.untilTick, isNull, reason: 'not a long-press key');
    detector.feed(const InputEvent(1, GamepadCode.btnMode, 1));
    now = 200;
    expect(detector.untilTick, const Duration(milliseconds: 400));
    now = 700;
    expect(detector.untilTick, Duration.zero);
    expect(detector.feedTick(), binding);
    expect(detector.untilTick, isNull, reason: 'fires once per hold');
  });
}
