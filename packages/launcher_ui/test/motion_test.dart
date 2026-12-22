import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<LauncherMotion> motion(
    WidgetTester tester, {
    required bool disableAnimations,
  }) async {
    late LauncherMotion result;
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: Builder(
          builder: (context) {
            result = context.motion;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    return result;
  }

  List<Duration> durations(LauncherMotion m) => [
    m.fast,
    m.press,
    m.exit,
    m.bump,
    m.medium,
    m.slow,
    m.page,
  ];

  testWidgets('animations on: every role has a duration', (tester) async {
    final m = await motion(tester, disableAnimations: false);
    expect(durations(m), everyElement(greaterThan(Duration.zero)));
  });

  testWidgets('disableAnimations zeroes every duration', (tester) async {
    final m = await motion(tester, disableAnimations: true);
    expect(durations(m), everyElement(Duration.zero));
  });
}
