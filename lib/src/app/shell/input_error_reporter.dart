import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// Lives as long as the session: the access warning is shown once, however
/// many nodes are refused.
final inputErrorReporterProvider = Provider<InputErrorReporter>(
  InputErrorReporter.new,
);

/// Decides how loud each input error is.
class InputErrorReporter {
  InputErrorReporter(this._ref);

  final Ref _ref;
  bool _accessWarned = false;

  void report(InputError error) {
    switch (error) {
      case InputDeviceUnavailable(reason: InputDeviceFailure.vanished):
        Log.input.fine(error.message);
      // InputPlumber hides the nodes it manages: being refused one is normal.
      case InputDeviceUnavailable(reason: InputDeviceFailure.permissionDenied)
          when _ref.read(inputPlumberPresentProvider):
        Log.input.fine(error.message);
      case InputDeviceUnavailable(reason: InputDeviceFailure.permissionDenied):
        Log.input.warning(error.message);
        if (_accessWarned) return;
        _accessWarned = true;
        final feedback = ShellInput(_ref);
        feedback.error(
          feedback.strings.text(
            'Input devices cannot be read: add your user to the “input” '
            'group, then log in again.',
          ),
        );
      case InputDeviceUnavailable(:final path):
        Log.input.warning(error.message);
        final feedback = ShellInput(_ref);
        feedback.error(
          feedback.strings.labelled('Cannot read input device', path),
        );
      case InputBackendError(:final message):
        Log.input.warning('input error: $message');
        final feedback = ShellInput(_ref);
        feedback.error(feedback.strings.text(message));
    }
  }
}
