import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

class _FakeConfig extends ConfigNotifier {
  _FakeConfig({this.failure});

  final Object? failure;

  @override
  Future<LauncherConfig> build() async => LauncherConfig(
    settings: const Settings(language: 'fr'),
    sections: const [],
  );

  @override
  Future<void> saveGuideBinding(Binding learned) async {
    if (failure case final error?) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }
  }
}

final _learned = Binding(kind: BindingKind.simple, codes: const [304]);

/// `ShellController._onLearned` from the Controllers page (A7): the only toast
/// is the one `SettingsActions.learnGuide` emits once the save has settled.
Future<(ProviderContainer, List<Toast>)> _setUp({Object? failure}) async {
  final input = ManualInputService();
  await input.start([]);
  final container = ProviderContainer(
    overrides: [
      inputServiceProvider.overrideWithValue(input),
      appControllerProvider.overrideWithValue(null),
      lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null)),
      compositorWarningProvider.overrideWithValue(null),
      configProvider.overrideWith(() => _FakeConfig(failure: failure)),
    ],
  );
  addTearDown(container.dispose);
  addTearDown(input.dispose);
  await container.read(configProvider.future);
  final shell = container.read(shellControllerProvider.notifier);
  shell.openControllers();
  expect(container.read(shellControllerProvider), ShellMode.controllers);

  final toasts = <Toast>[];
  container.listen(toastProvider, (_, next) {
    if (next != null) toasts.add(next);
  });
  input
    ..learnNext()
    ..sendBinding(_learned);
  await pumpEventQueue();
  return (container, toasts);
}

void main() {
  test(
    'learning on the Controllers page emits one translated success toast and updates bindings',
    () async {
      final (container, toasts) = await _setUp();

      expect(toasts, hasLength(1));
      expect(toasts.single.isError, isFalse);
      expect(toasts.single.message, startsWith('Bouton Guide'));
      expect(toasts.single.message, contains(_learned.describe()));
      expect(toasts.single.message, isNot(contains('reassigned')));
      expect(
        (container.read(inputServiceProvider) as ManualInputService).bindings,
        contains(_learned),
      );
    },
  );

  test(
    'a failing save emits one translated error toast and leaves active bindings untouched',
    () async {
      final (container, toasts) = await _setUp(
        failure: StateError('disk full'),
      );

      expect(toasts, hasLength(1));
      expect(toasts.single.isError, isTrue);
      expect(toasts.single.message, startsWith('Bouton Guide appris mais non'));
      expect(toasts.single.message, contains('disk full'));
      expect(
        (container.read(inputServiceProvider) as ManualInputService).bindings,
        isNot(contains(_learned)),
      );
    },
  );
}
