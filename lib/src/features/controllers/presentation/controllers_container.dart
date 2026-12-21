import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_diagnostics_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controllers_page.dart';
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
    final input = ref.watch(controllersInputProvider);
    final devices = detectedDevices
        .map(
          (device) => device.copyWith(
            lastActivity:
                input[device.eventPath]?.lastActivity ?? device.lastActivity,
          ),
        )
        .toList(growable: false);
    final navigation = ref.watch(controllersNavigationProvider);
    final error = ref.watch(controllersErrorProvider);
    final batteries = ref.watch(controllerBatteriesByDeviceProvider);
    return LauncherScopeHost(
      child: Scaffold(
        backgroundColor: ref.watch(themeProvider).colors.background,
        body: ControllersPage(
          devices: devices,
          selectedIndex: navigation.selectedIndex,
          testingDevicePath: navigation.testingDevicePath,
          inputStates: input,
          batteries: batteries,
          onSelect: ref.read(controllersNavigationProvider.notifier).select,
          onTestDevice: ref
              .read(controllersNavigationProvider.notifier)
              .startTest,
          onCloseTest: ref
              .read(controllersNavigationProvider.notifier)
              .stopTest,
          learningGuide: navigation.learningGuide,
          onLearnGuide: () {
            final input = ref.read(inputServiceProvider);
            if (!input.canLearn) {
              ref
                  .read(toastProvider.notifier)
                  .error(ref.read(stringsProvider).cannotLearnGuide);
              return;
            }
            ref
                .read(controllersNavigationProvider.notifier)
                .startGuideLearning();
            input.learnNext();
          },
          onCancelLearn: () {
            ref.read(inputServiceProvider).cancelLearn();
            ref
                .read(controllersNavigationProvider.notifier)
                .stopGuideLearning();
          },
          errorMessage: error,
        ),
      ),
    );
  }
}
