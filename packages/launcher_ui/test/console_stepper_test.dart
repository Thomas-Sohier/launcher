import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a long value is cut short and the label keeps its place', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LauncherUiScope(
          theme: LauncherTheme(accent: const Color(0xFF38BDF8)),
          child: LauncherStyleScope(
            unit: 1,
            child: Center(
              child: SizedBox(
                width: 560,
                child: ConsoleStepperRow(
                  label: 'Output',
                  valueText: 'Radeon High Definition Audio Controller ' * 3,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.text('Output')).width, greaterThan(40));
    final row = tester.getRect(find.byType(ConsoleStepperRow));
    final next = tester.getRect(find.byIcon(LucideIcons.chevronRight));
    expect(next.right, lessThanOrEqualTo(row.right));
  });
}
