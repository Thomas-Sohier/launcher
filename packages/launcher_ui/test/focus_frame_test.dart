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
}
