import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_diagnostics_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controllers_page.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// Route shell for controller management. Provider subscriptions are added in
/// the data step; this initial shell keeps the page independently previewable.
class ControllersContainer extends ConsumerWidget {
  const ControllersContainer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detectedDevices = ref.watch(controllersDevicesProvider);
    final navigation = ref.watch(controllersNavigationProvider);
    final error = ref.watch(controllersErrorProvider);
    final batteries = ref.watch(controllerBatteriesByDeviceProvider);
    return LauncherRouteScaffold(
      body: ControllersPage(
        devices: detectedDevices,
        selectedIndex: navigation.selectedIndex,
        testingDevicePath: navigation.testingDevicePath,
        inputBuilder: (path, builder) => _InputHost(path, builder),
        batteries: batteries,
        onSelect: ref.read(controllersNavigationProvider.notifier).select,
        onTestDevice: ref
            .read(controllersNavigationProvider.notifier)
            .startTest,
        onCloseTest: ref.read(controllersNavigationProvider.notifier).stopTest,
        learningGuide: navigation.learningGuide,
        onLearnGuide: () {
          final input = ref.read(inputServiceProvider);
          if (!input.canLearn) {
            ref
                .read(toastProvider.notifier)
                .error(ref.read(stringsProvider).cannotLearnGuide);
            return;
          }
          ref.read(controllersNavigationProvider.notifier).startGuideLearning();
          input.learnNext();
        },
        onCancelLearn: () {
          ref.read(inputServiceProvider).cancelLearn();
          ref.read(controllersNavigationProvider.notifier).stopGuideLearning();
        },
        errorMessage: error == null
            ? null
            : _errorMessage(ref.watch(stringsProvider), error),
      ),
    );
  }
}

String _errorMessage(AppStrings strings, ControllersError error) {
  final headline = strings.text(switch (error.kind) {
    ControllersErrorKind.accessDenied =>
      'Controller access denied. Add your user to the "input" group, then log in again.',
    ControllersErrorKind.deviceGone =>
      'The controller device disappeared or its driver is unavailable.',
    ControllersErrorKind.device =>
      'Input device error. Check the controller driver (xpadneo on Linux).',
  });
  return '$headline\n${error.detail}';
}

/// Abonné à une seule manette : les événements des autres ne le reconstruisent pas.
class _InputHost extends ConsumerWidget {
  const _InputHost(this.eventPath, this.builder);

  final String eventPath;
  final Widget Function(ControllerInputSnapshot snapshot) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) => builder(
    ref.watch(controllersInputForProvider(eventPath)) ??
        const ControllerInputSnapshot(),
  );
}
