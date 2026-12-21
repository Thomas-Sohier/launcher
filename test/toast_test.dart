import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/notifications/toast_layer.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

void main() {
  group('ToastNotifier', () {
    test('keeps the severity of the message', () {
      final container = ProviderContainer(
        overrides: [toastProvider.overrideWith(ToastNotifier.new)],
      );
      addTearDown(container.dispose);
      final notifier = container.read(toastProvider.notifier);

      notifier.show('Saved');
      expect(container.read(toastProvider)?.severity, ToastSeverity.info);

      notifier.error('Could not save');
      expect(container.read(toastProvider)?.isError, isTrue);
      expect(container.read(toastProvider)?.message, 'Could not save');
    });

    test('a message leaves on its own', () {
      fakeAsync((async) {
        final container = ProviderContainer(
          overrides: [
            toastProvider.overrideWith(
              () => ToastNotifier(duration: const Duration(seconds: 4)),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.read(toastProvider.notifier).show('Saved');
        expect(container.read(toastProvider), isNotNull);

        async.elapse(const Duration(seconds: 3));
        expect(container.read(toastProvider), isNotNull);
        async.elapse(const Duration(seconds: 2));
        expect(container.read(toastProvider), isNull);
      });
    });

    test('a newer message restarts the timer of the older one', () {
      fakeAsync((async) {
        final container = ProviderContainer(
          overrides: [
            toastProvider.overrideWith(
              () => ToastNotifier(duration: const Duration(seconds: 4)),
            ),
          ],
        );
        addTearDown(container.dispose);
        final notifier = container.read(toastProvider.notifier);

        notifier.show('First');
        async.elapse(const Duration(seconds: 3));
        notifier.show('Second');
        async.elapse(const Duration(seconds: 3));

        // The first message's timer must not clear the second one.
        expect(container.read(toastProvider)?.message, 'Second');
        async.elapse(const Duration(seconds: 2));
        expect(container.read(toastProvider), isNull);
      });
    });
  });

  group('ToastPill', () {
    final theme = LauncherTheme(accent: const Color(0xFF00E5FF));

    Future<void> pump(WidgetTester tester, Toast toast) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: LauncherScope(
              theme: theme,
              strings: const AppStrings('en'),
              assetsRoot: '',
              child: LauncherStyleScope(
                unit: 1,
                child: ToastPill(toast: toast),
              ),
            ),
          ),
        ),
      ),
    );

    testWidgets('says what kind of message it is', (tester) async {
      await pump(tester, const Toast('Saved /home/thomas'));
      expect(find.text('Saved /home/thomas'), findsOneWidget);
      expect(find.byIcon(Icons.info_outline_rounded), findsOneWidget);
      expect(find.byIcon(Icons.error_outline_rounded), findsNothing);
    });

    testWidgets('a failure wears the danger colour', (tester) async {
      await pump(
        tester,
        const Toast('Could not save', severity: ToastSeverity.error),
      );
      expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
      final icon = tester.widget<Icon>(
        find.byIcon(Icons.error_outline_rounded),
      );
      expect(icon.color, theme.colors.danger);
    });
  });
}
