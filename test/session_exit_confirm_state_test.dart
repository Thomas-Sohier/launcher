import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/launcher_scope_host.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_exit_confirm_state.dart';
import 'package:switch_launcher/src/features/session_switch/presentation/session_exit_confirm_dialog.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

void main() {
  group('SessionExitConfirmState', () {
    test('defaults to Cancel and wraps in both directions', () {
      const prompt = SessionExitConfirmState(
        runningTitle: 'Hades',
        reason: SessionExitReason.desktopMode,
      );

      expect(prompt.runningTitle, 'Hades');
      expect(prompt.reason, SessionExitReason.desktopMode);
      expect(prompt.selected, SessionExitChoice.cancel);

      final next = prompt.moved(1);
      expect(next.selected, SessionExitChoice.closeAndContinue);
      expect(next.runningTitle, 'Hades');
      expect(next.reason, SessionExitReason.desktopMode);
      // Original state remains unchanged (immutable).
      expect(prompt.selected, SessionExitChoice.cancel);

      expect(prompt.moved(-1).selected, SessionExitChoice.closeAndContinue);
      expect(next.moved(1).selected, SessionExitChoice.cancel);
      expect(prompt.moved(2), prompt);
    });

    test('copyWith updates only the specified fields', () {
      const prompt = SessionExitConfirmState(
        runningTitle: 'Hades',
        reason: SessionExitReason.desktopMode,
      );

      final selected = prompt.copyWith(
        selected: SessionExitChoice.closeAndContinue,
      );
      expect(selected.runningTitle, 'Hades');
      expect(selected.reason, SessionExitReason.desktopMode);
      expect(selected.selected, SessionExitChoice.closeAndContinue);

      final changed = prompt.copyWith(
        runningTitle: 'Celeste',
        reason: SessionExitReason.updateRestart,
      );
      expect(changed.runningTitle, 'Celeste');
      expect(changed.reason, SessionExitReason.updateRestart);
      expect(changed.selected, SessionExitChoice.cancel);
    });

    test('equality and hashCode cover all fields', () {
      const a = SessionExitConfirmState(
        runningTitle: 'Hades',
        reason: SessionExitReason.desktopMode,
      );
      const b = SessionExitConfirmState(
        runningTitle: 'Hades',
        reason: SessionExitReason.desktopMode,
      );
      const differentTitle = SessionExitConfirmState(
        runningTitle: 'Celeste',
        reason: SessionExitReason.desktopMode,
      );
      const differentReason = SessionExitConfirmState(
        runningTitle: 'Hades',
        reason: SessionExitReason.updateRestart,
      );
      const differentChoice = SessionExitConfirmState(
        runningTitle: 'Hades',
        reason: SessionExitReason.desktopMode,
        selected: SessionExitChoice.closeAndContinue,
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(differentTitle)));
      expect(a, isNot(equals(differentReason)));
      expect(a, isNot(equals(differentChoice)));
    });

    test('integrates with modalProvider and sessionExitConfirmProvider', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(sessionExitConfirmProvider), isNull);

      const state = SessionExitConfirmState(
        runningTitle: 'Hades',
        reason: SessionExitReason.updateRestart,
      );
      container.read(modalProvider.notifier).show(state);
      expect(container.read(sessionExitConfirmProvider), state);

      container.read(modalProvider.notifier).hide();
      expect(container.read(sessionExitConfirmProvider), isNull);
    });
  });

  group('SessionExitConfirmDialog', () {
    Future<void> pump(
      WidgetTester tester,
      SessionExitConfirmState? state, {
      ValueChanged<TouchTarget>? onTouch,
    }) {
      Widget child = const LauncherScopeHost(child: SessionExitConfirmDialog());
      if (onTouch != null) {
        child = TouchInput(onTouch: onTouch, child: child);
      }
      return tester.pumpWidget(
        MaterialApp(
          home: ProviderScope(
            overrides: [
              settingsProvider.overrideWithValue(
                const Settings(
                  language: 'en',
                  statusBar: StatusBarSettings(showClock: false),
                ),
              ),
              sessionExitConfirmProvider.overrideWithValue(state),
            ],
            child: child,
          ),
        ),
      );
    }

    testWidgets('renders desktopMode copy and highlights Cancel by default', (
      tester,
    ) async {
      await pump(
        tester,
        const SessionExitConfirmState(
          runningTitle: 'Hades',
          reason: SessionExitReason.desktopMode,
        ),
      );

      expect(
        find.byKey(const ValueKey('session-exit-confirm-dialog')),
        findsOneWidget,
      );
      expect(find.text('Switch to desktop?'), findsOneWidget);
      expect(find.textContaining('Hades'), findsOneWidget);
      expect(find.textContaining('switching to the desktop'), findsOneWidget);
      // Both the Cancel row and the B hint say Cancel.
      expect(find.text('Cancel'), findsNWidgets(2));
      expect(find.text('Close game and switch'), findsOneWidget);
      expect(find.text('Close game and restart'), findsNothing);
      expect(find.text('OK'), findsOneWidget);

      final items = tester
          .widgetList<ModalMenuItem>(find.byType(ModalMenuItem))
          .toList();
      expect(items, hasLength(2));
      expect(items[0].highlighted, isTrue);
      expect(items[0].destructive, isFalse);
      expect(items[1].highlighted, isFalse);
      expect(items[1].destructive, isTrue);
    });

    testWidgets('renders updateRestart copy and highlights selected choice', (
      tester,
    ) async {
      await pump(
        tester,
        const SessionExitConfirmState(
          runningTitle: 'Hollow Knight',
          reason: SessionExitReason.updateRestart,
          selected: SessionExitChoice.closeAndContinue,
        ),
      );

      expect(find.text('Restart to finish update?'), findsOneWidget);
      expect(find.textContaining('Hollow Knight'), findsOneWidget);
      expect(find.textContaining('before restarting'), findsOneWidget);
      expect(find.text('Close game and restart'), findsOneWidget);
      expect(find.text('Close game and switch'), findsNothing);

      final items = tester
          .widgetList<ModalMenuItem>(find.byType(ModalMenuItem))
          .toList();
      expect(items, hasLength(2));
      expect(items[0].highlighted, isFalse);
      expect(items[1].highlighted, isTrue);
      expect(items[1].destructive, isTrue);
    });

    testWidgets('draws nothing while closed', (tester) async {
      await pump(tester, null);
      expect(
        find.byKey(const ValueKey('session-exit-confirm-dialog')),
        findsNothing,
      );
      expect(find.text('Cancel'), findsNothing);
    });

    testWidgets('reports TouchItem targets when choices are tapped', (
      tester,
    ) async {
      final targets = <TouchTarget>[];
      await pump(
        tester,
        const SessionExitConfirmState(
          runningTitle: 'Hades',
          reason: SessionExitReason.desktopMode,
        ),
        onTouch: targets.add,
      );

      await tester.tap(find.text('Close game and switch'));
      await tester.pump();
      expect(targets, [
        const TouchItem(TouchArea.choice, SessionExitChoice.closeAndContinue),
      ]);
    });
  });
}
