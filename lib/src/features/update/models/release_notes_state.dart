import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/update/models/app_update.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

/// The notes of an available update, read before installing it.
@immutable
final class ReleaseNotesState implements LauncherModal {
  const ReleaseNotesState(this.update, {this.step = 0, this.maxStep = 0});

  final AvailableUpdate update;

  /// Scroll position, in steps.
  final int step;

  /// Last useful step, measured by the dialog once laid out.
  final int maxStep;

  ReleaseNotesState scrolled(int delta) => ReleaseNotesState(
    update,
    step: (step + delta).clamp(0, maxStep),
    maxStep: maxStep,
  );

  ReleaseNotesState withMaxStep(int value) =>
      ReleaseNotesState(update, step: step.clamp(0, value), maxStep: value);

  @override
  bool operator ==(Object other) =>
      other is ReleaseNotesState &&
      other.update == update &&
      other.step == step &&
      other.maxStep == maxStep;

  @override
  int get hashCode => Object.hash(update, step, maxStep);
}
