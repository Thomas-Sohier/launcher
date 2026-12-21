// "Y while the game starts": the request waits here until the shell can open
// the game profile, and the launch notice acknowledges it.

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Id of the starting application whose profile was asked for, else null.
final launchProfileLatchProvider =
    NotifierProvider<LaunchProfileLatch, String?>(LaunchProfileLatch.new);

class LaunchProfileLatch extends Notifier<String?> {
  @override
  String? build() => null;

  /// False when already latched for [appId].
  bool request(String appId) {
    if (state == appId) return false;
    state = appId;
    return true;
  }

  void drop() => state = null;
}
