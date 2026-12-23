import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('the focus pulse rests, so an idle screen schedules no frame', (
    tester,
  ) async {
    final theme = LauncherTheme(accent: const Color(0xFF00C3E3));
    await tester.pumpWidget(
      MaterialApp(
        home: LauncherUiScope(
          theme: theme,
          child: const LauncherStyleScope(
            unit: 1,
            child: Center(
              child: FocusFrame(
                active: true,
                child: SizedBox.square(dimension: 100),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isTrue, reason: 'pulsing');

    final focus = theme.at(1).focus;
    await tester.pump(focus.pulse * focus.pulsePasses);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'at rest');

    // A dependency update while still focused must not restart the pulse.
    await tester.pumpWidget(
      MaterialApp(
        home: LauncherUiScope(
          theme: theme,
          child: const LauncherStyleScope(
            unit: 2,
            child: Center(
              child: FocusFrame(
                active: true,
                child: SizedBox.square(dimension: 100),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      tester.binding.hasScheduledFrame,
      isFalse,
      reason: 'stays at rest after dependency update',
    );
  });

  testWidgets('disabling pulse mid-breath stops it cleanly', (tester) async {
    final theme = LauncherTheme(accent: const Color(0xFF00C3E3));
    Future<void> pump({required bool pulseOff}) => tester.pumpWidget(
      MaterialApp(
        home: LauncherUiScope(
          theme: theme,
          child: LauncherStyleScope(
            unit: 1,
            child: pulseOff
                ? const FocusPulseOff(
                    child: Center(
                      child: FocusFrame(
                        active: true,
                        child: SizedBox.square(dimension: 100),
                      ),
                    ),
                  )
                : const Center(
                    child: FocusFrame(
                      active: true,
                      child: SizedBox.square(dimension: 100),
                    ),
                  ),
          ),
        ),
      ),
    );
    await pump(pulseOff: false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isTrue, reason: 'pulsing');

    await pump(pulseOff: true);
    await tester.pump(theme.at(1).focus.pop);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'stopped');
  });

  testWidgets('above a game the outline pops in, then rests at once', (
    tester,
  ) async {
    final theme = LauncherTheme(accent: const Color(0xFF00C3E3));
    Future<void> pump({required bool active}) => tester.pumpWidget(
      MaterialApp(
        home: LauncherUiScope(
          theme: theme,
          child: LauncherStyleScope(
            unit: 1,
            child: FocusPulseOff(
              child: Center(
                child: FocusFrame(
                  active: active,
                  child: const SizedBox.square(dimension: 100),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await pump(active: false);
    await tester.pumpAndSettle();
    await pump(active: true);
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.binding.hasScheduledFrame, isTrue, reason: 'pop');
    await tester.pump(theme.at(1).focus.pop);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'no pulse');
  });

  testWidgets('only the last focused frame answers, then everything rests', (
    tester,
  ) async {
    final feedback = FocusFeedback();
    Future<void> pump({bool modal = false}) => tester.pumpWidget(
      MaterialApp(
        home: LauncherUiScope(
          theme: LauncherTheme(accent: const Color(0xFF00C3E3)),
          feedback: feedback,
          child: LauncherStyleScope(
            unit: 1,
            child: Column(
              children: [
                const FocusFrame(
                  active: true,
                  child: SizedBox.square(key: Key('tile'), dimension: 100),
                ),
                ModalPresence(
                  child: modal
                      ? const FocusFrame(
                          active: true,
                          child: SizedBox.square(
                            key: Key('row'),
                            dimension: 100,
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    double width(String key) => tester.getRect(find.byKey(Key(key))).width;
    Future<void> press() async {
      feedback.press();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
    }

    await pump(modal: true);
    await press();
    expect(width('tile'), 100);
    expect(width('row'), lessThan(100));
    await tester.pump(const Duration(milliseconds: 200));
    expect(width('row'), 100);

    // A modal on its way out no longer answers: the tile behind does.
    await pump();
    await press();
    expect(width('tile'), lessThan(100));
    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('row')), findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'at rest');
  });

  testWidgets('the pulse redraws the outline, never the element inside', (
    tester,
  ) async {
    final artwork = _CountingPainter();
    await tester.pumpWidget(
      MaterialApp(
        home: LauncherUiScope(
          theme: LauncherTheme(accent: const Color(0xFF00C3E3)),
          child: LauncherStyleScope(
            unit: 1,
            child: Center(
              child: FocusFrame(
                active: true,
                child: CustomPaint(
                  painter: artwork,
                  size: const Size.square(100),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(artwork.paints, 1);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.binding.hasScheduledFrame, isTrue, reason: 'pulsing');
    }
    expect(artwork.paints, 1);
    await tester.pumpAndSettle();
  });
}

class _CountingPainter extends CustomPainter {
  int paints = 0;

  @override
  void paint(Canvas canvas, Size size) => paints++;

  @override
  bool shouldRepaint(_CountingPainter old) => false;
}
