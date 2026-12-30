// Regression tests for Settings Lot 1 critical fixes:
// - SettingsRowDraftNotifier.flush() recovering from uncaught saveEdit errors
// - RefreshRateEditor.label() handling out-of-range positions and unlisted rates
// - SettingsActions.learnGuide() separating saveGuideBinding and setBindings errors

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:logging/logging.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_row_draft.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

class _FakeSettingsActions extends SettingsActions {
  _FakeSettingsActions(super.ref, {required this.onSaveEdit});

  final Future<void> Function(RowDef row, int position) onSaveEdit;

  @override
  Future<void> saveEdit(RowDef row, int position) => onSaveEdit(row, position);
}

class _FakeConfig extends ConfigNotifier {
  _FakeConfig({this.saveGuideError});

  final Object? saveGuideError;

  @override
  Future<LauncherConfig> build() async =>
      LauncherConfig(settings: const Settings(), sections: const []);

  @override
  Future<void> saveGuideBinding(Binding binding) async {
    if (saveGuideError case final error?) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }
  }
}

class _FakeInputService extends ManualInputService {
  _FakeInputService({this.setBindingsError});

  final Object? setBindingsError;
  final applied = <List<Binding>>[];

  @override
  void setBindings(List<Binding> bindings) {
    if (setBindingsError case final error?) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }
    applied.add(bindings);
  }
}

void main() {
  RowDef findSliderRow() => [
    for (final category in kSettingsSchema)
      for (final r in category.rows) ...[r, ...r.subRows],
  ].firstWhere((r) => r.look == RowLook.slider && r.machine == null);

  group('SettingsRowDraftNotifier.flush()', () {
    test('recovers when saveEdit throws an uncaught error', () async {
      final row = findSliderRow();
      final calls = <int>[];
      final logged = <LogRecord>[];
      Logger.root.level = Level.ALL;
      final sub = Logger.root.onRecord.listen(logged.add);
      addTearDown(sub.cancel);

      var failNext = true;
      final container = ProviderContainer(
        overrides: [
          settingsActionsProvider.overrideWith(
            (ref) => _FakeSettingsActions(
              ref,
              onSaveEdit: (_, pos) async {
                calls.add(pos);
                if (failNext) {
                  failNext = false;
                  throw StateError('boom');
                }
              },
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final draft = container.read(settingsRowDraftProvider.notifier);

      draft.put(row, 1);
      await draft.flush();
      expect(calls, [1]);
      expect(container.read(settingsRowDraftProvider), isNull);
      expect(
        logged.any(
          (r) =>
              r.loggerName == 'settings' &&
              r.message.contains('settings row draft save failed'),
        ),
        isTrue,
      );

      // Queue must not be poisoned: the next write succeeds and clears state.
      draft.put(row, 2);
      await draft.flush();
      expect(calls, [1, 2]);
      expect(container.read(settingsRowDraftProvider), isNull);
    });

    test('debounced slider write recovers after a throwing saveEdit', () {
      fakeAsync((async) {
        final row = findSliderRow();
        final calls = <int>[];
        var failNext = true;
        final container = ProviderContainer(
          overrides: [
            settingsActionsProvider.overrideWith(
              (ref) => _FakeSettingsActions(
                ref,
                onSaveEdit: (_, pos) async {
                  calls.add(pos);
                  if (failNext) {
                    failNext = false;
                    throw StateError('transient');
                  }
                },
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final draft = container.read(settingsRowDraftProvider.notifier);
        draft.put(row, 10);
        async.elapse(SettingsRowDraftNotifier.fileDelay);
        async.flushMicrotasks();
        expect(calls, [10]);
        expect(container.read(settingsRowDraftProvider), isNull);

        draft.put(row, 20);
        async.elapse(SettingsRowDraftNotifier.fileDelay);
        async.flushMicrotasks();
        expect(calls, [10, 20]);
        expect(container.read(settingsRowDraftProvider), isNull);
      });
    });
  });

  group('RefreshRateEditor.label()', () {
    const editor = RefreshRateEditor<MachineValues>(_identity);
    const strings = AppStrings('en');

    test('returns empty string without throwing when screenRates shrinks', () {
      const shrunk = MachineValues(screenRates: [60], refreshRate: 60);
      expect(editor.label(shrunk, 2, strings), '');
      expect(editor.label(const MachineValues(), 0, strings), '');
    });

    test('returns rate label when position is within screenRates', () {
      const machine = MachineValues(screenRates: [60, 120, 144]);
      expect(editor.label(machine, 0, strings), '60 Hz');
      expect(editor.label(machine, 2, strings), '144 Hz');
    });

    test('returns Dynamic when position is negative and refreshRate is 0', () {
      const dynamicRate = MachineValues(screenRates: [60, 120], refreshRate: 0);
      expect(editor.label(dynamicRate, -1, strings), strings.text('Dynamic'));
    });

    test(
      'returns unlisted positive rate when position is negative and refreshRate > 0',
      () {
        const unlisted = MachineValues(screenRates: [60, 120], refreshRate: 75);
        expect(editor.label(unlisted, -1, strings), '75 Hz');
      },
    );

    test(
      'returns empty string when position is negative and refreshRate is null',
      () {
        const unset = MachineValues(screenRates: [60, 120]);
        expect(editor.label(unset, -1, strings), '');
      },
    );
  });

  group('SettingsActions.learnGuide()', () {
    final binding = Binding(kind: BindingKind.simple, codes: const [316]);

    test(
      'reports setBindings failure distinctly from saveGuideBinding failure',
      () async {
        final container = ProviderContainer(
          overrides: [
            configProvider.overrideWith(_FakeConfig.new),
            inputServiceProvider.overrideWithValue(
              _FakeInputService(setBindingsError: StateError('input down')),
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(configProvider.future);

        await container.read(settingsActionsProvider).learnGuide(binding);

        final toast = container.read(toastProvider);
        expect(toast, isNotNull);
        expect(toast!.isError, isTrue);
        expect(
          toast.message,
          isNot(contains('Guide learned but could not be saved')),
        );
        expect(toast.message, contains('Could not change the setting'));
      },
    );

    test('reports saveGuideBinding failure accurately', () async {
      final input = _FakeInputService();
      final container = ProviderContainer(
        overrides: [
          configProvider.overrideWith(
            () => _FakeConfig(saveGuideError: StateError('disk full')),
          ),
          inputServiceProvider.overrideWithValue(input),
        ],
      );
      addTearDown(container.dispose);
      await container.read(configProvider.future);

      await container.read(settingsActionsProvider).learnGuide(binding);

      final toast = container.read(toastProvider);
      expect(toast, isNotNull);
      expect(toast!.isError, isTrue);
      expect(toast.message, contains('Guide learned but could not be saved'));
      expect(input.applied, isEmpty);
    });
  });
}

MachineValues _identity(MachineValues value) => value;
