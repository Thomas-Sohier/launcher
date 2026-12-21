import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A [Notifier] whose state follows a port's stream: [initial] until the first
/// event. The subscription ends with the provider.
abstract class StreamFollowingNotifier<T> extends Notifier<T> {
  /// The stream to follow; called from `build`, so `ref.watch` is allowed.
  Stream<T> watchSource();

  T get initial;

  /// Stream failures keep the last state.
  @override
  T build() {
    final subscription = watchSource().listen(
      (next) => state = next,
      onError: (Object _) {},
    );
    ref.onDispose(subscription.cancel);
    return initial;
  }
}
