// Graphics enhancements, Riverpod-wrapped: the only place that chooses the
// backend of each system.
//
// Adding one: describe it (`features/enhancements/models/<name>.dart`), list
// it in `kEnhancements`, write `linux_<name>.dart`, add its line below.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_session.dart';
import 'package:switch_launcher/src/features/enhancements/application/linux_fsr4.dart';
import 'package:switch_launcher/src/features/enhancements/application/linux_mako.dart';
import 'package:switch_launcher/src/features/enhancements/application/linux_optiscaler.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement_catalog.dart';
import 'package:switch_launcher/src/lifecycle/linux/steam_launch_options.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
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
        LinuxOptiscaler(),
      ]
    : [for (final system in kEnhancements) UnsupportedEnhancement(system)];

/// Default factory; `test/flutter_test_config.dart` replaces it.
List<EnhancementPort> Function(String Function() windowsRunner)
createEnhancementPorts = platformEnhancements;

final enhancementPortsProvider = Provider<List<EnhancementPort>>(
  (ref) => createEnhancementPorts(() => ref.read(effectiveExeRunnerProvider)),
);

/// What this machine lacks, as last read; nothing is said to be missing before
/// the first reading, which takes a few milliseconds.
final missingEnhancementsProvider =
    NotifierProvider<
      MissingEnhancementsNotifier,
      ValueMap<String, EnhancementStatus>
    >(MissingEnhancementsNotifier.new);

class MissingEnhancementsNotifier
    extends Notifier<ValueMap<String, EnhancementStatus>> {
  ValueMap<String, EnhancementStatus> _last = ValueMap(const {});

  /// Only the latest reading counts.
  int _reading = 0;

  @override
  ValueMap<String, EnhancementStatus> build() {
    ref.watch(effectiveExeRunnerProvider);
    unawaited(_read(ref.watch(enhancementPortsProvider)));
    return _last;
  }

  /// Reads the machine again; called when a menu showing it opens, as
  /// something may have been installed meanwhile.
  Future<void> refresh() => _read(ref.read(enhancementPortsProvider));

  Future<void> _read(List<EnhancementPort> ports) async {
    final reading = ++_reading;
    final gaps = <String, EnhancementStatus>{
      for (final system in kEnhancements)
        system.id: EnhancementStatus.unsupported,
    };
    for (final port in ports) {
      gaps[port.system.id] = await port.status();
      for (final option in port.system.options) {
        if (option.requirement != null) {
          gaps[option.key] = await port.statusOf(option);
        }
      }
    }
    if (!ref.mounted || reading != _reading) return;
    gaps.removeWhere((_, status) => status == EnhancementStatus.detected);
    state = _last = ValueMap(gaps);
  }
}

final enhancementSessionProvider = Provider<EnhancementSession>(
  (ref) => EnhancementSession(
    ports: ref.watch(enhancementPortsProvider),
    values: (appId) async {
      final profiles = await ref.read(perfProfilesProvider.future);
      return EnhancementValues(profiles.effectiveFor(appId).enhancements);
    },
    onFailed: (system, error) {
      final strings = ref.read(stringsProvider);
      ref
          .read(toastProvider.notifier)
          .error(strings.labelled(system.name, strings.text(error.message)));
    },
  ),
);
