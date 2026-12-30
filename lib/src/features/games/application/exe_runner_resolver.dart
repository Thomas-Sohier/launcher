// Resolves the Windows `.exe` runner (`sources.exeRunner`): explicit manual
// configuration wins; an empty value (`Automatic`) probes `umu-run` then
// `wine` in `PATH`.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/enhancements/application/linux_programs.dart';

/// Candidates probed in order when `sources.exeRunner` is empty (Automatic).
const List<String> kAutoExeRunnerCandidates = ['umu-run', 'wine'];

/// Explicit state of Windows `.exe` runner resolution.
@immutable
sealed class ResolvedExeRunner {
  const ResolvedExeRunner();

  /// Effective runner command, or empty when no runner is configured or found.
  String get command;

  /// Whether resolution was automatic (`configured` was empty).
  bool get isAutomatic => this is AutoExeRunner || this is NoExeRunner;
}

/// User explicitly configured a runner in `config.toml` or Settings.
final class ManualExeRunner extends ResolvedExeRunner {
  const ManualExeRunner(this.command);

  @override
  final String command;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ManualExeRunner && other.command == command;

  @override
  int get hashCode => Object.hash(ManualExeRunner, command);

  @override
  String toString() => 'ManualExeRunner($command)';
}

/// Automatic mode (`configured` empty) resolved a runner from `PATH`.
final class AutoExeRunner extends ResolvedExeRunner {
  const AutoExeRunner(this.command);

  @override
  final String command;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AutoExeRunner && other.command == command;

  @override
  int get hashCode => Object.hash(AutoExeRunner, command);

  @override
  String toString() => 'AutoExeRunner($command)';
}

/// Automatic mode (`configured` empty) found neither `umu-run` nor `wine`.
final class NoExeRunner extends ResolvedExeRunner {
  const NoExeRunner();

  @override
  String get command => '';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is NoExeRunner;

  @override
  int get hashCode => (NoExeRunner).hashCode;

  @override
  String toString() => 'NoExeRunner()';
}

/// Resolves the effective Windows `.exe` runner.
///
/// When [configured] is non-empty after trimming, returns [ManualExeRunner]
/// without probing `PATH`. Otherwise probes `umu-run` then `wine` in
/// [environment] `PATH` using [findProgram], returning [AutoExeRunner] for the
/// first match or [NoExeRunner] when none is found.
Future<ResolvedExeRunner> resolveExeRunner({
  required String configured,
  required Map<String, String> environment,
  Future<bool> Function(String path)? exists,
}) async {
  final trimmed = configured.trim();
  if (trimmed.isNotEmpty) return ManualExeRunner(trimmed);
  final check = exists ?? isFile;
  for (final candidate in kAutoExeRunnerCandidates) {
    final path = await findProgram(candidate, environment, check);
    if (path != null) return AutoExeRunner(candidate);
  }
  return const NoExeRunner();
}
