import 'dart:async';

import 'package:meta/meta.dart';

/// Why an input device node cannot be read.
enum InputDeviceFailure {
  permissionDenied,

  /// Unplugged or removed between discovery and opening.
  vanished,
  other,
}

/// A non-fatal failure reported by an input backend. Sendable between isolates.
@immutable
sealed class InputError {
  const InputError();

  /// Technical English text, for logs and diagnostics.
  String get message;

  @override
  String toString() => message;
}

final class InputDeviceUnavailable extends InputError {
  const InputDeviceUnavailable(this.path, this.reason, {this.detail});

  final String path;
  final InputDeviceFailure reason;
  final String? detail;

  @override
  String get message =>
      'Cannot read input device $path: ${detail ?? reason.name}';

  @override
  bool operator ==(Object other) =>
      other is InputDeviceUnavailable &&
      other.path == path &&
      other.reason == reason &&
      other.detail == detail;

  @override
  int get hashCode => Object.hash(path, reason, detail);
}

final class InputBackendError extends InputError {
  const InputBackendError(this.message);

  @override
  final String message;

  @override
  bool operator ==(Object other) =>
      other is InputBackendError && other.message == message;

  @override
  int get hashCode => message.hashCode;
}

/// Broadcast stream of errors which keeps what is reported before anyone
/// listens: devices are opened before the application subscribes.
final class InputErrorChannel {
  static const _limit = 32;

  final _early = <InputError>[];
  late final _controller = StreamController<InputError>.broadcast(
    onListen: _flush,
  );

  Stream<InputError> get stream => _controller.stream;

  void add(InputError error) {
    if (_controller.isClosed) return;
    if (_controller.hasListener) {
      _controller.add(error);
    } else {
      if (_early.length == _limit) _early.removeAt(0);
      _early.add(error);
    }
  }

  /// Adds an [InputBackendError].
  void report(String message) => add(InputBackendError(message));

  void _flush() {
    _early
      ..forEach(_controller.add)
      ..clear();
  }

  Future<void> close() => _controller.close();
}
