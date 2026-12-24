import 'dart:io';

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_linux_ffi/evdev.dart';

/// The contract's error for a node which could not be opened or configured.
InputDeviceUnavailable deviceError(String path, Object error) =>
    InputDeviceUnavailable(
      path,
      error is FileSystemException
          ? evdevFailureOf(error.osError?.errorCode)
          : InputDeviceFailure.other,
      detail: '$error',
    );
