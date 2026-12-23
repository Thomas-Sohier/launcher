import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_input_linux/src/stick_axis_decoder.dart';
import 'package:test/test.dart';

const int _evAbs = 0x03;

InputEvent _abs(int code, int value) => InputEvent(_evAbs, code, value);

List<(NavKey, bool)> _pairs(List<NavEvent> events) =>
    [for (final e in events) (e.key, e.pressed)];

void main() {
  test('normalizes unsigned 0..255 and signed -32768..32767 ranges', () {
    expect(
        StickAxisDecoder.normalize(0, min: 0, max: 255), closeTo(-1.0, 1e-6));
    expect(
        StickAxisDecoder.normalize(128, min: 0, max: 255), closeTo(0.0, 0.01));
    expect(
        StickAxisDecoder.normalize(255, min: 0, max: 255), closeTo(1.0, 1e-6));

    expect(
      StickAxisDecoder.normalize(-32768, min: -32768, max: 32767),
      closeTo(-1.0, 1e-6),
    );
    expect(
      StickAxisDecoder.normalize(0, min: -32768, max: 32767),
      closeTo(0.0, 0.001),
    );
    expect(
      StickAxisDecoder.normalize(32767, min: -32768, max: 32767),
      closeTo(1.0, 1e-6),
    );

    // Invalid bounds return neutral.
    expect(StickAxisDecoder.normalize(100, min: 5, max: 5), 0.0);
    expect(StickAxisDecoder.normalize(100, min: 10, max: 5), 0.0);

    // Out-of-bounds raw values are clamped.
    expect(StickAxisDecoder.normalize(300, min: 0, max: 255), 1.0);
    expect(StickAxisDecoder.normalize(-50, min: 0, max: 255), -1.0);
  });

  test('applies enter/release hysteresis at 0.55 / 0.35', () {
    final decoder = StickAxisDecoder();
    const pad = '/dev/input/event0';
    decoder.configureDevice(
      pad,
      rangeX: (min: -100, max: 100),
      rangeY: (min: -100, max: 100),
    );

    // Below engage threshold (0.55).
    expect(decoder.feed(pad, _abs(NavAbsCode.absX, 54)), isEmpty);
    // Crosses engage threshold.
    expect(
      _pairs(decoder.feed(pad, _abs(NavAbsCode.absX, 55))),
      [(NavKey.right, true)],
    );
    // Drops between release (0.35) and engage (0.55): stays engaged.
    expect(decoder.feed(pad, _abs(NavAbsCode.absX, 40)), isEmpty);
    expect(decoder.feed(pad, _abs(NavAbsCode.absX, 35)), isEmpty);
    // Drops below release threshold: releases.
    expect(
      _pairs(decoder.feed(pad, _abs(NavAbsCode.absX, 34))),
      [(NavKey.right, false)],
    );
    // Negative direction hysteresis.
    expect(
      _pairs(decoder.feed(pad, _abs(NavAbsCode.absX, -60))),
      [(NavKey.left, true)],
    );
    expect(decoder.feed(pad, _abs(NavAbsCode.absX, -35)), isEmpty);
    expect(
      _pairs(decoder.feed(pad, _abs(NavAbsCode.absX, -34))),
      [(NavKey.left, false)],
    );
    // Direct snap from positive to negative releases positive and presses negative.
    expect(
      _pairs(decoder.feed(pad, _abs(NavAbsCode.absX, 80))),
      [(NavKey.right, true)],
    );
    expect(
      _pairs(decoder.feed(pad, _abs(NavAbsCode.absX, -80))),
      [(NavKey.right, false), (NavKey.left, true)],
    );
  });

  test('tracks multiple controllers independently with distinct ranges', () {
    final decoder = StickAxisDecoder();
    const padA = '/dev/input/event1'; // 0..255
    const padB = '/dev/input/event2'; // -32768..32767
    decoder.configureDevice(
      padA,
      rangeX: (min: 0, max: 255),
      rangeY: (min: 0, max: 255),
    );
    decoder.configureDevice(padB);

    // Push padA right (raw 230 -> ~0.80).
    expect(
      _pairs(decoder.feed(padA, _abs(NavAbsCode.absX, 230))),
      [(NavKey.right, true)],
    );
    // Neutral on padB must NOT release padA's right state.
    expect(decoder.feed(padB, _abs(NavAbsCode.absX, 0)), isEmpty);
    // Push padB down (raw 25000 -> ~0.76).
    expect(
      _pairs(decoder.feed(padB, _abs(NavAbsCode.absY, 25000))),
      [(NavKey.down, true)],
    );
    // Hats are also tracked independently per controller.
    expect(
      _pairs(decoder.feed(padA, _abs(NavAbsCode.absHat0x, -1))),
      [(NavKey.left, true)],
    );
    expect(decoder.feed(padB, _abs(NavAbsCode.absHat0x, 0)), isEmpty);
    expect(
      _pairs(decoder.feed(padA, _abs(NavAbsCode.absHat0x, 0))),
      [(NavKey.left, false)],
    );

    // Removing padA clears its state and range without affecting padB.
    decoder.removeDevice(padA);
    expect(decoder.feed(padB, _abs(NavAbsCode.absY, 0)), isNotEmpty);
  });

  test('suppresses secondary axis when perpendicular axis is dominant', () {
    final decoder = StickAxisDecoder();
    const pad = '/dev/input/event3';
    decoder.configureDevice(
      pad,
      rangeX: (min: -100, max: 100),
      rangeY: (min: -100, max: 100),
    );

    // X strongly deflected (0.90).
    expect(
      _pairs(decoder.feed(pad, _abs(NavAbsCode.absX, 90))),
      [(NavKey.right, true)],
    );
    // Y crosses 0.55 but |X| (0.90) > |Y| (0.58) * 1.5 (0.87): suppressed.
    expect(decoder.feed(pad, _abs(NavAbsCode.absY, 58)), isEmpty);
    // Y strengthens so |X| (0.90) is no longer > |Y| (0.65) * 1.5 (0.975): engages.
    expect(
      _pairs(decoder.feed(pad, _abs(NavAbsCode.absY, 65))),
      [(NavKey.down, true)],
    );
  });

  test('balanced diagonal engages both axes', () {
    final decoder = StickAxisDecoder();
    const pad = '/dev/input/event4';
    decoder.configureDevice(
      pad,
      rangeX: (min: -100, max: 100),
      rangeY: (min: -100, max: 100),
    );

    expect(
      _pairs(decoder.feed(pad, _abs(NavAbsCode.absX, 70))),
      [(NavKey.right, true)],
    );
    expect(
      _pairs(decoder.feed(pad, _abs(NavAbsCode.absY, 70))),
      [(NavKey.down, true)],
    );
  });

  test('reset clears axis positions while preserving configured ranges', () {
    final decoder = StickAxisDecoder();
    const pad = '/dev/input/event5';
    decoder.configureDevice(
      pad,
      rangeX: (min: 0, max: 255),
      rangeY: (min: 0, max: 255),
    );

    expect(
      _pairs(decoder.feed(pad, _abs(NavAbsCode.absX, 255))),
      [(NavKey.right, true)],
    );
    decoder.reset();
    // Returning to neutral after reset emits nothing (already cleared).
    expect(decoder.feed(pad, _abs(NavAbsCode.absX, 128)), isEmpty);
    // The 0..255 range is still active, so 255 engages right again.
    expect(
      _pairs(decoder.feed(pad, _abs(NavAbsCode.absX, 255))),
      [(NavKey.right, true)],
    );
  });

  test('decodes ABS_RY with hysteresis and independent state from left stick',
      () {
    final decoder = StickAxisDecoder();
    const pad = '/dev/input/event6';
    decoder.configureDevice(
      pad,
      rangeX: (min: -100, max: 100),
      rangeY: (min: -100, max: 100),
      rangeRy: (min: 0, max: 200),
    );

    // Engage left stick strongly right (0.95) and down (0.80).
    expect(
      _pairs(decoder.feed(pad, _abs(NavAbsCode.absX, 95))),
      [(NavKey.right, true)],
    );
    expect(
      _pairs(decoder.feed(pad, _abs(NavAbsCode.absY, 80))),
      [(NavKey.down, true)],
    );

    // ABS_RY uses its own range (0..200, center 100) and is not suppressed by
    // the left stick's dominant X axis.
    expect(decoder.feed(pad, _abs(NavAbsCode.absRy, 154)), isEmpty);
    expect(
      _pairs(decoder.feed(pad, _abs(NavAbsCode.absRy, 155))),
      [(NavKey.down, true)],
    );
    // Hysteresis keeps ABS_RY engaged until below 0.35 (raw < 135).
    expect(decoder.feed(pad, _abs(NavAbsCode.absRy, 135)), isEmpty);
    expect(
      _pairs(decoder.feed(pad, _abs(NavAbsCode.absRy, 134))),
      [(NavKey.down, false)],
    );
    // Releasing ABS_RY must not disturb left stick state (still down).
    expect(
      _pairs(decoder.feed(pad, _abs(NavAbsCode.absY, 0))),
      [(NavKey.down, false)],
    );
    // Negative ABS_RY emits up.
    expect(
      _pairs(decoder.feed(pad, _abs(NavAbsCode.absRy, 20))),
      [(NavKey.up, true)],
    );
    // reset() clears ABS_RY position while preserving rangeRy.
    decoder.reset();
    expect(decoder.feed(pad, _abs(NavAbsCode.absRy, 100)), isEmpty);
    expect(
      _pairs(decoder.feed(pad, _abs(NavAbsCode.absRy, 0))),
      [(NavKey.up, true)],
    );
  });
}
