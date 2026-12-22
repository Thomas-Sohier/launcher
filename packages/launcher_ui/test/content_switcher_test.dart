import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const child = Key('child');

  Future<void> pump(WidgetTester tester, int value, {bool animations = true}) =>
      tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: !animations),
            child: LauncherUiScope(
              theme: LauncherTheme(accent: const Color(0xFF00C3E3)),
              child: LauncherStyleScope(
                unit: 1,
                child: Center(
                  child: ContentSwitcher(
                    value: value,
                    child: _Stateful(key: child, value: value),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  double top(WidgetTester tester) => tester.getTopLeft(find.byKey(child)).dy;

  double opacity(WidgetTester tester) => tester
      .widget<Opacity>(
        find.descendant(
          of: find.byType(ContentSwitcher),
          matching: find.byType(Opacity),
        ),
      )
      .opacity;

  testWidgets('new content fades and slides in from the side it comes from', (
    tester,
  ) async {
    await pump(tester, 1);
    final rest = top(tester);
    expect(opacity(tester), 1);

    await pump(tester, 2);
    expect(opacity(tester), 0);
    expect(top(tester), greaterThan(rest), reason: 'forward: from below');
    await tester.pumpAndSettle();
    expect(opacity(tester), 1);
    expect(top(tester), rest);

    await pump(tester, 1);
    expect(top(tester), lessThan(rest), reason: 'back: from above');
    await tester.pumpAndSettle();
  });

  testWidgets('the child keeps its state and is built once', (tester) async {
    await pump(tester, 1);
    final state = tester.state(find.byKey(child));
    await pump(tester, 2);
    await tester.pump(const Duration(milliseconds: 30));
    expect(find.byKey(child), findsOneWidget);
    expect(tester.state(find.byKey(child)), same(state));
    await tester.pumpAndSettle();
  });

  testWidgets('animations off: in place at once', (tester) async {
    await pump(tester, 1, animations: false);
    final rest = top(tester);
    await pump(tester, 2, animations: false);
    expect(opacity(tester), 1);
    expect(top(tester), rest);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}

class _Stateful extends StatefulWidget {
  const _Stateful({super.key, required this.value});
  final int value;

  @override
  State<_Stateful> createState() => _StatefulState();
}

class _StatefulState extends State<_Stateful> {
  @override
  Widget build(BuildContext context) => Text('${widget.value}');
}
