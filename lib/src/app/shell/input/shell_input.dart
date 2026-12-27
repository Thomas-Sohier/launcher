// Shared plumbing of the per-surface input handlers.
//
// [ShellController] decides which surface owns a key (a modal, the Guide, the
// current route); the handler of that surface turns it into intents on the
// feature notifiers. Handlers are plain objects built by the shell with its
// [Ref]: they hold no state of their own beyond input debouncing.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_controller_port.dart';
import 'package:switch_launcher/src/providers/audio_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/feedback_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/power_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// Moves between the shell's pages. Implemented by the shell, handed to the
/// surfaces that lead to another page.
abstract interface class ShellRoutes {
  void openSettings();
  void leaveSettings();
  void openControllers();
  void leaveControllers();
  void openGameConfig({required CatalogApplication game});

  /// The page shown inside Settings takes the whole screen; leaving it comes
  /// back to Settings.
  void expandGameConfig();
  void leaveGameConfig();
}

/// Base of a surface handler: the feedback and services every surface uses.
/// The shell uses a bare instance for its own toasts and sounds.
class ShellInput {
  ShellInput(this.ref);

  final Ref ref;

  LifecycleControllerPort? get lifecycle => ref.read(appControllerProvider);
  InputService get input => ref.read(inputServiceProvider);
  ModalNotifier get modal => ref.read(modalProvider.notifier);
  AppStrings get strings => ref.read(stringsProvider);

  /// The boundary sound comes with its nudge on the focused element.
  void sfx(SoundEffect effect) {
    ref.read(soundEffectsProvider).play(effect);
    if (effect == SoundEffect.boundary) ref.read(focusFeedbackProvider).bump();
  }

  /// Replaces the modal in the slot (selection moved) with the move sound; a
  /// list of one row bumps.
  void moveModal(LauncherModal next) {
    final moved = next != ref.read(modalProvider);
    modal.show(next);
    cursor(moved: moved);
  }

  /// Closes the modal with the sound [effect].
  void closeModal(SoundEffect effect) {
    sfx(effect);
    modal.hide();
  }

  /// Cursor feedback: a tick when it moved, a bump against the end.
  void cursor({required bool moved}) =>
      sfx(moved ? SoundEffect.move : SoundEffect.boundary);

  /// Section or filter feedback: a chime when it changed, a bump otherwise.
  void section({required bool changed}) =>
      sfx(changed ? SoundEffect.section : SoundEffect.boundary);

  /// A confirmation or progress note; [ToastSeverity.error] for a refusal or
  /// a failed side effect, which the pill draws in the danger colour.
  void toast(String message, {ToastSeverity severity = ToastSeverity.info}) =>
      ref.read(toastProvider.notifier).show(message, severity: severity);

  void error(String message) => toast(message, severity: ToastSeverity.error);

  /// Shows an English message, translated when the UI is in French.
  void say(String english, {ToastSeverity severity = ToastSeverity.info}) =>
      toast(strings.text(english), severity: severity);

  /// Puts the machine to sleep (power button, Guide menu).
  Future<void> sleep() async {
    try {
      await ref.read(powerPortProvider).execute(PowerAction.sleep);
    } catch (error) {
      this.error(strings.labelled('Could not run the power action', error));
    }
  }

  void run(Future<void>? operation) {
    if (operation != null) unawaited(operation);
  }
}
