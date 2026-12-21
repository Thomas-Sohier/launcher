import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';

void main() {
  testWidgets('the focus pulse rests, so an idle screen schedules no frame', (
    tester,
  ) async {
    final theme = LauncherTheme(accent: const Color(0xFF00C3E3));
    await tester.pumpWidget(
      MaterialApp(
        home: LauncherScope(
          theme: theme,
          strings: const AppStrings('fr'),
          assetsRoot: '',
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
}
