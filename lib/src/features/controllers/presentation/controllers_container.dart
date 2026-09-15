import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_diagnostics_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controllers_page.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

/// Route shell for controller management. Provider subscriptions are added in
/// the data step; this initial shell keeps the page independently previewable.
class ControllersContainer extends ConsumerWidget {
  const ControllersContainer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final strings = ref.watch(stringsProvider);
    final detectedDevices = ref.watch(controllersDevicesProvider);
    final input = ref.watch(controllersInputProvider);
    final devices = detectedDevices
        .map((device) => device.copyWith(
            lastActivity:
                input[device.eventPath]?.lastActivity ?? device.lastActivity))
        .toList(growable: false);
    final navigation = ref.watch(controllersNavigationProvider);
    final error = ref.watch(controllersErrorProvider);
    void refresh() {
      try {
        ref.read(inputServiceProvider).rescan();
      } catch (exception) {
        ref.read(controllersErrorProvider.notifier).report(exception);
      }
    }

    return Scaffold(
      backgroundColor: theme.background,
      body: ControllersPage(
        theme: theme,
        strings: strings,
        devices: devices,
        selectedIndex: navigation.selectedIndex,
        testingDevicePath: navigation.testingDevicePath,
        inputStates: input,
        onSelect: ref.read(controllersNavigationProvider.notifier).select,
        onActivate: ref.read(controllersNavigationProvider.notifier).startTest,
        onCloseTest: ref.read(controllersNavigationProvider.notifier).stopTest,
        learningGuide: navigation.learningGuide,
        onLearnGuide: () {
          ref.read(controllersNavigationProvider.notifier).startGuideLearning();
          ref.read(inputServiceProvider).learnNext();
        },
        onCancelLearn: () {
          ref.read(inputServiceProvider).cancelLearn();
          ref.read(controllersNavigationProvider.notifier).stopGuideLearning();
        },
        onRefresh: refresh,
        errorMessage: error,
      ),
    );
  }
}
