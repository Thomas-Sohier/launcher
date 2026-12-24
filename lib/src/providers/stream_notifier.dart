import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/providers/ui_visibility_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// A [Notifier] whose state follows a port's stream: [initial] until the first
/// event. The subscription ends with the provider.
///
/// Nothing is followed while the launcher's interface is hidden behind an
/// application, to leave the machine to the game: the last state stays, and the stream is listened to
/// again (ports start with a fresh reading) once the launcher is back.
abstract class StreamFollowingNotifier<T> extends Notifier<T> {
  /// Opens the stream to follow. Read from `build`, so `ref.watch` is allowed.
  Stream<T> Function() get source;

  T get initial;

  /// Stream failures keep the last state.
  @override
  T build() {
    final open = source;
    StreamSubscription<T>? subscription;
    void follow({required bool hidden}) {
      if (hidden) {
        subscription?.cancel();
        subscription = null;
      } else {
        subscription ??= open().listen(
          (next) => state = next,
          onError: (Object e) =>
              Log.app.warning('$runtimeType: reading failed', e),
        );
      }
    }

    ref.listen(launcherUiHiddenProvider, (_, hidden) => follow(hidden: hidden));
    follow(hidden: ref.read(launcherUiHiddenProvider));
    ref.onDispose(() => subscription?.cancel());
    return initial;
  }
}
