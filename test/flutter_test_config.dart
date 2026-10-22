// Runs around every test file (flutter_test convention).

import 'dart:async';

import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // Launches recorded by a test stay in its own container, never in the
  // developer's ~/.local/state.
  LaunchHistoryStore.createDefault = MemoryLaunchHistoryStore.new;
  await testMain();
}
