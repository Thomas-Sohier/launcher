// Graphics enhancements, Riverpod-wrapped: the only place that chooses the
// backend of each system.
//
// Adding one: describe it (`features/enhancements/models/<name>.dart`), list
// it in `kEnhancements`, write `linux_<name>.dart`, add its line below.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_session.dart';
import 'package:switch_launcher/src/features/enhancements/application/linux_fsr4.dart';
import 'package:switch_launcher/src/features/enhancements/application/linux_mako.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement_catalog.dart';
import 'package:switch_launcher/src/lifecycle/linux/steam_launch_options.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// In the order they are applied: a system that wraps the command comes after
/// those that recognise it.
List<EnhancementPort> platformEnhancements(String Function() windowsRunner) =>
    Platform.isLinux
    ? [
        LinuxFsr4(
          windowsRunner: windowsRunner,
          environment: Platform.environment,
          steamCompatTool: SteamCompatTools(
            SteamLaunchOptions.forEnvironment(Platform.environment).steamRoots,
          ).toolFor,
        ),
        LinuxMako(environment: Platform.environment),
      ]
    : [for (final system in kEnhancements) UnsupportedEnhancement(system)];

/// Default factory; `test/flutter_test_config.dart` replaces it.
List<EnhancementPort> Function(String Function() windowsRunner)
createEnhancementPorts = platformEnhancements;

final enhancementPortsProvider = Provider<List<EnhancementPort>>(
  (ref) => createEnhancementPorts(() => ref.read(settingsProvider).exeRunner),
);

/// What this machine lacks; invalidated when a menu showing it opens, as it may
/// have been installed meanwhile.
final missingEnhancementsProvider =
    Provider<ValueMap<String, EnhancementStatus>>((ref) {
      ref.watch(settingsProvider.select((s) => s.exeRunner));
      final gaps = <String, EnhancementStatus>{
        for (final system in kEnhancements)
          system.id: EnhancementStatus.unsupported,
      };
      for (final port in ref.watch(enhancementPortsProvider)) {
        gaps[port.system.id] = port.status;
        for (final option in port.system.options) {
          if (option.requirement != null) {
            gaps[option.key] = port.statusOf(option);
          }
        }
      }
      gaps.removeWhere((_, status) => status == EnhancementStatus.detected);
      return ValueMap(gaps);
    });

final enhancementSessionProvider = Provider<EnhancementSession>(
  (ref) => EnhancementSession(
    ports: ref.watch(enhancementPortsProvider),
    values: (appId) async {
      final profiles = await ref.read(perfProfilesProvider.future);
      return EnhancementValues(
        ref.read(settingsProvider).enhancements,
      ).under(profiles.effectiveFor(appId).enhancements);
    },
    onFailed: (system, error) {
      final strings = ref.read(stringsProvider);
      ref
          .read(toastProvider.notifier)
          .error(strings.labelled(system.name, strings.text(error.message)));
    },
  ),
);
